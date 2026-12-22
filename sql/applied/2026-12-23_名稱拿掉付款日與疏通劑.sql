-- ① 名稱裡的付款日全部拿掉（2026-12-23 使用者：「都拿掉」）：電費 27、勞健保 10、店租 6、加盟月費 1，共 44 筆
--    例：2024年11月電費（2024年12月付款） → 2024年11月電費
--    帳單總額、員工自付的算式留著（那是金額怎麼來的）。日期、金額都不動
-- ② 2025/05/22「水管疏通」184 是跟小北百貨買疏通劑（使用者）⇒ 從勞務費－清潔改成補登的進貨單，記清潔用品
--    帳上沒寫數量，跟其他小北的一樣記 1；is_history，不動庫存、不進應付
-- 對不上就整份中止；重跑也會中止。
do $$
declare
  v_store uuid := '22222222-2222-2222-2222-222222222222';   -- MAYU 高雄自由店
  v_org   uuid := (select org_id from stores where id = v_store);
  v_code  text := (select code from stores where id = v_store);
  v_owner uuid := (select id from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1);
  v_n int; v_was bigint; v_now bigint; v_sup uuid; v_vch text; v_item uuid; v_id uuid; v_no text; v_entry uuid;
begin
  select sum(amount) into v_was from fin_entries where store_id = v_store and kind = 'expense' and deleted_at is null;

  -- ① 「…，2024/11/29 付款）」只拿掉最後那一段；整個括號都在講付款的就整個拿掉
  update fin_entries
     set note = regexp_replace(regexp_replace(note, '，\d{4}/\d{2}/\d{2} 付款）$', '）'), '（[^（），]*付款）$', ''),
         updated_at = now(), updated_by_staff_id = v_owner
   where store_id = v_store and kind = 'expense' and deleted_at is null and note ~ '付款）$';
  get diagnostics v_n = row_count;
  if v_n <> 44 then raise exception '① 付款日對到 % 筆（應該是 44）', v_n; end if;

  -- ②
  update fin_entries set deleted_at = now(), updated_at = now(), updated_by_staff_id = v_owner
   where store_id = v_store and kind = 'expense' and deleted_at is null and category_code = 'ops_clean_svc'
     and entry_date = date '2025-05-22' and note = '水管疏通' and amount = 184;
  get diagnostics v_n = row_count;
  if v_n <> 1 then raise exception '② 水管疏通對到 % 筆（應該是 1）', v_n; end if;
  select id, voucher into strict v_sup, v_vch from inv_suppliers where org_id = v_org and name = '小北百貨';
  insert into inv_items (org_id, name, kind, unit, cost_category, count_cycle, buy_tax, is_stock, supplier_id, created_by_staff_id, updated_by_staff_id)
  select v_org, '疏通劑', 'supply', '瓶', 'ops_clean_sup', 'weekly', 'incl', false, v_sup, v_owner, v_owner
   where not exists (select 1 from inv_items where org_id = v_org and name = '疏通劑');
  select id into strict v_item from inv_items where org_id = v_org and name = '疏通劑';
  select 'PR-' || v_code || '-250522-' || lpad((count(*) + 1)::text, 4, '0') into v_no from inv_receipts where doc_no like 'PR-' || v_code || '-250522-%';
  insert into inv_receipts (org_id, store_id, doc_no, supplier_id, received_on, note, total, other, tax_mode, tax, is_history, created_by_staff_id)
  values (v_org, v_store, v_no, v_sup, date '2025-05-22', '從帳還原；數量推估', 184, 0, 'incl', round(184 * 5 / 105.0), true, v_owner)
  returning id into v_id;
  insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note, source, receipt_id, voucher, created_by_staff_id, updated_by_staff_id)
  values (v_org, v_store, date '2025-05-22', 'expense', 'ops_clean_sup', 184, '疏通劑 1 瓶', 'receipt', v_id, v_vch, v_owner, v_owner)
  returning id into v_entry;
  insert into inv_receipt_lines (org_id, receipt_id, line_no, kind, item_id, qty, amount, category_code, note, other, fin_entry_id)
  values (v_org, v_id, 1, 'expense', v_item, 1, 184, 'ops_clean_sup', '疏通劑', 0, v_entry);

  select sum(amount) into v_now from fin_entries where store_id = v_store and kind = 'expense' and deleted_at is null;
  if v_was <> v_now then raise exception '費用總額變了（% → %），整份不做', v_was, v_now; end if;
  perform set_config('migi.was', v_was::text, true);
end $$;

-- 驗證（單一 SELECT）
with e as (select * from fin_entries where store_id = '22222222-2222-2222-2222-222222222222' and kind = 'expense' and deleted_at is null)
select '① 名稱裡還有付款日的' as 檢查, case when count(*) = 0 then '✅ 0 筆' else '🔴 ' || count(*) || ' 筆' end as 結果 from e where note like '%付款%'
union all
select '② 每個月只有一筆電費、店租、加盟月費', case when count(*) = 0 then '✅' else '🔴 ' || string_agg(note, '、') end
  from (select note from e where note ~ '月(電費|店租|加盟月費)' group by note having count(*) > 1) x
union all
select '③ 疏通劑跟小北百貨買，在清潔用品', case when count(*) = 1 and sum(e.amount) = 184 and bool_and(e.category_code = 'ops_clean_sup' and s.name = '小北百貨') then '✅' else '🔴' end
  from e join inv_receipts r on r.id = e.receipt_id join inv_suppliers s on s.id = r.supplier_id where e.note = '疏通劑 1 瓶'
union all
select '④ 費用總額沒有變', case when sum(amount)::text = current_setting('migi.was', true) then '✅ ' else '🔴 ' end || to_char(sum(amount), 'FM999,999,999') || ' 元' from e
union all
select '⑤ 舉例', string_agg(note, ' ／ ' order by entry_date) from e where note in ('2024年8月電費（6–8 月帳單 36,008）', '2024年11月電費', '2024年10月店租', '2024年10月勞健保費－公司負擔（繳費單 30,870 扣員工自付 2,768）');
