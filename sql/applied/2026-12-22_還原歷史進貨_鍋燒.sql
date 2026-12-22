/* ============================================================
   還原歷史進貨：鍋燒 16 筆，共 21,676（2024/08/22～2026/12/01，自由店）—— 四種進貨的最後一批
   2026-12-22 使用者：2024/11/01 的肉片是 2 包；2024/08/22 的鍋燒意麵 850 是 100 包

   · 宵賈宵旺 7 張（配料，還有最早兩次的麵和粉）、合懋 7 張、全聯 2 張（128 元的小包肉片）
   · 數量照品項自己的單位：鍋燒意麵 1 箱＝50 包，長蟹肉棒 1 包＝100 支
   · 2024/08/22 兩張有優惠，記在「其他」−100、−30
   · 2024/11/01 5,500：六樣加起來 5,460（肉片 2 包、麵 100 包），差 40 記在「其他」
   · 2026/05/20、08/24 各 2,200：貢丸、蝦卵、蟹肉棒各 1 包，金額取整數 700／600／900（使用者）
   · 跟炸物合買的 5 張整張記合懋；塑膠袋 2、4 元記在「其他」
   · 一筆費用變一張進貨單，日期、金額、每月損益都不變；is_history，不動庫存、不進應付
   🔴 舊費用的筆數、日期、金額或名稱對不上 ⇒ 整份中止，什麼都不會改。重跑也會中止。
   ============================================================ */
create temp table _fm (k int, d date, t bigint, nt text, s text, o bigint);
insert into _fm values
(1,'2024-08-22',1150,'鍋燒意麵','宵賈宵旺',-100),
(2,'2024-08-22',3500,'鍋燒意麵','宵賈宵旺',-30),
(3,'2024-11-01',5500,'鍋燒意麵','宵賈宵旺',40),
(4,'2025-02-24',200,'鍋燒粉','合懋',0),
(5,'2025-05-12',128,'肉片','全聯',0),
(6,'2025-05-21',300,'鍋燒意麵','合懋',0),
(7,'2025-05-26',1880,'肉片、蟹肉棒','宵賈宵旺',0),
(8,'2025-07-08',411,'鍋燒粉、薯條','合懋',0),
(9,'2025-08-01',654,'鍋燒意麵、薯條、番茄醬','合懋',0),
(10,'2025-09-29',128,'肉片','全聯',0),
(11,'2025-10-03',1390,'肉片','宵賈宵旺',0),
(12,'2026-01-27',599,'鍋燒意麵、雞塊','合懋',0),
(13,'2026-03-03',387,'鍋燒粉、薯條','合懋',2),
(14,'2026-05-20',2200,'鍋燒意麵配料','宵賈宵旺',0),
(15,'2026-08-24',2200,'鍋燒意麵配料','宵賈宵旺',0),
(16,'2026-12-01',1049,'鍋燒意麵配料、雞米花、薯條、起司條','合懋',4);

create temp table _fl (k int, ln int, nm text, q numeric, a bigint, o bigint);
insert into _fl values
(1,1,'鍋燒意麵',100,850,-68),(1,2,'鍋燒粉',1,400,-32),(2,1,'小貢丸',1,900,-8),(2,2,'蝦卵',1,750,-6),(2,3,'長蟹肉棒',100,1200,-10),
(2,4,'豬肉片',1,680,-6),(3,1,'小貢丸',1,900,7),(3,2,'蝦卵',1,750,5),(3,3,'長蟹肉棒',100,1200,9),(3,4,'豬肉片',2,1360,10),
(3,5,'鍋燒粉',1,400,3),(3,6,'鍋燒意麵',100,850,6),(4,1,'鍋燒粉',1,200,0),(5,1,'豬肉片',1,128,0),(6,1,'鍋燒意麵',50,300,0),
(7,1,'豬肉片',1,680,0),(7,2,'長蟹肉棒',100,1200,0),(8,1,'鍋燒粉',1,200,0),(8,2,'薯條',1,211,0),(9,1,'鍋燒意麵',50,300,0),
(9,2,'薯條',1,270,0),(9,3,'番茄醬',1,84,0),(10,1,'豬肉片',1,128,0),(11,1,'豬肉片',2,1390,0),(12,1,'鍋燒意麵',50,300,0),
(12,2,'雞塊',1,299,0),(13,1,'鍋燒粉',1,200,1),(13,2,'薯條',1,185,1),(14,1,'小貢丸',1,700,0),(14,2,'蝦卵',1,600,0),
(14,3,'長蟹肉棒',100,900,0),(15,1,'小貢丸',1,700,0),(15,2,'蝦卵',1,600,0),(15,3,'長蟹肉棒',100,900,0),(16,1,'鍋燒意麵',50,360,1),
(16,2,'雞米花',1,180,1),(16,3,'薯條',1,210,1),(16,4,'起司條',1,295,1);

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
  if (select count(*) from _fk) <> 38 then raise exception '品項只對到 % 行（應該是 38）', (select count(*) from _fk); end if;
  if exists (select 1 from _fm m where m.t <> (select sum(a + o) from _fk f where f.k = m.k) or m.o <> (select sum(o) from _fk f where f.k = m.k)) then
    raise exception '拆開的金額加起來跟原本不一樣'; end if;
  if (select count(distinct s.name) from _fm m join inv_suppliers s on s.org_id = v_org and s.name = m.s) <> 3 then raise exception '供應商沒有對齊'; end if;

  update fin_entries e set deleted_at = now(), updated_at = now(), updated_by_staff_id = v_owner
    from _fm m where e.store_id = v_store and e.kind = 'expense' and e.source = 'import' and e.deleted_at is null and e.receipt_id is null
                 and e.category_code in ('cogs_food') and e.entry_date = m.d and e.amount = m.t and e.note = m.nt;
  get diagnostics v_n = row_count;
  select sum(t) into v_sum from _fm;
  if v_n <> 16 or v_sum <> 21676 then raise exception '舊的費用對不上：% 筆 %（應該是 16 筆 21676）', v_n, v_sum; end if;

  for n in select m.*, s.id sup_id, s.tax_mode, s.voucher from _fm m join inv_suppliers s on s.org_id = v_org and s.name = m.s order by m.d, m.k loop
    select 'PR-' || v_code || '-' || to_char(n.d, 'YYMMDD') || '-' || lpad((count(*) + 1)::text, 4, '0') into v_no
      from inv_receipts where doc_no like 'PR-' || v_code || '-' || to_char(n.d, 'YYMMDD') || '-%';
    insert into inv_receipts (org_id, store_id, doc_no, supplier_id, received_on, note, total, other, tax_mode, tax, is_history, created_by_staff_id)
    values (v_org, v_store, v_no, n.sup_id, n.d, '從帳還原；鍋燒照單價拆', n.t, n.o, n.tax_mode,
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
with r as (select r.*, s.name sup from inv_receipts r join inv_suppliers s on s.id = r.supplier_id where r.is_history and r.status = 'posted' and r.note = '從帳還原；鍋燒照單價拆'),
     l as (select l.*, i.name nm from inv_receipt_lines l join inv_items i on i.id = l.item_id where l.receipt_id in (select id from r)),
     e as (select * from fin_entries where receipt_id in (select id from r) and deleted_at is null)
select * from (values
  (1, '進貨單張數、金額', (select string_agg(sup || ' ' || n || ' 張 ' || t, '、' order by n desc) from (select sup, count(*) n, sum(total) t from r group by sup) z),
      (select count(*) = 7 and sum(total) = 17820 from r where sup = '宵賈宵旺')
      and (select count(*) = 7 and sum(total) = 3600 from r where sup = '合懋')
      and (select count(*) = 2 and sum(total) = 256 from r where sup = '全聯')),
  (2, '主要品項數量', (select string_agg(nm || ' ' || trim_scale(q), '、' order by q desc) from (select nm, sum(qty) q from l group by nm) z),
      (select count(*) = 38 from l) and (select sum(qty) = 400 and sum(amount) = 2960 from l where nm = '鍋燒意麵')
      and (select sum(qty) = 5 and sum(amount) = 1400 from l where nm = '鍋燒粉')
      and (select sum(qty) = 4 and sum(amount) = 3200 from l where nm = '小貢丸')
      and (select sum(qty) = 4 and sum(amount) = 2700 from l where nm = '蝦卵')
      and (select sum(qty) = 500 and sum(amount) = 5400 from l where nm = '長蟹肉棒')
      and (select sum(qty) = 8 and sum(amount) = 4366 from l where nm = '豬肉片')),
  (3, '每一張：明細＋其他＝單子＝每月費用，日期也一樣',
      (select count(*) || ' 張不一樣' from r where total <> (select sum(amount + other) from l where l.receipt_id = r.id)
                                              or total <> (select coalesce(sum(amount), 0) from e where e.receipt_id = r.id and e.entry_date = r.received_on)),
      not exists (select 1 from r where total <> (select sum(amount + other) from l where l.receipt_id = r.id)
                                     or total <> (select coalesce(sum(amount), 0) from e where e.receipt_id = r.id and e.entry_date = r.received_on))),
  (4, '每月費用怎麼分', (select string_agg(category_code || ' ' || s, '、' order by category_code) from (select category_code, sum(amount) s from e group by 1) z),
      (select count(*) = 16 and sum(amount) = 21676 and count(*) filter (where category_code <> 'cogs_food') = 0 from e)),
  (5, '四種進貨全部都有進貨單了', (select count(*) || ' 筆還沒補' from fin_entries where kind = 'expense' and deleted_at is null and receipt_id is null and return_id is null and transfer_id is null and category_code in ('cogs_food', 'cogs_drink', 'cogs_snack', 'cogs_merch')),
      not exists (select 1 from fin_entries where kind = 'expense' and deleted_at is null and receipt_id is null and return_id is null and transfer_id is null and category_code in ('cogs_food', 'cogs_drink', 'cogs_snack', 'cogs_merch'))),
  (6, '庫存與應付沒動', (select count(*) || ' 筆庫存異動' from inv_moves where ref_id in (select id from r)),
      not exists (select 1 from inv_moves where ref_id in (select id from r)) and not exists (select 1 from r where pay_later))
) v(序, 檢查, 實際, 通過);
