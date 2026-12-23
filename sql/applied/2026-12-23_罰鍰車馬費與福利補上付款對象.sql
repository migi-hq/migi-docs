-- 罰鍰、WorkDo、車馬費、氣球、中秋禮盒、急救用品 14 筆補上付款對象（2026-12-23 使用者逐筆回答）；MAYU 高雄自由店，金額、日期、細項都不變
--
--   直接填付款對象的 11 筆 85,530 元
--     都發局罰鍰 6 筆 → 高雄市政府都發局；WorkDo 年費 → WorkDo；車馬費、計程車資 → KOL 伯夷；車馬費 → 長勝；開幕氣球佈置 → 氣球雄派對
--   買東西的 3 筆 7,313 元 ⇒ 換成進貨單（補登的 is_history，不動庫存、不進應付）
--     中秋節禮盒 2 筆 → E3選物；急救用品 → 丁丁藥局
--   名稱不重複寫付款對象：車馬費（伯夷，網紅）→ 車馬費；計程車資（伯夷，網紅）→ 計程車資；車馬費（長勝，麻將桌廠商）→ 車馬費（「麻將桌廠商」記在長勝的備註）
--   憑證：丁丁藥局照統一發票；E3選物不知道給什麼，先不填
--
-- 🔴 有一筆對不上 ⇒ 整份中止，什麼都不會改。重跑也會中止。

do $$
declare
  v_store uuid := '22222222-2222-2222-2222-222222222222';   -- MAYU 高雄自由店
  v_org   uuid := (select org_id from stores where id = v_store);
  v_code  text := (select code from stores where id = v_store);
  v_owner uuid := (select id from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1);
  s inv_suppliers%rowtype; v_id uuid; v_entry uuid; v_no text;
  v_n int := 0; v_sum bigint := 0; v_buy int := 0; v_buysum bigint := 0; v_was bigint; v_now bigint; r record;
begin
  select coalesce(sum(amount), 0) into v_was from fin_entries where store_id = v_store and kind = 'expense' and deleted_at is null;

  for r in select * from (values ('高雄市政府都發局', 'other', null, null, null), ('WorkDo', 'software', null, null, null), ('KOL 伯夷', 'other', null, null, null),
                                 ('長勝', 'other', null, null, '麻將桌廠商'), ('氣球雄派對', 'other', null, null, null),
                                 ('E3選物', 'goods', null, 'exempt', null), ('丁丁藥局', 'goods', 'invoice', 'incl', null)) t(nm, k, vch, tax, memo)
  loop
    if exists (select 1 from inv_suppliers where org_id = v_org and lower(btrim(name)) = lower(r.nm)) then raise exception '名單上已經有「%」', r.nm; end if;
    insert into inv_suppliers (org_id, name, payee_kind, order_via, pay_terms, voucher, tax_mode, note, created_by_staff_id, updated_by_staff_id)
    values (v_org, r.nm, r.k, case when r.k = 'goods' then 'self' end, case when r.k = 'goods' then 'on_receipt' end, r.vch, r.tax, r.memo, v_owner, v_owner);
  end loop;

  for r in
    select e.id, e.entry_date, e.amount, e.category_code, x.sup, x.goods, coalesce(x.new_note, e.note) as new_note
      from (values
        (date '2025-02-28', '都發局罰鍰', 10000, '高雄市政府都發局', false, null),
        (date '2025-03-31', '都發局罰鍰', 10000, '高雄市政府都發局', false, null),
        (date '2025-04-30', '都發局罰鍰', 10000, '高雄市政府都發局', false, null),
        (date '2025-05-19', '都發局罰鍰', 10000, '高雄市政府都發局', false, null),
        (date '2025-06-17', '都發局罰鍰', 10000, '高雄市政府都發局', false, null),
        (date '2025-07-18', '都發局罰鍰', 10000, '高雄市政府都發局', false, null),
        (date '2024-08-12', 'WorkDo 年費（9 人）', 6480, 'WorkDo', false, null),
        (date '2026-10-19', '車馬費（伯夷，網紅）', 5840, 'KOL 伯夷', false, '車馬費'),
        (date '2026-10-19', '計程車資（伯夷，網紅）', 210, 'KOL 伯夷', false, '計程車資'),
        (date '2026-11-28', '車馬費（長勝，麻將桌廠商）', 10000, '長勝', false, '車馬費'),
        (date '2024-08-23', '開幕氣球佈置', 3000, '氣球雄派對', false, null),
        (date '2024-09-14', '中秋節禮盒', 4640, 'E3選物', true, null),
        (date '2025-10-06', '中秋節禮盒', 2394, 'E3選物', true, null),
        (date '2025-09-22', '急救用品（OK 繃、藥膏）', 279, '丁丁藥局', true, null)) x(d, note, amt, sup, goods, new_note)
      join fin_entries e on e.store_id = v_store and e.kind = 'expense' and e.source = 'import' and e.deleted_at is null and e.supplier_id is null
                        and e.entry_date = x.d and e.note = x.note and e.amount = x.amt
     order by e.entry_date
  loop
    select * into strict s from inv_suppliers where org_id = v_org and name = r.sup;
    if not r.goods then
      update fin_entries set supplier_id = s.id, note = r.new_note, updated_at = now(), updated_by_staff_id = v_owner where id = r.id;
      v_n := v_n + 1; v_sum := v_sum + r.amount;
    else
      select 'PR-' || v_code || '-' || to_char(r.entry_date, 'YYMMDD') || '-' || lpad((coalesce(max(right(doc_no, 4)::int), 0) + 1)::text, 4, '0') into v_no
        from inv_receipts where doc_no like 'PR-' || v_code || '-' || to_char(r.entry_date, 'YYMMDD') || '-%';
      insert into inv_receipts (org_id, store_id, doc_no, supplier_id, received_on, note, total, other, tax_mode, tax, is_history, created_by_staff_id)
      values (v_org, v_store, v_no, s.id, r.entry_date, '從帳還原；帳上沒寫數量', r.amount, 0, s.tax_mode,
              case when s.tax_mode = 'incl' then round(r.amount * 5 / 105.0) else 0 end, true, v_owner)
      returning id into v_id;
      update fin_entries set deleted_at = now(), updated_at = now(), updated_by_staff_id = v_owner where id = r.id;
      insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note, source, receipt_id, voucher, created_by_staff_id, updated_by_staff_id)
      values (v_org, v_store, r.entry_date, 'expense', r.category_code, r.amount, r.new_note, 'receipt', v_id, s.voucher, v_owner, v_owner)
      returning id into v_entry;
      insert into inv_receipt_lines (org_id, receipt_id, line_no, kind, item_id, qty, amount, category_code, note, other, fin_entry_id)
      values (v_org, v_id, 1, 'expense', null, null, r.amount, r.category_code, r.new_note, 0, v_entry);
      v_buy := v_buy + 1; v_buysum := v_buysum + r.amount;
    end if;
  end loop;
  if v_n <> 11 or v_sum <> 85530 then raise exception '直接填的對到 % 筆 % 元（應該是 11 筆 85530），整份不做', v_n, v_sum; end if;
  if v_buy <> 3 or v_buysum <> 7313 then raise exception '買東西的對到 % 筆 % 元（應該是 3 筆 7313），整份不做', v_buy, v_buysum; end if;

  select coalesce(sum(amount), 0) into v_now from fin_entries where store_id = v_store and kind = 'expense' and deleted_at is null;
  if v_was <> v_now then raise exception '費用合計變了（% → %），整份不做', v_was, v_now; end if;
  perform set_config('migi.was', v_was::text, true);
end $$;

-- 驗證（單一 SELECT）
with e as (select e.*, coalesce(r.supplier_id, e.supplier_id) as sid from fin_entries e left join inv_receipts r on r.id = e.receipt_id
            where e.store_id = '22222222-2222-2222-2222-222222222222' and e.deleted_at is null and e.kind = 'expense'),
     q as (select s.name, count(e.id) n, sum(e.amount) a from inv_suppliers s join e on e.sid = s.id
            where s.name in ('高雄市政府都發局', 'WorkDo', 'KOL 伯夷', '長勝', '氣球雄派對', 'E3選物', '丁丁藥局') group by 1)
select '① 新的七家' as 檢查, case when count(*) = 7 and sum(n) = 14 and sum(a) = 92843 then '✅ ' else '🔴 ' end || string_agg(name || ' ' || n || ' 筆 ' || a || ' 元', '、' order by a desc) as 結果 from q
union all
select '② 進貨單 3 張、明細等於總額', case when count(*) = 3 and sum(r.total) = 7313
         and bool_and(r.is_history and not r.pay_later and r.total = (select sum(l.amount) from inv_receipt_lines l where l.receipt_id = r.id)) then '✅ ' else '🔴 ' end || count(*) || ' 張 ' || sum(r.total) || ' 元'
  from inv_receipts r join inv_suppliers s on s.id = r.supplier_id where s.name in ('E3選物', '丁丁藥局')
union all
select '③ 名稱沒有重複寫付款對象', case when not exists (select 1 from e where note like '%伯夷%' or note like '%長勝%') then '✅' else '🔴' end
union all
select '④ 費用合計沒有變', case when sum(amount)::text = current_setting('migi.was', true) then '✅ ' else '🔴 ' end || to_char(sum(amount), 'FM999,999,999') || ' 元' from e;
