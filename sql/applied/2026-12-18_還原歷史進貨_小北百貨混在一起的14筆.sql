/* ============================================================
   還原歷史進貨：小北百貨混在一起的 14 筆，共 3,322（2024/11/10～2026/11/06，自由店）
   2026-12-18 使用者選 B：照推的價錢全部拆開，多建 10 個品項
   ⚠ 要先跑過「還原歷史進貨_小北百貨垃圾袋洗碗精」那份（這份會檢查垃圾袋、洗碗精、碧麗珠品項在不在）

   ① 新品項（小北百貨、非庫存、含稅、單價不填）
      營業耗材：塑膠袋（包）、菸灰缸（個）、夾子（個）、膠帶（個）
      清潔用品：廁所芳香劑（瓶）、清掃用具（個）、清潔劑（瓶）、海綿（個）、菜瓜布（包）、濾網（個）
   ② 拆法（照單買的價錢：垃圾袋 119／59／39、2026 起 150～164，洗碗精 79、2026 起 69，碧麗珠 118）
      2024/11/10 139 ＝ 洗碗精 79＋塑膠袋 60　　　　　　　　2024/11/14 333 ＝ 垃圾袋 119＋廁所芳香劑 214
      2025/01/30 644 ＝ 碧麗珠 118＋清掃用具 445＋清潔劑 81（推估）
      2025/03/16 198 ＝ 垃圾袋 119＋洗碗精 79　　　　　　　 2025/03/30 198 ＝ 垃圾袋 119＋菸灰缸 79
      2025/05/06 148 ＝ 洗碗精 79＋海綿 69　　　　　　　　　 2025/07/04 128 ＝ 洗碗精 79＋菜瓜布 49
      2026/02/22 219 ＝ 垃圾袋 150＋洗碗精 69　　　　　　　 2026/04/13 178 ＝ 洗碗精 69＋菜瓜布 109
      2026/05/13 200 ＝ 垃圾袋 119＋清潔劑 81　　　　　　　 2026/05/20 232 ＝ 垃圾袋 163＋洗碗精 69
      2026/07/31 195 ＝ 垃圾袋 59＋海綿 69＋濾網 67（推估）　2026/09/07 322 ＝ 垃圾袋 164＋夾子 79＋膠帶 79（推估）
      2026/11/06 188 ＝ 垃圾袋 119＋菜瓜布 69
   每樣數量都記 1；做法跟前兩份一樣（is_history，不動庫存、不進應付；舊的 14 筆費用標刪除、換成進貨單記的）
   🔴 舊費用的筆數、日期或金額對不上 ⇒ 整份中止，什麼都不會改。重跑也會中止。
   ============================================================ */
insert into inv_items (org_id, name, kind, unit, cost_category, count_cycle, buy_tax, is_stock, supplier_id, created_by_staff_id, updated_by_staff_id)
select s.org_id, v.nm, 'supply', v.u, v.c, 'weekly', 'incl', false, s.id, s.created_by_staff_id, s.created_by_staff_id
  from (values ('塑膠袋', '包', 'ops_supplies'), ('菸灰缸', '個', 'ops_supplies'), ('夾子', '個', 'ops_supplies'), ('膠帶', '個', 'ops_supplies'),
               ('廁所芳香劑', '瓶', 'ops_clean_sup'), ('清掃用具', '個', 'ops_clean_sup'), ('清潔劑', '瓶', 'ops_clean_sup'),
               ('海綿', '個', 'ops_clean_sup'), ('菜瓜布', '包', 'ops_clean_sup'), ('濾網', '個', 'ops_clean_sup')) v(nm, u, c)
  join inv_suppliers s on s.org_id = '11111111-1111-1111-1111-111111111111' and s.name = '小北百貨'
 where not exists (select 1 from inv_items i where i.org_id = s.org_id and i.name = v.nm);

create temp table _xm (id uuid, d date, t bigint, nt text);
insert into _xm values
('b4fc8225-b5f4-4d1b-bddb-4a67241107ae','2024-11-10',139,'塑膠袋、洗碗精'),('67fb169e-dca4-45ca-b92f-9014e53b140c','2024-11-14',333,'垃圾袋、廁所芳香劑'),
('a442e005-3d96-41e9-84f9-ef57fddabf2d','2025-01-30',644,'清掃用具、碧麗珠、清潔劑'),('541a253e-e6c3-46cf-9944-555ce9f3fdb3','2025-03-16',198,'垃圾袋、洗碗精'),
('8c52f85d-c3c3-461c-bbe9-75554941755d','2025-03-30',198,'垃圾袋、菸灰缸'),('72d1f29d-cc42-469f-8b0c-e0a0c2a66cf0','2025-05-06',148,'洗碗精、海綿'),
('2ca6c95a-5b15-4e72-991d-afb575f46c08','2025-07-04',128,'洗碗精、菜瓜布'),('5145b5c3-21fb-4950-b832-d1f8f4b3530f','2026-02-22',219,'垃圾袋、洗碗精'),
('40774c15-6ac7-4c23-9a54-e91a6ef247ea','2026-04-13',178,'洗碗精、菜瓜布'),('5817347a-273d-4225-bdf0-5f1141c44935','2026-05-13',200,'垃圾袋、清潔劑'),
('568f4374-e8da-4b90-a3c1-504c8b861843','2026-05-20',232,'垃圾袋、洗碗精'),('6dc22802-fa82-4687-97a4-61fc035bf2d2','2026-07-31',195,'垃圾袋、海綿、濾網'),
('9eb09a5c-d8c3-46a9-bcee-a52f14001576','2026-09-07',322,'垃圾袋、夾子、膠帶'),('9c981869-9400-4f3b-be8e-7adb5f7c2a58','2026-11-06',188,'垃圾袋、菜瓜布');

create temp table _xn (id uuid, o int, nm text, a bigint);
insert into _xn values
('b4fc8225-b5f4-4d1b-bddb-4a67241107ae',1,'洗碗精',79),('b4fc8225-b5f4-4d1b-bddb-4a67241107ae',2,'塑膠袋',60),
('67fb169e-dca4-45ca-b92f-9014e53b140c',1,'垃圾袋',119),('67fb169e-dca4-45ca-b92f-9014e53b140c',2,'廁所芳香劑',214),
('a442e005-3d96-41e9-84f9-ef57fddabf2d',1,'碧麗珠',118),('a442e005-3d96-41e9-84f9-ef57fddabf2d',2,'清掃用具',445),('a442e005-3d96-41e9-84f9-ef57fddabf2d',3,'清潔劑',81),
('541a253e-e6c3-46cf-9944-555ce9f3fdb3',1,'垃圾袋',119),('541a253e-e6c3-46cf-9944-555ce9f3fdb3',2,'洗碗精',79),
('8c52f85d-c3c3-461c-bbe9-75554941755d',1,'垃圾袋',119),('8c52f85d-c3c3-461c-bbe9-75554941755d',2,'菸灰缸',79),
('72d1f29d-cc42-469f-8b0c-e0a0c2a66cf0',1,'洗碗精',79),('72d1f29d-cc42-469f-8b0c-e0a0c2a66cf0',2,'海綿',69),
('2ca6c95a-5b15-4e72-991d-afb575f46c08',1,'洗碗精',79),('2ca6c95a-5b15-4e72-991d-afb575f46c08',2,'菜瓜布',49),
('5145b5c3-21fb-4950-b832-d1f8f4b3530f',1,'垃圾袋',150),('5145b5c3-21fb-4950-b832-d1f8f4b3530f',2,'洗碗精',69),
('40774c15-6ac7-4c23-9a54-e91a6ef247ea',1,'洗碗精',69),('40774c15-6ac7-4c23-9a54-e91a6ef247ea',2,'菜瓜布',109),
('5817347a-273d-4225-bdf0-5f1141c44935',1,'垃圾袋',119),('5817347a-273d-4225-bdf0-5f1141c44935',2,'清潔劑',81),
('568f4374-e8da-4b90-a3c1-504c8b861843',1,'垃圾袋',163),('568f4374-e8da-4b90-a3c1-504c8b861843',2,'洗碗精',69),
('6dc22802-fa82-4687-97a4-61fc035bf2d2',1,'垃圾袋',59),('6dc22802-fa82-4687-97a4-61fc035bf2d2',2,'海綿',69),('6dc22802-fa82-4687-97a4-61fc035bf2d2',3,'濾網',67),
('9eb09a5c-d8c3-46a9-bcee-a52f14001576',1,'垃圾袋',164),('9eb09a5c-d8c3-46a9-bcee-a52f14001576',2,'夾子',79),('9eb09a5c-d8c3-46a9-bcee-a52f14001576',3,'膠帶',79),
('9c981869-9400-4f3b-be8e-7adb5f7c2a58',1,'垃圾袋',119),('9c981869-9400-4f3b-be8e-7adb5f7c2a58',2,'菜瓜布',69);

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
  create temp table _xk on commit drop as
    select s.id, s.o, i.id item_id, i.name, i.unit, i.cost_category, s.a
      from _xn s join inv_items i on i.org_id = v_org and i.supplier_id = v_sup and i.name = s.nm;
  if (select count(*) from _xk) <> 31 then raise exception '品項只對到 % 行（應該是 31），可能還沒跑垃圾袋洗碗精那份', (select count(*) from _xk); end if;
  if exists (select 1 from _xm q where q.t <> (select sum(a) from _xk k where k.id = q.id)) then raise exception '拆開的金額加起來跟原本不一樣'; end if;

  update fin_entries e set deleted_at = now(), updated_at = now(), updated_by_staff_id = v_owner
    from _xm q where e.id = q.id and e.store_id = v_store and e.kind = 'expense' and e.source = 'import' and e.deleted_at is null
                 and e.receipt_id is null and e.entry_date = q.d and e.amount = q.t and e.note = q.nt;
  get diagnostics v_n = row_count;
  select sum(t) into v_sum from _xm;
  if v_n <> 14 or v_sum <> 3322 then raise exception '舊的費用對不上：% 筆 %（應該是 14 筆 3322）', v_n, v_sum; end if;

  for n in select * from _xm order by d, id loop
    select 'PR-' || v_code || '-' || to_char(n.d, 'YYMMDD') || '-' || lpad((count(*) + 1)::text, 4, '0') into v_no
      from inv_receipts where doc_no like 'PR-' || v_code || '-' || to_char(n.d, 'YYMMDD') || '-%';
    insert into inv_receipts (org_id, store_id, doc_no, supplier_id, received_on, note, total, other, tax_mode, tax, is_history, created_by_staff_id)
    values (v_org, v_store, v_no, v_sup, n.d, '從帳還原；混在一起的照單買的價錢拆', n.t, 0, 'incl', round(n.t * 5 / 105.0), true, v_owner)
    returning id into v_id;
    v_line := 0;
    for x in select * from _xk where id = n.id order by o loop
      v_line := v_line + 1;
      insert into inv_receipt_lines (org_id, receipt_id, line_no, kind, item_id, qty, amount, category_code, note, other)
      values (v_org, v_id, v_line, 'expense', x.item_id, 1, x.a, x.cost_category, x.name, 0);
    end loop;
    for x in select l.category_code c, sum(l.amount) a,
                    left('小北百貨：' || string_agg(i.name || ' 1 ' || i.unit, '、' order by l.line_no), 200) nt
               from inv_receipt_lines l join inv_items i on i.id = l.item_id where l.receipt_id = v_id group by l.category_code loop
      insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note, source, receipt_id, voucher, created_by_staff_id, updated_by_staff_id)
      values (v_org, v_store, n.d, 'expense', x.c, x.a, x.nt, 'receipt', v_id, 'invoice', v_owner, v_owner)
      returning id into v_entry;
      update inv_receipt_lines set fin_entry_id = v_entry where receipt_id = v_id and category_code = x.c;
    end loop;
  end loop;
end $$;

-- 驗證（單一 SELECT）
with r as (select * from inv_receipts where is_history and status = 'posted' and note = '從帳還原；混在一起的照單買的價錢拆'
                                        and received_on in (select d from _xm) and total in (select t from _xm)
                                        and supplier_id = (select id from inv_suppliers where name = '小北百貨')),
     l as (select l.*, i.name from inv_receipt_lines l join inv_items i on i.id = l.item_id where l.receipt_id in (select id from r)),
     e as (select * from fin_entries where receipt_id in (select id from r) and deleted_at is null)
select * from (values
  (1, '小北百貨的品項', (select count(*) || ' 個' from inv_items where supplier_id = (select id from inv_suppliers where name = '小北百貨')),
      (select count(*) = 15 from inv_items where supplier_id = (select id from inv_suppliers where name = '小北百貨'))),
  (2, '這次的張數、行數、金額', (select count(*) || ' 張 ' || (select count(*) from l) || ' 行 ' || sum(total) from r), (select count(*) = 14 and sum(total) = 3322 from r) and (select count(*) = 31 from l)),
  (3, '明細加起來＝單子金額＝每月費用加起來，日期也一樣',
      (select count(*) || ' 張不一樣' from r where total <> (select sum(amount) from l where l.receipt_id = r.id)
                                              or total <> (select coalesce(sum(amount), 0) from e where e.receipt_id = r.id and e.entry_date = r.received_on)),
      not exists (select 1 from r where total <> (select sum(amount) from l where l.receipt_id = r.id)
                                     or total <> (select coalesce(sum(amount), 0) from e where e.receipt_id = r.id and e.entry_date = r.received_on))),
  (4, '每月費用怎麼分', (select string_agg(category_code || ' ' || n || ' 筆 ' || s, '、' order by category_code) from (select category_code, count(*) n, sum(amount) s from e group by 1) z),
      (select sum(amount) = 3322 from e)),
  (5, '舊的那 14 筆都換掉了、庫存與應付沒動', (select count(*) || ' 筆還在' from fin_entries where id in (select id from _xm) and deleted_at is null),
      not exists (select 1 from fin_entries where id in (select id from _xm) and deleted_at is null)
      and not exists (select 1 from inv_moves where ref_id in (select id from r)) and not exists (select 1 from r where pay_later))
) v(序, 檢查, 實際, 通過);
