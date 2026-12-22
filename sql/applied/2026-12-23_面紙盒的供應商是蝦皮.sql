/* ============================================================
   面紙盒（2024/08/13，914 元，PR-S01-240813-0001）的供應商補上「蝦皮」
   2026-12-23 使用者

   · 新增供應商「蝦皮」：網路買、當場付清、免稅或無發票（之後可以在供應商頁改）
   · 面紙盒的預設供應商、每月費用的名稱一起補；日期、金額不動
   · 可以重跑
   ============================================================ */
insert into inv_suppliers (org_id, name, order_via, pay_terms, tax_mode, created_by_staff_id, updated_by_staff_id)
select o.id, '蝦皮', 'web', 'on_receipt', 'exempt', st.id, st.id
  from orgs o
  left join lateral (select id from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1) st on true
 where o.id = '11111111-1111-1111-1111-111111111111'
   and not exists (select 1 from inv_suppliers where org_id = o.id and name = '蝦皮');

update inv_receipts
   set supplier_id = (select id from inv_suppliers where org_id = '11111111-1111-1111-1111-111111111111' and name = '蝦皮'),
       tax_mode = 'exempt', tax = 0
 where org_id = '11111111-1111-1111-1111-111111111111' and doc_no = 'PR-S01-240813-0001' and total = 914 and is_history;

update inv_items
   set supplier_id = (select id from inv_suppliers where org_id = '11111111-1111-1111-1111-111111111111' and name = '蝦皮'), updated_at = now()
 where org_id = '11111111-1111-1111-1111-111111111111' and name = '面紙盒';

update fin_entries e set note = '蝦皮：面紙盒 1 批', updated_at = now()
  from inv_receipts r
 where r.id = e.receipt_id and r.doc_no = 'PR-S01-240813-0001' and r.total = 914 and e.amount = 914 and e.deleted_at is null;

-- 驗證（單一 SELECT）
select * from (values
  (1, '那張進貨單', (select s.name || ' ' || to_char(r.received_on, 'YYYY/MM/DD') || ' ' || r.total from inv_receipts r join inv_suppliers s on s.id = r.supplier_id where r.doc_no = 'PR-S01-240813-0001'),
      exists (select 1 from inv_receipts r join inv_suppliers s on s.id = r.supplier_id where r.doc_no = 'PR-S01-240813-0001' and s.name = '蝦皮' and r.total = 914)),
  (2, '每月費用的名稱', (select string_agg(note || ' ' || amount, '、') from fin_entries where note like '蝦皮：%' and deleted_at is null),
      (select count(*) = 1 and sum(amount) = 914 from fin_entries where note like '蝦皮：%' and deleted_at is null)),
  (3, '每張進貨單都有供應商', (select count(*) || ' 張沒有' from inv_receipts where supplier_id is null and status = 'posted'),
      not exists (select 1 from inv_receipts where supplier_id is null and status = 'posted'))
) v(序, 檢查, 實際, 通過);
