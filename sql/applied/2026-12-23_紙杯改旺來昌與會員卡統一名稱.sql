-- 2026/01/26 紙杯 50 個 100 元（PR-S01-260126-0001）不是跟 MAYU 總部買，是旺來昌（2026-12-23 使用者）
--   供應商 → 旺來昌、品項 MAYU 紙杯 → 紙杯；憑證與稅照旺來昌的設定（統一發票、含稅）。日期、金額、數量不變
--   同一天另一張 1,000 個 2,220 元（PR-S01-260126-0002）是 MAYU 總部，不動
-- 另外：2024/06/24「會員卡 2,000 張（啟點）」→「會員卡 2,000 張」，跟 2024/12/28 的「會員卡」統一（2026-12-23 使用者）；讀卡機、消費機的「啟點」是機器廠牌，不動
-- 對不上就整份中止，什麼都不改；重跑也會中止。
do $$
declare
  v_org   uuid := '11111111-1111-1111-1111-111111111111';
  v_owner uuid := (select id from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1);
  s inv_suppliers%rowtype; v_item uuid; v_id uuid; v_n int;
begin
  select * into strict s from inv_suppliers where org_id = v_org and name = '旺來昌';
  select id into strict v_item from inv_items where org_id = v_org and name = '紙杯';
  select r.id into v_id from inv_receipts r join inv_suppliers m on m.id = r.supplier_id
   where r.org_id = v_org and r.doc_no = 'PR-S01-260126-0001' and r.received_on = date '2026-01-26' and r.total = 100 and m.name = 'MAYU 總部'
     and r.is_history and r.status = 'posted' and r.bill_id is null;
  if v_id is null then raise exception '那張進貨單跟查到的不一樣，沒有改'; end if;

  update inv_receipts set supplier_id = s.id, tax_mode = s.tax_mode, tax = case when s.tax_mode = 'incl' then round(total * 5 / 105.0) else 0 end where id = v_id;
  update inv_receipt_lines set item_id = v_item, note = '紙杯' where receipt_id = v_id and qty = 50 and amount = 100;
  get diagnostics v_n = row_count;
  if v_n <> 1 then raise exception '明細對到 % 行（應該是 1）', v_n; end if;
  update fin_entries e set note = public._inv_receipt_names(e.receipt_id, e.category_code), voucher = s.voucher, updated_at = now(), updated_by_staff_id = v_owner
   where e.receipt_id = v_id and e.deleted_at is null and e.amount = 100;
  get diagnostics v_n = row_count;
  if v_n <> 1 then raise exception '費用對到 % 筆（應該是 1）', v_n; end if;

  update inv_receipt_lines l set note = '會員卡 2,000 張' from inv_receipts r
   where r.id = l.receipt_id and r.org_id = v_org and r.doc_no = 'PR-S01-240624-0003' and l.note = '會員卡 2,000 張（啟點）' and l.amount = 23250;
  get diagnostics v_n = row_count;
  if v_n <> 1 then raise exception '會員卡明細對到 % 行（應該是 1）', v_n; end if;
  update fin_entries e set note = '會員卡 2,000 張', updated_at = now(), updated_by_staff_id = v_owner from inv_receipts r
   where r.id = e.receipt_id and r.doc_no = 'PR-S01-240624-0003' and e.deleted_at is null and e.note = '會員卡 2,000 張（啟點）' and e.amount = 23250;
  get diagnostics v_n = row_count;
  if v_n <> 1 then raise exception '會員卡費用對到 % 筆（應該是 1）', v_n; end if;
end $$;

-- 驗證（單一 SELECT）
with r as (select r.*, s.name as sup from inv_receipts r join inv_suppliers s on s.id = r.supplier_id where r.doc_no in ('PR-S01-260126-0001', 'PR-S01-260126-0002'))
select '① 50 個那張：旺來昌、紙杯、100 元' as 檢查, case when count(*) = 1 and bool_and(r.sup = '旺來昌' and r.total = 100 and i.name = '紙杯' and l.qty = 50 and l.amount = 100) then '✅' else '🔴' end as 結果
  from r join inv_receipt_lines l on l.receipt_id = r.id join inv_items i on i.id = l.item_id where r.doc_no = 'PR-S01-260126-0001'
union all
select '② 費用明細的名稱', case when count(*) = 1 and bool_and(e.note = '紙杯 50 個' and e.amount = 100) then '✅ ' else '🔴 ' end || coalesce(string_agg(e.note, ''), '') from r join fin_entries e on e.receipt_id = r.id and e.deleted_at is null where r.doc_no = 'PR-S01-260126-0001'
union all
select '③ 同一天 1,000 個那張還是 MAYU 總部', case when count(*) = 1 and bool_and(sup = 'MAYU 總部' and total = 2220) then '✅' else '🔴' end from r where doc_no = 'PR-S01-260126-0002'
union all
select '④ 會員卡 2 筆 30,250，名稱都沒有「啟點」', case when count(*) = 2 and sum(amount) = 30250 and bool_and(note not like '%啟點%') then '✅ ' else '🔴 ' end || string_agg(note, '、' order by entry_date)
  from fin_entries where deleted_at is null and kind = 'expense' and category_code = 'mkt_print' and note like '會員卡%';
