/* ============================================================
   後台「健康檢查」（2026-12-07 使用者：「做健康檢查」）

   ── 分工（12-07 使用者照建議拍板）────────────────────────
   健康檢查  系統自己的狀況：錯誤、排程、權限          ← 這一份
   串接服務  外部服務的額度與到期（LINE、簡訊、金鑰）   ← 還沒做，錯誤儀表 ⑩⑳㉕
   首頁      只放這兩頁的紅燈，點了跳過去

   ── 為什麼收成一支共用核心 ───────────────────────────────
   🔴 同一個檢查不可以寫兩份：錯誤儀表（我每次開對話跑）與後台這一頁（給人看）
     都叫 _health_checks() —— 儀表的 ①②⑯⑰⑱⑲ 之後改成讀它。
   · _health_checks()   前端叫不到；另外授權給唯讀 MCP 的身分（supabase_read_only_user），
                        錯誤儀表才叫得動。它只讀不寫，而那個連線是唯讀交易，就算有人改壞了也寫不進去
   · admin_health_tx()  後台叫的：can('ops.read') 才給（錯誤訊息裡有網址與會員看得到的內容）

   ── 回傳 ───────────────────────────────────────────────
   { at, items: [ { grp, key, title, status, summary, lines[] } ] }
   status：bad（要處理）／warn（留意）／ok／off（刻意停用）

   ── 每一格的來由（原本寫在錯誤儀表，搬過來）──────────────
   錯誤  ① 近 7 天的錯誤：後綴比對 %_error（第四端出現不用改）；濾掉開發期 HMR 噪音
          （is not defined／before initial）；訊息依序讀 message、msg、error、fn、url、detail ——
          少讀一個就會出現一排「沒有訊息」。刻意不過濾已知無害的（LINE CDN、過期頭像），
          真的出事時才看得到
        ② 埋點有沒有在收：零筆不是「沒有問題」，是埋點自己壞了（CHECK 擋下就靜默消失）
   排程  每一個 pg_cron 排程：停用 ＝ off；近 24 小時有失敗 ＝ bad；超過兩倍間隔又 10 分鐘沒跑 ＝ bad。
          🔴 job_run_details 有 20 萬筆而且只有 runid 有索引 ⇒ 只看最近一萬筆（約四天，涵蓋每天一次的排程）
        ⑲ 賽季結算與自動建季：壞掉的症狀是「什麼都沒發生」
   權限  ⑯ 檢視表前端讀不讀得到（檢視表繞過 RLS）
        ⑰ 前端叫得動、收「指定人」參數、卻沒有身分檢查的函式（冒名的洞）
        ⑱ 新建東西的預設權限還是全關嗎
   ============================================================ */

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
  v_floor bigint;
  v_every interval; v_late boolean;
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

  /* ── 排程：每一個 pg_cron ────────────────────────────── */
  select coalesce(max(runid), 0) - 10000 into v_floor from cron.job_run_details;
  for r in
    select j.jobname, j.schedule, j.active,
           max(d.start_time) as last_at,
           count(*) filter (where d.status = 'failed' and d.start_time > now() - interval '24 hours') as fails,
           (array_agg(left(d.return_message, 120) order by d.start_time desc)
              filter (where d.status = 'failed' and d.start_time > now() - interval '24 hours'))[1] as fail_msg
      from cron.job j
      left join cron.job_run_details d on d.jobid = j.jobid and d.runid > v_floor
     group by j.jobid, j.jobname, j.schedule, j.active
     order by j.jobname
  loop
    v_every := case when r.schedule ~ '^\*\s+\*\s+\*\s+\*\s+\*$' then interval '1 minute'
                    when r.schedule ~ '^\*/\d+\s' then make_interval(mins => substring(r.schedule from '^\*/(\d+)')::int)
                    when r.schedule ~ '^\d+\s+\*/\d+\s' then make_interval(hours => substring(r.schedule from '^\d+\s+\*/(\d+)')::int)
                    else interval '1 day' end;
    v_late := r.last_at is null or r.last_at < now() - (v_every * 2 + interval '10 minutes');
    v_lines := '{}';
    if r.active and r.fails > 0 then
      v_lines := v_lines || ('近 24 小時失敗 ' || r.fails || ' 次，最後一次：' || coalesce(r.fail_msg, '（沒有訊息）'));
    end if;
    if r.active and v_late then
      v_lines := v_lines || ('超過該跑的時間沒有跑 —— 排程可能卡住了（排程設定 ' || r.schedule || '）');
    end if;
    v_items := v_items || jsonb_build_object('grp', '排程', 'key', 'cron:' || r.jobname,
      'title', case r.jobname
                 when 'auto-seat-matched'       then '配桌湊滿自動帶桌'
                 when 'migi_sweep_expired'      then '過期配桌收尾'
                 when 'cleanup-empty-sessions'  then '空桌回收'
                 when 'friendly-sweep'          then '好友練習賽收尾'
                 when 'season-close'            then '賽季結算'
                 when 'line-push-sweep'         then 'LINE 推播寄送'
                 when 'line-avatar-sync'        then 'LINE 大頭貼同步'
                 when 'daily-report'            then 'LINE 日報'
                 when 'daily-wallet-audit'      then '錢包每日對帳'
                 when 'gen-recurring-instances' then '固定牌局產生'
                 when 'team-leader-handover'    then '牌咖團團長交接'
                 else r.jobname end,
      'status', case when not r.active then 'off'
                     when r.fails > 0 or v_late then 'bad'
                     else 'ok' end,
      'summary', case when not r.active then '已暫停，不會跑'
                      else case when v_every = interval '1 minute' then '每分鐘'
                                when v_every < interval '1 hour' then '每 ' || extract(epoch from v_every)::int / 60 || ' 分鐘'
                                when v_every < interval '1 day' then '每 ' || extract(epoch from v_every)::int / 3600 || ' 小時'
                                else '每天' end
                           || '・最後一次 ' || coalesce(to_char(r.last_at at time zone 'Asia/Taipei', 'MM-DD HH24:MI'), '近幾天沒有紀錄') end,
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

revoke execute on function public._health_checks() from public, anon, authenticated;
grant execute on function public._health_checks() to supabase_read_only_user;

create or replace function public.admin_health_tx()
returns jsonb
language plpgsql stable security definer
set search_path to 'public'
as $$
begin
  if not public.can('ops.read') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部看得到健康檢查');
  end if;
  return jsonb_build_object('ok', true) || public._health_checks();
end $$;

revoke execute on function public.admin_health_tx() from public, anon;
grant execute on function public.admin_health_tx() to authenticated;

/* ── 驗證（單一 SELECT）────────────────────────────── */
select concat_ws(E'\n',
  case when (select count(*) from pg_proc where proname in ('_health_checks', 'admin_health_tx') and pronamespace = 'public'::regnamespace) = 2
       then '✅ ① 兩支各一個版本' else '🔴 ① 版本數不對' end,
  case when not has_function_privilege('anon', 'public._health_checks()', 'execute')
        and not has_function_privilege('authenticated', 'public._health_checks()', 'execute')
        and has_function_privilege('supabase_read_only_user', 'public._health_checks()', 'execute')
       then '✅ ② 核心前端叫不到、唯讀連線叫得到' else '🔴 ② 核心的授權不對' end,
  case when has_function_privilege('authenticated', 'public.admin_health_tx()', 'execute')
        and not has_function_privilege('anon', 'public.admin_health_tx()', 'execute')
       then '✅ ③ 後台那支登入的人叫得動、anon 叫不動' else '🔴 ③ admin_health_tx 授權不對' end,
  -- ④ 正對照：真的跑一次，三組都要有東西、每一格都有狀態；排程數要等於 cron.job 的數量
  (select case when count(*) filter (where i->>'grp' = '錯誤') = 2
                and count(*) filter (where i->>'grp' = '排程') = (select count(*) from cron.job) + 1
                and count(*) filter (where i->>'grp' = '權限') = 3
                and count(*) filter (where i->>'status' not in ('bad', 'warn', 'ok', 'off') or i->>'status' is null) = 0
               then '✅ ④ 跑得出 ' || count(*) || ' 格（錯誤 2、排程 ' || (select count(*) from cron.job) || '＋1、權限 3），要處理的 '
                    || count(*) filter (where i->>'status' = 'bad') || ' 格'
               else '🔴 ④ 格數或狀態不對：' || left(jsonb_agg(i->>'key' || '=' || coalesce(i->>'status', 'null'))::text, 300) end
     from jsonb_array_elements(public._health_checks() -> 'items') i),
  -- ⑤ 擋牆：SQL Editor 的身分不是總部 ⇒ 應該回 forbidden
  case when public.admin_health_tx() ->> 'reason' = 'forbidden'
       then '✅ ⑤ 沒有總部權限的身分被擋下' else '🔴 ⑤ 沒有權限也拿得到' end
) as "驗證";
