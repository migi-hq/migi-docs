/* ============================================================
   健康檢查與串接服務不重複（2026-12-08 使用者：「健康檢查跟串接服務有些重複了」）

   重複的是兩個 LINE 排程：
     line-push-sweep   健康檢查「排程 › LINE 推播寄送」  ＝ 串接服務「推播寄送」也在看
     line-avatar-sync  健康檢查「排程 › LINE 大頭貼同步」＝ 串接服務「大頭貼每日同步」也在看
   ⇒ 這兩個排程只歸串接服務（LINE 的事一律看那一頁），健康檢查不再列。

   ── 同一個判斷只寫一次 ───────────────────────────────
   · _cron_state(jobname)       「這個排程有沒有照時間跑」唯一一份：停用、近 24 小時失敗、超過兩倍間隔又 10 分鐘沒跑。
                                健康檢查的排程迴圈與串接服務都叫它（原本寫在 _health_checks 的迴圈裡）
   · _integration_cron_jobs()   哪些排程歸串接服務。健康檢查列排程時跳過這幾個；新加一個排程沒寫進來的，照樣出現在健康檢查
   · _health_checks()、_integration_checks()  照上面兩支改寫，其餘每一格的判斷與文字都沒動
   ============================================================ */

create or replace function public._integration_cron_jobs()
returns text[]
language sql immutable
set search_path to 'public'
as $$ select array['line-push-sweep', 'line-avatar-sync'] $$;

revoke execute on function public._integration_cron_jobs() from public, anon, authenticated;
grant execute on function public._integration_cron_jobs() to supabase_read_only_user;

create or replace function public._cron_state(p_job text)
returns jsonb
language plpgsql stable security definer
set search_path to 'public'
as $$
declare
  j record;
  v_floor bigint;
  v_last timestamptz; v_fails int; v_msg text;
  v_every interval;
begin
  select jobid, schedule, active into j from cron.job where jobname = p_job;
  if not found then
    return jsonb_build_object('exists', false, 'active', false);
  end if;
  -- 🔴 job_run_details 有 20 萬筆而且只有 runid 有索引 ⇒ 只看最近一萬筆（約四天，涵蓋每天一次的排程）
  select coalesce(max(runid), 0) - 10000 into v_floor from cron.job_run_details;
  select max(start_time),
         count(*) filter (where status = 'failed' and start_time > now() - interval '24 hours'),
         (array_agg(left(return_message, 120) order by start_time desc)
            filter (where status = 'failed' and start_time > now() - interval '24 hours'))[1]
    into v_last, v_fails, v_msg
    from cron.job_run_details where jobid = j.jobid and runid > v_floor;
  v_every := case when j.schedule ~ '^\*\s+\*\s+\*\s+\*\s+\*$' then interval '1 minute'
                  when j.schedule ~ '^\*/\d+\s' then make_interval(mins => substring(j.schedule from '^\*/(\d+)')::int)
                  when j.schedule ~ '^\d+\s+\*/\d+\s' then make_interval(hours => substring(j.schedule from '^\d+\s+\*/(\d+)')::int)
                  else interval '1 day' end;
  return jsonb_build_object(
    'exists', true, 'active', j.active, 'schedule', j.schedule,
    'last_at', v_last, 'fails', coalesce(v_fails, 0), 'fail_msg', v_msg,
    'late', v_last is null or v_last < now() - (v_every * 2 + interval '10 minutes'),
    'every', case when v_every = interval '1 minute' then '每分鐘'
                  when v_every < interval '1 hour' then '每 ' || extract(epoch from v_every)::int / 60 || ' 分鐘'
                  when v_every < interval '1 day' then '每 ' || extract(epoch from v_every)::int / 3600 || ' 小時'
                  else '每天' end);
end $$;

revoke execute on function public._cron_state(text) from public, anon, authenticated;
grant execute on function public._cron_state(text) to supabase_read_only_user;

/* ── 健康檢查：排程那一段改叫 _cron_state，並跳過歸串接服務的排程；其餘照 2026-12-08_後台健康檢查.sql 原樣 ── */
create or replace function public._health_checks()
returns jsonb
language plpgsql stable security definer
set search_path to 'public'
as $$
declare
  v_items jsonb := '[]'::jsonb;
  v_lines text[];
  v_n int; v_n24 int;
  v_status text; v_sum text;
  cs jsonb;
  r record;
begin
  /* ── 錯誤 ① 近 7 天的錯誤 ───────────────────────────── */
  select count(*), count(*) filter (where created_at > now() - interval '24 hours')
    into v_n, v_n24
    from app_events
   where event like '%\_error' escape '\'
     and created_at > now() - interval '7 days'
     and coalesce(props->>'msg', props->>'message', '') !~* '(is not defined|before initial)';

  select coalesce(array_agg(line order by mx desc), '{}') into v_lines from (
    select to_char(max(created_at) at time zone 'Asia/Taipei', 'MM-DD HH24:MI') || '　'
           || case when event like 'app\_%' escape '\' then '會員 App'
                   when event like 'pos\_%' escape '\' then 'POS'
                   when event like 'admin\_%' escape '\' then '後台'
                   else event end
           || '　' || case knd when 'resource' then '載入失敗' when 'rpc' then '後端回錯誤'
                               when 'network' then '連線失敗' when 'render' then '畫面錯誤'
                               when 'unhandled' then '程式錯誤' when 'window' then '程式錯誤'
                               else knd end
           || '　×' || count(*) || '　' || msg as line,
           max(created_at) as mx
      from (select event, coalesce(props->>'kind', '—') as knd,
                   left(coalesce(props->>'message', props->>'msg', props->>'error', props->>'fn',
                                 props->>'url', props->>'detail', '（沒有訊息）'), 90) as msg,
                   created_at
              from app_events
             where event like '%\_error' escape '\'
               and created_at > now() - interval '7 days'
               and coalesce(props->>'msg', props->>'message', '') !~* '(is not defined|before initial)') s
     group by event, knd, msg
     order by max(created_at) desc
     limit 15) t;

  v_items := v_items || jsonb_build_object('grp', '錯誤', 'key', 'errors', 'title', '近 7 天的錯誤（三端）',
    'status', case when v_n24 > 0 then 'warn' else 'ok' end,
    'summary', case when v_n = 0 then '近 7 天沒有錯誤'
                    else '近 7 天 ' || v_n || ' 筆，近 24 小時 ' || v_n24 || ' 筆' end,
    'lines', to_jsonb(v_lines));

  /* ── 錯誤 ② 埋點有沒有在收 ──────────────────────────── */
  select count(*) into v_n24 from app_events where created_at > now() - interval '24 hours';
  select coalesce(array_agg(d || '　' || n || ' 筆' order by d desc), '{}') into v_lines
    from (select to_char(created_at at time zone 'Asia/Taipei', 'MM-DD') as d, count(*) as n
            from app_events where created_at > now() - interval '7 days' group by 1) s;
  v_items := v_items || jsonb_build_object('grp', '錯誤', 'key', 'events', 'title', '埋點有沒有在收',
    'status', case when v_n24 = 0 then 'bad' else 'ok' end,
    'summary', case when v_n24 = 0 then '近 24 小時一筆事件都沒有 —— 埋點可能壞了，錯誤也會跟著看不見'
                    else '近 24 小時 ' || v_n24 || ' 筆' end,
    'lines', to_jsonb(v_lines));

  /* ── 排程：每一個 pg_cron（歸串接服務的那幾個除外，12-08）──────── */
  for r in
    select jobname from cron.job
     where jobname <> all (public._integration_cron_jobs())
     order by jobname
  loop
    cs := public._cron_state(r.jobname);
    v_lines := '{}';
    if (cs->>'active')::boolean and (cs->>'fails')::int > 0 then
      v_lines := v_lines || ('近 24 小時失敗 ' || (cs->>'fails') || ' 次，最後一次：' || coalesce(cs->>'fail_msg', '（沒有訊息）'));
    end if;
    if (cs->>'active')::boolean and (cs->>'late')::boolean then
      v_lines := v_lines || ('超過該跑的時間沒有跑 —— 排程可能卡住了（排程設定 ' || (cs->>'schedule') || '）');
    end if;
    v_items := v_items || jsonb_build_object('grp', '排程', 'key', 'cron:' || r.jobname,
      'title', case r.jobname
                 when 'auto-seat-matched'       then '配桌湊滿自動帶桌'
                 when 'migi_sweep_expired'      then '過期配桌收尾'
                 when 'cleanup-empty-sessions'  then '空桌回收'
                 when 'friendly-sweep'          then '好友練習賽收尾'
                 when 'season-close'            then '賽季結算'
                 when 'daily-report'            then 'LINE 日報'
                 when 'daily-wallet-audit'      then '錢包每日對帳'
                 when 'gen-recurring-instances' then '固定牌局產生'
                 when 'team-leader-handover'    then '牌咖團團長交接'
                 else r.jobname end,
      'status', case when not (cs->>'active')::boolean then 'off'
                     when (cs->>'fails')::int > 0 or (cs->>'late')::boolean then 'bad'
                     else 'ok' end,
      'summary', case when not (cs->>'active')::boolean then '已暫停，不會跑'
                      else (cs->>'every') || '・最後一次 '
                           || coalesce(to_char((cs->>'last_at')::timestamptz at time zone 'Asia/Taipei', 'MM-DD HH24:MI'), '近幾天沒有紀錄') end,
      'lines', to_jsonb(v_lines));
  end loop;

  /* ── 排程 ⑲ 賽季結算與自動建季 ──────────────────────── */
  v_lines := '{}'; v_status := 'ok';
  select '下一次結算：' || rs.code || ' 在 ' || to_char(rs.ends_at at time zone 'Asia/Taipei', 'YYYY-MM-DD HH24:MI') || ' 結束後'
    into v_sum
    from rank_seasons rs
   where rs.ends_at >= now() - interval '1 hour'
     and not exists (select 1 from season_champions c where c.org_id = rs.org_id and c.season = rs.code)
   order by rs.ends_at limit 1;
  v_sum := coalesce(v_sum, '沒有排定中的賽季');

  for r in
    select rs.code, rs.ends_at from rank_seasons rs
     where rs.ends_at < now() - interval '1 hour'
       and not exists (select 1 from season_champions c where c.org_id = rs.org_id and c.season = rs.code)
  loop
    v_lines := v_lines || (r.code || ' 已經結束超過 1 小時還沒結算');
    v_status := 'bad';
  end loop;

  select count(*) into v_n from app_events where event = 'season_close_error' and created_at > now() - interval '30 days';
  if v_n > 0 then
    v_lines := v_lines || ('近 30 天結算失敗 ' || v_n || ' 次');
    v_status := 'bad';
  end if;

  if not exists (select 1 from rank_seasons where now() >= starts_at and now() < ends_at) then
    v_lines := v_lines || '現在沒有進行中的賽季（兩季之間有空檔）'::text;   -- 🔴 ::text 一定要：沒有型別的字串接在陣列後面會被當成陣列字面值而報錯
    v_status := 'bad';
  end if;

  for r in select code, ends_at from rank_seasons order by ends_at desc limit 1 loop
    v_lines := v_lines || ('已排到 ' || r.code || '（打到 '
                           || to_char((r.ends_at at time zone 'Asia/Taipei') - interval '1 second', 'YYYY-MM-DD') || '）');
    if r.ends_at < now() + interval '30 days' then
      v_lines := v_lines || '最後一季 30 天內就結束，卻還沒有下一季 —— 自動建季沒在動'::text;
      v_status := 'bad';
    end if;
  end loop;

  select count(*) into v_n from app_events where event = 'season_create_error' and created_at > now() - interval '30 days';
  if v_n > 0 then
    v_lines := v_lines || ('近 30 天自動建季失敗 ' || v_n || ' 次');
    v_status := 'bad';
  end if;

  v_items := v_items || jsonb_build_object('grp', '排程', 'key', 'season', 'title', '賽季有沒有照時間結算',
    'status', v_status, 'summary', v_sum, 'lines', to_jsonb(v_lines));

  /* ── 權限 ⑯ 檢視表 ──────────────────────────────────── */
  select count(*), coalesce(array_agg(c.relname::text order by c.relname), '{}')
    into v_n, v_lines
    from pg_class c
   where c.relnamespace = 'public'::regnamespace and c.relkind in ('v', 'm')
     and (has_table_privilege('anon', c.oid, 'SELECT') or has_table_privilege('authenticated', c.oid, 'SELECT'));
  v_items := v_items || jsonb_build_object('grp', '權限', 'key', 'views', 'title', '報表檢視表前端讀不到',
    'status', case when v_n > 0 then 'bad' else 'ok' end,
    'summary', case when v_n > 0 then v_n || ' 支檢視表前端讀得到 —— 檢視表不經過資料列權限，等於任何人都看得到'
                    else (select count(*) from pg_class where relnamespace = 'public'::regnamespace and relkind in ('v', 'm'))
                         || ' 支都讀不到' end,
    'lines', to_jsonb(v_lines));

  /* ── 權限 ⑰ 冒名的洞 ────────────────────────────────── */
  select count(*), coalesce(array_agg(x.proname::text order by x.proname), '{}')
    into v_n, v_lines
    from (select p.proname
            from pg_proc p, lateral (select pg_get_functiondef(p.oid) as d) f
           where p.pronamespace = 'public'::regnamespace and p.prokind = 'f' and p.prosecdef
             and (has_function_privilege('anon', p.oid, 'EXECUTE') or has_function_privilege('authenticated', p.oid, 'EXECUTE'))
             and pg_get_function_result(p.oid) <> 'trigger'
             and f.d !~ 'current_member_id\(\)|current_staff\(\)|\mcan\(|_api_staff_only|_tbl_(device|auth|hash)|p_token|migi_jwt'
             and pg_get_function_identity_arguments(p.oid) ~ 'p_(member|member_id|inviter|invitee|liker|blocker|opener|queue|order_id|session_id|invoice_id|team|a|b|target|buddy|blocked)\M'
             and p.proname not in ('_blocked_between', '_try_auto_seat_tx', 'has_daypass_tx', 'pos_queue_members_tx')) x;
  v_items := v_items || jsonb_build_object('grp', '權限', 'key', 'identity', 'title', '前端叫得動的函式都會問「你是誰」',
    'status', case when v_n > 0 then 'bad' else 'ok' end,
    'summary', case when v_n > 0 then v_n || ' 支前端叫得動、收別人的 id、卻沒檢查身分 —— 知道別人的 id 就能冒名'
                    else '沒有新的' end,
    'lines', to_jsonb(v_lines));

  /* ── 權限 ⑱ 預設權限 ────────────────────────────────── */
  v_items := v_items || jsonb_build_object('grp', '權限', 'key', 'defaults', 'title', '新建的東西預設前端碰不到',
    'status', case when exists (select 1 from pg_default_acl d, aclexplode(d.defaclacl) a
                                 where d.defaclrole = 'postgres'::regrole and d.defaclnamespace = 'public'::regnamespace
                                   and a.grantee in ('anon'::regrole::oid, 'authenticated'::regrole::oid))
                     or not exists (select 1 from pg_default_acl d
                                     where d.defaclrole = 'postgres'::regrole and d.defaclnamespace = 0 and d.defaclobjtype = 'f'
                                       and not exists (select 1 from aclexplode(d.defaclacl) a where a.grantee = 0))
                   then 'bad' else 'ok' end,
    'summary', case when exists (select 1 from pg_default_acl d, aclexplode(d.defaclacl) a
                                  where d.defaclrole = 'postgres'::regrole and d.defaclnamespace = 'public'::regnamespace
                                    and a.grantee in ('anon'::regrole::oid, 'authenticated'::regrole::oid))
                    then '預設又開放給前端了 —— 重跑 sql/applied/2026-09-29_預設權限改成全關.sql'
                    when not exists (select 1 from pg_default_acl d
                                      where d.defaclrole = 'postgres'::regrole and d.defaclnamespace = 0 and d.defaclobjtype = 'f'
                                        and not exists (select 1 from aclexplode(d.defaclacl) a where a.grantee = 0))
                    then '新函式又預設給所有人了 —— 重跑 sql/applied/2026-09-29_預設權限改成全關.sql'
                    else '全關：新的函式、表、檢視表要明確授權才用得到' end,
    'lines', '[]'::jsonb);

  return jsonb_build_object('at', now(), 'items', v_items);
end $$;

/* ── 串接服務：推播寄送、大頭貼同步改叫 _cron_state（排程停用、失敗、沒照時間跑都算在這兩格）；其餘照原樣 ── */
create or replace function public._integration_checks()
returns jsonb
language plpgsql stable security definer
set search_path to 'public'
as $$
declare
  v_items jsonb := '[]'::jsonb;
  v_lines text[];
  v_p jsonb := public._integration_plans();
  v_ms timestamptz := date_trunc('month', now() at time zone 'Asia/Taipei') at time zone 'Asia/Taipei';
  v_cap int; v_n int; v_prev int; v_pct int;
  v_sent int; v_fail int; v_skip int; v_wait int;
  v_ok int; v_chg int; v_err int; v_nf int; v_nopic int;
  v_last timestamptz;
  v_bad boolean;
  v_bytes bigint; v_cap_b bigint;
  cs jsonb;
begin
  /* ── LINE：推播額度（本月）──────────────────────────── */
  v_cap := (v_p->>'line_cap')::int;
  select count(*) into v_n from notification_deliveries where status = 'sent' and sent_at >= v_ms;
  select count(*) into v_prev from notification_deliveries
   where status = 'sent' and sent_at >= v_ms - interval '1 month' and sent_at < v_ms;
  v_bad := coalesce((select max(updated_at) from notification_deliveries where reason = 'quota')
                    > coalesce((select max(sent_at) from notification_deliveries where status = 'sent'), '-infinity'), false);
  v_pct := round(v_n * 100.0 / v_cap);
  v_items := v_items || jsonb_build_object('grp', 'LINE 官方帳號', 'key', 'line_quota', 'title', '推播額度（本月）',
    'status', case when v_bad then 'bad' when v_n >= v_cap * 0.8 then 'warn' else 'ok' end,
    'summary', case when v_bad then '額度用完了 —— 之後的推播都送不出去，要升方案'
                    else '已用 ' || v_n || ' / ' || v_cap || ' 則（' || (v_p->>'line_plan') || '，' || v_pct || '%）' end,
    'lines', jsonb_build_array('上個月 ' || v_prev || ' 則'));

  /* ── LINE：推播寄送（近 7 天）──────────────────────── */
  select count(*) filter (where status = 'sent'),
         count(*) filter (where status = 'failed'),
         count(*) filter (where status = 'skipped'),
         count(*) filter (where status in ('pending', 'sending'))
    into v_sent, v_fail, v_skip, v_wait
    from notification_deliveries where created_at > now() - interval '7 days';

  cs := public._cron_state('line-push-sweep');
  v_lines := array['寄送排程：' || case when (cs->>'active')::boolean
                                        then (cs->>'every') || '・最後一次 '
                                             || coalesce(to_char((cs->>'last_at')::timestamptz at time zone 'Asia/Taipei', 'MM-DD HH24:MI'), '近幾天沒有紀錄')
                                        else '停用或不見了' end];
  select v_lines || coalesce(array_agg(line order by n desc), '{}') into v_lines from (
    select case when status = 'failed' then '失敗：' else '沒送：' end
           || case reason
                when 'not_friend'        then '對方沒加好友或封鎖了官方帳號'
                when 'quota'             then '額度不足'
                when 'bad_line_id'       then '測試帳號（沒有真的 LINE）'
                when 'no_line'           then '沒綁 LINE'
                when 'member_gone'       then '會員已隱藏'
                when 'stale'             then '太晚了不補送（房取消或牌局已過）'
                when 'no_result'         then '一將都沒打完，沒有成績'
                when 'too_many_attempts' then '重試太多次'
                else coalesce(reason, '沒有原因') end
           || '　' || count(*) || ' 則' as line, count(*) as n
      from notification_deliveries
     where created_at > now() - interval '7 days' and status in ('failed', 'skipped')
     group by status, reason) x;

  v_bad := false;
  if exists (select 1 from notification_deliveries
              where status in ('pending', 'sending') and created_at < now() - interval '5 minutes'
                and coalesce(reason, '') <> 'line_busy') then
    v_lines := v_lines || '有待送的超過 5 分鐘還沒送出 —— 看 Edge Function line-push 的 Logs，或 LINE_MESSAGING_TOKEN 失效了'::text;
    v_bad := true;
  end if;
  if not (cs->>'active')::boolean then
    v_lines := v_lines || '寄送排程 line-push-sweep 不見了或被停用'::text;
    v_bad := true;
  else
    if (cs->>'fails')::int > 0 then
      v_lines := v_lines || ('寄送排程近 24 小時失敗 ' || (cs->>'fails') || ' 次，最後一次：' || coalesce(cs->>'fail_msg', '（沒有訊息）'));
      v_bad := true;
    end if;
    if (cs->>'late')::boolean then
      v_lines := v_lines || '寄送排程超過該跑的時間沒有跑 —— 可能卡住了'::text;
      v_bad := true;
    end if;
  end if;
  select count(*) into v_n from net._http_response
   where created > now() - interval '1 hour' and (status_code is null or status_code <> 200);
  if v_n > 0 then
    v_lines := v_lines || ('近 1 小時呼叫寄送程式有 ' || v_n || ' 次沒有成功');
  end if;

  v_items := v_items || jsonb_build_object('grp', 'LINE 官方帳號', 'key', 'line_push', 'title', '推播寄送（近 7 天）',
    'status', case when v_bad then 'bad' when v_fail > 0 or v_n > 0 then 'warn' else 'ok' end,
    'summary', '送出 ' || v_sent || '・失敗 ' || v_fail || '・沒送 ' || v_skip
               || case when v_wait > 0 then '・等待中 ' || v_wait else '' end,
    'lines', to_jsonb(v_lines));

  /* ── LINE：大頭貼每日同步 ───────────────────────────── */
  select max(checked_at),
         count(*) filter (where result = 'ok'         and checked_at > now() - interval '2 days'),
         count(*) filter (where changed_at > now() - interval '2 days'),
         count(*) filter (where result = 'not_friend' and checked_at > now() - interval '2 days'),
         count(*) filter (where result = 'no_picture' and checked_at > now() - interval '2 days'),
         count(*) filter (where result = 'error'      and checked_at > now() - interval '2 days')
    into v_last, v_ok, v_chg, v_nf, v_nopic, v_err
    from line_avatar_checks;

  cs := public._cron_state('line-avatar-sync');
  v_lines := array['近 2 天：不是好友 ' || v_nf || ' 位、沒有大頭貼 ' || v_nopic || ' 位'];
  v_bad := false;
  if v_err > 0 then
    v_lines := v_lines || ('查詢出錯 ' || v_err || ' 位：'
      || coalesce((select string_agg(distinct case coalesce(detail, '?')
                                         when 'bad_token' then 'LINE_MESSAGING_TOKEN 失效'
                                         when 'line_busy' then 'LINE 那邊忙，明天會再查'
                                         else coalesce(detail, '?') end, '、')
                     from line_avatar_checks where result = 'error' and checked_at > now() - interval '2 days'), '?'));
  end if;
  -- 排程有跑不代表同步有做完（排程只是呼叫 Edge Function）⇒ 兩件都看：查詢紀錄超過兩天沒更新、排程本身的狀態
  if v_last is null or v_last < now() - interval '2 days' then
    v_lines := v_lines || '超過兩天沒有查過 —— 看 Edge Function line-avatar-sync 的 Logs'::text;
    v_bad := true;
  end if;
  if not (cs->>'active')::boolean then
    v_lines := v_lines || '排程 line-avatar-sync 不見了或被停用'::text;
    v_bad := true;
  elsif (cs->>'fails')::int > 0 then
    v_lines := v_lines || ('排程近 24 小時失敗 ' || (cs->>'fails') || ' 次，最後一次：' || coalesce(cs->>'fail_msg', '（沒有訊息）'));
    v_bad := true;
  end if;
  v_items := v_items || jsonb_build_object('grp', 'LINE 官方帳號', 'key', 'line_avatar', 'title', '大頭貼每日同步',
    'status', case when v_bad then 'bad' when v_err > 0 then 'warn' else 'ok' end,
    'summary', '最後一次 ' || coalesce(to_char(v_last at time zone 'Asia/Taipei', 'MM-DD HH24:MI'), '從沒跑過')
               || '・查到 ' || v_ok || ' 位（換了網址 ' || v_chg || '）',
    'lines', to_jsonb(v_lines));

  /* ── 簡訊：驗證碼（近 30 天）───────────────────────── */
  select count(*),
         count(*) filter (where verified_at is not null),
         count(*) filter (where sms_status = 'delivered'),
         count(*) filter (where sms_status = 'failed'),
         count(*) filter (where sms_status is null or sms_status = 'sent')
    into v_sent, v_ok, v_chg, v_fail, v_wait
    from phone_otps where sent_at > now() - interval '30 days';
  select max(verified_at) into v_last from phone_otps;
  select count(*) into v_err from app_events where event = 'sms_error' and created_at > now() - interval '24 hours';

  v_lines := '{}';
  if v_sent > 0 then
    v_lines := v_lines || ('簡訊商回報：送達 ' || v_chg || '、失敗 ' || v_fail || '、沒有回報 ' || v_wait
                           || '（回報失敗不一定真的沒收到，看驗證成功的數字）');
  end if;
  select v_lines || coalesce(array_agg('近 7 天送不出去：' || d || '　×' || n), '{}') into v_lines
    from (select left(coalesce(props->>'detail', props->>'status', '沒有原因'), 80) as d, count(*) as n
            from app_events where event = 'sms_error' and created_at > now() - interval '7 days'
           group by 1 order by 2 desc limit 5) x;

  v_items := v_items || jsonb_build_object('grp', '簡訊（MAAC Go）', 'key', 'sms', 'title', '驗證碼簡訊（近 30 天）',
    'status', case when v_sent > 0 and v_ok = 0 then 'bad' when v_err > 0 then 'warn' else 'ok' end,
    'summary', case when v_sent = 0 then '近 30 天沒有寄出驗證碼'
                    when v_ok = 0 then '寄出 ' || v_sent || ' 封卻一封都沒驗證成功 —— 簡訊可能根本沒送到'
                    else '寄出 ' || v_sent || ' 封・驗證成功 ' || v_ok
                         || '・最後成功 ' || coalesce(to_char(v_last at time zone 'Asia/Taipei', 'MM-DD HH24:MI'), '—') end,
    'lines', to_jsonb(v_lines));

  /* ── Supabase：資料庫容量 ───────────────────────────── */
  v_bytes := pg_database_size(current_database());
  v_cap_b := (v_p->>'sb_db_mb')::bigint * 1024 * 1024;
  v_pct := round(v_bytes * 100.0 / v_cap_b);
  select coalesce(array_agg('最大：' || nm || '　' || pg_size_pretty(sz) order by sz desc), '{}') into v_lines
    from (select n.nspname || '.' || c.relname as nm, pg_total_relation_size(c.oid) as sz
            from pg_class c join pg_namespace n on n.oid = c.relnamespace
           where c.relkind in ('r', 'm') and n.nspname not in ('pg_catalog', 'information_schema', 'pg_toast')
           order by 2 desc limit 3) x;
  v_items := v_items || jsonb_build_object('grp', 'Supabase', 'key', 'sb_db', 'title', '資料庫容量',
    'status', case when v_pct >= 95 then 'bad' when v_pct >= 80 then 'warn' else 'ok' end,
    'summary', pg_size_pretty(v_bytes) || ' / ' || (v_p->>'sb_db_mb') || ' MB（' || (v_p->>'sb_plan') || '，' || v_pct || '%）',
    'lines', to_jsonb(v_lines));

  /* ── Supabase：檔案空間 ─────────────────────────────── */
  select coalesce(sum((metadata->>'size')::bigint), 0) into v_bytes from storage.objects;
  v_cap_b := (v_p->>'sb_storage_mb')::bigint * 1024 * 1024;
  v_pct := round(v_bytes * 100.0 / v_cap_b);
  select coalesce(array_agg(bucket_id || '　' || n || ' 個・' || pg_size_pretty(b) order by b desc), '{}') into v_lines
    from (select bucket_id, count(*) as n, coalesce(sum((metadata->>'size')::bigint), 0) as b
            from storage.objects group by bucket_id) x;
  v_items := v_items || jsonb_build_object('grp', 'Supabase', 'key', 'sb_storage', 'title', '檔案空間（照片、徽章）',
    'status', case when v_pct >= 95 then 'bad' when v_pct >= 80 then 'warn' else 'ok' end,
    'summary', pg_size_pretty(v_bytes) || ' / ' || round((v_p->>'sb_storage_mb')::numeric / 1024, 1) || ' GB（'
               || (v_p->>'sb_plan') || '，' || v_pct || '%）',
    'lines', to_jsonb(v_lines));

  return jsonb_build_object('at', now(), 'items', v_items);
end $$;

/* ── 驗證（單一 SELECT）────────────────────────────── */
select concat_ws(E'\n',
  case when (select count(*) from pg_proc where proname in ('_cron_state', '_integration_cron_jobs', '_health_checks', '_integration_checks')
                                              and pronamespace = 'public'::regnamespace) = 4
       then '✅ ① 四支各一個版本' else '🔴 ① 版本數不對' end,
  case when not has_function_privilege('anon', 'public._cron_state(text)', 'execute')
        and not has_function_privilege('authenticated', 'public._cron_state(text)', 'execute')
        and has_function_privilege('supabase_read_only_user', 'public._cron_state(text)', 'execute')
        and has_function_privilege('supabase_read_only_user', 'public._integration_cron_jobs()', 'execute')
       then '✅ ② 新的兩支前端叫不到、唯讀連線叫得到' else '🔴 ② 新函式的授權不對' end,
  -- ③ 不重複：健康檢查的排程裡沒有歸串接服務的那兩個，而且其他排程一個都沒少（期望值當場算：cron.job 總數 − 2 ＋ 賽季 1 格）
  (select case when count(*) filter (where i->>'key' in ('cron:line-push-sweep', 'cron:line-avatar-sync')) = 0
                and count(*) filter (where i->>'grp' = '排程')
                    = (select count(*) from cron.job where jobname <> all (public._integration_cron_jobs())) + 1
               then '✅ ③ 健康檢查排程 ' || count(*) filter (where i->>'grp' = '排程') || ' 格，LINE 那兩個不在裡面'
               else '🔴 ③ 健康檢查的排程格數不對' end
     from jsonb_array_elements(public._health_checks() -> 'items') i),
  -- ④ 串接服務照樣 6 格，推播寄送那一格有寫寄送排程的狀態
  (select case when count(*) = 6
                and exists (select 1 from jsonb_array_elements(public._integration_checks() -> 'items') j
                             where j->>'key' = 'line_push' and (j->'lines'->>0) like '寄送排程：%')
               then '✅ ④ 串接服務 6 格，推播寄送寫了寄送排程：'
                    || (select j->'lines'->>0 from jsonb_array_elements(public._integration_checks() -> 'items') j where j->>'key' = 'line_push')
               else '🔴 ④ 串接服務格數或寄送排程那一行不對' end
     from jsonb_array_elements(public._integration_checks() -> 'items') i),
  -- ⑤ 正對照：_cron_state 對每分鐘跑的排程要回「沒有遲到」；對不存在的排程回 exists = false
  case when (public._cron_state('line-push-sweep') ->> 'late')::boolean = false
        and (public._cron_state('沒有這個排程') ->> 'exists')::boolean = false
       then '✅ ⑤ 排程狀態判斷正常（每分鐘那支沒遲到、不存在的回不存在）' else '🔴 ⑤ _cron_state 判斷不對' end
) as "驗證";
