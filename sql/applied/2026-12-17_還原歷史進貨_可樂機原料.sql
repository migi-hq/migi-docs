/* ============================================================
   還原歷史進貨・第四批：可樂機原料 109 次，共 483,995（太古可口可樂，2024/07/09～2026/11/28）
   做法跟前三批一樣：is_history = true，不動庫存、不算開始用進貨單的日期；舊的「可樂機原料」標成刪除，換成進貨單記的那一筆（日期、金額都不變）。

   怎麼拆的
   · 單價（使用者給的，兩年半沒調過）：可樂 20L 2,030／ZERO、雪碧、檸檬紅茶 1,015／柳橙、蘋果 1,075／二氧化碳 225
   · 105 次的金額剛好只有一種拆法 ⇒ 二氧化碳 46 桶、果汁 112 袋是實際的，不是推估
   · 口味是推估：使用者 2026-12-17 說「蘋果汁與檸檬紅茶叫貨頻率是其他商品兩倍」，再加上一次一種一袋
     （7,225 ＝ 六種各一袋，出現 7 次；12/11 那張真的進貨單也是這樣叫）
   · 4 次跟單價對不上，用最接近的組合，差額記在「其他」：2024/07/09 −5、08/23 ＋20、2025/03/21 −10、08/11 ＋20

   🔴 舊費用的筆數、日期或金額對不上 ⇒ 整份中止，什麼都不會改。重跑也會中止。
   ============================================================ */
create temp table _ck (id uuid, d date, t bigint, coke int, zero int, sprite int, tea int, orange int, apple int, co2 int, o int);
insert into _ck values
  ('14c37ec2-e6a2-4172-8715-0253beaa3b82','2024-07-09',7895,1,1,1,1,1,1,3,-5),
  ('74a2a34f-8659-441b-921b-4e925c3603e5','2024-08-23',2170,0,0,0,0,1,1,0,20),
  ('3fdbcf54-88ae-4bab-9433-777acb884ff7','2024-08-30',2030,0,0,1,1,0,0,0,0),
  ('29e43159-efee-403a-ae2d-5c0b35d00346','2024-08-30',3045,1,0,0,1,0,0,0,0),
  ('8ed0438a-2213-4053-a9d8-f9d8ad87afde','2024-09-11',6150,1,1,1,1,0,1,0,0),
  ('9296bed1-572a-4923-9480-0912f69e4df2','2024-09-13',7165,1,1,1,2,0,1,0,0),
  ('77126b37-6a87-4e5c-a42f-f548e340abb2','2024-09-27',4345,0,1,1,1,0,1,1,0),
  ('89a0308a-84da-4218-bc9b-3330d07fe357','2024-10-06',2090,0,0,0,1,1,0,0,0),
  ('d407fb81-540b-4e31-8e62-48f0339c460f','2024-10-11',5300,1,1,1,1,0,0,1,0),
  ('a0cc29c6-1b0e-4f61-a224-3680329073b6','2024-10-18',5300,1,1,1,1,0,0,1,0),
  ('30165e10-088f-4d61-904f-e13ba7783fd4','2024-10-21',2090,0,0,0,1,0,1,0,0),
  ('e5928c58-0ae9-430f-821d-b019a8123687','2024-10-25',2090,0,0,0,1,0,1,0,0),
  ('ea94ed1f-8f36-41ff-b67b-f4dd09ee4340','2024-10-25',2090,0,0,0,1,1,0,0,0),
  ('1b62bfea-23ba-4a44-9a36-4d66286b47f0','2024-11-02',6150,1,1,1,1,0,1,0,0),
  ('f3ecebf7-6e6a-4db9-83c0-29eaf5e87496','2024-11-09',5360,1,1,0,1,0,1,1,0),
  ('9b9bf1e3-485e-4f92-a800-67474dcaa198','2024-11-15',2315,0,0,0,1,1,0,1,0),
  ('5993b6e5-5045-487d-aaf1-0a92c6dc48e6','2024-11-22',5360,1,0,1,1,0,1,1,0),
  ('23e36b05-6baa-4332-9fc8-25c8cff6165a','2024-11-29',4120,0,1,1,1,0,1,0,0),
  ('d421d52c-74ae-4461-9a0e-e5490d7184d0','2024-12-05',2090,0,0,0,1,1,0,0,0),
  ('691884f0-4b5c-4f29-9c70-127ea1cd851c','2024-12-13',5360,1,1,0,1,0,1,1,0),
  ('a539232a-28eb-4ad5-ac8a-c6b30b643d43','2024-12-28',2090,0,0,0,1,0,1,0,0),
  ('6d0b3255-2fec-4c29-95a5-9495cb7bc576','2025-01-04',5360,1,1,1,0,1,0,1,0),
  ('c8f3dd97-8b9a-4eb7-a57e-a0963e74927e','2025-01-11',3495,1,0,0,1,0,0,2,0),
  ('1097f6a5-3389-438c-a64c-c08a954dc11d','2025-01-17',4120,0,1,1,1,0,1,0,0),
  ('7173b226-6269-4fff-9906-2eeadcbc5324','2025-01-25',9255,2,1,1,1,1,1,0,0),
  ('70daf142-8d7d-4136-b9d8-24d82bc78add','2025-02-07',6150,1,1,1,1,0,1,0,0),
  ('ecad4326-2b5f-4d81-8dde-21587b4b2cf1','2025-02-14',2315,0,0,0,1,0,1,1,0),
  ('398fda34-4dbf-49b7-ae0c-2c65c3e49a53','2025-02-25',7165,1,1,1,2,1,0,0,0),
  ('4be37e35-fe95-47fa-b7b7-a5945ac87dc5','2025-03-07',2090,0,0,0,1,0,1,0,0),
  ('24e510ff-abc7-472d-91a8-c4002c284885','2025-03-13',5135,1,0,1,1,0,1,0,0),
  ('063dec9e-ae6f-4e18-a0ac-4d1ef2e162ea','2025-03-21',5350,1,1,0,1,1,0,1,-10),
  ('16f6331e-bd40-4dd1-83b8-169fc7ed51f8','2025-03-30',6210,1,0,1,1,1,1,0,0),
  ('a182751f-eeb9-4539-a231-1751e259c9da','2025-04-09',2030,0,1,0,1,0,0,0,0),
  ('3937aae7-e18b-4a9c-8e18-11018308cd76','2025-04-10',2090,0,0,0,1,0,1,0,0),
  ('de3b41e5-a34f-40f9-be62-ff2e91ecb7cf','2025-04-16',2030,0,0,1,1,0,0,0,0),
  ('62fe3593-5595-44c5-ade2-998aaa7293ea','2025-04-25',6375,1,1,1,1,0,1,1,0),
  ('3444655c-5811-46c1-aaa0-260ef01ceec8','2025-05-06',3045,0,1,1,1,0,0,0,0),
  ('f998d827-df37-4382-bdbf-b0db6a18835f','2025-05-07',2090,0,0,0,1,0,1,0,0),
  ('276905d1-21e9-49bf-b2c0-aaaddc877c5a','2025-05-08',3105,0,1,0,1,1,0,0,0),
  ('56ea85ab-b2a5-4268-87e6-16796e5b223f','2025-05-22',4345,1,0,0,1,0,1,1,0),
  ('7f2de9c8-c6b0-434c-9481-9c5f3d4e2cf7','2025-05-23',3045,0,1,1,1,0,0,0,0),
  ('3401a0c6-3e23-45ed-bb63-68b4dfd68e23','2025-06-06',5135,1,0,1,1,0,1,0,0),
  ('97e8513f-86e8-4042-abc9-19ee8960cac7','2025-06-20',8465,1,1,1,2,1,1,1,0),
  ('c406c346-800f-46a7-83ee-b0c6307ad733','2025-07-04',6375,1,1,1,1,0,1,1,0),
  ('294c6f1c-1cf3-43cf-8556-949365386ae6','2025-07-12',2090,0,0,0,1,1,0,0,0),
  ('d4f2f685-d746-45ce-87e5-14b702945e57','2025-07-18',4120,0,1,1,1,0,1,0,0),
  ('e8e0ace4-bf50-4986-a03e-10d7d38e34e6','2025-07-26',2255,0,1,0,1,0,0,1,0),
  ('e4b29cf7-3ce6-4657-90d3-0eab6a4ec9cf','2025-08-04',3045,1,0,0,1,0,0,0,0),
  ('e0284139-e45b-4216-b163-bbe1d4ae6ac9','2025-08-11',3350,0,0,1,1,0,1,1,20),
  ('47de81e6-660e-41a5-b822-95e36126439d','2025-08-18',4120,1,0,0,1,1,0,0,0),
  ('8f71fb05-7ddd-4425-a893-25bb368775ae','2025-08-23',4120,0,1,1,1,0,1,0,0),
  ('b9daf3a6-dbb9-44eb-a295-ea513e7db172','2025-08-29',4060,1,1,0,1,0,0,0,0),
  ('8213fb77-35ad-44f9-9c2b-28a2e44f3b21','2025-09-05',1240,0,0,0,1,0,0,1,0),
  ('ad519fd6-3ab3-4439-85e2-dee1a3b2c33b','2025-09-12',4120,0,1,1,1,0,1,0,0),
  ('780d37fc-c100-48df-abb2-eb0643797136','2025-09-19',2090,0,0,0,1,1,0,0,0),
  ('fadd5a4b-1a40-42df-a755-500eaa0763cd','2025-09-27',4285,1,0,1,1,0,0,1,0),
  ('5d642e31-afe1-45a2-8e74-885a67f9041b','2025-10-05',3105,1,0,0,0,0,1,0,0),
  ('ee7512e9-4b0e-4f51-91a2-f7963f5b6c3e','2025-10-13',4345,0,1,1,1,0,1,1,0),
  ('88d59e21-ca49-4ea8-83fa-82a04aa8ff33','2025-10-18',6150,1,1,1,1,1,0,0,0),
  ('9f9c7835-6dbb-4d24-a854-3c39b03b5582','2025-10-29',4120,1,0,0,1,0,1,0,0),
  ('fb670175-af2f-4f86-9a1e-6afbbe273630','2025-11-07',3330,0,1,0,1,0,1,1,0),
  ('fd1d61f2-a737-4bab-beba-de0f57fd0735','2025-11-14',5135,1,0,1,1,1,0,0,0),
  ('4478684f-1099-40c9-aa9f-a0a3c4d79e5e','2025-11-21',1015,0,0,0,1,0,0,0,0),
  ('9c2ac797-1cf4-4459-b87a-9330e12346e5','2025-11-29',4345,0,1,1,1,0,1,1,0),
  ('db5b1540-09d4-44f5-baa5-ddc6a71f0110','2025-12-05',1015,0,0,0,1,0,0,0,0),
  ('08903ee6-bbf4-4301-94dc-46d25a2a29bc','2025-12-19',5135,1,1,0,1,0,1,0,0),
  ('b9e67732-9007-40f9-8ca3-d9b0c9c2722a','2025-12-24',1015,0,0,0,1,0,0,0,0),
  ('95568583-5110-49f0-8239-9f7405b97922','2026-01-04',3105,0,1,1,0,1,0,0,0),
  ('ab46c0aa-6375-4373-b391-20f64c368a2d','2026-01-09',5360,1,0,1,1,0,1,1,0),
  ('241faa74-a7e4-47ea-977e-15accdf9cc8a','2026-01-13',1015,0,0,0,1,0,0,0,0),
  ('bafb1cca-2610-4d4f-a7b3-9b4ea5ef3575','2026-01-16',2090,0,1,0,0,0,1,0,0),
  ('845799be-f02e-44ee-b89b-655120adb99b','2026-01-23',4060,1,0,1,1,0,0,0,0),
  ('2eccf8ef-356e-42a9-85e5-06f5df541f6f','2026-01-30',4120,1,0,0,1,1,0,0,0),
  ('34a03b9e-7fce-4954-8358-b68931de3a9a','2026-02-09',6435,1,1,0,1,1,1,1,0),
  ('dfebd9b7-ceb4-4cef-9e7a-a144b6678e00','2026-02-16',12525,2,2,2,2,1,1,1,0),
  ('846bbf5c-60b7-4f9a-a4a0-5d8547dd6324','2026-03-06',4570,0,1,1,1,0,1,2,0),
  ('99031207-9e9a-4d22-9e90-d0bc87c24442','2026-03-12',4120,1,0,0,1,0,1,0,0),
  ('a4c61912-b5fe-4000-aa99-c07d2fe04243','2026-03-25',6150,1,1,1,1,0,1,0,0),
  ('66ff8186-04c9-45fd-9ff9-c7aedd20da5e','2026-03-27',2315,0,0,0,1,0,1,1,0),
  ('86a198a6-ff9c-44da-ae17-0c9ef7041da1','2026-03-30',7225,1,1,1,1,1,1,0,0),
  ('4e6d1cc3-d590-4146-96ff-d4973f4e3c9b','2026-04-18',3615,0,0,0,1,1,1,2,0),
  ('d6a40b70-467e-4d84-be83-3f9cbece56dc','2026-04-18',7225,1,1,1,1,1,1,0,0),
  ('32fc7af3-742a-43be-a97f-d3d0c815a0b0','2026-04-24',7225,1,1,1,1,1,1,0,0),
  ('a68fef1e-3b5d-4191-97e9-8f4a60b17295','2026-05-07',4120,0,1,1,1,0,1,0,0),
  ('21af08a8-aef0-4252-9057-71940434bb1e','2026-05-20',4345,1,0,0,1,0,1,1,0),
  ('58d342bb-2d2b-4062-9e07-1b61b14721b8','2026-05-31',2030,0,0,1,1,0,0,0,0),
  ('7d9de372-c0f9-4f29-b9d5-12344dedc34e','2026-06-06',7225,1,1,1,1,1,1,0,0),
  ('cc230bbf-a208-4808-9c52-37cf29ebe28a','2026-06-12',4120,1,0,0,1,0,1,0,0),
  ('c4be03ff-0fcc-48d6-80e1-5e31e7bd0efe','2026-06-24',5420,0,1,1,1,1,1,1,0),
  ('30412b0d-6297-4961-9eeb-bfaaf82d0667','2026-06-29',4345,1,0,0,1,0,1,1,0),
  ('08afb599-d134-4614-a53b-e1260de2d5ce','2026-07-01',3045,0,1,1,1,0,0,0,0),
  ('153f3971-f82a-4931-8161-0117e90e0618','2026-07-10',5195,1,0,0,1,1,1,0,0),
  ('4be300ba-ba98-4dc5-b88d-8d8856be4891','2026-07-16',4345,0,1,1,1,0,1,1,0),
  ('23d272b1-5070-442e-8848-8a2d943f5e65','2026-07-25',4405,0,1,0,1,1,1,1,0),
  ('2bfa3be9-25bd-48a9-a3df-144561e4b1a2','2026-07-31',3105,0,0,1,1,0,1,0,0),
  ('8d58a982-1c8a-4d2b-a467-3efc9d0c597c','2026-08-12',6210,1,1,0,1,1,1,0,0),
  ('b9138774-936d-45ac-a65c-e02166ed705e','2026-08-18',5135,1,0,1,1,0,1,0,0),
  ('a8f914c2-3bfa-4b75-b756-4925b1371e6f','2026-08-24',4180,0,1,0,1,1,1,0,0),
  ('0b095aa0-bee9-47b8-bc2e-7e897b1ee541','2026-08-31',5585,1,0,1,1,0,1,2,0),
  ('3815e29a-873e-4708-a0f2-a9054fd9e250','2026-09-04',11345,2,1,1,2,1,2,0,0),
  ('ec2baa1e-512c-461a-8b71-e06b50e284b7','2026-09-18',7225,1,1,1,1,1,1,0,0),
  ('89955075-2953-4a8f-8218-fc0d7cc5c29e','2026-09-30',5420,0,1,1,1,1,1,1,0),
  ('26f07373-c18c-412e-bded-ee06c603b326','2026-10-04',5420,1,0,0,1,1,1,1,0),
  ('8b2a2b9a-cd94-40f8-b63d-bfe1eddbe559','2026-10-14',4570,0,1,1,1,0,1,2,0),
  ('26e57624-a0d4-4f78-add6-51bbe700d499','2026-10-14',6375,1,1,1,1,0,1,1,0),
  ('03e73212-a417-4c2c-b9aa-d052d9cfdc89','2026-10-31',3105,0,1,0,1,0,1,0,0),
  ('edd625c4-8f6c-4c0a-87b8-137d5aabdb81','2026-11-13',7225,1,1,1,1,1,1,0,0),
  ('fcd4501a-01e2-4e70-b7d0-eae6275e9e0e','2026-11-20',7225,1,1,1,1,1,1,0,0),
  ('0749a554-ce63-45a2-aefb-238000170160','2026-11-28',5135,1,0,1,1,0,1,0,0);

do $$
declare
  v_store uuid := '22222222-2222-2222-2222-222222222222';   -- MAYU 高雄自由店
  v_org   uuid := (select org_id from stores where id = v_store);
  v_code  text := (select code from stores where id = v_store);
  v_sup   uuid := (select id from inv_suppliers where name = '太古可口可樂');
  v_owner uuid := (select id from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1);
  v_n int; v_sum bigint; n record; x record;
  v_id uuid; v_no text; v_line int; v_goods bigint; v_cum bigint; v_share bigint; v_entry uuid;
begin
  if v_sup is null then raise exception '找不到太古可口可樂'; end if;
  create temp table _it on commit drop as
    select v.o, v.k, v.p, i.id, i.name
      from (values (1, 'coke', 2030, '可口可樂汽水糖漿袋20L'), (2, 'zero', 1015, '可口可樂ZERO汽水糖漿袋10L'), (3, 'sprite', 1015, '雪碧汽水糖漿袋10L'),
                   (4, 'tea', 1015, '飛想茶檸檬紅茶糖漿袋10L'), (5, 'orange', 1075, '美粒果清果汁柳橙糖漿袋10L'), (6, 'apple', 1075, '美粒果清果汁蘋果糖漿袋10L'),
                   (7, 'co2', 225, '二氧化碳7.5公斤桶裝')) v(o, k, p, nm)
      join inv_items i on i.org_id = v_org and i.name = v.nm;
  if (select count(*) from _it) <> 7 then raise exception '可樂機的 7 個品項只找到 % 個', (select count(*) from _it); end if;

  -- 舊的費用：要剛好 109 筆、483,995，而且每一筆的日期與金額都跟下面的表一樣，才換掉
  update fin_entries e set deleted_at = now(), updated_at = now(), updated_by_staff_id = v_owner
    from _ck c where e.id = c.id and e.store_id = v_store and e.kind = 'expense' and e.source = 'import' and e.deleted_at is null
                 and e.receipt_id is null and e.note = '可樂機原料' and e.entry_date = c.d and e.amount = c.t;
  get diagnostics v_n = row_count;
  select sum(t) into v_sum from _ck;
  if v_n <> 109 or v_sum <> 483995 then raise exception '舊的費用對不上：% 筆 %（應該是 109 筆 483995）', v_n, v_sum; end if;
  if exists (select 1 from fin_entries where store_id = v_store and source = 'import' and deleted_at is null and note = '可樂機原料') then
    raise exception '還有沒換到的舊費用';
  end if;

  for n in select * from _ck order by d, t loop
    select 'PR-' || v_code || '-' || to_char(n.d, 'YYMMDD') || '-' || lpad((count(*) + 1)::text, 4, '0') into v_no
      from inv_receipts where doc_no like 'PR-' || v_code || '-' || to_char(n.d, 'YYMMDD') || '-%';
    insert into inv_receipts (org_id, store_id, doc_no, supplier_id, received_on, note, total, other, tax_mode, tax, is_history, created_by_staff_id)
    values (v_org, v_store, v_no, v_sup, n.d,
            case when n.o = 0 then '口味是推估的' else '口味是推估的；金額跟單價差 ' || n.o || ' 元，記在其他' end,
            n.t, n.o, 'incl', round(n.t * 5 / 105.0), true, v_owner)
    returning id into v_id;
    v_line := 0; v_cum := 0; v_goods := n.t - n.o;
    for x in
      select i.*, q.q from _it i
        join (values ('coke', n.coke), ('zero', n.zero), ('sprite', n.sprite), ('tea', n.tea), ('orange', n.orange), ('apple', n.apple), ('co2', n.co2)) q(k, q) on q.k = i.k
       where q.q > 0 order by i.o
    loop
      v_line := v_line + 1;
      v_share := round(n.o * (v_cum + x.q * x.p)::numeric / v_goods) - round(n.o * v_cum::numeric / v_goods);
      v_cum := v_cum + x.q * x.p;
      insert into inv_receipt_lines (org_id, receipt_id, line_no, kind, item_id, qty, amount, category_code, other)
      values (v_org, v_id, v_line, 'item', x.id, x.q, x.q * x.p, 'cogs_drink', v_share);
    end loop;
    if v_cum <> v_goods then raise exception '% 明細 % 跟合計 % 對不上', n.d, v_cum, v_goods; end if;
    insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note, source, receipt_id, created_by_staff_id, updated_by_staff_id)
    select v_org, v_store, n.d, 'expense', 'cogs_drink', n.t, left('太古可口可樂：' || string_agg(i.name, '、' order by l.line_no), 200), 'receipt', v_id, v_owner, v_owner
      from inv_receipt_lines l join inv_items i on i.id = l.item_id where l.receipt_id = v_id
    returning id into v_entry;
    update inv_receipt_lines set fin_entry_id = v_entry where receipt_id = v_id;
  end loop;
end $$;

with r as (select * from inv_receipts where supplier_id = (select id from inv_suppliers where name = '太古可口可樂') and is_history and status = 'posted'),
     l as (select l.*, i.name from inv_receipt_lines l join inv_items i on i.id = l.item_id where l.receipt_id in (select id from r)),
     e as (select * from fin_entries where receipt_id in (select id from r) and deleted_at is null),
     q as (select name, sum(qty) s from l group by 1)
select * from (values
  (1, '張數、行數、金額', (select count(*) || ' 張 ' || (select count(*) from l) || ' 行 ' || sum(total) from r), (select count(*) = 109 and sum(total) = 483995 from r) and (select count(*) = 428 from l)),
  (2, '各買幾袋', (select string_agg(name || ' ' || trim_scale(s), '、' order by s desc) from q),
      (select count(*) = 7 from q) and (select s = 109 from q where name like '%檸檬紅茶%') and (select s = 74 from q where name like '%蘋果%') and (select s = 46 from q where name like '二氧化碳%')),
  (3, '明細加起來＝單子金額＝每月費用，日期也一樣', (select count(*) || ' 張不一樣' from r where total <> (select sum(amount + other) from l where l.receipt_id = r.id) or not exists (select 1 from e where e.receipt_id = r.id and e.amount = r.total and e.entry_date = r.received_on)),
      (select count(*) = 109 from e) and not exists (select 1 from r where total <> (select sum(amount + other) from l where l.receipt_id = r.id) or not exists (select 1 from e where e.receipt_id = r.id and e.amount = r.total and e.entry_date = r.received_on))),
  (4, '舊的「可樂機原料」都換掉了', (select count(*) || ' 筆還在' from fin_entries where note = '可樂機原料' and source = 'import' and deleted_at is null), not exists (select 1 from fin_entries where note = '可樂機原料' and source = 'import' and deleted_at is null)),
  (5, '庫存沒被動到、沒有混進應付', (select count(*) || ' 筆異動' from inv_moves where ref_id in (select id from r)), not exists (select 1 from inv_moves where ref_id in (select id from r)) and not exists (select 1 from r where pay_later)),
  (6, '2026/11/20 那張長這樣', (select string_agg(name || '×' || trim_scale(qty), '、' order by line_no) from l where receipt_id = (select id from r where received_on = '2026-11-20')), (select count(*) = 6 from l where receipt_id = (select id from r where received_on = '2026-11-20')))
) v(序, 檢查, 實際, 通過);
