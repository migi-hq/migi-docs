-- ============================================================
-- 2026-12-24 行為測試：店長排班（先跑 2026-12-24_排班_店長可以改.sql）
-- 🔴 在 Supabase Dashboard 跑；整段做完就 raise migi_rollback，**一列都不會留下**
-- ============================================================
do $$
declare
  v_msg text := ''; v_store uuid := '22222222-2222-2222-2222-222222222222'; v_other uuid; v_org uuid; v_au uuid; v_id uuid; r jsonb; r2 jsonb; r3 jsonb; r4 jsonb;
  m text := to_char((now() at time zone 'Asia/Taipei')::date + 200, 'YYYY-MM'); d1 date;
begin
  d1 := (m || '-01')::date;
  select org_id into v_org from stores where id = v_store;
  select id into v_other from stores where org_id = v_org and id <> v_store and deleted_at is null and not is_virtual order by name limit 1;
  select u.id into v_au from auth.users u where u.email like 'test0%@migi.invalid' and not exists (select 1 from staff s where s.auth_uid = u.id) order by u.email limit 1;
  if v_other is null or v_au is null then raise exception '🔴 樣本不齊'; end if;
  if exists (select 1 from staff_shifts where store_id = v_store and work_on between d1 and d1 + 40) then raise exception '🔴 % 已經有真的班，換一個月份', m; end if;
  insert into staff (org_id, store_id, role, name, auth_uid) values (v_org, v_store, 'manager', '測試店長甲', v_au);
  perform set_config('request.jwt.claims', json_build_object('sub', v_au, 'role', 'authenticated')::text, true);

  r := public.admin_roster_tx(v_store, m);
  v_msg := v_msg || case when (r->>'ok')::boolean and jsonb_array_length(r->'people') > 0 then '✅' else '🔴 ' || left(r::text, 200) end || ' ① 店長看得到自己店的班表' || E'\n';

  r := public.admin_roster_save_tx(v_store, jsonb_build_array(jsonb_build_object('who', '測試店長甲', 'd', d1 + 2, 'a', 660, 'b', 900)));
  v_id := (r->'ids'->>0)::uuid;
  v_msg := v_msg || case when (r->>'ok')::boolean and exists (select 1 from staff_shift_log l join staff s on s.id = l.by_staff_id where l.shift_id = v_id and s.name = '測試店長甲') then '✅' else '🔴 ' || r::text end || ' ② 店長排得了班，而且記下是他排的' || E'\n';

  r := public.admin_roster_off_tx(v_store, '測試店長甲', d1 + 5, true); r2 := public.admin_roster_need_tx(v_store, 600, 300); r3 := public.admin_roster_publish_tx(v_store, m);
  v_msg := v_msg || case when (r->>'ok')::boolean and (r2->>'ok')::boolean and (r3->>'n')::int = 1 then '✅' else '🔴 ' || r::text || r2::text || r3::text end || ' ③ 不能上、該有人的時間、發布，店長都能做' || E'\n';

  r := public.admin_roster_tx(v_other, m); r2 := public.admin_roster_save_tx(v_other, jsonb_build_array(jsonb_build_object('who', '測試店長甲', 'd', d1 + 3, 'a', 660, 'b', 900)));
  r3 := public.admin_roster_publish_tx(v_other, m); r4 := public.admin_roster_need_tx(v_other, 600, 300);
  v_msg := v_msg || case when r->>'reason' = 'forbidden' and r2->>'reason' = 'forbidden' and r3->>'reason' = 'forbidden' and r4->>'reason' = 'forbidden'
                          and (public.admin_roster_off_tx(v_other, '測試店長甲', d1 + 5, true))->>'reason' = 'forbidden' then '✅' else '🔴' end || ' ④ 別間店的看不到也不能改' || E'\n';

  r := public.admin_roster_save_tx(v_other, jsonb_build_array(jsonb_build_object('id', v_id, 'del', true)));
  v_msg := v_msg || case when r->>'reason' = 'forbidden' and exists (select 1 from staff_shifts where id = v_id) then '✅' else '🔴' end || ' ⑤ 報別間店的名義也動不了班' || E'\n';

  v_msg := v_msg || case when not public.can('hr.read') and not public.can('hr.write') then '✅' else '🔴' end || ' ⑥ 人事資料、薪資照樣看不到' || E'\n';

  update staff set role = 'floor' where auth_uid = v_au;
  r := public.admin_roster_tx(v_store, m); r2 := public.admin_roster_save_tx(v_store, jsonb_build_array(jsonb_build_object('id', v_id, 'del', true)));
  v_msg := v_msg || case when r->>'reason' = 'forbidden' and r2->>'reason' = 'forbidden' and exists (select 1 from staff_shifts where id = v_id) then '✅' else '🔴' end || ' ⑦ 一般店員照樣不能看整張、不能排';

  raise exception E'migi_rollback\n%', v_msg;
end $$;
