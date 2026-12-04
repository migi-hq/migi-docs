/* ============================================================
   營收起算日併入上線日：只留 orgs.live_from 一個答案
   2026-12-04 · 使用者：「合併」
   起因：「從哪天起訂單是真的」有兩個答案 ——
     上線日 orgs.live_from          ：v_real_* 檢視表、會員累積消費（_tier_spend）
     POS 營收起算日 pos_revenue_from：每月損益、營運報表、終身價值、會員最近消費（今天稍早才加的）
   只設其中一個，客人就會在錢包看到「有消費紀錄、累積消費 $0」或反過來，而且不報錯。

   改法（4 支函式、5 處，文字替換；任何一支對不上就整支不動、驗證段亮紅）：
     _fin_pnl_core                    營收只算「上線日之後付款」的訂單（os_all 多帶 paid_at）
     admin_fin_set_month_revenue_tx   擋補營收那條改看上線日那個營業日
     _member_orders_core              最近消費只列上線日之後付款的訂單
     _ops_report_core（2 處）         訂單暫存表 ＋ 終身價值，改看上線日
   全部改成跟 v_real_orders、_tier_spend 同一種寫法：paid_at >= live_from（null ＝ 都不算）
   四支都改好、全庫沒有函式再讀 pos_revenue_from，才刪掉那個欄位。

   🔴 設上線日時設成「那天台北時間 06:00」（營業日的開始），例：
        update orgs set live_from = timestamptz '2027-01-01 06:00:00+08' where id = '<機構>';
      設成半夜 00:00 的話，那天 00:00–06:00 的訂單會算進新的一天，跟每月損益的營業日切法差幾個小時。
   ============================================================ */

do $$
declare
  v     text;
  o1 text; n1 text; o2 text; n2 text; o3 text; n3 text;
  c1 int; c2 int; c3 int;
  v_msg text := '';
  v_left int;
begin
  /* ── ① _fin_pnl_core ── */
  v  := replace(pg_get_functiondef('public._fin_pnl_core'::regproc), E'\r\n', E'\n');
  o1 := $q$cut as (select (select o.pos_revenue_from from orgs o where o.id = p_org) as d),   -- POS 營收起算日（null ＝ 都不算）$q$;
  n1 := $q$cut as (select (select o.live_from from orgs o where o.id = p_org) as lv),   -- 上線日（2026-12-04 併入原本的 POS 營收起算日；null ＝ 都不算）$q$;
  o2 := $q$select o.id, public._biz_date(o.paid_at) as d,$q$;
  n2 := $q$select o.id, o.paid_at, public._biz_date(o.paid_at) as d,$q$;
  o3 := $q$os as (select os_all.* from os_all, cut where cut.d is not null and os_all.d >= cut.d),   -- 起算日之後的才算營收$q$;
  n3 := $q$os as (select os_all.* from os_all, cut where cut.lv is not null and os_all.paid_at >= cut.lv),   -- 上線日之後付款的才算營收（同 v_real_orders、_tier_spend）$q$;
  c1 := (length(v) - length(replace(v, o1, ''))) / length(o1);
  c2 := (length(v) - length(replace(v, o2, ''))) / length(o2);
  c3 := (length(v) - length(replace(v, o3, ''))) / length(o3);
  if position('pos_revenue_from' in v) = 0 and position('cut.lv' in v) > 0 then
    v_msg := v_msg || '✅ ① 每月損益早就改好了（重跑）';
  elsif c1 = 1 and c2 = 1 and c3 = 1 then
    execute replace(replace(replace(v, o1, n1), o2, n2), o3, n3);
    v_msg := v_msg || '✅ ① 每月損益改看上線日';
  else
    v_msg := v_msg || '🔴 ① 每月損益對不上（' || c1 || '/' || c2 || '/' || c3 || '，期望 1/1/1）—— 沒有動它';
  end if;

  /* ── ② admin_fin_set_month_revenue_tx ── */
  v  := replace(pg_get_functiondef('public.admin_fin_set_month_revenue_tx(uuid,date,jsonb)'::regprocedure), E'\r\n', E'\n');
  o1 := $q$v_cut   date := (select o.pos_revenue_from from orgs o where o.id = public.current_org_id());$q$;
  n1 := $q$v_cut   date := public._biz_date((select o.live_from from orgs o where o.id = public.current_org_id()));   -- 上線日那個營業日$q$;
  o2 := $q$-- 整個月都在 POS 營收起算日之後、又有訂單 ⇒ 營收從訂單算，不能手動補（沒設起算日 ⇒ 每個月都能補）$q$;
  n2 := $q$-- 整個月都在上線日之後、又有訂單 ⇒ 營收從訂單算，不能手動補（還沒上線 ⇒ 每個月都能補）$q$;
  c1 := (length(v) - length(replace(v, o1, ''))) / length(o1);
  c2 := (length(v) - length(replace(v, o2, ''))) / length(o2);
  if position('pos_revenue_from' in v) = 0 and position('o.live_from' in v) > 0 then
    v_msg := v_msg || E'\n✅ ② 補營收的擋牆早就改好了（重跑）';
  elsif c1 = 1 and c2 = 1 then
    execute replace(replace(v, o1, n1), o2, n2);
    v_msg := v_msg || E'\n✅ ② 補營收的擋牆改看上線日';
  else
    v_msg := v_msg || E'\n🔴 ② 補營收的擋牆對不上（' || c1 || '/' || c2 || '，期望 1/1）—— 沒有動它';
  end if;

  /* ── ③ _member_orders_core ── */
  v  := replace(pg_get_functiondef('public._member_orders_core'::regproc), E'\r\n', E'\n');
  o1 := $q$and public._biz_date(o.paid_at) >= coalesce((select g.pos_revenue_from from orgs g where g.id = o.org_id), date '9999-12-31')$q$;
  n1 := $q$and o.paid_at >= coalesce((select g.live_from from orgs g where g.id = o.org_id), 'infinity'::timestamptz)$q$;
  o2 := $q$-- 2026-12-04：起算日之前的 POS 訂單不準，不列給會員看（起算日 null ＝ 一筆都不列）$q$;
  n2 := $q$-- 2026-12-04：上線日之前的 POS 訂單不準，不列給會員看（上線日 null ＝ 一筆都不列；同日併入原本的 POS 營收起算日）$q$;
  c1 := (length(v) - length(replace(v, o1, ''))) / length(o1);
  c2 := (length(v) - length(replace(v, o2, ''))) / length(o2);
  if position('pos_revenue_from' in v) = 0 and position('g.live_from' in v) > 0 then
    v_msg := v_msg || E'\n✅ ③ 會員最近消費早就改好了（重跑）';
  elsif c1 = 1 and c2 = 1 then
    execute replace(replace(v, o1, n1), o2, n2);
    v_msg := v_msg || E'\n✅ ③ 會員最近消費改看上線日';
  else
    v_msg := v_msg || E'\n🔴 ③ 會員最近消費對不上（' || c1 || '/' || c2 || '，期望 1/1）—— 沒有動它';
  end if;

  /* ── ④ _ops_report_core（訂單暫存表 ＋ 終身價值，兩處同一段字） ── */
  v  := replace(pg_get_functiondef('public._ops_report_core'::regproc), E'\r\n', E'\n');
  o1 := $q$public._biz_date(o.paid_at) >= coalesce((select g.pos_revenue_from from orgs g where g.id = p_org), date '9999-12-31')$q$;
  n1 := $q$o.paid_at >= coalesce((select g.live_from from orgs g where g.id = p_org), 'infinity'::timestamptz)$q$;
  c1 := (length(v) - length(replace(v, o1, ''))) / length(o1);
  if position('pos_revenue_from' in v) = 0 and position('g.live_from' in v) > 0 then
    v_msg := v_msg || E'\n✅ ④ 營運報表早就改好了（重跑）';
  elsif c1 = 2 and (length(v) - length(replace(v, 'pos_revenue_from', ''))) / 16 = 2 then
    execute replace(v, o1, n1);
    v_msg := v_msg || E'\n✅ ④ 營運報表兩處改看上線日';
  else
    v_msg := v_msg || E'\n🔴 ④ 營運報表對不上（' || c1 || ' 處，期望 2）—— 沒有動它';
  end if;

  /* ── ⑤ 全庫沒有函式再讀 pos_revenue_from，才刪欄位 ── */
  select count(*) into v_left
    from pg_proc p
   where p.pronamespace = 'public'::regnamespace and p.prokind = 'f'
     and pg_get_functiondef(p.oid) like '%pos_revenue_from%';
  if v_left = 0 then
    alter table public.orgs drop column if exists pos_revenue_from;
    v_msg := v_msg || E'\n✅ ⑤ 已經沒有函式讀營收起算日，欄位刪掉了';
  else
    v_msg := v_msg || E'\n🔴 ⑤ 還有 ' || v_left || ' 支函式讀營收起算日 —— 欄位先不刪';
  end if;

  perform set_config('migi.merge', v_msg, true);
end $$;

-- ── 驗證（單一 SELECT，不 raise）────────────────────────
-- ⑥ 四支都讀上線日、各只有一個版本、前端入口授權都還在
-- ⑦ 真客人最近消費仍是 0 筆訂單（上線日沒設）；正對照：儲值單照樣列得出來
with s as (
  select o.member_id, count(*) n
    from orders o join members m on m.id = o.member_id
   where not m.is_test and o.status = 'paid' and o.deleted_at is null
   group by o.member_id order by n desc limit 1
), t as (
  select t.member_id from topup_orders t
   where t.status = 'paid'
     and not exists (select 1 from orders o where o.member_id = t.member_id and o.deleted_at is null and o.status = 'paid'
                      and o.idempotency_key like 'pos-%'
                      and split_part(o.idempotency_key, ':', 1) = split_part(t.idempotency_key, ':', 1))
   limit 1
)
select
  coalesce(nullif(current_setting('migi.merge', true), ''), '🔴 ①–⑤ 沒有訊息（改函式那一段沒跑到）')
  || E'\n' ||
  case when (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f'
               and p.proname in ('_fin_pnl_core', 'admin_fin_set_month_revenue_tx', '_member_orders_core', '_ops_report_core')
               and pg_get_functiondef(p.oid) like '%live_from%') = 4
        and (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace
               and p.proname in ('_fin_pnl_core', 'admin_fin_set_month_revenue_tx', '_member_orders_core', '_ops_report_core')) = 4
        and has_function_privilege('authenticated', 'public.admin_fin_pnl_tx(uuid)'::regprocedure, 'EXECUTE')
        and has_function_privilege('authenticated', 'public.admin_fin_set_month_revenue_tx(uuid,date,jsonb)'::regprocedure, 'EXECUTE')
        and has_function_privilege('authenticated', 'public.admin_ops_report_tx(date,date,uuid)'::regprocedure, 'EXECUTE')
        and has_function_privilege('authenticated', 'public.get_my_orders_tx(uuid,integer,timestamp with time zone)'::regprocedure, 'EXECUTE')
        and has_function_privilege('authenticated', 'public.pos_member_orders_tx(uuid,integer,timestamp with time zone)'::regprocedure, 'EXECUTE')
       then '✅ ⑥ 四支都讀上線日、各一個版本，前端五個入口授權都還在'
       else '🔴 ⑥ 有函式沒讀上線日、版本數不對、或入口授權不見了' end
  || E'\n' ||
  coalesce((select case
      when (select count(*) from jsonb_array_elements(public._member_orders_core(s.member_id, 100) -> 'orders') e where e ->> 'type' = 'order') = 0
       and (select count(*) from jsonb_array_elements(public._member_orders_core(t.member_id, 100) -> 'orders') e where e ->> 'type' = 'topup') > 0
      then '✅ ⑦ 真客人（' || s.n || ' 筆訂單）最近消費仍是 0 筆；正對照：儲值單照樣列得出來'
      else '🔴 ⑦ 最近消費的行為不對（訂單沒擋住，或儲值單也不見了）' end from s, t), '⚪ ⑦ 找不到樣本，這一格測不了')
  as "驗證";
