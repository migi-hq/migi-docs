-- ============================================================
-- 2026-12-15 歷史進貨：2024/09/10 跟同行買的 40 片厚片，口味是巧克力
--
-- 使用者：「改一下 當時全部巧克力」。補登歷史進貨時沒有口味紀錄，所以記成「厚片（沒分口味）」。
-- 改兩處：進貨單 PR-S01-240910-0002 的那一行改指「巧克力厚片」；它在每月費用的那一筆名稱跟著寫巧克力。
-- 不變的：數量 40、金額 640、日期、費用細項；這張是補登的歷史單，本來就不動庫存。
-- 「厚片（沒分口味）」這個品項改完就沒有任何單在用了，本來就是停用的，留著不刪。
-- ============================================================
update inv_receipt_lines l
   set item_id = (select i.id from inv_items i where i.org_id = l.org_id and i.name = '巧克力厚片')
  from inv_receipts r
 where r.id = l.receipt_id and r.doc_no = 'PR-S01-240910-0002' and r.is_history
   and l.item_id = (select i.id from inv_items i where i.org_id = l.org_id and i.name = '厚片（沒分口味）')
   and exists (select 1 from inv_items i where i.org_id = l.org_id and i.name = '巧克力厚片');

update fin_entries e
   set note = '巧克力厚片（跟同行買）', updated_at = now()
  from inv_receipts r
 where r.id = e.receipt_id and r.doc_no = 'PR-S01-240910-0002' and e.note = '厚片（跟同行買）' and e.deleted_at is null;

-- 驗證
select
  case when (select count(*) from inv_receipt_lines l join inv_receipts r on r.id = l.receipt_id join inv_items i on i.id = l.item_id
              where r.doc_no = 'PR-S01-240910-0002' and i.name = '巧克力厚片' and l.qty = 40 and l.amount = 640) = 1
        and (select count(*) from inv_receipt_lines l join inv_receipts r on r.id = l.receipt_id where r.doc_no = 'PR-S01-240910-0002') = 1
       then '✅' else '🔴' end || ' 進貨單那一行是巧克力厚片 40 片 640 元'  as "① 進貨單",
  case when (select count(*) from fin_entries e join inv_receipts r on r.id = e.receipt_id
              where r.doc_no = 'PR-S01-240910-0002' and e.note = '巧克力厚片（跟同行買）' and e.amount = 640 and e.deleted_at is null) = 1
       then '✅' else '🔴' end || ' 每月費用那一筆名稱改好、金額還是 640'  as "② 每月費用",
  case when (select count(*) from inv_receipt_lines l join inv_items i on i.id = l.item_id where i.name = '厚片（沒分口味）') = 0
       then '✅' else '🔴' end || ' 沒有任何單還在用「厚片（沒分口味）」'  as "③ 舊品項";
