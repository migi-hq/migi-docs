/* ============================================================
   每月損益（報表庫「J 財務 › 每月損益」）＋ 補登一個月的營收
   2026-12-04 · 使用者：「照提案先作預覽」→「上線」
   定案預覽：docs/_資產/每月損益_補登營收_預覽.html（https://claude.ai/artifact/HHHmLcRorcVVMm3N5vUdYB）

   ── 每個月的營收從哪來（不分上線前後，看那個月有沒有訂單）──────────
   系統   那個月有已付款訂單：照報表同一套算法 —— 已付款、排除測試帳號、營業日（凌晨 6 點換日）
          營收 ＝ 訂單實付（payable）；四類是品項小計，另外列折扣（四類 − 折扣 ＝ 營收）
   補登   沒有訂單、有手動登記的營收（fin_entries，kind = revenue）
   還沒補 兩樣都沒有 ⇒ 營收是 null，畫面寫「—」、不算進合計
   🔴 有訂單的月份不能補登（避免同一筆錢算兩次）；萬一兩樣都有（例如先補登、之後才有訂單），
     標成 mix 並且相加，畫面看得出來
   起點：這間店最早一筆登記（含開店投資）或最早一筆訂單的那個月；終點：這個月

   ── 補登一個月 ───────────────────────────────────────
   一次存四類（檯費、餐飲、周邊、其他），留白算 0；四類都是 0 不收。
   存法：那個月原本的營收登記全部標刪除，再在那個月 1 號各寫一列（沿用 12-03 的 fin_entries 與唯一索引）。

   ── 費用 ─────────────────────────────────────────────
   每月費用登記的費用，照細項掛的大類加總（六個大類，12-04 費用分類改三層）。開店投資不算進損益
   （之後做「折舊與攤提」時另外算）。

   ── 函式 ─────────────────────────────────────────────
   _fin_pnl_core(org, store)        內部，前端叫不到；store 給 null ＝ 全部實體門市加總
   admin_fin_pnl_tx(store)          can('finance.read')
   admin_fin_set_month_revenue_tx   can('finance.write')；操作者從登入身分取
   ============================================================ */

-- ── ① 內部：每個月的營收與費用 ─────────────────────────
create or replace function public._fin_pnl_core(p_org uuid, p_store uuid)
returns jsonb
language sql
stable security definer
set search_path to 'public'
as $function$
  with st as (
    select s.id from stores s
     where s.org_id = p_org and s.deleted_at is null and not coalesce(s.is_virtual, false)
       and (p_store is null or s.id = p_store)
  ),
  cur as (select date_trunc('month', (now() at time zone 'Asia/Taipei')::date)::date as m),
  os as (   -- 已付款、排除測試帳號（同報表 _ops_report_core 的 _os）
    select o.id, date_trunc('month', public._biz_date(o.paid_at))::date as m, o.payable,
           coalesce(o.coupon_discount, 0) + coalesce(o.tier_discount, 0) + coalesce(o.advisor_discount, 0) as disc
      from orders o join members mb on mb.id = o.member_id
     where o.store_id in (select id from st) and o.status = 'paid' and o.deleted_at is null
       and not mb.is_test and o.paid_at is not null
  ),
  sys as (select m, sum(payable) as tot, sum(disc) as disc from os group by m),
  sys_t as (select os.m, oi.revenue_type as t, sum(oi.line_total) as a
              from order_items oi join os on os.id = oi.order_id group by 1, 2),
  fe as (select e.*, date_trunc('month', e.entry_date)::date as m
           from fin_entries e where e.store_id in (select id from st) and e.deleted_at is null),
  man_t as (select m, category_code as t, sum(amount) as a from fe where kind = 'revenue' group by 1, 2),
  exp_g as (select fe.m, c.parent_code as g, sum(fe.amount) as a
              from fe join fin_categories c on c.code = fe.category_code
             where fe.kind = 'expense' group by 1, 2),
  bounds as (select least((select min(m) from os), (select min(m) from fe)) as s),
  ms as (select gs::date as m from bounds, cur, generate_series(bounds.s, cur.m, interval '1 month') gs
          where bounds.s is not null)
  select coalesce(jsonb_agg(jsonb_build_object(
           'month', ms.m,
           'src', case when s.m is not null and mn.m is not null then 'mix'
                       when s.m is not null then 'sys'
                       when mn.m is not null then 'man' else 'miss' end,
           'rev_total', case when s.m is null and mn.m is null then null
                             else coalesce(s.tot, 0) + coalesce(mn.a, 0) end,
           'rev', (select coalesce(jsonb_object_agg(z.t, z.a), '{}'::jsonb)
                     from (select u.t, sum(u.a) as a
                             from (select t, a from sys_t where sys_t.m = ms.m
                                   union all select t, a from man_t where man_t.m = ms.m) u
                            group by u.t) z),
           'discount', coalesce(s.disc, 0),
           'exp_total', coalesce((select sum(a) from exp_g where exp_g.m = ms.m), 0),
           'exp', (select coalesce(jsonb_object_agg(g, a), '{}'::jsonb) from exp_g where exp_g.m = ms.m)
         ) order by ms.m), '[]'::jsonb)
    from ms
    left join sys s on s.m = ms.m
    left join (select m, sum(a) as a from man_t group by m) mn on mn.m = ms.m
$function$;

revoke execute on function public._fin_pnl_core(uuid, uuid) from public, anon, authenticated;

-- ── ② 讀每月損益 ─────────────────────────────────────
create or replace function public.admin_fin_pnl_tx(p_store uuid)
returns jsonb
language plpgsql
stable security definer
set search_path to 'public'
as $function$
declare
  v_org uuid := public.current_org_id();
begin
  if not public.can('finance.read') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以看損益');
  end if;
  if p_store is not null and not exists (select 1 from stores where id = p_store and org_id = v_org and deleted_at is null) then
    return jsonb_build_object('ok', false, 'reason', 'bad_store', 'message', '找不到這間門市');
  end if;
  return jsonb_build_object(
    'ok', true,
    'today', (now() at time zone 'Asia/Taipei')::date,
    'revenue_types', (select coalesce(jsonb_agg(jsonb_build_object('code', c.code, 'label', c.label) order by c.sort), '[]'::jsonb)
                        from fin_categories c where c.kind = 'revenue' and c.is_active),
    'groups', (select coalesce(jsonb_agg(jsonb_build_object('code', c.code, 'label', c.label) order by c.sort), '[]'::jsonb)
                 from fin_categories c where c.is_group and c.is_active),
    'months', public._fin_pnl_core(v_org, p_store));
end $function$;

-- ── ③ 補登一個月的營收（四類一次存）──────────────────────
create or replace function public.admin_fin_set_month_revenue_tx(p_store uuid, p_month date, p_amounts jsonb)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_org   uuid := public.current_org_id();
  v_staff uuid := (select staff_id from public.current_staff());
  v_m     date := date_trunc('month', p_month)::date;
  v_cur   date := date_trunc('month', (now() at time zone 'Asia/Taipei')::date)::date;
  v_sum   bigint := 0;
  v_txt   text;
  r       record;
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以登記營收與費用');
  end if;
  if not exists (select 1 from stores where id = p_store and org_id = v_org and deleted_at is null) then
    return jsonb_build_object('ok', false, 'reason', 'bad_store', 'message', '找不到這間門市');
  end if;
  if p_month is null or v_m > v_cur or v_m < date '2015-01-01' then
    return jsonb_build_object('ok', false, 'reason', 'bad_month', 'message', '月份不對：不能登記未來的月份');
  end if;
  if exists (select 1 from orders o join members mb on mb.id = o.member_id
              where o.store_id = p_store and o.status = 'paid' and o.deleted_at is null and not mb.is_test
                and o.paid_at is not null and date_trunc('month', public._biz_date(o.paid_at))::date = v_m) then
    return jsonb_build_object('ok', false, 'reason', 'has_orders', 'message', '這個月有系統訂單，營收從訂單算');
  end if;

  -- 先檢查四類都是非負整數（留白算 0）
  for r in select c.code from fin_categories c where c.kind = 'revenue' and c.is_active loop
    v_txt := nullif(btrim(coalesce(p_amounts ->> r.code, '')), '');
    if v_txt is not null and v_txt !~ '^\d{1,12}$' then
      return jsonb_build_object('ok', false, 'reason', 'bad_amount', 'message', '金額只能填數字');
    end if;
    v_sum := v_sum + coalesce(v_txt::bigint, 0);
  end loop;
  if v_sum = 0 then
    return jsonb_build_object('ok', false, 'reason', 'empty', 'message', '至少填一類金額');
  end if;

  -- 這個月原本的營收登記全部標刪除（含 12-03 每日登記留下的），再在 1 號各寫一列
  update fin_entries set deleted_at = now(), updated_by_staff_id = v_staff, updated_at = now()
   where store_id = p_store and kind = 'revenue' and deleted_at is null
     and entry_date >= v_m and entry_date < (v_m + interval '1 month')::date;

  insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, created_by_staff_id, updated_by_staff_id)
  select v_org, p_store, v_m, 'revenue', c.code,
         coalesce(nullif(btrim(coalesce(p_amounts ->> c.code, '')), '')::bigint, 0), v_staff, v_staff
    from fin_categories c where c.kind = 'revenue' and c.is_active;

  return jsonb_build_object('ok', true, 'total', v_sum);
end $function$;

revoke execute on function public.admin_fin_pnl_tx(uuid) from public, anon;
revoke execute on function public.admin_fin_set_month_revenue_tx(uuid, date, jsonb) from public, anon;
grant  execute on function public.admin_fin_pnl_tx(uuid) to authenticated;
grant  execute on function public.admin_fin_set_month_revenue_tx(uuid, date, jsonb) to authenticated;

-- ── 驗證（單一 SELECT；只讀，不 raise）─────────────────
-- 行為（系統／補登／還沒補、補登擋有訂單的月份）另一份：sql/checks/2026-12-04_驗每月損益.sql
-- 期望函式 493 ＋ 3 ＝ 496
select 格, 結果 from (
  select 1 as 序, '① 三支函式各一個版本、都是 DEFINER' as 格,
         (select case when count(*) = 3 and count(distinct proname) = 3 and bool_and(prosecdef) then '✅' else '🔴 ' || count(*)::text end
            from pg_proc where pronamespace = 'public'::regnamespace
             and proname in ('_fin_pnl_core', 'admin_fin_pnl_tx', 'admin_fin_set_month_revenue_tx')) as 結果
  union all
  select 2, '② 登入的人叫得動前端那兩支',
         (select case when count(*) = 2 then '✅' else '🔴 ' || count(*)::text || ' 支' end
            from pg_proc p where p.pronamespace = 'public'::regnamespace
             and p.proname in ('admin_fin_pnl_tx', 'admin_fin_set_month_revenue_tx')
             and exists (select 1 from aclexplode(p.proacl) a where a.grantee = 'authenticated'::regrole::oid and a.privilege_type = 'EXECUTE'))
  union all
  select 3, '③ 沒登入的叫不動三支；內部那支登入的人也叫不到',
         (select case when count(*) = 0 then '✅' else '🔴 ' || string_agg(p.proname, '、') end
            from pg_proc p where p.pronamespace = 'public'::regnamespace
             and p.proname in ('_fin_pnl_core', 'admin_fin_pnl_tx', 'admin_fin_set_month_revenue_tx')
             and (p.proacl is null
                  or exists (select 1 from aclexplode(p.proacl) a where a.grantee in (0, 'anon'::regrole::oid) and a.privilege_type = 'EXECUTE')
                  or (p.proname = '_fin_pnl_core'
                      and exists (select 1 from aclexplode(p.proacl) a where a.grantee = 'authenticated'::regrole::oid and a.privilege_type = 'EXECUTE'))))
  union all
  select 4, '④ 實際算一次（第一間有訂單的門市）：有月份、有系統月',
         coalesce((select case when jsonb_array_length(j) > 0
                                and exists (select 1 from jsonb_array_elements(j) x where x->>'src' in ('sys', 'mix'))
                               then '✅ ' || jsonb_array_length(j) || ' 個月，系統月 '
                                    || (select count(*) from jsonb_array_elements(j) x where x->>'src' in ('sys', 'mix'))
                               else '🔴 ' || j::text end
                     from (select public._fin_pnl_core(s.org_id, s.id) as j
                             from stores s
                            where exists (select 1 from orders o where o.store_id = s.id and o.status = 'paid')
                            order by (select count(*) from orders o where o.store_id = s.id and o.status = 'paid') desc
                            limit 1) q), '⚪ 沒有任何一間店有訂單，測不了')
) t order by 序;
