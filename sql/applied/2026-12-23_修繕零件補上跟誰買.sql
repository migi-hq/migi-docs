-- 修繕費裡 6 筆買來的東西，補上跟誰買的（2026-12-23 使用者逐筆回答）；MAYU 高雄自由店，金額、日期、細項、名稱都不變
--
--   2024/08/19　延長線　　　　　1,100　蝦皮
--   2024/11/19　螺絲起子、掛鉤　　438　振宇五金
--   2025/02/28　拉線器　　　　　　149　小北百貨
--   2025/05/27　螺絲起子　　　　　134　振宇五金
--   2026/01/13　排水管　　　　　　196　小北百貨
--   2026/04/20　水龍頭零件　　　　268　蝦皮
--
--   一筆一張補登的進貨單（is_history），不動庫存、不進應付；帳上沒寫數量就不編。
--   蝦皮照之前那張：免稅、憑證不填；振宇、小北照統一發票、含稅。
--
-- 🔴 有一筆對不上 ⇒ 整份中止，什麼都不會改。重跑也會中止。

do $$
declare
  v_store uuid := '22222222-2222-2222-2222-222222222222';   -- MAYU 高雄自由店
  v_org   uuid := (select org_id from stores where id = v_store);
  v_code  text := (select code from stores where id = v_store);
  v_owner uuid := (select id from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1);
  v_sup   uuid; v_id uuid; v_entry uuid; v_no text; v_inv boolean;
  v_n int := 0; v_was bigint; v_now bigint; r record;
begin
  select coalesce(sum(amount), 0) into v_was from fin_entries where store_id = v_store and kind = 'expense' and deleted_at is null;

  for r in
    select e.id, e.entry_date, e.amount, e.note, x.sup
      from (values (date '2024-08-19', '延長線', 1100, '蝦皮'),
                   (date '2024-11-19', '螺絲起子、掛鉤', 438, '振宇五金'),
                   (date '2025-02-28', '拉線器', 149, '小北百貨'),
                   (date '2025-05-27', '螺絲起子', 134, '振宇五金'),
                   (date '2026-01-13', '排水管', 196, '小北百貨'),
                   (date '2026-04-20', '水龍頭零件', 268, '蝦皮')) x(d, note, amt, sup)
      join fin_entries e on e.store_id = v_store and e.kind = 'expense' and e.source = 'import' and e.deleted_at is null
                        and e.category_code = 'ops_repair' and e.entry_date = x.d and e.note = x.note and e.amount = x.amt
     order by e.entry_date
  loop
    v_n := v_n + 1;
    select id into strict v_sup from inv_suppliers where org_id = v_org and name = r.sup;
    v_inv := r.sup <> '蝦皮';
    select 'PR-' || v_code || '-' || to_char(r.entry_date, 'YYMMDD') || '-' || lpad((count(*) + 1)::text, 4, '0') into v_no
      from inv_receipts where doc_no like 'PR-' || v_code || '-' || to_char(r.entry_date, 'YYMMDD') || '-%';
    insert into inv_receipts (org_id, store_id, doc_no, supplier_id, received_on, note, total, other, tax_mode, tax, is_history, created_by_staff_id)
    values (v_org, v_store, v_no, v_sup, r.entry_date, '從帳還原；帳上沒寫數量', r.amount, 0,
            case when v_inv then 'incl' else 'exempt' end, case when v_inv then round(r.amount * 5 / 105.0) else 0 end, true, v_owner)
    returning id into v_id;
    update fin_entries set deleted_at = now(), updated_at = now(), updated_by_staff_id = v_owner where id = r.id;
    insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note, source, receipt_id, voucher, created_by_staff_id, updated_by_staff_id)
    values (v_org, v_store, r.entry_date, 'expense', 'ops_repair', r.amount, r.note, 'receipt', v_id, case when v_inv then 'invoice' end, v_owner, v_owner)
    returning id into v_entry;
    insert into inv_receipt_lines (org_id, receipt_id, line_no, kind, item_id, qty, amount, category_code, note, other, fin_entry_id)
    values (v_org, v_id, 1, 'expense', null, null, r.amount, 'ops_repair', r.note, 0, v_entry);
  end loop;
  if v_n <> 6 then raise exception '對到 % 筆（應該是 6 筆），整份不做', v_n; end if;

  select coalesce(sum(amount), 0) into v_now from fin_entries where store_id = v_store and kind = 'expense' and deleted_at is null;
  if v_was <> v_now then raise exception '費用合計變了（% → %），整份不做', v_was, v_now; end if;
  perform set_config('migi.was', v_was::text, true);
end $$;

-- 驗證（單一 SELECT）
with e as (select * from fin_entries where store_id = '22222222-2222-2222-2222-222222222222' and deleted_at is null and kind = 'expense'),
     x as (select e.entry_date, e.note, e.amount, s.name as sup, r.id as rid, r.total, r.is_history, r.pay_later
             from e left join inv_receipts r on r.id = e.receipt_id and r.status = 'posted' left join inv_suppliers s on s.id = r.supplier_id
            where e.category_code = 'ops_repair' and e.note in ('延長線', '螺絲起子、掛鉤', '拉線器', '螺絲起子', '排水管', '水龍頭零件'))
select '① 6 筆都有跟誰買' as 檢查,
       case when count(*) = 6 and count(sup) = 6 and sum(amount) = 2285 then '✅ ' else '🔴 ' end
       || string_agg(to_char(entry_date, 'YYYY/MM/DD') || ' ' || note || ' ' || coalesce(sup, '沒有'), '、' order by entry_date) as 結果 from x
union all
select '② 進貨單', case when count(rid) = 6 and bool_and(is_history and not pay_later and total = amount)
         and not exists (select 1 from inv_moves where ref_id in (select rid from x)) then '✅ ' else '🔴 ' end || count(rid) || ' 張 ' || coalesce(sum(total), 0) || ' 元' from x
union all
select '③ 費用合計沒有變', case when sum(amount)::text = current_setting('migi.was', true) then '✅ ' else '🔴 ' end || to_char(sum(amount), 'FM999,999,999') || ' 元' from e;
