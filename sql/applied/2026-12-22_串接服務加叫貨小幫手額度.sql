/* ============================================================
   串接服務加「叫貨小幫手」的推播額度
   2026-12-22 · 使用者照建議

   ── 為什麼 ──────────────────────────────────────────
   叫貨小幫手（@949hsmkj）是另一個 LINE 官方帳號、另一份免費額度（輕用量，不能加購）。
   傳到廠商群組時「群組有幾個人就算幾則」，用完了叫貨單就傳不出去 —— 而現在沒有任何地方看得到用了多少。
   ⚠ 10-16 客人那個官方帳號額度用完，四天沒有人發現，118 則通知沒送到。

   ── 怎麼做 ──────────────────────────────────────────
   ① line_quota_status 原本只准一列（id = 1，客人用的 MIGI 咪吉麻將）⇒ 放寬成 1 或 2，2 ＝ 叫貨小幫手
      · 客人那邊的兩支（line_quota_due_tx／line_quota_report_tx）只認 id = 1，不受影響
   ② order_bot_quota_report_tx：只給服務身分叫（order-bot 這支 Edge Function 傳完叫貨單後，問 LINE 這個月上限與已用，回報進 id = 2）
   ③ _order_bot_quota_item()：算串接服務「叫貨小幫手」那一列；判斷只寫在這裡
   ④ _integration_checks() 在最後 return 前加上那一列 —— 用程式換掉 return 那一行（整支 12 KB 不手抄），換不到就整份失敗
   ⚠ Edge Function order-bot 要重新部署才會開始回報（程式在 supabase/functions/order-bot/index.ts）；
     部署之前這一列寫「這個月還沒跟 LINE 對過」，不會亮燈
   ============================================================ */

-- ① 放寬只准一列的限制
alter table public.line_quota_status drop constraint if exists line_quota_status_id_check;
alter table public.line_quota_status add constraint line_quota_status_id_check check (id in (1, 2));
comment on table public.line_quota_status is 'LINE 官方帳號這個月的推播上限與已用則數（問 LINE 來的）。id 1 ＝ MIGI 咪吉麻將（客人用），2 ＝ 叫貨小幫手';
insert into public.line_quota_status (id) values (2) on conflict (id) do nothing;

-- ② 叫貨小幫手回報額度（只給服務身分）
create or replace function public.order_bot_quota_report_tx(p_type text, p_cap integer, p_used integer, p_error text default null)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
begin
  if p_error is not null then
    update line_quota_status set error = left(p_error, 300) where id = 2;
    return jsonb_build_object('ok', true);
  end if;
  update line_quota_status
     set cap_before = case when cap is not null and cap is distinct from p_cap then cap else cap_before end,
         cap_since  = case when cap is distinct from p_cap then now() else cap_since end,
         kind = p_type, cap = p_cap, used = p_used, checked_at = now(), error = null
   where id = 2;
  return jsonb_build_object('ok', true);
end $function$;
revoke execute on function public.order_bot_quota_report_tx(text, integer, integer, text) from public;
revoke execute on function public.order_bot_quota_report_tx(text, integer, integer, text) from anon, authenticated;
grant  execute on function public.order_bot_quota_report_tx(text, integer, integer, text) to service_role;

-- ③ 串接服務「叫貨小幫手」那一列
create or replace function public._order_bot_quota_item()
 returns jsonb
 language sql
 stable security definer
 set search_path to 'public'
as $function$
  select jsonb_build_object('grp', '叫貨小幫手', 'key', 'order_bot_quota', 'title', '推播額度（本月）',
    'status', case when q.checked_at is null or q.checked_at < ms.m or q.cap is null or q.cap = 0 then 'ok'
                   when q.used >= q.cap then 'bad'
                   when q.used >= q.cap * 0.8 then 'warn' else 'ok' end,
    'summary', case when q.checked_at is null or q.checked_at < ms.m then '這個月還沒傳過叫貨單'
                    when q.cap is null or q.cap = 0 then '已用 ' || coalesce(q.used, 0) || ' 則（沒有上限）'
                    when q.used >= q.cap then '額度用完了 —— 叫貨單傳不進群組，先用「複製給廠商」'
                    else '已用 ' || q.used || ' / ' || q.cap || ' 則（' || round(q.used * 100.0 / q.cap) || '%）' end,
    'lines', to_jsonb(array_remove(array[
               '傳到群組時，群組有幾個人就算幾則；跟客人用的官方帳號分開算',
               case when q.checked_at is not null then '跟 LINE 對過：' || to_char(q.checked_at at time zone 'Asia/Taipei', 'MM-DD HH24:MI') end,
               case when q.error is not null then '問 LINE 額度失敗：' || q.error end], null)))
    from line_quota_status q,
         (select date_trunc('month', now() at time zone 'Asia/Taipei') at time zone 'Asia/Taipei' as m) ms
   where q.id = 2
$function$;
revoke execute on function public._order_bot_quota_item() from public;
revoke execute on function public._order_bot_quota_item() from anon, authenticated;

-- ④ 串接服務最後加上這一列（換掉 return 那一行；已經加過就不動）
do $$
declare
  v_old text := pg_get_functiondef('public._integration_checks'::regproc);
  v_new text;
begin
  if v_old ~ '_order_bot_quota_item' then return; end if;
  v_new := replace(v_old,
    'return jsonb_build_object(''at'', now(), ''items'', v_items);',
    'v_items := v_items || coalesce(public._order_bot_quota_item(), ''[]''::jsonb);   -- 2026-12-22 叫貨小幫手
  return jsonb_build_object(''at'', now(), ''items'', v_items);');
  if v_new = v_old then raise exception '找不到 _integration_checks 最後 return 那一行，整份不跑'; end if;
  execute v_new;
end $$;

/* ── 驗證（單一 SELECT）── */
select
  case when (select pg_get_constraintdef(oid) from pg_constraint where conname = 'line_quota_status_id_check') ~ '1, 2'
       then '✅' else '🔴' end || ' ① 額度表准兩列' || E'\n' ||
  case when exists (select 1 from line_quota_status where id = 2) then '✅' else '🔴' end || ' ① 叫貨小幫手那一列在' || E'\n' ||
  case when not has_function_privilege('authenticated', 'public.order_bot_quota_report_tx(text, integer, integer, text)', 'execute')
        and not has_function_privilege('anon', 'public.order_bot_quota_report_tx(text, integer, integer, text)', 'execute')
        and has_function_privilege('service_role', 'public.order_bot_quota_report_tx(text, integer, integer, text)', 'execute')
       then '✅' else '🔴' end || ' ② 回報只有服務身分叫得動' || E'\n' ||
  case when pg_get_functiondef('public._integration_checks'::regproc) ~ '_order_bot_quota_item'
       then '✅' else '🔴' end || ' ④ 串接服務接上了' || E'\n' ||
  coalesce((select '✅ ④ 串接服務現在有 ' || jsonb_array_length(x -> 'items') || ' 列，叫貨小幫手：'
                   || (select i->>'summary' from jsonb_array_elements(x -> 'items') i where i->>'key' = 'order_bot_quota')
              from (select public._integration_checks() as x) t), '🔴 ④ 串接服務算不出來') || E'\n' ||
  case when (select count(*) from jsonb_array_elements(public._integration_checks() -> 'items') i where i->>'key' = 'line_quota') = 1
       then '✅' else '🔴' end || ' ⑤ 客人那個官方帳號的額度那一列照舊在'
  as "驗證";
