-- ============================================================
-- 2026-12-25 行為測試：打卡（先跑 2026-12-25_打卡.sql）
-- 🔴 在 Supabase Dashboard 跑；整段做完就 raise migi_rollback，**一列都不會留下**
-- 借兩個測試帳號當店員，班用「現在」前後幾小時造；店裡的網路用假的位址（203.0.113.x 是文件專用，不是真的網路）
-- ============================================================
do $$
declare
  v_msg text := ''; v_store uuid := '22222222-2222-2222-2222-222222222222'; v_other uuid; v_org uuid; ua uuid; ub uuid; uo uuid; sa uuid; sb uuid; r jsonb; r2 jsonb; r3 jsonb; c1 uuid; q1 uuid;
  t0 timestamp := date_trunc('minute', now() at time zone 'Asia/Taipei'); m text; x timestamp;
  here text := '{"cf-connecting-ip":"203.0.113.7","x-forwarded-for":"1.1.1.1"}'; away text := '{"cf-connecting-ip":"203.0.113.99","x-forwarded-for":"203.0.113.7"}';
begin
  select org_id into v_org from stores where id = v_store;
  select id into v_other from stores where org_id = v_org and id <> v_store and deleted_at is null and not is_virtual order by name limit 1;
  select id into ua from auth.users u where email like 'test0%@migi.invalid' and not exists (select 1 from staff s where s.auth_uid = u.id) order by email limit 1;
  select id into ub from auth.users u where email like 'test0%@migi.invalid' and u.id <> ua and not exists (select 1 from staff s where s.auth_uid = u.id) order by email limit 1;
  select auth_uid into uo from staff where org_id = v_org and role = 'owner' and deleted_at is null and auth_uid is not null limit 1;
  if v_other is null or ua is null or ub is null or uo is null then raise exception '🔴 樣本不齊'; end if;
  insert into staff (org_id, store_id, role, name, auth_uid) values (v_org, v_store, 'floor', '測試店員甲', ua) returning id into sa;
  insert into staff (org_id, store_id, role, name, auth_uid) values (v_org, v_store, 'floor', '測試店員乙', ub) returning id into sb;
  insert into staff_match_names (org_id, staff_name, staff_id) values (v_org, '測試甲', sa), (v_org, '測試乙', sb);
  -- 甲：3 小時後開始的班；乙：現在正在上的班
  x := t0 + interval '3 hours';
  insert into staff_shifts_pub (id, org_id, store_id, work_on, start_at, end_at, staff_name) values (gen_random_uuid(), v_org, v_store, x::date, x::time, (x + interval '4 hours')::time, '測試甲');
  x := t0 - interval '20 minutes';
  insert into staff_shifts_pub (id, org_id, store_id, work_on, start_at, end_at, staff_name) values (gen_random_uuid(), v_org, v_store, x::date, x::time, (x + interval '4 hours')::time, '測試乙');
  m := to_char(t0, 'YYYY-MM');

  -- ① 執行長在店裡設好網路
  perform set_config('request.jwt.claims', json_build_object('sub', uo, 'role', 'authenticated')::text, true); perform set_config('request.headers', here, true);
  r := public.admin_clock_set_tx(v_store, 15, 5, 'MIGI-STAFF', true); r2 := public.admin_clock_tx(v_store, m);
  v_msg := v_msg || case when (r->>'ok')::boolean and (r2->'set'->>'here')::boolean and (select nets from staff_clock_sets where store_id = v_store) = array['203.0.113.7'] then '✅' else '🔴 ' || r::text || left(r2::text, 200) end || ' ① 按一下就把現在這條設成店裡的' || E'\n';

  -- ② 不是店裡的網路打不了（連偽造 x-forwarded-for 也不行）；讀不到位址也打不了
  perform set_config('request.jwt.claims', json_build_object('sub', ub, 'role', 'authenticated')::text, true); perform set_config('request.headers', away, true);
  r := public.staff_clock_punch_tx('in'); r2 := public.staff_clock_tx();
  perform set_config('request.headers', '{"x-forwarded-for":"203.0.113.7"}', true); r3 := public.staff_clock_punch_tx('in');
  v_msg := v_msg || case when r->>'reason' = 'not_here' and r->>'message' like '%MIGI-STAFF%' and not (r2->>'here')::boolean and r3->>'reason' = 'not_here' and not exists (select 1 from staff_clock where staff_id = sb) then '✅' else '🔴 ' || r::text || r3::text end || ' ② 沒連店裡的 WiFi 打不了，偽造也沒用' || E'\n';

  -- ③ 連上就打得了；連點兩下只有一筆
  perform set_config('request.headers', here, true);
  r := public.staff_clock_punch_tx('in'); r2 := public.staff_clock_punch_tx('in'); c1 := (r->>'id')::uuid;
  v_msg := v_msg || case when (r->>'ok')::boolean and r->>'at' = to_char(t0, 'YYYY-MM-DD HH24:MI') and r2->>'reason' = 'already' and (select count(*) from staff_clock where staff_id = sb) = 1 then '✅' else '🔴 ' || r::text || r2::text end || ' ③ 連上店裡的 WiFi 打得了，連點兩下只算一次' || E'\n';

  -- ④ 太早不能打；幫別人代班可以
  perform set_config('request.jwt.claims', json_build_object('sub', ua, 'role', 'authenticated')::text, true);
  r := public.staff_clock_punch_tx('in'); r2 := public.staff_clock_punch_tx('in', true);
  v_msg := v_msg || case when r->>'reason' = 'too_early' and (r2->>'ok')::boolean then '✅ ' || (r->>'message') else '🔴 ' || r::text || r2::text end || ' ④ 太早不能打，說是代班就可以' || E'\n';

  -- ⑤ 備註只能寫自己的；下班
  r := public.staff_clock_note_tx(c1, '別人的'); r2 := public.staff_clock_note_tx((r2->>'id')::uuid, '代小田的班');
  perform set_config('request.jwt.claims', json_build_object('sub', ub, 'role', 'authenticated')::text, true);
  update staff_clock set in_at = in_at - interval '10 minutes' where id = c1;      -- 交易裡時間不會走，往前挪才打得了下班
  r3 := public.staff_clock_punch_tx('out');
  v_msg := v_msg || case when r->>'reason' = 'not_found' and (r2->>'ok')::boolean and (r3->>'ok')::boolean and (select out_at is not null and out_src = 'wifi' and note is null from staff_clock where id = c1) then '✅' else '🔴 ' || r::text || r2::text || r3::text end || ' ⑤ 打下班；備註只寫得到自己的' || E'\n';

  -- ⑥ 忘了打下班：隔天照樣能打，忘的那筆申請補
  insert into staff_clock (org_id, store_id, staff_id, in_at) values (v_org, v_store, sb, now() - interval '30 hours') returning id into c1;
  r := public.staff_clock_fix_tx(c1, null, to_char(t0 - interval '26 hours', 'YYYY-MM-DD HH24:MI'), '手機沒電'); q1 := (r->>'id')::uuid;
  r2 := public.staff_clock_fix_tx(null, to_char(t0 - interval '28 hours', 'YYYY-MM-DD HH24:MI'), to_char(t0 - interval '27 hours', 'YYYY-MM-DD HH24:MI'), '亂填');
  r3 := public.staff_clock_punch_tx('in');
  v_msg := v_msg || case when (r->>'ok')::boolean and (r3->>'ok')::boolean then '✅' else '🔴 ' || r::text || r3::text end || ' ⑥ 忘了打下班，照樣能打下一班的卡' || E'\n';
  v_msg := v_msg || case when (select status from staff_clock_reqs where id = q1) = case when (r2->>'ok')::boolean then 'old' else 'wait' end then '✅' else '🔴 ' || r2::text end || ' ⑦ 同一段時間重送，只留最新的一筆' || E'\n';
  if (r2->>'ok')::boolean then r := public.staff_clock_fix_tx(c1, null, to_char(t0 - interval '26 hours', 'YYYY-MM-DD HH24:MI'), '手機沒電'); q1 := (r->>'id')::uuid; end if;

  -- ⑧ 店員叫不動後台的函式
  r := public.admin_clock_tx(v_store, m); r2 := public.admin_clock_answer_tx(v_store, q1, true); r3 := public.admin_clock_save_tx(v_store, c1, null, to_char(t0 - interval '30 hours', 'YYYY-MM-DD HH24:MI'), to_char(t0 - interval '20 hours', 'YYYY-MM-DD HH24:MI'), 'x');
  v_msg := v_msg || case when r->>'reason' = 'forbidden' and r2->>'reason' = 'forbidden' and r3->>'reason' = 'forbidden' and (public.admin_clock_set_tx(v_store, 15, 5, '', true))->>'reason' = 'forbidden' then '✅' else '🔴' end || ' ⑧ 一般店員不能核准、不能改、不能換網路' || E'\n';

  -- ⑨ 店長：核准得了別人的，自己的不行，別間店的不行
  update staff set role = 'manager' where id = sa;
  perform set_config('request.jwt.claims', json_build_object('sub', ua, 'role', 'authenticated')::text, true);
  r := public.admin_clock_answer_tx(v_store, q1, true);
  r2 := public.admin_clock_save_tx(v_store, (select id from staff_clock where staff_id = sa limit 1), null, to_char(t0 - interval '5 hours', 'YYYY-MM-DD HH24:MI'), to_char(t0 - interval '1 hour', 'YYYY-MM-DD HH24:MI'), '自己改');
  r3 := public.admin_clock_tx(v_other, m);
  v_msg := v_msg || case when (r->>'ok')::boolean and (select out_src from staff_clock where id = c1) = 'fix' and r2->>'reason' = 'self' and r3->>'reason' = 'forbidden' then '✅' else '🔴 ' || r::text || r2::text || r3::text end || ' ⑨ 店長核准別人的；自己的、別間店的不行' || E'\n';

  -- ⑩ 執行長改時間：要寫原因，原本的時間留著；重疊、未來的時間擋下來
  perform set_config('request.jwt.claims', json_build_object('sub', uo, 'role', 'authenticated')::text, true);
  r := public.admin_clock_save_tx(v_store, c1, null, to_char(t0 - interval '30 hours', 'YYYY-MM-DD HH24:MI'), to_char(t0 - interval '25 hours', 'YYYY-MM-DD HH24:MI'), '');
  r2 := public.admin_clock_save_tx(v_store, c1, null, to_char(t0 - interval '30 hours', 'YYYY-MM-DD HH24:MI'), to_char(t0 - interval '25 hours', 'YYYY-MM-DD HH24:MI'), '看監視器');
  r3 := public.admin_clock_save_tx(v_store, null, '測試乙', to_char(t0 - interval '29 hours', 'YYYY-MM-DD HH24:MI'), to_char(t0 - interval '28 hours', 'YYYY-MM-DD HH24:MI'), '重疊');
  v_msg := v_msg || case when r->>'reason' = 'need_why' and (r2->>'ok')::boolean and r3->>'reason' = 'bad_time' and (select count(*) from staff_clock_log where clock_id = c1) = 2
                          and (select in_src from staff_clock where id = c1) = 'wifi' and (select out_src from staff_clock where id = c1) = 'admin' then '✅' else '🔴 ' || r::text || r2::text || r3::text end || ' ⑩ 改時間要寫原因，改之前的留著' || E'\n';

  -- ⑪ 補一筆、記沒來、讀得到
  r := public.admin_clock_save_tx(v_store, null, '測試甲', to_char(t0 - interval '50 hours', 'YYYY-MM-DD HH24:MI'), to_char(t0 - interval '46 hours', 'YYYY-MM-DD HH24:MI'), '忘了帶手機');
  r2 := public.admin_clock_absent_tx(v_store, '測試乙', (t0 - interval '20 minutes')::date, extract(hour from t0 - interval '20 minutes')::int * 60 + extract(minute from t0 - interval '20 minutes')::int, true);
  r3 := public.admin_clock_tx(v_store, m);
  v_msg := v_msg || case when (r->>'ok')::boolean and (r2->>'ok')::boolean and r3->'recs' @> '[{"who":"測試乙"}]' and r3->'recs' @> '[{"note":"代小田的班"}]' and r3->'absent' @> '[{"who":"測試乙"}]' and r3->'shifts' @> '[{"who":"測試甲"}]' then '✅' else '🔴 ' || r::text || r2::text || left(r3::text, 400) end || ' ⑪ 後台補一筆、記沒來、整個月讀得到' || E'\n';

  -- ⑫ 店裡的網路換了：兩位在上班時間從同一條新的打不了 ⇒ 提醒；按一下就換好
  update staff set role = 'floor' where id = sa;
  insert into staff_shifts_pub (id, org_id, store_id, work_on, start_at, end_at, staff_name) values (gen_random_uuid(), v_org, v_store, (t0 - interval '30 minutes')::date, (t0 - interval '30 minutes')::time, (t0 + interval '1 hour')::time, '測試甲');
  delete from staff_clock_tries where staff_id in (sa, sb);
  update staff_clock set in_at = in_at - interval '1 hour', out_at = case when out_at > now() - interval '2 hours' then out_at - interval '1 hour' else out_at end where staff_id in (sa, sb) and in_at > now() - interval '2 hours';
  perform set_config('request.headers', away, true);
  perform set_config('request.jwt.claims', json_build_object('sub', ub, 'role', 'authenticated')::text, true); r := public.staff_clock_tx();
  perform set_config('request.jwt.claims', json_build_object('sub', uo, 'role', 'authenticated')::text, true); r2 := public.admin_clock_tx(v_store, m);
  perform set_config('request.jwt.claims', json_build_object('sub', ua, 'role', 'authenticated')::text, true); r := public.staff_clock_tx();
  perform set_config('request.jwt.claims', json_build_object('sub', uo, 'role', 'authenticated')::text, true); r3 := public.admin_clock_tx(v_store, m);
  r := public.admin_clock_set_tx(v_store, 15, 5, 'MIGI-STAFF', false, true);
  v_msg := v_msg || case when r2->'hint' = 'null'::jsonb and jsonb_array_length(r3->'hint'->'names') = 2 and (r->>'ok')::boolean and (select nets from staff_clock_sets where store_id = v_store) = array['203.0.113.99'] then '✅' else '🔴 ' || (r2->'hint')::text || coalesce((r3->'hint')::text, '-') || r::text end || ' ⑫ 網路換了會發現，一個人連錯不會誤報' || E'\n';

  -- ⑬ 刪不掉
  begin delete from staff_clock where id = c1; v_msg := v_msg || '🔴 ⑬ 刪掉了'; exception when others then v_msg := v_msg || '✅ ⑬ 打卡紀錄刪不掉'; end;

  raise exception E'migi_rollback\n%', v_msg;
end $$;
