-- ============================================================
-- 2026-12-22 行為測試：現金與銀行（配 2026-12-22_現金與銀行.sql，先跑那一份）
-- 🔴 要在 Supabase Dashboard 跑；整段做完就 raise migi_rollback，**一列都不會留下**
-- ============================================================
do $$
declare
  v_msg text := '';
  v_today date := (now() at time zone 'Asia/Taipei')::date;
  v_store uuid := '22222222-2222-2222-2222-222222222222';   -- MAYU 高雄自由店
  v_org uuid; v_owner uuid; v_guest uuid; v_sup uuid; v_r jsonb; v_a uuid; v_b uuid; v_p uuid; v_x record; v_n int; v_m date;
begin
  select org_id into v_org from stores where id = v_store;
  select auth_uid into v_owner from staff where role = 'owner' and deleted_at is null and auth_uid is not null order by created_at limit 1;
  select u.id into v_guest from auth.users u where u.email like 'test0%@migi.invalid' and not exists (select 1 from staff s where s.auth_uid = u.id) order by u.email limit 1;
  select id into v_sup from inv_suppliers where org_id = v_org order by created_at limit 1;
  if v_org is null or v_owner is null or v_guest is null or v_sup is null then raise exception '🔴 樣本不齊：% % % %', v_org, v_owner, v_guest, v_sup; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);

  -- ① 新增兩個帳戶
  v_a := (public.admin_cash_account_save_tx(null, jsonb_build_object('kind', 'bank', 'name', '測試銀行', 'store_id', '', 'balance', 100000, 'active', true))->>'id')::uuid;
  v_b := (public.admin_cash_account_save_tx(null, jsonb_build_object('kind', 'cash', 'name', '測試收銀機', 'store_id', v_store, 'balance', 0, 'active', true))->>'id')::uuid;
  v_r := public.admin_cash_tx();
  v_msg := v_msg || coalesce((select case when count(*) = 2 and sum((a->>'balance')::int) = 100000 and bool_and(a->>'on' = v_today::text) then '✅' else '🔴' end
     from jsonb_array_elements(v_r->'accounts') a where a->>'id' in (v_a::text, v_b::text)), '🔴') || ' ① 新增帳戶，餘額與日期對（0 元也可以）' || E'\n';

  -- ② 更新：昨天一筆、今天改兩次 ⇒ 今天只有一筆，是最後打的
  perform public.admin_cash_update_tx(v_today - 1, jsonb_build_array(jsonb_build_object('id', v_a, 'amount', 90000)));
  perform public.admin_cash_update_tx(v_today, jsonb_build_array(jsonb_build_object('id', v_a, 'amount', 80000), jsonb_build_object('id', v_b, 'amount', 5000)));
  perform public.admin_cash_update_tx(v_today, jsonb_build_array(jsonb_build_object('id', v_a, 'amount', 81000)));
  select a into v_r from jsonb_array_elements(public.admin_cash_tx()->'accounts') a where a->>'id' = v_a::text;
  v_msg := v_msg || case when (v_r->>'balance')::int = 81000 and jsonb_array_length(v_r->'logs') = 2 and v_r->'logs'->1->>'amount' = '90000' and coalesce(v_r->'logs'->0->>'by', '') <> '' then '✅' else '🔴' end
        || ' ② 同一天再更新是改掉那天的，紀錄留 2 筆、有寫誰更新' || E'\n';

  -- ③ 該擋的
  v_msg := v_msg || case when public.admin_cash_account_save_tx(null, '{"kind":"bank","name":" ","balance":1}')->>'reason' = 'no_name'
      and public.admin_cash_account_save_tx(null, '{"kind":"xx","name":"a","balance":1}')->>'reason' = 'bad_kind'
      and public.admin_cash_account_save_tx(null, '{"kind":"bank","name":"a"}')->>'reason' = 'bad_amount'
      and public.admin_cash_update_tx(v_today + 1, jsonb_build_array(jsonb_build_object('id', v_a, 'amount', 1)))->>'reason' = 'bad_date'
      and public.admin_cash_update_tx(v_today, jsonb_build_array(jsonb_build_object('id', v_a, 'amount', -1)))->>'reason' = 'bad_amount'
      and public.admin_cash_update_tx(v_today, jsonb_build_array(jsonb_build_object('id', v_a, 'amount', 1), jsonb_build_object('id', gen_random_uuid(), 'amount', 1)))->>'reason' = 'not_found'
      and (select amount from cash_balances where account_id = v_a and on_date = v_today) = 81000
      then '✅' else '🔴' end || ' ③ 沒名稱、種類不對、沒餘額、明天的日期、負數、不存在的帳戶都擋下，而且沒有改到一半' || E'\n';

  -- ④ 停用後不能更新、刪除連紀錄一起刪
  perform public.admin_cash_account_save_tx(v_b, jsonb_build_object('kind', 'cash', 'name', '測試收銀機', 'store_id', v_store, 'active', false));
  v_r := public.admin_cash_update_tx(v_today, jsonb_build_array(jsonb_build_object('id', v_b, 'amount', 1)));
  perform public.admin_cash_account_delete_tx(v_b);
  v_msg := v_msg || case when v_r->>'reason' = 'not_found' and not exists (select 1 from cash_balances where account_id = v_b) then '✅' else '🔴' end || ' ④ 停用的不能更新；刪除時紀錄一起刪' || E'\n';

  -- ⑤ 預計的收支：一次的、每個月 31 號的（小月落在月底）；過去的日期擋下
  v_p := (public.admin_cash_plan_save_tx(null, jsonb_build_object('name', '測試年終', 'amount', -60000, 'on', v_today + 10, 'every', ''))->>'id')::uuid;
  perform public.admin_cash_plan_save_tx(null, jsonb_build_object('name', '測試月底', 'amount', 1000, 'on', '2026-10-31', 'every', 'month'));
  select count(*) filter (where e.name = '測試年終' and e.on_date = v_today + 10 and e.amount = -60000) as one,
         count(*) filter (where e.name = '測試月底') as mon,
         bool_and(e.on_date = public._month_day(e.on_date, 31)) filter (where e.name = '測試月底') as eom into v_x from public._cash_events(v_org, v_today + 90) e;
  v_msg := v_msg || case when v_x.one = 1 and v_x.mon between 2 and 4 and v_x.eom
      and public.admin_cash_plan_save_tx(null, jsonb_build_object('name', 'a', 'amount', -1, 'on', v_today - 1, 'every', ''))->>'reason' = 'bad_date'
      and public.admin_cash_plan_save_tx(null, jsonb_build_object('name', 'a', 'amount', 0, 'on', v_today))->>'reason' = 'bad_amount'
      then '✅' else '🔴' end || ' ⑤ 預計的收支算進去（一次 ' || v_x.one || ' 筆、每月 ' || v_x.mon || ' 筆都在月底）' || E'\n';
  perform public.admin_cash_plan_delete_tx(v_p);

  -- ⑥ 廠商帳單：過期 3 天的算今天要付、已付的不列
  insert into inv_bills (org_id, store_id, supplier_id, period_on, amount, due_on, status) values (v_org, v_store, v_sup, v_today - 30, 3601, v_today - 3, 'open');
  select count(*) filter (where e.on_date = v_today and e.late = 3) as ok into v_x from public._cash_events(v_org, v_today + 30) e where e.src = 'bill' and e.amount = -3601;
  v_msg := v_msg || case when v_x.ok = 1 then '✅' else '🔴' end || ' ⑥ 過期 3 天沒付的帳單算今天要付' || E'\n';

  -- ⑦ 薪水在 7 號、勞健保在月底，而且一個月各一筆
  select count(*) filter (where e.name like '%薪水') as w, bool_and(extract(day from e.on_date) = 7) filter (where e.name like '%薪水') as w7,
         count(*) filter (where e.name like '%勞健保') as i, bool_and(e.on_date = public._month_day(e.on_date, 31)) filter (where e.name like '%勞健保') as iend,
         count(distinct (e.name)) = count(*) as uniq into v_x from public._cash_events(v_org, v_today + 90) e where e.src = 'labor';
  v_msg := v_msg || case when v_x.w between 2 and 4 and v_x.w7 and v_x.i between 2 and 4 and v_x.iend and v_x.uniq then '✅' else '🔴' end || ' ⑦ 薪水都在 7 號（' || v_x.w || ' 筆）、勞健保都在月底（' || v_x.i || ' 筆）' || E'\n';

  -- ⑧ 每月固定：同一個月同一種只有一筆；標成刪除之後就不再推
  select count(*) - count(distinct (date_trunc('month', e.on_date), e.name)) into v_n from public._cash_events(v_org, v_today + 90) e where e.src = 'fixed';
  v_msg := v_msg || case when v_n = 0 and exists (select 1 from public._cash_events(v_org, v_today + 90) e where e.src = 'fixed' and e.name like '%店租') then '✅' else '🔴' end || ' ⑧ 每月固定沒有重複，店租在裡面' || E'\n';

  -- ⑨ 安全存量
  perform public.admin_cash_floor_tx(170000);
  v_msg := v_msg || case when (public.admin_cash_tx()->>'floor')::int = 170000 and public.admin_cash_floor_tx(-1)->>'reason' = 'bad_amount' then '✅' else '🔴' end || ' ⑨ 安全存量存得進去，負數擋下' || E'\n';

  -- ⑩ 一般客人全部被擋
  perform set_config('request.jwt.claims', json_build_object('sub', v_guest, 'role', 'authenticated')::text, true);
  v_msg := v_msg || case when public.admin_cash_tx()->>'reason' = 'forbidden'
      and public.admin_cash_account_save_tx(null, '{}')->>'reason' = 'forbidden' and public.admin_cash_account_delete_tx(v_a)->>'reason' = 'forbidden'
      and public.admin_cash_update_tx(v_today, '[]')->>'reason' = 'forbidden' and public.admin_cash_plan_save_tx(null, '{}')->>'reason' = 'forbidden'
      and public.admin_cash_plan_delete_tx(v_p)->>'reason' = 'forbidden' and public.admin_cash_floor_tx(1)->>'reason' = 'forbidden' then '✅' else '🔴' end || ' ⑩ 一般客人七支都被擋' || E'\n';

  raise exception 'migi_rollback';
exception when others then
  perform set_config('migi.cash', v_msg || case when sqlerrm = 'migi_rollback' then '✅ 全部跑完，已回滾，沒有留下任何資料' else '🔴 中途停下：' || sqlerrm end, true);
end $$;
select coalesce(nullif(current_setting('migi.cash', true), ''), '🔴 沒有訊息') as "結果";
