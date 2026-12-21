/* ============================================================
   預算頁：打平營收與安全邊際（2026-12-21，使用者看過預覽說「寫並推」）
   ------------------------------------------------------------
   預算只訂到大類，沒有細項 ⇒ 不知道哪一部分是固定、哪一部分是變動。
   ⇒ admin_fin_budget_tx 多回一個 vshare：{ 大類代碼: 變動比例 0～1 }
      ＝ 這間店（全公司時是全部）近 12 個月實際費用裡，細項設成「變動」的金額占比；
      這個大類近 12 個月沒有費用 ⇒ 改用它底下啟用中細項的「變動」個數占比。
   前端（migi-admin Budget.jsx）：
      打平營收 ＝ 每月固定費用預算 ÷（1 − 變動費用預算 ÷ 營收預算），只算有訂營收預算的月份
      安全邊際 ＝（預算營收 − 打平營收）÷ 預算營收
   簽名不變 ⇒ create or replace，授權不會掉。
   ============================================================ */

create or replace function public.admin_fin_budget_tx(p_store uuid, p_from date, p_to date)
 returns jsonb
 language plpgsql
 stable security definer
 set search_path to 'public'
as $function$
declare
  v_org uuid := public.current_org_id();
  v_from date := date_trunc('month', p_from)::date;
  v_to   date := date_trunc('month', p_to)::date;
  v_today date := (now() at time zone 'Asia/Taipei')::date;
begin
  if not public.can('finance.read') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以看預算');
  end if;
  if p_store is not null and not exists (select 1 from stores where id = p_store and org_id = v_org and deleted_at is null) then
    return jsonb_build_object('ok', false, 'reason', 'bad_store', 'message', '找不到這間門市');
  end if;
  if v_from is null or v_to is null or v_from > v_to then
    return jsonb_build_object('ok', false, 'reason', 'bad_range', 'message', '期間不對');
  end if;
  return jsonb_build_object(
    'ok', true,
    'groups', (select coalesce(jsonb_agg(jsonb_build_object('code', c.code, 'label', c.label) order by c.sort), '[]'::jsonb)
                 from fin_categories c where c.kind = 'expense' and c.is_group and c.is_active),
    -- 一個月一列：rev ＝ 營收預算（沒訂是 null）、exp ＝ { 大類代碼: 金額 }（沒訂的大類不出現）
    'months', coalesce((
      select jsonb_agg(jsonb_build_object('month', m, 'rev', rev, 'exp', exp) order by m)
        from (select l.month m,
                     sum(l.amt) filter (where l.line = 'rev') rev,
                     coalesce(jsonb_object_agg(l.line, l.amt) filter (where l.line <> 'rev'), '{}'::jsonb) exp
                from (-- 先把各店加總（全公司時同一個大類會有好幾間店）
                      select month, line, sum(amount) amt from fin_budgets
                       where org_id = v_org and (p_store is null or store_id = p_store) and month between v_from and v_to
                       group by 1, 2) l
               group by l.month) z), '[]'::jsonb),
    -- 各大類的變動比例（打平營收用）：近 12 個月實際；沒有費用就看細項設定的個數
    'vshare', (select coalesce(jsonb_object_agg(g.code, round(greatest(0, least(1, coalesce(h.vs, k.vs, 0)))::numeric, 4)), '{}'::jsonb)
                 from fin_categories g
                 left join lateral (
                   select sum(e.amount) filter (where c2.cost_behavior = 'variable') / nullif(sum(e.amount), 0) vs
                     from fin_entries e join fin_categories c2 on c2.code = e.category_code
                    where e.org_id = v_org and (p_store is null or e.store_id = p_store) and e.deleted_at is null
                      and c2.parent_code = g.code
                      and e.entry_date >= (v_today - interval '12 months')::date and e.entry_date < v_today) h on true
                 left join lateral (
                   select count(*) filter (where c3.cost_behavior = 'variable')::numeric / nullif(count(*), 0) vs
                     from fin_categories c3 where c3.parent_code = g.code and c3.is_active and not c3.is_group) k on true
                where g.kind = 'expense' and g.is_group and g.is_active),
    -- 打平上座率：這間店最近一次設定的（只給單一門市）
    'breakeven', case when p_store is not null then
                   (select rt.breakeven_occupancy from report_targets rt
                     where rt.store_id = p_store and rt.breakeven_occupancy is not null
                     order by rt.month desc limit 1) end);
end $function$;

/* ── 驗證（單一 SELECT；不用 raise）──
   ① 只有一個版本 ② 函式本體有 vshare ③ authenticated 叫得動、anon 叫不動
   ④ 用同一段算法直接算自由店：銷貨成本 1、人事 0、營運約 0.8（數字照實際，看起來合理就好） */
select
  case when (select count(*) from pg_proc where proname = 'admin_fin_budget_tx' and pronamespace = 'public'::regnamespace) = 1
       then '✅' else '🔴' end || ' ① 只有一個版本' || E'\n' ||
  case when pg_get_functiondef('public.admin_fin_budget_tx(uuid,date,date)'::regprocedure) like '%''vshare''%'
       then '✅' else '🔴' end || ' ② 有回傳 vshare' || E'\n' ||
  case when has_function_privilege('authenticated', 'public.admin_fin_budget_tx(uuid,date,date)', 'execute')
        and not has_function_privilege('anon', 'public.admin_fin_budget_tx(uuid,date,date)', 'execute')
       then '✅' else '🔴' end || ' ③ 授權：authenticated 有、anon 沒有' || E'\n' ||
  '④ 自由店各大類變動比例：' || coalesce((
    select string_agg(g.label || ' ' || coalesce(round(h.vs, 2)::text, '（沒費用）'), '、' order by g.sort)
      from fin_categories g
      left join lateral (
        select sum(e.amount) filter (where c2.cost_behavior = 'variable') / nullif(sum(e.amount), 0) vs
          from fin_entries e join fin_categories c2 on c2.code = e.category_code
         where e.deleted_at is null and c2.parent_code = g.code
           and e.store_id = (select id from stores where code = 'S01' and deleted_at is null limit 1)
           and e.entry_date >= ((now() at time zone 'Asia/Taipei')::date - interval '12 months')::date) h on true
     where g.kind = 'expense' and g.is_group and g.is_active), '🔴 算不出來') as "驗證";
