/* ============================================================
   預算（2026-12-21，使用者：「營運目標放在系統很怪」→ 查過 QuickBooks、Xero、NetSuite、Restaurant365 →
        「為什麼要以後」→ 範圍選「營收＋六個大類」、頁名選「預算」）

   ── 做什麼 ──────────────────────────────────────────
   · fin_budgets：每間店、每個月、每一行一個金額。行 ＝ 'rev'（營收）或費用大類代碼（grp_cogs、grp_labor…）
     折舊與攤提不訂預算（照財產清冊算，比較時直接用實際那個數）
   · 營運目標的「本月營收目標」搬進來（report_targets.revenue_target 刪掉）—— 同一個數字只能有一份
     ⚠ 2026-12-21 查過 report_targets 0 列 ⇒ 沒有資料要搬
     兩平上座率照舊留在 report_targets（不是預算，是一條線）
   · _ops_report_core（首頁、報表、LINE 日報的「本月目標」）與 admin_set_report_target_tx 改讀／寫 fin_budgets
     兩支都只換那一行，其餘一字不動（_ops_report_core 很長，用 replace 改，找不到那一行就整份失敗）
   · admin_fin_budget_tx（讀）／admin_fin_budget_save_tx（存）：新的「預算」頁與每月損益「比預算」用

   ── 權限 ────────────────────────────────────────────
   讀 can('finance.read')、存 can('target.write')（都是總部與老闆）；表 RLS 開、0 policy
   ⚠ 2026-09-29 起新建的函式預設全關 ⇒ 兩支新函式要 grant authenticated

   ── 驗證：單一 SELECT，不 raise（硬規則 1.8）
   ============================================================ */

-- ① 表
create table if not exists public.fin_budgets (
  org_id     uuid not null references public.orgs(id),
  store_id   uuid not null references public.stores(id),
  month      date not null check (month = date_trunc('month', month)::date),
  line       text not null check (line = 'rev' or line like 'grp\_%'),
  amount     bigint not null check (amount >= 0),
  updated_by_staff_id uuid references public.staff(id),
  updated_at timestamptz not null default now(),
  primary key (store_id, month, line)
);
comment on table public.fin_budgets is '預算：每間店、每個月、每一行一個金額。行 ＝ rev（營收）或費用大類代碼。折舊與攤提不訂預算（比較時用實際）。2026-12-21';
alter table public.fin_budgets enable row level security;

-- ② 營收目標搬進來（12-21 是 0 列；照寫，萬一有人在這之前存了一筆）
insert into public.fin_budgets (org_id, store_id, month, line, amount, updated_by_staff_id, updated_at)
select rt.org_id, rt.store_id, rt.month, 'rev', rt.revenue_target, rt.updated_by_staff_id, rt.updated_at
  from public.report_targets rt
 where rt.revenue_target is not null
on conflict (store_id, month, line) do nothing;

-- ③ 舊的存目標函式：簽名不變（舊畫面照樣能存），營收寫進 fin_budgets、兩平線照舊寫 report_targets
create or replace function public.admin_set_report_target_tx(p_store uuid, p_month date, p_revenue_target bigint, p_breakeven numeric)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare v_org uuid := public.current_org_id(); v_m date := date_trunc('month', p_month)::date;
        v_staff uuid := (select staff_id from public.current_staff());
begin
  if not public.can('target.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以設定目標');
  end if;
  if not exists (select 1 from stores where id = p_store and org_id = v_org and deleted_at is null) then
    return jsonb_build_object('ok', false, 'reason', 'bad_store', 'message', '找不到這間門市');
  end if;
  if p_revenue_target is not null and p_revenue_target < 0 then
    return jsonb_build_object('ok', false, 'reason', 'bad_target', 'message', '營收目標不能是負的');
  end if;
  if p_breakeven is not null and (p_breakeven <= 0 or p_breakeven > 1) then
    return jsonb_build_object('ok', false, 'reason', 'bad_breakeven', 'message', '兩平上座率要在 0% 到 100% 之間');
  end if;
  -- 營收目標 ＝ 那個月的營收預算（2026-12-21 起只有 fin_budgets 一份）
  if p_revenue_target is null then
    delete from fin_budgets where store_id = p_store and month = v_m and line = 'rev';
  else
    insert into fin_budgets (org_id, store_id, month, line, amount, updated_by_staff_id, updated_at)
    values (v_org, p_store, v_m, 'rev', p_revenue_target, v_staff, now())
    on conflict (store_id, month, line) do update
       set amount = excluded.amount, updated_by_staff_id = excluded.updated_by_staff_id, updated_at = now();
  end if;
  insert into report_targets (org_id, store_id, month, breakeven_occupancy, updated_by_staff_id, updated_at)
  values (v_org, p_store, v_m, p_breakeven, v_staff, now())
  on conflict (store_id, month) do update
     set breakeven_occupancy = excluded.breakeven_occupancy,
         updated_by_staff_id = excluded.updated_by_staff_id, updated_at = now();
  return jsonb_build_object('ok', true);
end $function$;

-- ④ 報表核心：只換「本月營收目標」那一行
do $$
declare
  v_def text := pg_get_functiondef('public._ops_report_core(uuid, date, date, uuid)'::regprocedure);
  v_old text := '(select rt.revenue_target from report_targets rt where rt.store_id = rs.id and rt.month = v_month_start) rev';
  v_new text := '(select b.amount from fin_budgets b where b.store_id = rs.id and b.month = v_month_start and b.line = ''rev'') rev';
begin
  if position(v_old in v_def) = 0 then
    raise exception '_ops_report_core 找不到要換的那一行（線上版本跟預期不同），整份不執行';
  end if;
  execute replace(v_def, v_old, v_new);
end $$;

-- ⑤ 舊欄位刪掉：營收目標從此只在 fin_budgets
alter table public.report_targets drop column if exists revenue_target;

-- ⑥ 讀預算：p_store 為 null ＝ 全部門市加總（每月損益選「全公司」時用）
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
    -- 兩平上座率：這間店最近一次設定的（只給單一門市）
    'breakeven', case when p_store is not null then
                   (select rt.breakeven_occupancy from report_targets rt
                     where rt.store_id = p_store and rt.breakeven_occupancy is not null
                     order by rt.month desc limit 1) end);
end $function$;

-- ⑦ 存預算：cells ＝ [{ month:'YYYY-MM-01', line:'rev'|大類代碼, amount: 數字 或 null（null ＝ 刪掉這一格）}]
--    p_breakeven 有給就設成這個月起的兩平上座率（0～1）
create or replace function public.admin_fin_budget_save_tx(p_store uuid, p_cells jsonb, p_breakeven numeric default null)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare
  v_org uuid := public.current_org_id();
  v_staff uuid := (select staff_id from public.current_staff());
  v_cell jsonb; v_m date; v_line text; v_amt bigint; v_n int := 0;
begin
  if not public.can('target.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以設定預算');
  end if;
  if not exists (select 1 from stores where id = p_store and org_id = v_org and deleted_at is null) then
    return jsonb_build_object('ok', false, 'reason', 'bad_store', 'message', '找不到這間門市');
  end if;
  if p_breakeven is not null and (p_breakeven <= 0 or p_breakeven > 1) then
    return jsonb_build_object('ok', false, 'reason', 'bad_breakeven', 'message', '兩平上座率要在 0% 到 100% 之間');
  end if;
  for v_cell in select * from jsonb_array_elements(coalesce(p_cells, '[]'::jsonb)) loop
    v_m := date_trunc('month', (v_cell->>'month')::date)::date;
    v_line := v_cell->>'line';
    if v_m is null then
      return jsonb_build_object('ok', false, 'reason', 'bad_month', 'message', '月份不對');
    end if;
    if v_line is null or not (v_line = 'rev' or exists (select 1 from fin_categories c
                                                         where c.code = v_line and c.kind = 'expense' and c.is_group)) then
      return jsonb_build_object('ok', false, 'reason', 'bad_line', 'message', '只能訂營收與費用大類的預算');
    end if;
    if v_cell->'amount' is null or jsonb_typeof(v_cell->'amount') = 'null' then
      delete from fin_budgets where store_id = p_store and month = v_m and line = v_line;
    else
      v_amt := round((v_cell->>'amount')::numeric);
      if v_amt < 0 then
        return jsonb_build_object('ok', false, 'reason', 'bad_amount', 'message', '預算不能是負的');
      end if;
      insert into fin_budgets (org_id, store_id, month, line, amount, updated_by_staff_id, updated_at)
      values (v_org, p_store, v_m, v_line, v_amt, v_staff, now())
      on conflict (store_id, month, line) do update
         set amount = excluded.amount, updated_by_staff_id = excluded.updated_by_staff_id, updated_at = now();
    end if;
    v_n := v_n + 1;
  end loop;
  if p_breakeven is not null then
    insert into report_targets (org_id, store_id, month, breakeven_occupancy, updated_by_staff_id, updated_at)
    values (v_org, p_store, date_trunc('month', (now() at time zone 'Asia/Taipei'))::date, p_breakeven, v_staff, now())
    on conflict (store_id, month) do update
       set breakeven_occupancy = excluded.breakeven_occupancy,
           updated_by_staff_id = excluded.updated_by_staff_id, updated_at = now();
  end if;
  return jsonb_build_object('ok', true, 'saved', v_n);
end $function$;

grant execute on function public.admin_fin_budget_tx(uuid, date, date) to authenticated;
grant execute on function public.admin_fin_budget_save_tx(uuid, jsonb, numeric) to authenticated;

-- ── 驗證（單一 SELECT）──────────────────────────────
select
  (select case when to_regclass('public.fin_budgets') is not null
               and (select relrowsecurity from pg_class where oid = 'public.fin_budgets'::regclass)
               and not exists (select 1 from pg_policies where tablename = 'fin_budgets')
          then '✅' else '🔴' end) || ' ① fin_budgets 在、RLS 開、0 policy' as "①",
  (select case when not exists (select 1 from information_schema.columns
                                 where table_schema = 'public' and table_name = 'report_targets' and column_name = 'revenue_target')
          then '✅' else '🔴' end) || ' ② report_targets 已經沒有 revenue_target' as "②",
  (select case when pg_get_functiondef('public._ops_report_core(uuid, date, date, uuid)'::regprocedure) like '%from fin_budgets b where b.store_id = rs.id%'
                and pg_get_functiondef('public._ops_report_core(uuid, date, date, uuid)'::regprocedure) not like '%revenue_target from%'
          then '✅' else '🔴' end) || ' ③ 報表核心讀 fin_budgets' as "③",
  (select case when pg_get_functiondef('public.admin_set_report_target_tx(uuid, date, bigint, numeric)'::regprocedure) like '%insert into fin_budgets%'
          then '✅' else '🔴' end) || ' ④ 舊的存目標函式寫 fin_budgets' as "④",
  (select case when has_function_privilege('authenticated', 'public.admin_fin_budget_tx(uuid, date, date)', 'execute')
                and has_function_privilege('authenticated', 'public.admin_fin_budget_save_tx(uuid, jsonb, numeric)', 'execute')
                and not has_function_privilege('anon', 'public.admin_fin_budget_tx(uuid, date, date)', 'execute')
                and not has_function_privilege('anon', 'public.admin_fin_budget_save_tx(uuid, jsonb, numeric)', 'execute')
          then '✅' else '🔴' end) || ' ⑤ 兩支新函式登入的人叫得動、匿名叫不動' as "⑤",
  (select count(*)::text from public.fin_budgets) || ' 列（12-21 應該是 0：營運目標原本就沒有資料）' as "⑥";
