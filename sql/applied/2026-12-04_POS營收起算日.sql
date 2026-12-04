/* ============================================================
   POS 營收起算日：起算日之前的營收一律手動補，之後才用 POS 訂單
   2026-12-04 · 使用者：「我要暫停 POS 連動營收，POS 這幾個月的營收都清空（因為都不準確）」
     → 選「設起算日，訂單留著」（不作廢：145 筆是約 60 位真客人的消費紀錄與牌局檯費）

   orgs.pos_revenue_from（date，可空）
     null（現在）  POS 訂單一律不算營收 ⇒ 每月損益全部手動補、營運報表裡用訂單算的數字都是 0
     某一天        那天（營業日，凌晨 6 點換日）起的已付款訂單才算；之前的月份手動補
   設定：update orgs set pos_revenue_from = date '2027-01-01' where id = '<機構>';
   ⚠ 起算日落在月中：那個月 ＝ 手動補的（起算日之前）＋ POS（起算日之後），補的時候只補前半段。

   改三個地方，訂單一筆都不動：
     ① _fin_pnl_core               每月損益：只算起算日之後的訂單；月份列表仍從第一筆訂單的月份開始（9～12 月照樣列出來給人補）
     ② admin_fin_set_month_revenue_tx  整個月都在起算日之後、又有訂單的月份才擋手動補
     ③ _ops_report_core            營運報表：訂單倒進暫存表 _os 那一步加起算日 ⇒ 營收、客單價、熱賣、折扣、付款方式這些一起遵守
        ⚠ 不受影響（不是營收）：來店人次（入座＋付款的人）、場次、桌時、作廢稽核；會員終身價值那一段另外直接讀訂單，這次沒改
        ⚠ 31KB 的函式不手抄：用文字替換只改那一行，替換不到就不動並在驗證段亮紅
   三支簽名都沒變，CREATE OR REPLACE 授權會留著。
   ============================================================ */

alter table public.orgs add column if not exists pos_revenue_from date;
comment on column public.orgs.pos_revenue_from is
  'POS 營收起算日（營業日）。null ＝ POS 訂單一律不算營收（2026-12-04 起，POS 營收不準）；有值 ＝ 那天起的訂單才算，之前手動補。'
  ' 只影響每月損益與營運報表的營收，訂單本身不動。';

-- ── ① 每月損益的核心 ───────────────────────────────────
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
  cut as (select (select o.pos_revenue_from from orgs o where o.id = p_org) as d),   -- POS 營收起算日（null ＝ 都不算）
  os_all as (   -- 已付款、排除測試帳號（同報表 _ops_report_core 的 _os）
    select o.id, public._biz_date(o.paid_at) as d, date_trunc('month', public._biz_date(o.paid_at))::date as m, o.payable,
           coalesce(o.coupon_discount, 0) + coalesce(o.tier_discount, 0) + coalesce(o.advisor_discount, 0) as disc
      from orders o join members mb on mb.id = o.member_id
     where o.store_id in (select id from st) and o.status = 'paid' and o.deleted_at is null
       and not mb.is_test and o.paid_at is not null
  ),
  os as (select os_all.* from os_all, cut where cut.d is not null and os_all.d >= cut.d),   -- 起算日之後的才算營收
  sys as (select m, sum(payable) as tot, sum(disc) as disc from os group by m),
  sys_t as (select os.m, oi.revenue_type as t, sum(oi.line_total) as a
              from order_items oi join os on os.id = oi.order_id group by 1, 2),
  fe as (select e.*, date_trunc('month', e.entry_date)::date as m
           from fin_entries e where e.store_id in (select id from st) and e.deleted_at is null),
  man_t as (select m, category_code as t, sum(amount) as a from fe where kind = 'revenue' group by 1, 2),
  exp_g as (select fe.m, c.parent_code as g, sum(fe.amount) as a
              from fe join fin_categories c on c.code = fe.category_code
             where fe.kind = 'expense' group by 1, 2),
  -- 起點：第一筆訂單（不管起算日）或第一筆登記，取早的 ⇒ 不算 POS 的月份也列得出來給人補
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
           'exp_total', coalesce((select sum(a) from exp_g where exp_g.m = ms.m), 0),
           'exp', (select coalesce(jsonb_object_agg(g, a), '{}'::jsonb) from exp_g where exp_g.m = ms.m)
         ) order by ms.m), '[]'::jsonb)
    from ms
    left join sys s on s.m = ms.m
    left join (select m, sum(a) as a from man_t group by m) mn on mn.m = ms.m
$function$;

-- ── ② 補一個月的營收 ───────────────────────────────────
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
  v_cut   date := (select o.pos_revenue_from from orgs o where o.id = public.current_org_id());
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
  -- 整個月都在 POS 營收起算日之後、又有訂單 ⇒ 營收從訂單算，不能手動補（沒設起算日 ⇒ 每個月都能補）
  if v_cut is not null and v_m >= v_cut
     and exists (select 1 from orders o join members mb on mb.id = o.member_id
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

-- ── ③ 營運報表：只改「訂單倒進 _os」那一行（文字替換，替換不到就不動）──────────
do $$
declare
  v_def  text := pg_get_functiondef('public._ops_report_core'::regproc);
  v_old  text := E'     and public._biz_date(o.paid_at) between least(v_from, v_month_start, v_to - 29) and v_to;';
  v_new  text := E'     and public._biz_date(o.paid_at) between least(v_from, v_month_start, v_to - 29) and v_to\n'
              || E'     -- POS 營收起算日（2026-12-04）：之前的訂單不算營收；沒設 ⇒ 一筆都不算\n'
              || E'     and public._biz_date(o.paid_at) >= coalesce((select g.pos_revenue_from from orgs g where g.id = p_org), date ''9999-12-31'');';
  v_hits int;
begin
  v_def := replace(v_def, E'\r\n', E'\n');
  v_hits := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
  if v_hits = 1 and position('pos_revenue_from' in v_def) = 0 then
    execute replace(v_def, v_old, v_new);
    perform set_config('migi.ops', '✅ ③ 營運報表的訂單加上起算日', true);
  elsif position('pos_revenue_from' in v_def) > 0 then
    perform set_config('migi.ops', '✅ ③ 營運報表早就有起算日（重跑，沒有再改）', true);
  else
    perform set_config('migi.ops', '🔴 ③ 營運報表找到 ' || v_hits || ' 處要改的那一行（期望 1）—— 沒有動它', true);
  end if;
end $$;

-- ── 驗證（單一 SELECT，不 raise）────────────────────────
-- 期望：起算日欄位在、全部機構都沒設；自由店每月損益沒有從訂單算的月份、9 月起的月份都還列著；
--      營運報表與補營收兩支都看得到起算日、授權還在
select
  case when exists (select 1 from information_schema.columns where table_name = 'orgs' and column_name = 'pos_revenue_from')
        and not exists (select 1 from public.orgs where pos_revenue_from is not null)
       then '✅ ① 起算日欄位在，所有機構都還沒設（POS 營收一律不算）' else '🔴 ① 起算日欄位不在，或已經有機構設了' end
  || E'\n' ||
  (select case when count(*) filter (where x->>'src' in ('sys', 'mix')) = 0
                and count(*) filter (where x->>'month' >= '2026-09-01') >= 3
               then '✅ ② 自由店每月損益：沒有從訂單算的月份，2026-09 起列出 ' || count(*) filter (where x->>'month' >= '2026-09-01') || ' 個月可以補'
               else '🔴 ② 自由店每月損益還有從訂單算的月份，或 9 月起的月份不見了' end
     from jsonb_array_elements(public._fin_pnl_core(
            (select org_id from public.stores where id = '22222222-2222-2222-2222-222222222222'),
            '22222222-2222-2222-2222-222222222222')) x)
  || E'\n' ||
  coalesce(nullif(current_setting('migi.ops', true), ''), '🔴 ③ 沒有訊息（營運報表那一段沒跑到）')
  || E'\n' ||
  case when pg_get_functiondef('public._ops_report_core'::regproc) ~ 'pos_revenue_from'
        and pg_get_functiondef('public.admin_fin_set_month_revenue_tx(uuid, date, jsonb)'::regprocedure) ~ 'pos_revenue_from'
        and pg_get_functiondef('public._fin_pnl_core(uuid, uuid)'::regprocedure) ~ 'pos_revenue_from'
        and has_function_privilege('authenticated', 'public.admin_fin_set_month_revenue_tx(uuid, date, jsonb)'::regprocedure, 'EXECUTE')
        and has_function_privilege('authenticated', 'public.admin_fin_pnl_tx(uuid)'::regprocedure, 'EXECUTE')
        and (select count(*) from pg_proc where pronamespace = 'public'::regnamespace
              and proname in ('_ops_report_core', '_fin_pnl_core', 'admin_fin_set_month_revenue_tx')) = 3
       then '✅ ④ 三支都看起算日、各只有一個版本、授權還在' else '🔴 ④ 有一支沒看起算日，或版本、授權不對' end
  as "驗證";
