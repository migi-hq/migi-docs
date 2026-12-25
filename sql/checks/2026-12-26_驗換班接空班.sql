-- ============================================================
-- 2026-12-26 行為測試：換班、接空班、不能上的日子、總部固定時間（先跑 2026-12-26_換班接空班與不能上的日子.sql）
-- 🔴 在 Supabase Dashboard 跑；整段做完就 raise migi_rollback，**一列都不會留下**
-- 借四個測試帳號當員工（甲乙丙＋店長丁），放在一間沒有排班的門市，日子用「今天之後幾天」
-- ============================================================
do $$
declare
  v_msg text := ''; v_store uuid; v_hq uuid; v_org uuid; ua uuid; ub uuid; uc uuid; ud uuid; uo uuid; sa uuid; sb uuid; sc uuid; sd uuid; sh uuid;
  t date := (now() at time zone 'Asia/Taipei')::date; k date; nm date; nl date; r jsonb; r2 jsonb; r3 jsonb; r4 jsonb; a1 uuid; b1 uuid; c1 uuid; x1 uuid; q uuid; o uuid; v_n int;
begin
  select org_id into v_org from stores where id = '22222222-2222-2222-2222-222222222222';
  select id into v_store from stores s where org_id = v_org and deleted_at is null and not is_virtual and not exists (select 1 from staff_shifts x where x.store_id = s.id) order by name limit 1;
  select id into v_hq from stores where org_id = v_org and store_type = '總部' limit 1;
  select id into ua from auth.users where email = 'test01@migi.invalid'; select id into ub from auth.users where email = 'test02@migi.invalid';
  select id into uc from auth.users where email = 'test03@migi.invalid'; select id into ud from auth.users where email = 'test04@migi.invalid';
  select auth_uid into uo from staff where org_id = v_org and role = 'owner' and deleted_at is null and auth_uid is not null limit 1;
  if v_store is null or v_hq is null or ua is null or ub is null or uc is null or ud is null or uo is null or exists (select 1 from staff where auth_uid in (ua, ub, uc, ud)) then raise exception '🔴 樣本不齊'; end if;
  insert into staff (org_id, store_id, role, name, auth_uid) values (v_org, v_store, 'floor', '測試甲', ua) returning id into sa;
  insert into staff (org_id, store_id, role, name, auth_uid) values (v_org, v_store, 'floor', '測試乙', ub) returning id into sb;
  insert into staff (org_id, store_id, role, name, auth_uid) values (v_org, v_store, 'floor', '測試丙', uc) returning id into sc;
  insert into staff (org_id, store_id, role, name, auth_uid) values (v_org, v_store, 'manager', '測試丁', ud) returning id into sd;
  nm := (date_trunc('month', t) + interval '1 month')::date; nl := (nm + interval '1 month - 1 day')::date; k := t + 3;

  -- ① 填不能上的日子：整天、幾個小時、都可以上；店長看得到誰填了
  perform set_config('request.jwt.claims', json_build_object('sub', ua, 'role', 'authenticated')::text, true);
  r := public.staff_off_save_tx(to_char(nm, 'YYYY-MM'), jsonb_build_array(jsonb_build_object('d', nl), jsonb_build_object('d', nl - 2, 'a', 1080, 'b', 300)));
  r4 := public.staff_off_save_tx(to_char(nm, 'YYYY-MM'), jsonb_build_array(jsonb_build_object('d', nl), jsonb_build_object('d', nl)));      -- 同一天兩次：不收，原本的留著
  perform set_config('request.jwt.claims', json_build_object('sub', ub, 'role', 'authenticated')::text, true); r2 := public.staff_off_save_tx(to_char(nm, 'YYYY-MM'), '[]');
  perform set_config('request.jwt.claims', json_build_object('sub', ud, 'role', 'authenticated')::text, true); r3 := public.admin_roster_tx(v_store, to_char(nm, 'YYYY-MM'));
  v_msg := v_msg || case when (r->>'ok')::boolean and r4->>'reason' = 'bad' and (r2->>'ok')::boolean and r3->'fill'->'done' = '["測試乙", "測試甲"]' and r3->'fill'->'wait' = '["測試丁", "測試丙"]'
      and jsonb_array_length(r3->'off') = 2 and r3->'off' @> jsonb_build_array(jsonb_build_object('who', '測試甲', 'd', nl - 2, 'a', 1080, 'b', 300)) then '✅' else '🔴 ' || r::text || r4::text || r2::text || (r3->'fill')::text || (r3->'off')::text end || ' ① 填不能上的日子，店長看得到誰填了' || E'\n';

  -- ② 幾個小時的：撞到才不能上，隔天凌晨也算
  v_msg := v_msg || case when public._shift_check(v_org, sa, nl - 2, 660, 1080) = '{}' and public._shift_check(v_org, sa, nl - 2, 1020, 1200)->>'no' = '當天登記不能上班' and public._shift_check(v_org, sa, nl - 1, 120, 420) ? 'no'
      and public._shift_check(v_org, sa, nl, 660, 900) ? 'no' and public._shift_check(v_org, sa, nl - 1, 660, 900) = '{}' then '✅' else '🔴' end || ' ② 只有幾個小時不能上：別的時間照樣能排' || E'\n';

  -- 班：甲 k 23–05、k+5 11–15；乙 k+2 23–05；丙 k 18–23:30；丁 k+10 11–15
  insert into staff_shifts (org_id, store_id, work_on, start_at, end_at, staff_name) values (v_org, v_store, k, '23:00', '05:00', '測試甲') returning id into a1;
  insert into staff_shifts (org_id, store_id, work_on, start_at, end_at, staff_name) values (v_org, v_store, k + 5, '11:00', '15:00', '測試甲') returning id into x1;
  insert into staff_shifts (org_id, store_id, work_on, start_at, end_at, staff_name) values (v_org, v_store, k + 2, '23:00', '05:00', '測試乙') returning id into b1;
  insert into staff_shifts (org_id, store_id, work_on, start_at, end_at, staff_name) values (v_org, v_store, k, '18:00', '23:30', '測試丙') returning id into c1;
  insert into staff_match_names (org_id, staff_name, staff_id) values (v_org, '測試丙', sc), (v_org, '測試丁', sd) on conflict do nothing;
  insert into staff_shifts (org_id, store_id, work_on, start_at, end_at, staff_name) values (v_org, v_store, k + 10, '11:00', '15:00', '測試丁'), (v_org, v_store, nm, '03:00', '03:30', '測試丁');
  insert into staff_shifts_pub (id, org_id, store_id, work_on, start_at, end_at, staff_name) select id, org_id, store_id, work_on, start_at, end_at, staff_name from staff_shifts where store_id = v_store;
  insert into staff_shifts_pub (id, org_id, store_id, work_on, start_at, end_at, staff_name) select gen_random_uuid(), v_org, v_store, date_trunc('month', g)::date, '04:00', '04:30', '測試丁' from (values (t), (k + 14)) z(g) where not public._month_pub(v_store, date_trunc('month', z.g)::date);

  -- ③ 公布之後就不能再填
  perform set_config('request.jwt.claims', json_build_object('sub', uc, 'role', 'authenticated')::text, true); r := public.staff_off_save_tx(to_char(nm, 'YYYY-MM'), '[]'); r2 := public.staff_swap_tx();
  v_msg := v_msg || case when r->>'reason' = 'published' and r2->'off' = 'null' then '✅' else '🔴 ' || r::text || (r2->'off')::text end || ' ③ 班表公布之後不能再填' || E'\n';

  -- ④ 找人換：誰可以、為什麼不行、可以互換哪幾班
  perform set_config('request.jwt.claims', json_build_object('sub', ua, 'role', 'authenticated')::text, true); r := public.staff_swap_options_tx(a1); r2 := public.staff_swap_options_tx(b1);
  v_msg := v_msg || case when jsonb_array_length(r->'people') = 3 and r->'people' @> jsonb_build_array(jsonb_build_object('name', '測試丙', 'no', '該時段已有班')) and r2->>'reason' = 'changed'
      and exists (select 1 from jsonb_array_elements(r->'people') p where p->>'name' = '測試乙' and p->>'no' is null and p->'trades' @> jsonb_build_array(jsonb_build_object('id', b1))) then '✅' else '🔴 ' || r::text || r2::text end || ' ④ 選人時看得到誰可以、誰不行；別人的班不能拿來換' || E'\n';

  -- ⑤ 代班：不能上的人不能問、同一班不能問兩次、答應了班表先不動、店長核准才改（兩張表一起）
  r := public.staff_swap_ask_tx(a1, 'cover', array[sc]); r2 := public.staff_swap_ask_tx(a1, 'cover', array[sb], null, '家裡有事'); r3 := public.staff_swap_ask_tx(a1, 'cover', array[sd]); q := (r2->>'id')::uuid;
  perform set_config('request.jwt.claims', json_build_object('sub', ub, 'role', 'authenticated')::text, true); r4 := public.staff_swap_tx();
  v_msg := v_msg || case when r->>'reason' = 'cannot' and (r2->>'ok')::boolean and r3->>'reason' = 'dup' and r4->'inbox' @> jsonb_build_array(jsonb_build_object('id', q, 'from', '測試甲', 'why', '家裡有事')) then '✅' else '🔴 ' || r::text || r2::text || r3::text || (r4->'inbox')::text end || ' ⑤ 問人：不能上的擋下，對方看得到' || E'\n';
  r := public.staff_swap_answer_tx(q, true); r2 := public.staff_swap_answer_tx(q, true);
  select count(*) into v_n from staff_shifts where id = a1 and staff_name = '測試甲';
  perform set_config('request.jwt.claims', json_build_object('sub', ub, 'role', 'authenticated')::text, true); r4 := public.admin_swap_judge_tx(q, true);
  perform set_config('request.jwt.claims', json_build_object('sub', ud, 'role', 'authenticated')::text, true); r3 := public.admin_swap_judge_tx(q, true);
  v_msg := v_msg || case when r->>'st' = 'mgr' and r2->>'reason' = 'gone' and v_n = 1 and r4->>'reason' = 'forbidden' and (r3->>'ok')::boolean and (select staff_name from staff_shifts where id = a1) = '測試乙' and (select staff_name from staff_shifts_pub where id = a1) = '測試乙'
      and exists (select 1 from staff_shift_log where shift_id = a1 and action = 'edit') then '✅' else '🔴 ' || r::text || r2::text || r3::text || r4::text || v_n end || ' ⑥ 答應之後等店長，核准才改班表；店員自己不能核准' || E'\n';

  -- ⑦ 互換：甲 k+5 ↔ 乙 k+2
  perform set_config('request.jwt.claims', json_build_object('sub', ua, 'role', 'authenticated')::text, true); r := public.staff_swap_ask_tx(x1, 'trade', array[sb], b1);
  perform set_config('request.jwt.claims', json_build_object('sub', ub, 'role', 'authenticated')::text, true); r2 := public.staff_swap_answer_tx((r->>'id')::uuid, true);
  perform set_config('request.jwt.claims', json_build_object('sub', uo, 'role', 'authenticated')::text, true); r3 := public.admin_swap_judge_tx((r->>'id')::uuid, true);
  v_msg := v_msg || case when (r3->>'ok')::boolean and (select staff_name from staff_shifts_pub where id = x1) = '測試乙' and (select staff_name from staff_shifts_pub where id = b1) = '測試甲' and (select staff_name from staff_shifts where id = b1) = '測試甲' then '✅' else '🔴 ' || r::text || r2::text || r3::text end || ' ⑦ 互換：兩班一起換過去' || E'\n';

  -- ⑧ 都說不行 ⇒ 還是自己的；不換了之後對方按可以會被告知
  perform set_config('request.jwt.claims', json_build_object('sub', ub, 'role', 'authenticated')::text, true); r := public.staff_swap_ask_tx(x1, 'cover', array[sa, sc]);
  perform set_config('request.jwt.claims', json_build_object('sub', ua, 'role', 'authenticated')::text, true); perform public.staff_swap_answer_tx((r->>'id')::uuid, false);
  select count(*) into v_n from staff_shift_asks where id = (r->>'id')::uuid and status = 'ask';
  perform set_config('request.jwt.claims', json_build_object('sub', uc, 'role', 'authenticated')::text, true); perform public.staff_swap_answer_tx((r->>'id')::uuid, false);
  v_n := v_n + (select count(*) from staff_shift_asks where id = (r->>'id')::uuid and status = 'none');
  perform set_config('request.jwt.claims', json_build_object('sub', ub, 'role', 'authenticated')::text, true); r := public.staff_swap_ask_tx(x1, 'cover', array[sa]); r2 := public.staff_swap_cancel_tx((r->>'id')::uuid);
  perform set_config('request.jwt.claims', json_build_object('sub', ua, 'role', 'authenticated')::text, true); r3 := public.staff_swap_answer_tx((r->>'id')::uuid, true);
  v_msg := v_msg || case when v_n = 2 and (r2->>'ok')::boolean and r3->>'message' = '測試乙已取消換班' then '✅' else '🔴 ' || v_n || r::text || r2::text || r3::text end || ' ⑧ 大家都沒空就結束；不換了對方會知道' || E'\n';

  -- ⑨ 空班：先按先排上，晚的人知道；班表沒有多出還沒發布的
  perform set_config('request.jwt.claims', json_build_object('sub', ub, 'role', 'authenticated')::text, true); r4 := public.admin_shift_open_tx(v_store, k + 7, 660, 900);
  perform set_config('request.jwt.claims', json_build_object('sub', ud, 'role', 'authenticated')::text, true); r := public.admin_shift_open_tx(v_store, k + 7, 660, 900); o := (r->>'id')::uuid;
  perform set_config('request.jwt.claims', json_build_object('sub', ua, 'role', 'authenticated')::text, true); r2 := public.staff_shift_take_tx(o);
  perform set_config('request.jwt.claims', json_build_object('sub', ub, 'role', 'authenticated')::text, true); r3 := public.staff_shift_take_tx(o);
  v_msg := v_msg || case when r4->>'reason' = 'forbidden' and r2->>'st' = 'done' and r3->>'reason' = 'late' and (select count(*) from staff_shifts s join staff_shifts_pub p using (id) where s.work_on = k + 7 and s.store_id = v_store and p.staff_name = '測試甲') = 1
      and not exists (select 1 from public._roster_drafts(v_store, k + 7, k + 7)) then '✅' else '🔴 ' || r::text || r2::text || r3::text || r4::text end || ' ⑨ 空班先按先排上，晚的人會知道' || E'\n';

  -- ⑩ 休息不夠 ⇒ 等店長；不核准就再開放、那個人不能再接，別人可以
  perform set_config('request.jwt.claims', json_build_object('sub', ud, 'role', 'authenticated')::text, true); r := public.admin_shift_open_tx(v_store, k + 8, 0, 300); o := (r->>'id')::uuid;
  perform set_config('request.jwt.claims', json_build_object('sub', ua, 'role', 'authenticated')::text, true); r2 := public.staff_shift_take_tx(o); select id into q from staff_shift_asks where open_id = o;
  perform set_config('request.jwt.claims', json_build_object('sub', ud, 'role', 'authenticated')::text, true); r4 := public.admin_roster_tx(v_store, to_char(k + 8, 'YYYY-MM')); r3 := public.admin_swap_judge_tx(q, false);
  perform set_config('request.jwt.claims', json_build_object('sub', ua, 'role', 'authenticated')::text, true); r := public.staff_shift_take_tx(o);
  perform set_config('request.jwt.claims', json_build_object('sub', uc, 'role', 'authenticated')::text, true);
  v_msg := v_msg || case when r2->>'st' = 'mgr' and r4->'asks' @> jsonb_build_array(jsonb_build_object('id', q, 'warn', '測試甲：離上一班只隔 9 小時，換班次要休息 11 小時')) and (r3->>'ok')::boolean and r->>'reason' = 'cannot'
      and public.staff_shift_take_tx(o)->>'st' = 'done' then '✅' else '🔴 ' || r::text || r2::text || r3::text || (r4->'asks')::text end || ' ⑩ 休息不夠的等店長；不核准就換別人' || E'\n';

  -- ⑪ 開放之後店長自己排了人 ⇒ 不能再接
  perform set_config('request.jwt.claims', json_build_object('sub', ud, 'role', 'authenticated')::text, true); r := public.admin_shift_open_tx(v_store, k + 12, 660, 900); o := (r->>'id')::uuid;
  r2 := public.admin_roster_save_tx(v_store, jsonb_build_array(jsonb_build_object('who', '測試丙', 'd', k + 12, 'a', 660, 'b', 900)));
  perform set_config('request.jwt.claims', json_build_object('sub', ua, 'role', 'authenticated')::text, true); r3 := public.staff_shift_take_tx(o);
  v_msg := v_msg || case when (r2->>'ok')::boolean and r3->>'reason' = 'gone' then '✅' else '🔴 ' || r::text || r2::text || r3::text end || ' ⑪ 店長已經自己排了人，就不能再接' || E'\n';

  -- ⑫ 問人之後那一班被改過 ⇒ 不算數
  perform set_config('request.jwt.claims', json_build_object('sub', ub, 'role', 'authenticated')::text, true); r := public.staff_swap_ask_tx(x1, 'cover', array[sa]);
  perform set_config('request.jwt.claims', json_build_object('sub', ud, 'role', 'authenticated')::text, true); r2 := public.admin_roster_save_tx(v_store, jsonb_build_array(jsonb_build_object('id', x1, 'a', 720)));
  perform set_config('request.jwt.claims', json_build_object('sub', ua, 'role', 'authenticated')::text, true); r3 := public.staff_swap_answer_tx((r->>'id')::uuid, true);
  v_msg := v_msg || case when (r->>'ok')::boolean and r3->>'reason' = 'changed' then '✅' else '🔴 ' || r::text || r2::text || r3::text end || ' ⑫ 那一班後來改過，換班就不算數' || E'\n';

  -- ⑬ 店長自己的換班要別人核准
  select id into c1 from staff_shifts where store_id = v_store and work_on = k + 10 and staff_name = '測試丁';
  perform set_config('request.jwt.claims', json_build_object('sub', ud, 'role', 'authenticated')::text, true); r := public.staff_swap_ask_tx(c1, 'cover', array[sa]);
  perform set_config('request.jwt.claims', json_build_object('sub', ua, 'role', 'authenticated')::text, true); perform public.staff_swap_answer_tx((r->>'id')::uuid, true);
  perform set_config('request.jwt.claims', json_build_object('sub', ud, 'role', 'authenticated')::text, true); r2 := public.admin_swap_judge_tx((r->>'id')::uuid, true);
  perform set_config('request.jwt.claims', json_build_object('sub', uo, 'role', 'authenticated')::text, true); r3 := public.admin_swap_judge_tx((r->>'id')::uuid, true);
  v_msg := v_msg || case when r2->>'reason' = 'self' and (r3->>'ok')::boolean then '✅' else '🔴 ' || r::text || r2::text || r3::text end || ' ⑬ 店長不能核准自己的，執行長可以' || E'\n';

  -- ⑭ 連續 7 天、一天超過 12 小時會提醒（句子跟後台班表一樣）
  insert into staff_shifts (org_id, store_id, work_on, start_at, end_at, staff_name) select v_org, v_store, k + 30 + g, '11:00', '14:00', '測試丙' from generate_series(0, 5) g;
  v_msg := v_msg || case when exists (select 1 from public._shift_issues(v_org, sc, k + 36, 660, 840, '{}', true) z where z.t = '連續上班第 7 天，每 7 天要休 1 天') and public._shift_check(v_org, sc, k + 33, 840, 1439)->>'warn' = '一天 13 小時，最多 12 小時' then '✅' else '🔴 ' || (public._shift_check(v_org, sc, k + 33, 840, 1439))::text end || ' ⑭ 連續 7 天、一天太長會提醒' || E'\n';

  -- ⑮ 發布之後看得到幾個人看過
  perform set_config('request.jwt.claims', json_build_object('sub', uo, 'role', 'authenticated')::text, true); r := public.admin_roster_publish_tx(v_store, to_char(k + 5, 'YYYY-MM')); r2 := public.admin_roster_tx(v_store, to_char(k + 5, 'YYYY-MM'));
  perform set_config('request.jwt.claims', json_build_object('sub', ub, 'role', 'authenticated')::text, true); r4 := public.staff_my_shifts_tx();
  perform set_config('request.jwt.claims', json_build_object('sub', uo, 'role', 'authenticated')::text, true); r3 := public.admin_roster_tx(v_store, to_char(k + 5, 'YYYY-MM'));
  v_msg := v_msg || case when (r2->'seen'->>'n')::int = 0 and (r3->'seen'->>'n')::int = 1 and r4->'shifts' @> jsonb_build_array(jsonb_build_object('id', x1, 'a', 720)) then '✅' else '🔴 ' || r::text || coalesce((r2->'seen')::text, '-') || coalesce((r3->'seen')::text, '-') end || ' ⑮ 發布之後知道幾個人看過' || E'\n';

  -- ⑯ 薪水大約：總部看得到，店長看不到
  insert into staff_wages (org_id, staff_id, effective_on, pay_type, amount) values (v_org, sb, t - 1, 'hourly', 200);
  r := public.admin_roster_tx(v_store, to_char(k + 5, 'YYYY-MM')); perform set_config('request.jwt.claims', json_build_object('sub', ud, 'role', 'authenticated')::text, true); r2 := public.admin_roster_tx(v_store, to_char(k + 5, 'YYYY-MM'));
  v_msg := v_msg || case when (r->'cost'->>'sum')::numeric >= 600 and r2->'cost' = 'null' then '✅' else '🔴 ' || coalesce((r->'cost')::text, '-') || coalesce((r2->'cost')::text, '-') end || ' ⑯ 薪水大約只有總部看得到' || E'\n';

  -- ⑰ 總部固定時間：國定假日空出來、門市的人不能設、打卡看得到
  insert into staff (org_id, store_id, role, name) values (v_org, v_hq, 'floor', '測試行政') returning id into sh;
  r3 := public.admin_fixed_save_tx(sh, array[1, 2, 3, 4, 5], 540, 1080, 60);
  perform set_config('request.jwt.claims', json_build_object('sub', uo, 'role', 'authenticated')::text, true); r := public.admin_fixed_save_tx(sh, array[1, 2, 3, 4, 5], 540, 1080, 60); r2 := public.admin_fixed_save_tx(sa, array[1], 540, 1080, 60);
  r4 := public.admin_fixed_save_tx(sh, array[1, 2], 600, 1080, 0);      -- 改了從明天開始
  v_msg := v_msg || case when r3->>'reason' = 'forbidden' and (r->>'ok')::boolean and r2->>'reason' = 'not_hq' and (r4->>'from')::date = t + 1 and (select count(*) from staff_fixed_hours where staff_id = sh) = 2
      and (select count(*) from public._clock_shifts(v_org, sh, t + 1, t + 28)) = (select count(*) from generate_series(t + 1, t + 28, interval '1 day') g where extract(dow from g) in (1, 2) and not exists (select 1 from tw_holidays h where h.day = g::date))
      then '✅' else '🔴 ' || r::text || r2::text || r3::text || r4::text end || ' ⑰ 總部固定時間：假日空出來，改了從明天開始' || E'\n';

  raise exception E'migi_rollback\n%', v_msg;
end $$;
