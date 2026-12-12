-- 2026-12-12 LINE 推播額度改成直接問 LINE（方案改了自己知道）
--
-- 使用者：「LINE 我現在改免費用量了，你可以偵測得到嗎」
-- 之前：上限 3,000 寫死在 _integration_plans()，降回免費的 200 則也不會知道 ⇒ 用到 200 全部送不出去，畫面還是綠的
-- 現在：寄送程式 line-push 每 3 小時（以及每次送完）問 LINE 兩個免費的介面
--         /v2/bot/message/quota              這個月的上限（免費則數＋加購上限）
--         /v2/bot/message/quota/consumption  這個月已用（含在 LINE 後台手動發的）
--       存進 line_quota_status，「串接服務」與錯誤儀表 ⑳ 都讀它
-- · 還沒問到之前先當成輕用量 200 則（寧可早提醒）
-- · 多一條提醒：照目前速度，月底前會超過上限 ⇒ 先亮黃燈（輕用量不能加購）
-- · 排程不用另外開：每分鐘那個 line-push-sweep 發現超過 3 小時沒問過就叫一次（問過就記時間，不會每分鐘叫）
-- · ⚠ 跑完還要重新部署 Edge Function line-push，數字才會真的從 LINE 來；先跑 SQL 沒關係，舊版照樣會送推播

create table if not exists public.line_quota_status (
  id         int primary key default 1 check (id = 1),
  kind       text,                 -- limited／none（LINE 回的）
  cap        int,                  -- 這個月的上限
  used       int,                  -- LINE 說這個月已用幾則（概數）
  checked_at timestamptz,          -- 最後一次問到
  asked_at   timestamptz,          -- 最後一次請寄送程式去問
  cap_since  timestamptz,          -- 上限從什麼時候變成現在這個數字
  cap_before int,                  -- 變之前是多少
  error      text
);
alter table public.line_quota_status enable row level security;   -- 0 policy：只有 DEFINER 函式讀得到
comment on table public.line_quota_status is 'LINE 官方帳號這個月的推播上限與已用則數，由 Edge Function line-push 問 LINE 之後回報；只有一列';
insert into public.line_quota_status (id) values (1) on conflict do nothing;

create or replace function public.line_quota_due_tx(p_key text)
returns boolean language sql stable security definer set search_path to 'public' as $f$
  -- 鑰匙對、而且 10 分鐘內沒問過，才要問 LINE
  select exists (select 1 from vault.decrypted_secrets where name = 'push_worker_key' and decrypted_secret = p_key)
     and exists (select 1 from line_quota_status where id = 1 and (checked_at is null or checked_at < now() - interval '10 minutes'));
$f$;

create or replace function public.line_quota_report_tx(p_key text, p_type text, p_cap int, p_used int, p_error text default null)
returns jsonb language plpgsql security definer set search_path to 'public' as $f$
begin
  if p_key is null or not exists (select 1 from vault.decrypted_secrets where name = 'push_worker_key' and decrypted_secret = p_key) then
    return jsonb_build_object('ok', false, 'reason', 'bad_key');
  end if;
  if p_error is not null then
    update line_quota_status set error = left(p_error, 300) where id = 1;
    return jsonb_build_object('ok', true);
  end if;
  update line_quota_status
     set cap_before = case when cap is not null and cap is distinct from p_cap then cap else cap_before end,
         cap_since  = case when cap is distinct from p_cap then now() else cap_since end,
         kind = p_type, cap = p_cap, used = p_used, checked_at = now(), error = null
   where id = 1;
  return jsonb_build_object('ok', true);
end $f$;
revoke execute on function public.line_quota_due_tx(text) from public, anon, authenticated;
revoke execute on function public.line_quota_report_tx(text, text, int, int, text) from public, anon, authenticated;
grant execute on function public.line_quota_due_tx(text) to service_role;
grant execute on function public.line_quota_report_tx(text, text, int, int, text) to service_role;

-- 方案：問得到就用 LINE 說的，問不到才用這裡寫的（輕用量 200）
create or replace function public._integration_plans()
returns jsonb language sql stable security definer set search_path to 'public' as $f$
  select jsonb_build_object(
    'line_plan', case when q.cap is null then '輕用量' when q.cap <= 200 then '輕用量' when q.cap <= 3000 then '中用量' else '高用量' end,
    'line_cap',  coalesce(q.cap, 200),                 -- 輕用量 200／中用量 3000／高用量 6000
    'sb_plan',   '免費方案', 'sb_db_mb', 500, 'sb_storage_mb', 1024)   -- 升付費（Pro）改成 8192／102400
    from (select 1) one left join line_quota_status q on q.id = 1 and nullif(q.cap, 0) is not null
$f$;

do $migi$
declare
  v text;
  a text;
begin
  v := pg_get_functiondef('public._integration_checks()'::regprocedure);
  if v !~ 'line_quota_status' then
    a := $a$  select count(*) into v_n from notification_deliveries where status = 'sent' and sent_at >= v_ms;$a$;
    if (length(v) - length(replace(v, a, ''))) / length(a) <> 1 then raise exception '已用則數那段對不上，沒有改'; end if;
    v := replace(v, a, a || $b$
  -- LINE 自己算的（含在 LINE 後台手動發的）＋ 問完之後又送的；跟我們自己數的取大的
  select greatest(v_n, q.used + (select count(*) from notification_deliveries where status = 'sent' and sent_at > q.checked_at))
    into v_wait from line_quota_status q where q.id = 1 and q.checked_at >= v_ms and q.used is not null;
  v_n := coalesce(v_wait, v_n);
  -- 照目前速度到月底大約幾則（月初前三天樣本太少，當成過了三天算）
  v_skip := round(v_n / greatest(extract(epoch from now() - v_ms) / 86400, 3)
                  * extract(epoch from (date_trunc('month', now() at time zone 'Asia/Taipei') + interval '1 month') at time zone 'Asia/Taipei' - v_ms) / 86400);$b$);
    a := $a$when v_n >= v_cap * 0.8 then 'warn' else 'ok' end,$a$;
    if (length(v) - length(replace(v, a, ''))) / length(a) <> 1 then raise exception '提醒那段對不上，沒有改'; end if;
    v := replace(v, a, $b$when v_n >= v_cap * 0.8 or v_skip > v_cap then 'warn' else 'ok' end,$b$);
    a := $a$jsonb_build_array('上個月 ' || v_prev || ' 則')$a$;
    if (length(v) - length(replace(v, a, ''))) / length(a) <> 1 then raise exception '明細那段對不上，沒有改'; end if;
    v := replace(v, a, $b$jsonb_build_array('上個月 ' || v_prev || ' 則', '照目前速度，這個月大約 ' || v_skip || ' 則' || case when v_skip > v_cap then ' —— 會超過上限，超過之後的推播都送不出去' else '' end)
               || (select to_jsonb(array_remove(array[
                     case when q.checked_at is null then '還沒跟 LINE 對過，先照輕用量 200 則算'
                          else '跟 LINE 對過：' || to_char(q.checked_at at time zone 'Asia/Taipei', 'MM-DD HH24:MI') end,
                     case when q.cap_before is not null and q.cap_since > now() - interval '30 days'
                          then '上限 ' || to_char(q.cap_since at time zone 'Asia/Taipei', 'MM-DD') || ' 從 ' || q.cap_before || ' 則變成 ' || q.cap || ' 則' end,
                     case when q.error is not null then '問 LINE 額度失敗：' || q.error end], null))
                     from line_quota_status q where q.id = 1)$b$);
    execute v;
  end if;

  v := pg_get_functiondef('public._push_kick()'::regprocedure);
  if v !~ 'line_quota_status' then
    a := $a$                     or (status = 'sending' and claimed_at < now() - interval '5 minutes')) then$a$;
    if (length(v) - length(replace(v, a, ''))) / length(a) <> 1 then raise exception '_push_kick 對不上，沒有改'; end if;
    v := replace(v, a, $b$                     or (status = 'sending' and claimed_at < now() - interval '5 minutes'))
     -- 沒有東西要送，但超過 3 小時沒問過 LINE 額度 ⇒ 也叫一次（先記下時間，不會每分鐘叫）
     and not exists (select 1 from line_quota_status where id = 1 and coalesce(asked_at, '-infinity') < now() - interval '3 hours') then$b$);
    a := $a$  select decrypted_secret into v_key$a$;
    if (length(v) - length(replace(v, a, ''))) / length(a) <> 1 then raise exception '_push_kick 取鑰匙那段對不上，沒有改'; end if;
    v := replace(v, a, $b$  update line_quota_status set asked_at = now() where id = 1 and coalesce(asked_at, '-infinity') < now() - interval '3 hours';
$b$ || a);
    execute v;
  end if;
end $migi$;

-- ── 行為測試（子交易，跑完退掉；不會真的去問 LINE）─────
do $t$
declare
  v_key text := (select decrypted_secret from vault.decrypted_secrets where name = 'push_worker_key');
  v_one jsonb;
  v_msg text := '';
begin
  begin
    v_msg := case when public.line_quota_report_tx('亂打的', 'limited', 1, 1)->>'reason' = 'bad_key' and not public.line_quota_due_tx('亂打的') then '✅' else '🔴' end || ' 鑰匙不對不收';
    v_msg := v_msg || '　' || case when public.line_quota_due_tx(v_key) then '✅' else '🔴' end || ' 還沒問過 ⇒ 該問';
    perform public.line_quota_report_tx(v_key, 'limited', 3000, 70);
    select i into v_one from jsonb_array_elements(public._integration_checks()->'items') i where i->>'key' = 'line_quota';
    v_msg := v_msg || '　' || case when v_one->>'summary' like '已用 %/ 3000 則（中用量%' and v_one->>'status' = 'ok' then '✅' else '🔴 ' || v_one::text end || ' LINE 說 3000 ⇒ 中用量、綠燈';
    v_msg := v_msg || '　' || case when not public.line_quota_due_tx(v_key) then '✅' else '🔴' end || ' 剛問過 ⇒ 不再問';
    perform public.line_quota_report_tx(v_key, 'limited', 200, 170);
    select i into v_one from jsonb_array_elements(public._integration_checks()->'items') i where i->>'key' = 'line_quota';
    v_msg := v_msg || '　' || case when v_one->>'summary' like '已用 170 / 200 則（輕用量%' and v_one->>'status' = 'warn' and v_one->>'lines' like '%從 3000 則變成 200 則%' then '✅' else '🔴 ' || v_one::text end || ' 變成 200、用到 170 ⇒ 輕用量、黃燈、寫出上限變了';
    raise exception 'migi_rollback';
  exception when others then
    if sqlerrm <> 'migi_rollback' then v_msg := v_msg || '　🔴 ' || sqlerrm; end if;
  end;
  perform set_config('migi.t', v_msg, true);
end $t$;

-- ── 驗證（單一 SELECT）────────────────────────────────────────
select '① 現在的推播額度' as "檢查",
       (select (i->>'status') || '　' || (i->>'summary') || '　' || (i->'lines')::text from jsonb_array_elements(public._integration_checks()->'items') i where i->>'key' = 'line_quota') as "結果"
union all
select '② 行為', coalesce(nullif(current_setting('migi.t', true), ''), '🔴 沒有訊息')
union all
select '③ 授權：只有寄送程式叫得到；唯讀連線照樣看得到儀表',
       case when has_function_privilege('service_role', 'public.line_quota_report_tx(text,text,int,int,text)', 'execute')
             and not has_function_privilege('authenticated', 'public.line_quota_report_tx(text,text,int,int,text)', 'execute')
             and not has_function_privilege('anon', 'public.line_quota_due_tx(text)', 'execute')
             and has_function_privilege('supabase_read_only_user', 'public._integration_plans()', 'execute')
             and has_function_privilege('supabase_read_only_user', 'public._integration_checks()', 'execute') then '✅' else '🔴' end
union all
select '④ 串接服務照樣 6 格、沒有壞掉的', (select case when count(*) = 6 and count(*) filter (where i->>'status' is null) = 0 then '✅ ' else '🔴 ' end || string_agg((i->>'title') || ' ' || (i->>'status'), '、')
                                             from jsonb_array_elements(public._integration_checks()->'items') i)
union all
select '⑤ 每分鐘的寄送排程接上了', case when (select prosrc from pg_proc where proname = '_push_kick' and pronamespace = 'public'::regnamespace) ~ 'line_quota_status' then '✅' else '🔴' end
order by 1;
