-- ============================================================
-- 2026-12-14 行為測試：同名的商品只能有一個（新增、改名、前後空白、自己改自己、刪掉後可以再用、直接 INSERT 也擋）
-- 在 Dashboard 跑（要切身分）；整段最後 raise migi_rollback，一筆都不留
-- 先跑 sql/pending/2026-12-14_同名商品只能有一個.sql
-- ============================================================
do $$
declare
  v_org   uuid := (select id from orgs order by created_at limit 1);
  v_mem   uuid;
  v_line  text := 'Utestdup' || replace(gen_random_uuid()::text, '-', '');
  v_hq    text;
  v_dump  products%rowtype;
  v_pid   uuid;
  v_n     int;
  r       jsonb;
  v_ok    boolean;
  v_msg   text := '';
begin
  select * into v_dump from products where sku = 'FNB-MEAL-DUMP' and deleted_at is null;
  if not found then
    perform set_config('migi.t', '🔴 找不到 FNB-MEAL-DUMP（水餃），這份測不了', true);
    return;
  end if;
  v_n := (select count(*) from products where deleted_at is null);

  insert into members (org_id, display_name, line_user_id, is_test) values (v_org, '同名測試總部', v_line, true) returning id into v_mem;
  insert into staff (org_id, name, role, store_id, member_id) values (v_org, '同名測試總部', 'hq', null, v_mem);
  v_hq := json_build_object('sub', gen_random_uuid(), 'role', 'authenticated', 'app_metadata', json_build_object('line_user_id', v_line))::text;
  perform set_config('request.jwt.claims', v_hq, true);

  -- ① 再建一個同名的 ⇒ 擋下，訊息講出是哪一個貨號
  r := public.admin_upsert_product_tx(null, 'FNB-MEAL-ZZDUP', v_dump.name, 'fnb', 'MEAL', 'fnb', false, 80, 0, 0, true, true, null);
  v_msg := v_msg || case when r->>'reason' = 'dup_name' and r->>'message' like '%FNB-MEAL-DUMP%' and (select count(*) from products where deleted_at is null) = v_n
                         then '✅' else '🔴 ' || r::text end || ' ① 再建一個「' || v_dump.name || '」⇒ 擋下，訊息寫出原本那一個的貨號；商品數沒變' || E'\n';

  -- ② 前後多打空白也算同名
  r := public.admin_upsert_product_tx(null, 'FNB-MEAL-ZZDUP', '  ' || v_dump.name || ' ', 'fnb', 'MEAL', 'fnb', false, 80, 0, 0, true, true, null);
  v_msg := v_msg || case when r->>'reason' = 'dup_name' then '✅' else '🔴 ' || r::text end || ' ② 品名前後多打空白 ⇒ 一樣擋下' || E'\n';

  -- ③ 不同名的照樣建得起來
  r := public.admin_upsert_product_tx(null, 'FNB-MEAL-ZZDUP', '同名測試用的新商品', 'fnb', 'MEAL', 'fnb', false, 80, 0, 0, true, true, null);
  v_pid := (r->>'id')::uuid;
  v_msg := v_msg || case when (r->>'ok')::boolean and v_pid is not null then '✅' else '🔴 ' || r::text end || ' ③ 不同名的照樣建得起來（沒有過度阻擋）' || E'\n';

  -- ④ 把別的商品改名成已經有的名字 ⇒ 擋下，原本的名字沒被改到
  r := public.admin_upsert_product_tx(v_pid, 'FNB-MEAL-ZZDUP', v_dump.name, 'fnb', 'MEAL', 'fnb', false, 80, 0, 0, true, true, null);
  v_msg := v_msg || case when r->>'reason' = 'dup_name' and (select name from products where id = v_pid) = '同名測試用的新商品'
                         then '✅' else '🔴 ' || r::text end || ' ④ 把別的商品改名成「' || v_dump.name || '」⇒ 擋下，它原本的名字沒被改到' || E'\n';

  -- ⑤ 改自己（名字不變，只改價錢）不可以被自己擋到
  r := public.admin_upsert_product_tx(v_dump.id, v_dump.sku, v_dump.name, v_dump.category, v_dump.subcategory, v_dump.revenue_type, v_dump.tracks_stock,
         (v_dump.unit_price + 1)::int, 0, v_dump.stock_qty::int, v_dump.is_active, v_dump.is_available, v_dump.spec);
  v_msg := v_msg || case when (r->>'ok')::boolean and (select unit_price from products where id = v_dump.id) = v_dump.unit_price + 1
                         then '✅' else '🔴 ' || r::text end || ' ⑤ 改自己的價錢（名字不變）⇒ 照樣存得了' || E'\n';

  -- ⑥ 停用的也算同名；刪掉的不算（刪掉之後那個名字可以再用）
  r := public.admin_upsert_product_tx(v_pid, 'FNB-MEAL-ZZDUP', '同名測試用的新商品', 'fnb', 'MEAL', 'fnb', false, 80, 0, 0, false, true, null);   -- 停用
  v_ok := (public.admin_upsert_product_tx(null, 'FNB-MEAL-ZZDUP2', '同名測試用的新商品', 'fnb', 'MEAL', 'fnb', false, 80, 0, 0, true, true, null))->>'message' like '%目前停用%';
  perform public.admin_delete_product_tx(v_pid);
  r := public.admin_upsert_product_tx(null, 'FNB-MEAL-ZZDUP2', '同名測試用的新商品', 'fnb', 'MEAL', 'fnb', false, 80, 0, 0, true, true, null);
  v_msg := v_msg || case when v_ok and (r->>'ok')::boolean then '✅' else '🔴 停用時 ' || v_ok::text || '；刪掉後 ' || r::text end
           || ' ⑥ 停用的也算同名（訊息會寫「目前停用」）；刪掉之後那個名字可以再用' || E'\n';

  -- ⑦ 不經過函式、直接 INSERT 同名的 ⇒ 唯一索引擋下
  begin
    insert into products (org_id, sku, name, category, subcategory, revenue_type, unit_price, unit_cost, tracks_stock, stock_qty, is_active, is_available)
    values (v_org, 'FNB-MEAL-ZZDUP3', v_dump.name, 'fnb', 'MEAL', 'fnb', 80, 0, false, 0, true, true);
    v_msg := v_msg || '🔴 ⑦ 直接 INSERT 同名的竟然進去了' || E'\n';
  exception when unique_violation then
    v_msg := v_msg || '✅ ⑦ 不經過函式直接 INSERT 同名的 ⇒ 唯一索引擋下' || E'\n';
  end;

  raise exception 'migi_rollback';
exception when others then
  perform set_config('migi.t', case when sqlerrm = 'migi_rollback' then v_msg else '🔴 中途出錯：' || sqlerrm || E'\n' || v_msg end, true);
end $$;
select coalesce(nullif(current_setting('migi.t', true), ''), '🔴 沒有訊息') as "驗同名商品擋下";
