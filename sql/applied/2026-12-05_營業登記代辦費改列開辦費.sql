-- ============================================================================
-- 2026-12-05 2024/05/13「會計師事務所代辦費」6,150：每月費用（會計師）→ 開店投資（開辦費）
--
-- 盤點固定支出時，它是「勞務費－會計師」唯一一筆，看起來像記帳費只記了一次。
-- 使用者：「這應該是營登開辦費」—— 是開店前辦營業登記的代辦費，不是每月記帳費。
--   kind        expense → capex
--   細項        adm_accounting（勞務費－會計師）→ cap_opening（開辦費）
--   名稱        會計師事務所代辦費 → 營業登記代辦費（會計師事務所）
-- 改完之後它會出現在資產清冊的「還沒列冊」；要不要攤提、攤幾年，跟會計師確認（已在待問清單）。
-- 沒有觸發器擋類別與種類的對應；fin_entries 的約束只管 asset_id 與 is_fixed，這筆兩個都是空的。
-- ============================================================================

update fin_entries
   set kind = 'capex', category_code = 'cap_opening', note = '營業登記代辦費（會計師事務所）', updated_at = now()
 where store_id = '22222222-2222-2222-2222-222222222222'
   and kind = 'expense' and category_code = 'adm_accounting'
   and entry_date = date '2024-05-13' and amount = 6150 and deleted_at is null;

-- 驗證（單一 SELECT，不用 raise）—— 只看這一筆，不看總數（跟店租那份誰先跑都可以）
select concat_ws(E'\n',
  (select case when count(*) = 1 then '✅' else '🔴' end || ' 開辦費 ' || count(*) || ' 筆（期望 1）：' || coalesce(string_agg(note || ' ' || amount, '｜'), '—')
     from fin_entries where deleted_at is null and kind = 'capex' and category_code = 'cap_opening'
      and entry_date = date '2024-05-13' and amount = 6150),
  (select case when count(*) = 0 then '✅' else '🔴' end || ' 勞務費－會計師 還剩 ' || count(*) || ' 筆（期望 0）'
     from fin_entries where deleted_at is null and category_code = 'adm_accounting'
      and store_id = '22222222-2222-2222-2222-222222222222')
) as "驗證";
