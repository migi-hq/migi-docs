/* ============================================================
   還原歷史進貨：紙杯、吸管 86 筆，共 120,352（2024/06/24～2026/11/11，自由店）
   2026-12-22～23 使用者：紙杯 10/1 以前是 MAYU 大順店、10/19～10/31 旺來昌、11/1 以後志成；吸管除了 2026/11/03 是志成，其他都是旺來昌

   · MAYU 大順店 45 張 107,030：紙杯一個 2 元，運費記在「其他」。2025/07/08 的 6,000 是 3,000 個（帳上寫 2,000 個，使用者更正）
   · 旺來昌 39 張 8,422：紙杯一條 50 個（使用者），144 元一條；吸管一包 140→150→195
   · 志成 2 張 4,900：2026/11/03 ＝ 16oz 紙杯 1 箱 1,150＋杯蓋 1 箱 2,000 個 1,000＋吸管 1 組 5 包 450（使用者）；11/11 ＝ 紙杯 2 箱 2,300
   · 吸管跟別的東西合買的 11 筆照前後單價拆；2026/10/22 紙杯＋紙碗 262 ＝ 144＋118，10/26 的 325 照兩條記
   · 新增非庫存品項：紙杯、杯蓋（個）；紙碗、吸油紙、免洗湯匙、氣炸鍋紙、食物紙袋、免洗筷（包）
   · 日期、金額、每月費用總額不變；合買的醬油、辣椒醬 224 元從「營業耗材」移到「進貨－餐點」
   · is_history，不動庫存、不進應付
   🔴 舊費用的筆數、日期、金額或名稱對不上 ⇒ 整份中止，什麼都不會改。重跑也會中止。
   ============================================================ */
insert into inv_items (org_id, name, kind, unit, buy_unit, buy_ratio, cost_category, count_cycle, buy_tax, is_stock, supplier_id, created_by_staff_id, updated_by_staff_id)
select s.org_id, v.nm, 'supply', v.u, v.bu, v.br, 'ops_supplies', 'weekly', case when s.tax_mode = 'exempt' then 'exempt' else 'incl' end, false, s.id, st.id, st.id
  from (values ('紙杯', '個', null, null::numeric, 'MAYU 大順店'), ('杯蓋', '個', '箱', 2000, '志成免洗餐具'), ('紙碗', '包', null, null, '旺來昌'), ('吸油紙', '包', null, null, '旺來昌'),
               ('免洗湯匙', '包', null, null, '旺來昌'), ('氣炸鍋紙', '包', null, null, '旺來昌'), ('食物紙袋', '包', null, null, '旺來昌'), ('免洗筷', '包', null, null, '旺來昌')) v(nm, u, bu, br, sp)
  join inv_suppliers s on s.org_id = '11111111-1111-1111-1111-111111111111' and s.name = v.sp
  left join lateral (select id from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1) st on true
 where not exists (select 1 from inv_items i where i.org_id = s.org_id and i.name = v.nm);

create temp table _fm (k int, d date, t bigint, nt text, s text, o bigint);
insert into _fm values
(1,'2024-06-24',4000,'紙杯 2,000 個','MAYU 大順店',0),(2,'2024-09-12',4210,'紙杯 2,000 個（含運費 210）','MAYU 大順店',210),
(3,'2024-10-19',303,'吸管、竹籤、吸油紙','旺來昌',0),(4,'2024-10-19',4208,'紙杯 2,000 個（含運費 208）','MAYU 大順店',208),
(5,'2024-11-22',140,'吸管','旺來昌',0),(6,'2024-11-23',2166,'紙杯 1,000 個（含運費 166）','MAYU 大順店',166),
(7,'2024-12-04',277,'吸管、免洗湯匙、氣炸鍋紙','旺來昌',0),(8,'2024-12-09',210,'醬油、吸管','旺來昌',0),
(9,'2024-12-16',2169,'紙杯 1,000 個（含運費 169）','MAYU 大順店',169),(10,'2024-12-30',318,'吸管、氣炸鍋紙','旺來昌',0),
(11,'2025-01-09',2208,'紙杯 1,000 個（含運費 208）','MAYU 大順店',208),(12,'2025-01-18',300,'吸管','旺來昌',0),
(13,'2025-01-25',2201,'紙杯 1,000 個（含運費 201）','MAYU 大順店',201),(14,'2025-02-11',2146,'紙杯 1,000 個（含運費 146）','MAYU 大順店',146),
(15,'2025-02-24',147,'吸管、食物紙袋','旺來昌',0),(16,'2025-02-28',2140,'紙杯 1,000 個（含運費 140）','MAYU 大順店',140),
(17,'2025-03-17',150,'吸管','旺來昌',0),(18,'2025-03-21',2180,'紙杯 1,000 個（含運費 180）','MAYU 大順店',180),
(19,'2025-04-05',2170,'紙杯 1,000 個（含運費 170）','MAYU 大順店',170),(20,'2025-04-07',150,'吸管','旺來昌',0),
(21,'2025-04-25',150,'吸管','旺來昌',0),(22,'2025-04-26',2190,'紙杯 1,000 個（含運費 190）','MAYU 大順店',190),
(23,'2025-05-16',150,'吸管','旺來昌',0),(24,'2025-06-03',110,'紙杯 50 個','MAYU 大順店',0),
(25,'2025-06-06',2192,'紙杯 1,000 個（含運費 192）','MAYU 大順店',192),(26,'2025-06-09',150,'吸管','旺來昌',0),
(27,'2025-06-20',2400,'紙杯 1,000 個（含運費 400）','MAYU 大順店',400),(28,'2025-07-08',6400,'紙杯 2,000 個（含運費 400）','MAYU 大順店',400),
(29,'2025-07-26',316,'吸管、竹籤、氣炸鍋紙','旺來昌',0),(30,'2025-08-18',2234,'紙杯 1,000 個（含運費 234）','MAYU 大順店',234),
(31,'2025-09-07',2234,'紙杯 1,000 個（含運費 234）','MAYU 大順店',234),(32,'2025-09-26',150,'吸管','旺來昌',0),
(33,'2025-09-26',2210,'紙杯 1,000 個（含運費 210）','MAYU 大順店',210),(34,'2025-10-12',2190,'紙杯 1,000 個（含運費 190）','MAYU 大順店',190),
(35,'2025-10-16',150,'吸管','旺來昌',0),(36,'2025-10-29',2238,'紙杯 1,000 個（含運費 238）','MAYU 大順店',238),
(37,'2025-11-03',100,'吸管','旺來昌',0),(38,'2025-11-13',150,'吸管','旺來昌',0),
(39,'2025-11-14',2210,'紙杯 1,000 個（含運費 210）','MAYU 大順店',210),(40,'2025-12-04',2176,'紙杯 1,000 個（含運費 176）','MAYU 大順店',176),
(41,'2025-12-08',150,'吸管','旺來昌',0),(42,'2025-12-24',2176,'紙杯 1,000 個（含運費 176）','MAYU 大順店',176),
(43,'2025-12-27',195,'吸管、免洗筷','旺來昌',0),(44,'2026-01-10',2200,'紙杯 1,000 個（含運費 200）','MAYU 大順店',200),
(45,'2026-01-26',100,'紙杯 50 個','MAYU 大順店',0),(46,'2026-01-26',2220,'紙杯 1,000 個（含運費 220）','MAYU 大順店',220),
(47,'2026-02-06',332,'吸管、氣炸鍋紙','旺來昌',0),(48,'2026-02-10',2176,'紙杯 1,000 個（含運費 176）','MAYU 大順店',176),
(49,'2026-02-10',2220,'紙杯 1,000 個（含運費 220）','MAYU 大順店',220),(50,'2026-02-22',150,'吸管','旺來昌',0),
(51,'2026-03-05',4210,'紙杯 2,000 個（含運費 210）','MAYU 大順店',210),(52,'2026-03-16',150,'吸管','旺來昌',0),
(53,'2026-03-31',2210,'紙杯 1,000 個（含運費 210）','MAYU 大順店',210),(54,'2026-04-11',150,'吸管','旺來昌',0),
(55,'2026-04-13',2209,'紙杯 1,000 個（含運費 209）','MAYU 大順店',209),(56,'2026-04-29',170,'吸管','旺來昌',0),
(57,'2026-04-29',2200,'紙杯 1,000 個（含運費 200）','MAYU 大順店',200),(58,'2026-05-07',2229,'紙杯 1,000 個（含運費 229）','MAYU 大順店',229),
(59,'2026-05-20',375,'吸管、氣炸鍋紙','旺來昌',0),(60,'2026-05-23',2220,'紙杯 1,000 個（含運費 220）','MAYU 大順店',220),
(61,'2026-06-05',2220,'紙杯 1,000 個（含運費 220）','MAYU 大順店',220),(62,'2026-06-22',2202,'紙杯 1,000 個（含運費 202）','MAYU 大順店',202),
(63,'2026-06-24',195,'吸管','旺來昌',0),(64,'2026-06-29',2204,'紙杯 1,000 個（含運費 204）','MAYU 大順店',204),
(65,'2026-07-16',195,'吸管','旺來昌',0),(66,'2026-07-25',2173,'紙杯 1,000 個（含運費 173）','MAYU 大順店',173),
(67,'2026-07-25',2202,'紙杯 1,000 個（含運費 202）','MAYU 大順店',202),(68,'2026-08-04',349,'辣椒醬、醬油、吸管','旺來昌',0),
(69,'2026-08-24',195,'吸管','旺來昌',0),(70,'2026-08-24',2202,'紙杯 1,000 個（含運費 202）','MAYU 大順店',202),
(71,'2026-08-24',2245,'紙杯 1,000 個（含運費 245）','MAYU 大順店',245),(72,'2026-09-04',2202,'紙杯 1,000 個（含運費 202）','MAYU 大順店',202),
(73,'2026-09-18',290,'吸管、氣炸鍋紙','旺來昌',0),(74,'2026-09-18',2226,'紙杯 1,000 個（含運費 226）','MAYU 大順店',226),
(75,'2026-10-01',2202,'紙杯 1,000 個（含運費 202）','MAYU 大順店',202),(76,'2026-10-14',195,'吸管','旺來昌',0),
(77,'2026-10-19',276,'紙杯','旺來昌',0),(78,'2026-10-19',288,'紙杯','旺來昌',0),
(79,'2026-10-22',262,'紙杯、紙碗','旺來昌',0),(80,'2026-10-26',144,'紙杯','旺來昌',0),
(81,'2026-10-26',288,'紙杯','旺來昌',0),(82,'2026-10-26',325,'紙杯','旺來昌',0),
(83,'2026-10-31',144,'紙杯','旺來昌',0),(84,'2026-10-31',293,'紙杯','旺來昌',5),
(85,'2026-11-03',2600,'紙杯、杯蓋、吸管','志成免洗餐具',0),(86,'2026-11-11',2300,'紙杯','志成免洗餐具',0);

create temp table _fl (k int, ln int, nm text, q numeric, a bigint, o bigint);
insert into _fl values
(1,1,'紙杯',2000,4000,0),(2,1,'紙杯',2000,4000,210),(3,1,'吸管',1,140,0),(3,2,'竹籤',1,65,0),(3,3,'吸油紙',1,98,0),
(4,1,'紙杯',2000,4000,208),(5,1,'吸管',1,140,0),(6,1,'紙杯',1000,2000,166),(7,1,'吸管',1,140,0),(7,2,'免洗湯匙',1,45,0),
(7,3,'氣炸鍋紙',1,92,0),(8,1,'醬油',1,70,0),(8,2,'吸管',1,140,0),(9,1,'紙杯',1000,2000,169),(10,1,'吸管',1,140,0),
(10,2,'氣炸鍋紙',2,178,0),(11,1,'紙杯',1000,2000,208),(12,1,'吸管',2,300,0),(13,1,'紙杯',1000,2000,201),(14,1,'紙杯',1000,2000,146),
(15,1,'吸管',1,100,0),(15,2,'食物紙袋',1,47,0),(16,1,'紙杯',1000,2000,140),(17,1,'吸管',1,150,0),(18,1,'紙杯',1000,2000,180),
(19,1,'紙杯',1000,2000,170),(20,1,'吸管',1,150,0),(21,1,'吸管',1,150,0),(22,1,'紙杯',1000,2000,190),(23,1,'吸管',1,150,0),
(24,1,'紙杯',50,110,0),(25,1,'紙杯',1000,2000,192),(26,1,'吸管',1,150,0),(27,1,'紙杯',1000,2000,400),(28,1,'紙杯',3000,6000,400),
(29,1,'吸管',1,150,0),(29,2,'竹籤',1,65,0),(29,3,'氣炸鍋紙',1,101,0),(30,1,'紙杯',1000,2000,234),(31,1,'紙杯',1000,2000,234),
(32,1,'吸管',1,150,0),(33,1,'紙杯',1000,2000,210),(34,1,'紙杯',1000,2000,190),(35,1,'吸管',1,150,0),(36,1,'紙杯',1000,2000,238),
(37,1,'吸管',1,100,0),(38,1,'吸管',1,150,0),(39,1,'紙杯',1000,2000,210),(40,1,'紙杯',1000,2000,176),(41,1,'吸管',1,150,0),
(42,1,'紙杯',1000,2000,176),(43,1,'吸管',1,150,0),(43,2,'免洗筷',1,45,0),(44,1,'紙杯',1000,2000,200),(45,1,'紙杯',50,100,0),
(46,1,'紙杯',1000,2000,220),(47,1,'吸管',1,150,0),(47,2,'氣炸鍋紙',2,182,0),(48,1,'紙杯',1000,2000,176),(49,1,'紙杯',1000,2000,220),
(50,1,'吸管',1,150,0),(51,1,'紙杯',2000,4000,210),(52,1,'吸管',1,150,0),(53,1,'紙杯',1000,2000,210),(54,1,'吸管',1,150,0),
(55,1,'紙杯',1000,2000,209),(56,1,'吸管',1,170,0),(57,1,'紙杯',1000,2000,200),(58,1,'紙杯',1000,2000,229),(59,1,'吸管',1,195,0),
(59,2,'氣炸鍋紙',2,180,0),(60,1,'紙杯',1000,2000,220),(61,1,'紙杯',1000,2000,220),(62,1,'紙杯',1000,2000,202),(63,1,'吸管',1,195,0),
(64,1,'紙杯',1000,2000,204),(65,1,'吸管',1,195,0),(66,1,'紙杯',1000,2000,173),(67,1,'紙杯',1000,2000,202),(68,1,'辣椒醬',1,45,0),
(68,2,'醬油',1,109,0),(68,3,'吸管',1,195,0),(69,1,'吸管',1,195,0),(70,1,'紙杯',1000,2000,202),(71,1,'紙杯',1000,2000,245),
(72,1,'紙杯',1000,2000,202),(73,1,'吸管',1,195,0),(73,2,'氣炸鍋紙',1,95,0),(74,1,'紙杯',1000,2000,226),(75,1,'紙杯',1000,2000,202),
(76,1,'吸管',1,195,0),(77,1,'紙杯',100,276,0),(78,1,'紙杯',100,288,0),(79,1,'紙杯',50,144,0),(79,2,'紙碗',1,118,0),
(80,1,'紙杯',50,144,0),(81,1,'紙杯',100,288,0),(82,1,'紙杯',100,325,0),(83,1,'紙杯',50,144,0),(84,1,'紙杯',100,288,5),
(85,1,'冷熱紙杯晶點黑16oz',1000,1150,0),(85,2,'杯蓋',2000,1000,0),(85,3,'吸管',5,450,0),(86,1,'冷熱紙杯晶點黑16oz',2000,2300,0);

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
  if (select count(*) from _fk) <> 104 then raise exception '品項只對到 % 行（應該是 104）', (select count(*) from _fk); end if;
  if exists (select 1 from _fm m where m.t <> (select sum(a + o) from _fk f where f.k = m.k) or m.o <> (select sum(o) from _fk f where f.k = m.k)) then
    raise exception '拆開的金額加起來跟原本不一樣'; end if;
  if (select count(distinct s.name) from _fm m join inv_suppliers s on s.org_id = v_org and s.name = m.s) <> 3 then raise exception '供應商沒有對齊'; end if;

  update fin_entries e set deleted_at = now(), updated_at = now(), updated_by_staff_id = v_owner
    from _fm m where e.store_id = v_store and e.kind = 'expense' and e.source = 'import' and e.deleted_at is null and e.receipt_id is null
                 and e.category_code in ('ops_supplies') and e.entry_date = m.d and e.amount = m.t and e.note = m.nt;
  get diagnostics v_n = row_count;
  select sum(t) into v_sum from _fm;
  if v_n <> 86 or v_sum <> 120352 then raise exception '舊的費用對不上：% 筆 %（應該是 86 筆 120352）', v_n, v_sum; end if;

  for n in select m.*, s.id sup_id, s.tax_mode, s.voucher from _fm m join inv_suppliers s on s.org_id = v_org and s.name = m.s order by m.d, m.k loop
    select 'PR-' || v_code || '-' || to_char(n.d, 'YYMMDD') || '-' || lpad((count(*) + 1)::text, 4, '0') into v_no
      from inv_receipts where doc_no like 'PR-' || v_code || '-' || to_char(n.d, 'YYMMDD') || '-%';
    insert into inv_receipts (org_id, store_id, doc_no, supplier_id, received_on, note, total, other, tax_mode, tax, is_history, created_by_staff_id)
    values (v_org, v_store, v_no, n.sup_id, n.d, '從帳還原；紙杯吸管照單價拆', n.t, n.o, n.tax_mode,
            case n.tax_mode when 'incl' then round(n.t * 5 / 105.0) else 0 end, true, v_owner)
    returning id into v_id;
    insert into inv_receipt_lines (org_id, receipt_id, line_no, kind, item_id, qty, amount, category_code, note, other)
    select v_org, v_id, f.ln, case when f.is_stock then 'item' else 'expense' end, f.item_id, f.q, f.a, f.cost_category, f.nm, f.o from _fk f where f.k = n.k;
    for x in select cost_category c, sum(a + o) a, left(n.s || '：' || string_agg(nm || ' ' || trim_scale(q) || ' ' || unit, '、' order by ln) || case when n.s = 'MAYU 大順店' and n.o > 0 then '（含運費 ' || n.o || '）' else '' end, 200) nt
               from _fk where k = n.k group by cost_category loop
      insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note, source, receipt_id, voucher, created_by_staff_id, updated_by_staff_id)
      values (v_org, v_store, n.d, 'expense', x.c, x.a, x.nt, 'receipt', v_id, n.voucher, v_owner, v_owner)
      returning id into v_entry;
      update inv_receipt_lines set fin_entry_id = v_entry where receipt_id = v_id and category_code = x.c;
    end loop;
  end loop;
end $$;

-- 驗證（單一 SELECT）
with r as (select r.*, s.name sup from inv_receipts r join inv_suppliers s on s.id = r.supplier_id where r.is_history and r.status = 'posted' and r.note = '從帳還原；紙杯吸管照單價拆'),
     l as (select l.*, i.name nm from inv_receipt_lines l join inv_items i on i.id = l.item_id where l.receipt_id in (select id from r)),
     e as (select * from fin_entries where receipt_id in (select id from r) and deleted_at is null)
select * from (values
  (1, '進貨單張數、金額', (select string_agg(sup || ' ' || n || ' 張 ' || t, '、' order by n desc) from (select sup, count(*) n, sum(total) t from r group by sup) z),
      (select count(*) = 45 and sum(total) = 107030 from r where sup = 'MAYU 大順店')
      and (select count(*) = 39 and sum(total) = 8422 from r where sup = '旺來昌')
      and (select count(*) = 2 and sum(total) = 4900 from r where sup = '志成免洗餐具')),
  (2, '主要品項數量', (select string_agg(nm || ' ' || trim_scale(q), '、' order by q desc) from (select nm, sum(qty) q from l group by nm) z),
      (select count(*) = 104 from l)
      and (select sum(qty) = 49750 and sum(amount) = 100107 from l where nm = '紙杯')
      and (select sum(qty) = 37 and sum(amount) = 5435 from l where nm = '吸管')
      and (select sum(qty) = 9 and sum(amount) = 828 from l where nm = '氣炸鍋紙')
      and (select sum(qty) = 3000 and sum(amount) = 3450 from l where nm = '冷熱紙杯晶點黑16oz')
      and (select sum(qty) = 2000 and sum(amount) = 1000 from l where nm = '杯蓋')),
  (3, '每一張：明細＋其他＝單子＝每月費用，日期也一樣',
      (select count(*) || ' 張不一樣' from r where total <> (select sum(amount + other) from l where l.receipt_id = r.id)
                                              or total <> (select coalesce(sum(amount), 0) from e where e.receipt_id = r.id and e.entry_date = r.received_on)),
      not exists (select 1 from r where total <> (select sum(amount + other) from l where l.receipt_id = r.id)
                                     or total <> (select coalesce(sum(amount), 0) from e where e.receipt_id = r.id and e.entry_date = r.received_on))),
  (4, '每月費用怎麼分', (select string_agg(category_code || ' ' || s, '、' order by category_code) from (select category_code, sum(amount) s from e group by 1) z),
      (select sum(amount) = 120128 from e where category_code = 'ops_supplies') and (select sum(amount) = 224 from e where category_code = 'cogs_food')),
  (5, '還沒補的耗材裡沒有紙杯、吸管了', (select count(*) || ' 筆' from fin_entries where kind = 'expense' and deleted_at is null and receipt_id is null and note ~ '紙杯|吸管'),
      not exists (select 1 from fin_entries where kind = 'expense' and deleted_at is null and receipt_id is null and note ~ '紙杯|吸管')),
  (6, '庫存與應付沒動', (select count(*) || ' 筆庫存異動' from inv_moves where ref_id in (select id from r)),
      not exists (select 1 from inv_moves where ref_id in (select id from r)) and not exists (select 1 from r where pay_later))
) v(序, 檢查, 實際, 通過);
