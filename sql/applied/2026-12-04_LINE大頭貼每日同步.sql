/* ============================================================
   LINE 大頭貼每日同步：替很久沒開 App 的會員更新大頭貼網址
   2026-12-04 · 使用者：「查大頭貼」→「照妳建議」

   起因：成績頁排行榜上有 5 位（Paul、宋、花栗鼠、Jun、𐂂𝕢𝕦𝕖𝕖𝕟𓃱 𝕢𝕦𝕖𝕖）的頭像用「LINE 大頭貼」，
         本人在 LINE 換了照片、舊網址失效，而他們 10–11 月之後沒開過 App，網址永遠不會更新
         ⇒ 近兩週 20 位客人打開成績頁都載不到那幾張（畫面退回預設熊；錯誤儀表 ① 被灌滿）。
   做法：每天由排程叫 Edge Function `line-avatar-sync`，用官方帳號查好友現在的大頭貼，有變就更新。
         · 只查：頭像用 LINE、超過一天沒開 App（有開的本人 App 自己會同步）、20 小時內沒查過的
         · 更新沿用 set_line_avatar_tx（line-login 同一支，只收 LINE 自己的 CDN 網址）
         · 鑰匙沿用 vault 的 push_worker_key（同 line-push），Edge Function 不開 Verify JWT
         · 不吃推播則數（取得好友個人資料是免費的）；沒加好友或封鎖的查不到，維持原樣
   順序：先在 Dashboard 部署 Edge Function `line-avatar-sync`，再跑這份（反過來也不會壞：排程打到不存在的函式只是 404）
   ============================================================ */

-- ── 每一位最後一次查的結果（給錯誤儀表與除錯用；前端讀不到）──
create table if not exists public.line_avatar_checks (
  member_id   uuid primary key references public.members(id),
  checked_at  timestamptz not null default now(),
  result      text not null check (result in ('ok', 'no_picture', 'not_friend', 'error')),
  detail      text,
  changed_at  timestamptz          -- 最後一次真的換了網址的時間
);
alter table public.line_avatar_checks enable row level security;
revoke all on table public.line_avatar_checks from anon, authenticated;
comment on table public.line_avatar_checks is
  'LINE 大頭貼每日同步（Edge Function line-avatar-sync）每位會員最後一次查詢的結果。0 policy，只有 DEFINER 函式碰得到。2026-12-04';

-- ── 取名單：鑰匙不對回空陣列 ──
create or replace function public.line_avatar_claim_tx(p_key text, p_limit integer default 50)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $f$
begin
  if p_key is null or not exists (select 1 from vault.decrypted_secrets
                                   where name = 'push_worker_key' and decrypted_secret = p_key) then
    return '[]'::jsonb;
  end if;

  return coalesce((
    select jsonb_agg(jsonb_build_object('member_id', x.id, 'line_user_id', x.line_user_id))
      from (select m.id, m.line_user_id
              from members m
              left join line_avatar_checks c on c.member_id = m.id
             where m.avatar_source = 'line'
               and m.deleted_at is null and m.hidden_at is null
               and m.line_user_id ~ '^U[0-9a-f]{32}$'                                    -- 測試帳號的假 id 不查
               and coalesce(m.last_app_active_at, '-infinity') < now() - interval '1 day'  -- 有開 App 的本人會自己同步
               and coalesce(c.checked_at, '-infinity') < now() - interval '20 hours'       -- 一天查一次；回報過的這一輪不會再出現
             order by c.checked_at nulls first, m.id                                       -- 沒查完的明天先查
             limit greatest(1, least(coalesce(p_limit, 50), 100))) x
  ), '[]'::jsonb);
end $f$;

-- ── 回報：ok 且網址有變才更新（沿用 set_line_avatar_tx 的網址檢查）──
create or replace function public.line_avatar_report_tx(
  p_key text, p_member_id uuid, p_result text, p_url text default null, p_detail text default null)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $f$
declare
  v_old     text;
  v_res     jsonb;
  v_changed boolean := false;
  v_result  text := p_result;
  v_detail  text := p_detail;
begin
  if p_key is null or not exists (select 1 from vault.decrypted_secrets
                                   where name = 'push_worker_key' and decrypted_secret = p_key) then
    return jsonb_build_object('ok', false, 'reason', 'bad_key');
  end if;
  if v_result is null or v_result not in ('ok', 'no_picture', 'not_friend', 'error') then
    return jsonb_build_object('ok', false, 'reason', 'bad_result');
  end if;
  if not exists (select 1 from members where id = p_member_id) then
    return jsonb_build_object('ok', false, 'reason', 'member_not_found');
  end if;

  if v_result = 'ok' then
    -- 只動頭像仍然選「LINE 大頭貼」的人：查詢期間本人改成小熊或照片的，不要蓋回去
    select avatar_url into v_old
      from members
     where id = p_member_id and avatar_source = 'line' and deleted_at is null and hidden_at is null;
    if found and v_old is distinct from p_url then
      v_res := public.set_line_avatar_tx(p_member_id, p_url);
      v_changed := coalesce((v_res ->> 'ok')::boolean, false);
      if not v_changed then
        v_result := 'error';
        v_detail := 'set_line_avatar_tx: ' || coalesce(v_res ->> 'reason', '?');
      end if;
    end if;
  end if;

  insert into line_avatar_checks (member_id, checked_at, result, detail, changed_at)
  values (p_member_id, now(), v_result, left(v_detail, 300), case when v_changed then now() end)
  on conflict (member_id) do update
     set checked_at = now(),
         result     = excluded.result,
         detail     = excluded.detail,
         changed_at = coalesce(excluded.changed_at, line_avatar_checks.changed_at);

  return jsonb_build_object('ok', true, 'changed', v_changed);
end $f$;

-- ── 排程叫 Edge Function（同 _push_kick）──
create or replace function public._line_avatar_kick()
returns void
language plpgsql
security definer
set search_path to 'public'
as $f$
declare v_key text;
begin
  select decrypted_secret into v_key from vault.decrypted_secrets where name = 'push_worker_key';
  perform net.http_post(
    url     := 'https://roksgepxxmcewlkshtzn.supabase.co/functions/v1/line-avatar-sync',
    body    := '{}'::jsonb,
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-migi-worker-key', v_key),
    timeout_milliseconds := 60000);
end $f$;

-- ── 授權：前端一律叫不到（取名單與回報只給 Edge Function 用的 service_role）──
revoke execute on function public.line_avatar_claim_tx(text, integer) from public, anon, authenticated;
revoke execute on function public.line_avatar_report_tx(text, uuid, text, text, text) from public, anon, authenticated;
revoke execute on function public._line_avatar_kick() from public, anon, authenticated;
grant  execute on function public.line_avatar_claim_tx(text, integer) to service_role;
grant  execute on function public.line_avatar_report_tx(text, uuid, text, text, text) to service_role;

-- ── 每天台北 03:10 跑一次（UTC 19:10）；同名重跑會更新，不會多一條 ──
do $$
begin
  perform cron.schedule('line-avatar-sync', '10 19 * * *', 'select public._line_avatar_kick()');
end $$;

-- ── 驗證（單一 SELECT，不 raise）────────────────────────
select
  case when exists (select 1 from pg_class c where c.oid = to_regclass('public.line_avatar_checks') and c.relrowsecurity)
       then '✅ ① 記錄表在、RLS 開著' else '🔴 ① 記錄表不在或 RLS 沒開' end
  || E'\n' ||
  case when has_function_privilege('service_role', 'public.line_avatar_claim_tx(text,integer)', 'EXECUTE')
        and has_function_privilege('service_role', 'public.line_avatar_report_tx(text,uuid,text,text,text)', 'EXECUTE')
        and not has_function_privilege('anon', 'public.line_avatar_claim_tx(text,integer)', 'EXECUTE')
        and not has_function_privilege('authenticated', 'public.line_avatar_claim_tx(text,integer)', 'EXECUTE')
        and not has_function_privilege('anon', 'public.line_avatar_report_tx(text,uuid,text,text,text)', 'EXECUTE')
        and not has_function_privilege('authenticated', 'public.line_avatar_report_tx(text,uuid,text,text,text)', 'EXECUTE')
        and not has_function_privilege('authenticated', 'public._line_avatar_kick()', 'EXECUTE')
       then '✅ ② 取名單與回報只有後端叫得動，前端（anon／登入的人）叫不到'
       else '🔴 ② 授權不對' end
  || E'\n' ||
  case when exists (select 1 from cron.job where jobname = 'line-avatar-sync' and active and schedule = '10 19 * * *')
       then '✅ ③ 排程 line-avatar-sync 每天台北 03:10' else '🔴 ③ 排程不在或時間不對' end
  || E'\n' ||
  case when public.line_avatar_claim_tx('錯的鑰匙', 10) = '[]'::jsonb
        and public.line_avatar_report_tx('錯的鑰匙', (select id from members limit 1), 'ok', 'https://profile.line-scdn.net/x') ->> 'reason' = 'bad_key'
       then '✅ ④ 鑰匙不對：名單是空的、回報被擋（負對照）' else '🔴 ④ 鑰匙不對也拿得到東西' end
  || E'\n' ||
  -- 一次名單最多 100 位；2026-12-04 符合條件的約 168 位 ⇒ 期望 100
  coalesce((select case when jsonb_array_length(public.line_avatar_claim_tx(s.decrypted_secret, 100)) > 0
                        then '✅ ⑤ 鑰匙對：拿得到名單 ' || jsonb_array_length(public.line_avatar_claim_tx(s.decrypted_secret, 100)) || ' 位（正對照，一次最多 100）'
                        else '🔴 ⑤ 鑰匙對卻拿不到任何人 —— 名單條件寫壞了' end
              from vault.decrypted_secrets s where s.name = 'push_worker_key'), '🔴 ⑤ vault 裡沒有 push_worker_key')
  as "驗證";
