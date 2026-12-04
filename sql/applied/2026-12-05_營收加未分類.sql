-- ============================================================================
-- 2026-12-05 每月損益補登營收：加一格「未分類」
--
-- 使用者：「每月損益再補登的地方，要有一個綜合或未知？因為營收都混一起了」
-- 過去的營收很多只記了總額，分不出檯費、餐飲、周邊。
--   🔴 不借用「其他」：其他 ＝「不是檯費、餐飲、周邊的收入」，混在一起分不清的錢塞進去，
--     「其他」就變成一個名字兩個意思（CLAUDE.md 記過七次的那一族病）。
--   ✅ 另開「未分類」（同 QuickBooks 的 Uncategorized Income）。
--
-- 只加一列資料，不改函式、不改前端：
--   · admin_fin_set_month_revenue_tx 用迴圈跑 fin_categories 裡 kind = 'revenue' 且啟用的每一類
--   · admin_fin_pnl_tx 的 revenue_types 也是讀同一張表；ProfitLoss.jsx 照它畫格子
-- 代碼 unsorted 只存在補登這一邊：POS 的 products.revenue_type 不會有這個值（系統訂單一定分得出類別）。
-- 會計科目同其他四類：營業收入。
-- ============================================================================

insert into fin_categories (code, kind, label, sort, parent_code, is_group, account, is_active, description)
select 'unsorted', 'revenue', '未分類', 50, null, false, '營業收入', true,
       '分不出檯費、餐飲、周邊的營收，例如當時只記了一天或一個月的總額'
 where not exists (select 1 from fin_categories where code = 'unsorted');

-- 驗證（單一 SELECT，不用 raise）
select concat_ws(E'\n',
  (select case when count(*) = 1 then '✅' else '🔴' end || ' 未分類 ' || count(*) || ' 列（期望 1）'
     from fin_categories where code = 'unsorted' and kind = 'revenue' and is_active and not is_group and account = '營業收入'),
  (select case when count(*) = 5 then '✅' else '🔴' end || ' 補登會出現的營收類別 ' || count(*) || ' 格（期望 5）：'
          || string_agg(label, '、' order by sort)
     from fin_categories where kind = 'revenue' and is_active)
) as "驗證";
