/* ============================================================
   還原歷史進貨：雞蛋、青江菜 104 筆（2024/11/10～2026/12/01，自由店），並刪掉一張重複開的
   2026-12-22 使用者：雞蛋一盒 50～60、青江菜一把 15～25；通常蛋 1～2 盒、菜 1～3 把

   · 帳上只有總金額 ⇒ 盒數、把數照金額推估（單子備註有寫）。基準是 12/16、12/22 真的進貨單：蛋 2 盒 120＋菜 2 把 40＝160
       45～50 只有菜：2 把　　　　60～84：蛋 1＋菜 1　　　　93～100：蛋 1＋菜 2　　　　114～126：蛋 2＋菜 1
       130～170：蛋 2＋菜 2（50 筆，最多）　186：蛋 2＋菜 3　198～226：蛋 3＋菜 2　244：蛋 3＋菜 3
       只有蛋：55 記 1 盒，100～116 記 2 盒
     菜先算一把 20，剩下的是蛋，超出 50～60 的零頭放回菜。
   · 2025/10/01 帳上只寫「青江菜 140」，菜一次最多 3 把，140 剛好是平常蛋加菜的金額 ⇒ 拆成蛋 2 盒 100＋菜 2 把 40
   · 7 筆只有蛋、80～90 元的：使用者說是全聯買的 ⇒ 供應商全聯，記 1 盒（595）
   · 🔴 2025/01/15「雞蛋、青江菜 700」是打錯的，使用者說改 140 ⇒ 記 140，那個月的費用少 560
   · 🔴 12/16 尚青重複開的 PR-S01-261216-0003（160）整張刪掉，留 0002 ⇒ 2026/12 的費用少 160
   · 合計：尚青 97 張 12,662、全聯 7 張 595；蛋 184 盒 10,202、菜 152 把 3,055
   · 一筆費用變一張進貨單，日期、金額不變；免稅、當場付清；尚青沒有發票，全聯有
   · is_history，不動庫存、不進應付；舊的 104 筆費用標刪除、換成進貨單記的 ⇒ 除了上面兩個 🔴，每月損益不變
   🔴 舊費用的筆數、日期、金額或名稱對不上 ⇒ 整份中止，什麼都不會改。重跑也會中止。
   ============================================================ */
create temp table _xg (id uuid, d date, t bigint, nt text, eq int, ea bigint, vq int, va bigint, s text);
insert into _xg values
('fa77097f-0199-4400-97a7-19fcacea4c7f','2024-11-10',87,'雞蛋',1,87,0,0,'全聯'),('f28dc10b-a187-4aa0-98ed-48ee8f53d57f','2024-11-14',45,'青江菜',0,0,2,45,'尚青'),
('2e82c1e1-373f-4909-84fb-7d5ad130324d','2024-11-15',90,'雞蛋',1,90,0,0,'全聯'),('eed9d574-d984-45d3-bb70-a7a705e58deb','2024-11-29',115,'雞蛋、青江菜',2,100,1,15,'尚青'),
('5854a633-0590-4772-84a0-e9bf44cc6b4e','2024-12-16',134,'雞蛋、青江菜',2,100,2,34,'尚青'),('d01b4d90-5923-4f2b-af4a-5338322e5f9c','2024-12-17',140,'雞蛋、青江菜',2,100,2,40,'尚青'),
('13a1bae0-6833-4c62-828a-24aef4cea9b6','2024-12-28',84,'雞蛋',1,84,0,0,'全聯'),('61b36a85-397d-44be-8210-24296bc1e236','2025-01-15',700,'雞蛋、青江菜',2,100,2,40,'尚青'),
('cb849c52-359c-40cd-96ec-789a0005717e','2025-01-25',120,'雞蛋、青江菜',2,100,1,20,'尚青'),('99670624-bfe1-4e15-b1f5-538bafffd226','2025-02-03',80,'雞蛋',1,80,0,0,'全聯'),
('96bc117f-076b-4fda-9b2d-7d3c24bea702','2025-02-04',60,'雞蛋、青江菜',1,45,1,15,'尚青'),('7d080030-af03-492f-95c1-660efb5262a3','2025-02-10',50,'青江菜',0,0,2,50,'尚青'),
('79d6abca-7c21-4858-839b-21f4984ac280','2025-02-11',100,'雞蛋、青江菜',1,60,2,40,'尚青'),('2d8df3ad-877c-40b3-8615-034a025d7252','2025-02-20',120,'雞蛋、青江菜',2,100,1,20,'尚青'),
('fb2fabcd-c34d-4c39-8f94-c89d5ac6f822','2025-03-09',140,'雞蛋、青江菜',2,100,2,40,'尚青'),('6c0539db-d599-4c81-b792-255d6a28340a','2025-03-17',116,'雞蛋、青江菜',2,100,1,16,'尚青'),
('4331683f-7c8b-4336-ba0b-f2d48fd576bd','2025-04-01',140,'雞蛋、青江菜',2,100,2,40,'尚青'),('1e8259c1-d0ad-40dc-9ee1-2a07d37976e0','2025-04-09',70,'雞蛋、青江菜',1,50,1,20,'尚青'),
('9a79b1e7-ddf0-436b-9246-768ae69bea8c','2025-04-22',114,'雞蛋、青江菜',2,100,1,14,'尚青'),('08ff06cb-a359-4043-83c7-aeee61dda4cb','2025-05-12',82,'雞蛋、青江菜',1,60,1,22,'尚青'),
('c4911da4-d1fa-4368-9ff6-c60dcc12e6ae','2025-05-16',84,'雞蛋、青江菜',1,60,1,24,'尚青'),('b3f08f1f-4fed-4719-9ebb-95f3d2736b34','2025-05-21',84,'雞蛋、青江菜',1,60,1,24,'尚青'),
('484b5aa8-f57b-4c06-9754-b3b37966db6b','2025-05-26',45,'青江菜',0,0,2,45,'尚青'),('cf188eb7-a6ac-4187-9679-7090fe837986','2025-06-01',84,'雞蛋',1,84,0,0,'全聯'),
('b4128ef6-fc09-4f03-b658-5589dd568216','2025-06-09',114,'雞蛋',2,114,0,0,'尚青'),('7c22b4a4-bde1-45e2-a416-c54d6869122c','2025-06-17',64,'雞蛋、青江菜',1,49,1,15,'尚青'),
('f2f6bd29-6521-4e4c-8852-61861e11f0a8','2025-06-20',126,'雞蛋、青江菜',2,106,1,20,'尚青'),('844f41f1-a80a-40c3-9577-0aa874e12699','2025-07-03',100,'雞蛋、青江菜',1,60,2,40,'尚青'),
('756061ec-a947-4b1a-af1f-e0172396ecf9','2025-07-08',126,'雞蛋、青江菜',2,106,1,20,'尚青'),('722ad699-bf04-44fb-a94f-7c85f8f7d291','2025-07-15',126,'雞蛋、青江菜',2,106,1,20,'尚青'),
('6050b2d2-bffb-4f77-ad8c-ceed3be24761','2025-07-28',198,'雞蛋、青江菜',3,158,2,40,'尚青'),('ea7e9ea0-7a62-4259-b9ab-9448539abb31','2025-08-01',226,'雞蛋、青江菜',3,180,2,46,'尚青'),
('7ac93a59-bf63-4008-ab85-a093c506b2b2','2025-08-08',159,'雞蛋、青江菜',2,119,2,40,'尚青'),('52731fe5-1fd9-4c7c-9d5e-b488431aa7e2','2025-08-11',169,'雞蛋、青江菜',2,120,2,49,'尚青'),
('de44c7bf-c5a2-4361-9978-d456870ec8e5','2025-08-18',154,'雞蛋、青江菜',2,114,2,40,'尚青'),('72641000-300d-4f67-9be6-4fe990baa5a5','2025-08-22',133,'雞蛋、青江菜',2,100,2,33,'尚青'),
('b9d2a104-d11b-46fe-a4dd-00056bba22a1','2025-08-25',160,'雞蛋、青江菜',2,120,2,40,'尚青'),('0498b685-0a58-4977-b911-b782d78c05e8','2025-09-03',152,'雞蛋、青江菜',2,112,2,40,'尚青'),
('335dd238-b827-46be-aad1-9f16f4a1df86','2025-09-12',100,'雞蛋',2,100,0,0,'尚青'),('7ad4a3c4-305c-42cd-95ce-1da40a204ba3','2025-09-17',115,'雞蛋、青江菜',2,100,1,15,'尚青'),
('a89cf878-ab4a-469e-b042-3ea0b7bbfb5c','2025-09-26',116,'雞蛋、青江菜',2,100,1,16,'尚青'),('d88308d8-6007-4cad-bb0f-8eabbc91a016','2025-10-01',140,'青江菜',2,100,2,40,'尚青'),
('8af95bca-0559-49f5-9300-b72e543bd689','2025-10-10',145,'雞蛋、青江菜',2,105,2,40,'尚青'),('59c419ac-74bc-4bb9-9cef-2869ac5bef26','2025-10-20',136,'雞蛋、青江菜',2,100,2,36,'尚青'),
('3fe3849e-20dd-48df-a4d9-9d61af59058f','2025-10-27',150,'雞蛋、青江菜',2,110,2,40,'尚青'),('92e10e38-47b8-4830-afd0-fc08316ced1d','2025-11-07',82,'雞蛋',1,82,0,0,'全聯'),
('e0772cb5-2378-4381-8505-cf69661c1b83','2025-11-07',154,'雞蛋、青江菜',2,114,2,40,'尚青'),('3da3f3d1-6d7c-4576-87fc-1debbaa2a9b1','2025-11-12',104,'雞蛋',2,104,0,0,'尚青'),
('20ebb00c-1ec0-4df0-a148-fb3ae9985d83','2025-11-14',154,'雞蛋、青江菜',2,114,2,40,'尚青'),('143809fe-35b7-477a-bc88-b73cc2b6daf4','2025-11-26',160,'雞蛋、青江菜',2,120,2,40,'尚青'),
('017fa8a2-ff97-4d55-ae95-434065f82454','2025-12-08',160,'雞蛋、青江菜',2,120,2,40,'尚青'),('10df6c46-8731-4d17-8f95-b2151daeec01','2025-12-19',50,'青江菜',0,0,2,50,'尚青'),
('7c2e74f5-7897-469d-a5d6-b02e7487eddb','2025-12-24',110,'雞蛋',2,110,0,0,'尚青'),('46e7798d-7017-4538-88c4-694c76ebe6af','2025-12-31',134,'雞蛋、青江菜',2,100,2,34,'尚青'),
('adf1d904-d5e7-4a8f-b079-443ab926cef6','2026-01-13',145,'雞蛋、青江菜',2,105,2,40,'尚青'),('977534be-fdf3-49b6-b613-c768495652e0','2026-01-20',148,'雞蛋、青江菜',2,108,2,40,'尚青'),
('1fc26adf-3a05-4298-a9d4-cee2f8a34961','2026-01-27',164,'雞蛋、青江菜',2,120,2,44,'尚青'),('095751d9-0698-4533-9e81-e633382db3be','2026-02-06',164,'雞蛋、青江菜',2,120,2,44,'尚青'),
('801c7a51-7a83-4dfd-b72e-de1fbfdb1059','2026-02-16',114,'雞蛋、青江菜',2,100,1,14,'尚青'),('f22ab29a-bf6f-4f59-88f8-0977ba171530','2026-02-22',216,'雞蛋、青江菜',3,176,2,40,'尚青'),
('c263b36d-8494-45b0-8c6e-ae4c6c570a19','2026-03-12',140,'雞蛋、青江菜',2,100,2,40,'尚青'),('fc5e5e52-091b-4c65-bd76-92051cd0c25b','2026-03-16',140,'雞蛋、青江菜',2,100,2,40,'尚青'),
('6536a55d-4768-416d-8336-0dc3dc3d56d0','2026-03-27',121,'雞蛋、青江菜',2,101,1,20,'尚青'),('5276c826-21e5-4c75-a4d9-6df122fd005f','2026-03-30',144,'雞蛋、青江菜',2,104,2,40,'尚青'),
('3e453df1-8cb0-4b14-b6ee-628f2c160d2e','2026-04-03',114,'雞蛋、青江菜',2,100,1,14,'尚青'),('d2d7b37c-8883-4019-9bf6-bdbe4ccb17e5','2026-04-11',140,'雞蛋、青江菜',2,100,2,40,'尚青'),
('7648cfcb-a95b-42fe-9d04-5fbf92f492df','2026-04-13',148,'雞蛋、青江菜',2,108,2,40,'尚青'),('7c0e74e1-1b93-4bd8-9f19-1a8e3a792957','2026-04-20',148,'雞蛋、青江菜',2,108,2,40,'尚青'),
('64622a8c-0f72-4ea8-99ef-497c26d8e6d4','2026-04-27',104,'雞蛋',2,104,0,0,'尚青'),('bae6f9d4-4402-49b6-bbe6-0372490ebe15','2026-05-07',146,'雞蛋、青江菜',2,106,2,40,'尚青'),
('d35a3dba-e377-498c-8f35-bd2629725e02','2026-05-07',98,'雞蛋、青江菜',1,58,2,40,'尚青'),('791eba21-5160-4126-a381-ea8900954baf','2026-05-13',126,'雞蛋、青江菜',2,106,1,20,'尚青'),
('719e34c5-8360-4f27-aa6a-9d0cdef17904','2026-05-20',106,'雞蛋',2,106,0,0,'尚青'),('e2851818-99eb-4293-a489-3f167e6c6100','2026-05-20',130,'雞蛋、青江菜',2,100,2,30,'尚青'),
('88ae93fd-a61a-495e-8a33-3a6116a271da','2026-05-27',140,'雞蛋、青江菜',2,100,2,40,'尚青'),('e2f41c58-effc-42b3-916d-6721b02a814e','2026-05-31',100,'雞蛋',2,100,0,0,'尚青'),
('a3e1370f-dbda-4dc2-9f10-3dc37e1fa0f5','2026-06-06',50,'青江菜',0,0,2,50,'尚青'),('53023b55-ef5c-4e17-9082-7aac5c7c34a2','2026-06-12',150,'雞蛋、青江菜',2,110,2,40,'尚青'),
('99dc4ad4-2e1b-4afb-a0fa-18041c74f5c1','2026-06-17',100,'雞蛋',2,100,0,0,'尚青'),('adbb0c04-8fa6-445a-ad92-b72ef6f2e059','2026-06-24',93,'雞蛋、青江菜',1,53,2,40,'尚青'),
('9051cc4c-1bfb-4b11-b3cd-56e1e5fd3422','2026-06-30',135,'雞蛋、青江菜',2,100,2,35,'尚青'),('a0e27215-f14a-4150-a683-3049e4e8e262','2026-07-01',135,'雞蛋、青江菜',2,100,2,35,'尚青'),
('56bc70c0-b028-460d-ac6c-2ab5bdeac45c','2026-07-10',170,'雞蛋、青江菜',2,120,2,50,'尚青'),('ab6fc068-6fab-45d1-982e-2f4c67d14cad','2026-07-16',140,'雞蛋、青江菜',2,100,2,40,'尚青'),
('af0e48a9-0f3a-4ca9-8d39-db1da86db34f','2026-07-18',145,'雞蛋、青江菜',2,105,2,40,'尚青'),('98a70993-69ac-450b-9dfa-d81899c08ce1','2026-07-25',106,'雞蛋',2,106,0,0,'尚青'),
('83baf04a-8a9f-4c83-b459-ad7781ac6eda','2026-07-31',55,'雞蛋',1,55,0,0,'尚青'),('a46f6e7f-06b6-4a16-8202-cae47f47cb41','2026-08-04',160,'雞蛋、青江菜',2,120,2,40,'尚青'),
('ad7de0f0-c139-4265-b7bd-71e098812230','2026-08-04',88,'雞蛋',1,88,0,0,'全聯'),('031b73b0-3f93-4f98-aa92-33ace01436c3','2026-08-18',156,'雞蛋、青江菜',2,116,2,40,'尚青'),
('922f028e-d468-40db-acd5-e96315a7858e','2026-08-24',116,'雞蛋',2,116,0,0,'尚青'),('2849e749-7cb5-42ed-b2c6-0daaa0d8d2b0','2026-08-26',156,'雞蛋、青江菜',2,116,2,40,'尚青'),
('f3bfd86b-855a-48dd-b0c7-333dcad82262','2026-08-31',244,'雞蛋、青江菜',3,180,3,64,'尚青'),('40c52910-09ef-49fb-9416-ffd700ad7dd0','2026-09-04',161,'雞蛋、青江菜',2,120,2,41,'尚青'),
('e1765498-5568-4b8e-a37c-2e17fc3d6318','2026-09-04',166,'雞蛋、青江菜',2,120,2,46,'尚青'),('3088db4d-8cbc-4386-b27e-6ddde564c34a','2026-09-27',158,'雞蛋、青江菜',2,118,2,40,'尚青'),
('9c370f24-fa4d-4193-9db7-d745286e7f12','2026-09-30',108,'雞蛋',2,108,0,0,'尚青'),('1d5b8e38-7bed-40a1-8f5a-b50ceec4059b','2026-10-14',138,'雞蛋、青江菜',2,100,2,38,'尚青'),
('bb127a81-cd2b-4742-9f4b-1b3c9dab89da','2026-10-26',158,'雞蛋、青江菜',2,118,2,40,'尚青'),('7777c2a6-b96c-4b79-899c-94e5d6e87fdd','2026-11-06',160,'雞蛋、青江菜',2,120,2,40,'尚青'),
('f7f574ec-250e-4b96-8c19-8f89fe47fdd8','2026-11-11',160,'雞蛋、青江菜',2,120,2,40,'尚青'),('48506677-34af-4a78-b912-33d41484aa7e','2026-11-20',160,'雞蛋、青江菜',2,120,2,40,'尚青'),
('6cd9e44d-7b42-4191-bf69-119ff9d818f7','2026-11-26',186,'雞蛋、青江菜',2,120,3,66,'尚青'),('505d088f-d855-4963-a28c-37fdf983e5c5','2026-12-01',166,'雞蛋、青江菜',2,120,2,46,'尚青');

do $$
declare
  v_store uuid := '22222222-2222-2222-2222-222222222222';   -- MAYU 高雄自由店
  v_org   uuid := (select org_id from stores where id = v_store);
  v_code  text := (select code from stores where id = v_store);
  v_sup   uuid := (select id from inv_suppliers where org_id = v_org and name = '尚青');
  v_px    uuid := (select id from inv_suppliers where org_id = v_org and name = '全聯');
  v_dup   uuid := (select id from inv_receipts where store_id = v_store and doc_no = 'PR-S01-261216-0003');
  v_egg   uuid := (select id from inv_items where org_id = v_org and name = '雞蛋' and cost_category = 'cogs_food' and not is_stock);
  v_veg   uuid := (select id from inv_items where org_id = v_org and name = '青江菜' and cost_category = 'cogs_food' and not is_stock);
  v_owner uuid := (select id from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1);
  v_n int; v_sum bigint; n record; v_id uuid; v_no text; v_entry uuid;
begin
  if v_sup is null or v_px is null or v_egg is null or v_veg is null then raise exception '找不到供應商「尚青」「全聯」或品項「雞蛋」「青江菜」'; end if;
  if (select count(*) from _xg where ea + va <> t) <> 1 or not exists (select 1 from _xg where t = 700 and d = '2025-01-15' and ea + va = 140) then
    raise exception '拆開的金額加起來跟原本不一樣'; end if;

  -- 刪掉重複開的那一張：要跟 0002 同一天、同一家、同金額，而且沒退貨、沒進帳單、沒動過庫存才刪
  if not exists (select 1 from inv_receipts a join inv_receipts b on b.store_id = a.store_id and b.doc_no = 'PR-S01-261216-0002'
                    and b.supplier_id = a.supplier_id and b.received_on = a.received_on and b.total = a.total and b.status = 'posted'
                  where a.id = v_dup and a.status = 'posted' and a.supplier_id = v_sup and a.total = 160 and a.bill_id is null and a.po_id is null)
     or exists (select 1 from inv_returns where receipt_id = v_dup) or exists (select 1 from inv_moves where ref_id = v_dup) then
    raise exception '重複的那張 PR-S01-261216-0003 跟預期不一樣，先停下來'; end if;
  delete from inv_receipt_lines where receipt_id = v_dup;
  delete from fin_entries where receipt_id = v_dup;
  delete from inv_receipts where id = v_dup;

  update fin_entries e set deleted_at = now(), updated_at = now(), updated_by_staff_id = v_owner
    from _xg q where e.id = q.id and e.store_id = v_store and e.kind = 'expense' and e.source = 'import' and e.deleted_at is null
                 and e.receipt_id is null and e.category_code = 'cogs_food' and e.entry_date = q.d and e.amount = q.t and e.note = q.nt;
  get diagnostics v_n = row_count;
  select sum(t) into v_sum from _xg;
  if v_n <> 104 or v_sum <> 13817 then raise exception '舊的費用對不上：% 筆 %（應該是 104 筆 13817）', v_n, v_sum; end if;

  for n in select * from _xg order by d, id loop
    select 'PR-' || v_code || '-' || to_char(n.d, 'YYMMDD') || '-' || lpad((count(*) + 1)::text, 4, '0') into v_no
      from inv_receipts where doc_no like 'PR-' || v_code || '-' || to_char(n.d, 'YYMMDD') || '-%';
    insert into inv_receipts (org_id, store_id, doc_no, supplier_id, received_on, note, total, other, tax_mode, tax, is_history, created_by_staff_id)
    values (v_org, v_store, v_no, case n.s when '全聯' then v_px else v_sup end, n.d,
            '從帳還原；蛋菜的數量照金額推估' || case when n.t <> n.ea + n.va then '；帳上打成 ' || n.t || '，實際 ' || (n.ea + n.va) else '' end, n.ea + n.va, 0, 'exempt', 0, true, v_owner)
    returning id into v_id;
    insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note, source, receipt_id, voucher, created_by_staff_id, updated_by_staff_id)
    values (v_org, v_store, n.d, 'expense', 'cogs_food', n.ea + n.va,
            n.s || '：' || concat_ws('、', case when n.eq > 0 then '雞蛋 ' || n.eq || ' 盒' end, case when n.vq > 0 then '青江菜 ' || n.vq || ' 把' end),
            'receipt', v_id, case n.s when '全聯' then 'invoice' else 'none' end, v_owner, v_owner)
    returning id into v_entry;
    if n.eq > 0 then
      insert into inv_receipt_lines (org_id, receipt_id, line_no, kind, item_id, qty, amount, category_code, note, other, fin_entry_id)
      values (v_org, v_id, 1, 'expense', v_egg, n.eq, n.ea, 'cogs_food', '雞蛋', 0, v_entry);
    end if;
    if n.vq > 0 then
      insert into inv_receipt_lines (org_id, receipt_id, line_no, kind, item_id, qty, amount, category_code, note, other, fin_entry_id)
      values (v_org, v_id, case when n.eq > 0 then 2 else 1 end, 'expense', v_veg, n.vq, n.va, 'cogs_food', '青江菜', 0, v_entry);
    end if;
  end loop;
end $$;

-- 驗證（單一 SELECT）
with r as (select * from inv_receipts where is_history and status = 'posted' and note like '從帳還原；蛋菜的數量照金額推估%'),
     l as (select l.*, i.name nm from inv_receipt_lines l join inv_items i on i.id = l.item_id where l.receipt_id in (select id from r)),
     e as (select * from fin_entries where receipt_id in (select id from r) and deleted_at is null)
select * from (values
  (1, '進貨單張數、金額（尚青 97 張 12662、全聯 7 張 595）', (select string_agg(z.name || ' ' || n || ' 張 ' || t, '、' order by n desc) from (select s.name, count(*) n, sum(r.total) t from r join inv_suppliers s on s.id = r.supplier_id group by s.name) z),
      (select count(*) = 97 and sum(total) = 12662 from r where supplier_id = (select id from inv_suppliers where name = '尚青'))
      and (select count(*) = 7 and sum(total) = 595 from r where supplier_id = (select id from inv_suppliers where name = '全聯'))
      and (select count(*) = 1 from r where received_on = '2025-01-15' and total = 140)),
  (2, '雞蛋與青江菜各多少', (select string_agg(nm || ' ' || q || ' ' || s, '、' order by nm) from (select nm, trim_scale(sum(qty)) q, sum(amount) s from l group by nm) z),
      (select sum(qty) = 184 and sum(amount) = 10202 from l where nm = '雞蛋') and (select sum(qty) = 152 and sum(amount) = 3055 from l where nm = '青江菜') and (select count(*) = 184 from l)),
  (3, '每一張：明細＝單子＝每月費用，日期也一樣',
      (select count(*) || ' 張不一樣' from r where total <> (select sum(amount) from l where l.receipt_id = r.id)
                                              or total <> (select coalesce(sum(amount), 0) from e where e.receipt_id = r.id and e.entry_date = r.received_on)),
      not exists (select 1 from r where total <> (select sum(amount) from l where l.receipt_id = r.id)
                                     or total <> (select coalesce(sum(amount), 0) from e where e.receipt_id = r.id and e.entry_date = r.received_on))),
  (4, '舊的 104 筆都換掉了、沒有蛋和菜還沒補',
      (select count(*) || ' 筆還沒補' from fin_entries where kind = 'expense' and category_code = 'cogs_food' and deleted_at is null and receipt_id is null and note in ('雞蛋、青江菜', '雞蛋', '青江菜')),
      not exists (select 1 from fin_entries where id in (select id from _xg) and deleted_at is null)
      and (select count(*) = 0 from fin_entries where kind = 'expense' and category_code = 'cogs_food' and deleted_at is null and receipt_id is null and note in ('雞蛋、青江菜', '雞蛋', '青江菜'))),
  (5, '庫存與應付沒動', (select count(*) || ' 筆庫存異動' from inv_moves where ref_id in (select id from r)),
      not exists (select 1 from inv_moves where ref_id in (select id from r)) and not exists (select 1 from r where pay_later)),
  (6, '12/16 尚青只剩一張', (select string_agg(doc_no, '、') from inv_receipts where doc_no like 'PR-S01-261216-%' and supplier_id = (select id from inv_suppliers where name = '尚青')),
      (select count(*) = 1 from inv_receipts where doc_no like 'PR-S01-261216-%' and supplier_id = (select id from inv_suppliers where name = '尚青') and doc_no = 'PR-S01-261216-0002')
      and not exists (select 1 from fin_entries where id = '1d6fd35b-9840-46df-b240-b49cd8576372'))
) v(序, 檢查, 實際, 通過);
