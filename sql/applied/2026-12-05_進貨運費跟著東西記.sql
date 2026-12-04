-- ============================================================================
-- 2026-12-05 買東西的運費、關稅跟著那樣東西記（使用者：「有運費、關稅的都移過去」）
--
-- 會計規則（國際會計準則 IAS 2／IAS 16、台灣商業會計處理準則）：
--   買東西的運費、進口關稅、安裝費算進那樣東西的成本，不另外記「運費」；
--   「運費」細項只留給寄東西出去的運費。營業稅 5%（進項稅額）另計，這次不動（要問會計師有沒有用進項扣抵）。
--
-- 盤點（12-05 掃全部備註有「運」「稅」的）：
--   已經跟著東西記的 —— 開店投資 5 筆（在財產成本裡）、籌碼卡運費與風骰（麻將用品）、辦公椅零件進口關稅（修繕費）：不動
--   要移的 ——
--     紙杯運費 42 筆 8,820　　運費 → 其他費用－營業耗材（跟紙杯同一類）
--     辦公椅運費 1 筆 2,005　 運費 → 修繕費，改名「辦公椅零件運費」（2026/03 先付運費、06 零件與關稅，同一批從國外訂的零件）
--   不動 —— 「香氛精油、擴香機運費」2,137：同一張單據混了精油與擴香機的運費，金額拆不開，維持清潔用品
-- ============================================================================

update fin_entries set category_code = 'ops_supplies', updated_at = now()
 where kind = 'expense' and deleted_at is null and category_code = 'adm_freight' and note = '紙杯運費';

update fin_entries set category_code = 'ops_repair', note = '辦公椅零件運費', updated_at = now()
 where kind = 'expense' and deleted_at is null and category_code = 'adm_freight' and note = '辦公椅運費' and amount = 2005;

update fin_categories set description = '寄東西出去的運費。買東西的運費跟著那樣東西記（例：紙杯運費記營業耗材）', updated_at = now()
 where code = 'adm_freight';

-- 驗證（單一 SELECT，不用 raise）
with x as (select * from fin_entries where kind = 'expense' and deleted_at is null)
select concat_ws(E'\n',
  (select case when count(*) = 0 then '✅' else '🔴' end || ' 還放在「運費」的 ' || count(*) || ' 筆（期望 0）'
     from x where category_code = 'adm_freight'),
  (select case when count(*) = 42 and sum(amount) = 8820 then '✅' else '🔴' end
          || ' 紙杯運費在營業耗材：' || count(*) || ' 筆 ' || coalesce(sum(amount), 0) || '（期望 42 筆 8820）'
     from x where category_code = 'ops_supplies' and note = '紙杯運費'),
  (select case when count(*) = 1 then '✅' else '🔴' end || ' 辦公椅零件運費 2005 在修繕費：' || count(*) || ' 筆（期望 1）'
     from x where category_code = 'ops_repair' and note = '辦公椅零件運費' and amount = 2005),
  (select case when count(*) = 1055 and sum(amount) = 2239113 then '✅' else '🔴' end
          || ' 費用總筆數 ' || count(*) || '、總額 ' || sum(amount) || '（期望 1055、2239113，金額沒動）' from x),
  (select case when description like '寄東西出去%' then '✅' else '🔴' end || ' 「運費」細項的說明：' || description
     from fin_categories where code = 'adm_freight')
) as "驗證";
