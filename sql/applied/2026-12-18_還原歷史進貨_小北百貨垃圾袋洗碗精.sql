/* ============================================================
   還原歷史進貨：小北百貨單買的垃圾袋 49 筆、洗碗精 6 筆，共 55 張 6,803（2024/11/19～2026/11/26，自由店）
   2026-12-18 使用者：垃圾袋、洗碗精都在小北百貨買
   做法跟前一份小北百貨一樣：is_history，不動庫存、不進應付；舊的 55 筆費用標刪除、換成進貨單記的（日期、金額不變），記清潔用品

   數量
   · 垃圾袋：39／59／119 是單買一包最常見的三種價錢 ⇒ 1 包；其他金額（158、178、227…）查不出幾包 ⇒ 數量記 1，名稱寫「垃圾袋（包數不明）」
   · 洗碗精：79、69 ⇒ 1 瓶；158 ⇒ 2 瓶（79 × 2）；138 ⇒ 2 瓶（69 × 2）
   🔴 舊費用的筆數、日期或金額對不上 ⇒ 整份中止，什麼都不會改。重跑也會中止。
   ============================================================ */
create temp table _xg (id uuid, d date, t bigint, nm text);
insert into _xg values
('1cd6b993-9ff4-4fa8-a8dc-a74e090e47bc','2024-11-19',119,'垃圾袋'),('bd4a5d47-ec78-4b47-a2bc-f230ac03d736','2024-11-19',59,'垃圾袋'),('30ecaa36-5238-4170-9270-4790e5533a8e','2024-12-01',119,'垃圾袋'),('9a3a33ec-98fc-434a-8fee-ba798de09a52','2024-12-16',39,'垃圾袋'),('cea2e4b7-a30b-4ebd-bab9-5009c24fadbd','2024-12-17',119,'垃圾袋'),('a2d62842-ba37-4faf-b7b0-3a5d670e1167','2024-12-19',79,'洗碗精'),('cbf80a5a-cc5c-444a-8d7a-997ad0604595','2024-12-28',59,'垃圾袋'),('d9ea4af9-1fad-497a-9e56-b42954d94ebf','2025-01-07',119,'垃圾袋'),('e5fad04f-6368-4555-b30a-75f91f74bbdb','2025-01-21',227,'垃圾袋'),('1e551ba4-ef6b-4515-ae85-1e0c2bb1da32','2025-02-22',59,'垃圾袋'),('36fe3c39-8019-4fe8-aabe-b2cb502bf243','2025-03-02',119,'垃圾袋'),('a50bd6ce-86f1-49ac-8893-1464e9c33eea','2025-03-02',39,'垃圾袋'),('77fd733b-3cfc-49d7-b709-7d17ed5ad652','2025-04-01',119,'垃圾袋'),('b122ce3b-30e5-43d1-b924-f92313a29e6c','2025-04-05',39,'垃圾袋'),('e3af95a7-2998-4d35-8159-8830b25ede2c','2025-04-16',119,'垃圾袋'),('bb501d36-1c1d-4e17-936a-0b69455fc26c','2025-04-25',59,'垃圾袋'),('07d5b80f-2c15-4c09-89d1-2e6346019d18','2025-05-06',39,'垃圾袋'),('1816175d-b20f-42ed-971d-d58c255b42f2','2025-05-16',178,'垃圾袋'),('c09d3794-bb16-4f5a-8ae8-1ceb9866320b','2025-06-01',178,'垃圾袋'),('bd2fe2c1-e8bf-49aa-b206-ed7075d6f720','2025-06-09',39,'垃圾袋'),('d5be0c17-2b24-4f0d-8e73-49844898c753','2025-06-17',119,'垃圾袋'),('16eca5eb-8026-468a-a643-5a3ed0c3b1de','2025-06-28',59,'垃圾袋'),('a8aaaae3-3af3-41a2-8bb6-a78ebc468c40','2025-07-08',199,'垃圾袋'),('3942b4f6-d120-440b-b769-5b5411107269','2025-07-28',59,'垃圾袋'),('aa9a6a6b-a5c3-4d35-b7a0-150b0d62a4f2','2025-08-11',158,'垃圾袋'),('df1d9bb4-5c4b-4eef-b6fc-6f2f0e3e9a39','2025-08-18',95,'垃圾袋'),('6d5108a4-770f-42aa-9cfb-0a3cd9a0fac4','2025-09-07',308,'垃圾袋'),('2ce8eda9-c855-4f33-92f2-3e770451fdb6','2025-09-17',79,'洗碗精'),('51042dc8-b8fa-4fc0-87cf-c1f51019cd15','2025-09-30',119,'垃圾袋'),('4ac06965-9e29-4cce-8c91-813822fb074d','2025-10-13',69,'垃圾袋'),('249faa2f-4d9a-4e9f-9da2-f820b789fa1d','2025-10-16',119,'垃圾袋'),('5a9d5c6f-7647-497d-897b-b554c4d44518','2025-10-27',177,'垃圾袋'),('d1029b5d-dff8-4b56-b182-fcffc7d378c7','2025-11-03',119,'垃圾袋'),('b4e2cadf-ccad-4d5c-90fe-bbef08ead52c','2025-11-18',158,'洗碗精'),('be5627d3-eebe-4970-8910-aca07294d3d1','2025-11-26',119,'垃圾袋'),('552ef32e-c988-497e-ae09-7b952d9aa60d','2025-12-19',158,'垃圾袋'),('8ccad50f-4c4e-4377-847e-8da5ce6f79ad','2025-12-24',39,'垃圾袋'),('841c0532-aada-425c-9469-001a987601aa','2026-01-04',119,'垃圾袋'),('d96d817a-a2c4-4fac-803b-7d3658b0d8e0','2026-01-20',229,'垃圾袋'),('3a2efe82-b0ba-40ba-ba99-e9bd9aa3a5a1','2026-02-09',119,'垃圾袋'),('43b1e594-d31d-4ae6-b757-156c9bf60984','2026-03-10',119,'垃圾袋'),('de8d5bbd-a1c3-4015-9b82-e69ca7680098','2026-03-25',158,'垃圾袋'),('22f95a51-c980-4103-9457-df8e2ba1fa97','2026-04-13',119,'垃圾袋'),('af47f5bd-db26-47ea-8062-d56f2cfd837e','2026-04-27',150,'垃圾袋'),('69be9024-4aaf-4fc5-b37b-e0d91071c7d3','2026-04-29',150,'垃圾袋'),('4d0988a6-6b55-46f4-9033-efc1c0258ef0','2026-06-06',119,'垃圾袋'),('9d72dcab-9912-4d83-8854-321afc8ad5b5','2026-06-29',138,'洗碗精'),('fb96213d-313a-4c8f-9b84-df3eef0e17a7','2026-06-30',119,'垃圾袋'),('bc0a76ee-f763-4ce6-9d88-cdb509c88e7d','2026-07-18',164,'垃圾袋'),('fef60de3-7349-4006-9de5-cd9b359672c3','2026-08-18',164,'垃圾袋'),('922cb1ba-3274-4e02-bad8-cc9a016cc47b','2026-09-11',69,'洗碗精'),('1020f177-0148-4f32-906b-b7644f0d879d','2026-09-27',185,'垃圾袋'),('246d7d30-fa5d-40f2-8606-e2f17fa9c3f5','2026-10-19',215,'垃圾袋'),('5a4a5623-571b-4dc0-a60e-efe22d53f6e6','2026-10-31',158,'洗碗精'),('8b8cf2a9-e7fe-49a0-820f-d96e24b14624','2026-11-26',230,'垃圾袋');

do $$
declare
  v_store uuid := '22222222-2222-2222-2222-222222222222';   -- MAYU 高雄自由店
  v_org   uuid := (select org_id from stores where id = v_store);
  v_code  text := (select code from stores where id = v_store);
  v_sup   uuid := (select id from inv_suppliers where org_id = v_org and name = '小北百貨');
  v_owner uuid := (select id from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1);
  v_n int; v_sum bigint; n record; i record;
  v_id uuid; v_no text; v_entry uuid; v_q int; v_lbl text;
begin
  if v_sup is null then raise exception '找不到小北百貨'; end if;
  if (select count(*) from inv_items where org_id = v_org and supplier_id = v_sup and name in ('垃圾袋', '洗碗精')) <> 2 then raise exception '小北百貨的垃圾袋、洗碗精品項不在'; end if;

  update fin_entries e set deleted_at = now(), updated_at = now(), updated_by_staff_id = v_owner
    from _xg q where e.id = q.id and e.store_id = v_store and e.kind = 'expense' and e.source = 'import' and e.deleted_at is null
                 and e.receipt_id is null and e.entry_date = q.d and e.amount = q.t and e.note = q.nm;
  get diagnostics v_n = row_count;
  select sum(t) into v_sum from _xg;
  if v_n <> 55 or v_sum <> 6803 then raise exception '舊的費用對不上：% 筆 %（應該是 55 筆 6803）', v_n, v_sum; end if;

  for n in select * from _xg order by d, id loop
    select * into i from inv_items where org_id = v_org and supplier_id = v_sup and name = n.nm;
    v_q := case when n.nm = '洗碗精' and n.t in (138, 158) then 2 else 1 end;
    v_lbl := case when n.nm = '垃圾袋' and n.t not in (39, 59, 119) then '垃圾袋（包數不明）' else n.nm end;
    select 'PR-' || v_code || '-' || to_char(n.d, 'YYMMDD') || '-' || lpad((count(*) + 1)::text, 4, '0') into v_no
      from inv_receipts where doc_no like 'PR-' || v_code || '-' || to_char(n.d, 'YYMMDD') || '-%';
    insert into inv_receipts (org_id, store_id, doc_no, supplier_id, received_on, note, total, other, tax_mode, tax, is_history, created_by_staff_id)
    values (v_org, v_store, v_no, v_sup, n.d, '從帳還原' || case when v_lbl <> n.nm then '；包數不明，數量記 1' else '' end,
            n.t, 0, 'incl', round(n.t * 5 / 105.0), true, v_owner)
    returning id into v_id;
    insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note, source, receipt_id, voucher, created_by_staff_id, updated_by_staff_id)
    values (v_org, v_store, n.d, 'expense', i.cost_category, n.t,
            '小北百貨：' || case when v_lbl <> n.nm then v_lbl else n.nm || ' ' || v_q || ' ' || i.unit end,
            'receipt', v_id, 'invoice', v_owner, v_owner)
    returning id into v_entry;
    insert into inv_receipt_lines (org_id, receipt_id, line_no, kind, item_id, qty, amount, category_code, note, other, fin_entry_id)
    values (v_org, v_id, 1, 'expense', i.id, v_q, n.t, i.cost_category, v_lbl, 0, v_entry);
  end loop;
end $$;

-- 驗證（單一 SELECT）
with r as (select * from inv_receipts where id in (select receipt_id from fin_entries where receipt_id is not null and deleted_at is null
                                                     and note like '小北百貨：%' and (note like '%垃圾袋%' or note like '%洗碗精%'))
                                        and is_history and status = 'posted'
                                        and (select count(*) from inv_receipt_lines l where l.receipt_id = inv_receipts.id) = 1),
     l as (select l.*, i.name from inv_receipt_lines l join inv_items i on i.id = l.item_id where l.receipt_id in (select id from r)),
     e as (select * from fin_entries where receipt_id in (select id from r) and deleted_at is null)
select * from (values
  (1, '這次的張數與金額（單買垃圾袋、洗碗精）', (select count(*) || ' 張 ' || sum(total) from r), (select count(*) = 55 and sum(total) = 6803 from r)),
  (2, '單子金額＝每月費用，日期也一樣',
      (select count(*) || ' 張不一樣' from r where total <> (select coalesce(sum(amount), 0) from e where e.receipt_id = r.id and e.entry_date = r.received_on)),
      not exists (select 1 from r where total <> (select coalesce(sum(amount), 0) from e where e.receipt_id = r.id and e.entry_date = r.received_on))),
  (3, '包數不明的垃圾袋、洗碗精 2 瓶', (select count(*) filter (where note = '垃圾袋（包數不明）') || ' 張包數不明、' || count(*) filter (where name = '洗碗精' and qty = 2) || ' 張洗碗精 2 瓶' from l),
      (select count(*) filter (where note = '垃圾袋（包數不明）') = 19 and count(*) filter (where name = '洗碗精' and qty = 2) = 3 from l)),
  (4, '舊的那 55 筆都換掉了、庫存與應付沒動', (select count(*) || ' 筆還在' from fin_entries where id in (select id from _xg) and deleted_at is null),
      not exists (select 1 from fin_entries where id in (select id from _xg) and deleted_at is null)
      and not exists (select 1 from inv_moves where ref_id in (select id from r)) and not exists (select 1 from r where pay_later))
) v(序, 檢查, 實際, 通過);
