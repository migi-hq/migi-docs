-- 麻將椅報廢 3 張、補購 3 張；財產報廢或出售的損失算進每月損益
-- （2026-12-23 使用者：壞掉 3 張已經丟掉，所以補買 3 張；報廢日用補買那天 2025/08/11）
--
-- ① _fin_pnl_core：財產處分那個月，把「還沒攤完的金額 − 賣價」算進折舊與攤提（損失是正的、利益是負的），另外回一格 disp。
--    在此之前處分只停止提折舊，沒攤完的那一段從來沒算進任何一個月。現有已處分的財產都是低價值資產（帳面 0），數字不變。
-- ② S01-FF-001 麻將椅 60 張拆成 57 張（148,974）與 3 張（7,841，S01-FF-002），3 張在 2025/08/11 報廢。
--    付款照張數拆：156,000 → 148,200 ＋ 7,800；國內運費 815 → 774 ＋ 41。維修紀錄留在 57 張那張卡。
-- ③ 2025/08/11 買的 3 張 7,800：從費用明細（麻將用品）改成財產清冊的低價值資產 S01-LV-035，照樣算在 2025/08。
--
-- 結果：2025/08 費用多 6,138；2025/09 起每個月折舊少 131；五年加總一樣。
-- 🔴 有一項對不上 ⇒ 整份中止，什麼都不會改。重跑也會中止。

create or replace function public._fin_pnl_core(p_org uuid, p_store uuid)
returns jsonb
language sql
stable security definer
set search_path to 'public'
as $function$
  with st as (
    select s.id from stores s
     where s.org_id = p_org and s.deleted_at is null and (not coalesce(s.is_virtual, false) or s.store_type = '總部')
       and (p_store is null or s.id = p_store)
  ),
  cur as (select date_trunc('month', (now() at time zone 'Asia/Taipei')::date)::date as m),
  cut as (select (select o.live_from from orgs o where o.id = p_org) as lv),   -- 上線日（null ＝ 都不算）
  os_all as (   -- 付過款的單（含之後作廢、而且有作廢時間的）、排除測試帳號
    select o.id, o.paid_at, o.status, o.voided_at,
           date_trunc('month', public._biz_date(o.paid_at))::date as m, o.payable,
           coalesce(o.coupon_discount, 0) + coalesce(o.tier_discount, 0) + coalesce(o.advisor_discount, 0) as disc
      from orders o join members mb on mb.id = o.member_id
     where o.store_id in (select id from st) and o.deleted_at is null
       and not mb.is_test and o.paid_at is not null
       and (o.status = 'paid' or (o.status = 'void' and o.voided_at is not null))
  ),
  os as (select os_all.* from os_all, cut where cut.lv is not null and os_all.paid_at >= cut.lv),   -- 上線日之後付款的才算
  -- 2026-12-22：付款那個月記正的，作廢那天的營業日所在月份記負的
  ev as (
    select id, m, 1 as sg, payable, disc from os
    union all
    select id, date_trunc('month', public._biz_date(voided_at))::date, -1, payable, disc from os where status = 'void'
  ),
  sys as (select m, sum(sg * payable) as tot, sum(sg * disc) as disc from ev group by m),
  sys_t as (select ev.m, oi.revenue_type as t, sum(ev.sg * oi.line_total) as a
              from order_items oi join ev on ev.id = oi.order_id group by 1, 2),
  fe as (select e.*, date_trunc('month', e.entry_date)::date as m
           from fin_entries e where e.store_id in (select id from st) and e.deleted_at is null),
  man_t as (select m, category_code as t, sum(amount) as a from fe where kind = 'revenue' group by 1, 2),
  exp_g as (select fe.m, c.parent_code as g, sum(fe.amount) as a
              from fe join fin_categories c on c.code = fe.category_code
             where fe.kind = 'expense' group by 1, 2),
  -- 資產清冊：照年數攤的每月折舊（直線法，最後一個月攤剩下的）＋ 費用化列管在付款那個月一次算
  ad as (
    select a.id, a.treatment, a.useful_years as y, a.status, a.disposed_on, a.disposal_book, a.disposal_amount,
           date_trunc('month', a.in_service_on)::date as s0,
           coalesce((select sum(e.amount) from fin_entries e where e.asset_id = a.id and e.deleted_at is null), 0)::bigint as cost
      from fin_assets a
     where a.store_id in (select id from st) and a.deleted_at is null
  ),
  -- 2026-12-23：報廢或出售那個月，還沒攤完的金額 − 賣價（損失是正的、利益是負的）
  disp as (
    select date_trunc('month', ad.disposed_on)::date as m,
           sum(coalesce(ad.disposal_book, 0) - coalesce(ad.disposal_amount, 0))::bigint as a
      from ad
     where ad.status <> 'in_use' and ad.disposed_on is not null
     group by 1
  ),
  dep_m as (
    select (ad.s0 + make_interval(months => k))::date as m,
           case when k < ad.y * 12 - 1 then public._fin_dep_monthly(ad.cost, ad.y)
                else (ad.cost - public._fin_dep_residual(ad.cost, ad.y)) - public._fin_dep_monthly(ad.cost, ad.y) * (ad.y * 12 - 1)
           end as a
      from ad cross join lateral generate_series(0, ad.y * 12 - 1) as k
     where ad.treatment = 'depreciate' and ad.cost > 0
       and (ad.status = 'in_use' or ad.disposed_on is null
            or (ad.s0 + make_interval(months => k))::date <= date_trunc('month', ad.disposed_on)::date)
    union all
    select date_trunc('month', e.entry_date)::date, e.amount
      from fe e join ad on ad.id = e.asset_id
     where ad.treatment = 'expensed'
    union all
    select disp.m, disp.a from disp where disp.a <> 0
  ),
  dep as (select m, sum(a)::bigint as a from dep_m group by m),
  -- 起點：第一筆訂單（不管上線日）或第一筆登記，取早的 ⇒ 不算 POS 的月份也列得出來給人補
  bounds as (select least((select min(m) from os_all), (select min(m) from fe)) as s),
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
           'dep', coalesce(dp.a, 0),
           'disp', coalesce((select disp.a from disp where disp.m = ms.m), 0),   -- 已經含在 dep 裡，只給畫面標出來
           'exp_total', coalesce((select sum(a) from exp_g where exp_g.m = ms.m), 0) + coalesce(dp.a, 0),
           'exp', (select coalesce(jsonb_object_agg(g, a), '{}'::jsonb) from exp_g where exp_g.m = ms.m)
                  || case when dp.a is not null then jsonb_build_object('dep', dp.a) else '{}'::jsonb end
         ) order by ms.m), '[]'::jsonb)
    from ms
    left join sys s on s.m = ms.m
    left join (select m, sum(a) as a from man_t group by m) mn on mn.m = ms.m
    left join dep dp on dp.m = ms.m
$function$;

do $$
declare
  v_store uuid := '22222222-2222-2222-2222-222222222222';   -- MAYU 高雄自由店
  v_org   uuid := (select org_id from stores where id = v_store);
  v_owner uuid := (select id from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1);
  a       fin_assets%rowtype;
  v_chair uuid; v_ship uuid; v_new uuid;      -- 椅子付款、運費付款、補購那一筆
  v_bad uuid; v_add uuid; v_book bigint; v_n int;
  v_was jsonb; v_now jsonb; v_wrong text;
begin
  v_was := public._fin_pnl_core(v_org, v_store);

  select * into strict a from fin_assets
   where store_id = v_store and code = 'S01-FF-001' and name = '麻將椅' and qty = 60 and treatment = 'depreciate'
     and useful_years = 5 and status = 'in_use' and deleted_at is null;
  select id into strict v_chair from fin_entries where asset_id = a.id and note = '麻將椅 60 張' and amount = 156000 and deleted_at is null;
  select id into strict v_ship from fin_entries where asset_id = a.id and note = '麻將椅國內運費' and amount = 815 and deleted_at is null;
  select id into strict v_new from fin_entries
   where store_id = v_store and kind = 'expense' and category_code = 'ops_tiles' and note = '麻將椅 3 張' and amount = 7800
     and entry_date = date '2025-08-11' and asset_id is null and deleted_at is null;
  if exists (select 1 from fin_assets where org_id = v_org and code in ('S01-FF-002', 'S01-LV-035')) then
    raise exception '財產編號 S01-FF-002 或 S01-LV-035 已經有人用了，請告訴我，我改編號';
  end if;

  -- ② 原本那批留 57 張
  update fin_assets set qty = 57, spec = '含國內運費 774', note = '原本 60 張，2025/08/11 報廢 3 張（S01-FF-002），補購 3 張（S01-LV-035）',
         updated_at = now(), updated_by_staff_id = v_owner where id = a.id;
  update fin_entries set amount = 148200, note = '麻將椅 57 張（原單 60 張 156,000，拆出報廢的 3 張）', updated_at = now(), updated_by_staff_id = v_owner where id = v_chair;
  update fin_entries set amount = 774, note = '麻將椅國內運費（原單 815，照張數拆）', updated_at = now(), updated_by_staff_id = v_owner where id = v_ship;

  -- 拆出來的 3 張
  insert into fin_assets (org_id, store_id, code, name, spec, qty, unit, account, treatment, useful_years, acquired_on, in_service_on, place_store_id, note, created_by_staff_id, updated_by_staff_id)
  values (v_org, v_store, 'S01-FF-002', '麻將椅', '含國內運費 41', 3, a.unit, a.account, 'depreciate', a.useful_years, a.acquired_on, a.in_service_on, a.place_store_id,
          '從 S01-FF-001 的 60 張拆出來', v_owner, v_owner)
  returning id into v_bad;
  insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note, source, asset_id, voucher, created_by_staff_id, updated_by_staff_id)
  select e.org_id, e.store_id, e.entry_date, e.kind, e.category_code, x.amt, x.nm, e.source, v_bad, e.voucher, v_owner, v_owner
    from (values (v_chair, 7800, '麻將椅 3 張（原單 60 張 156,000，照張數拆）'), (v_ship, 41, '麻將椅國內運費（原單 815，照張數拆）')) x(id, amt, nm)
    join fin_entries e on e.id = x.id;
  get diagnostics v_n = row_count;
  if v_n <> 2 then raise exception '拆付款寫了 % 筆（應該是 2）', v_n; end if;

  -- 報廢（同後台按「處分」：先改狀態，再記那一刻的帳面價值）
  update fin_assets set status = 'disposed', disposed_on = date '2025-08-11', disposal_note = '損壞報廢，由 S01-LV-035 汰換', updated_at = now(), updated_by_staff_id = v_owner where id = v_bad;
  select k.book into v_book from public._fin_asset_calc(v_org, v_store, date '2025-08-11') k where k.asset_id = v_bad;
  if v_book is distinct from 6138 then raise exception '報廢時的帳面價值算出 %（應該是 6138 ＝ 7841 − 131 × 13）', v_book; end if;
  update fin_assets set disposal_book = v_book where id = v_bad;

  -- ③ 補購的 3 張
  insert into fin_assets (org_id, store_id, code, name, qty, unit, account, treatment, acquired_on, in_service_on, place_store_id, note, created_by_staff_id, updated_by_staff_id)
  values (v_org, v_store, 'S01-LV-035', '麻將椅', 3, a.unit, a.account, 'expensed', date '2025-08-11', date '2025-08-11', a.place_store_id,
          '補購，汰換報廢的 3 張（S01-FF-002）', v_owner, v_owner)
  returning id into v_add;
  update fin_entries set kind = 'capex', category_code = 'cap_furniture', asset_id = v_add, updated_at = now(), updated_by_staff_id = v_owner where id = v_new;

  -- 每個月的費用：2025/08 多 6138、之後每月少 131、其他月份不能動
  v_now := public._fin_pnl_core(v_org, v_store);
  select string_agg(w->>'month' || '：' || ((n->>'exp_total')::bigint - (w->>'exp_total')::bigint), '、') into v_wrong
    from jsonb_array_elements(v_was) w join jsonb_array_elements(v_now) n on n->>'month' = w->>'month'
   where (n->>'exp_total')::bigint - (w->>'exp_total')::bigint
         <> case when (w->>'month')::date < date '2025-08-01' then 0 when (w->>'month')::date = date '2025-08-01' then 6138 else -131 end;
  if v_wrong is not null or jsonb_array_length(v_was) <> jsonb_array_length(v_now) then
    raise exception '每月費用的變動不如預期，整份不做：%', coalesce(v_wrong, '月份數不一樣');
  end if;
end $$;

-- 驗證（單一 SELECT）
with a as (select a.*, (select sum(e.amount) from fin_entries e where e.asset_id = a.id and e.deleted_at is null) as cost
             from fin_assets a where a.store_id = '22222222-2222-2222-2222-222222222222' and a.name = '麻將椅' and a.deleted_at is null),
     p as (select x from stores s, jsonb_array_elements(public._fin_pnl_core(s.org_id, s.id)) x where s.id = '22222222-2222-2222-2222-222222222222')
select '① 原本那批' as 檢查, coalesce((select case when qty = 57 and cost = 148974 and status = 'in_use' then '✅ ' else '🔴 ' end || code || '　' || qty || ' 張　' || cost from a where code = 'S01-FF-001'), '🔴 找不到') as 結果
union all
select '② 報廢的 3 張', coalesce((select case when qty = 3 and cost = 7841 and status = 'disposed' and disposed_on = date '2025-08-11' and disposal_book = 6138 then '✅ ' else '🔴 ' end
       || code || '　' || qty || ' 張　' || cost || '　還沒攤完 ' || disposal_book from a where code = 'S01-FF-002'), '🔴 找不到')
union all
select '③ 補購的 3 張', coalesce((select case when qty = 3 and cost = 7800 and status = 'in_use' and treatment = 'expensed' then '✅ ' else '🔴 ' end || code || '　' || qty || ' 張　' || cost from a where code = 'S01-LV-035'), '🔴 找不到')
union all
select '④ 店裡還在用的', case when sum(qty) = 60 then '✅ ' else '🔴 ' end || sum(qty) || ' 張' from a where status = 'in_use'
union all
select '⑤ 報廢損失算在 2025/08', coalesce((select case when (x->>'disp')::bigint = 6138 then '✅ ' else '🔴 ' end || (x->>'disp') from p where x->>'month' = '2025-08-01'), '🔴 找不到那個月')
union all
select '⑥ 其他月份沒有處分損失', case when not exists (select 1 from p where x->>'month' <> '2025-08-01' and (x->>'disp')::bigint <> 0) then '✅' else '🔴 有別的月份' end;
