-- ============================================================================
-- 2026-12-05 2024/12 電費名稱拿掉水費的備註（只改名稱，金額不動）
--
-- 使用者：「2024年12月電費（2025年1月付款；同月另付水費 3,800 已單獨記）—— 這個水費不用備註」
-- 這一筆 12,505 本來就只有電費（Excel 公式 =12505+3800，水費 3,800 另一筆記在 2025-01-17）⇒ 也不寫「含水費」
-- ============================================================================

update fin_entries
   set note = '2024年12月電費（2025年1月付款）', updated_at = now()
 where store_id = '22222222-2222-2222-2222-222222222222' and category_code = 'ops_power' and deleted_at is null
   and entry_date = date '2024-12-31' and amount = 12505
   and note = '2024年12月電費（2025年1月付款；同月另付水費 3,800 已單獨記）';

-- 驗證（單一 SELECT，不用 raise）
select concat_ws(E'\n',
  (select case when count(*) = 1 then '✅' else '🔴' end || ' ' || coalesce(string_agg(note || ' ' || amount, '｜'), '找不到')
          || '（期望「2024年12月電費（2025年1月付款）12505」）'
     from fin_entries where deleted_at is null and category_code = 'ops_power' and entry_date = date '2024-12-31'
      and note = '2024年12月電費（2025年1月付款）' and amount = 12505),
  (select case when count(*) = 0 then '✅' else '🔴' end || ' 電費名稱還提到水費 3,800 的 ' || count(*) || ' 筆（期望 0）'
     from fin_entries where deleted_at is null and category_code = 'ops_power' and note like '%3,800%')
) as "驗證";
