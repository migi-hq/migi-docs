-- ============================================================
-- 2026-12-25 行為測試：稅務行事曆（先跑過 2026-12-25_稅務行事曆.sql 才能跑這份）
-- 🔴 要在 Supabase Dashboard 跑；整段做完就 raise，**一列都不會留下**（跑完看到紅色的錯誤訊息是正常的，結果就寫在訊息裡）
-- ============================================================
do $$
declare
  v_msg text := E'\n';
  v_s uuid := '22222222-2222-2222-2222-222222222222';
  v_org uuid; v_owner uuid; v_r jsonb; v_x jsonb; v_key text; v_n int; v_m int;
  v_today date := (now() at time zone 'Asia/Taipei')::date;
begin
  select org_id into v_org from stores where id = v_s;
  select auth_uid into v_owner from staff where role = 'owner' and deleted_at is null and auth_uid is not null order by created_at limit 1;
  if v_owner is null then raise exception '🔴 找不到執行長的身分'; end if;

  perform set_config('request.jwt.claims', '{}', true);
  v_r := public.admin_tax_tx(v_s); v_x := public.admin_tax_settings_tx(v_s, 'bill', true, true);
  v_msg := v_msg || case when v_r->>'reason' = 'forbidden' and v_x->>'reason' = 'forbidden' then '✅' else '🔴' end || ' ⓪ 沒登入看不到、改不了' || E'\n';
  perform set_config('request.jwt.claims', json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);

  v_r := public.admin_tax_tx(v_s);
  select count(*) filter (where i->>'kind' in ('tax', 'nhi', 'form', 'nform')), count(*) into v_n, v_m from jsonb_array_elements(v_r->'items') i;
  v_msg := v_msg || case when v_n = v_m and v_n >= 8 and v_r->'settings' = '{"vat":"none","wages":false,"income":false}'::jsonb then '✅' else '🔴' end || ' ① 自由店只有房東那幾項：' || coalesce(v_m, 0) || ' 項' || E'\n';

  v_key := (select i->>'key' from jsonb_array_elements(v_r->'items') i where i->>'kind' = 'tax' order by i->>'due' limit 1);
  v_x := public.admin_tax_done_tx(v_s, v_key, v_today, null);
  v_msg := v_msg || case when v_x->>'reason' = 'bad_amount' then '✅' else '🔴' end || ' ② 沒填金額不能標記：' || coalesce(v_x->>'message', v_x::text) || E'\n';
  v_x := public.admin_tax_done_tx(v_s, v_key, v_today + 1, 3982);
  v_msg := v_msg || case when v_x->>'reason' = 'bad_date' then '✅' else '🔴' end || ' ② 不能填未來：' || coalesce(v_x->>'message', v_x::text) || E'\n';
  v_x := public.admin_tax_done_tx(v_s, 'tax:亂打的', v_today, 100);
  v_msg := v_msg || case when v_x->>'reason' = 'not_found' then '✅' else '🔴' end || ' ② 不存在的項目擋下' || E'\n';

  select count(*) into v_n from public._cash_events(v_org, v_today + 60) where name like '代扣所得稅%';
  v_x := public.admin_tax_done_tx(v_s, v_key, v_today, 3982);
  select count(*) into v_m from public._cash_events(v_org, v_today + 60) where name like '代扣所得稅%';
  v_msg := v_msg || case when (v_x->>'ok')::boolean and v_m = v_n - 1 then '✅' else '🔴' end || ' ③ 標記已繳，現金預估少列一筆：' || v_n || ' → ' || v_m || E'\n';
  select i into v_x from jsonb_array_elements(public.admin_tax_tx(v_s)->'items') i where i->>'key' = v_key;
  v_msg := v_msg || case when v_x->>'done' = v_today::text and (v_x->>'paid')::int = 3982 and v_x->>'by' is not null then '✅' else '🔴' end || ' ③ 記下日期、金額與誰按的' || E'\n';
  perform public.admin_tax_done_tx(v_s, v_key, null, null);
  v_msg := v_msg || case when not exists (select 1 from tax_records where store_id = v_s and key = v_key) then '✅' else '🔴' end || ' ③ 改回還沒繳' || E'\n';

  perform public.admin_tax_settings_tx(v_s, 'bill', true, true);
  select count(*) filter (where i->>'kind' = 'vat_bill'), count(*) filter (where i->>'kind' = 'form' and (i->'detail'->>'wages')::bigint > 0) into v_n, v_m
    from jsonb_array_elements(public.admin_tax_tx(v_s)->'items') i;
  v_msg := v_msg || case when v_n >= 1 and v_m = 1 then '✅' else '🔴' end || ' ④ 打開設定：繳款書 ' || v_n || ' 期、扣繳憑單帶出員工薪資' || E'\n';
  perform public.admin_tax_settings_tx(v_s, 'self', false, false);
  select count(*) filter (where i->>'kind' = 'vat_self'), count(*) filter (where i->>'kind' = 'vat_bill') into v_n, v_m from jsonb_array_elements(public.admin_tax_tx(v_s)->'items') i;
  v_msg := v_msg || case when v_n >= 2 and v_m = 0 then '✅' else '🔴' end || ' ④ 改成兩個月報一次：' || v_n || ' 期' || E'\n';
  perform public.admin_tax_settings_tx(v_s, 'none', false, false);
  select count(*) into v_n from jsonb_array_elements(public.admin_tax_tx(v_s)->'items') i where i->>'kind' like 'vat%';
  v_msg := v_msg || case when v_n = 0 then '✅' else '🔴' end || ' ④ 關掉就不排' || E'\n';

  v_x := public.admin_tax_file_add_tx(v_s, v_key, v_org::text || '/contracts/x/a.pdf', 'a');
  v_msg := v_msg || case when v_x->>'reason' = 'bad_path' then '✅' else '🔴' end || ' ⑤ 放錯位置的檔案擋下' || E'\n';
  v_x := public.admin_tax_file_add_tx(v_s, v_key, v_org::text || '/tax/' || v_s::text || '/a.pdf', '繳款書');
  v_msg := v_msg || case when (v_x->>'ok')::boolean and public._asset_file_ok(v_org::text || '/tax/' || v_s::text || '/a.pdf', true) then '✅' else '🔴' end || ' ⑤ 附得上繳款書' || E'\n';

  v_r := public.admin_home_tx(v_s, 'week');
  v_msg := v_msg || case when (v_r->>'ok')::boolean and v_r->'todo'->'tax'->>'n' is not null then '✅' else '🔴' end || ' ⑥ 首頁回傳：' || coalesce((v_r->'todo'->'tax')::text, '沒有') || E'\n';

  raise exception 'migi_rollback（這是正常的，資料都沒有留下）%', v_msg;
end $$;
