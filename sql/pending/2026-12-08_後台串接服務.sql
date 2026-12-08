/* ============================================================
   後台「串接服務」（2026-12-08 使用者：「開始做後台串接」）

   ── 分工（12-07 拍板）──────────────────────────────────
   健康檢查  系統自己的狀況：錯誤、排程、權限          ← _health_checks（12-08 上線）
   串接服務  外部服務的額度與狀況                      ← 這一份
   首頁      只放這兩頁的紅燈，點了跳過去

   ── 同一件事只算一次 ────────────────────────────────────
   錯誤儀表的 ⑩ 簡訊、⑳ LINE 推播、㉕ 大頭貼同步之後改讀 _integration_checks()，
   跟後台這一頁講同一件事（同 _health_checks 的做法）。
   · _integration_checks()   前端叫不到；另外授權給唯讀 MCP 的身分，錯誤儀表才叫得動
   · admin_integrations_tx() 後台叫的：can('ops.read') 才給
   · _integration_plans()    🔴 方案上限只寫在這裡：LINE 升方案、Supabase 升付費，改這一支就好
                              （LINE 原本寫在錯誤儀表 ⑳ 的 k.cap；Supabase 依《資料架構基石規範》記的「免費版」）

   ── 每一格 ─────────────────────────────────────────────
   LINE 官方帳號
     推播額度（本月）  已送幾則 ／ 方案上限；80% 留意；最後一次「額度不足」晚於最後一次成功送出 ＝ 要處理
                       ⚠ LINE 的月份照日本時間歸零，這裡用台北月初，月初那一小時會差一點
     推播寄送          近 7 天送出／失敗／沒送的原因；待送超過 5 分鐘、或寄送排程不見了 ＝ 要處理
     大頭貼每日同步    最後一次、查到幾位；超過兩天沒跑或排程不見了 ＝ 要處理
   簡訊（MAAC Go）
     驗證碼簡訊        近 30 天寄出幾封、幾封驗證成功；有寄出卻一封都沒成功 ＝ 要處理
                       ⚠ 簡訊商回報「失敗」不一定真的沒收到（11-20 查過：失敗的 9 封有 8 封幾秒內就驗證成功），
                         所以只把它列出來，不拿它亮燈
   Supabase
     資料庫容量、檔案空間  用量 ／ 方案上限；80% 留意、95% 要處理

   回傳 { at, items: [ { grp, key, title, status, summary, lines[] } ] }（跟健康檢查同一種形狀，畫面共用）
   ============================================================ */

create or replace function public._integration_plans()
returns jsonb
language sql immutable
set search_path to 'public'
as $$
  select jsonb_build_object(
    'line_plan', '中用量',   'line_cap', 3000,          -- 2026-10-21 升中用量（輕用量 200／中用量 3000／高用量 6000）
    'sb_plan',   '免費方案', 'sb_db_mb', 500, 'sb_storage_mb', 1024)   -- 升付費（Pro）改成 8192／102400
$$;

revoke execute on function public._integration_plans() from public, anon, authenticated;
grant execute on function public._integration_plans() to supabase_read_only_user;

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
  v_bad boolean; v_warn boolean;
  v_bytes bigint; v_cap_b bigint;
  v_status text; v_sum text;
begin
  /* ── LINE：推播額度（本月）──────────────────────────── */
  v_cap := (v_p->>'line_cap')::int;
  select count(*) into v_n from notification_deliveries where status = 'sent' and sent_at >= v_ms;
  select count(*) into v_prev from notification_deliveries
   where status = 'sent' and sent_at >= v_ms - interval '1 month' and sent_at < v_ms;
  -- 只看「最後一次額度不足」有沒有晚於「最後一次成功送出」：晚於 ＝ 現在還送不出去（10-21 從儀表 ⑳ 搬來）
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

  select coalesce(array_agg(line order by n desc), '{}') into v_lines from (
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
     group by status, reason) s;

  v_bad := false;
  if exists (select 1 from notification_deliveries
              where status in ('pending', 'sending') and created_at < now() - interval '5 minutes'
                and coalesce(reason, '') <> 'line_busy') then
    v_lines := v_lines || '有待送的超過 5 分鐘還沒送出 —— 看 Edge Function line-push 的 Logs，或 LINE_MESSAGING_TOKEN 失效了'::text;
    v_bad := true;
  end if;
  if not exists (select 1 from cron.job where jobname = 'line-push-sweep' and active) then
    v_lines := v_lines || '寄送排程 line-push-sweep 不見了或被停用'::text;
    v_bad := true;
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
  if v_last is null or v_last < now() - interval '2 days' then
    v_lines := v_lines || '超過兩天沒有跑 —— 看 Edge Function line-avatar-sync 的 Logs'::text;
    v_bad := true;
  end if;
  if not exists (select 1 from cron.job where jobname = 'line-avatar-sync' and active) then
    v_lines := v_lines || '排程 line-avatar-sync 不見了或被停用'::text;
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
           group by 1 order by 2 desc limit 5) s;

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
           order by 2 desc limit 3) s;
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
            from storage.objects group by bucket_id) s;
  v_items := v_items || jsonb_build_object('grp', 'Supabase', 'key', 'sb_storage', 'title', '檔案空間（照片、徽章）',
    'status', case when v_pct >= 95 then 'bad' when v_pct >= 80 then 'warn' else 'ok' end,
    'summary', pg_size_pretty(v_bytes) || ' / ' || round((v_p->>'sb_storage_mb')::numeric / 1024, 1) || ' GB（'
               || (v_p->>'sb_plan') || '，' || v_pct || '%）',
    'lines', to_jsonb(v_lines));

  return jsonb_build_object('at', now(), 'items', v_items);
end $$;

revoke execute on function public._integration_checks() from public, anon, authenticated;
grant execute on function public._integration_checks() to supabase_read_only_user;

create or replace function public.admin_integrations_tx()
returns jsonb
language plpgsql stable security definer
set search_path to 'public'
as $$
begin
  if not public.can('ops.read') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部看得到串接服務');
  end if;
  return jsonb_build_object('ok', true) || public._integration_checks();
end $$;

revoke execute on function public.admin_integrations_tx() from public, anon;
grant execute on function public.admin_integrations_tx() to authenticated;

/* ── 驗證（單一 SELECT）────────────────────────────── */
select concat_ws(E'\n',
  case when (select count(*) from pg_proc where proname in ('_integration_plans', '_integration_checks', 'admin_integrations_tx')
                                              and pronamespace = 'public'::regnamespace) = 3
       then '✅ ① 三支各一個版本' else '🔴 ① 版本數不對' end,
  case when not has_function_privilege('anon', 'public._integration_checks()', 'execute')
        and not has_function_privilege('authenticated', 'public._integration_checks()', 'execute')
        and has_function_privilege('supabase_read_only_user', 'public._integration_checks()', 'execute')
        and has_function_privilege('supabase_read_only_user', 'public._integration_plans()', 'execute')
       then '✅ ② 核心前端叫不到、唯讀連線叫得到' else '🔴 ② 核心的授權不對' end,
  case when has_function_privilege('authenticated', 'public.admin_integrations_tx()', 'execute')
        and not has_function_privilege('anon', 'public.admin_integrations_tx()', 'execute')
       then '✅ ③ 後台那支登入的人叫得動、anon 叫不動' else '🔴 ③ admin_integrations_tx 授權不對' end,
  -- ④ 正對照：真的跑一次，六格都要有，狀態都合法
  (select case when count(*) = 6
                and count(*) filter (where i->>'status' not in ('bad', 'warn', 'ok', 'off') or i->>'status' is null) = 0
               then '✅ ④ 跑得出 6 格：' || string_agg(i->>'title' || ' ' || (i->>'status'), '、')
               else '🔴 ④ 格數或狀態不對：' || left(jsonb_agg(i->>'key' || '=' || coalesce(i->>'status', 'null'))::text, 300) end
     from jsonb_array_elements(public._integration_checks() -> 'items') i),
  -- ⑤ 本月則數跟獨立算一次的對得上（期望值當場算，不抄）
  (select case when (select i->>'summary' from jsonb_array_elements(public._integration_checks() -> 'items') i where i->>'key' = 'line_quota')
                    like '%已用 ' || count(*) || ' / %'
                 or (select i->>'status' from jsonb_array_elements(public._integration_checks() -> 'items') i where i->>'key' = 'line_quota') = 'bad'
               then '✅ ⑤ 本月推播 ' || count(*) || ' 則，兩邊對得上' else '🔴 ⑤ 本月推播則數對不上' end
     from notification_deliveries
    where status = 'sent' and sent_at >= date_trunc('month', now() at time zone 'Asia/Taipei') at time zone 'Asia/Taipei'),
  -- ⑥ 擋牆：SQL Editor 的身分不是總部 ⇒ 應該回 forbidden
  case when public.admin_integrations_tx() ->> 'reason' = 'forbidden'
       then '✅ ⑥ 沒有總部權限的身分被擋下' else '🔴 ⑥ 沒有權限也拿得到' end
) as "驗證";
