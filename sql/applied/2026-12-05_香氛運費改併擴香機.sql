-- ============================================================================
-- 2026-12-05 2024/08/12 那張運費單 2,137：從「香氛精油」改併進「擴香機 2 組」
--
-- 同日稍早（2026-12-05_運費併進貨品那一筆.sql）運費單拆不出來，整筆併進精油；使用者：「運費併到擴香機」。
--   香氛精油 10 公升  4,807 → 2,670（每月費用，清潔用品；回到原本的金額）
--   擴香機 2 組       3,894 → 6,031（開店投資，生財器具，財產 S01-LV-019，費用化列管）
-- 擴香機是費用化列管 ⇒ 每月損益在 2024/08 一次算成費用；2024/08 的費用總數不變，只是從清潔用品移到折舊與攤提。
-- ⚠ docs/_資產/自由店財產目錄.xlsx 裡 S01-LV-019 的成本還寫 3,894，要跟著改成 6,031。
-- ============================================================================

update fin_entries
   set amount = 2670, note = '香氛精油 10 公升', updated_at = now()
 where id = '7332581a-e0a6-498c-bf7a-37c56c9995e4' and deleted_at is null and amount = 4807;

update fin_entries
   set amount = 6031, note = '擴香機 2 組（含運費 2,137，與香氛精油同一張運費單）', updated_at = now()
 where id = 'c11acf1e-e327-44b2-ad76-339c523a4d6e' and deleted_at is null and amount = 3894;

-- 驗證（單一 SELECT，不用 raise）
select concat_ws(E'\n',
  (select case when amount = 2670 and note = '香氛精油 10 公升' then '✅' else '🔴' end || ' 精油 ' || note || ' ' || amount || '（期望 2670）'
     from fin_entries where id = '7332581a-e0a6-498c-bf7a-37c56c9995e4'),
  (select case when amount = 6031 and kind = 'capex' then '✅' else '🔴' end || ' ' || note || ' ' || amount || '（期望 6031）'
     from fin_entries where id = 'c11acf1e-e327-44b2-ad76-339c523a4d6e'),
  (select case when sum(amount) = 6031 then '✅' else '🔴' end || ' 財產 S01-LV-019 成本 ' || sum(amount) || '（期望 6031）'
     from fin_entries where asset_id = '47ea5bfb-4eb3-4f19-bbc5-07cdefc027a8' and deleted_at is null),
  -- 1267：加盟月費拆月那份（同日先跑）多了一筆 2025/02
  (select case when count(*) = 1267 and sum(amount) = 6870700 then '✅' else '🔴' end
          || ' 費用 ' || count(*) || ' 筆、' || sum(amount) || '（期望 1267 筆、6870700 ＝ 6872837 － 2137）'
     from fin_entries where kind = 'expense' and deleted_at is null)
) as "驗證";
