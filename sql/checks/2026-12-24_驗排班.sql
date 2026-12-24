-- ============================================================
-- 2026-12-24 行為測試：排班（配 sql/applied/2026-12-24_排班.sql，先跑那一份）
-- 🔴 在 Supabase Dashboard 跑；整段做完就 raise migi_rollback，**一列都不會留下**
-- 自己造店員與班（排在一年後的月份，不碰真的班表）；用執行長身分做一遍，再換成店員本人與客人
-- ============================================================
do $$
declare
  v_msg text := ''; v_store uuid := '22222222-2222-2222-2222-222222222222';
  v_org uuid; v_owner uuid; v_me uuid; v_guest uuid; v_a uuid; v_au uuid; r jsonb; r2 jsonb; v_id uuid; v_id2 uuid; n int;
  m text := to_char((now() at time zone 'Asia/Taipei')::date + 200, 'YYYY-MM'); d1 date; ok boolean;
begin
  d1 := (m || '-01')::date;
  select org_id into v_org from stores where id = v_store;
  select auth_uid, id into v_owner, v_me from staff where role = 'owner' and deleted_at is null and auth_uid is not null order by created_at limit 1;
  select u.id into v_guest from auth.users u where u.email like 'test0%@migi.invalid' and not exists (select 1 from staff s where s.auth_uid = u.id) order by u.email limit 1;
  select u.id into v_au    from auth.users u where u.email like 'test0%@migi.invalid' and not exists (select 1 from staff s where s.auth_uid = u.id) and u.id <> v_guest order by u.email limit 1;
  if v_org is null or v_owner is null or v_guest is null or v_au is null then raise exception '🔴 樣本不齊'; end if;
  if exists (select 1 from staff_shifts where store_id = v_store and work_on between d1 and d1 + 40) then raise exception '🔴 % 已經有真的班，換一個月份', m; end if;
  insert into staff (org_id, store_id, role, name, auth_uid) values (v_org, v_store, 'floor', '測試排班甲', v_au) returning id into v_a;
  perform set_config('request.jwt.claims', json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);

  r := public.admin_roster_tx(v_store, m);
  v_msg := v_msg || case when (r->>'ok')::boolean and exists (select 1 from jsonb_array_elements(r->'people') p where p->>'key' = '測試排班甲' and not (p->>'gone')::boolean)
                          and jsonb_array_length(r->'drafts') = 0 then '✅' else '🔴' end || ' ① 新店員還沒有班表名字也排得到' || E'\n';

  r := public.admin_roster_save_tx(v_store, jsonb_build_array(jsonb_build_object('who', '測試排班甲', 'd', d1 + 2, 'a', 660, 'b', 900), jsonb_build_object('who', '小田', 'd', d1 + 2, 'a', 1380, 'b', 300)));
  v_id := (r->'ids'->>0)::uuid; v_id2 := (r->'ids'->>1)::uuid;
  v_msg := v_msg || case when (r->>'ok')::boolean and (select staff_id = v_a and src = 'roster' and start_at = '11:00' and updated_by_staff_id = v_me from staff_shifts where id = v_id)
                          and exists (select 1 from staff_match_names where staff_name = '測試排班甲' and staff_id = v_a)
                          and (select count(*) from staff_shift_log where shift_id in (v_id, v_id2) and action = 'add' and by_staff_id = v_me) = 2 then '✅' else '🔴 ' || r::text end || ' ② 一次排兩班：存好、名字對上、記下誰排的' || E'\n';

  r := public.admin_roster_save_tx(v_store, jsonb_build_array(jsonb_build_object('who', '測試排班甲', 'd', d1 + 3, 'a', 900, 'b', 1380), jsonb_build_object('who', '測試排班甲', 'd', d1 + 2, 'a', 660, 'b', 1080)));
  select count(*) into n from staff_shifts where store_id = v_store and work_on = d1 + 3;
  v_msg := v_msg || case when r->>'reason' = 'dup' and n = 0 then '✅' else '🔴 ' || r::text || n end || ' ③ 其中一筆重複 ⇒ 整批都不存' || E'\n';
  r := public.admin_roster_save_tx(v_store, jsonb_build_array(jsonb_build_object('who', '沒有這個人啦', 'd', d1, 'a', 660, 'b', 900)));
  r2 := public.admin_roster_save_tx(v_store, jsonb_build_array(jsonb_build_object('who', '小田', 'd', d1, 'a', 660, 'b', 660)));
  v_msg := v_msg || case when r->>'reason' = 'bad_who' and r2->>'reason' = 'bad_time' then '✅' else '🔴 ' || r::text || r2::text end || ' ④ 不認識的人、上下班同一個時間都擋下' || E'\n';

  -- 店員本人：發布之前看不到
  perform set_config('request.jwt.claims', json_build_object('sub', v_au, 'role', 'authenticated')::text, true);
  r := public.staff_my_shifts_tx();
  ok := (r->>'ok')::boolean and jsonb_array_length(r->'shifts') = 0;
  r2 := public.admin_roster_save_tx(v_store, jsonb_build_array(jsonb_build_object('id', v_id, 'a', 720)));
  v_msg := v_msg || case when ok then '✅' else '🔴 ' || r::text end || ' ⑤ 還沒發布，店員看不到' || E'\n'
                 || case when r2->>'reason' = 'forbidden' and public.admin_roster_tx(v_store, m)->>'reason' = 'forbidden' and public.admin_roster_publish_tx(v_store, m)->>'reason' = 'forbidden'
                          and public.admin_roster_off_tx(v_store, '小田', d1, true)->>'reason' = 'forbidden' and public.admin_roster_need_tx(v_store, 0, 60)->>'reason' = 'forbidden' then '✅' else '🔴' end || ' ⑥ 一般店員不能看整張班表、不能排、不能發布' || E'\n';

  perform set_config('request.jwt.claims', json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  r := public.admin_roster_publish_tx(v_store, m);
  r2 := public.admin_roster_tx(v_store, m);
  v_msg := v_msg || case when (r->>'n')::int = 2 and jsonb_array_length(r2->'drafts') = 0 and r2->>'published_at' is not null then '✅' else '🔴 ' || r::text end || ' ⑦ 發布 2 班，之後沒有「還沒發布」的' || E'\n';

  -- 發布之後改時間、換人、拿掉：店員看到的還是舊的，直到再發布
  r := public.admin_roster_save_tx(v_store, jsonb_build_array(jsonb_build_object('id', v_id, 'a', 720, 'b', 1080), jsonb_build_object('id', v_id2, 'del', true)));
  r2 := public.admin_roster_tx(v_store, m);
  perform set_config('request.jwt.claims', json_build_object('sub', v_au, 'role', 'authenticated')::text, true);
  v_msg := v_msg || case when (r->>'ok')::boolean and jsonb_array_length(r2->'drafts') = 2 and (public.staff_my_shifts_tx() #>> '{shifts,0,a}')::int = 660 then '✅' else '🔴 ' || (r2->'drafts')::text end || ' ⑧ 改一班、拿掉一班 ⇒ 2 班還沒發布，店員看到的還是 11 點' || E'\n';
  perform set_config('request.jwt.claims', json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  perform public.admin_roster_publish_tx(v_store, m);
  perform set_config('request.jwt.claims', json_build_object('sub', v_au, 'role', 'authenticated')::text, true);
  r := public.staff_my_shifts_tx();
  v_msg := v_msg || case when jsonb_array_length(r->'shifts') = 1 and (r #>> '{shifts,0,a}')::int = 720 and not exists (select 1 from staff_shifts_pub where id = v_id2) then '✅' else '🔴 ' || r::text end || ' ⑨ 再發布 ⇒ 店員看到新的時間，拿掉的也不見了' || E'\n';

  -- 復原剛剛拿掉的（帶原本的編號）
  perform set_config('request.jwt.claims', json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  r := public.admin_roster_save_tx(v_store, jsonb_build_array(jsonb_build_object('id', v_id2, 'who', '小田', 'd', d1 + 2, 'a', 1380, 'b', 300)));
  v_msg := v_msg || case when (r->>'ok')::boolean and (select staff_name = '小田' and end_at = '05:00' from staff_shifts where id = v_id2) then '✅' else '🔴 ' || r::text end || ' ⑩ 復原拿掉的班' || E'\n';

  -- 不能上、該有人的時間
  perform public.admin_roster_off_tx(v_store, '測試排班甲', d1 + 5, true);
  perform public.admin_roster_need_tx(v_store, 900, 300);
  r := public.admin_roster_tx(v_store, m);
  ok := jsonb_array_length(r->'off') = 1 and r #>> '{off,0,who}' = '測試排班甲' and r->'need' = '[900, 300]'::jsonb;
  perform public.admin_roster_off_tx(v_store, '測試排班甲', d1 + 5, false);
  v_msg := v_msg || case when ok and jsonb_array_length(public.admin_roster_tx(v_store, m)->'off') = 0 then '✅' else '🔴 ' || (r->'off')::text || (r->'need')::text end || ' ⑪ 不能上、該有人的時間：存得進去也拿得掉' || E'\n';

  -- 客人、沒登入
  perform set_config('request.jwt.claims', json_build_object('sub', v_guest, 'role', 'authenticated')::text, true);
  v_msg := v_msg || case when public.staff_my_shifts_tx()->>'reason' = 'not_staff' and public.admin_roster_tx(v_store, m)->>'reason' = 'forbidden' then '✅' else '🔴' end || ' ⑫ 客人登入什麼都看不到' || E'\n';
  -- 店員業績還是讀得到
  perform set_config('request.jwt.claims', json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  r := public.admin_match_rank_tx(v_store);
  v_msg := v_msg || case when (r->>'ok')::boolean and r->'names' ? '測試排班甲' then '✅' else '🔴' end || ' ⑬ 店員業績照樣讀得到新排的班' || E'\n';
  raise exception 'migi_rollback%', E'\n' || v_msg;
end $$;
