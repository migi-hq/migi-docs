/* ============================================================
   小北百貨：建檔 ＋ 還原歷史進貨（35 張，12,996，2024/08/07～2026/04/20，自由店）
   2026-12-18 使用者：樂清之前的衛生紙、擦手紙都在小北百貨買，含稅；9/19 之後那 3 筆也是小北

   ① 建檔（同名就跳過）
      · 供應商「小北百貨」：照全聯的設定，自己去買、當場付清、含稅、統一發票，現金或刷卡
      · 品項（非庫存、含稅、單價不填）：衛生紙（包）、擦手紙（串）記營業耗材；洗碗精（瓶）、碧麗珠（瓶）、垃圾袋（包）記清潔用品
   ② 還原：做法跟樂清一樣（is_history，不動庫存、不進應付），舊的 35 筆費用標刪除、換成進貨單記的，日期與金額不變
      · 衛生紙一次買幾包查不出來 ⇒ 數量記 1，名稱寫「衛生紙（包數不明）」
      · 混在一起的 6 筆照單買的價錢拆（垃圾袋單買幾乎都是 119／59／39、洗碗精 79）：
        2024/11/19 497 ＝ 擦手紙 300＋洗碗精 79＋碧麗珠 118　　2025/02/10 251 ＝ 衛生紙 212＋垃圾袋 39
        2025/03/23 618 ＝ 擦手紙 300＋衛生紙 318　　　　　　　2025/05/01 197 ＝ 擦手紙 138（小包）＋垃圾袋 59
        2025/08/25 437 ＝ 擦手紙 300＋衛生紙 137　　　　　　　2026/04/20 168 ＝ 衛生紙 109＋垃圾袋 59
   🔴 舊費用的筆數、日期或金額對不上 ⇒ 整份中止，什麼都不會改。重跑也會中止。
   ============================================================ */
insert into inv_suppliers (org_id, name, contact, order_via, pay_terms, pay_methods, voucher, tax_mode, created_by_staff_id, updated_by_staff_id)
select o.id, '小北百貨', '店員', 'self', 'on_receipt', array['cash','card'], 'invoice', 'incl', st.id, st.id
  from orgs o
  left join lateral (select id from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1) st on true
 where o.id = '11111111-1111-1111-1111-111111111111'
   and not exists (select 1 from inv_suppliers where org_id = o.id and name = '小北百貨');

insert into inv_items (org_id, name, kind, unit, cost_category, count_cycle, buy_tax, is_stock, supplier_id, created_by_staff_id, updated_by_staff_id)
select s.org_id, v.nm, 'supply', v.u, v.c, 'weekly', 'incl', false, s.id, s.created_by_staff_id, s.created_by_staff_id
  from (values ('衛生紙', '包', 'ops_supplies'), ('擦手紙', '串', 'ops_supplies'),
               ('洗碗精', '瓶', 'ops_clean_sup'), ('碧麗珠', '瓶', 'ops_clean_sup'), ('垃圾袋', '包', 'ops_clean_sup')) v(nm, u, c)
  join inv_suppliers s on s.org_id = '11111111-1111-1111-1111-111111111111' and s.name = '小北百貨'
 where not exists (select 1 from inv_items i where i.org_id = s.org_id and i.name = v.nm);

create temp table _xb (id uuid, d date, t bigint);
insert into _xb values
  ('aa0546ec-f121-4d96-af07-1cb25230389a','2024-08-07',203), ('e9da3ad2-c304-4a4d-a520-4d8bc15ad1c8','2024-08-16',208),
  ('aab43654-64fb-4f52-8ae0-e859d54ca53b','2024-09-19',117), ('52ab7f66-9688-47ea-8aa9-d6ac725e520a','2024-09-19',208),
  ('4a33db95-b244-4cd2-b84f-3a83f83064dd','2024-09-19',210), ('aed5b137-dbed-48d7-89fa-dfbb962f5661','2024-10-11',640),
  ('a957dae3-6e86-4ffc-ab16-153615f0ba84','2024-10-19',218), ('e75b6e12-fbfb-4c0e-94ee-8f789fc7c9dc','2024-10-19',295),
  ('92f1d3de-9cf6-42b8-b519-0dde169045c1','2024-10-19',341), ('4fb1a6ed-8348-4c64-8e5f-59a385a6788f','2024-11-04',278),
  ('5f7cb8f7-925d-4340-b1b5-5f01c90e0ae8','2024-11-19',316), ('154fab7d-4027-46a5-aa0a-0f985e39b05c','2024-11-19',497),
  ('aae51fd1-4fd7-4ebe-8b99-e4db26a12b00','2024-11-23',640), ('766ac343-58b8-4889-a1d6-bafbf49f6ca5','2024-11-23',300),
  ('65eae5e1-a1bd-42be-b8a2-500fa535ca78','2024-11-23',359), ('9510f4e4-b5e2-4644-bd12-085e4f7f3f9f','2025-01-15',299),
  ('78752070-a3fa-4d9d-ae70-31e25c6554de','2025-01-24',699), ('f196e3b3-edca-4fc6-8180-0f412de42556','2025-02-10',251),
  ('829eef8f-f05f-473e-be2d-2e4284e5c0e6','2025-02-14',300), ('3d96c0b4-e196-4ae7-aab8-1e28649644bd','2025-03-02',540),
  ('30b8bf74-e397-4805-b1f1-727b3a940780','2025-03-17',300), ('eeb47092-266c-464a-be54-96f263a6d3f5','2025-03-23',618),
  ('fa457fa3-78d4-4b98-9e43-c01234e866ae','2025-04-09',699), ('757b2d2e-94c0-4859-b01d-2a3c533a0a3f','2025-05-01',197),
  ('f8820503-6888-4139-88f4-b88796a5c644','2025-05-06',300), ('44ebafd9-530e-4c71-9612-6125f974ce04','2025-05-19',540),
  ('a3f3631a-24ae-42fa-ab8b-9075c175b957','2025-06-06',480), ('6968ccb0-8a87-4b69-891d-36c544548b6d','2025-06-17',300),
  ('2a5165e0-366f-4f64-91d6-d9b6ee930eba','2025-07-15',699), ('3e801fc6-47f9-4321-b99a-967f3f5c0e69','2025-07-28',300),
  ('d07c7f58-8633-45d9-afab-91d65785abc2','2025-08-25',437), ('41213a8a-2f7d-4ab1-9797-bc5385783699','2025-08-30',299),
  ('45a2d9a9-a5dc-44b0-bee3-7141fc1b55ef','2026-01-09',370), ('1cb9877e-d218-4dd2-935c-cdded534b18a','2026-01-15',370),
  ('7f7416fe-51db-43ea-85bb-40702435f442','2026-04-20',168);

-- 拆開的那 6 筆；其他每筆就是一樣東西 1 個（看舊費用的名稱是衛生紙還是擦手紙）
create temp table _xs (id uuid, o int, nm text, a bigint);
insert into _xs values
  ('154fab7d-4027-46a5-aa0a-0f985e39b05c',1,'擦手紙',300), ('154fab7d-4027-46a5-aa0a-0f985e39b05c',2,'洗碗精',79), ('154fab7d-4027-46a5-aa0a-0f985e39b05c',3,'碧麗珠',118),
  ('f196e3b3-edca-4fc6-8180-0f412de42556',1,'衛生紙',212), ('f196e3b3-edca-4fc6-8180-0f412de42556',2,'垃圾袋',39),
  ('eeb47092-266c-464a-be54-96f263a6d3f5',1,'衛生紙',318), ('eeb47092-266c-464a-be54-96f263a6d3f5',2,'擦手紙',300),
  ('757b2d2e-94c0-4859-b01d-2a3c533a0a3f',1,'擦手紙',138), ('757b2d2e-94c0-4859-b01d-2a3c533a0a3f',2,'垃圾袋',59),
  ('d07c7f58-8633-45d9-afab-91d65785abc2',1,'衛生紙',137), ('d07c7f58-8633-45d9-afab-91d65785abc2',2,'擦手紙',300),
  ('7f7416fe-51db-43ea-85bb-40702435f442',1,'衛生紙',109), ('7f7416fe-51db-43ea-85bb-40702435f442',2,'垃圾袋',59);

do $$
declare
  v_store uuid := '22222222-2222-2222-2222-222222222222';   -- MAYU 高雄自由店
  v_org   uuid := (select org_id from stores where id = v_store);
  v_code  text := (select code from stores where id = v_store);
  v_sup   uuid := (select id from inv_suppliers where org_id = v_org and name = '小北百貨');
  v_owner uuid := (select id from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1);
  v_n int; v_sum bigint; n record; x record;
  v_id uuid; v_no text; v_line int; v_entry uuid;
begin
  if v_sup is null then raise exception '找不到小北百貨'; end if;
  -- 每一張的明細（拆開的照 _xs，其他照舊費用的名稱 1 個）
  create temp table _xl on commit drop as
    select q.id, coalesce(s.o, 1) o, i.id item_id, i.name, i.unit, i.cost_category, coalesce(s.a, q.t) a
      from _xb q
      left join _xs s on s.id = q.id
      join fin_entries e on e.id = q.id
      join inv_items i on i.org_id = v_org and i.supplier_id = v_sup and i.name = coalesce(s.nm, e.note);
  if (select count(distinct id) from _xl) <> 35 or (select sum(a) from _xl) <> 12996 then
    raise exception '明細對不上：% 張 %', (select count(distinct id) from _xl), (select sum(a) from _xl); end if;
  if exists (select 1 from _xb q where q.t <> (select sum(a) from _xl l where l.id = q.id)) then raise exception '拆開的金額加起來跟原本不一樣'; end if;

  -- 舊的費用：要剛好 35 筆、12,996，日期與金額都跟上面一樣，才換掉
  update fin_entries e set deleted_at = now(), updated_at = now(), updated_by_staff_id = v_owner
    from _xb q where e.id = q.id and e.store_id = v_store and e.kind = 'expense' and e.source = 'import' and e.deleted_at is null
                 and e.receipt_id is null and e.entry_date = q.d and e.amount = q.t;
  get diagnostics v_n = row_count;
  select sum(t) into v_sum from _xb;
  if v_n <> 35 or v_sum <> 12996 then raise exception '舊的費用對不上：% 筆 %（應該是 35 筆 12996）', v_n, v_sum; end if;

  for n in select * from _xb order by d, id loop
    select 'PR-' || v_code || '-' || to_char(n.d, 'YYMMDD') || '-' || lpad((count(*) + 1)::text, 4, '0') into v_no
      from inv_receipts where doc_no like 'PR-' || v_code || '-' || to_char(n.d, 'YYMMDD') || '-%';
    insert into inv_receipts (org_id, store_id, doc_no, supplier_id, received_on, note, total, other, tax_mode, tax, is_history, created_by_staff_id)
    values (v_org, v_store, v_no, v_sup, n.d,
            case when exists (select 1 from _xs where id = n.id) then '從帳還原；混在一起的照單買的價錢拆' else '從帳還原' end
            || case when exists (select 1 from _xl where id = n.id and name = '衛生紙') then '；衛生紙包數不明，數量記 1' else '' end,
            n.t, 0, 'incl', round(n.t * 5 / 105.0), true, v_owner)
    returning id into v_id;
    v_line := 0;
    for x in select * from _xl where id = n.id order by o loop
      v_line := v_line + 1;
      insert into inv_receipt_lines (org_id, receipt_id, line_no, kind, item_id, qty, amount, category_code, note, other)
      values (v_org, v_id, v_line, 'expense', x.item_id, 1, x.a, x.cost_category,
              case when x.name = '衛生紙' then '衛生紙（包數不明）' else x.name end, 0);
    end loop;
    -- 每月費用：照費用細項各記一筆（同一張單、同一天）
    for x in select l.category_code c, sum(l.amount) a,
                    left('小北百貨：' || string_agg(case when i.name = '衛生紙' then '衛生紙（包數不明）' else i.name || ' 1 ' || i.unit end, '、' order by l.line_no), 200) nt
               from inv_receipt_lines l join inv_items i on i.id = l.item_id where l.receipt_id = v_id group by l.category_code loop
      insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note, source, receipt_id, voucher, created_by_staff_id, updated_by_staff_id)
      values (v_org, v_store, n.d, 'expense', x.c, x.a, x.nt, 'receipt', v_id, 'invoice', v_owner, v_owner)
      returning id into v_entry;
      update inv_receipt_lines set fin_entry_id = v_entry where receipt_id = v_id and category_code = x.c;
    end loop;
  end loop;
end $$;

-- 驗證（單一 SELECT）
with s as (select id from inv_suppliers where name = '小北百貨'),
     r as (select * from inv_receipts where supplier_id in (select id from s) and is_history and status = 'posted'),
     l as (select l.*, i.name from inv_receipt_lines l join inv_items i on i.id = l.item_id where l.receipt_id in (select id from r)),
     e as (select * from fin_entries where receipt_id in (select id from r) and deleted_at is null)
select * from (values
  (1, '小北百貨與 5 個品項', (select count(*) || ' 家、' || (select count(*) from inv_items where supplier_id in (select id from s)) || ' 個品項' from s),
      (select count(*) = 1 from s) and (select count(*) = 5 from inv_items where supplier_id in (select id from s) and not is_stock and buy_tax = 'incl')),
  (2, '張數、行數、金額', (select count(*) || ' 張 ' || (select count(*) from l) || ' 行 ' || sum(total) from r), (select count(*) = 35 and sum(total) = 12996 from r) and (select count(*) = 42 from l)),
  (3, '明細加起來＝單子金額＝每月費用加起來，日期也一樣',
      (select count(*) || ' 張不一樣' from r where total <> (select sum(amount) from l where l.receipt_id = r.id)
                                              or total <> (select coalesce(sum(amount), 0) from e where e.receipt_id = r.id and e.entry_date = r.received_on)),
      not exists (select 1 from r where total <> (select sum(amount) from l where l.receipt_id = r.id)
                                     or total <> (select coalesce(sum(amount), 0) from e where e.receipt_id = r.id and e.entry_date = r.received_on))),
  (4, '每月費用怎麼分', (select string_agg(category_code || ' ' || n || ' 筆 ' || s, '、' order by category_code) from (select category_code, count(*) n, sum(amount) s from e group by 1) z),
      (select sum(amount) = 12996 from e)),
  (5, '舊的那 35 筆都換掉了、庫存與應付沒動', (select count(*) || ' 筆還在' from fin_entries where id in (select id from _xb) and deleted_at is null),
      not exists (select 1 from fin_entries where id in (select id from _xb) and deleted_at is null)
      and not exists (select 1 from inv_moves where ref_id in (select id from r)) and not exists (select 1 from r where pay_later)),
  (6, '2024/11/19 那張 497 長這樣', (select string_agg(note || ' ' || amount, '、' order by line_no) from l where receipt_id = (select id from r where received_on = '2024-11-19' and total = 497)),
      (select count(*) = 3 from l where receipt_id = (select id from r where received_on = '2024-11-19' and total = 497)))
) v(序, 檢查, 實際, 通過);
