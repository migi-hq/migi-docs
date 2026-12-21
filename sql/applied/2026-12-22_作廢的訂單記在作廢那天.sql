/* ============================================================
   作廢的訂單記在作廢那天（每月損益）
   2026-12-22 · 使用者照建議（月結 12-20 上線時留下的缺口，上線前一定要補）

   ── 為什麼 ──────────────────────────────────────────
   每月損益原本只算 status = 'paid' 的訂單。訂單一作廢，status 變成 'void'，
   那筆營收就從「付款那個月」消失 ⇒ 那個月如果已經結算，鎖住的數字照樣被改掉，而且不報錯。
   月結那一份（2026-12-20_月結與匯出.sql）使用者選了「作廢照樣能作廢，算在今天」，
   這一份就是把「算在今天」做出來。

   ── 怎麼算 ──────────────────────────────────────────
   付款那個月：照舊算正的（含已經作廢的單）
   作廢那天的營業日所在月份：記一筆負的（金額、折扣、各營收類別一起扣）
   ⇒ 同一個月內作廢正負抵銷，跟以前一樣；跨月作廢，已結算的月份不動
   · 作廢時間是觸發器 _audit_void 寫的（2026-11-03 起）；那之前作廢、沒有作廢時間的單照舊整張不算
   · 上線日之前付款的單：正的不算，作廢那一筆也不算（沒有算進去過，就沒有東西要扣）
   · 只改這一支；簽名不變 ⇒ create or replace，授權不會掉

   ⚠ 營運報表（_ops_report_core）沒有跟著改：那邊是「這段期間賣了多少」，作廢的單照舊從付款那天拿掉。
     跨月作廢時，報表的月營收會跟每月損益差那一筆 —— 每月損益才是帳，以它為準。
   ============================================================ */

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
    select a.id, a.treatment, a.useful_years as y, a.status, a.disposed_on,
           date_trunc('month', a.in_service_on)::date as s0,
           coalesce((select sum(e.amount) from fin_entries e where e.asset_id = a.id and e.deleted_at is null), 0)::bigint as cost
      from fin_assets a
     where a.store_id in (select id from st) and a.deleted_at is null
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
           'exp_total', coalesce((select sum(a) from exp_g where exp_g.m = ms.m), 0) + coalesce(dp.a, 0),
           'exp', (select coalesce(jsonb_object_agg(g, a), '{}'::jsonb) from exp_g where exp_g.m = ms.m)
                  || case when dp.a is not null then jsonb_build_object('dep', dp.a) else '{}'::jsonb end
         ) order by ms.m), '[]'::jsonb)
    from ms
    left join sys s on s.m = ms.m
    left join (select m, sum(a) as a from man_t group by m) mn on mn.m = ms.m
    left join dep dp on dp.m = ms.m
$function$;

/* ── 驗證（單一 SELECT；行為測試在 sql/checks/2026-12-22_驗作廢記在作廢那天.sql）── */
select
  case when (select count(*) from pg_proc where proname = '_fin_pnl_core' and pronamespace = 'public'::regnamespace) = 1
       then '✅' else '🔴' end || ' ① 只有一個版本' || E'\n' ||
  case when pg_get_functiondef('public._fin_pnl_core'::regproc) ~ 'public\._biz_date\(voided_at\)'
       then '✅' else '🔴' end || ' ② 作廢那一筆照作廢日記' || E'\n' ||
  case when has_function_privilege('authenticated', 'public._fin_pnl_core(uuid, uuid)', 'execute') = false
       then '✅' else '⚠' end || ' ③ 前端照舊叫不到（只給 admin_fin_pnl_tx 從裡面叫）' || E'\n' ||
  coalesce((select '✅ ④ 每個機構都算得出來：' || string_agg(o.name || ' ' || jsonb_array_length(public._fin_pnl_core(o.id, null)) || ' 個月', '、')
              from orgs o), '🔴 ④ 沒有機構')
  as "驗證";
