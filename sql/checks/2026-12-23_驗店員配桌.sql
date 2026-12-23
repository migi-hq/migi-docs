-- ============================================================
-- 2026-12-23 行為測試：店員配桌（先跑「匯入配桌獎金紀錄」與「店員配桌_班表目標與自己看」兩份）
-- 🔴 要在 Supabase Dashboard 跑；整段做完就 raise migi_rollback，**一列都不會留下**
-- 用執行長、一般店員、一般客人三種身分叫同一批函式，確認店員只看得到自己的、設定不了別人的
-- ============================================================
do $$
declare
  v_msg text := '';
  v_store uuid := '22222222-2222-2222-2222-222222222222';   -- MAYU 高雄自由店
  v_org uuid; v_owner uuid; v_guest uuid; v_s uuid; v_r jsonb; v_r2 jsonb; v_n int;
begin
  select org_id into v_org from stores where id = v_store;
  select auth_uid into v_owner from staff where role = 'owner' and deleted_at is null and auth_uid is not null order by created_at limit 1;
  select u.id into v_guest from auth.users u where u.email like 'test0%@migi.invalid' and not exists (select 1 from staff s where s.auth_uid = u.id) order by u.email limit 1;
  if v_org is null or v_owner is null or v_guest is null then raise exception '🔴 樣本不齊：門市 % 執行長 % 客人 %', v_org, v_owner, v_guest; end if;
  insert into staff (org_id, store_id, auth_uid, name, role) values (v_org, v_store, v_guest, '測試店員', 'floor') returning id into v_s;

  -- ① 執行長
  perform set_config('request.jwt.claims', json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  v_r := public.admin_match_rank_tx(v_store);
  v_msg := v_msg || case when (v_r->>'ok')::boolean and jsonb_array_length(v_r->'rows') = 5308 and jsonb_array_length(v_r->'shifts') = 2181 and v_r->'staff' @> jsonb_build_array(jsonb_build_object('id', v_s))
                    then '✅' else '🔴' end || ' ① 執行長讀得到全部：' || coalesce(jsonb_array_length(v_r->'rows'), 0) || ' 桌、' || coalesce(jsonb_array_length(v_r->'shifts'), 0) || ' 班' || E'\n';
  v_r := public.admin_match_link_tx('小田', v_s);
  v_msg := v_msg || case when (v_r->>'ok')::boolean and exists (select 1 from staff_match_names where staff_name = '小田' and staff_id = v_s and updated_by_staff_id is not null)
                    then '✅' else '🔴' end || ' ① 把「小田」對到店員，記下是誰設的' || E'\n';
  v_r  := public.admin_match_targets_save_tx(v_store, '2026-12', '[{"name":"小田","n":60},{"name":"筠甄","n":80}]');
  v_r2 := public.admin_match_targets_save_tx(v_store, '2026-12', '[{"name":"小田","n":65}]');
  select count(*) into v_n from staff_match_targets where store_id = v_store;
  v_msg := v_msg || case when (v_r->>'ok')::boolean and (v_r2->>'ok')::boolean and v_n = 2 and (select target = 65 from staff_match_targets where staff_name = '小田' and month = '2026-12-01')
                    then '✅' else '🔴' end || ' ① 設目標、再改一次：改到同一筆' || E'\n';
  v_msg := v_msg || case when public.admin_match_targets_save_tx(v_store, '2026-13', '[]')->>'reason' = 'bad_month' and public.admin_match_targets_save_tx(v_store, '2026-12', '[{"name":"小田","n":-5}]')->>'reason' = 'bad_target'
                          and public.admin_match_targets_save_tx(gen_random_uuid(), '2026-12', '[]')->>'reason' = 'not_found' and public.admin_match_link_tx('小田', gen_random_uuid())->>'reason' = 'not_found'
                    then '✅' else '🔴' end || ' ① 月份、數字、門市、店員不對都擋下' || E'\n';

  -- ② 一般店員：只看得到自己的
  perform set_config('request.jwt.claims', json_build_object('sub', v_guest, 'role', 'authenticated')::text, true);
  v_r := public.staff_my_matches_tx();
  v_msg := v_msg || case when (v_r->>'ok')::boolean and v_r->'names' = '["小田"]'::jsonb and jsonb_array_length(v_r->'rows') = 494 and v_r->'targets' = '[[0, "2026-12", 65]]'::jsonb and v_r::text not like '%筠甄%'
                    then '✅' else '🔴' end || ' ② 店員只拿到自己的：' || coalesce(v_r->>'names', '') || ' ' || coalesce(jsonb_array_length(v_r->'rows'), 0) || ' 桌、目標 ' || coalesce(v_r->>'targets', '') || E'\n';
  v_msg := v_msg || case when public.admin_match_rank_tx(v_store)->>'reason' = 'forbidden' and public.admin_match_link_tx('筠甄', v_s)->>'reason' = 'forbidden'
                          and public.admin_match_targets_save_tx(v_store, '2026-12', '[{"name":"小田","n":1}]')->>'reason' = 'forbidden'
                    then '✅' else '🔴' end || ' ② 店員看不到全店、不能把別人的對到自己、不能改目標' || E'\n';
  delete from staff_match_names where staff_id = v_s;
  v_msg := v_msg || case when public.staff_my_matches_tx()->>'reason' = 'not_linked' then '✅' else '🔴' end || ' ② 還沒對起來的店員：請他找店長' || E'\n';

  -- ③ 一般客人（同一個帳號，拿掉店員身分）
  update staff set deleted_at = now() where id = v_s;
  v_msg := v_msg || case when public.staff_my_matches_tx()->>'reason' = 'not_staff' and public.admin_match_rank_tx(v_store)->>'reason' = 'forbidden' then '✅' else '🔴' end || ' ③ 離職的店員與一般客人什麼都看不到' || E'\n';

  raise exception 'migi_rollback';
exception when others then
  if sqlerrm = 'migi_rollback' then perform set_config('migi.t', v_msg, true);
  else perform set_config('migi.t', v_msg || '🔴 中途出錯：' || sqlerrm, true); end if;
end $$;
select coalesce(nullif(current_setting('migi.t', true), ''), '🔴 沒有訊息') as "行為測試（全部回滾）";
