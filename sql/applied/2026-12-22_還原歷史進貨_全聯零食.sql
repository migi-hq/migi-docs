/* ============================================================
   還原歷史進貨：全聯的零食 42 筆，共 6,212（2024/09/26～2026/04/29，自由店）
   2026-12-22 使用者：「先補零食」；供應商全聯是 12-13 線上表單填的

   · 帳上只有「零食＋金額」（一筆寫「餅乾」），買哪幾種查不出來 ⇒ 都用品項「零食」
   · 包數是推估的：使用者說一次通常買 1～3 包，單買的 72、84 元就是一包的價錢
     ⇒ 72、84 記 1 包；120～180 記 2 包；198、250 記 3 包。一包都落在 60～90 元，共 84 包。單子備註有註明
   · 一筆費用變一張進貨單：日期、金額不變；含稅、當場付清
   · 做法跟小北百貨一樣：is_history，不動庫存、不進應付；舊的 42 筆費用標刪除、換成進貨單記的 ⇒ 每月損益不變
   🔴 舊費用的筆數、日期、金額或名稱對不上 ⇒ 整份中止，什麼都不會改。重跑也會中止。
   ============================================================ */
create temp table _xs (id uuid, d date, t bigint, nt text, q int);
insert into _xs values
('9edc617e-f934-4dd2-9bb2-90f9ba72e2b9','2024-09-26',250,'零食',3),('07a1c45b-baee-43fa-876b-a860c0783794','2024-12-05',120,'零食',2),
('c757789c-8704-42c8-a679-4fcc0cb9a3d6','2024-12-16',175,'餅乾',2),('4a5bf017-0178-4a47-b8ea-a0571a2fcdc9','2024-12-29',168,'零食',2),
('8f4cf71f-0150-48a2-87e7-27b663cd3c47','2025-01-07',144,'零食',2),('d807d45f-b7ce-4ea5-b57a-89f56280cf7b','2025-01-25',144,'零食',2),
('566de351-5d96-4695-8bcb-d7772ebd65eb','2025-02-04',144,'零食',2),('0b6258d2-a66e-4efe-9e3a-9d214195bfa4','2025-02-24',72,'零食',1),
('a8dffc59-f6d5-4adf-a8d5-350d15a93193','2025-02-28',198,'零食',3),('8e3a0f0d-97ce-4a3a-86cd-1cb00b7d0804','2025-03-08',84,'零食',1),
('edde676c-b485-4e46-85bc-3db653f727f2','2025-03-17',144,'零食',2),('1a840467-5894-4fca-a8a4-e9ff918f5ebd','2025-03-29',180,'零食',2),
('8ae25a26-7c5a-4943-bf1e-f8c5efb2f3be','2025-04-09',144,'零食',2),('153ba5e8-6a3b-4da6-bed6-c8cffb29aa5a','2025-04-25',152,'零食',2),
('ed457ac9-bd40-49ab-a03d-1f24b051fe35','2025-05-08',144,'零食',2),('e5f5772f-5139-458e-bced-16f3556e9c62','2025-05-16',144,'零食',2),
('d32f2770-343a-429b-b7a1-88e07c54e81e','2025-05-27',152,'零食',2),('82065ad4-2dec-4a0c-8bfa-81654951a7f0','2025-06-06',158,'零食',2),
('86a932f2-47df-4b3b-9d9f-c3dbfd68a655','2025-06-20',168,'零食',2),('3508d031-0df5-43c2-bd5a-ed9af6a4e675','2025-06-28',178,'零食',2),
('bdf7d736-b684-42d0-8a33-20d83dd6d830','2025-07-04',132,'零食',2),('6c3acfd0-6504-4e2e-9937-cad33f915e39','2025-07-26',132,'零食',2),
('0b94a1f4-d666-4db5-b135-fdbb2bac37b7','2025-08-01',132,'零食',2),('ea431722-28eb-4f01-beed-79be17c56c9a','2025-08-08',134,'零食',2),
('e44bd2cd-d244-42f4-9dcc-2618cc29b302','2025-08-18',129,'零食',2),('e3bf9193-979a-491f-89e6-f294e298cb9a','2025-08-25',131,'零食',2),
('f8b0e83f-f64f-4911-9813-7358399d59aa','2025-09-03',131,'零食',2),('29f3a594-73b0-454f-b95a-9cfbeed2cbfb','2025-09-12',178,'零食',2),
('4812ac3c-2ec5-48e8-97e3-04391c6c1196','2025-09-19',134,'零食',2),('ac8c338e-38b7-411c-97c7-07116088e4ea','2025-09-26',134,'零食',2),
('8b4f6a74-df81-4100-bb2a-961916868942','2025-10-07',132,'零食',2),('c7a965bf-c6c1-4e76-8714-3df1f01840a9','2025-10-13',132,'零食',2),
('2758adb8-a01b-4920-b750-a4a89e84b420','2025-10-24',134,'零食',2),('dbf43011-af78-4661-8386-8ba696e910e4','2025-11-03',132,'零食',2),
('2196fb2f-0532-48be-a74c-6bbe2fff3101','2025-11-18',134,'零食',2),('939d3a06-6c3d-4545-8b23-328bc129124c','2025-12-08',161,'零食',2),
('b18367ae-411a-4e7b-a0f2-b7c12f9eac85','2025-12-27',152,'零食',2),('719dfcee-e3e8-43f3-9bb8-465bb4c77c53','2026-01-09',161,'零食',2),
('50cdb471-b021-4677-8a33-44b1d7db78e7','2026-01-27',161,'零食',2),('6c034a3f-c981-407c-99d9-439bb40b8d23','2026-02-06',161,'零食',2),
('20f73eb0-b134-4fd4-a48e-50df6906e7ee','2026-02-22',161,'零食',2),('4b67e1b8-e229-4bb0-aa03-94944f025320','2026-04-29',161,'零食',2);

do $$
declare
  v_store uuid := '22222222-2222-2222-2222-222222222222';   -- MAYU 高雄自由店
  v_org   uuid := (select org_id from stores where id = v_store);
  v_code  text := (select code from stores where id = v_store);
  v_sup   uuid := (select id from inv_suppliers where org_id = v_org and name = '全聯');
  v_item  uuid := (select id from inv_items where org_id = v_org and name = '零食' and cost_category = 'cogs_snack' and not is_stock);
  v_owner uuid := (select id from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1);
  v_n int; v_sum bigint; n record; v_id uuid; v_no text; v_entry uuid;
begin
  if v_sup is null or v_item is null then raise exception '找不到供應商「全聯」或品項「零食」'; end if;

  update fin_entries e set deleted_at = now(), updated_at = now(), updated_by_staff_id = v_owner
    from _xs q where e.id = q.id and e.store_id = v_store and e.kind = 'expense' and e.source = 'import' and e.deleted_at is null
                 and e.receipt_id is null and e.category_code = 'cogs_snack' and e.entry_date = q.d and e.amount = q.t and e.note = q.nt;
  get diagnostics v_n = row_count;
  select sum(t) into v_sum from _xs;
  if v_n <> 42 or v_sum <> 6212 then raise exception '舊的費用對不上：% 筆 %（應該是 42 筆 6212）', v_n, v_sum; end if;

  for n in select * from _xs order by d, id loop
    select 'PR-' || v_code || '-' || to_char(n.d, 'YYMMDD') || '-' || lpad((count(*) + 1)::text, 4, '0') into v_no
      from inv_receipts where doc_no like 'PR-' || v_code || '-' || to_char(n.d, 'YYMMDD') || '-%';
    insert into inv_receipts (org_id, store_id, doc_no, supplier_id, received_on, note, total, other, tax_mode, tax, is_history, created_by_staff_id)
    values (v_org, v_store, v_no, v_sup, n.d, '從帳還原；零食包數照金額推估', n.t, 0, 'incl', round(n.t * 5 / 105.0), true, v_owner)
    returning id into v_id;
    insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note, source, receipt_id, voucher, created_by_staff_id, updated_by_staff_id)
    values (v_org, v_store, n.d, 'expense', 'cogs_snack', n.t, '全聯：' || n.nt || ' ' || n.q || ' 包', 'receipt', v_id, 'invoice', v_owner, v_owner)
    returning id into v_entry;
    insert into inv_receipt_lines (org_id, receipt_id, line_no, kind, item_id, qty, amount, category_code, note, other, fin_entry_id)
    values (v_org, v_id, 1, 'expense', v_item, n.q, n.t, 'cogs_snack', n.nt, 0, v_entry);
  end loop;
end $$;

-- 驗證（單一 SELECT）
with r as (select * from inv_receipts where is_history and status = 'posted' and note = '從帳還原；零食包數照金額推估'),
     l as (select * from inv_receipt_lines where receipt_id in (select id from r)),
     e as (select * from fin_entries where receipt_id in (select id from r) and deleted_at is null)
select * from (values
  (1, '進貨單張數、金額', (select count(*) || ' 張 ' || sum(total) from r), (select count(*) = 42 and sum(total) = 6212 from r)),
  (2, '都是全聯、一張一行、都是零食，包數與一包多少', (select count(*) || ' 行 ' || trim_scale(sum(qty)) || ' 包，一包 ' || trim_scale(round(min(amount / qty), 1)) || '～' || trim_scale(round(max(amount / qty), 1)) from l),
      (select count(*) = 42 and sum(qty) = 84 and min(amount / qty) >= 60 and max(amount / qty) <= 90 from l) and not exists (select 1 from l where item_id <> (select id from inv_items where name = '零食' and cost_category = 'cogs_snack'))
      and not exists (select 1 from r where supplier_id <> (select id from inv_suppliers where name = '全聯'))),
  (3, '每一張：明細＝單子＝每月費用，日期也一樣',
      (select count(*) || ' 張不一樣' from r where total <> (select sum(amount) from l where l.receipt_id = r.id)
                                              or total <> (select coalesce(sum(amount), 0) from e where e.receipt_id = r.id and e.entry_date = r.received_on)),
      not exists (select 1 from r where total <> (select sum(amount) from l where l.receipt_id = r.id)
                                     or total <> (select coalesce(sum(amount), 0) from e where e.receipt_id = r.id and e.entry_date = r.received_on))),
  (4, '舊的 42 筆都換掉了、沒有零食還沒補', (select count(*) || ' 筆還沒補' from fin_entries where category_code = 'cogs_snack' and kind = 'expense' and deleted_at is null and receipt_id is null),
      not exists (select 1 from fin_entries where id in (select id from _xs) and deleted_at is null)
      and not exists (select 1 from fin_entries where category_code = 'cogs_snack' and kind = 'expense' and deleted_at is null and receipt_id is null)),
  (5, '庫存與應付沒動', (select count(*) || ' 筆庫存異動' from inv_moves where ref_id in (select id from r)),
      not exists (select 1 from inv_moves where ref_id in (select id from r)) and not exists (select 1 from r where pay_later))
) v(序, 檢查, 實際, 通過);
