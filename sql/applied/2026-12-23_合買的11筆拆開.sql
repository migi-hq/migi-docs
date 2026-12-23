-- 名稱有頓號、還沒拆開的 11 筆（2026-12-23 使用者逐筆回答），自由店
--
--   A 2024/08/12 宜得利    1,700 → 煮紅茶的鍋子 2 個 1,198（一個 599）、糖桶 1 個 204、冷水壺 2 個 298（一個 149）　　🔴 鍋子 2 個是使用者說的，其餘數量與單價都是推估
--   B 2024/11/19 振宇五金    438 → 螺絲起子 134（照 2025/05/27 單買的價錢）、掛鉤 304
--   C 2024/12/18 宜得利      448 → 陶瓷湯匙 1 支 49、雪平鍋 1 個 399（推估）
--     2026/02/22 旺來昌「醬油、湯匙」156 是免洗湯匙（使用者）⇒ 維持醬油 111、元寶彎湯匙PS 45，不動
--   D 2025/09/22 丁丁藥局    279 → OK 繃 79、藥膏 200（推估，沒有別次紀錄）
--   E 2025/11/14 九乘九       51 → 膠帶 16、便條紙 35（便條紙照 G 推出來的）
--   F 2026/02/16 小北百貨    109 → 麻將籃 39、瀝水網 1 個 70（照 2026/08/04 單買的價錢；瀝水網是清潔用品，所以多一筆費用）
--   G 2026/03/31 九乘九      125 → 原子筆 90（照 2025 年單買的價錢）、便條紙 35
--   H 2025/10/31 師傅      6,000 → 地毯維修 1,500、漏電斷路器安裝 1,000、無熔絲開關更換（含線路查修）3,500
--   I 2026/03/25 清潔      2,600 → 廁所清潔 1,600、油水分離槽清潔 1,000
--   J 2026/07/01 清潔      3,000 → 廁所清潔 1,600、油水分離槽清潔 1,000、流理台清潔 400
--   K 2026/12/03 清潔      2,600 → 廁所清潔 1,600、油水分離槽清潔 1,000
--
-- 費用總額不變。任何一筆對不上就整份中止、什麼都不改；重跑也會中止。
do $$
declare
  v_org   uuid := '11111111-1111-1111-1111-111111111111';
  v_store uuid := '22222222-2222-2222-2222-222222222222';   -- MAYU 高雄自由店
  v_owner uuid := (select id from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1);
  v_sum0 bigint; v_sum1 bigint; v_n int; v_entry uuid;
  r record; l record; x record;
begin
  select sum(amount) into v_sum0 from fin_entries where store_id = v_store and kind = 'expense' and deleted_at is null;

  -- 新品項（非庫存）
  insert into inv_items (org_id, name, kind, unit, cost_category, count_cycle, buy_tax, is_stock, supplier_id, created_by_staff_id, updated_by_staff_id)
  select v_org, v.nm, 'supply', v.u, 'ops_supplies', 'weekly', 'incl', false, (select id from inv_suppliers where org_id = v_org and name = '宜得利'), v_owner, v_owner
    from (values ('煮紅茶的鍋子', '個'), ('雪平鍋', '個'), ('糖桶', '個'), ('冷水壺', '個'), ('陶瓷湯匙', '支')) v(nm, u);

  -- 進貨單：一張單一行，改成一樣一行
  create temp table _p (doc text, old text, total int, ln int, item text, nt text, q numeric, amt int) on commit drop;
  insert into _p values
    ('PR-S01-240812-0001', '鍋具、糖桶、冷水壺',       1700, 1, '煮紅茶的鍋子', '煮紅茶的鍋子', 2, 1198),
    ('PR-S01-240812-0001', '鍋具、糖桶、冷水壺',       1700, 2, '糖桶',     '糖桶',     1, 204),
    ('PR-S01-240812-0001', '鍋具、糖桶、冷水壺',       1700, 3, '冷水壺',   '冷水壺',   2, 298),
    ('PR-S01-241119-0012', '螺絲起子、掛鉤',            438, 1, null,       '螺絲起子', null, 134),
    ('PR-S01-241119-0012', '螺絲起子、掛鉤',            438, 2, null,       '掛鉤',     null, 304),
    ('PR-S01-241218-0001', '湯匙、雪平鍋',              448, 1, '陶瓷湯匙', '陶瓷湯匙', 1, 49),
    ('PR-S01-241218-0001', '湯匙、雪平鍋',              448, 2, '雪平鍋',   '雪平鍋',   1, 399),
    ('PR-S01-250922-0002', '急救用品（OK 繃、藥膏）',   279, 1, null,       'OK 繃',    null, 79),
    ('PR-S01-250922-0002', '急救用品（OK 繃、藥膏）',   279, 2, null,       '藥膏',     null, 200),
    ('PR-S01-251114-0006', '膠帶、便條紙',               51, 1, null,       '膠帶',     null, 16),
    ('PR-S01-251114-0006', '膠帶、便條紙',               51, 2, null,       '便條紙',   null, 35),
    ('PR-S01-260216-0003', '麻將籃、濾水網',            109, 1, null,       '麻將籃',   null, 39),
    ('PR-S01-260216-0003', '麻將籃、濾水網',            109, 2, '瀝水網',   '瀝水網',   1, 70),
    ('PR-S01-260331-0003', '原子筆、便條紙',            125, 1, null,       '原子筆',   null, 90),
    ('PR-S01-260331-0003', '原子筆、便條紙',            125, 2, null,       '便條紙',   null, 35);

  for r in select doc, old, total, sum(amt) s from _p group by 1, 2, 3 loop
    if r.s <> r.total then raise exception '% 拆完是 %，應該是 %', r.doc, r.s, r.total; end if;
    select li.* into l from inv_receipt_lines li join inv_receipts rc on rc.id = li.receipt_id
     where rc.org_id = v_org and rc.store_id = v_store and rc.doc_no = r.doc and rc.total = r.total and rc.is_history and rc.status <> 'void'
       and li.line_no = 1 and li.note = r.old and li.amount = r.total;
    if not found then raise exception '% 跟查到的不一樣，沒有改', r.doc; end if;
    select count(*) into v_n from inv_receipt_lines where receipt_id = l.receipt_id;
    if v_n <> 1 then raise exception '% 已經有 % 行', r.doc, v_n; end if;

    for x in select p.*, i.id iid, coalesce(i.cost_category, l.category_code) cat
               from _p p left join inv_items i on i.org_id = v_org and i.name = p.item where p.doc = r.doc order by p.ln loop
      if x.item is not null and x.iid is null then raise exception '找不到品項 %', x.item; end if;
      v_entry := l.fin_entry_id;
      if x.cat <> l.category_code then    -- 瀝水網是清潔用品：另外一筆費用
        insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note, source, voucher, voucher_note, receipt_id, created_by_staff_id, updated_by_staff_id)
        select org_id, store_id, entry_date, kind, x.cat, x.amt, x.nt, source, voucher, voucher_note, receipt_id, v_owner, v_owner
          from fin_entries where id = l.fin_entry_id and deleted_at is null
        returning id into v_entry;
        if v_entry is null then raise exception '% 找不到費用', r.doc; end if;
      end if;
      if x.ln = 1 then
        update inv_receipt_lines set item_id = x.iid, qty = x.q, amount = x.amt, note = x.nt where id = l.id;
      else
        insert into inv_receipt_lines (org_id, receipt_id, line_no, kind, item_id, qty, amount, category_code, note, fin_entry_id)
        values (v_org, l.receipt_id, x.ln, 'expense', x.iid, x.q, x.amt, x.cat, x.nt, v_entry);
      end if;
    end loop;

    -- 費用的名稱與金額照明細重算
    update fin_entries e
       set note = public._inv_receipt_names(e.receipt_id, e.category_code),
           amount = (select sum(li.amount) from inv_receipt_lines li where li.fin_entry_id = e.id),
           updated_at = now(), updated_by_staff_id = v_owner
     where e.receipt_id = l.receipt_id and e.deleted_at is null;
    update inv_receipts set note = '從帳還原；合買的，每樣金額與數量是推估' where id = l.receipt_id;
  end loop;

  -- 師傅與清潔：原本那一筆留第一樣，其他各多一筆
  create temp table _s (d date, old text, total int, ln int, nt text, amt int) on commit drop;
  insert into _s values
    ('2025-10-31', '地毯維修、漏電斷路器及無熔絲開關更換', 6000, 1, '地毯維修', 1500),
    ('2025-10-31', '地毯維修、漏電斷路器及無熔絲開關更換', 6000, 2, '漏電斷路器安裝', 1000),
    ('2025-10-31', '地毯維修、漏電斷路器及無熔絲開關更換', 6000, 3, '無熔絲開關更換（含線路查修）', 3500),
    ('2026-03-25', '廁所、油水分離槽清潔', 2600, 1, '廁所清潔', 1600),
    ('2026-03-25', '廁所、油水分離槽清潔', 2600, 2, '油水分離槽清潔', 1000),
    ('2026-07-01', '廁所、油水分離槽清潔', 3000, 1, '廁所清潔', 1600),
    ('2026-07-01', '廁所、油水分離槽清潔', 3000, 2, '油水分離槽清潔', 1000),
    ('2026-07-01', '廁所、油水分離槽清潔', 3000, 3, '流理台清潔', 400),
    ('2026-12-03', '廁所、油水分離槽清潔', 2600, 1, '廁所清潔', 1600),
    ('2026-12-03', '廁所、油水分離槽清潔', 2600, 2, '油水分離槽清潔', 1000);
  for r in select d, old, total, sum(amt) s from _s group by 1, 2, 3 loop
    if r.s <> r.total then raise exception '% 拆完是 %，應該是 %', r.d, r.s, r.total; end if;
    select count(*) into v_n from fin_entries where store_id = v_store and kind = 'expense' and deleted_at is null and source = 'import'
       and entry_date = r.d and note = r.old and amount = r.total;
    if v_n <> 1 then raise exception '% % 對到 % 筆', r.d, r.old, v_n; end if;
    select id into v_entry from fin_entries where store_id = v_store and kind = 'expense' and deleted_at is null and source = 'import'
       and entry_date = r.d and note = r.old and amount = r.total;
    insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note, source, voucher, voucher_note, supplier_id, created_by_staff_id, updated_by_staff_id)
    select e.org_id, e.store_id, e.entry_date, e.kind, e.category_code, s.amt, s.nt, e.source, e.voucher, e.voucher_note, e.supplier_id, v_owner, v_owner
      from fin_entries e join _s s on s.d = r.d and s.ln > 1 where e.id = v_entry;
    update fin_entries e set note = s.nt, amount = s.amt, updated_at = now(), updated_by_staff_id = v_owner
      from _s s where e.id = v_entry and s.d = r.d and s.ln = 1;
  end loop;

  select sum(amount) into v_sum1 from fin_entries where store_id = v_store and kind = 'expense' and deleted_at is null;
  if v_sum0 <> v_sum1 then raise exception '費用合計變了：% → %', v_sum0, v_sum1; end if;
end $$;

-- 驗證（單一 SELECT）
with e as (select * from fin_entries where store_id = '22222222-2222-2222-2222-222222222222' and kind = 'expense' and deleted_at is null),
rc as (select * from inv_receipts where doc_no in ('PR-S01-240812-0001','PR-S01-241119-0012','PR-S01-241218-0001','PR-S01-250922-0002','PR-S01-251114-0006','PR-S01-260216-0003','PR-S01-260331-0003')),
ln as (select li.*, i.name item from inv_receipt_lines li join rc on rc.id = li.receipt_id left join inv_items i on i.id = li.item_id)
select '① 費用合計沒變 7,058,588' as 檢查, case when sum(amount) = 7058588 then '✅ ' else '⚠ 跑之前有新登記就會不同：' end || sum(amount) as 結果 from e
union all
select '② 7 張進貨單：明細、單子、費用三邊一樣', case when count(*) = 7 and bool_and(rc.total = (select sum(amount) from ln where receipt_id = rc.id) and rc.total = (select sum(amount) from e where receipt_id = rc.id)) then '✅' else '🔴' end from rc
union all
select '③ 進貨單拆成 15 行', case when count(*) = 15 then '✅' else '🔴 ' || count(*) end from ln
union all
select '④ 煮紅茶的鍋子 2 個 1,198、陶瓷湯匙 49、雪平鍋 399', case when sum(amount) filter (where item = '煮紅茶的鍋子' and qty = 2) = 1198
        and sum(amount) filter (where item = '陶瓷湯匙') = 49 and sum(amount) filter (where item = '雪平鍋') = 399 then '✅' else '🔴' end from ln
union all
select '⑤ 瀝水網 70 進清潔用品、麻將籃 39 留在麻將用品', case when count(*) = 2 and bool_or(amount = 70 and category_code = 'ops_clean_sup') and bool_or(amount = 39 and category_code = 'ops_tiles') then '✅' else '🔴' end
  from e where receipt_id = (select id from rc where doc_no = 'PR-S01-260216-0003')
union all
select '⑥ 地毯與開關 3 筆 6,000', case when count(*) = 3 and sum(amount) = 6000 then '✅' else '🔴' end from e where entry_date = '2025-10-31' and category_code = 'ops_repair' and note in ('地毯維修', '漏電斷路器安裝', '無熔絲開關更換（含線路查修）')
union all
select '⑦ 三次清潔拆成 7 筆 8,200', case when count(*) = 7 and sum(amount) = 8200 then '✅' else '🔴' end from e where entry_date in ('2026-03-25', '2026-07-01', '2026-12-03') and note in ('廁所清潔', '油水分離槽清潔', '流理台清潔')
union all
select '⑧ 舊的合併寫法都沒有了', case when count(*) = 0 then '✅' else '🔴 ' || count(*) end from e where note in ('廁所、油水分離槽清潔', '地毯維修、漏電斷路器及無熔絲開關更換', '急救用品（OK 繃、藥膏）', '麻將籃、濾水網') or note like '鍋具、%' or note like '湯匙、雪平鍋%';
