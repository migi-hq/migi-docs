-- ============================================================
-- 2026-12-14 行為測試：商品「一份用掉」（存、讀、整組換掉、清掉、擋牆、擋下時商品沒被改到、店長叫不動）
-- 在 Dashboard 跑（要切身分）；整段最後 raise migi_rollback，一筆都不留
-- 先跑 sql/pending/2026-12-14_商品一份用掉與毛利.sql
-- ============================================================
do $$
declare
  v_org   uuid := (select id from orgs order by created_at limit 1);
  v_s01   uuid := '22222222-2222-2222-2222-222222222222';
  v_mem   uuid;
  v_mem2  uuid;
  v_line  text := 'Utestrcp' || replace(gen_random_uuid()::text, '-', '');
  v_line2 text := 'Utestrcpmgr' || replace(gen_random_uuid()::text, '-', '');
  v_hq    text;
  v_mgr   text;
  v_dump  uuid := (select id from inv_items where name = '水餃' order by created_at limit 1);
  v_mala  uuid := (select id from inv_items where name = '椒麻乾麵' order by created_at limit 1);
  v_pid   uuid;
  r       jsonb;
  x       jsonb;
  v_msg   text := '';
begin
  if v_dump is null or v_mala is null then
    perform set_config('migi.t', '🔴 找不到水餃或椒麻乾麵這兩個品項，這份測不了', true);
    return;
  end if;

  insert into members (org_id, display_name, line_user_id, is_test) values (v_org, '配方測試總部', v_line, true) returning id into v_mem;
  insert into staff (org_id, name, role, store_id, member_id) values (v_org, '配方測試總部', 'hq', null, v_mem);
  insert into members (org_id, display_name, line_user_id, is_test) values (v_org, '配方測試主管', v_line2, true) returning id into v_mem2;
  insert into staff (org_id, name, role, store_id, member_id) values (v_org, '配方測試主管', 'manager', v_s01, v_mem2);
  v_hq  := json_build_object('sub', gen_random_uuid(), 'role', 'authenticated', 'app_metadata', json_build_object('line_user_id', v_line))::text;
  v_mgr := json_build_object('sub', gen_random_uuid(), 'role', 'authenticated', 'app_metadata', json_build_object('line_user_id', v_line2))::text;
  perform set_config('request.jwt.claims', v_hq, true);

  -- ① 新增商品同時帶「一份用掉」：一個品項 ＋ 同一類任一種
  r := public.admin_upsert_product_tx(null, 'FNB-MEAL-ZZTEST', '配方測試水餃', 'fnb', 'MEAL', 'fnb', false, 80, 0, 0, true, true, null,
         jsonb_build_array(jsonb_build_object('item', v_dump, 'yield', 5), jsonb_build_object('item', 'g:厚片', 'yield', 1)));
  v_pid := (r->>'id')::uuid;
  v_msg := v_msg || case when (r->>'ok')::boolean
                          and (select count(*) from product_recipes where product_id = v_pid) = 2
                          and (select item_id = v_dump and item_group is null and yield = 5 from product_recipes where product_id = v_pid and line_no = 1)
                          and (select item_id is null and item_group = '厚片' and yield = 1 from product_recipes where product_id = v_pid and line_no = 2)
                         then '✅' else '🔴 ' || r::text end || ' ① 新增商品同時存兩行（水餃 1 包做 5 份、厚片任一種 1 片做 1 份）' || E'\n';

  -- ② 清單讀得回來，順序照存的
  r := public.admin_list_products_tx();
  select e into x from jsonb_array_elements(r->'rows') e where e->>'id' = v_pid::text;
  v_msg := v_msg || case when x->'uses' = jsonb_build_array(jsonb_build_object('item', v_dump, 'yield', 5), jsonb_build_object('item', 'g:厚片', 'yield', 1))
                          and (select bool_and(e ? 'uses') from jsonb_array_elements(r->'rows') e)
                         then '✅' else '🔴 ' || coalesce(x->'uses', 'null'::jsonb)::text end || ' ② 清單讀得回來、順序照存的；每個商品都有 uses 這個鍵' || E'\n';

  -- ③ 不送 p_uses（舊版前端）⇒ 原本的設定不動，商品照樣改得了
  r := public.admin_upsert_product_tx(v_pid, 'FNB-MEAL-ZZTEST', '配方測試水餃改名', 'fnb', 'MEAL', 'fnb', false, 85, 0, 0, true, true, null);
  v_msg := v_msg || case when (r->>'ok')::boolean and (select name = '配方測試水餃改名' and unit_price = 85 from products where id = v_pid)
                          and (select count(*) from product_recipes where product_id = v_pid) = 2
                         then '✅' else '🔴 ' || r::text end || ' ③ 不送一份用掉（舊版前端）⇒ 商品改得了、原本兩行不動' || E'\n';

  -- ④ 擋牆：每一種都擋下，而且商品與原本兩行都沒被改到
  v_msg := v_msg || case when (public.admin_upsert_product_tx(v_pid, 'FNB-MEAL-ZZTEST', '不該存進去', 'fnb', 'MEAL', 'fnb', false, 1, 0, 0, true, true, null,
                                 jsonb_build_array(jsonb_build_object('item', v_dump, 'yield', 0))))->>'reason' = 'bad_yield'
                          and (public.admin_upsert_product_tx(v_pid, 'FNB-MEAL-ZZTEST', '不該存進去', 'fnb', 'MEAL', 'fnb', false, 1, 0, 0, true, true, null,
                                 jsonb_build_array(jsonb_build_object('item', v_dump))))->>'reason' = 'bad_yield'
                          and (public.admin_upsert_product_tx(v_pid, 'FNB-MEAL-ZZTEST', '不該存進去', 'fnb', 'MEAL', 'fnb', false, 1, 0, 0, true, true, null,
                                 jsonb_build_array(jsonb_build_object('item', gen_random_uuid(), 'yield', 1))))->>'reason' = 'bad_use_item'
                          and (public.admin_upsert_product_tx(v_pid, 'FNB-MEAL-ZZTEST', '不該存進去', 'fnb', 'MEAL', 'fnb', false, 1, 0, 0, true, true, null,
                                 jsonb_build_array(jsonb_build_object('item', '隨便打的', 'yield', 1))))->>'reason' = 'bad_use_item'
                          and (public.admin_upsert_product_tx(v_pid, 'FNB-MEAL-ZZTEST', '不該存進去', 'fnb', 'MEAL', 'fnb', false, 1, 0, 0, true, true, null,
                                 jsonb_build_array(jsonb_build_object('item', 'g:', 'yield', 1))))->>'reason' = 'bad_use_item'
                          and (public.admin_upsert_product_tx(v_pid, 'FNB-MEAL-ZZTEST', '不該存進去', 'fnb', 'MEAL', 'fnb', false, 1, 0, 0, true, true, null,
                                 jsonb_build_array(jsonb_build_object('item', v_dump, 'yield', 5), jsonb_build_object('item', v_dump, 'yield', 2))))->>'reason' = 'dup_use_item'
                          and (public.admin_upsert_product_tx(v_pid, 'FNB-MEAL-ZZTEST', '不該存進去', 'fnb', 'MEAL', 'fnb', false, 1, 0, 0, true, true, null,
                                 jsonb_build_object('item', v_dump, 'yield', 5)))->>'reason' = 'bad_uses'
                          and (select name = '配方測試水餃改名' and unit_price = 85 from products where id = v_pid)
                          and (select count(*) from product_recipes where product_id = v_pid) = 2
                         then '✅' else '🔴' end
           || ' ④ 做 0 份、沒填幾份、不存在的品項、亂打的字、空的類別、同一樣選兩次、不是清單，都擋下；商品與原本兩行沒被改到' || E'\n';

  -- ⑤ 送新的一組 ⇒ 整組換掉（三樣、小數的份數）
  r := public.admin_upsert_product_tx(v_pid, 'FNB-MEAL-ZZTEST', '配方測試水餃改名', 'fnb', 'MEAL', 'fnb', false, 85, 0, 0, true, true, null,
         jsonb_build_array(jsonb_build_object('item', v_mala, 'yield', 1), jsonb_build_object('item', v_dump, 'yield', 2.5), jsonb_build_object('item', 'g:厚片', 'yield', 10)));
  v_msg := v_msg || case when (r->>'ok')::boolean
                          and (select array_agg(coalesce(item_id::text, 'g:' || item_group) || '×' || yield order by line_no) from product_recipes where product_id = v_pid)
                              = array[v_mala::text || '×1', v_dump::text || '×2.5', 'g:厚片×10']
                         then '✅' else '🔴 ' || r::text end || ' ⑤ 送新的一組 ⇒ 整組換掉（三樣，份數可以是小數）' || E'\n';

  -- ⑥ 送空清單 ⇒ 清掉
  r := public.admin_upsert_product_tx(v_pid, 'FNB-MEAL-ZZTEST', '配方測試水餃改名', 'fnb', 'MEAL', 'fnb', false, 85, 0, 0, true, true, null, '[]'::jsonb);
  v_msg := v_msg || case when (r->>'ok')::boolean and (select count(*) from product_recipes where product_id = v_pid) = 0
                         then '✅' else '🔴 ' || r::text end || ' ⑥ 送空清單 ⇒ 清掉' || E'\n';

  -- ⑦ 品項單價：椒麻乾麵 40 元買 25 送 1 ⇒ 38.4615；水餃沒有送 ⇒ 就是進貨單價；近 12 個月的數量有帶
  r := public.admin_product_items_tx();
  select e into x from jsonb_array_elements(r->'rows') e where e->>'key' = v_mala::text;
  v_msg := v_msg || case when (r->>'ok')::boolean
                          and (x->>'cost')::numeric = (select round(buy_price * case when free_every > 0 and free_qty > 0 then free_every / (free_every + free_qty) else 1 end, 4) from inv_items where id = v_mala)
                          and (x->>'q12')::numeric >= (x->>'p12')::numeric and (x->>'a12')::numeric >= 0
                          and (select (e->>'cost')::numeric = (select round(buy_price, 4) from inv_items where id = v_dump)
                                 from jsonb_array_elements(r->'rows') e where e->>'key' = v_dump::text)
                          and jsonb_array_length(r->'rows') = (select count(*) from inv_items where org_id = v_org)
                         then '✅' else '🔴 ' || coalesce(x::text, r::text) end
           || ' ⑦ 品項單價：椒麻乾麵 ' || coalesce(x->>'cost', '?') || '（送的攤進去）、近 12 個月進 ' || coalesce(x->>'q12', '?') || '；每個品項都列出來' || E'\n';

  -- ⑧ 店長：三支都叫不動
  perform set_config('request.jwt.claims', v_mgr, true);
  v_msg := v_msg || case when (public.admin_product_items_tx())->>'reason' = 'forbidden'
                          and (public.admin_list_products_tx())->>'reason' = 'forbidden'
                          and (public.admin_upsert_product_tx(v_pid, 'FNB-MEAL-ZZTEST', '店長改的', 'fnb', 'MEAL', 'fnb', false, 1, 0, 0, true, true, null, '[]'::jsonb))->>'reason' = 'forbidden'
                          and (select name = '配方測試水餃改名' from products where id = v_pid)
                         then '✅' else '🔴' end || ' ⑧ 店長：品項單價、商品清單、存商品都叫不動' || E'\n';

  raise exception 'migi_rollback';
exception when others then
  perform set_config('migi.t', case when sqlerrm = 'migi_rollback' then v_msg else '🔴 中途出錯：' || sqlerrm || E'\n' || v_msg end, true);
end $$;
select coalesce(nullif(current_setting('migi.t', true), ''), '🔴 沒有訊息') as "驗商品一份用掉";
