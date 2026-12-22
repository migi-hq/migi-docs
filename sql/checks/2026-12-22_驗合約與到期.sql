-- ============================================================
-- 2026-12-22 行為測試：合約與到期（配 sql/applied/2026-12-22_合約與到期.sql，先跑那一份）
-- 🔴 要在 Supabase Dashboard 跑（唯讀 MCP 寫不進去）；整段做完就 raise migi_rollback，
--   **一列都不會留下**（硬規則 1：故意不要提交的那一種才用 raise）
-- 用執行長的身分叫後台函式，跟按畫面上的按鈕走同一條路；再換成一般客人確認全部被擋
-- ============================================================
do $$
declare
  v_msg text := '';
  v_today date := (now() at time zone 'Asia/Taipei')::date;
  v_store uuid := '22222222-2222-2222-2222-222222222222';   -- MAYU 高雄自由店
  v_org uuid; v_owner uuid; v_guest uuid; v_r jsonb; v_id uuid; v_id2 uuid; v_file uuid; v_path text; v_n0 int; v_n1 int;
begin
  select org_id into v_org from stores where id = v_store;
  select auth_uid into v_owner from staff where role = 'owner' and deleted_at is null and auth_uid is not null order by created_at limit 1;
  select u.id into v_guest from auth.users u where u.email like 'test0%@migi.invalid' and not exists (select 1 from staff s where s.auth_uid = u.id) order by u.email limit 1;
  if v_org is null or v_owner is null or v_guest is null then
    raise exception '🔴 樣本不齊：門市 % 執行長 % 客人 %', v_org, v_owner, v_guest;
  end if;
  perform set_config('request.jwt.claims', json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  v_n0 := (public.admin_home_tx(v_store) #>> '{todo,contracts,n}')::int;

  -- ① 新增：100 天後到期、要提前 60 天通知 ⇒ 40 天後要處理
  v_r := public.admin_contract_save_tx(null, jsonb_build_object('kind', 'lease', 'name', '測試店租約', 'party', '房東', 'store_id', v_store,
           'start_on', v_today - 265, 'end_on', v_today + 100, 'notice_days', 60, 'amount', 39822, 'per', 'month', 'deposit', 105000, 'owner_id', '', 'note', '', 'active', true));
  v_id := (v_r->>'id')::uuid;
  v_msg := v_msg || case when (v_r->>'ok')::boolean and (select due_on = v_today + 40 and deposit = 105000 from contracts where id = v_id) then '✅' else '🔴' end
        || ' ① 新增店租約，要處理的日子是到期日往前推 60 天：' || v_r::text || E'\n';

  -- ② 首頁多一份；沒填到期日的、還很久的不算
  v_r := public.admin_contract_save_tx(null, jsonb_build_object('kind', 'other', 'name', '測試沒到期日', 'store_id', v_store, 'active', true));
  v_r := public.admin_contract_save_tx(null, jsonb_build_object('kind', 'insurance', 'name', '測試還很久', 'store_id', v_store, 'end_on', v_today + 300, 'active', true));
  v_id2 := (v_r->>'id')::uuid;
  v_n1 := (public.admin_home_tx(v_store) #>> '{todo,contracts,n}')::int;
  v_msg := v_msg || case when v_n1 = v_n0 + 1 then '✅' else '🔴' end || ' ② 首頁「要處理的事」只多快到的那一份（' || v_n0 || ' → ' || v_n1 || '）' || E'\n';

  -- ③ 讀整頁：三份都在、天數算對
  v_r := public.admin_contracts_tx();
  v_msg := v_msg || coalesce((select case when (i->>'left')::int = 40 and (i->>'end_left')::int = 100 then '✅' else '🔴' end || ' ③ 清單讀得到，剩 ' || (i->>'left') || ' 天要處理、' || (i->>'end_left') || ' 天到期'
                                from jsonb_array_elements(v_r->'items') i where i->>'id' = v_id::text), '🔴 ③ 清單裡找不到剛新增的') || E'\n';

  -- ④ 該擋的
  v_msg := v_msg || case when public.admin_contract_save_tx(null, '{"kind":"lease","name":" "}')->>'reason' = 'no_name'
      and public.admin_contract_save_tx(null, '{"kind":"xx","name":"a"}')->>'reason' = 'bad_kind'
      and public.admin_contract_save_tx(null, '{"kind":"lease","name":"a","start_on":"2026-05-01","end_on":"2026-04-01"}')->>'reason' = 'bad_dates'
      and public.admin_contract_save_tx(null, '{"kind":"lease","name":"a","notice_days":30}')->>'reason' = 'no_end'
      and public.admin_contract_save_tx(null, '{"kind":"lease","name":"a","amount":0}')->>'reason' = 'bad_amount'
      then '✅' else '🔴' end || ' ④ 沒名稱、種類不對、日期顛倒、沒到期日卻要提前通知、金額 0 都擋下' || E'\n';

  -- ⑤ 續約：舊的一期留下來；再按一次同樣的不會多留
  v_r := public.admin_contract_renew_tx(v_id, jsonb_build_object('start_on', v_today + 101, 'end_on', v_today + 465, 'amount', 41000));
  v_msg := v_msg || case when (v_r->>'ok')::boolean and (select end_on = v_today + 465 and amount = 41000 and due_on = v_today + 405 from contracts where id = v_id)
                          and (select count(*) = 1 and min(end_on) = v_today + 100 and min(amount) = 39822 from contract_terms where contract_id = v_id) then '✅' else '🔴' end
        || ' ⑤ 登記續約，上一期留在歷次期限' || E'\n';
  v_r := public.admin_contract_renew_tx(v_id, jsonb_build_object('start_on', v_today + 101, 'end_on', v_today + 465, 'amount', 41000));
  v_msg := v_msg || case when v_r->>'reason' = 'not_later' and (select count(*) from contract_terms where contract_id = v_id) = 1 then '✅' else '🔴' end || ' ⑤ 按第二次被擋，沒有多留一期' || E'\n';
  v_msg := v_msg || case when (public.admin_home_tx(v_store) #>> '{todo,contracts,n}')::int = v_n0 then '✅' else '🔴' end || ' ⑤ 續約之後首頁不再提醒' || E'\n';

  -- ⑥ 檔案：自己的合約可以，別的路徑不行
  v_path := v_org || '/contracts/' || v_id || '/a.pdf';
  v_r := public.admin_contract_file_add_tx(v_id, v_path, '店租約.pdf'); v_file := (v_r->>'id')::uuid;
  v_msg := v_msg || case when (v_r->>'ok')::boolean and public._asset_file_ok(v_path, true) and public._asset_file_ok(v_path, false) then '✅' else '🔴' end || ' ⑥ 附檔案，執行長傳得上去、看得到' || E'\n';
  v_msg := v_msg || case when public.admin_contract_file_add_tx(v_id, v_org || '/contracts/' || v_id2 || '/a.pdf', 'x')->>'reason' = 'bad_path'
                          and not public._asset_file_ok(v_org || '/contracts/' || gen_random_uuid() || '/a.pdf', true) then '✅' else '🔴' end || ' ⑥ 別份合約的路徑、不存在的合約都擋下' || E'\n';
  v_r := public.admin_contract_file_delete_tx(v_file);
  v_msg := v_msg || case when v_r->>'path' = v_path then '✅' else '🔴' end || ' ⑥ 刪除檔案，回傳要清掉的路徑' || E'\n';

  -- ⑦ 刪除合約：清單看不到，檔案路徑還給前端、而且還刪得掉
  v_r := public.admin_contract_file_add_tx(v_id, v_path || '2', '再附一次');
  v_r := public.admin_contract_delete_tx(v_id);
  v_msg := v_msg || case when v_r->'paths' = jsonb_build_array(v_path || '2') and public._asset_file_ok(v_path || '2', true)
                          and not exists (select 1 from jsonb_array_elements(public.admin_contracts_tx()->'items') i where i->>'id' = v_id::text) then '✅' else '🔴' end
        || ' ⑦ 刪除合約，清單拿掉、檔案跟著清得掉' || E'\n';
  v_msg := v_msg || case when public.admin_contract_save_tx(v_id, '{"kind":"lease","name":"a"}')->>'reason' = 'not_found' then '✅' else '🔴' end || ' ⑦ 刪掉之後改不了' || E'\n';

  -- ⑧ 一般客人：全部被擋
  perform set_config('request.jwt.claims', (select json_build_object('sub', u.id, 'role', 'authenticated', 'app_metadata', u.raw_app_meta_data)::text from auth.users u where u.id = v_guest), true);
  v_msg := v_msg || case when public.admin_contracts_tx()->>'reason' = 'forbidden' and public.admin_contract_save_tx(null, '{"kind":"lease","name":"a"}')->>'reason' = 'forbidden'
      and public.admin_contract_renew_tx(v_id2, '{}')->>'reason' = 'forbidden' and public.admin_contract_delete_tx(v_id2)->>'reason' = 'forbidden'
      and public.admin_contract_file_add_tx(v_id2, 'x', 'x')->>'reason' = 'forbidden' and public.admin_contract_file_delete_tx(v_file)->>'reason' = 'forbidden'
      and not coalesce(public._asset_file_ok(v_org || '/contracts/' || v_id2 || '/a.pdf', false), false)
      then '✅' else '🔴' end || ' ⑧ 一般客人：看、改、續約、刪除、檔案全部被擋' || E'\n';

  raise exception 'migi_rollback';
exception when others then
  if sqlerrm = 'migi_rollback' then
    perform set_config('migi.t', v_msg, true);
  else
    perform set_config('migi.t', v_msg || '🔴 中途出錯：' || sqlerrm, true);
  end if;
end $$;
select coalesce(nullif(current_setting('migi.t', true), ''), '🔴 沒有訊息') as "行為測試（全部回滾）";
