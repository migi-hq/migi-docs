-- ============================================================
-- 2026-12-25 行為測試：附憑證（先跑過 2026-12-25_附憑證_費用與進貨單.sql 才能跑這份）
-- 🔴 要在 Supabase Dashboard 跑；整段做完就 raise migi_rollback，**一列都不會留下**
--   （跑完看到紅色的錯誤訊息是正常的，結果就寫在訊息裡）
-- 用執行長、店長（借一個測試帳號暫時當店長）的身分叫後台的函式，跟按畫面上的按鈕走同一條路
-- ============================================================
do $$
declare
  v_msg text := E'\n';
  v_org uuid; v_store uuid; v_store2 uuid; v_owner uuid; v_mgr uuid; v_sup uuid; v_sup0 uuid;
  v_today date := (now() at time zone 'Asia/Taipei')::date;
  v_r jsonb; v_x jsonb; v_e uuid; v_pay uuid; v_rc uuid; v_rc2 uuid; v_rc3 uuid; v_f uuid; v_f2 uuid; v_n int; v_bill uuid;
  p1 text; p2 text; p3 text; p4 text; v_a boolean; v_b boolean; v_c boolean; v_d boolean;
begin
  select id, org_id into v_store, v_org from stores where code = 'S02' and deleted_at is null;
  select id into v_store2 from stores where code = 'S01' and org_id = v_org and deleted_at is null;
  select auth_uid into v_owner from staff where role = 'owner' and deleted_at is null and auth_uid is not null order by created_at limit 1;
  select u.id into v_mgr from auth.users u where u.email like 'test0%@migi.invalid' and not exists (select 1 from staff s where s.auth_uid = u.id) order by u.email limit 1;
  if v_store is null or v_store2 is null or v_owner is null or v_mgr is null then raise exception '🔴 樣本不齊：% % % %', v_store, v_store2, v_owner, v_mgr; end if;
  insert into staff (org_id, store_id, role, name, auth_uid) values (v_org, v_store, 'manager', '測試店長甲', v_mgr);
  insert into inv_suppliers (org_id, name, voucher) values (v_org, '測試憑證廠商', 'invoice') returning id into v_sup;
  insert into inv_suppliers (org_id, name, voucher) values (v_org, '測試市場攤販', 'none') returning id into v_sup0;
  p1 := v_org || '/voucher/' || v_store || '/' || gen_random_uuid() || '.webp';
  p2 := v_org || '/voucher/' || v_store || '/' || gen_random_uuid() || '.pdf';
  p3 := v_org || '/voucher/' || v_store || '/' || gen_random_uuid() || '.webp';
  p4 := v_org || '/voucher/' || v_store2 || '/' || gen_random_uuid() || '.webp';

  -- ⓪ 沒登入 ⇒ 擋
  perform set_config('request.jwt.claims', '{}', true);
  v_r := public.admin_fin_voucher_delete_tx(gen_random_uuid());
  v_x := public.admin_fin_voucher_add_tx(gen_random_uuid(), null, p1, 'x');
  v_msg := v_msg || case when not (v_r->>'ok')::boolean and v_x->>'reason' = 'forbidden' and not coalesce(public._asset_file_ok(p1, true), false) then '✅' else '🔴' end || ' ⓪ 沒登入：不能附、不能刪、不能上傳' || E'\n';

  -- ① 執行長記一筆電費 ⇒ 標缺；一筆兼職薪資 ⇒ 不用憑證
  perform set_config('request.jwt.claims', json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  v_e   := (public.admin_fin_save_entry_tx(null, v_store, v_today, 'ops_power', 100, '測試電費')->>'id')::uuid;
  v_pay := (public.admin_fin_save_entry_tx(null, v_store, v_today, 'pay_hourly', 100, '測試薪資')->>'id')::uuid;
  v_x := public.admin_fin_range_tx(v_store, v_today, v_today)->'expenses';
  v_msg := v_msg || case when (select (y->'vc'->>'miss')::boolean and y->'vc'->>'kind' = 'invoice' from jsonb_array_elements(v_x) y where y->>'id' = v_e::text)
                          and (select jsonb_typeof(y->'vc') = 'null' from jsonb_array_elements(v_x) y where y->>'id' = v_pay::text)
                         then '✅' else '🔴' end || ' ① 電費標缺憑證、薪資不用' || E'\n';

  -- ② 沒真的上傳 ⇒ 擋；上傳了 ⇒ 附得上、不再缺；同一個檔不能附兩次
  v_r := public.admin_fin_voucher_add_tx(v_e, null, p1, '電費單.jpg');
  v_a := v_r->>'reason' = 'bad_path';
  execute 'set local role authenticated';
  insert into storage.objects (bucket_id, name) values ('asset-files', p1);
  execute 'reset role';
  v_r := public.admin_fin_voucher_add_tx(v_e, null, p1, '電費單.jpg');
  v_x := public._vc_entry(v_e);
  v_msg := v_msg || case when v_a and (v_r->>'ok')::boolean and not (v_x->>'miss')::boolean and v_x->'files'->0->>'path' = p1 and v_x->'files'->0->>'by' is not null
                          and public.admin_fin_voucher_add_tx(v_e, null, p1, 'x')->>'reason' = 'dup' then '✅' else '🔴' end || ' ② 附上之後不缺了：' || v_x::text || E'\n';

  -- ③ 改成沒有憑證：沒寫原因 ⇒ 標缺；寫了 ⇒ 不缺
  perform public.admin_fin_voucher_kind_tx(v_e, null, 'none', '');
  v_a := (public._vc_entry(v_e)->>'miss')::boolean;
  perform public.admin_fin_voucher_kind_tx(v_e, null, 'none', '台電只有簡訊');
  v_msg := v_msg || case when v_a and not (public._vc_entry(v_e)->>'miss')::boolean and public._vc_entry(v_e)->>'note' = '台電只有簡訊' then '✅' else '🔴' end || ' ③ 沒有憑證要寫原因' || E'\n';
  perform public.admin_fin_voucher_kind_tx(v_e, null, 'invoice', null);

  -- ④ 店長開進貨單、附收據：看得到有附、打不開
  perform set_config('request.jwt.claims', json_build_object('sub', v_mgr, 'role', 'authenticated')::text, true);
  v_r := public.admin_inv_receipt_post_tx(v_store, v_sup, v_today, null, null, '[{"kind":"expense","category_code":"ops_supplies","note":"測試紙杯","amount":100}]'::jsonb);
  v_rc := (v_r->>'id')::uuid;
  v_a := (select (y->>'vc_miss')::boolean from jsonb_array_elements(public.admin_inv_receipts_tx(v_store, v_today, v_today)->'receipts') y where y->>'id' = v_rc::text);
  execute 'set local role authenticated';
  insert into storage.objects (bucket_id, name) values ('asset-files', p2), ('asset-files', p3);
  execute 'reset role';
  perform public.admin_fin_voucher_kind_tx(null, v_rc, 'receipt', null);
  v_r := public.admin_fin_voucher_add_tx(null, v_rc, p2, '收據.pdf');
  v_x := public.admin_inv_receipt_tx(v_rc)->'voucher';
  v_msg := v_msg || case when v_a and (v_r->>'ok')::boolean and v_x->>'kind' = 'receipt' and not (v_x->>'miss')::boolean and jsonb_array_length(v_x->'files') = 1
                          and v_x->'files'->0->>'path' is null and not public._asset_file_ok(p2, false) and v_x->>'org' = v_org::text then '✅' else '🔴' end || ' ④ 店長附了收據但打不開：' || coalesce(v_x::text, v_r::text) || E'\n';
  v_f := (v_x->'files'->0->>'id')::uuid;

  -- ⑤ 改成統一發票 ⇒ 店長打得開；別間店的、費用明細的 ⇒ 店長都不行
  perform public.admin_fin_voucher_kind_tx(null, v_rc, 'invoice', null);
  v_a := public._asset_file_ok(p2, false) and public.admin_inv_receipt_tx(v_rc)->'voucher'->'files'->0->>'path' = p2;
  v_b := not public._asset_file_ok(p4, true) and not public._asset_file_ok(p1, false);
  v_c := public.admin_fin_voucher_add_tx(v_e, null, p3, 'x')->>'reason' = 'forbidden' and public.admin_fin_voucher_kind_tx(v_e, null, 'receipt', null)->>'reason' = 'forbidden';
  v_d := public.admin_fin_voucher_delete_tx((select id from fin_vouchers where path = p1))->>'reason' = 'forbidden';
  v_msg := v_msg || case when v_a and v_b and v_c and v_d then '✅' else '🔴' end || format(' ⑤ 店長：發票打得開 %s、別店與費用的檔案不行 %s、不能動費用的憑證 %s %s', v_a, v_b, v_c, v_d) || E'\n';

  -- ⑥ 正在用的檔案不能直接從儲存空間刪；在系統刪掉之後才刪得掉。別人附的店長刪不掉
  v_a := not public._asset_file_ok(p2, true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  perform public.admin_fin_voucher_add_tx(null, v_rc, p3, '總部補的.jpg');
  select id into v_f2 from fin_vouchers where path = p3;
  v_x := (select y->'vc' from jsonb_array_elements(public.admin_fin_range_tx(v_store, v_today, v_today)->'expenses') y where y->'receipt'->>'id' = v_rc::text);
  perform set_config('request.jwt.claims', json_build_object('sub', v_mgr, 'role', 'authenticated')::text, true);
  v_b := public.admin_fin_voucher_delete_tx(v_f2)->>'reason' = 'not_yours';
  v_r := public.admin_fin_voucher_delete_tx(v_f);
  v_msg := v_msg || case when v_a and v_b and jsonb_array_length(v_x->'files') = 2 and v_r->>'path' = p2 and public._asset_file_ok(p2, true) and public._asset_file_ok(p2, false) then '✅' else '🔴' end
        || ' ⑥ 費用明細看到同一份 ' || coalesce(jsonb_array_length(v_x->'files'), 0) || ' 個；店長只能刪自己附的' || E'\n';

  -- ⑦ 有發票號碼的不能改成收據；設定成沒有憑證的攤販不用寫原因
  perform set_config('request.jwt.claims', json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  v_rc2 := (public.admin_inv_receipt_post_tx(v_store, v_sup, v_today, 'ZZ99887766', null, '[{"kind":"expense","category_code":"ops_supplies","note":"測試吸管","amount":50}]'::jsonb)->>'id')::uuid;
  v_rc3 := (public.admin_inv_receipt_post_tx(v_store, v_sup0, v_today, null, null, '[{"kind":"expense","category_code":"cogs_food","note":"測試青菜","amount":30}]'::jsonb)->>'id')::uuid;
  v_x := public._vc_receipt(v_rc3, true);
  v_msg := v_msg || case when public.admin_fin_voucher_kind_tx(null, v_rc2, 'receipt', null)->>'reason' = 'has_no' and v_x->>'kind' = 'none' and not (v_x->>'miss')::boolean then '✅' else '🔴' end || ' ⑦ 有號碼不能改收據、攤販不催：' || v_x::text || E'\n';

  -- ⑧ 月結：還沒登記帳單不算缺；登記之後，同一張帳單附一張就全部算有
  update inv_receipts set pay_later = true where id in (v_rc, v_rc2);
  v_a := not (public._vc_receipt(v_rc2, true)->>'miss')::boolean;
  insert into inv_bills (org_id, store_id, supplier_id, period_on, amount, due_on, status) values (v_org, v_store, v_sup, v_today, 150, v_today, 'open') returning id into v_bill;
  update inv_receipts set bill_id = v_bill where id = v_rc2;
  v_b := (public._vc_receipt(v_rc2, true)->>'miss')::boolean;
  update inv_receipts set bill_id = v_bill where id = v_rc;
  v_c := not (public._vc_receipt(v_rc2, true)->>'miss')::boolean;
  v_msg := v_msg || case when v_a and v_b and v_c then '✅' else '🔴' end || format(' ⑧ 月結：沒登記不催 %s、登記了沒附標缺 %s、同一張帳單有附就算 %s', v_a, v_b, v_c) || E'\n';

  -- ⑨ 月結檢查數得到；匯出拿得到檔案；結算之後可以補附、不能刪
  perform public.admin_fin_voucher_delete_tx((select id from fin_vouchers where path = p1 and deleted_at is null));
  select (y->>'n')::int into v_n from jsonb_array_elements(public._fin_close_detail(v_org, v_store, date_trunc('month', v_today)::date, public._fin_pnl_core(v_org, v_store))->'checks') y where y->>'key' = 'vc';
  v_x := public._fin_export_core(v_org, v_store, v_today, v_today);
  v_a := exists (select 1 from jsonb_array_elements(v_x->'files') y where y->>'path' = p3 and y->>'folder' = '進貨憑證' and y->>'label' like '測試憑證廠商 PR-%100元');
  v_b := exists (select 1 from jsonb_array_elements(v_x->'entries') y where y->>'note' = '測試紙杯' and (y->>'files')::int = 1);
  insert into fin_close_state (store_id, org_id, closed_month, first_month) values (v_store, v_org, date_trunc('month', v_today)::date, date_trunc('month', v_today)::date)
    on conflict (store_id) do update set closed_month = excluded.closed_month;
  v_c := public.admin_fin_voucher_delete_tx(v_f2)->>'reason' = 'closed';
  execute 'set local role authenticated';
  insert into storage.objects (bucket_id, name) values ('asset-files', v_org || '/voucher/' || v_store || '/late.pdf');
  execute 'reset role';
  v_d := (public.admin_fin_voucher_add_tx(v_e, null, v_org || '/voucher/' || v_store || '/late.pdf', '補附.pdf')->>'ok')::boolean;
  v_msg := v_msg || case when v_n >= 1 and v_a and v_b and v_c and v_d then '✅' else '🔴' end || format(' ⑨ 月結檢查缺 %s 筆、匯出檔案 %s、Excel 檔數 %s、結算後不能刪 %s、可以補附 %s', v_n, v_a, v_b, v_c, v_d) || E'\n';

  -- ⑩ 登記卡、開進貨單、採購單拿得到需要的欄位
  v_x := public.admin_fin_month_tx(v_store2, v_today);
  v_msg := v_msg || case when v_x->'voucher'->>'org' = v_org::text and exists (select 1 from jsonb_array_elements(v_x->'categories') y where y->>'code' = 'pay_hourly' and (y->>'no_voucher')::boolean)
                          and exists (select 1 from jsonb_array_elements(v_x->'suppliers') y where y->>'name' = '測試市場攤販' and y->>'voucher' = 'none')
                          and public.admin_inv_overview_tx(v_store)->'voucher'->>'org' = v_org::text
                          and coalesce((select public.admin_inv_po_tx(o.id)->'po'->'voucher_on'->>'org' = v_org::text from inv_pos o where o.org_id = v_org limit 1), true)
                         then '✅' else '🔴' end || ' ⑩ 畫面要的欄位都有' || E'\n';

  raise exception '%', v_msg || 'migi_rollback（這是故意的，資料都沒有留下）';
end $$;
