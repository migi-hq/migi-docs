-- A4立牌、標籤紙改成跟九乘九買的（2026-12-23 使用者確認）；滅火器的單位改成「支」（使用者：1 支）
--   MAYU 高雄自由店。金額、日期、細項都不變。
--
--   ① 2025/02/04　A4立牌 108 ＋ 標籤紙 90 ⇒ 一張進貨單 198（兩樣各一行，細項照舊：印刷品、文具用品）
--      2025/03/16　A4立牌 108 ⇒ 一張
--      2025/12/08　A4立牌 204 ⇒ 一張
--      做法同九乘九那 17 張：補登的進貨單（is_history），不動庫存、不進應付；帳上沒寫數量就不編
--   ② 財產清冊 S01-LV-033 滅火器：1 批 → 1 支
--
-- 🔴 筆數或金額有一項對不上 ⇒ 整份中止，什麼都不會改。重跑也會中止。

do $$
declare
  v_store uuid := '22222222-2222-2222-2222-222222222222';   -- MAYU 高雄自由店
  v_org   uuid := (select org_id from stores where id = v_store);
  v_code  text := (select code from stores where id = v_store);
  v_owner uuid := (select id from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1);
  v_sup   uuid;
  v_n int := 0; v_sum bigint := 0; v_docs int := 0; v_line int;
  v_was bigint; v_now bigint; v_id uuid; v_no text; v_entry uuid; d record; r record;
begin
  select id into strict v_sup from inv_suppliers where org_id = v_org and name = '九乘九';
  select coalesce(sum(amount), 0) into v_was from fin_entries where store_id = v_store and kind = 'expense' and deleted_at is null;

  -- ① 一天一張進貨單
  for d in
    select entry_date, sum(amount)::bigint as total from fin_entries
     where store_id = v_store and kind = 'expense' and deleted_at is null and source = 'import'
       and ((note = 'A4立牌' and category_code = 'mkt_print') or (note = '標籤紙' and category_code = 'adm_office'))
     group by entry_date order by entry_date
  loop
    v_docs := v_docs + 1; v_line := 0;
    select 'PR-' || v_code || '-' || to_char(d.entry_date, 'YYMMDD') || '-' || lpad((count(*) + 1)::text, 4, '0') into v_no
      from inv_receipts where doc_no like 'PR-' || v_code || '-' || to_char(d.entry_date, 'YYMMDD') || '-%';
    insert into inv_receipts (org_id, store_id, doc_no, supplier_id, received_on, note, total, other, tax_mode, tax, is_history, created_by_staff_id)
    values (v_org, v_store, v_no, v_sup, d.entry_date, '從帳還原；帳上沒寫數量', d.total, 0, 'incl', round(d.total * 5 / 105.0), true, v_owner)
    returning id into v_id;

    for r in
      select id, amount, note, category_code from fin_entries
       where store_id = v_store and kind = 'expense' and deleted_at is null and source = 'import' and entry_date = d.entry_date
         and ((note = 'A4立牌' and category_code = 'mkt_print') or (note = '標籤紙' and category_code = 'adm_office'))
       order by note
    loop
      v_line := v_line + 1; v_n := v_n + 1; v_sum := v_sum + r.amount;
      update fin_entries set deleted_at = now(), updated_at = now(), updated_by_staff_id = v_owner where id = r.id;
      insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note, source, receipt_id, voucher, created_by_staff_id, updated_by_staff_id)
      values (v_org, v_store, d.entry_date, 'expense', r.category_code, r.amount, r.note, 'receipt', v_id, 'invoice', v_owner, v_owner)
      returning id into v_entry;
      insert into inv_receipt_lines (org_id, receipt_id, line_no, kind, item_id, qty, amount, category_code, note, other, fin_entry_id)
      values (v_org, v_id, v_line, 'expense', null, null, r.amount, r.category_code, r.note, 0, v_entry);
    end loop;
  end loop;
  if v_docs <> 3 or v_n <> 4 or v_sum <> 510 then raise exception '① 對到 % 張 % 筆 % 元（應該是 3 張 4 筆 510 元）', v_docs, v_n, v_sum; end if;

  -- ② 滅火器
  update fin_assets set unit = '支', updated_at = now(), updated_by_staff_id = v_owner
   where store_id = v_store and code = 'S01-LV-033' and name = '滅火器' and qty = 1 and unit = '批' and deleted_at is null;
  get diagnostics v_n = row_count;
  if v_n <> 1 then raise exception '② 滅火器對到 % 筆（應該是 1）', v_n; end if;

  select coalesce(sum(amount), 0) into v_now from fin_entries where store_id = v_store and kind = 'expense' and deleted_at is null;
  if v_was <> v_now then raise exception '費用合計變了（% → %），整份不做', v_was, v_now; end if;
  perform set_config('migi.was', v_was::text, true);
end $$;

-- 驗證（單一 SELECT）
with e as (select * from fin_entries where store_id = '22222222-2222-2222-2222-222222222222' and deleted_at is null and kind = 'expense'),
     r as (select r.* from inv_receipts r join inv_suppliers s on s.id = r.supplier_id where s.name = '九乘九' and r.status = 'posted'),
     x as (select e.*, r.id as rid from e left join r on r.id = e.receipt_id where e.note in ('A4立牌', '標籤紙'))
select '① 立牌與標籤紙都是九乘九' as 檢查,
       case when count(*) = 4 and count(rid) = 4 and sum(amount) = 510 then '✅ 4 筆 510 元' else '🔴 ' || count(*) || ' 筆，接到九乘九的 ' || count(rid) || ' 筆' end as 結果 from x
union all
select '② 九乘九的進貨單',
       case when count(*) = 20 and sum(total) = 4766 and bool_and(is_history and not pay_later)
                 and not exists (select 1 from inv_moves where ref_id in (select id from r)) then '✅ ' else '🔴 ' end
       || count(*) || ' 張 ' || sum(total) || ' 元' from r
union all
select '③ 每張單的明細加起來等於總額',
       case when not exists (select 1 from r where r.total <> (select coalesce(sum(l.amount), 0) from inv_receipt_lines l where l.receipt_id = r.id)) then '✅' else '🔴 對不起來' end
union all
select '④ 滅火器', coalesce((select case when qty = 1 and unit = '支' then '✅ ' else '🔴 ' end || code || '　' || qty || ' ' || unit from fin_assets where code = 'S01-LV-033' and deleted_at is null), '🔴 找不到')
union all
select '⑤ 費用合計沒有變', case when sum(amount)::text = current_setting('migi.was', true) then '✅ ' else '🔴 ' end || to_char(sum(amount), 'FM999,999,999') || ' 元' from e;
