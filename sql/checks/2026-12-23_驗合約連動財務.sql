-- ============================================================
-- 2026-12-23 行為測試：合約連動財務（先跑過 2026-12-23_合約連動財務.sql 才能跑這份）
-- 🔴 要在 Supabase Dashboard 跑；整段做完就 raise migi_rollback，**一列都不會留下**
--   （跑完看到紅色的錯誤訊息是正常的，結果就寫在訊息裡）
-- 用執行長的身分叫後台的函式，跟按畫面上的按鈕走同一條路
-- ============================================================
do $$
declare
  v_msg text := E'\n';
  v_free uuid := '22222222-2222-2222-2222-222222222222';   -- 自由店（真的兩份合約）
  v_store uuid;                                            -- 前鎮店（造一份測試合約）
  v_org uuid; v_owner uuid; v_r jsonb; v_c uuid; v_e uuid; v_n int; v_m int; v_dep uuid;
  v_today date := (now() at time zone 'Asia/Taipei')::date;
  m1 date := (date_trunc('month', (now() at time zone 'Asia/Taipei')::date) + interval '1 month')::date;
  m2 date := (date_trunc('month', (now() at time zone 'Asia/Taipei')::date) + interval '2 months')::date;
  m3 date := (date_trunc('month', (now() at time zone 'Asia/Taipei')::date) + interval '3 months')::date;
  v_p jsonb; v_x record;
begin
  select org_id into v_org from stores where id = v_free;
  select id into v_store from stores where org_id = v_org and code = 'S02';
  select auth_uid into v_owner from staff where role = 'owner' and deleted_at is null and auth_uid is not null order by created_at limit 1;
  select deposit_entry_id into v_dep from contracts where org_id = v_org and name = '自由店店面租約' and deleted_at is null;
  if v_org is null or v_store is null or v_owner is null or v_dep is null then raise exception '🔴 樣本不齊：% % % %', v_org, v_store, v_owner, v_dep; end if;
  v_p := jsonb_build_object('kind', 'lease', 'name', '測試店面租約', 'party', '自由店房東', 'store_id', v_store, 'amount', 39822, 'per', 'month',
                            'auto', true, 'pay_day', 1, 'category', 'occ_rent', 'withhold', true, 'active', true);

  -- ⓪ 沒有登入 ⇒ 擋
  perform set_config('request.jwt.claims', '{}', true);
  v_r := public.admin_contract_save_tx(null, v_p);
  v_msg := v_msg || case when v_r->>'reason' = 'forbidden' then '✅' else '🔴' end || ' ⓪ 沒登入不能存合約' || E'\n';
  perform set_config('request.jwt.claims', json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);

  -- ① 建一份
  v_r := public.admin_contract_save_tx(null, v_p);
  v_c := (v_r->>'id')::uuid;
  v_msg := v_msg || case when v_c is not null and (select auto and auto_from = v_today and withhold from contracts where id = v_c) then '✅' else '🔴' end || ' ① 建合約：' || v_r::text || E'\n';

  -- ② 名單上沒有的對象、別份合約用掉的押金 ⇒ 擋
  v_r := public.admin_contract_save_tx(null, v_p || '{"party":"名單上沒有這個人"}');
  v_msg := v_msg || case when v_r->>'reason' = 'no_supplier' then '✅' else '🔴' end || ' ② 對象要在名單上：' || coalesce(v_r->>'message', v_r::text) || E'\n';
  v_r := public.admin_contract_save_tx(null, v_p || jsonb_build_object('store_id', v_free, 'deposit_entry', v_dep));
  v_msg := v_msg || case when v_r->>'reason' = 'deposit_used' then '✅' else '🔴' end || ' ② 押金只能連一份：' || coalesce(v_r->>'message', v_r::text) || E'\n';

  -- ③ 今天不該記（下個月 1 號才到）；到了下個月 1 號記一筆，再跑一次不會多
  perform public._contract_post(v_today);
  select count(*) into v_n from fin_entries where contract_id = v_c;
  perform public._contract_post(m1); perform public._contract_post(m1);
  select count(*) into v_m from fin_entries where contract_id = v_c;
  select * into v_x from fin_entries where contract_id = v_c;
  v_msg := v_msg || case when v_n = 0 and v_m = 1 and v_x.entry_date = m1 and v_x.amount = 39822 and v_x.supplier_id is not null
                              and v_x.memo = '房東實拿 35,000、代扣所得稅 3,982、補充保費 840' then '✅' else '🔴' end
        || ' ③ 到那一天才記、只記一次：' || v_n || ' → ' || v_m || '｜' || coalesce(v_x.note, '') || '｜' || coalesce(v_x.memo, '沒有備註') || E'\n';
  v_e := v_x.id;

  -- ④ 自由店真的兩份：下個月 1 號店租、月底加盟月費，各一筆；12 月的加盟月費 12/31 記一筆
  perform public._contract_post(public._month_day(m1, 31));
  select count(*) filter (where e.category_code = 'occ_rent' and e.amount = 39822 and e.entry_date = m1),
         count(*) filter (where e.category_code = 'adm_royalty' and e.amount = 14000 and e.entry_date = public._month_day(m1, 31)) into v_n, v_m
    from fin_entries e where e.store_id = v_free and e.deleted_at is null and e.entry_date >= m1 and e.entry_date < m2;
  perform public._fin_carry(v_free, m1);
  v_msg := v_msg || case when v_n = 1 and v_m = 1 and (select count(*) from fin_entries where store_id = v_free and deleted_at is null and entry_date >= m1 and category_code in ('occ_rent', 'adm_royalty')) = 2
                              and (select count(*) from fin_entries where store_id = v_free and deleted_at is null and category_code = 'adm_royalty' and contract_month = date '2026-12-01' and entry_date = date '2026-12-31' and amount = 14000) = 1
                         then '✅' else '🔴' end || ' ④ 自由店下個月：店租 ' || v_n || ' 筆、加盟月費 ' || v_m || ' 筆，每月固定沒有再帶一次' || E'\n';

  -- ⑤ 費用明細：標出合約、算每月固定、改不了也刪不掉
  select x into v_r from jsonb_array_elements(public.admin_fin_range_tx(v_store, m1, m1)->'expenses') x where x->>'id' = v_e::text;
  v_msg := v_msg || case when v_r->'doc'->>'kind' = 'contract' and v_r->'doc'->>'id' = v_c::text and (v_r->>'series')::boolean and v_r->>'supplier' = '自由店房東' then '✅' else '🔴' end || ' ⑤ 費用明細標「' || coalesce(v_r->'doc'->>'doc_no', '沒有') || '」' || E'\n';
  v_r := public.admin_fin_save_entry_tx(v_e, v_store, v_today, 'occ_rent', 1, '亂改');
  v_msg := v_msg || case when v_r->>'reason' = 'from_contract' then '✅' else '🔴' end || ' ⑤ 不能改：' || coalesce(v_r->>'message', v_r::text) || E'\n';
  v_r := public.admin_fin_delete_entry_tx(v_e);
  v_msg := v_msg || case when v_r->>'reason' = 'from_contract' then '✅' else '🔴' end || ' ⑤ 不能刪：' || coalesce(v_r->>'message', v_r::text) || E'\n';

  -- ⑥ 這個月沒付 ⇒ 拿掉，而且不會再長回來
  v_r := public.admin_contract_pay_delete_tx(v_e);
  perform public._contract_post(m1);
  v_msg := v_msg || case when (v_r->>'ok')::boolean and not exists (select 1 from fin_entries where contract_id = v_c and deleted_at is null) then '✅' else '🔴' end || ' ⑥ 拿掉之後不會再記' || E'\n';
  v_r := public.admin_contract_pay_delete_tx((select id from fin_entries where contract_id is not null and source = 'import' limit 1));
  v_msg := v_msg || case when v_r->>'reason' = 'not_found' then '✅' else '🔴' end || ' ⑥ 以前手動記的不能從合約拿掉' || E'\n';

  -- ⑦ 那個月已經手動記了同一筆 ⇒ 掛上合約，不重複記
  insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note, source)
  values (v_org, v_store, m2 + 4, 'expense', 'occ_rent', 40000, extract(year from m2)::int || '年' || extract(month from m2)::int || '月店租', 'manual') returning id into v_e;
  perform public._contract_post(m2 + 4);
  v_msg := v_msg || case when (select count(*) from fin_entries where contract_id = v_c and contract_month = m2) = 1 and (select contract_id = v_c from fin_entries where id = v_e) then '✅' else '🔴' end || ' ⑦ 已經手動記過的只掛上，不重複' || E'\n';

  -- ⑧ 到期就停；登記續約填新金額 ⇒ 照新的記
  v_r := public.admin_contract_save_tx(v_c, v_p || jsonb_build_object('start_on', v_today - 300, 'end_on', m3 - 1));
  perform public._contract_post(m3);
  select count(*) into v_n from fin_entries where contract_id = v_c and contract_month = m3;
  v_r := public.admin_contract_renew_tx(v_c, jsonb_build_object('start_on', m3, 'end_on', m3 + 700, 'amount', 45511));
  perform public._contract_post(m3);
  v_msg := v_msg || case when v_n = 0 and exists (select 1 from fin_entries where contract_id = v_c and contract_month = m3 and amount = 45511 and memo like '房東實拿 40,000、%') then '✅' else '🔴' end
        || ' ⑧ 到期停記（' || v_n || ' 筆）、續約後照新金額：' || coalesce((select amount || '｜' || memo from fin_entries where contract_id = v_c and contract_month = m3), '沒記') || E'\n';

  -- ⑨ 舊畫面送來的（沒有自動記帳那幾格）⇒ 原本的設定不動
  v_r := public.admin_contract_save_tx(v_c, jsonb_build_object('kind', 'lease', 'name', '測試店面租約', 'party', '自由店房東', 'store_id', v_store, 'amount', 45511, 'per', 'month', 'active', true));
  v_msg := v_msg || case when (select auto and withhold and pay_day = 1 and supplier_id is not null from contracts where id = v_c) then '✅' else '🔴' end || ' ⑨ 舊畫面存檔不會關掉自動記帳' || E'\n';

  -- ⑩ 沒有到期日
  v_r := public.admin_contract_save_tx(v_c, v_p || jsonb_build_object('open_end', true, 'end_on', m3, 'notice_days', 60));
  v_msg := v_msg || case when (select open_end and end_on is null and notice_days is null from contracts where id = v_c) then '✅' else '🔴' end || ' ⑩ 勾沒有到期日就清掉到期日與通知天數' || E'\n';

  -- ⑪ 公司房東不扣；金額小的不扣
  v_msg := v_msg || case when (select (tax, nhi, net) = (0, 0, 19000) from public._rent_split(19000)) and (select (tax, nhi) = (2275, 480) from public._rent_split(22755)) then '✅' else '🔴' end || ' ⑪ 代扣門檻' || E'\n';

  -- ⑫ 現金預估：店租拆成房東實拿、代扣所得稅、補充保費
  select string_agg(to_char(x.on_date, 'MM/DD') || ' ' || x.name || ' ' || x.amount, '、' order by x.on_date), count(*) filter (where x.amount in (-35000, -3982, -840))
    into v_x from public._cash_events(v_org, m2 + 40) x where x.name ~ '店租|加盟月費';
  v_msg := v_msg || case when (select count(*) from public._cash_events(v_org, m3 + 40) x where x.name ~ '店租' and x.amount in (-35000, -3982, -840)) >= 3 then '✅' else '🔴' end || ' ⑫ 現金預估：' || coalesce(v_x::text, '沒有') || E'\n';

  -- ⑬ 結束、押金還沒拿回 ⇒ 首頁列出來；勾了拿回來就不列
  v_n := (public.admin_home_tx(null, 'week')->'todo'->'contracts'->>'n')::int;
  update contracts set is_active = false where name = '自由店店面租約' and org_id = v_org;
  v_m := (public.admin_home_tx(null, 'week')->'todo'->'contracts'->>'n')::int;
  update contracts set deposit_back = true where name = '自由店店面租約' and org_id = v_org;
  v_msg := v_msg || case when v_m = v_n + 1 and (public.admin_home_tx(null, 'week')->'todo'->'contracts'->>'n')::int = v_n then '✅' else '🔴' end || ' ⑬ 首頁提醒押金還沒拿回：' || v_n || ' → ' || v_m || ' → ' || v_n || E'\n';

  -- ⑭ 合約刪掉之後，記過的那幾筆就能在費用明細改
  select id into v_e from fin_entries where contract_id = v_c and contract_month = m3;
  v_r := public.admin_contract_delete_tx(v_c);
  v_r := public.admin_fin_save_entry_tx(v_e, v_store, v_today, 'occ_rent', 45511, '改得了');
  v_msg := v_msg || case when (v_r->>'ok')::boolean then '✅' else '🔴' end || ' ⑭ 合約刪掉後改得了：' || v_r::text || E'\n';

  raise exception '%', v_msg || 'migi_rollback（這是故意的，資料都沒有留下）';
end $$;
