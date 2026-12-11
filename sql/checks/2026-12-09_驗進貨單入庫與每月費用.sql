-- ============================================================
-- 2026-12-09 行為測試：進貨單入庫 → 庫存、平均成本、每月費用；作廢 → 扣回、費用刪掉；每月費用那幾筆鎖住
-- 在 Dashboard 跑（要切身分）；整段最後 raise migi_rollback，一筆都不留
-- 先跑 sql/pending/2026-12-09_進銷存_品項供應商進貨單採購單.sql
-- ⑬～⑲ 是採購單與店長（同日使用者：「店長會叫貨」）
-- ============================================================
do $$
declare
  v_org   uuid := (select id from orgs order by created_at limit 1);
  v_s01   uuid := '22222222-2222-2222-2222-222222222222';
  v_mem   uuid;
  v_line  text := 'Utestinv' || replace(gen_random_uuid()::text, '-', '');
  v_item  uuid;
  v_sup   uuid;
  v_rc    uuid;
  v_rc2   uuid;
  v_e     uuid;
  r       jsonb;
  v_msg   text := '';
  v_q     numeric;
  v_c     numeric;
  v_n     int;
  v_mem2  uuid;
  v_line2 text := 'Utestinvmgr' || replace(gen_random_uuid()::text, '-', '');
  v_po    uuid;
  v_pl    uuid;
  v_rc3   uuid;
begin
  -- 造一位測試總部（同 sql/checks/2026-12-09_驗掃財產標籤.sql 的做法）
  insert into members (org_id, display_name, line_user_id, is_test) values (v_org, '進貨測試總部', v_line, true) returning id into v_mem;
  insert into staff (org_id, name, role, store_id, member_id) values (v_org, '進貨測試總部', 'hq', null, v_mem);
  -- 自由店店長（⑬ 之後用）：切成 authenticated 之後就沒有權限寫會員表，所以先造好
  insert into members (org_id, display_name, line_user_id, is_test) values (v_org, '進貨測試主管', v_line2, true) returning id into v_mem2;   -- 暱稱不可以含「店長」（members_display_name_chk 防冒充）
  insert into staff (org_id, name, role, store_id, member_id) values (v_org, '進貨測試店長', 'manager', v_s01, v_mem2);
  perform set_config('request.jwt.claims',
    json_build_object('sub', gen_random_uuid(), 'role', 'authenticated', 'app_metadata', json_build_object('line_user_id', v_line))::text, true);
  -- 不切 role：函式靠 JWT 認人，切了反而查不了這幾張 0 授權的表（授權在 migration 驗證段 ⑤ 查）
  -- 12-11 起核准門檻預設 8,000；這份的 ⑮ 是照 5,000 寫的，先設回 5,000（整段會回滾，不影響線上）
  perform public.admin_inv_set_po_limit_tx(5000);

  -- ① 建品項（一箱 24 包）與供應商
  r := public.admin_inv_item_save_tx(null, '測試水餃包', 'food', '包', '箱', 24, 'cogs_food', null, '冷凍櫃 A', null, true);
  v_item := (r->>'id')::uuid;
  r := public.admin_inv_supplier_save_tx(null, '測試冷凍行', '07-0000000', '王先生', null, true);
  v_sup := (r->>'id')::uuid;
  v_msg := v_msg || case when v_item is not null and v_sup is not null then '✅' else '🔴' end || ' ① 建品項與供應商' || E'\n';

  -- ② 同名再建一次要擋（正對照的另一半：不同名稱可以）
  r := public.admin_inv_item_save_tx(null, '測試水餃包', 'food', '包', null, null, 'cogs_food', null, null, null, true);
  v_msg := v_msg || case when r->>'reason' = 'dup_name' then '✅' else '🔴 ' || r::text end || ' ② 同名品項擋下' || E'\n';

  -- ③ 入庫：1 箱水餃 2,400 元（＝ 24 包，每包 100）＋ 青江菜當費用 120 元 ＋ 紙杯當費用 300 元
  r := public.admin_inv_receipt_post_tx(v_s01, v_sup, (now() at time zone 'Asia/Taipei')::date, 'AB12345678', null,
         jsonb_build_array(
           jsonb_build_object('kind', 'item', 'item_id', v_item, 'buy_qty', 1, 'amount', 2400),
           jsonb_build_object('kind', 'expense', 'category_code', 'cogs_food', 'amount', 120, 'note', '青江菜 2 斤'),
           jsonb_build_object('kind', 'expense', 'category_code', (select code from fin_categories where kind = 'expense' and not is_group and is_active and code <> 'cogs_food' and code not like 'cogs%' order by sort limit 1), 'amount', 300, 'note', '紙杯 1,000 個')));
  v_rc := (r->>'id')::uuid;
  select sum(qty) into v_q from inv_moves where store_id = v_s01 and item_id = v_item;
  select avg_cost into v_c from inv_store_items where store_id = v_s01 and item_id = v_item;
  v_msg := v_msg || case when (r->>'ok')::boolean and v_q = 24 and v_c = 100 and r->>'doc_no' like 'PR-S01-%' and (r->>'total')::int = 2820
                         then '✅' else '🔴 ' || r::text || ' qty=' || coalesce(v_q::text, 'null') || ' avg=' || coalesce(v_c::text, 'null') end
           || ' ③ 入庫：24 包、平均成本 100、單號 PR、合計 2,820' || E'\n';

  -- ④ 每月費用：照細項分兩筆（水餃＋青江菜同一個「進貨－餐點」2,520；紙杯另一筆 300），日期＝收貨日、有發票
  select count(*) into v_n from fin_entries where receipt_id = v_rc and deleted_at is null;
  v_msg := v_msg || case when v_n = 2
                          and exists (select 1 from fin_entries where receipt_id = v_rc and category_code = 'cogs_food' and amount = 2520
                                       and note like '測試冷凍行：%' and voucher = 'invoice' and source = 'receipt')
                         then '✅' else '🔴 筆數 ' || v_n end || ' ④ 每月費用照細項記兩筆（餐點 2,520、另一筆 300）' || E'\n';

  -- ⑤ 每月費用那筆：改金額擋下、改備註可以、刪除擋下
  select id into v_e from fin_entries where receipt_id = v_rc and category_code = 'cogs_food';
  r := public.admin_fin_save_entry_tx(v_e, v_s01, (now() at time zone 'Asia/Taipei')::date, 'cogs_food', 999, '改備註', false, null);
  v_msg := v_msg || case when r->>'reason' = 'from_receipt' then '✅' else '🔴 ' || r::text end || ' ⑤a 改金額擋下' || E'\n';
  r := public.admin_fin_save_entry_tx(v_e, v_s01, (now() at time zone 'Asia/Taipei')::date, 'cogs_food', 2520, '改備註', false, null);
  v_msg := v_msg || case when (r->>'ok')::boolean then '✅' else '🔴 ' || r::text end || ' ⑤b 只改備註可以' || E'\n';
  r := public.admin_fin_delete_entry_tx(v_e);
  v_msg := v_msg || case when r->>'reason' = 'from_receipt' then '✅' else '🔴 ' || r::text end || ' ⑤c 刪除擋下' || E'\n';

  -- ⑥ 第二次入庫：24 包 3,000 元（每包 125）⇒ 平均成本 (24×100 ＋ 3000) ÷ 48 ＝ 112.5
  r := public.admin_inv_receipt_post_tx(v_s01, v_sup, (now() at time zone 'Asia/Taipei')::date, null, null,
         jsonb_build_array(jsonb_build_object('kind', 'item', 'item_id', v_item, 'qty', 24, 'amount', 3000)));
  v_rc2 := (r->>'id')::uuid;
  select avg_cost into v_c from inv_store_items where store_id = v_s01 and item_id = v_item;
  v_msg := v_msg || case when v_c = 112.5 then '✅' else '🔴 avg=' || coalesce(v_c::text, 'null') end || ' ⑥ 加權平均 112.5' || E'\n';

  -- ⑦ 作廢第二張：庫存回到 24、平均成本回到 100、它的每月費用刪掉
  r := public.admin_inv_receipt_void_tx(v_rc2, '數量打錯');
  select sum(qty) into v_q from inv_moves where store_id = v_s01 and item_id = v_item;
  select avg_cost into v_c from inv_store_items where store_id = v_s01 and item_id = v_item;
  v_msg := v_msg || case when (r->>'ok')::boolean and v_q = 24 and v_c = 100
                          and not exists (select 1 from fin_entries where receipt_id = v_rc2 and deleted_at is null)
                         then '✅' else '🔴 ' || r::text || ' qty=' || coalesce(v_q::text, 'null') || ' avg=' || coalesce(v_c::text, 'null') end
           || ' ⑦ 作廢：庫存 24、成本 100、費用刪掉' || E'\n';

  -- ⑧ 作廢沒寫原因要擋；作廢兩次要擋
  r := public.admin_inv_receipt_void_tx(v_rc, '  ');
  v_msg := v_msg || case when r->>'reason' = 'need_reason' then '✅' else '🔴 ' || r::text end || ' ⑧a 沒寫原因擋下' || E'\n';
  r := public.admin_inv_receipt_void_tx(v_rc2, '再一次');
  v_msg := v_msg || case when r->>'reason' = 'already' then '✅' else '🔴 ' || r::text end || ' ⑧b 作廢兩次擋下' || E'\n';

  -- ⑨ 有一行不對就整張不入（不留半張）：第二行數量 0
  select count(*) into v_n from inv_receipts where supplier_id = v_sup;
  r := public.admin_inv_receipt_post_tx(v_s01, v_sup, (now() at time zone 'Asia/Taipei')::date, null, null,
         jsonb_build_array(jsonb_build_object('kind', 'item', 'item_id', v_item, 'qty', 5, 'amount', 500),
                           jsonb_build_object('kind', 'item', 'item_id', v_item, 'qty', 0, 'amount', 100)));
  v_msg := v_msg || case when r->>'reason' = 'bad_qty' and (select count(*) from inv_receipts where supplier_id = v_sup) = v_n
                         then '✅' else '🔴 ' || r::text end || ' ⑨ 一行不對整張不入' || E'\n';

  -- ⑩ 收貨日不能是未來
  r := public.admin_inv_receipt_post_tx(v_s01, v_sup, (now() at time zone 'Asia/Taipei')::date + 1, null, null,
         jsonb_build_array(jsonb_build_object('kind', 'item', 'item_id', v_item, 'qty', 1, 'amount', 100)));
  v_msg := v_msg || case when r->>'reason' = 'bad_date' then '✅' else '🔴 ' || r::text end || ' ⑩ 未來日期擋下' || E'\n';

  -- ⑪ 流水不能改
  begin
    update inv_moves set qty = 1 where item_id = v_item;
    v_msg := v_msg || '🔴 ⑪ 流水竟然改得動' || E'\n';
  exception when others then
    v_msg := v_msg || '✅ ⑪ 流水改不動' || E'\n';
  end;

  -- ⑫ 讀得回來：總覽有這個品項 24 包、價值 2,400；清單有兩張（一張作廢）；上次買了什麼帶得出水餃
  r := public.admin_inv_overview_tx(v_s01);
  v_msg := v_msg || case when exists (select 1 from jsonb_array_elements(r->'items') x
                                       where x->>'id' = v_item::text and (x->>'qty')::numeric = 24 and (x->>'value')::numeric = 2400)
                         then '✅' else '🔴' end || ' ⑫a 總覽 24 包、價值 2,400' || E'\n';
  r := public.admin_inv_receipts_tx(v_s01, (now() at time zone 'Asia/Taipei')::date - 1, (now() at time zone 'Asia/Taipei')::date);
  v_msg := v_msg || case when (select count(*) from jsonb_array_elements(r->'receipts') x where x->>'supplier' = '測試冷凍行') = 2
                         then '✅' else '🔴' end || ' ⑫b 進貨單清單兩張' || E'\n';
  r := public.admin_inv_recall_tx(v_s01, v_sup);
  v_msg := v_msg || case when exists (select 1 from jsonb_array_elements(r->'lines') x where x->>'item_id' = v_item::text)
                          and exists (select 1 from jsonb_array_elements(r->'lines') x where x->>'note' = '青江菜 2 斤')
                         then '✅' else '🔴 ' || r::text end || ' ⑫c 上次買了什麼帶得出水餃與青江菜' || E'\n';
  r := public.admin_fin_range_tx(v_s01, (now() at time zone 'Asia/Taipei')::date, (now() at time zone 'Asia/Taipei')::date);
  v_msg := v_msg || case when exists (select 1 from jsonb_array_elements(r->'expenses') x where x->'receipt'->>'supplier' = '測試冷凍行')
                         then '✅' else '🔴' end || ' ⑫d 每月費用清單看得出是哪張進貨單' || E'\n';

  -- ══ 採購單與店長（12-09 使用者：「店長會叫貨」）══════════════════════════════
  -- 切成自由店店長（最前面造好的）
  perform set_config('request.jwt.claims',
    json_build_object('sub', gen_random_uuid(), 'role', 'authenticated', 'app_metadata', json_build_object('line_user_id', v_line2))::text, true);

  -- ⑬ 店長進得了後台、但不是總部
  v_msg := v_msg || case when public.can('admin.access') and not public.can('finance.write') then '✅' else '🔴' end
           || ' ⑬ 店長：進得了後台、不能改主檔與財務' || E'\n';

  -- ⑭ 店長碰不到別間店、改不了品項主檔
  r := public.admin_inv_overview_tx((select id from stores where org_id = v_org and id <> v_s01 and deleted_at is null limit 1));
  v_msg := v_msg || case when r->>'reason' = 'forbidden' then '✅' else '🔴 ' || left(r::text, 60) end || ' ⑭a 店長看不到別間店' || E'\n';
  r := public.admin_inv_item_save_tx(null, '店長亂建的', 'food', '包', null, null, 'cogs_food', null, null, null, true);
  v_msg := v_msg || case when r->>'reason' = 'forbidden' then '✅' else '🔴 ' || r::text end || ' ⑭b 店長不能建品項' || E'\n';
  r := public.admin_inv_overview_tx(v_s01);
  v_msg := v_msg || case when (r->>'ok')::boolean and (r->>'can_master')::boolean = false then '✅' else '🔴 ' || left(r::text, 60) end || ' ⑭c 店長看得到自己的店' || E'\n';

  -- ⑮ 店長開大單（3 箱＝72 包，沒填金額 ⇒ 用平均成本 100 估 7,200 ＞ 門檻）⇒ 等核准；小單（5 包估 500）⇒ 直接叫貨
  r := public.admin_inv_po_save_tx(v_s01, v_sup, (now() at time zone 'Asia/Taipei')::date, null, null,
         jsonb_build_array(jsonb_build_object('kind', 'item', 'item_id', v_item, 'buy_qty', 3)));
  v_po := (r->>'id')::uuid;
  v_msg := v_msg || case when r->>'status' = 'pending' and r->>'doc_no' like 'PO-S01-%' and (r->>'estimate')::int = 7200
                         then '✅' else '🔴 ' || r::text end || ' ⑮a 店長大單（估 7,200）等核准' || E'\n';
  r := public.admin_inv_po_save_tx(v_s01, v_sup, (now() at time zone 'Asia/Taipei')::date, null, null,
         jsonb_build_array(jsonb_build_object('kind', 'item', 'item_id', v_item, 'qty', 5)));
  v_msg := v_msg || case when r->>'status' = 'sent' then '✅' else '🔴 ' || r::text end || ' ⑮b 店長小單直接叫貨' || E'\n';

  -- ⑯ 等核准的不能收貨；店長不能自己核准
  select id into v_pl from inv_po_lines where po_id = v_po;
  r := public.admin_inv_receipt_post_tx(v_s01, v_sup, (now() at time zone 'Asia/Taipei')::date, null, null,
         jsonb_build_array(jsonb_build_object('kind', 'item', 'item_id', v_item, 'qty', 24, 'amount', 2400, 'po_line_id', v_pl)), v_po);
  v_msg := v_msg || case when r->>'reason' = 'po_pending' then '✅' else '🔴 ' || r::text end || ' ⑯a 等核准的不能收貨' || E'\n';
  r := public.admin_inv_po_approve_tx(v_po);
  v_msg := v_msg || case when r->>'reason' = 'forbidden' then '✅' else '🔴 ' || r::text end || ' ⑯b 店長不能自己核准' || E'\n';

  -- ⑰ 切回總部核准
  perform set_config('request.jwt.claims',
    json_build_object('sub', gen_random_uuid(), 'role', 'authenticated', 'app_metadata', json_build_object('line_user_id', v_line))::text, true);
  r := public.admin_inv_po_approve_tx(v_po);
  v_msg := v_msg || case when (r->>'ok')::boolean and (select status from inv_pos where id = v_po) = 'sent' then '✅' else '🔴 ' || r::text end
           || ' ⑰ 總部核准 ⇒ 已叫貨' || E'\n';

  -- ⑱ 店長分兩批收貨：先 24 包 ⇒ 部分到貨；再 48 包 ⇒ 到齊；作廢第二批 ⇒ 回到部分到貨
  perform set_config('request.jwt.claims',
    json_build_object('sub', gen_random_uuid(), 'role', 'authenticated', 'app_metadata', json_build_object('line_user_id', v_line2))::text, true);
  r := public.admin_inv_receipt_post_tx(v_s01, v_sup, (now() at time zone 'Asia/Taipei')::date, null, null,
         jsonb_build_array(jsonb_build_object('kind', 'item', 'item_id', v_item, 'qty', 24, 'amount', 2400, 'po_line_id', v_pl)), v_po);
  v_msg := v_msg || case when (r->>'ok')::boolean and (select status from inv_pos where id = v_po) = 'partial'
                          and (select received_qty from inv_po_lines where id = v_pl) = 24
                         then '✅' else '🔴 ' || r::text end || ' ⑱a 店長收第一批 ⇒ 部分到貨（收到 24）' || E'\n';
  r := public.admin_inv_receipt_post_tx(v_s01, v_sup, (now() at time zone 'Asia/Taipei')::date, null, null,
         jsonb_build_array(jsonb_build_object('kind', 'item', 'item_id', v_item, 'qty', 48, 'amount', 4800, 'po_line_id', v_pl)), v_po);
  v_rc3 := (r->>'id')::uuid;
  v_msg := v_msg || case when (r->>'ok')::boolean and (select status from inv_pos where id = v_po) = 'received'
                          and exists (select 1 from fin_entries where receipt_id = v_rc3 and deleted_at is null)
                         then '✅' else '🔴 ' || r::text end || ' ⑱b 收第二批 ⇒ 到齊，每月費用照樣記' || E'\n';
  r := public.admin_inv_receipt_void_tx(v_rc3, '數量打錯');
  v_msg := v_msg || case when (r->>'ok')::boolean and (select status from inv_pos where id = v_po) = 'partial'
                          and (select received_qty from inv_po_lines where id = v_pl) = 24
                         then '✅' else '🔴 ' || r::text end || ' ⑱c 作廢第二批 ⇒ 回到部分到貨（收到 24）' || E'\n';

  -- ⑲ 結束：收到一部分的 ⇒ 結案；之後不能再收
  r := public.admin_inv_po_end_tx(v_po, '廠商缺貨');
  v_msg := v_msg || case when r->>'status' = 'closed' then '✅' else '🔴 ' || r::text end || ' ⑲a 部分到貨的結束 ⇒ 結案' || E'\n';
  r := public.admin_inv_receipt_post_tx(v_s01, v_sup, (now() at time zone 'Asia/Taipei')::date, null, null,
         jsonb_build_array(jsonb_build_object('kind', 'item', 'item_id', v_item, 'qty', 1, 'amount', 100, 'po_line_id', v_pl)), v_po);
  v_msg := v_msg || case when r->>'reason' = 'po_closed' then '✅' else '🔴 ' || r::text end || ' ⑲b 結案後不能再收' || E'\n';

  raise exception 'migi_rollback';
exception when others then
  perform set_config('migi.t', case when sqlerrm = 'migi_rollback' then v_msg else '🔴 中途出錯：' || sqlerrm || E'\n' || v_msg end, true);
end $$;
select coalesce(nullif(current_setting('migi.t', true), ''), '🔴 沒有訊息') as "驗進貨單入庫與每月費用";
