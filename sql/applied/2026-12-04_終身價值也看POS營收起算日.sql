/* ============================================================
   會員終身價值的營收也遵守 POS 營收起算日
   2026-12-04 · 使用者：「補改」
   接在 sql/applied/2026-12-04_POS營收起算日.sql 之後 —— 那一份漏了這一段：
     _ops_report_core 的「客人終身價值」（lifetime）另外直接讀 orders 算 revenue／avg_revenue，沒有經過 _os，
     所以還在用起算日之前、不準的 POS 訂單（145 筆、$60,900）。
   改法同上一份：文字替換只改那一行讀訂單的條件，替換不到就不動並在驗證段亮紅。
   客人數、平均來幾天、回頭率、從哪天開始算 不是營收，不受影響。
   ============================================================ */

do $$
declare
  v_def  text := replace(pg_get_functiondef('public._ops_report_core'::regproc), E'\r\n', E'\n');
  v_old  text := 'and not m.is_test and (v_live is null or o.paid_at >= v_live)';
  v_new  text := 'and not m.is_test and (v_live is null or o.paid_at >= v_live)'
              || ' and public._biz_date(o.paid_at) >= coalesce((select g.pos_revenue_from from orgs g where g.id = p_org), date ''9999-12-31'')';
  v_hits int := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
  v_cuts int := (length(v_def) - length(replace(v_def, 'pos_revenue_from', ''))) / length('pos_revenue_from');
begin
  if v_hits = 1 and v_cuts = 1 then
    execute replace(v_def, v_old, v_new);
    perform set_config('migi.ltv', '✅ ① 終身價值讀訂單的那一行加上起算日', true);
  elsif v_cuts = 2 then
    perform set_config('migi.ltv', '✅ ① 終身價值早就有起算日（重跑，沒有再改）', true);
  else
    perform set_config('migi.ltv', '🔴 ① 找到 ' || v_hits || ' 處要改的那一行、起算日已出現 ' || v_cuts || ' 次（期望 1 與 1）—— 沒有動它', true);
  end if;
end $$;

-- ── 驗證（單一 SELECT，不 raise）────────────────────────
-- 期望：起算日在營運報表裡出現 2 次（訂單暫存表 ＋ 終身價值）；只有一個版本；報表的前端入口授權還在
select
  coalesce(nullif(current_setting('migi.ltv', true), ''), '🔴 ① 沒有訊息（替換那一段沒跑到）')
  || E'\n' ||
  case when (length(pg_get_functiondef('public._ops_report_core'::regproc))
             - length(replace(pg_get_functiondef('public._ops_report_core'::regproc), 'pos_revenue_from', ''))) / 16 = 2
        and (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname = '_ops_report_core') = 1
        and has_function_privilege('authenticated', 'public.admin_ops_report_tx(date, date, uuid)'::regprocedure, 'EXECUTE')
       then '✅ ② 營運報表兩處都看起算日、只有一個版本、報表授權還在' else '🔴 ② 營運報表的起算日次數、版本或授權不對' end
  as "驗證";
