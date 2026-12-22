/* ============================================================
   還原歷史進貨：剩下的零碎耗材 55 筆，共 23,944（2024/08/12～2026/11/03，自由店）—— 舊帳的最後一批
   2026-12-23 使用者：廚房用品、鍋具、雪平鍋是宜得利；菸蒂桶小北；保溫杯、香氛精油是 MAYU 大順店；其餘照列給他看的猜測

   · 宜得利 14 張 10,169、MAYU 大順店 2 張 3,870、還沒寫 1 張 914、小北百貨 25 張 6,063、旺來昌 10 張 1,777、全聯 2 張 694、志成免洗餐具 1 張 457
   · 面紙盒 914 使用者還沒說跟誰買 ⇒ 供應商空著
   · 帳上沒寫數量，一律記 1（香氛精油 10 公升；菜瓜布 138、78 各 2 包）；分不出買什麼的記「廚房用品」1 批
   · 合買的照前後單買的價錢推估拆開
   · 新增供應商「宜得利」與 21 個非庫存品項
   · 日期、金額、每月費用總額不變；細項照品項重分（清潔用品 6,965、營業耗材 16,813、餐點 166）
   · is_history，不動庫存、不進應付
   🔴 舊費用的筆數、日期、金額或名稱對不上 ⇒ 整份中止，什麼都不會改。重跑也會中止。
   ============================================================ */
insert into inv_suppliers (org_id, name, order_via, pay_terms, pay_methods, voucher, tax_mode, created_by_staff_id, updated_by_staff_id)
select o.id, '宜得利', 'self', 'on_receipt', array['card','cash'], 'invoice', 'incl', st.id, st.id
  from orgs o
  left join lateral (select id from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1) st on true
 where o.id = '11111111-1111-1111-1111-111111111111'
   and not exists (select 1 from inv_suppliers where org_id = o.id and name = '宜得利');

insert into inv_items (org_id, name, kind, unit, cost_category, count_cycle, buy_tax, is_stock, supplier_id, created_by_staff_id, updated_by_staff_id)
select '11111111-1111-1111-1111-111111111111', v.nm, 'supply', v.u, v.c, 'weekly', 'incl', false, s.id, st.id, st.id
  from (values ('廚房用品', '批', 'ops_supplies', '宜得利'), ('香氛精油', '公升', 'ops_clean_sup', 'MAYU 大順店'), ('面紙盒', '批', 'ops_supplies', null), ('保溫杯', '批', 'ops_supplies', 'MAYU 大順店'),
               ('酒精', '瓶', 'ops_clean_sup', '小北百貨'), ('拖把', '支', 'ops_clean_sup', '小北百貨'), ('肥皂盤', '個', 'ops_clean_sup', '小北百貨'), ('抹布', '包', 'ops_clean_sup', '小北百貨'),
               ('香皂', '個', 'ops_clean_sup', '小北百貨'), ('驅蟲劑', '瓶', 'ops_clean_sup', '小北百貨'), ('手套', '包', 'ops_clean_sup', '小北百貨'), ('除臭錠', '包', 'ops_clean_sup', '小北百貨'),
               ('洗手乳', '瓶', 'ops_clean_sup', '小北百貨'), ('瀝水網', '個', 'ops_clean_sup', '小北百貨'), ('菸蒂桶', '個', 'ops_supplies', '小北百貨'), ('電池', '包', 'ops_supplies', '小北百貨'),
               ('烘焙紙', '包', 'ops_supplies', '旺來昌'), ('餐具', '包', 'ops_supplies', '旺來昌'), ('叉子', '包', 'ops_supplies', '旺來昌'), ('餐碗', '包', 'ops_supplies', '旺來昌'),
               ('油瓶', '個', 'ops_supplies', '全聯')) v(nm, u, c, sp)
  left join inv_suppliers s on s.org_id = '11111111-1111-1111-1111-111111111111' and s.name = v.sp
  left join lateral (select id from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1) st on true
 where not exists (select 1 from inv_items i where i.org_id = '11111111-1111-1111-1111-111111111111' and i.name = v.nm);

create temp table _fm (k int, d date, t bigint, nt text, s text);
insert into _fm values
(1,'2024-08-12',1700,'鍋具、糖桶、冷水壺','宜得利'),(2,'2024-08-12',2670,'香氛精油 10 公升','MAYU 大順店'),(3,'2024-08-13',914,'面紙盒',''),
(4,'2024-08-20',620,'廚房用品','宜得利'),(5,'2024-08-23',290,'廚房用品','宜得利'),(6,'2024-09-19',277,'酒精','小北百貨'),
(7,'2024-09-19',442,'廚房用品','宜得利'),(8,'2024-09-19',486,'廚房用品','宜得利'),(9,'2024-09-19',577,'廚房用品','宜得利'),
(10,'2024-09-19',698,'廚房用品','宜得利'),(11,'2024-09-19',904,'廚房用品','宜得利'),(12,'2024-09-19',1128,'廚房用品','宜得利'),
(13,'2024-09-24',849,'拖把','小北百貨'),(14,'2024-10-11',1200,'保溫杯','MAYU 大順店'),(15,'2024-10-19',316,'廚房用品','宜得利'),
(16,'2024-11-04',399,'酒精','小北百貨'),(17,'2024-11-19',138,'菜瓜布','小北百貨'),(18,'2024-11-19',223,'肥皂盤','小北百貨'),
(19,'2024-11-19',747,'廚房用品','宜得利'),(20,'2024-11-19',1615,'廚房用品','宜得利'),(21,'2024-12-18',448,'湯匙、雪平鍋','宜得利'),
(22,'2025-01-11',65,'竹籤','旺來昌'),(23,'2025-01-18',70,'抹布','小北百貨'),(24,'2025-02-04',198,'廚房用品','宜得利'),
(25,'2025-02-20',179,'烘焙紙','旺來昌'),(26,'2025-02-28',45,'濾網','小北百貨'),(27,'2025-02-28',79,'濾網','小北百貨'),
(28,'2025-03-04',228,'菜瓜布、香皂、驅蟲劑','小北百貨'),(29,'2025-03-06',104,'菸灰缸、手套','小北百貨'),(30,'2025-03-29',197,'餐具','旺來昌'),
(31,'2025-04-09',200,'電池','小北百貨'),(32,'2025-05-06',367,'除臭錠、清潔劑','小北百貨'),(33,'2025-06-06',42,'免洗筷','旺來昌'),
(34,'2025-06-06',49,'叉子','旺來昌'),(35,'2025-06-17',209,'廁所芳香劑','小北百貨'),(36,'2025-07-03',719,'酒精、清潔劑、洗手乳','小北百貨'),
(37,'2025-08-11',436,'餐碗','旺來昌'),(38,'2025-08-21',139,'濾網、洗手乳','小北百貨'),(39,'2025-08-23',179,'電池','小北百貨'),
(40,'2025-09-17',324,'沙拉油、氣炸鍋紙、油瓶','全聯'),(41,'2025-09-17',370,'衛生紙','全聯'),(42,'2025-09-19',89,'手套','小北百貨'),
(43,'2025-10-24',39,'菜瓜布','小北百貨'),(44,'2025-12-08',104,'菜瓜布、抹布','小北百貨'),(45,'2026-01-04',219,'電池','小北百貨'),
(46,'2026-01-27',78,'菜瓜布','小北百貨'),(47,'2026-02-22',156,'醬油、湯匙','旺來昌'),(48,'2026-04-13',79,'香皂','小北百貨'),
(49,'2026-07-10',42,'免洗筷','旺來昌'),(50,'2026-07-10',467,'餐碗、叉子','旺來昌'),(51,'2026-08-04',70,'瀝水網','小北百貨'),
(52,'2026-09-04',229,'海綿、菸灰缸','小北百貨'),(53,'2026-09-04',931,'菸蒂桶','小北百貨'),(54,'2026-10-19',144,'竹籤、氣炸鍋紙','旺來昌'),
(55,'2026-11-03',457,'餐碗、叉子','志成免洗餐具');

create temp table _fl (k int, ln int, nm text, q numeric, a bigint, t text);
insert into _fl values
(1,1,'廚房用品',1,1700,'鍋具、糖桶、冷水壺'),(2,1,'香氛精油',10,2670,'香氛精油'),(3,1,'面紙盒',1,914,'面紙盒'),(4,1,'廚房用品',1,620,'廚房用品'),
(5,1,'廚房用品',1,290,'廚房用品'),(6,1,'酒精',1,277,'酒精'),(7,1,'廚房用品',1,442,'廚房用品'),(8,1,'廚房用品',1,486,'廚房用品'),
(9,1,'廚房用品',1,577,'廚房用品'),(10,1,'廚房用品',1,698,'廚房用品'),(11,1,'廚房用品',1,904,'廚房用品'),(12,1,'廚房用品',1,1128,'廚房用品'),
(13,1,'拖把',1,849,'拖把'),(14,1,'保溫杯',1,1200,'保溫杯'),(15,1,'廚房用品',1,316,'廚房用品'),(16,1,'酒精',1,399,'酒精'),
(17,1,'菜瓜布',2,138,'菜瓜布'),(18,1,'肥皂盤',1,223,'肥皂盤'),(19,1,'廚房用品',1,747,'廚房用品'),(20,1,'廚房用品',1,1615,'廚房用品'),
(21,1,'廚房用品',1,448,'湯匙、雪平鍋'),(22,1,'竹籤',1,65,'竹籤'),(23,1,'抹布',1,70,'抹布'),(24,1,'廚房用品',1,198,'廚房用品'),
(25,1,'烘焙紙',1,179,'烘焙紙'),(26,1,'濾網',1,45,'濾網'),(27,1,'濾網',1,79,'濾網'),(28,1,'菜瓜布',1,49,'菜瓜布'),
(28,2,'香皂',1,79,'香皂'),(28,3,'驅蟲劑',1,100,'驅蟲劑'),(29,1,'菸灰缸',1,79,'菸灰缸'),(29,2,'手套',1,25,'手套'),
(30,1,'餐具',1,197,'餐具'),(31,1,'電池',1,200,'電池'),(32,1,'除臭錠',1,286,'除臭錠'),(32,2,'清潔劑',1,81,'清潔劑'),
(33,1,'免洗筷',1,42,'免洗筷'),(34,1,'叉子',1,49,'叉子'),(35,1,'廁所芳香劑',1,209,'廁所芳香劑'),(36,1,'酒精',1,399,'酒精'),
(36,2,'清潔劑',1,81,'清潔劑'),(36,3,'洗手乳',1,239,'洗手乳'),(37,1,'餐碗',1,436,'餐碗'),(38,1,'濾網',1,79,'濾網'),
(38,2,'洗手乳',1,60,'洗手乳'),(39,1,'電池',1,179,'電池'),(40,1,'沙拉油',1,55,'沙拉油'),(40,2,'氣炸鍋紙',1,95,'氣炸鍋紙'),
(40,3,'油瓶',1,174,'油瓶'),(41,1,'衛生紙',1,370,'衛生紙（包數不明）'),(42,1,'手套',1,89,'手套'),(43,1,'菜瓜布',1,39,'菜瓜布'),
(44,1,'菜瓜布',1,39,'菜瓜布'),(44,2,'抹布',1,65,'抹布'),(45,1,'電池',1,219,'電池'),(46,1,'菜瓜布',2,78,'菜瓜布'),
(47,1,'醬油',1,111,'醬油'),(47,2,'免洗湯匙',1,45,'免洗湯匙'),(48,1,'香皂',1,79,'香皂'),(49,1,'免洗筷',1,42,'免洗筷'),
(50,1,'餐碗',1,418,'餐碗'),(50,2,'叉子',1,49,'叉子'),(51,1,'瀝水網',1,70,'瀝水網'),(52,1,'海綿',1,69,'海綿'),
(52,2,'菸灰缸',2,160,'菸灰缸'),(53,1,'菸蒂桶',1,931,'菸蒂桶'),(54,1,'竹籤',1,65,'竹籤'),(54,2,'氣炸鍋紙',1,79,'氣炸鍋紙'),
(55,1,'餐碗',1,408,'餐碗'),(55,2,'叉子',1,49,'叉子');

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
  if (select count(*) from _fk) <> 70 then raise exception '品項只對到 % 行（應該是 70）', (select count(*) from _fk); end if;
  if exists (select 1 from _fm m where m.t <> (select sum(a) from _fk f where f.k = m.k)) then
    raise exception '拆開的金額加起來跟原本不一樣'; end if;
  if (select count(distinct s.name) from _fm m join inv_suppliers s on s.org_id = v_org and s.name = m.s) <> 6 then raise exception '供應商沒有對齊'; end if;

  update fin_entries e set deleted_at = now(), updated_at = now(), updated_by_staff_id = v_owner
    from _fm m where e.store_id = v_store and e.kind = 'expense' and e.source = 'import' and e.deleted_at is null and e.receipt_id is null
                 and e.category_code in ('ops_supplies', 'ops_clean_sup') and e.entry_date = m.d and e.amount = m.t and e.note = m.nt;
  get diagnostics v_n = row_count;
  select sum(t) into v_sum from _fm;
  if v_n <> 55 or v_sum <> 23944 then raise exception '舊的費用對不上：% 筆 %（應該是 55 筆 23944）', v_n, v_sum; end if;

  for n in select m.*, s.id sup_id, coalesce(s.tax_mode, 'incl') tax_mode, s.voucher from _fm m left join inv_suppliers s on s.org_id = v_org and s.name = m.s order by m.d, m.k loop
    select 'PR-' || v_code || '-' || to_char(n.d, 'YYMMDD') || '-' || lpad((count(*) + 1)::text, 4, '0') into v_no
      from inv_receipts where doc_no like 'PR-' || v_code || '-' || to_char(n.d, 'YYMMDD') || '-%';
    insert into inv_receipts (org_id, store_id, doc_no, supplier_id, received_on, note, total, other, tax_mode, tax, is_history, created_by_staff_id)
    values (v_org, v_store, v_no, n.sup_id, n.d, '從帳還原；零碎耗材，數量推估', n.t, 0, n.tax_mode,
            case n.tax_mode when 'incl' then round(n.t * 5 / 105.0) else 0 end, true, v_owner)
    returning id into v_id;
    insert into inv_receipt_lines (org_id, receipt_id, line_no, kind, item_id, qty, amount, category_code, note, other)
    select v_org, v_id, f.ln, case when f.is_stock then 'item' else 'expense' end, f.item_id, f.q, f.a, f.cost_category, f.t, 0 from _fk f where f.k = n.k;
    for x in select cost_category c, sum(a) a, left(case when n.s <> '' then n.s || '：' else '' end || string_agg(t || ' ' || trim_scale(q) || ' ' || unit, '、' order by ln), 200) nt
               from _fk where k = n.k group by cost_category loop
      insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note, source, receipt_id, voucher, created_by_staff_id, updated_by_staff_id)
      values (v_org, v_store, n.d, 'expense', x.c, x.a, x.nt, 'receipt', v_id, n.voucher, v_owner, v_owner)
      returning id into v_entry;
      update inv_receipt_lines set fin_entry_id = v_entry where receipt_id = v_id and category_code = x.c;
    end loop;
  end loop;
end $$;

-- 驗證（單一 SELECT）
with r as (select r.*, coalesce(s.name, '還沒寫') sup from inv_receipts r left join inv_suppliers s on s.id = r.supplier_id where r.is_history and r.status = 'posted' and r.note = '從帳還原；零碎耗材，數量推估'),
     l as (select l.*, i.name nm from inv_receipt_lines l join inv_items i on i.id = l.item_id where l.receipt_id in (select id from r)),
     e as (select * from fin_entries where receipt_id in (select id from r) and deleted_at is null)
select * from (values
  (1, '進貨單張數、金額', (select string_agg(sup || ' ' || n || ' 張 ' || t, '、' order by n desc) from (select sup, count(*) n, sum(total) t from r group by sup) z),
      (select count(*) = 14 and sum(total) = 10169 from r where sup = '宜得利')
      and (select count(*) = 2 and sum(total) = 3870 from r where sup = 'MAYU 大順店')
      and (select count(*) = 1 and sum(total) = 914 from r where sup = '還沒寫')
      and (select count(*) = 25 and sum(total) = 6063 from r where sup = '小北百貨')
      and (select count(*) = 10 and sum(total) = 1777 from r where sup = '旺來昌')
      and (select count(*) = 2 and sum(total) = 694 from r where sup = '全聯')
      and (select count(*) = 1 and sum(total) = 457 from r where sup = '志成免洗餐具')),
  (2, '明細行數、品項種類', (select count(*) || ' 行 ' || count(distinct nm) || ' 種' from l), (select count(*) = 70 from l)),
  (3, '每一張：明細＋其他＝單子＝每月費用，日期也一樣',
      (select count(*) || ' 張不一樣' from r where total <> (select sum(amount + other) from l where l.receipt_id = r.id)
                                              or total <> (select coalesce(sum(amount), 0) from e where e.receipt_id = r.id and e.entry_date = r.received_on)),
      not exists (select 1 from r where total <> (select sum(amount + other) from l where l.receipt_id = r.id)
                                     or total <> (select coalesce(sum(amount), 0) from e where e.receipt_id = r.id and e.entry_date = r.received_on))),
  (4, '每月費用怎麼分', (select string_agg(category_code || ' ' || s, '、' order by category_code) from (select category_code, sum(amount) s from e group by 1) z),
      (select sum(amount) = 16813 from e where category_code = 'ops_supplies') and (select sum(amount) = 6965 from e where category_code = 'ops_clean_sup') and (select sum(amount) = 166 from e where category_code = 'cogs_food')),
  (5, '進貨、耗材、清潔用品全部都有進貨單了', (select count(*) || ' 筆還沒補' from fin_entries where kind = 'expense' and deleted_at is null and receipt_id is null and return_id is null and transfer_id is null and category_code in ('cogs_food', 'cogs_drink', 'cogs_snack', 'cogs_merch', 'ops_supplies', 'ops_clean_sup')),
      not exists (select 1 from fin_entries where kind = 'expense' and deleted_at is null and receipt_id is null and return_id is null and transfer_id is null and category_code in ('cogs_food', 'cogs_drink', 'cogs_snack', 'cogs_merch', 'ops_supplies', 'ops_clean_sup'))),
  (6, '庫存與應付沒動', (select count(*) || ' 筆庫存異動' from inv_moves where ref_id in (select id from r)),
      not exists (select 1 from inv_moves where ref_id in (select id from r)) and not exists (select 1 from r where pay_later))
) v(序, 檢查, 實際, 通過);
