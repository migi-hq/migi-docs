-- ============================================================
-- 2026-12-14 行為測試：POS 賣出扣庫存 ＋ 訂單品項記當下成本
-- 在 Dashboard 跑；整段最後 raise migi_rollback，一筆都不留（中間暫時換掉的函式也一起還原）
-- 先跑 sql/pending/2026-12-14_POS賣出扣庫存與當下成本.sql
-- ============================================================
do $$
declare
  v_org   uuid := (select id from orgs order by created_at limit 1);
  v_s01   uuid := (select id from stores where code = 'S01');
  v_s02   uuid := (select id from stores where code = 'S02');
  v_dump  uuid := (select id from inv_items where name = '水餃' and is_stock order by created_at limit 1);
  v_soy   uuid := (select id from inv_items where name = '醬油' and not is_stock order by created_at limit 1);
  v_egg   uuid := (select id from inv_items where name = '雞蛋' and not is_stock order by created_at limit 1);
  v_pd    uuid := (select id from products where name = '水餃' and deleted_at is null limit 1);
  v_pt    uuid := (select id from products where name = '紅茶' and deleted_at is null limit 1);
  v_y     numeric;      -- 水餃 1 包做幾份（線上的設定）
  v_c     numeric;      -- 水餃 1 包的成本（這間店的平均成本，沒有就用進貨單價）
  v_csoy  numeric;
  v_q0    numeric;
  v_hqm   uuid;  v_mgm uuid;  v_real uuid;  v_test uuid;
  v_line  text := 'Uteststk' || replace(gen_random_uuid()::text, '-', '');
  v_line2 text := 'Uteststkmgr' || replace(gen_random_uuid()::text, '-', '');
  v_hq    text;  v_mgr text;
  v_oa uuid; v_ob uuid; v_oc uuid; v_od uuid; v_oe uuid; v_of uuid;
  v_px    uuid;
  v_avg   numeric;
  r       jsonb;
  v_msg   text := '';
begin
  if v_dump is null or v_soy is null or v_egg is null or v_pd is null or v_pt is null then
    perform set_config('migi.t', '🔴 找不到樣本（水餃、醬油、雞蛋這三個品項，或水餃、紅茶這兩個商品），這份測不了', true);
    return;
  end if;
  select yield into v_y from product_recipes where product_id = v_pd and item_id = v_dump;
  if v_y is null then
    perform set_config('migi.t', '🔴 水餃這個商品的庫存消耗沒有接到水餃品項，這份測不了', true);
    return;
  end if;

  insert into members (org_id, display_name, line_user_id, is_test) values (v_org, '扣庫存測試總部', v_line, true) returning id into v_hqm;
  insert into staff (org_id, name, role, store_id, member_id) values (v_org, '扣庫存測試總部', 'hq', null, v_hqm);
  -- 暱稱不能含「店長」（members_display_name_chk），所以樣本叫主管
  insert into members (org_id, display_name, line_user_id, is_test) values (v_org, '扣庫存測試主管', v_line2, true) returning id into v_mgm;
  insert into staff (org_id, name, role, store_id, member_id) values (v_org, '扣庫存測試主管', 'manager', v_s02, v_mgm);
  insert into members (org_id, display_name, is_test) values (v_org, '扣庫存測試客人', false) returning id into v_real;
  insert into members (org_id, display_name, is_test) values (v_org, '扣庫存測試帳號', true) returning id into v_test;
  v_hq  := json_build_object('sub', gen_random_uuid(), 'role', 'authenticated', 'app_metadata', json_build_object('line_user_id', v_line))::text;
  v_mgr := json_build_object('sub', gen_random_uuid(), 'role', 'authenticated', 'app_metadata', json_build_object('line_user_id', v_line2))::text;
  perform set_config('request.jwt.claims', v_hq, true);

  v_q0   := public._inv_qty(v_s01, v_dump);
  v_c    := coalesce((select nullif(avg_cost, 0) from inv_store_items where store_id = v_s01 and item_id = v_dump), public._inv_item_cost(v_dump));
  v_csoy := public._inv_item_cost(v_soy);

  -- ① 一般客人：水餃 2 份 ＋ 3 份（兩行）＋ 紅茶 1 杯 ⇒ 水餃合成一筆扣 5 ÷ 做幾份；紅茶沒設庫存消耗不扣
  insert into orders (org_id, store_id, member_id, status, subtotal, payable, cash_due, idempotency_key, paid_at)
  values (v_org, v_s01, v_real, 'paid', 0, 0, 0, 'chk-stk-a-' || gen_random_uuid(), now()) returning id into v_oa;
  insert into order_items (org_id, order_id, product_id, name, revenue_type, qty, unit_price, line_total)
  values (v_org, v_oa, v_pd, '水餃', 'fnb', 2, 80, 160), (v_org, v_oa, v_pd, '水餃', 'fnb', 3, 80, 240), (v_org, v_oa, v_pt, '紅茶', 'fnb', 1, 50, 50);
  v_msg := v_msg || case when (select count(*) from inv_moves where ref_table = 'orders' and ref_id = v_oa) = 1
                          and (select type = 'sale' and item_id = v_dump and qty = -round(5 / v_y, 3) and unit_cost = round(v_c, 4)
                                      and balance_after = v_q0 - round(5 / v_y, 3) and store_id = v_s01
                                 from inv_moves where ref_table = 'orders' and ref_id = v_oa)
                         then '✅' else '🔴 ' || coalesce((select jsonb_agg(to_jsonb(m) - 'org_id')::text from inv_moves m where ref_table = 'orders' and ref_id = v_oa), '沒有異動') end
           || ' ① 賣水餃 2＋3 份 ⇒ 合成一筆，扣 ' || round(5 / v_y, 3) || ' 包（結存 ' || v_q0 || ' → ' || (v_q0 - round(5 / v_y, 3)) || '）；紅茶不扣' || E'\n';

  -- ② 當下成本：水餃 ＝ 一包成本 ÷ 做幾份；紅茶沒設庫存消耗也沒填成本 ⇒ 空的
  v_msg := v_msg || case when (select bool_and(unit_cost = round(v_c / v_y, 4)) from order_items where order_id = v_oa and product_id = v_pd)
                          and (select unit_cost is not distinct from (select nullif(unit_cost, 0) from products where id = v_pt) from order_items where order_id = v_oa and product_id = v_pt)
                         then '✅' else '🔴 ' || (select jsonb_agg(jsonb_build_object('name', name, 'cost', unit_cost))::text from order_items where order_id = v_oa) end
           || ' ② 訂單品項記下當下成本：水餃一份 $' || round(v_c / v_y, 2) || '；紅茶沒設 ⇒ 空的' || E'\n';

  -- ③ 測試帳號：不扣庫存，成本照記
  insert into orders (org_id, store_id, member_id, status, subtotal, payable, cash_due, idempotency_key, paid_at)
  values (v_org, v_s01, v_test, 'paid', 0, 0, 0, 'chk-stk-b-' || gen_random_uuid(), now()) returning id into v_ob;
  insert into order_items (org_id, order_id, product_id, name, revenue_type, qty, unit_price, line_total) values (v_org, v_ob, v_pd, '水餃', 'fnb', 5, 80, 400);
  v_msg := v_msg || case when not exists (select 1 from inv_moves where ref_table = 'orders' and ref_id = v_ob)
                          and (select unit_cost = round(v_c / v_y, 4) from order_items where order_id = v_ob)
                         then '✅' else '🔴' end || ' ③ 測試帳號的訂單：不扣庫存，成本照記' || E'\n';

  -- ④ 庫存品項 ＋ 非庫存品項（醬油）：只扣庫存的那一樣，成本兩樣都算
  r := public.admin_upsert_product_tx(null, 'FNB-MEAL-ZZSTK', '扣庫存測試餐', 'fnb', 'MEAL', 'fnb', false, 90, 0, 0, true, true, null,
         jsonb_build_array(jsonb_build_object('item', v_dump, 'yield', 5), jsonb_build_object('item', v_soy, 'yield', 49)));
  v_px := (r->>'id')::uuid;
  insert into orders (org_id, store_id, member_id, status, subtotal, payable, cash_due, idempotency_key, paid_at)
  values (v_org, v_s01, v_real, 'paid', 0, 0, 0, 'chk-stk-c-' || gen_random_uuid(), now()) returning id into v_oc;
  insert into order_items (org_id, order_id, product_id, name, revenue_type, qty, unit_price, line_total) values (v_org, v_oc, v_px, '扣庫存測試餐', 'fnb', 1, 90, 90);
  v_msg := v_msg || case when v_px is not null
                          and (select count(*) = 1 and bool_and(item_id = v_dump and qty = -0.2) from inv_moves where ref_table = 'orders' and ref_id = v_oc)
                          and (select unit_cost = round(v_c / 5 + v_csoy / 49, 4) from order_items where order_id = v_oc)
                         then '✅' else '🔴 ' || coalesce(r::text, '') || ' ' || coalesce((select unit_cost::text from order_items where order_id = v_oc), '成本空的') end
           || ' ④ 水餃＋醬油（非庫存）：只扣水餃 0.2 包，成本兩樣都算（$' || round(v_c / 5 + v_csoy / 49, 2) || '）' || E'\n';

  -- ⑤ 有一樣算不出成本（雞蛋沒有進貨單價）⇒ 成本整個不記，庫存照扣
  r := public.admin_upsert_product_tx(v_px, 'FNB-MEAL-ZZSTK', '扣庫存測試餐', 'fnb', 'MEAL', 'fnb', false, 90, 0, 0, true, true, null,
         jsonb_build_array(jsonb_build_object('item', v_dump, 'yield', 5), jsonb_build_object('item', v_egg, 'yield', 10)));
  insert into orders (org_id, store_id, member_id, status, subtotal, payable, cash_due, idempotency_key, paid_at)
  values (v_org, v_s01, v_real, 'paid', 0, 0, 0, 'chk-stk-d-' || gen_random_uuid(), now()) returning id into v_od;
  insert into order_items (org_id, order_id, product_id, name, revenue_type, qty, unit_price, line_total) values (v_org, v_od, v_px, '扣庫存測試餐', 'fnb', 1, 90, 90);
  v_msg := v_msg || case when (select buy_price is null from inv_items where id = v_egg) is not true then '⚪ 雞蛋已經有進貨單價了，這一格測不了'
                         when (select unit_cost is null from order_items where order_id = v_od)
                          and (select count(*) = 1 from inv_moves where ref_table = 'orders' and ref_id = v_od and qty = -0.2)
                         then '✅' else '🔴' end || ' ⑤ 有一樣沒有進貨單價（雞蛋）⇒ 成本不記，庫存照扣' || E'\n';

  -- ⑥ 作廢第 ① 張 ⇒ 加回去，成本用當初扣的那個數字；這張訂單合計歸零
  update orders set status = 'void' where id = v_oa;
  v_msg := v_msg || case when (select count(*) from inv_moves where ref_table = 'orders' and ref_id = v_oa and type = 'sale_void') = 1
                          and (select qty = round(5 / v_y, 3) and unit_cost = round(v_c, 4) from inv_moves where ref_table = 'orders' and ref_id = v_oa and type = 'sale_void')
                          and (select sum(qty) = 0 from inv_moves where ref_table = 'orders' and ref_id = v_oa)
                          and public._inv_qty(v_s01, v_dump) = v_q0 - 0.4
                         then '✅' else '🔴 ' || coalesce((select jsonb_agg(jsonb_build_object('t', type, 'q', qty, 'c', unit_cost))::text from inv_moves where ref_table = 'orders' and ref_id = v_oa), '') end
           || ' ⑥ 作廢訂單 ⇒ 加回 ' || round(5 / v_y, 3) || ' 包，這張訂單合計歸零' || E'\n';

  -- ⑦ 進過貨之後用這間店的平均成本；賣出不會改平均成本
  perform public._inv_move(v_org, v_s01, v_dump, 'receive', 10, 1800, null, null, '測試進貨', null, now());
  select avg_cost into v_avg from inv_store_items where store_id = v_s01 and item_id = v_dump;
  insert into orders (org_id, store_id, member_id, status, subtotal, payable, cash_due, idempotency_key, paid_at)
  values (v_org, v_s01, v_real, 'paid', 0, 0, 0, 'chk-stk-e-' || gen_random_uuid(), now()) returning id into v_oe;
  insert into order_items (org_id, order_id, product_id, name, revenue_type, qty, unit_price, line_total) values (v_org, v_oe, v_pd, '水餃', 'fnb', 5, 80, 400);
  v_msg := v_msg || case when v_avg > 0
                          and (select unit_cost = v_avg from inv_moves where ref_table = 'orders' and ref_id = v_oe)
                          and (select unit_cost = round(v_avg / v_y, 4) from order_items where order_id = v_oe)
                          and (select avg_cost = v_avg from inv_store_items where store_id = v_s01 and item_id = v_dump)
                         then '✅' else '🔴 平均 ' || coalesce(v_avg::text, '空的') end
           || ' ⑦ 進貨之後用這間店的平均成本（$' || coalesce(round(v_avg, 2)::text, '?') || '／包）；賣出不改平均成本' || E'\n';

  -- ⑧ 後台讀異動紀錄：總部讀得到、最新一筆是剛剛那張訂單；別間店的店長讀不到
  r := public.admin_inv_moves_tx(v_s01, v_dump);
  v_msg := v_msg || case when (r->>'ok')::boolean
                          and r->'rows'->0->>'type' = 'sale' and r->'rows'->0->>'doc_no' = (select order_no from orders where id = v_oe)
                          and (r->>'qty')::numeric = public._inv_qty(v_s01, v_dump)
                          and (r->>'sold30')::numeric >= round(5 / v_y, 3)
                         then '✅' else '🔴 ' || left(r::text, 300) end || ' ⑧ 後台讀得到異動紀錄（最新一筆是剛賣的那張、帶單號）' || E'\n';
  perform set_config('request.jwt.claims', v_mgr, true);
  v_msg := v_msg || case when (public.admin_inv_moves_tx(v_s01, v_dump))->>'reason' = 'forbidden' and ((public.admin_inv_moves_tx(v_s02, v_dump))->>'ok')::boolean
                         then '✅' else '🔴' end || ' ⑨ 店長：別間店的讀不到，自己店的讀得到' || E'\n';
  perform set_config('request.jwt.claims', v_hq, true);

  -- ⑩ 扣庫存出錯不擋結帳：把寫庫存的那一支暫時換成一定會失敗的（最後跟著整段回滾還原）
  execute $x$create or replace function public._inv_move(p_org uuid, p_store uuid, p_item uuid, p_type text, p_qty numeric, p_amount numeric,
            p_ref_table text, p_ref_id uuid, p_reason text, p_staff uuid, p_at timestamp with time zone)
          returns void language plpgsql security definer set search_path to 'public'
          as $f$ begin raise exception '測試：故意讓扣庫存失敗'; end $f$ $x$;
  insert into orders (org_id, store_id, member_id, status, subtotal, payable, cash_due, idempotency_key, paid_at)
  values (v_org, v_s01, v_real, 'paid', 0, 0, 0, 'chk-stk-f-' || gen_random_uuid(), now()) returning id into v_of;
  insert into order_items (org_id, order_id, product_id, name, revenue_type, qty, unit_price, line_total) values (v_org, v_of, v_pd, '水餃', 'fnb', 1, 80, 80);
  v_msg := v_msg || case when (select count(*) = 1 and bool_and(unit_cost is not null) from order_items where order_id = v_of)
                          and not exists (select 1 from inv_moves where ref_table = 'orders' and ref_id = v_of)
                          and exists (select 1 from app_events where event = 'inv_error' and props->>'order_id' = v_of::text and props->>'kind' = '賣出扣庫存')
                         then '✅' else '🔴' end || ' ⑩ 扣庫存故意失敗 ⇒ 訂單照樣成立、成本照記、留下一筆錯誤紀錄' || E'\n';

  raise exception 'migi_rollback';
exception when others then
  perform set_config('migi.t', case when sqlerrm = 'migi_rollback' then v_msg else '🔴 中途出錯：' || sqlerrm || E'\n' || v_msg end, true);
end $$;
select coalesce(nullif(current_setting('migi.t', true), ''), '🔴 沒有訊息') as "驗 POS 賣出扣庫存"
union all
-- 回滾之後：樣本沒留下、寫庫存的那一支還是原本的
select case when not exists (select 1 from members where display_name like '扣庫存測試%')
             and not exists (select 1 from products where sku = 'FNB-MEAL-ZZSTK')
             and (select pg_get_functiondef(p.oid) from pg_proc p where p.proname = '_inv_move' and p.pronamespace = 'public'::regnamespace) not like '%故意讓扣庫存失敗%'
            then '✅ 回滾乾淨：沒有留下樣本，寫庫存的函式是原本的' else '🔴 有東西留下來了，請告訴 Claude' end;
