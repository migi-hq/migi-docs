-- ============================================================================
-- 2026-12-05 補登自由店每月營收 2024/08～2025/12（全部記「未分類」）
--
-- 使用者：「只要抓 202408-202512 的營收，輸入到損益表未分類營收」
-- 來源《自由店損益表.xlsx》每張月份工作表的「營收小計」（＝ B 欄每日營業收入加總，=SUM(B:B)）。
--   不含旁邊「怡珊小物收入／蝦皮收入」那幾格（週邊小物，使用者只要營收）。
-- 2026/01～11 使用者已經自己在後台補過，這份不碰。
--
-- 寫法照後台補登（admin_fin_set_month_revenue_tx）：每個月 1 號、五類各一列，只有 unsorted 有金額、其他四類 0
--   ⇒ 之後在每月損益點開那個月修改，行為跟手動補的月份一樣（函式會先把那個月的營收標刪除再重寫）。
-- 那個月已經有任何營收登記就跳過（不覆蓋）。
--   17 個月合計 4,429,200
-- ============================================================================

insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, source)
select '11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222',
       v.m, 'revenue', c.code, case when c.code = 'unsorted' then v.a else 0 end, 'import'
  from (values
    (date '2024-08-01',  93175), (date '2024-09-01', 229359), (date '2024-10-01', 349197),
    (date '2024-11-01', 300374), (date '2024-12-01', 233831), (date '2025-01-01', 315205),
    (date '2025-02-01', 272975), (date '2025-03-01', 299007), (date '2025-04-01', 258910),
    (date '2025-05-01', 267504), (date '2025-06-01', 256650), (date '2025-07-01', 246828),
    (date '2025-08-01', 258210), (date '2025-09-01', 258792), (date '2025-10-01', 292170),
    (date '2025-11-01', 244768), (date '2025-12-01', 252245)
  ) as v(m, a)
  cross join fin_categories c
 where c.kind = 'revenue' and c.is_active
   and not exists (select 1 from fin_entries e
                    where e.store_id = '22222222-2222-2222-2222-222222222222' and e.kind = 'revenue' and e.deleted_at is null
                      and e.entry_date >= v.m and e.entry_date < (v.m + interval '1 month')::date);

-- 驗證（單一 SELECT，不用 raise）
with r as (select * from fin_entries where deleted_at is null and kind = 'revenue'
             and store_id = '22222222-2222-2222-2222-222222222222'
             and entry_date between date '2024-08-01' and date '2025-12-31')
select concat_ws(E'\n',
  (select case when count(distinct date_trunc('month', entry_date)) = 17 and sum(amount) = 4429200 then '✅' else '🔴' end
          || ' 2024/08～2025/12：' || count(distinct date_trunc('month', entry_date)) || ' 個月、' || coalesce(sum(amount), 0)
          || '（期望 17 個月、4429200）' from r),
  (select case when coalesce(sum(amount), 0) = 0 then '✅' else '🔴' end || ' 未分類以外的金額 ' || coalesce(sum(amount), 0) || '（期望 0）'
     from r where category_code <> 'unsorted'),
  (select case when count(*) = 85 then '✅' else '🔴' end || ' 共 ' || count(*) || ' 列（期望 85 ＝ 17 個月 × 5 類）' from r),
  (select '⚪ 抽查：' || string_agg(to_char(entry_date, 'YYYY-MM') || ' ' || amount, '｜' order by entry_date) from r
    where category_code = 'unsorted' and entry_date in (date '2024-08-01', date '2024-10-01', date '2025-12-01'))
) as "驗證";
