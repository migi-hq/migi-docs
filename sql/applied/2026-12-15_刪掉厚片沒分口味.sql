-- ============================================================
-- 2026-12-15 刪掉品項「厚片（沒分口味）」
--
-- 使用者：「這留著沒意義，厚片金額都不一樣」。厚片一種口味一個品項，這一個是補登歷史進貨時
-- 不知道口味才用的，唯一用到它的那張單（2024/09/10）已改成巧克力厚片。
-- 品項平常不刪、只停用，因為進貨單與庫存異動會指著它；這一個沒有任何地方在用才刪。
-- 還有任何單、庫存異動、盤點、庫存消耗用到它的話，資料庫會直接報錯、什麼都不刪。
-- ============================================================
delete from inv_items where name = '厚片（沒分口味）' and not is_active;

-- 驗證
select
  case when not exists (select 1 from inv_items where name = '厚片（沒分口味）') then '✅' else '🔴' end || ' 品項已刪掉'  as "① 厚片（沒分口味）",
  case when (select count(*) from inv_receipt_lines l join inv_receipts r on r.id = l.receipt_id join inv_items i on i.id = l.item_id
              where r.doc_no = 'PR-S01-240910-0002' and i.name = '巧克力厚片' and l.qty = 40) = 1
       then '✅' else '🔴' end || ' 2024/09/10 那張單還是巧克力厚片 40 片'  as "② 那張進貨單",
  '各口味厚片還在 ' || (select count(*) from inv_items where name like '%厚片' and is_active) || ' 種'  as "③ 其他厚片";
