/* ============================================================
   跟同行買的厚片、淘寶的鑰匙圈，供應商都改成「MAYU 大順店」
   2026-12-22 使用者指定

   · 「淘寶」是今天才建的，只有鑰匙圈那一張在用 ⇒ 直接改名「MAYU 大順店」，叫貨方式從網路改成自己去買
   · PR-S01-240910-0002（2024/09/10 巧克力厚片 40 片 640）原本沒有供應商 ⇒ 掛上去
   · 兩筆每月費用的名稱一起改；日期、金額、數量、庫存都不動
   · 可以重跑
   ============================================================ */
update inv_suppliers
   set name = 'MAYU 大順店', order_via = 'self', updated_at = now(),
       updated_by_staff_id = (select id from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1)
 where org_id = '11111111-1111-1111-1111-111111111111' and name = '淘寶'
   and not exists (select 1 from inv_suppliers x where x.org_id = inv_suppliers.org_id and x.name = 'MAYU 大順店');

update inv_receipts
   set supplier_id = (select id from inv_suppliers where org_id = '11111111-1111-1111-1111-111111111111' and name = 'MAYU 大順店'),
       note = '馬芬的厚片，跟大順店買'
 where id = 'a6c88ea5-8a6f-4691-8784-f0c34fb668c6' and doc_no = 'PR-S01-240910-0002' and total = 640;

update fin_entries set note = 'MAYU 大順店：巧克力厚片 40 片', updated_at = now()
 where id = '45b898c0-2b9f-4cd8-8ea9-ecda71299263' and amount = 640;
update fin_entries set note = 'MAYU 大順店：鑰匙圈 1000 個', updated_at = now()
 where id = '9e3757b4-b064-4a30-9e17-846aeacc9685' and amount = 14880;

-- 驗證（單一 SELECT）
with s as (select id from inv_suppliers where name = 'MAYU 大順店')
select * from (values
  (1, 'MAYU 大順店的進貨單', (select string_agg(to_char(received_on, 'YYYY/MM/DD') || ' ' || total, '、' order by received_on) from inv_receipts where supplier_id in (select id from s)),
      (select count(*) = 2 and sum(total) = 15520 from inv_receipts where supplier_id in (select id from s) and status = 'posted')),
  (2, '每月費用的名稱', (select string_agg(note || ' ' || amount, '、' order by entry_date) from fin_entries where note like 'MAYU 大順店：%' and deleted_at is null),
      (select count(*) = 2 and sum(amount) = 15520 from fin_entries where note like 'MAYU 大順店：%' and deleted_at is null)),
  (3, '沒有淘寶了，鑰匙圈的預設供應商跟著改', (select s2.name from inv_items i join inv_suppliers s2 on s2.id = i.supplier_id where i.name = '鑰匙圈'),
      not exists (select 1 from inv_suppliers where name = '淘寶') and exists (select 1 from inv_items where name = '鑰匙圈' and supplier_id in (select id from s))),
  (4, '每張進貨單都有供應商', (select count(*) || ' 張沒有' from inv_receipts where supplier_id is null and status = 'posted'),
      not exists (select 1 from inv_receipts where supplier_id is null and status = 'posted'))
) v(序, 檢查, 實際, 通過);
