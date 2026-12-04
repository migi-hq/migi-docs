/* ============================================================
   會員的「最近消費」也遵守 POS 營收起算日
   2026-12-04 · 使用者：「假設錢包上線，會員消費紀錄也要 0，因為之前的 POS 消費都是不準確的」
   接在 sql/applied/2026-12-04_POS營收起算日.sql 之後。

   改哪裡：_member_orders_core（會員 App 錢包的「最近消費」與 POS 會員查詢的「最近消費」共用這一支）
           消費單那一段只列起算日（營業日）之後付款的訂單；orgs.pos_revenue_from 是 null ⇒ 一筆都不列。
   不改：
     · 訂單本身一筆都不動（145 筆照舊在資料庫裡，起算日設了之後，那天起的新訂單自動出現）
     · 儲值單那一段照舊列（儲值是真的收錢；2026-12-04 查過：真客人 0 筆儲值、錢包餘額全是 0、點數流水 0 筆）
     · POS 桌帳收據（get_session_member_orders_tx）—— 那是店員看這一桌，不是會員的消費紀錄
     · 會員等級的累積消費本來就從上線日算（_tier_spend），上線前是 0
   做法：文字替換只改消費單那一段的條件，替換不到就不動並在驗證段亮紅。
   ============================================================ */

do $$
declare
  v_def  text := replace(pg_get_functiondef('public._member_orders_core'::regproc), E'\r\n', E'\n');
  v_old  text := E'and o.status = ''paid''\n\n          union all';
  v_new  text := E'and o.status = ''paid''\n'
              || E'             -- 2026-12-04：起算日之前的 POS 訂單不準，不列給會員看（起算日 null ＝ 一筆都不列）\n'
              || E'             and public._biz_date(o.paid_at) >= coalesce((select g.pos_revenue_from from orgs g where g.id = o.org_id), date ''9999-12-31'')\n\n'
              || E'          union all';
  v_hits int := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
  v_cuts int := (length(v_def) - length(replace(v_def, 'pos_revenue_from', ''))) / length('pos_revenue_from');
begin
  if v_hits = 1 and v_cuts = 0 then
    execute replace(v_def, v_old, v_new);
    perform set_config('migi.mo', '✅ ① 最近消費的訂單那一段加上起算日', true);
  elsif v_cuts = 1 then
    perform set_config('migi.mo', '✅ ① 最近消費早就有起算日（重跑，沒有再改）', true);
  else
    perform set_config('migi.mo', '🔴 ① 找到 ' || v_hits || ' 處要改的地方、起算日已出現 ' || v_cuts || ' 次（期望 1 與 0）—— 沒有動它', true);
  end if;
end $$;

-- ── 驗證（單一 SELECT，不 raise）────────────────────────
-- ② 真客人：有付款訂單的那幾位，最近消費現在一筆訂單都不列（起算日還沒設）
-- ③ 正對照：有沒配對到訂單的儲值單的會員，儲值照樣列得出來（函式沒被改壞）
-- ④ 只有一個版本、會員 App 與 POS 的入口授權都還在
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
  coalesce(nullif(current_setting('migi.mo', true), ''), '🔴 ① 沒有訊息（替換那一段沒跑到）')
  || E'\n' ||
  coalesce((select case
      when (select count(*) from jsonb_array_elements(public._member_orders_core(s.member_id, 100) -> 'orders') e where e ->> 'type' = 'order') = 0
      then '✅ ② 訂單最多的那位真客人（' || s.n || ' 筆）最近消費現在 0 筆訂單'
      else '🔴 ② 訂單最多的那位真客人最近消費還列得出訂單' end from s), '⚪ ② 找不到有訂單的真客人，這一格測不了')
  || E'\n' ||
  coalesce((select case
      when (select count(*) from jsonb_array_elements(public._member_orders_core(t.member_id, 100) -> 'orders') e where e ->> 'type' = 'topup') > 0
      then '✅ ③ 正對照：儲值單照樣列得出來'
      else '🔴 ③ 儲值單也不見了 —— 函式可能被改壞' end from t), '⚪ ③ 找不到沒配對的儲值單，這一格測不了')
  || E'\n' ||
  case when (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname = '_member_orders_core') = 1
        and has_function_privilege('authenticated', 'public.get_my_orders_tx(uuid,integer,timestamp with time zone)'::regprocedure, 'EXECUTE')
        and has_function_privilege('authenticated', 'public.pos_member_orders_tx(uuid,integer,timestamp with time zone)'::regprocedure, 'EXECUTE')
       then '✅ ④ 只有一個版本，會員 App 與 POS 的入口授權都還在' else '🔴 ④ 版本數或入口授權不對' end
  as "驗證";
