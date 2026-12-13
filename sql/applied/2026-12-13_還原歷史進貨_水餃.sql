/* ============================================================
   還原歷史進貨・第二批：水餃 43 次，2024-08-20～2026-12-10，共 81,025
   做法跟第一批（紅家牛肉麵）一樣：補登的單 is_history = true，不動庫存、不算開始用進貨單的日期。

   友利水餃 37 次 424 包 77,880：1 包 170 → 2024/08/28 起 180 → 2026/02/22 起 190（使用者給的單價，每一筆都除得盡）
   自由黃昏市場水餃攤 6 次 3,145：包數是照金額推估的（700＝4 包、350＝2 包、500＝3 包、195＝1 包），單上有註明

   其中 42 筆帳上本來就有：舊的「水餃」標成刪除，換成進貨單記的那一筆，金額不變。
   2026/12/10 的 30 包 5,700 是使用者補的（帳上漏記）⇒ 12 月費用多 5,700。
   🔴 舊費用的筆數、日期或金額對不上 ⇒ 整份中止，什麼都不會改。重跑也會中止。
   ============================================================ */
do $$
declare
  v_store uuid := '22222222-2222-2222-2222-222222222222';   -- MAYU 高雄自由店
  v_org   uuid := (select org_id from stores where id = v_store);
  v_code  text := (select code from stores where id = v_store);
  v_yl    uuid := (select id from inv_suppliers where name = '友利水餃');
  v_mk    uuid := (select id from inv_suppliers where name = '自由黃昏市場水餃攤');
  v_item  uuid := (select id from inv_items where name = '水餃' and unit = '包');
  v_owner uuid := (select id from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1);
  v_old   uuid; v_id uuid; v_no text; v_entry uuid; n record; v_c int := 0;
begin
  if v_yl is null or v_mk is null or v_item is null then raise exception '找不到友利水餃、自由黃昏市場水餃攤或水餃這個品項'; end if;
  for n in select * from (values
  ('2024-08-20', 1, 170, false),
  ('2024-08-24', 3, 510, false),
  ('2024-08-28', 10, 1800, false),
  ('2024-09-10', 20, 3600, false),
  ('2024-09-27', 30, 5400, false),
  ('2024-10-20', 20, 3600, false),
  ('2024-11-03', 10, 1800, false),
  ('2024-11-15', 10, 1800, false),
  ('2024-12-04', 4, 700, true),
  ('2024-12-05', 5, 900, false),
  ('2024-12-19', 5, 900, false),
  ('2024-12-28', 4, 700, true),
  ('2025-01-11', 5, 900, false),
  ('2025-01-14', 5, 900, false),
  ('2025-01-15', 4, 700, true),
  ('2025-02-04', 1, 195, true),
  ('2025-02-05', 10, 1800, false),
  ('2025-03-16', 10, 1800, false),
  ('2025-04-05', 10, 1800, false),
  ('2025-04-26', 10, 1800, false),
  ('2025-05-12', 10, 1800, false),
  ('2025-06-09', 2, 350, true),
  ('2025-06-17', 10, 1800, false),
  ('2025-07-08', 3, 500, true),
  ('2025-07-17', 10, 1800, false),
  ('2025-08-04', 10, 1800, false),
  ('2025-08-25', 10, 1800, false),
  ('2025-09-15', 10, 1800, false),
  ('2025-10-01', 10, 1800, false),
  ('2025-10-18', 10, 1800, false),
  ('2025-11-17', 10, 1800, false),
  ('2026-01-29', 10, 1800, false),
  ('2026-02-22', 10, 1900, false),
  ('2026-03-12', 10, 1900, false),
  ('2026-03-25', 10, 1900, false),
  ('2026-05-07', 10, 1900, false),
  ('2026-05-20', 10, 1900, false),
  ('2026-06-05', 10, 1900, false),
  ('2026-07-01', 20, 3800, false),
  ('2026-07-29', 10, 1900, false),
  ('2026-08-12', 10, 1900, false),
  ('2026-09-27', 30, 5700, false),
  ('2026-12-10', 30, 5700, false)   -- 帳上漏記，使用者 12/13 補
  ) v(d, q, a, mk) loop
    -- 一筆換一筆：同一天、同金額的舊費用要剛好找得到
    if n.d <> '2026-12-10' then
    update fin_entries set deleted_at = now(), updated_at = now(), updated_by_staff_id = v_owner
     where id = (select id from fin_entries where store_id = v_store and kind = 'expense' and source = 'import' and deleted_at is null
                                              and note = '水餃' and entry_date = n.d::date and amount = n.a limit 1)
    returning id into v_old;
    if v_old is null then raise exception '% 的水餃 % 元在每月費用裡找不到', n.d, n.a; end if;
    elsif exists (select 1 from fin_entries where store_id = v_store and deleted_at is null and entry_date = n.d::date and note like '%水餃%') then
      raise exception '12/10 的水餃已經有一筆了';
    end if;
    select 'PR-' || v_code || '-' || to_char(n.d::date, 'YYMMDD') || '-' || lpad((count(*) + 1)::text, 4, '0') into v_no
      from inv_receipts where doc_no like 'PR-' || v_code || '-' || to_char(n.d::date, 'YYMMDD') || '-%';
    insert into inv_receipts (org_id, store_id, doc_no, supplier_id, received_on, note, total, tax_mode, tax, is_history, created_by_staff_id)
    values (v_org, v_store, v_no, case when n.mk then v_mk else v_yl end, n.d::date, case when n.mk then '包數照金額推估' end, n.a, 'exempt', 0, true, v_owner)
    returning id into v_id;
    insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note, source, receipt_id, voucher, created_by_staff_id, updated_by_staff_id)
    values (v_org, v_store, n.d::date, 'expense', 'cogs_food', n.a, case when n.mk then '自由黃昏市場水餃攤：水餃' else '友利水餃：水餃' end, 'receipt', v_id, 'none', v_owner, v_owner)
    returning id into v_entry;
    insert into inv_receipt_lines (org_id, receipt_id, line_no, kind, item_id, qty, amount, category_code, fin_entry_id)
    values (v_org, v_id, 1, 'item', v_item, n.q, n.a, 'cogs_food', v_entry);
    v_c := v_c + 1;
  end loop;
  if exists (select 1 from fin_entries where store_id = v_store and source = 'import' and deleted_at is null and note = '水餃') then
    raise exception '還有沒換到的舊費用';
  end if;
end $$;

with h as (select r.*, s.name sup from inv_receipts r join inv_suppliers s on s.id = r.supplier_id
            where r.is_history and s.name in ('友利水餃', '自由黃昏市場水餃攤')),
     l as (select * from inv_receipt_lines where receipt_id in (select id from h)),
     e as (select * from fin_entries where receipt_id in (select id from h) and deleted_at is null)
select * from (values
  (1, '友利水餃', (select count(*) || ' 張 ' || trim_scale(sum(l.qty)) || ' 包 ' || sum(h.total) from h join l on l.receipt_id = h.id where sup = '友利水餃'),
      (select count(*) = 37 and sum(l.qty) = 424 and sum(h.total) = 77880 from h join l on l.receipt_id = h.id where sup = '友利水餃')),
  (2, '自由黃昏市場水餃攤', (select count(*) || ' 張 ' || trim_scale(sum(l.qty)) || ' 包 ' || sum(h.total) from h join l on l.receipt_id = h.id where sup <> '友利水餃'),
      (select count(*) = 6 and sum(l.qty) = 18 and sum(h.total) = 3145 from h join l on l.receipt_id = h.id where sup <> '友利水餃')),
  (3, '友利每包單價只有三種', (select string_agg(p::text, '、' order by p) from (select distinct trim_scale(l.amount / l.qty) p from h join l on l.receipt_id = h.id where sup = '友利水餃') z),
      (select array_agg(distinct l.amount / l.qty order by l.amount / l.qty) = array[170, 180, 190]::numeric[] from h join l on l.receipt_id = h.id where sup = '友利水餃')),
  (4, '每張單＝每月費用，舊的都換掉了', (select count(*) || ' 筆舊的還在' from fin_entries where source = 'import' and note = '水餃' and deleted_at is null),
      (select count(*) from e) = 43 and (select sum(amount) from e) = 81025 and not exists (select 1 from h left join e on e.receipt_id = h.id where e.amount is distinct from h.total or e.entry_date <> h.received_on)
      and not exists (select 1 from fin_entries where source = 'import' and note = '水餃' and deleted_at is null)),
  (5, '庫存沒被動到、沒有混進應付', (select count(*) || ' 筆異動' from inv_moves where ref_id in (select id from h)), not exists (select 1 from inv_moves where ref_id in (select id from h)) and not exists (select 1 from h where pay_later))
) v(序, 檢查, 實際, 通過);
