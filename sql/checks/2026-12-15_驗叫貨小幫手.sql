-- ============================================================
-- 2026-12-15 行為測試：叫貨小幫手（群組登記、綁定、叫貨內容、傳過的紀錄、誰能做什麼）
-- 在 Dashboard 跑（要切身分）；整段最後 raise migi_rollback，一筆都不留
-- 先跑 sql/applied/2026-12-15_叫貨小幫手_群組叫貨.sql
-- ⚠ 這份只測資料庫這一半；真的傳到 LINE 群組那一步在 Edge Function order-bot，要實際邀進群組按一次才驗得到
-- ============================================================
do $$
declare
  v_org   uuid := (select id from orgs order by created_at limit 1);
  v_s01   uuid := '22222222-2222-2222-2222-222222222222';
  v_today date := (now() at time zone 'Asia/Taipei')::date;
  v_store text := (select name from stores where id = '22222222-2222-2222-2222-222222222222');
  v_mem   uuid;
  v_mem2  uuid;
  v_line  text := 'Utestbot' || replace(gen_random_uuid()::text, '-', '');
  v_line2 text := 'Utestbotmgr' || replace(gen_random_uuid()::text, '-', '');
  v_hq    text;
  v_mgr   text;
  v_hqid  uuid;
  v_g1    text := 'C' || replace(gen_random_uuid()::text, '-', '');   -- 測試用的群組代號（C ＋ 32 個十六進位字）
  v_g2    text := 'C' || replace(gen_random_uuid()::text, '-', '');
  v_sup   uuid;
  v_item  uuid;
  v_po    uuid;
  v_big   uuid;
  r       jsonb;
  x       jsonb;
  t       text;
  v_msg   text := '';
begin
  insert into members (org_id, display_name, line_user_id, is_test) values (v_org, '叫貨測試總部', v_line, true) returning id into v_mem;
  insert into staff (org_id, name, role, store_id, member_id) values (v_org, '叫貨測試總部', 'hq', null, v_mem) returning id into v_hqid;
  insert into members (org_id, display_name, line_user_id, is_test) values (v_org, '叫貨測試主管', v_line2, true) returning id into v_mem2;   -- 暱稱不可以含「店長」
  insert into staff (org_id, name, role, store_id, member_id) values (v_org, '叫貨測試店長', 'manager', v_s01, v_mem2);
  v_hq  := json_build_object('sub', gen_random_uuid(), 'role', 'authenticated', 'app_metadata', json_build_object('line_user_id', v_line))::text;
  v_mgr := json_build_object('sub', gen_random_uuid(), 'role', 'authenticated', 'app_metadata', json_build_object('line_user_id', v_line2))::text;

  -- ① 沒登入：後台三支都被擋
  perform set_config('request.jwt.claims', '', true);
  v_msg := v_msg || case when (public.admin_order_bot_tx(v_s01))->>'reason' = 'forbidden'
                          and (public.admin_inv_supplier_group_tx(gen_random_uuid(), v_s01, v_g1))->>'reason' = 'forbidden'
                         then '✅' else '🔴' end || ' ① 沒登入：看不到群組、也綁不了' || E'\n';

  -- ② 叫貨小幫手被邀進兩個群組（Edge Function 會叫這一支）；代號不對的不收
  r := public.order_bot_group_tx(v_g1, '測試叫貨群', 'join');
  perform public.order_bot_group_tx(v_g2, null, 'join');
  v_msg := v_msg || case when (r->>'ok')::boolean and (select count(*) from line_bot_groups where group_id in (v_g1, v_g2) and left_at is null) = 2
                          and (public.order_bot_group_tx('不是群組代號', 'x', 'join'))->>'reason' = 'bad_group'
                          and (public.order_bot_group_tx(v_g1, 'x', '亂寫'))->>'reason' = 'bad_event'
                         then '✅' else '🔴 ' || r::text end || ' ② 加入群組會記下來；代號不對、不認得的事件不收' || E'\n';

  -- 樣本：供應商（這間店的客戶編號 T-001）、品項（一箱 12 包）
  perform set_config('request.jwt.claims', v_hq, true);
  r := public.admin_inv_supplier_save_tx(null, jsonb_build_object('name', '測試叫貨冷凍行', 'store_id', v_s01, 'customer_no', 'T-001'));
  v_sup := (r->>'id')::uuid;
  r := public.admin_inv_item_save_tx(null, '測試叫貨水餃包', 'food', '包', '箱', 12, 'cogs_food', null, null, null, true);
  v_item := (r->>'id')::uuid;

  -- ③ 總部：看得到兩個群組；綁定；綁到小幫手不在的群組被擋
  r := public.admin_order_bot_tx(v_s01);
  v_msg := v_msg || case when (r->>'ok')::boolean and (r->>'can_bind')::boolean
                          and (select count(*) from jsonb_array_elements(r->'groups') e where e->>'id' in (v_g1, v_g2)) = 2
                          and exists (select 1 from jsonb_array_elements(r->'groups') e where e->>'id' = v_g2 and e->>'name' like '%沒有名稱%')
                         then '✅' else '🔴 ' || r::text end || ' ③ 總部看得到小幫手在的群組；LINE 沒給名稱的寫「沒有名稱的群組」' || E'\n';
  r := public.admin_inv_supplier_group_tx(v_sup, v_s01, v_g1);
  v_msg := v_msg || case when (r->>'ok')::boolean and (select group_id from inv_supplier_groups where supplier_id = v_sup and store_id = v_s01) = v_g1
                          and (public.admin_inv_supplier_group_tx(v_sup, v_s01, 'C' || repeat('0', 32)))->>'reason' = 'bad_group'
                          and (public.admin_inv_supplier_group_tx(gen_random_uuid(), v_s01, v_g1))->>'reason' = 'not_found'
                          and (select group_id from inv_supplier_groups where supplier_id = v_sup and store_id = v_s01) = v_g1
                         then '✅' else '🔴 ' || r::text end || ' ④ 綁定成功；小幫手不在的群組、不存在的供應商都擋下，原本的綁定沒被動到' || E'\n';

  -- ⑤ 開一張採購單（總部開的直接是已叫貨）：2 箱 ＋ 一行非庫存的字，希望後天到
  r := public.admin_inv_po_save_tx(v_s01, v_sup, v_today, v_today + 2, '請走後門',
         jsonb_build_array(jsonb_build_object('kind', 'item', 'item_id', v_item, 'buy_qty', 2, 'amount', 2400)));
  v_po := (r->>'id')::uuid;
  r := public.admin_inv_po_send_info_tx(v_po);
  t := r->>'text';
  v_msg := v_msg || case when (r->>'ok')::boolean and (r->>'can_send')::boolean and r->'group'->>'id' = v_g1 and r->'group'->>'name' = '測試叫貨群'
                          and r->>'sent_at' is null and (r->>'sent_n')::int = 0 and (r->>'staff_id')::uuid = v_hqid
                          and t like '【叫貨】' || v_store || E'\n' || extract(month from v_today)::int || '/' || extract(day from v_today)::int || E'\n%'
                          and t like E'%\n客戶編號 T-001\n%'
                          and t like E'%\n・測試叫貨水餃包 × 2 箱\n%'
                          and t like E'%\n希望 ' || extract(month from v_today + 2)::int || '/' || extract(day from v_today + 2)::int || E' 到貨\n%'
                          and t like E'%\n單號 ' || (select doc_no from inv_pos where id = v_po) || E'\n%' and t like E'%\n請走後門\n\n採購人 %'
                         then '✅' else '🔴 ' || coalesce(r::text, '沒有回傳') end
           || ' ⑤ 叫貨內容：門市與日期、客戶編號、整箱寫幾箱、希望到貨日、備註、單號；會傳到綁定的群組' || E'\n';

  -- ⑥ 傳成功之後記一筆；再傳一次次數加 1，記是誰傳的
  r := public.order_bot_sent_tx(v_po, v_hqid);
  perform public.order_bot_sent_tx(v_po, v_hqid);
  x := public.admin_inv_po_send_info_tx(v_po);
  v_msg := v_msg || case when (r->>'ok')::boolean and x->>'sent_at' is not null and (x->>'sent_n')::int = 2 and x->>'sent_by' = '叫貨測試總部'
                          and (public.order_bot_sent_tx(gen_random_uuid(), v_hqid))->>'reason' = 'not_found'
                         then '✅' else '🔴 ' || x::text end || ' ⑥ 傳過的會記時間、次數、誰傳的；不存在的採購單不會記' || E'\n';

  -- ⑦ 店長：自己店的單看得到、也傳得了（會拿到群組）；但不能改綁定
  perform set_config('request.jwt.claims', v_mgr, true);
  r := public.admin_inv_po_send_info_tx(v_po);
  x := public.admin_order_bot_tx(v_s01);
  v_msg := v_msg || case when (r->>'ok')::boolean and r->'group'->>'id' = v_g1 and (x->>'ok')::boolean and not (x->>'can_bind')::boolean
                          and (public.admin_inv_supplier_group_tx(v_sup, v_s01, v_g2))->>'reason' = 'forbidden'
                          and (select group_id from inv_supplier_groups where supplier_id = v_sup and store_id = v_s01) = v_g1
                         then '✅' else '🔴 ' || r::text end || ' ⑦ 店長：看得到自己店的叫貨內容與群組，改不了綁定' || E'\n';

  -- ⑧ 店長開大單（18,000，超過核准門檻）⇒ 等老闆核准 ⇒ 不能叫貨
  r := public.admin_inv_po_save_tx(v_s01, v_sup, v_today, null, null,
         jsonb_build_array(jsonb_build_object('kind', 'item', 'item_id', v_item, 'qty', 90, 'amount', 18000)));
  v_big := (r->>'id')::uuid;
  x := public.admin_inv_po_send_info_tx(v_big);
  v_msg := v_msg || case when r->>'status' = 'pending' and (x->>'ok')::boolean and not (x->>'can_send')::boolean
                         then '✅' else '🔴 ' || r::text || ' ／ ' || coalesce(x::text, '') end || ' ⑧ 等老闆核准的採購單不能叫貨' || E'\n';

  -- ⑨ 小幫手被請出群組 ⇒ 那一家不再有群組可傳；後台清單也看不到那個群組；再被邀回來就恢復
  perform public.order_bot_group_tx(v_g1, null, 'leave');
  perform set_config('request.jwt.claims', v_hq, true);
  r := public.admin_inv_po_send_info_tx(v_po);
  x := public.admin_order_bot_tx(v_s01);
  v_msg := v_msg || case when (r->'group' is null or r->'group' = 'null'::jsonb)
                          and not exists (select 1 from jsonb_array_elements(x->'groups') e where e->>'id' = v_g1)
                          and exists (select 1 from jsonb_array_elements(x->'binds') e where e->>'supplier_id' = v_sup::text and not (e->>'active')::boolean)
                         then '✅' else '🔴 ' || r::text end || ' ⑨ 小幫手被請出群組：那一家沒有群組可傳，綁定還在但標成不在裡面' || E'\n';
  perform public.order_bot_group_tx(v_g1, '測試叫貨群（改名）', 'join');
  r := public.admin_inv_po_send_info_tx(v_po);
  v_msg := v_msg || case when r->'group'->>'name' = '測試叫貨群（改名）' then '✅' else '🔴 ' || r::text end
           || ' ⑩ 再被邀回來：恢復可以傳，群組名稱跟著更新' || E'\n';

  -- ⑪ 解除綁定
  r := public.admin_inv_supplier_group_tx(v_sup, v_s01, '');
  x := public.admin_inv_po_send_info_tx(v_po);
  v_msg := v_msg || case when (r->>'ok')::boolean and not exists (select 1 from inv_supplier_groups where supplier_id = v_sup)
                          and (x->'group' is null or x->'group' = 'null'::jsonb)
                         then '✅' else '🔴 ' || r::text end || ' ⑪ 解除綁定之後沒有群組可傳';

  raise exception 'migi_rollback';
exception when others then
  perform set_config('migi.t', case when sqlerrm = 'migi_rollback' then v_msg else '🔴 中途出錯：' || sqlerrm || E'\n' || v_msg end, true);
end $$;
select coalesce(nullif(current_setting('migi.t', true), ''), '🔴 沒有訊息') as "驗叫貨小幫手"
union all
select case when not exists (select 1 from members where display_name like '叫貨測試%')
             and not exists (select 1 from inv_suppliers where name = '測試叫貨冷凍行')
             and not exists (select 1 from line_bot_groups where name like '測試叫貨群%')
            then '✅ 回滾乾淨：沒有留下樣本' else '🔴 有樣本留下來了' end;
