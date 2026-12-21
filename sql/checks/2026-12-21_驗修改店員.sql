-- ============================================================================
-- 2026-12-21  行為測試：admin_update_staff_tx（修改店員）
-- 在 Dashboard 的 SQL Editor 跑。交易裡造一位假店員（掛在測試帳號會員上），
-- 用總部那一列的登入身分去改他，最後 raise 'migi_rollback' 整個回滾，什麼都不留。
-- 結果在錯誤訊息裡（硬規則 1.8：這份本來就不要留下東西，所以用 raise）。
-- ============================================================================
do $$
declare
  v_msg   text := '';
  v_hq    uuid;  v_hq_id uuid;  v_hq_name text;
  v_org   uuid;
  v_mem   uuid;
  v_s1    uuid;  v_s2 uuid;
  v_sid   uuid;
  v_r     jsonb;
  v_n     int;
  v_row   record;
begin
  select id, auth_uid, org_id, name into v_hq_id, v_hq, v_org, v_hq_name from staff where role = 'hq' and deleted_at is null and auth_uid is not null limit 1;
  select id into v_mem from members where is_test and deleted_at is null and org_id = v_org
     and id not in (select member_id from staff where member_id is not null) order by created_at limit 1;
  select id into v_s1 from stores where org_id = v_org and deleted_at is null and not is_virtual order by code limit 1;
  select id into v_s2 from stores where org_id = v_org and deleted_at is null and not is_virtual and id <> v_s1 order by code limit 1;
  if v_hq is null or v_mem is null or v_s1 is null or v_s2 is null then
    raise exception '⚪ 樣本不夠：總部登入身分 %／測試會員 %／門市 %、%', v_hq, v_mem, v_s1, v_s2;
  end if;

  insert into staff(org_id, member_id, store_id, name, role) values (v_org, v_mem, v_s1, '測試店員', 'floor') returning id into v_sid;

  -- 扮演總部
  perform set_config('request.jwt.claims', json_build_object('sub', v_hq, 'role', 'authenticated')::text, true);
  set local role authenticated;

  -- ① 改姓名與角色
  v_r := public.admin_update_staff_tx(v_sid, v_s1, 'manager', '  測試店長  ');
  v_msg := v_msg || case when (v_r->>'ok')::boolean and v_r->>'name' = '測試店長' and v_r->>'role' = 'manager'
    then '✅ ① 改姓名（前後空白去掉）與角色' else '🔴 ① ' || v_r::text end || E'\n';

  -- ② 換門市：同一列（staff_id 不變），這位會員還是只有一列
  v_r := public.admin_update_staff_tx(v_sid, v_s2, 'manager', '測試店長');
  reset role;
  select count(*) into v_n from staff where member_id = v_mem and deleted_at is null;
  select store_id, updated_by into v_row from staff where id = v_sid;
  set local role authenticated;
  v_msg := v_msg || case when (v_r->>'ok')::boolean and v_n = 1 and v_row.store_id = v_s2
    then '✅ ② 換門市是原地改：同一個 staff_id、沒有多出第二列' else '🔴 ② ' || v_r::text || ' 列數 ' || v_n end || E'\n';
  v_msg := v_msg || case when v_row.updated_by = v_hq_id
    then '✅ ③ updated_by 記的是登入的總部那一列' else '🔴 ③ updated_by = ' || coalesce(v_row.updated_by::text, 'null') end || E'\n';

  -- ④ 不限門市（空的）
  v_r := public.admin_update_staff_tx(v_sid, null, 'floor', '測試店員');
  v_msg := v_msg || case when (v_r->>'ok')::boolean and v_r->>'store_id' is null
    then '✅ ④ 門市可以改成不限門市' else '🔴 ④ ' || v_r::text end || E'\n';

  -- ⑤ 姓名空白
  v_r := public.admin_update_staff_tx(v_sid, v_s1, 'floor', '   ');
  v_msg := v_msg || case when v_r->>'reason' = 'name_required' then '✅ ⑤ 姓名空白擋下' else '🔴 ⑤ ' || v_r::text end || E'\n';

  -- ⑥ 角色不在四種之內
  v_r := public.admin_update_staff_tx(v_sid, v_s1, 'boss', '測試店員');
  v_msg := v_msg || case when v_r->>'reason' = 'invalid_role' then '✅ ⑥ 角色亂填擋下' else '🔴 ⑥ ' || v_r::text end || E'\n';

  -- ⑦ 門市不存在
  v_r := public.admin_update_staff_tx(v_sid, gen_random_uuid(), 'floor', '測試店員');
  v_msg := v_msg || case when v_r->>'reason' = 'store_not_found' then '✅ ⑦ 不存在的門市擋下' else '🔴 ⑦ ' || v_r::text end || E'\n';

  -- ⑧ 改自己的角色
  v_r := public.admin_update_staff_tx(v_hq_id, null, 'floor', '總部');
  v_msg := v_msg || case when v_r->>'reason' = 'self_role' then '✅ ⑧ 不能改自己的角色' else '🔴 ⑧ ' || v_r::text end || E'\n';

  -- ⑨ 改自己的姓名（角色不變）可以 —— 正對照，⑧ 不是一律擋自己
  v_r := public.admin_update_staff_tx(v_hq_id, null, 'hq', v_hq_name);
  v_msg := v_msg || case when (v_r->>'ok')::boolean then '✅ ⑨ 角色不變時可以改自己（只擋改角色）' else '🔴 ⑨ ' || v_r::text end || E'\n';

  -- ⑩ 被移除的店員改不到
  reset role;
  update staff set deleted_at = now() where id = v_sid;
  set local role authenticated;
  v_r := public.admin_update_staff_tx(v_sid, v_s1, 'floor', '測試店員');
  v_msg := v_msg || case when v_r->>'reason' = 'not_found' then '✅ ⑩ 已移除的店員改不到' else '🔴 ⑩ ' || v_r::text end || E'\n';

  -- ⑪ 不是店員的登入身分（會員 App 的 session）→ 沒權限
  perform set_config('request.jwt.claims', json_build_object('sub', gen_random_uuid(), 'role', 'authenticated')::text, true);
  v_r := public.admin_update_staff_tx(v_hq_id, null, 'floor', 'x');
  v_msg := v_msg || case when v_r->>'reason' = 'forbidden' then '✅ ⑪ 不是總部的人叫了被擋' else '🔴 ⑪ ' || v_r::text end;

  reset role;
  raise exception 'migi_rollback%', E'\n' || v_msg;
end $$;
