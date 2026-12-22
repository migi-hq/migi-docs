-- ============================================================
-- 2026-12-22 行為測試：掃發票帶入（配 sql/pending/2026-12-22_掃發票帶入_品名與統編對照.sql，先跑那一份）
-- 🔴 要在 Supabase Dashboard 跑（唯讀 MCP 寫不進去）；整段做完就 raise migi_rollback，
--   **一列都不會留下**（進貨單、每月費用、自動建的品項、對照全部回滾）
-- 用執行長的身分叫後台函式，跟按畫面上的按鈕走同一條路；再換成一般客人確認全部被擋
-- ============================================================
do $$
declare
  v_msg text := '';
  v_today date := (now() at time zone 'Asia/Taipei')::date;
  v_store uuid := '22222222-2222-2222-2222-222222222222';   -- MAYU 高雄自由店
  v_ban text := '99887766';                                  -- 假統編，不會撞到真的
  v_inv text := 'ZZ' || to_char(now(), 'MMDDHH24MI');         -- 假發票號碼
  v_org uuid; v_owner uuid; v_guest uuid; v_sup uuid; v_item uuid; v_r jsonb; v_rid uuid; v_misc uuid;
begin
  select org_id into v_org from stores where id = v_store;
  select auth_uid into v_owner from staff where role = 'owner' and deleted_at is null and auth_uid is not null order by created_at limit 1;
  select u.id into v_guest from auth.users u where u.email like 'test0%@migi.invalid' and not exists (select 1 from staff s where s.auth_uid = u.id) order by u.email limit 1;
  select id into v_sup from inv_suppliers where org_id = v_org and is_active and tax_id is null order by name limit 1;
  select id into v_item from inv_items where org_id = v_org and is_active and is_stock and buy_unit is null order by name limit 1;
  if v_org is null or v_owner is null or v_guest is null or v_sup is null or v_item is null then
    raise exception '🔴 樣本不齊：門市 % 執行長 % 客人 % 供應商 % 品項 %', v_org, v_owner, v_guest, v_sup, v_item;
  end if;
  perform set_config('request.jwt.claims', json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);

  -- ① 第一次掃：統編認不出、沒有對照、沒有重複
  v_r := public.admin_inv_scan_lookup_tx(v_store, v_ban, v_inv, null);
  v_msg := v_msg || case when (v_r->>'ok')::boolean and v_r->>'supplier_id' is null and v_r->'names' = '[]'::jsonb and v_r->'dup' = 'null'::jsonb
                         then '✅' else '🔴' end || ' ① 第一次掃：認不出供應商、沒有對照、沒有重複：' || v_r::text || E'\n';

  -- ② 手動選了供應商之後再查：找得到這家（還沒有對照）
  v_r := public.admin_inv_scan_lookup_tx(v_store, v_ban, v_inv, v_sup);
  v_msg := v_msg || case when v_r->>'supplier_id' = v_sup::text and v_r->>'how' = 'picked' then '✅' else '🔴' end || ' ② 手動選供應商' || E'\n';

  -- ③ 入庫：一行庫存品項（發票 2 個 ＝ 品項 24 個）、一行第一次買的非庫存（入庫時自動建品項）
  v_r := public.admin_inv_receipt_post_tx(v_store, v_sup, v_today, v_inv, '測試掃發票',
           jsonb_build_array(
             jsonb_build_object('kind', 'item', 'item_id', v_item, 'qty', 24, 'amount', 480),
             jsonb_build_object('kind', 'expense', 'category_code', 'cogs_food', 'note', '測試掃發票辣醬', 'qty', 1, 'unit', '瓶', 'amount', 45)),
           null, 'incl', 0);
  v_rid := (v_r->>'id')::uuid;
  select item_id into v_misc from inv_receipt_lines where receipt_id = v_rid and line_no = 2;
  v_msg := v_msg || case when (v_r->>'ok')::boolean and v_misc is not null then '✅' else '🔴' end || ' ③ 入庫成功、非庫存那一行自動建了品項：' || v_r::text || E'\n';

  -- ④ 記住：統編 → 供應商、兩個品名 → 品項（第二行的品項是後端剛建的）；空白多的品名會統一寫法
  v_r := public.admin_inv_scan_learn_tx(v_rid, v_ban, jsonb_build_array(
           jsonb_build_object('line_no', 1, 'text', '  測試 大罐醬   24入 ', 'per', 12),
           jsonb_build_object('line_no', 2, 'text', 'B.B美美辣醬(165g)', 'per', 1),
           jsonb_build_object('line_no', 9, 'text', '不存在的那一行', 'per', 1),
           jsonb_build_object('line_no', 1, 'text', '數量不對', 'per', 0)));
  v_msg := v_msg || case when (v_r->>'saved')::int = 2
                          and exists (select 1 from inv_vendor_names where supplier_id = v_sup and src_text = '測試 大罐醬 24入' and item_id = v_item and per = 12)
                          and exists (select 1 from inv_vendor_names where supplier_id = v_sup and src_text = 'B.B美美辣醬(165g)' and item_id = v_misc)
                          and exists (select 1 from inv_vendor_bans where org_id = v_org and ban = v_ban and supplier_id = v_sup)
                         then '✅' else '🔴' end || ' ④ 記住兩個品名與統編；不存在的行、數量 0 的不記：' || v_r::text || E'\n';

  -- ⑤ 第二次掃：統編自己認得、兩個品名都帶出來、提醒這張發票登記過
  v_r := public.admin_inv_scan_lookup_tx(v_store, v_ban, lower(v_inv), null);
  v_msg := v_msg || case when v_r->>'supplier_id' = v_sup::text and v_r->>'how' = 'learned' and jsonb_array_length(v_r->'names') = 2
                          and v_r->'dup'->>'doc_no' is not null then '✅' else '🔴' end
        || ' ⑤ 第二次掃：認得供應商、帶出 ' || jsonb_array_length(v_r->'names') || ' 個品名、提醒重複（' || coalesce(v_r->'dup'->>'doc_no', '沒有') || '）' || E'\n';

  -- ⑥ 改對照：同一個品名換成別的品項，不會多一筆
  v_r := public.admin_inv_scan_learn_tx(v_rid, v_ban, jsonb_build_array(jsonb_build_object('line_no', 2, 'text', '測試 大罐醬 24入', 'per', 1)));
  v_msg := v_msg || case when (select count(*) = 1 and min(item_id::text) = v_misc::text and min(per) = 1 from inv_vendor_names where supplier_id = v_sup and src_text = '測試 大罐醬 24入')
                         then '✅' else '🔴' end || ' ⑥ 同一個品名再記一次是改掉，不是多一筆' || E'\n';

  -- ⑦ 作廢的進貨單不能拿來記
  perform public.admin_inv_receipt_void_tx(v_rid, '測試');
  v_msg := v_msg || case when public.admin_inv_scan_learn_tx(v_rid, v_ban, '[]')->>'reason' = 'not_found' then '✅' else '🔴' end || ' ⑦ 作廢的進貨單不能拿來記' || E'\n';

  -- ⑧ 一般客人：全部被擋，也讀不到表
  perform set_config('request.jwt.claims', (select json_build_object('sub', u.id, 'role', 'authenticated', 'app_metadata', u.raw_app_meta_data)::text from auth.users u where u.id = v_guest), true);
  v_msg := v_msg || case when public.admin_inv_scan_lookup_tx(v_store, v_ban, v_inv, null)->>'reason' = 'forbidden'
                          and public.admin_inv_scan_learn_tx(v_rid, v_ban, '[]')->>'reason' in ('forbidden', 'not_found')
                          and not has_table_privilege('authenticated', 'public.inv_vendor_names', 'select')
                         then '✅' else '🔴' end || ' ⑧ 一般客人：查、記全部被擋，表也直接讀不到' || E'\n';

  raise exception 'migi_rollback';
exception when others then
  if sqlerrm = 'migi_rollback' then
    perform set_config('migi.t', v_msg, true);
  else
    perform set_config('migi.t', v_msg || '🔴 中途出錯：' || sqlerrm, true);
  end if;
end $$;
select coalesce(nullif(current_setting('migi.t', true), ''), '🔴 沒有訊息') as "行為測試（全部回滾）";
