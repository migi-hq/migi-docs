-- 燈泡、照明燈改成跟振宇五金買的（2026-12-23 使用者確認）；MAYU 高雄自由店，金額與日期都不變
--
--   2025/05/28　燈泡　　227　修繕費
--   2025/12/31　照明燈　425　職工福利 → 修繕費（原名「員工烤肉照明燈」；燈烤完肉留在店裡用）
--   2026/06/24　燈泡　　129　修繕費
--   2026/09/15　照明燈　465　修繕費
--
--   新增供應商「振宇五金」（自己去買、當場付清、統一發票，同九乘九）。
--   一筆一張補登的進貨單（is_history），不動庫存、不進應付；帳上沒寫數量就不編。
--
-- 🔴 有一筆對不上 ⇒ 整份中止，什麼都不會改。重跑也會中止。

do $$
declare
  v_store uuid := '22222222-2222-2222-2222-222222222222';   -- MAYU 高雄自由店
  v_org   uuid := (select org_id from stores where id = v_store);
  v_code  text := (select code from stores where id = v_store);
  v_owner uuid := (select id from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1);
  v_sup   uuid; v_id uuid; v_entry uuid; v_no text;
  v_n int := 0; v_was bigint; v_now bigint; r record;
begin
  select coalesce(sum(amount), 0) into v_was from fin_entries where store_id = v_store and kind = 'expense' and deleted_at is null;

  insert into inv_suppliers (org_id, name, order_via, pay_terms, pay_methods, voucher, tax_mode, created_by_staff_id, updated_by_staff_id)
  select v_org, '振宇五金', 'self', 'on_receipt', array['card', 'cash'], 'invoice', 'incl', v_owner, v_owner
   where not exists (select 1 from inv_suppliers where org_id = v_org and name = '振宇五金');
  select id into strict v_sup from inv_suppliers where org_id = v_org and name = '振宇五金';

  for r in
    select e.id, e.entry_date, e.amount, x.new_note
      from (values (date '2025-05-28', '燈泡', 'ops_repair', 227, '燈泡'),
                   (date '2025-12-31', '員工烤肉照明燈', 'pay_welfare', 425, '照明燈'),
                   (date '2026-06-24', '燈泡', 'ops_repair', 129, '燈泡'),
                   (date '2026-09-15', '照明燈', 'ops_repair', 465, '照明燈')) x(d, note, cat, amt, new_note)
      join fin_entries e on e.store_id = v_store and e.kind = 'expense' and e.source = 'import' and e.deleted_at is null
                        and e.entry_date = x.d and e.note = x.note and e.category_code = x.cat and e.amount = x.amt
     order by e.entry_date
  loop
    v_n := v_n + 1;
    select 'PR-' || v_code || '-' || to_char(r.entry_date, 'YYMMDD') || '-' || lpad((count(*) + 1)::text, 4, '0') into v_no
      from inv_receipts where doc_no like 'PR-' || v_code || '-' || to_char(r.entry_date, 'YYMMDD') || '-%';
    insert into inv_receipts (org_id, store_id, doc_no, supplier_id, received_on, note, total, other, tax_mode, tax, is_history, created_by_staff_id)
    values (v_org, v_store, v_no, v_sup, r.entry_date, '從帳還原；帳上沒寫數量', r.amount, 0, 'incl', round(r.amount * 5 / 105.0), true, v_owner)
    returning id into v_id;
    update fin_entries set deleted_at = now(), updated_at = now(), updated_by_staff_id = v_owner where id = r.id;
    insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note, source, receipt_id, voucher, created_by_staff_id, updated_by_staff_id)
    values (v_org, v_store, r.entry_date, 'expense', 'ops_repair', r.amount, r.new_note, 'receipt', v_id, 'invoice', v_owner, v_owner)
    returning id into v_entry;
    insert into inv_receipt_lines (org_id, receipt_id, line_no, kind, item_id, qty, amount, category_code, note, other, fin_entry_id)
    values (v_org, v_id, 1, 'expense', null, null, r.amount, 'ops_repair', r.new_note, 0, v_entry);
  end loop;
  if v_n <> 4 then raise exception '對到 % 筆（應該是 4 筆），整份不做', v_n; end if;

  select coalesce(sum(amount), 0) into v_now from fin_entries where store_id = v_store and kind = 'expense' and deleted_at is null;
  if v_was <> v_now then raise exception '費用合計變了（% → %），整份不做', v_was, v_now; end if;
  perform set_config('migi.was', v_was::text, true);
end $$;

-- 驗證（單一 SELECT）
with e as (select * from fin_entries where store_id = '22222222-2222-2222-2222-222222222222' and deleted_at is null and kind = 'expense'),
     r as (select r.* from inv_receipts r join inv_suppliers s on s.id = r.supplier_id where s.name = '振宇五金' and r.status = 'posted'),
     x as (select e.*, r.id as rid from e left join r on r.id = e.receipt_id where e.note in ('燈泡', '照明燈', '員工烤肉照明燈'))
select '① 燈泡 2 筆、照明燈 2 筆都接到振宇五金' as 檢查,
       case when count(*) = 4 and count(rid) = 4 and count(*) filter (where note = '燈泡') = 2 and count(*) filter (where note = '照明燈') = 2
                 and bool_and(category_code = 'ops_repair') then '✅ ' else '🔴 ' end
       || count(*) || ' 筆 ' || sum(amount) || ' 元，接到的 ' || count(rid) || ' 筆' as 結果 from x
union all
select '② 振宇五金的進貨單',
       case when count(*) = 4 and sum(total) = 1246 and bool_and(is_history and not pay_later)
                 and not exists (select 1 from inv_moves where ref_id in (select id from r)) then '✅ ' else '🔴 ' end
       || count(*) || ' 張 ' || coalesce(sum(total), 0) || ' 元' from r
union all
select '③ 每張單的明細等於總額',
       case when not exists (select 1 from r where r.total <> (select coalesce(sum(l.amount), 0) from inv_receipt_lines l where l.receipt_id = r.id)) then '✅' else '🔴 對不起來' end
union all
select '④ 費用合計沒有變', case when sum(amount)::text = current_setting('migi.was', true) then '✅ ' else '🔴 ' end || to_char(sum(amount), 'FM999,999,999') || ' 元' from e;
