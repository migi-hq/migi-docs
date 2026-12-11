-- ============================================================
-- 2026-12-11 行為測試：供應商資料擴充（存、讀、擋牆、店長看不到匯款帳戶、進貨單的憑證照供應商設定）
-- 在 Dashboard 跑（要切身分）；整段最後 raise migi_rollback，一筆都不留
-- 先跑 sql/pending/2026-12-11_供應商資料擴充.sql
-- ============================================================
do $$
declare
  v_org   uuid := (select id from orgs order by created_at limit 1);
  v_s01   uuid := '22222222-2222-2222-2222-222222222222';
  v_today date := (now() at time zone 'Asia/Taipei')::date;
  v_mem   uuid;
  v_mem2  uuid;
  v_line  text := 'Utestsup' || replace(gen_random_uuid()::text, '-', '');
  v_line2 text := 'Utestsupmgr' || replace(gen_random_uuid()::text, '-', '');
  v_hq    text;
  v_mgr   text;
  v_sup   uuid;
  v_sup2  uuid;
  v_rc    uuid;
  r       jsonb;
  x       jsonb;
  v_msg   text := '';
  v_exp   text := 'cogs_food';
  v_full  jsonb := jsonb_build_object(
    'name', '測試擴充冷凍行', 'full_name', '測試擴充冷凍食品股份有限公司', 'tax_id', '2209-9131', 'contact', '王先生', 'phone', '07-1234567',
    'line_id', '@testfrozen', 'address', '高雄市前鎮區測試路 1 號', 'order_via', 'line', 'delivery_days', jsonb_build_array(5, 2, 2),
    'lead_days', 2, 'min_order', 3000, 'pay_terms', 'monthly', 'pay_methods', jsonb_build_array('transfer', 'cash', 'cash'),
    'bank_name', '測試銀行', 'bank_branch', '前鎮分行', 'bank_account', '123 456 789012', 'bank_holder', '測試擴充冷凍食品股份有限公司',
    'voucher', 'receipt', 'note', '過年前要提早叫', 'active', true);
begin
  insert into members (org_id, display_name, line_user_id, is_test) values (v_org, '供應商測試總部', v_line, true) returning id into v_mem;
  insert into staff (org_id, name, role, store_id, member_id) values (v_org, '供應商測試總部', 'hq', null, v_mem);
  insert into members (org_id, display_name, line_user_id, is_test) values (v_org, '供應商測試主管', v_line2, true) returning id into v_mem2;   -- 暱稱不可以含「店長」
  insert into staff (org_id, name, role, store_id, member_id) values (v_org, '供應商測試店長', 'manager', v_s01, v_mem2);
  v_hq  := json_build_object('sub', gen_random_uuid(), 'role', 'authenticated', 'app_metadata', json_build_object('line_user_id', v_line))::text;
  v_mgr := json_build_object('sub', gen_random_uuid(), 'role', 'authenticated', 'app_metadata', json_build_object('line_user_id', v_line2))::text;

  perform set_config('request.jwt.claims', v_hq, true);
  r := public.admin_inv_supplier_save_tx(null, v_full);
  v_sup := (r->>'id')::uuid;
  select to_jsonb(s) into x from inv_suppliers s where s.id = v_sup;
  v_msg := v_msg || case when (r->>'ok')::boolean and (r->>'created')::boolean and x->>'tax_id' = '22099131' and x->>'full_name' like '測試擴充%'
                          and x->'delivery_days' = '[2, 5]'::jsonb and (x->>'pay_days')::int = 30 and x->>'bank_account' = '123456789012'
                          and x->>'voucher' = 'receipt' and (x->>'min_order')::int = 3000 and x->>'order_via' = 'line'
                          and x->'pay_methods' = '["cash", "transfer"]'::jsonb
                         then '✅' else '🔴 ' || coalesce(x::text, r::text) end
           || ' ① 新增：統編去掉橫線、送貨日排好去重（週二、週五）、月結沒填天數算 30、帳號去空白、付款方式現金與匯款都勾' || E'\n';

  -- 擋牆
  v_msg := v_msg || case when (public.admin_inv_supplier_save_tx(v_sup, v_full || jsonb_build_object('tax_id', '22099132')))->>'reason' = 'bad_tax_id'
                          and (public.admin_inv_supplier_save_tx(v_sup, v_full || jsonb_build_object('tax_id', '1234567')))->>'reason' = 'bad_tax_id'
                          and (public.admin_inv_supplier_save_tx(v_sup, v_full || jsonb_build_object('delivery_days', jsonb_build_array(7))))->>'reason' = 'bad_days'
                          and (public.admin_inv_supplier_save_tx(v_sup, v_full || jsonb_build_object('pay_terms', 'weekly')))->>'reason' = 'bad_pay_terms'
                          and (public.admin_inv_supplier_save_tx(v_sup, v_full || jsonb_build_object('pay_days', 0)))->>'reason' = 'bad_pay_days'
                          and (public.admin_inv_supplier_save_tx(v_sup, v_full || jsonb_build_object('min_order', -1)))->>'reason' = 'bad_min'
                          and (public.admin_inv_supplier_save_tx(v_sup, v_full || jsonb_build_object('voucher', 'xx')))->>'reason' = 'bad_voucher'
                          and (public.admin_inv_supplier_save_tx(v_sup, v_full || jsonb_build_object('pay_methods', jsonb_build_array('cash', 'card'))))->>'reason' = 'bad_pay_method'
                          and (public.admin_inv_supplier_save_tx(null, v_full))->>'reason' = 'dup_name'
                          and (select tax_id from inv_suppliers where id = v_sup) = '22099131'
                         then '✅' else '🔴' end || ' ② 統編錯一碼或少一碼、送貨日 7、不認得的付款條件與憑證、月結 0 天、最低訂購負的、同名，都擋下；原本的資料沒被改到' || E'\n';

  -- 改成當場付清 ⇒ 月結天數清掉；統編清空可以；付款方式全部取消可以；舊版前端送的 cod 與單一個 pay_method 照樣收
  r := public.admin_inv_supplier_save_tx(v_sup, v_full || jsonb_build_object('pay_terms', 'on_receipt', 'pay_days', 45, 'tax_id', '', 'pay_methods', '[]'::jsonb));
  select to_jsonb(s) into x from inv_suppliers s where s.id = v_sup;
  v_msg := v_msg || case when (r->>'ok')::boolean and x->>'pay_terms' = 'on_receipt' and x->>'pay_days' is null and x->>'tax_id' is null and x->>'pay_methods' is null
                         then '✅' else '🔴 ' || coalesce(x::text, r::text) end
           || ' ③ 改成當場付清 ⇒ 月結天數清掉；統編、付款方式可以清空' || E'\n';
  r := public.admin_inv_supplier_save_tx(v_sup, (v_full - 'pay_methods') || jsonb_build_object('pay_terms', 'cod', 'pay_method', 'transfer', 'tax_id', ''));
  select to_jsonb(s) into x from inv_suppliers s where s.id = v_sup;
  v_msg := v_msg || case when (r->>'ok')::boolean and x->>'pay_terms' = 'on_receipt' and x->'pay_methods' = '["transfer"]'::jsonb
                         then '✅' else '🔴 ' || coalesce(x::text, r::text) end
           || ' ③b 舊版前端送的「貨到付款」與單一個付款方式照樣收（記成當場付清、匯款）' || E'\n';
  r := public.admin_inv_supplier_save_tx(null, jsonb_build_object('name', '測試擴充只有名字'));
  v_sup2 := (r->>'id')::uuid;
  v_msg := v_msg || case when (r->>'ok')::boolean and (select is_active and tax_id is null and delivery_days is null from inv_suppliers where id = v_sup2)
                         then '✅' else '🔴 ' || r::text end || ' ④ 只填名稱也能建（其他都選填）' || E'\n';

  -- 總覽：總部看得到新欄位與匯款帳戶
  r := public.admin_inv_overview_tx(v_s01);
  select e into x from jsonb_array_elements(r->'suppliers') e where e->>'id' = v_sup::text;
  v_msg := v_msg || case when x->>'full_name' like '測試擴充%' and x->'delivery_days' = '[2, 5]'::jsonb and (x->>'min_order')::int = 3000
                          and x->'bank'->>'account' = '123456789012' and x->>'voucher' = 'receipt'
                         then '✅' else '🔴 ' || coalesce(x::text, '沒有那一家') end || ' ⑤ 總覽：總部看得到新欄位與匯款帳戶' || E'\n';

  -- 進貨單的憑證：沒打發票號碼 ⇒ 照供應商的「收據」；有打 ⇒ 統一發票
  r := public.admin_inv_receipt_post_tx(v_s01, v_sup, v_today, null, null,
         jsonb_build_array(jsonb_build_object('kind', 'expense', 'category_code', v_exp, 'amount', 500, 'note', '測試擴充青菜')));
  v_rc := (r->>'id')::uuid;
  v_msg := v_msg || case when (r->>'ok')::boolean and (select voucher from fin_entries where receipt_id = v_rc) = 'receipt' then '✅' else '🔴 ' || r::text end
           || ' ⑥ 沒打發票號碼 ⇒ 每月費用那一筆照供應商設定記「收據」' || E'\n';
  r := public.admin_inv_receipt_post_tx(v_s01, v_sup, v_today, 'AB12345678', null,
         jsonb_build_array(jsonb_build_object('kind', 'expense', 'category_code', v_exp, 'amount', 500, 'note', '測試擴充青菜')));
  v_rc := (r->>'id')::uuid;
  v_msg := v_msg || case when (select voucher from fin_entries where receipt_id = v_rc) = 'invoice' then '✅' else '🔴 ' || r::text end
           || ' ⑦ 有打發票號碼 ⇒ 統一發票' || E'\n';
  r := public.admin_inv_receipt_post_tx(v_s01, v_sup2, v_today, null, null,
         jsonb_build_array(jsonb_build_object('kind', 'expense', 'category_code', v_exp, 'amount', 500, 'note', '測試擴充青菜')));
  v_rc := (r->>'id')::uuid;
  v_msg := v_msg || case when (r->>'ok')::boolean and (select voucher from fin_entries where receipt_id = v_rc) is null then '✅' else '🔴 ' || r::text end
           || ' ⑧ 供應商沒設憑證、也沒打號碼 ⇒ 留空（還缺憑證）' || E'\n';

  -- 店長：看得到供應商與叫貨資訊，看不到匯款帳戶，也不能改
  perform set_config('request.jwt.claims', v_mgr, true);
  r := public.admin_inv_overview_tx(v_s01);
  select e into x from jsonb_array_elements(r->'suppliers') e where e->>'id' = v_sup::text;
  v_msg := v_msg || case when (x->>'min_order')::int = 3000 and x->'delivery_days' = '[2, 5]'::jsonb and (x->'bank' is null or x->'bank' = 'null'::jsonb)
                          and (public.admin_inv_supplier_save_tx(v_sup, v_full))->>'reason' = 'forbidden'
                         then '✅' else '🔴 ' || coalesce(x::text, '沒有那一家') end || ' ⑨ 店長：看得到送貨日與最低訂購，看不到匯款帳戶，也改不了' || E'\n';

  raise exception 'migi_rollback';
exception when others then
  perform set_config('migi.t', case when sqlerrm = 'migi_rollback' then v_msg else '🔴 中途出錯：' || sqlerrm || E'\n' || v_msg end, true);
end $$;
select coalesce(nullif(current_setting('migi.t', true), ''), '🔴 沒有訊息') as "驗供應商資料擴充";
