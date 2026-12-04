-- ============================================================================
-- 2026-12-05 補登 2026/10 公共意外責任險保費 3,660
--
-- 盤點固定支出時，「保險費－營業場所」只有 2025/09/26 一筆 3,660。
-- 使用者：「202610 也有一筆 3660」。日期沒說幾號，先記 2026-10-01，之後可以在後台改。
-- 名稱照 2025 那筆寫「公共意外責任險保費」。
-- source = import（要撤回：刪掉 entry_date = 2026-10-01 的這一筆）
-- ============================================================================

insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note, source)
select '11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222',
       date '2026-10-01', 'expense', 'occ_insurance', 3660, '公共意外責任險保費', 'import'
 where not exists (select 1 from fin_entries e
                    where e.store_id = '22222222-2222-2222-2222-222222222222'
                      and e.category_code = 'occ_insurance' and e.deleted_at is null
                      and date_trunc('month', e.entry_date) = date '2026-10-01');

-- 驗證（單一 SELECT，不用 raise）—— 只看這個細項，不看總數（跟其他兩份誰先跑都可以）
select concat_ws(E'\n',
  (select case when count(*) = 2 and sum(amount) = 7320 then '✅' else '🔴' end
          || ' 公共意外責任險 ' || count(*) || ' 筆、' || coalesce(sum(amount), 0) || '（期望 2 筆、7320）：'
          || coalesce(string_agg(to_char(entry_date, 'YYYY/MM/DD') || ' ' || amount, '｜' order by entry_date), '—')
     from fin_entries where deleted_at is null and category_code = 'occ_insurance'
      and store_id = '22222222-2222-2222-2222-222222222222')
) as "驗證";
