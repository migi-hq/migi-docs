/* ============================================================
   還原歷史進貨・第五批：DUSKIN 樂清 16 次，共 29,040（2025/09/19～2026/11/26，自由店）
   做法跟可樂機一樣：is_history = true，不動庫存、不進應付、不算開始用進貨單的日期；
   舊的那 16 筆費用標成刪除，換成進貨單記的（日期、總金額不變）。
   紙巾、擦手紙記「其他費用－營業耗材」，其他記「其他費用－清潔用品」⇒ 有紙類的月份一筆會拆成兩筆，總額不變。

   內容怎麼來的（2026-12-17～18 使用者逐張確認）
   · 2025/09/19：使用者給的明細（洗手乳機台 2、洗手乳 4、酒精機 2、酒精除菌包 4）
   · 其餘每張都含尿石 2、芳香 1（每 4 週來換芳香劑時收款，收的是上次到這次之間送的東西）
   · 2026/04 起對照跟業務的叫貨對話；「衛生紙」＝柔拭紙巾，10/27 起 360，之前 370
   · 3 張差額記在「其他」：7/31 ＋60、8/31 ＋20、9/27 ＋60（剛好都是「紙巾包數 × 20」，原因不明）

   🔴 舊費用的筆數、日期或金額對不上 ⇒ 整份中止，什麼都不會改。重跑也會中止。
   ============================================================ */
create temp table _lq (id uuid, d date, t bigint, o bigint);
insert into _lq values
  ('638e8f3f-0a1f-40e8-a56b-069b4b886bc1','2025-09-19',1800,0),
  ('37d19b8d-0eb5-44cf-ab50-0e15af630eb1','2025-10-08',1570,0),
  ('09e9d3de-a180-4063-9f2d-a20602e0df7b','2025-11-14',1940,0),
  ('ff839c95-b6fd-4625-8c69-482e9a74de0c','2025-12-11',970,0),
  ('a7b79f9b-68cc-4b96-9498-00a0a0d6c989','2026-01-08',970,0),
  ('92e0b880-5398-4370-b7e9-cba56f240672','2026-02-06',2540,0),
  ('7f3964da-9adf-4935-afc8-0c25ca7ed450','2026-03-06',970,0),
  ('47e0feab-d171-4eba-81be-e1808a88c679','2026-04-03',2140,0),
  ('32352caf-87a1-4969-8b5c-b24280af1da5','2026-05-07',2220,0),
  ('77adff36-6ba3-4733-9ef6-c8151ed6df4d','2026-06-06',2440,0),
  ('6c5188b8-91d5-45d6-978d-4819d74f4ede','2026-07-01',970,0),
  ('ca63028d-bac1-46c5-a1a1-6470b4487eb2','2026-07-31',2370,60),
  ('315f2def-6c81-461f-9c88-7e806fa9f84b','2026-08-31',1790,20),
  ('aab48b18-c790-4492-b665-8ed3c0fdefa8','2026-09-27',2870,60),
  ('dfc314ba-68fe-4ae5-8f3a-5909f829a8e8','2026-10-27',1560,0),
  ('5e448e23-aad4-44a9-b113-eb8336d3cb45','2026-11-26',1920,0);

-- 每張的明細：k ＝ 品項代號（對照在下面），q ＝ 數量，p ＝ 單價
create temp table _ll (d date, o int, k text, q int, p int);
insert into _ll values
  ('2025-09-19',1,'soapm',2,200),('2025-09-19',2,'soap',4,100),('2025-09-19',3,'alcm',2,200),('2025-09-19',4,'alc',4,150),
  ('2025-10-08',1,'urine',2,200),('2025-10-08',2,'aroma',1,200),('2025-10-08',3,'paper',1,370),('2025-10-08',4,'towel',1,600),
  ('2025-11-14',1,'urine',2,200),('2025-11-14',2,'aroma',1,200),('2025-11-14',3,'paper',2,370),('2025-11-14',4,'towel',1,600),
  ('2025-12-11',1,'urine',2,200),('2025-12-11',2,'aroma',1,200),('2025-12-11',3,'paper',1,370),
  ('2026-01-08',1,'urine',2,200),('2026-01-08',2,'aroma',1,200),('2026-01-08',3,'paper',1,370),
  ('2026-02-06',1,'urine',2,200),('2026-02-06',2,'aroma',1,200),('2026-02-06',3,'paper',2,370),('2026-02-06',4,'towel',2,600),
  ('2026-03-06',1,'urine',2,200),('2026-03-06',2,'aroma',1,200),('2026-03-06',3,'paper',1,370),
  ('2026-04-03',1,'urine',2,200),('2026-04-03',2,'aroma',1,200),('2026-04-03',3,'paper',2,370),('2026-04-03',4,'towel',1,600),('2026-04-03',5,'soap',2,100),
  ('2026-05-07',1,'urine',2,200),('2026-05-07',2,'aroma',1,200),('2026-05-07',3,'paper',2,370),('2026-05-07',4,'towel',1,600),('2026-05-07',5,'alc4l',1,280),
  ('2026-06-06',1,'urine',2,200),('2026-06-06',2,'aroma',1,200),('2026-06-06',3,'paper',2,370),('2026-06-06',4,'towel',1,600),('2026-06-06',5,'soap',2,100),('2026-06-06',6,'alc',2,150),
  ('2026-07-01',1,'urine',2,200),('2026-07-01',2,'aroma',1,200),('2026-07-01',3,'paper',1,370),
  ('2026-07-31',1,'urine',2,200),('2026-07-31',2,'aroma',1,200),('2026-07-31',3,'paper',3,370),('2026-07-31',4,'towel',1,600),
  ('2026-08-31',1,'urine',2,200),('2026-08-31',2,'aroma',1,200),('2026-08-31',3,'paper',1,370),('2026-08-31',4,'towel',1,600),('2026-08-31',5,'soap',2,100),
  ('2026-09-27',1,'urine',2,200),('2026-09-27',2,'aroma',1,200),('2026-09-27',3,'paper',3,370),('2026-09-27',4,'towel',1,600),('2026-09-27',5,'soap',2,100),('2026-09-27',6,'alc',2,150),
  ('2026-10-27',1,'urine',2,200),('2026-10-27',2,'aroma',1,200),('2026-10-27',3,'paper',1,360),('2026-10-27',4,'towel',1,600),
  ('2026-11-26',1,'urine',2,200),('2026-11-26',2,'aroma',1,200),('2026-11-26',3,'paper',2,360),('2026-11-26',4,'towel',1,600);

do $$
declare
  v_store uuid := '22222222-2222-2222-2222-222222222222';   -- MAYU 高雄自由店
  v_org   uuid := (select org_id from stores where id = v_store);
  v_code  text := (select code from stores where id = v_store);
  v_sup   uuid := '7d19996f-c663-404b-8406-49d7f6e198e9';    -- DUSKIN 樂清
  v_owner uuid := (select id from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1);
  v_n int; v_sum bigint; n record; x record;
  v_id uuid; v_no text; v_line int; v_goods bigint; v_cum bigint; v_share bigint; v_entry uuid;
begin
  if (select name from inv_suppliers where id = v_sup) is distinct from 'DUSKIN 樂清' then raise exception '找不到 DUSKIN 樂清'; end if;
  create temp table _it on commit drop as
    select v.k, i.id, i.name, i.unit, i.cost_category
      from (values ('urine', '網狀尿石去除劑'), ('aroma', 'BF複方精油芳香（櫻花）'), ('paper', '樂清柔拭紙巾300'), ('towel', '樂清抽取式擦手紙4000'),
                   ('soap', '抗菌保濕洗手乳（清香）800ml'), ('alc', '按壓式酒精除菌包（亞多芬酒精潔淨液）350ml'), ('alc4l', '清菌酒精75%（醫療用）4L'),
                   ('soapm', 'DS洗手乳機台（白）'), ('alcm', '按壓式酒精機')) v(k, nm)
      join inv_items i on i.org_id = v_org and i.name = v.nm and i.supplier_id = v_sup;
  if (select count(*) from _it) <> 9 then raise exception '樂清的 9 個品項只找到 % 個', (select count(*) from _it); end if;
  if exists (select 1 from _lq q where q.t <> q.o + (select sum(l.q * l.p) from _ll l where l.d = q.d)) then raise exception '明細加起來跟金額對不上'; end if;

  -- 舊的費用：要剛好 16 筆、29,040，每一筆的日期與金額都跟上面的表一樣，才換掉
  update fin_entries e set deleted_at = now(), updated_at = now(), updated_by_staff_id = v_owner
    from _lq q where e.id = q.id and e.store_id = v_store and e.kind = 'expense' and e.source = 'import' and e.deleted_at is null
                 and e.receipt_id is null and e.entry_date = q.d and e.amount = q.t;
  get diagnostics v_n = row_count;
  select sum(t) into v_sum from _lq;
  if v_n <> 16 or v_sum <> 29040 then raise exception '舊的費用對不上：% 筆 %（應該是 16 筆 29040）', v_n, v_sum; end if;

  for n in select * from _lq order by d loop
    select 'PR-' || v_code || '-' || to_char(n.d, 'YYMMDD') || '-' || lpad((count(*) + 1)::text, 4, '0') into v_no
      from inv_receipts where doc_no like 'PR-' || v_code || '-' || to_char(n.d, 'YYMMDD') || '-%';
    insert into inv_receipts (org_id, store_id, doc_no, supplier_id, received_on, note, total, other, tax_mode, tax, is_history, created_by_staff_id)
    values (v_org, v_store, v_no, v_sup, n.d,
            case when n.d = '2025-09-19' then '明細是使用者給的'
                 when n.o = 0 then '內容是從帳與叫貨對話推估的'
                 else '內容是從帳與叫貨對話推估的；金額跟單價差 ' || n.o || ' 元（每包紙巾多 20 元，原因不明），記在其他' end,
            n.t, n.o, 'incl', round(n.t * 5 / 105.0), true, v_owner)
    returning id into v_id;
    v_line := 0; v_cum := 0; v_goods := n.t - n.o;
    for x in select i.*, l.q, l.p from _ll l join _it i on i.k = l.k where l.d = n.d order by l.o loop
      v_line := v_line + 1;
      v_share := round(n.o * (v_cum + x.q * x.p)::numeric / v_goods) - round(n.o * v_cum::numeric / v_goods);
      v_cum := v_cum + x.q * x.p;
      insert into inv_receipt_lines (org_id, receipt_id, line_no, kind, item_id, qty, amount, category_code, note, other)
      values (v_org, v_id, v_line, 'expense', x.id, x.q, x.q * x.p, x.cost_category, x.name, v_share);
    end loop;
    if v_cum <> v_goods then raise exception '% 明細 % 跟合計 % 對不上', n.d, v_cum, v_goods; end if;
    -- 每月費用：照費用細項各記一筆（同一張單、同一天）
    for x in select l.category_code c, sum(l.amount + l.other) a,
                    left('DUSKIN 樂清：' || string_agg(i.name || ' ' || trim_scale(l.qty) || ' ' || i.unit, '、' order by l.line_no), 200) nt
               from inv_receipt_lines l join inv_items i on i.id = l.item_id where l.receipt_id = v_id group by l.category_code loop
      insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note, source, receipt_id, voucher, created_by_staff_id, updated_by_staff_id)
      values (v_org, v_store, n.d, 'expense', x.c, x.a, x.nt, 'receipt', v_id, 'invoice', v_owner, v_owner)
      returning id into v_entry;
      update inv_receipt_lines set fin_entry_id = v_entry where receipt_id = v_id and category_code = x.c;
    end loop;
  end loop;
end $$;

-- 驗證（單一 SELECT）
with r as (select * from inv_receipts where supplier_id = '7d19996f-c663-404b-8406-49d7f6e198e9' and is_history and status = 'posted'),
     l as (select l.*, i.name from inv_receipt_lines l join inv_items i on i.id = l.item_id where l.receipt_id in (select id from r)),
     e as (select * from fin_entries where receipt_id in (select id from r) and deleted_at is null)
select * from (values
  (1, '張數、行數、金額', (select count(*) || ' 張 ' || (select count(*) from l) || ' 行 ' || sum(total) from r), (select count(*) = 16 and sum(total) = 29040 from r) and (select count(*) = 67 from l)),
  (2, '明細加起來＝單子金額＝每月費用加起來，日期也一樣',
      (select count(*) || ' 張不一樣' from r where total <> (select sum(amount + other) from l where l.receipt_id = r.id)
                                              or total <> (select coalesce(sum(amount), 0) from e where e.receipt_id = r.id and e.entry_date = r.received_on)),
      not exists (select 1 from r where total <> (select sum(amount + other) from l where l.receipt_id = r.id)
                                     or total <> (select coalesce(sum(amount), 0) from e where e.receipt_id = r.id and e.entry_date = r.received_on))),
  (3, '每月費用怎麼分', (select string_agg(category_code || ' ' || n || ' 筆 ' || s, '、' order by category_code) from (select category_code, count(*) n, sum(amount) s from e group by 1) z),
      (select sum(amount) = 29040 from e) and (select count(distinct category_code) = 2 from e)),
  (4, '舊的那 16 筆都換掉了', (select count(*) || ' 筆還在' from fin_entries where id in (select id from _lq) and deleted_at is null), not exists (select 1 from fin_entries where id in (select id from _lq) and deleted_at is null)),
  (5, '庫存沒被動到、沒有混進應付', (select count(*) || ' 筆異動' from inv_moves where ref_id in (select id from r)), not exists (select 1 from inv_moves where ref_id in (select id from r)) and not exists (select 1 from r where pay_later)),
  (6, '2026/06/06 那張長這樣', (select string_agg(name || '×' || trim_scale(qty), '、' order by line_no) from l where receipt_id = (select id from r where received_on = '2026-06-06')),
      (select count(*) = 6 from l where receipt_id = (select id from r where received_on = '2026-06-06')))
) v(序, 檢查, 實際, 通過);
