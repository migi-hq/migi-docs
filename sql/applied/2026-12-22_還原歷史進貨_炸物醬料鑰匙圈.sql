/* ============================================================
   還原歷史進貨：炸物、醬料、鑰匙圈 100 筆，共 59,917（2024/06/24～2026/11/14，自由店）
   2026-12-22 使用者：「先排除鍋燒」；雞塊、薯條是合懋；鑰匙圈是淘寶進貨；
   有些是好市多買的（2024/12/19 以前的炸物與調味料 426、2025/01/15、2025/08～2026/07 的 7 次起司條）
   逐筆拆法：docs/_資產/炸物鍋燒醬料_逐筆拆法.html（跟這份同一支程式產生）

   · 跟誰買：好市多 22 張；其餘有炸物的整張記合懋（57 張），沒有炸物的醬料、吸管記旺來昌（20 張），鑰匙圈記淘寶（1 張）
   · 拆法照使用者 12-13 在線上表單填的；其中 8 筆改成雞塊 479、薯條 399／419（對得剛剛好，使用者看過）
   · 塑膠袋 1～5 元記在「其他」，照金額比例攤（共 73）
   · 新增：供應商「淘寶」「好市多」；非庫存品項「吸管」（包）、「竹籤」（包）、「調味料」（份）
   · 日期、金額、每月費用總額都不變；吸管、竹籤從「進貨－餐點」移到「營業耗材」
   · is_history，不動庫存、不進應付；品項的進貨單價不改
   · 鍋燒 16 筆 21,676 這次不動
   🔴 舊費用的筆數、日期、金額或名稱對不上 ⇒ 整份中止，什麼都不會改。重跑也會中止。
   ============================================================ */
insert into inv_suppliers (org_id, name, order_via, pay_terms, tax_mode, created_by_staff_id, updated_by_staff_id)
select o.id, '淘寶', 'web', 'on_receipt', 'exempt', st.id, st.id
  from orgs o
  left join lateral (select id from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1) st on true
 where o.id = '11111111-1111-1111-1111-111111111111'
   and not exists (select 1 from inv_suppliers where org_id = o.id and name = '淘寶');

insert into inv_suppliers (org_id, name, order_via, pay_terms, pay_methods, voucher, tax_mode, created_by_staff_id, updated_by_staff_id)
select o.id, '好市多', 'self', 'on_receipt', array['card','cash'], 'invoice', 'incl', st.id, st.id
  from orgs o
  left join lateral (select id from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1) st on true
 where o.id = '11111111-1111-1111-1111-111111111111'
   and not exists (select 1 from inv_suppliers where org_id = o.id and name = '好市多');

insert into inv_items (org_id, name, kind, unit, cost_category, count_cycle, buy_tax, is_stock, supplier_id, created_by_staff_id, updated_by_staff_id)
select s.org_id, v.nm, v.k, v.u, v.c, 'weekly', 'incl', false, s.id, s.created_by_staff_id, s.created_by_staff_id
  from (values ('吸管', 'supply', '包', 'ops_supplies', '旺來昌'), ('竹籤', 'supply', '包', 'ops_supplies', '旺來昌'), ('調味料', 'food', '份', 'cogs_food', '好市多')) v(nm, k, u, c, sp)
  join inv_suppliers s on s.org_id = '11111111-1111-1111-1111-111111111111' and s.name = v.sp
 where not exists (select 1 from inv_items i where i.org_id = s.org_id and i.name = v.nm);

update inv_items set supplier_id = (select id from inv_suppliers where name = '淘寶' and org_id = inv_items.org_id)
 where org_id = '11111111-1111-1111-1111-111111111111' and name = '鑰匙圈' and supplier_id is null;

create temp table _fm (k int, d date, t bigint, nt text, s text, o bigint);
insert into _fm values
(1,'2024-06-24',14880,'鑰匙圈 1,000 個','淘寶',0),(2,'2024-08-23',730,'雞塊、薯條','好市多',1),(3,'2024-09-19',353,'雞塊、薯條','好市多',1),
(4,'2024-09-19',399,'雞塊、薯條','好市多',0),(5,'2024-09-19',564,'雞塊、薯條','好市多',0),(6,'2024-09-19',950,'雞塊、薯條','好市多',0),
(7,'2024-10-16',1911,'雞塊、薯條、調味料','好市多',0),(8,'2024-10-19',1437,'雞塊、薯條','好市多',0),(9,'2024-10-19',213,'番茄醬、竹籤、塑膠袋','旺來昌',1),
(10,'2024-10-19',399,'雞塊、薯條','好市多',0),(11,'2024-10-19',426,'調味料','好市多',0),(12,'2024-11-03',219,'醬油、吸管','旺來昌',0),
(13,'2024-11-13',1377,'雞塊、薯條','好市多',0),(14,'2024-11-19',1357,'雞塊、薯條','好市多',0),(15,'2024-11-19',1377,'雞塊、薯條','好市多',0),
(16,'2024-11-19',224,'番茄醬、辣椒醬','旺來昌',0),(17,'2024-12-05',898,'雞塊、薯條','好市多',0),(18,'2024-12-17',232,'沙茶醬','旺來昌',0),
(19,'2024-12-19',958,'雞塊','好市多',0),(20,'2024-12-28',212,'薯條','合懋',0),(21,'2025-01-06',212,'薯條','合懋',0),
(22,'2025-01-15',1377,'雞塊、薯條','好市多',0),(23,'2025-02-03',135,'雞塊','合懋',0),(24,'2025-02-04',347,'雞塊、薯條','合懋',0),
(25,'2025-02-10',562,'雞塊、薯條、辣椒醬','合懋',0),(26,'2025-02-22',530,'雞塊、薯條','合懋',0),(27,'2025-03-02',70,'醬油','旺來昌',0),
(28,'2025-03-06',531,'雞塊、薯條','合懋',0),(29,'2025-03-13',245,'沙茶醬','旺來昌',0),(30,'2025-03-23',109,'雞塊','合懋',0),
(31,'2025-03-23',120,'青江菜、醬油','旺來昌',0),(32,'2025-03-23',578,'雞塊、薯條','合懋',0),(33,'2025-04-05',530,'雞塊、薯條','合懋',0),
(34,'2025-04-22',320,'雞塊','合懋',0),(35,'2025-05-06',90,'番茄醬','旺來昌',0),(36,'2025-05-21',270,'薯條','合懋',0),
(37,'2025-05-21',320,'雞塊','合懋',0),(38,'2025-05-27',99,'醬油','旺來昌',0),(39,'2025-06-20',753,'雞塊、薯條、沙茶醬','合懋',0),
(40,'2025-06-28',250,'番茄醬、吸管','旺來昌',0),(41,'2025-06-28',271,'薯條','合懋',0),(42,'2025-07-03',322,'雞塊','合懋',0),
(43,'2025-07-26',590,'雞塊、薯條','合懋',0),(44,'2025-08-04',429,'起司條','好市多',0),(45,'2025-08-11',180,'醋、吸管','旺來昌',0),
(46,'2025-08-11',418,'雞塊、醬油','合懋',0),(47,'2025-08-23',592,'雞塊、薯條','合懋',0),(48,'2025-09-05',419,'起司條','好市多',0),
(49,'2025-09-12',95,'番茄醬','旺來昌',0),(50,'2025-09-22',299,'雞塊','合懋',0),(51,'2025-09-26',211,'薯條','合懋',0),
(52,'2025-10-16',511,'雞塊、薯條','合懋',0),(53,'2025-10-22',488,'辣椒醬、沙茶醬、醬油','旺來昌',0),(54,'2025-11-03',511,'雞塊、薯條','合懋',0),
(55,'2025-11-13',210,'薯條','合懋',0),(56,'2025-11-13',419,'起司條','好市多',0),(57,'2025-11-26',511,'雞塊、薯條','合懋',0),
(58,'2025-11-30',95,'番茄醬','旺來昌',0),(59,'2025-12-08',419,'起司條','好市多',0),(60,'2025-12-27',211,'薯條','合懋',0),
(61,'2026-01-04',399,'雞塊','合懋',0),(62,'2026-01-13',272,'薯條','合懋',0),(63,'2026-01-16',253,'番茄醬、吸管','旺來昌',0),
(64,'2026-01-29',419,'起司條','好市多',0),(65,'2026-02-06',186,'薯條','合懋',0),(66,'2026-02-22',388,'雞塊、薯條','合懋',1),
(67,'2026-02-22',484,'雞塊、薯條','合懋',5),(68,'2026-03-10',159,'胡椒粉','旺來昌',0),(69,'2026-03-10',445,'起司條','好市多',0),
(70,'2026-03-16',511,'雞塊、薯條','合懋',2),(71,'2026-03-25',511,'雞塊、薯條','合懋',2),(72,'2026-03-31',245,'沙茶醬','旺來昌',0),
(73,'2026-04-11',294,'薯條、番茄醬','合懋',2),(74,'2026-04-20',55,'沙拉油','旺來昌',0),(75,'2026-04-29',392,'雞米花、薯條','合懋',2),
(76,'2026-05-20',583,'雞塊、雞米花、薯餅','合懋',4),(77,'2026-05-20',586,'雞塊、薯條、番茄醬','合懋',0),(78,'2026-06-01',212,'薯條','合懋',0),
(79,'2026-06-06',301,'雞蛋、吸管','旺來昌',0),(80,'2026-06-12',579,'雞塊、雞米花、番茄醬','合懋',4),(81,'2026-06-17',327,'薯條、薯餅','合懋',2),
(82,'2026-06-22',454,'雞米花、薯餅','合懋',4),(83,'2026-06-24',509,'雞塊、薯條','合懋',0),(84,'2026-06-30',212,'薯條','合懋',0),
(85,'2026-07-16',445,'起司條','好市多',0),(86,'2026-07-18',514,'雞塊、薯條','合懋',5),(87,'2026-07-25',144,'番茄醬','旺來昌',0),
(88,'2026-07-29',364,'雞米花','合懋',0),(89,'2026-08-12',514,'雞塊、薯條','合懋',5),(90,'2026-08-31',483,'雞塊、雞米花','合懋',4),
(91,'2026-08-31',689,'雞米花、薯條、起司條','合懋',4),(92,'2026-09-08',575,'雞米花、起司條、番茄醬','合懋',4),(93,'2026-09-18',210,'薯條','合懋',0),
(94,'2026-09-30',779,'雞塊、雞米花、起司條','合懋',5),(95,'2026-10-19',492,'雞米花、薯條、醬油','合懋',4),(96,'2026-10-22',395,'雞米花、薯餅、番茄醬','合懋',4),
(97,'2026-10-26',476,'雞米花、起司條','合懋',1),(98,'2026-11-03',476,'雞米花、起司條','合懋',1),(99,'2026-11-06',180,'雞米花','合懋',0),
(100,'2026-11-14',640,'雞米花、薯條、雞蛋','合懋',5);

create temp table _fl (k int, ln int, nm text, q numeric, a bigint, o bigint);
insert into _fl values
(1,1,'鑰匙圈',1000,14880,0),(2,1,'雞塊',2,598,1),(2,2,'薯條',1,131,0),(3,1,'雞塊',1,299,1),(3,2,'薯條',1,53,0),(4,1,'薯條',1,399,0),
(5,1,'雞塊',1,564,0),(6,1,'雞塊',1,564,0),(6,2,'薯條',1,386,0),(7,1,'雞塊',2,958,0),(7,2,'薯條',2,798,0),(7,3,'調味料',1,155,0),
(8,1,'雞塊',3,1437,0),(9,1,'番茄醬',1,95,0),(9,2,'竹籤',1,117,1),(10,1,'薯條',1,399,0),(11,1,'調味料',1,426,0),(12,1,'醬油',1,64,0),
(12,2,'吸管',1,155,0),(13,1,'雞塊',2,958,0),(13,2,'薯條',1,419,0),(14,1,'雞塊',2,958,0),(14,2,'薯條',1,399,0),(15,1,'雞塊',2,958,0),
(15,2,'薯條',1,419,0),(16,1,'番茄醬',1,95,0),(16,2,'辣椒醬',1,129,0),(17,1,'雞塊',1,479,0),(17,2,'薯條',1,419,0),(18,1,'沙茶醬',1,232,0),
(19,1,'雞塊',2,958,0),(20,1,'薯條',1,212,0),(21,1,'薯條',1,212,0),(22,1,'雞塊',2,958,0),(22,2,'薯條',1,419,0),(23,1,'雞塊',1,135,0),
(24,1,'雞塊',1,135,0),(24,2,'薯條',1,212,0),(25,1,'雞塊',1,320,0),(25,2,'薯條',1,212,0),(25,3,'辣椒醬',1,30,0),(26,1,'雞塊',1,320,0),
(26,2,'薯條',1,210,0),(27,1,'醬油',1,70,0),(28,1,'雞塊',1,320,0),(28,2,'薯條',1,211,0),(29,1,'沙茶醬',1,245,0),(30,1,'雞塊',1,109,0),
(31,1,'青江菜',1,25,0),(31,2,'醬油',1,95,0),(32,1,'雞塊',1,299,0),(32,2,'薯條',1,279,0),(33,1,'雞塊',1,320,0),(33,2,'薯條',1,210,0),
(34,1,'雞塊',1,320,0),(35,1,'番茄醬',1,90,0),(36,1,'薯條',1,270,0),(37,1,'雞塊',1,320,0),(38,1,'醬油',1,99,0),(39,1,'雞塊',1,320,0),
(39,2,'薯條',1,212,0),(39,3,'沙茶醬',1,221,0),(40,1,'番茄醬',1,95,0),(40,2,'吸管',1,155,0),(41,1,'薯條',1,271,0),(42,1,'雞塊',1,322,0),
(43,1,'雞塊',1,320,0),(43,2,'薯條',1,270,0),(44,1,'起司條',1,429,0),(45,1,'醋',1,25,0),(45,2,'吸管',1,155,0),(46,1,'雞塊',1,320,0),
(46,2,'醬油',1,98,0),(47,1,'雞塊',1,320,0),(47,2,'薯條',1,272,0),(48,1,'起司條',1,419,0),(49,1,'番茄醬',1,95,0),(50,1,'雞塊',1,299,0),
(51,1,'薯條',1,211,0),(52,1,'雞塊',1,299,0),(52,2,'薯條',1,212,0),(53,1,'辣椒醬',1,169,0),(53,2,'沙茶醬',1,221,0),(53,3,'醬油',1,98,0),
(54,1,'雞塊',1,299,0),(54,2,'薯條',1,212,0),(55,1,'薯條',1,210,0),(56,1,'起司條',1,419,0),(57,1,'雞塊',1,299,0),(57,2,'薯條',1,212,0),
(58,1,'番茄醬',1,95,0),(59,1,'起司條',1,419,0),(60,1,'薯條',1,211,0),(61,1,'雞塊',1,399,0),(62,1,'薯條',1,272,0),(63,1,'番茄醬',1,95,0),
(63,2,'吸管',1,158,0),(64,1,'起司條',1,419,0),(65,1,'薯條',1,186,0),(66,1,'雞塊',1,299,1),(66,2,'薯條',1,88,0),(67,1,'雞塊',1,299,3),
(67,2,'薯條',1,180,2),(68,1,'胡椒粉',1,159,0),(69,1,'起司條',1,445,0),(70,1,'雞塊',1,299,1),(70,2,'薯條',1,210,1),(71,1,'雞塊',1,299,1),
(71,2,'薯條',1,210,1),(72,1,'沙茶醬',1,245,0),(73,1,'薯條',1,212,1),(73,2,'番茄醬',1,80,1),(74,1,'沙拉油',1,55,0),(75,1,'雞米花',1,180,1),
(75,2,'薯條',1,210,1),(76,1,'雞塊',1,299,2),(76,2,'雞米花',1,180,1),(76,3,'薯餅',1,100,1),(77,1,'雞塊',1,299,0),(77,2,'薯條',1,210,0),
(77,3,'番茄醬',1,77,0),(78,1,'薯條',1,212,0),(79,1,'雞蛋',2,106,0),(79,2,'吸管',1,195,0),(80,1,'雞塊',1,299,2),(80,2,'雞米花',1,180,1),
(80,3,'番茄醬',1,96,1),(81,1,'薯條',1,210,1),(81,2,'薯餅',1,115,1),(82,1,'雞米花',1,180,2),(82,2,'薯餅',1,270,2),(83,1,'雞塊',1,299,0),
(83,2,'薯條',1,210,0),(84,1,'薯條',1,212,0),(85,1,'起司條',1,445,0),(86,1,'雞塊',1,299,3),(86,2,'薯條',1,210,2),(87,1,'番茄醬',2,144,0),
(88,1,'雞米花',2,364,0),(89,1,'雞塊',1,299,3),(89,2,'薯條',1,210,2),(90,1,'雞塊',1,299,2),(90,2,'雞米花',1,180,2),(91,1,'雞米花',1,180,1),
(91,2,'薯條',1,210,1),(91,3,'起司條',1,295,2),(92,1,'雞米花',1,180,1),(92,2,'起司條',1,295,2),(92,3,'番茄醬',1,96,1),(93,1,'薯條',1,210,0),
(94,1,'雞塊',1,299,2),(94,2,'雞米花',1,180,1),(94,3,'起司條',1,295,2),(95,1,'雞米花',1,180,1),(95,2,'薯條',1,210,2),(95,3,'醬油',1,98,1),
(96,1,'雞米花',1,180,2),(96,2,'薯餅',1,115,1),(96,3,'番茄醬',1,96,1),(97,1,'雞米花',1,180,0),(97,2,'起司條',1,295,1),(98,1,'雞米花',1,180,0),
(98,2,'起司條',1,295,1),(99,1,'雞米花',1,180,0),(100,1,'雞米花',2,360,3),(100,2,'薯條',1,210,1),(100,3,'雞蛋',1,65,1);

do $$
declare
  v_store uuid := '22222222-2222-2222-2222-222222222222';   -- MAYU 高雄自由店
  v_org   uuid := (select org_id from stores where id = v_store);
  v_code  text := (select code from stores where id = v_store);
  v_owner uuid := (select id from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1);
  v_n int; v_sum bigint; n record; x record; v_id uuid; v_no text; v_entry uuid;
begin
  create temp table _fk on commit drop as
    select l.*, i.id item_id, i.unit, i.cost_category, i.is_stock from _fl l join inv_items i on i.org_id = v_org and i.name = l.nm;
  if (select count(*) from _fk) <> 167 then raise exception '品項只對到 % 行（應該是 167）', (select count(*) from _fk); end if;
  if exists (select 1 from _fm m where m.t <> (select sum(a + o) from _fk f where f.k = m.k) or m.o <> (select sum(o) from _fk f where f.k = m.k)) then
    raise exception '拆開的金額加起來跟原本不一樣'; end if;
  if (select count(distinct s.name) from _fm m join inv_suppliers s on s.org_id = v_org and s.name = m.s) <> 4 then raise exception '供應商沒有對齊'; end if;

  update fin_entries e set deleted_at = now(), updated_at = now(), updated_by_staff_id = v_owner
    from _fm m where e.store_id = v_store and e.kind = 'expense' and e.source = 'import' and e.deleted_at is null and e.receipt_id is null
                 and e.category_code in ('cogs_food', 'cogs_merch', 'ops_supplies') and e.entry_date = m.d and e.amount = m.t and e.note = m.nt;
  get diagnostics v_n = row_count;
  select sum(t) into v_sum from _fm;
  if v_n <> 100 or v_sum <> 59917 then raise exception '舊的費用對不上：% 筆 %（應該是 100 筆 59917）', v_n, v_sum; end if;

  for n in select m.*, s.id sup_id, s.tax_mode, s.voucher from _fm m join inv_suppliers s on s.org_id = v_org and s.name = m.s order by m.d, m.k loop
    select 'PR-' || v_code || '-' || to_char(n.d, 'YYMMDD') || '-' || lpad((count(*) + 1)::text, 4, '0') into v_no
      from inv_receipts where doc_no like 'PR-' || v_code || '-' || to_char(n.d, 'YYMMDD') || '-%';
    insert into inv_receipts (org_id, store_id, doc_no, supplier_id, received_on, note, total, other, tax_mode, tax, is_history, created_by_staff_id)
    values (v_org, v_store, v_no, n.sup_id, n.d, '從帳還原；炸物醬料照單價拆', n.t, n.o, n.tax_mode,
            case n.tax_mode when 'incl' then round(n.t * 5 / 105.0) else 0 end, true, v_owner)
    returning id into v_id;
    insert into inv_receipt_lines (org_id, receipt_id, line_no, kind, item_id, qty, amount, category_code, note, other)
    select v_org, v_id, f.ln, case when f.is_stock then 'item' else 'expense' end, f.item_id, f.q, f.a, f.cost_category, f.nm, f.o from _fk f where f.k = n.k;
    for x in select cost_category c, sum(a + o) a, left(n.s || '：' || string_agg(nm || ' ' || trim_scale(q) || ' ' || unit, '、' order by ln), 200) nt
               from _fk where k = n.k group by cost_category loop
      insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note, source, receipt_id, voucher, created_by_staff_id, updated_by_staff_id)
      values (v_org, v_store, n.d, 'expense', x.c, x.a, x.nt, 'receipt', v_id, n.voucher, v_owner, v_owner)
      returning id into v_entry;
      update inv_receipt_lines set fin_entry_id = v_entry where receipt_id = v_id and category_code = x.c;
    end loop;
  end loop;
end $$;

-- 驗證（單一 SELECT）
with r as (select r.*, s.name sup from inv_receipts r join inv_suppliers s on s.id = r.supplier_id where r.is_history and r.status = 'posted' and r.note = '從帳還原；炸物醬料照單價拆'),
     l as (select l.*, i.name nm from inv_receipt_lines l join inv_items i on i.id = l.item_id where l.receipt_id in (select id from r)),
     e as (select * from fin_entries where receipt_id in (select id from r) and deleted_at is null)
select * from (values
  (1, '進貨單張數、金額', (select string_agg(sup || ' ' || n || ' 張 ' || t, '、' order by n desc) from (select sup, count(*) n, sum(total) t from r group by sup) z),
      (select count(*) = 1 and sum(total) = 14880 from r where sup = '淘寶')
      and (select count(*) = 22 and sum(total) = 17508 from r where sup = '好市多')
      and (select count(*) = 20 and sum(total) = 3777 from r where sup = '旺來昌')
      and (select count(*) = 57 and sum(total) = 23752 from r where sup = '合懋')),
  (2, '主要品項數量', (select string_agg(nm || ' ' || trim_scale(q), '、' order by q desc) from (select nm, sum(qty) q from l group by nm) z),
      (select count(*) = 167 from l) and (select sum(qty) = 53 and sum(amount) = 19072 from l where nm = '雞塊')
      and (select sum(qty) = 50 and sum(amount) = 12444 from l where nm = '薯條')
      and (select sum(qty) = 12 and sum(amount) = 4470 from l where nm = '起司條')
      and (select sum(qty) = 17 and sum(amount) = 3064 from l where nm = '雞米花')
      and (select sum(qty) = 4 and sum(amount) = 600 from l where nm = '薯餅')),
  (3, '每一張：明細＋其他＝單子＝每月費用，日期也一樣',
      (select count(*) || ' 張不一樣' from r where total <> (select sum(amount + other) from l where l.receipt_id = r.id)
                                              or total <> (select coalesce(sum(amount), 0) from e where e.receipt_id = r.id and e.entry_date = r.received_on)),
      not exists (select 1 from r where total <> (select sum(amount + other) from l where l.receipt_id = r.id)
                                     or total <> (select coalesce(sum(amount), 0) from e where e.receipt_id = r.id and e.entry_date = r.received_on))),
  (4, '每月費用怎麼分', (select string_agg(category_code || ' ' || s, '、' order by category_code) from (select category_code, sum(amount) s from e group by 1) z),
      (select sum(amount) = 14880 from e where category_code = 'cogs_merch') and (select sum(amount) = 44101 from e where category_code = 'cogs_food') and (select sum(amount) = 936 from e where category_code = 'ops_supplies')),
  (5, '四種進貨裡還沒補的只剩鍋燒 16 筆', (select count(*) || ' 筆 ' || sum(amount) from fin_entries where kind = 'expense' and deleted_at is null and receipt_id is null and return_id is null and transfer_id is null and category_code in ('cogs_food', 'cogs_drink', 'cogs_snack', 'cogs_merch')),
      (select count(*) = 16 and sum(amount) = 21676 from fin_entries where kind = 'expense' and deleted_at is null and receipt_id is null and return_id is null and transfer_id is null and category_code in ('cogs_food', 'cogs_drink', 'cogs_snack', 'cogs_merch'))),
  (6, '庫存與應付沒動', (select count(*) || ' 筆庫存異動' from inv_moves where ref_id in (select id from r)),
      not exists (select 1 from inv_moves where ref_id in (select id from r)) and not exists (select 1 from r where pay_later))
) v(序, 檢查, 實際, 通過);
