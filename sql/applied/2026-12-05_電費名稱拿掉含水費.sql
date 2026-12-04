-- ============================================================================
-- 2026-12-05 所有電費名稱拿掉「含水費」三個字（只改名稱，金額不動）
--
-- 使用者：「所有電費，含水費 3 個字刪除」
--   「2025年1月電費（含水費，2025年2月付款）」→「2025年1月電費（2025年2月付款）」
-- 會改到 23 筆：2024/11（1）＋ 2025/01～12（12）＋ 2026/01～10（10）（2024/12 那筆同日已經改過、本來就不含）
-- ============================================================================

update fin_entries
   set note = replace(note, '含水費，', ''), updated_at = now()
 where store_id = '22222222-2222-2222-2222-222222222222' and category_code = 'ops_power' and deleted_at is null
   and note like '%含水費，%';

-- 驗證（單一 SELECT，不用 raise）
with p as (select * from fin_entries where deleted_at is null and category_code = 'ops_power'
             and store_id = '22222222-2222-2222-2222-222222222222')
select concat_ws(E'\n',
  (select case when count(*) = 0 then '✅' else '🔴' end || ' 電費名稱還有「含水費」的 ' || count(*) || ' 筆（期望 0）'
     from p where note like '%含水費%'),
  (select case when count(*) = 29 and sum(amount) = 631763 then '✅' else '🔴' end
          || ' 電費 ' || count(*) || ' 筆、' || sum(amount) || '（期望 29 筆、631763，金額沒動）' from p),
  (select '⚪ 抽查：' || string_agg(note, '｜' order by entry_date) from p
    where entry_date in (date '2024-11-30', date '2025-08-31', date '2026-10-31'))
) as "驗證";
