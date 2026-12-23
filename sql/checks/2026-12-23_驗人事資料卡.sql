-- ============================================================
-- 2026-12-23 行為測試：人事資料卡（配 sql/pending/2026-12-23_人事資料卡.sql，先跑那一份）
-- 🔴 要在 Supabase Dashboard 跑（唯讀 MCP 寫不進去）；整段做完就 raise migi_rollback，
--   **一列都不會留下**（硬規則 1：故意不要提交的那一種才用 raise）
-- 用執行長的身分叫後台函式，跟按畫面上的按鈕走同一條路；再換成店長與一般客人確認全部被擋
-- ============================================================
do $$
declare
  v_msg text := '';
  v_today date := (now() at time zone 'Asia/Taipei')::date;
  v_store uuid := '22222222-2222-2222-2222-222222222222';   -- MAYU 高雄自由店
  v_org uuid; v_owner uuid; v_me uuid; v_guest uuid; v_mem uuid; v_r jsonb; v_a uuid; v_b uuid; v_item uuid; v_file uuid; v_path text; v_row jsonb; v_r2 jsonb; v_r3 jsonb; v_t jsonb; v_n int; v_n2 int;
  v_min int; v_next_day date; v_next int;
begin
  select org_id into v_org from stores where id = v_store;
  select auth_uid, id into v_owner, v_me from staff where role = 'owner' and deleted_at is null and auth_uid is not null order by created_at limit 1;
  select u.id into v_guest from auth.users u where u.email like 'test0%@migi.invalid' and not exists (select 1 from staff s where s.auth_uid = u.id) order by u.email limit 1;
  select m.id into v_mem from members m where m.org_id = v_org and m.is_test and m.deleted_at is null
     and not exists (select 1 from staff s where s.member_id = m.id) order by m.created_at limit 1;
  select hourly into v_min from min_wages where effective_on <= v_today order by effective_on desc limit 1;
  select effective_on, hourly into v_next_day, v_next from min_wages where effective_on > v_today order by effective_on limit 1;
  if v_org is null or v_owner is null or v_guest is null or v_mem is null or v_min is null then
    raise exception '🔴 樣本不齊：門市 % 執行長 % 客人 % 測試會員 % 基本工資 %', v_org, v_owner, v_guest, v_mem, v_min;
  end if;
  perform set_config('request.jwt.claims', json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);

  -- ① 先建檔：還沒綁會員
  v_r := public.admin_hr_create_tx(jsonb_build_object('name', '測試新人甲', 'store_id', v_store, 'hired_on', v_today - 10, 'employment', 'part_time'));
  v_a := (v_r->>'staff_id')::uuid;
  v_msg := v_msg || case when (v_r->>'ok')::boolean and (select member_id is null and role = 'floor' and store_id = v_store from staff where id = v_a)
                          and (select hired_on = v_today - 10 and employment = 'part_time' from staff_hr where staff_id = v_a) then '✅' else '🔴' end
        || ' ① 還沒註冊會員的人可以先建檔：' || v_r::text || E'\n';
  v_msg := v_msg || case when public.admin_hr_create_tx('{"name":" "}')->>'reason' = 'name_required'
                          and public.admin_hr_create_tx('{"name":"a","role":"owner"}')->>'reason' = 'invalid_role' then '✅' else '🔴' end
        || ' ① 沒名字、想直接建成執行長都擋下' || E'\n';

  -- ② 人事資料：身分證字號與銀行帳號加密、畫面只給遮住的樣子
  v_r := public.admin_hr_save_tx(v_a, jsonb_build_object('employment', 'part_time', 'hired_on', v_today - 10, 'gender', 'F', 'birthday', '2000-02-29',
           'id_no', ' a223456789 ', 'address', '高雄市左營區自由二路 1 號', 'emergency_name', '王媽媽', 'emergency_relation', '母', 'emergency_phone', '0912000111',
           'bank_name', '812 台新國際商業銀行', 'bank_account', '2068-1000-123456', 'bank_holder', '測試新人甲'));
  v_msg := v_msg || case when (v_r->>'ok')::boolean
                          and (select id_no_mask = 'A22****789' and bank_account_mask = '**********3456' and id_no_enc is not null
                                      and position('223456789' in encode(id_no_enc, 'escape')) = 0 from staff_hr where staff_id = v_a) then '✅' else '🔴' end
        || ' ② 存人事資料：表裡只有密文與遮住的樣子' || E'\n';
  v_row := public.admin_hr_card_tx(v_a);
  v_msg := v_msg || case when v_row #>> '{staff,id_no_mask}' = 'A22****789' and v_row::text not like '%A223456789%' and v_row::text not like '%20681000123456%'
                          then '✅' else '🔴' end || ' ② 資料卡回傳裡沒有完整的字號與帳號' || E'\n';
  v_r  := public.admin_hr_reveal_tx(v_a, 'id_no');
  v_r2 := public.admin_hr_reveal_tx(v_a, 'bank_account');
  v_r3 := public.admin_hr_reveal_tx(v_a, 'note');
  v_msg := v_msg || case when v_r->>'value' = 'A223456789' and v_r2->>'value' = '20681000123456' and v_r3->>'reason' = 'bad_field'
                          and (select count(*) from staff_hr_audit where staff_id = v_a and action = 'reveal') = 2 then '✅' else '🔴' end
        || ' ② 按了才看得到完整的，看一次記一次（2 次）' || E'\n';
  -- 只送地址：其他每一格都要留著；帶空字串：清掉
  v_r := public.admin_hr_save_tx(v_a, jsonb_build_object('address', '改過的地址'));
  v_msg := v_msg || case when (select id_no_mask = 'A22****789' and address = '改過的地址' and bank_account_mask is not null and employment = 'part_time' and gender = 'F'
                                      and hired_on = v_today - 10 and birthday = '2000-02-29' and emergency_name = '王媽媽' and bank_name is not null from staff_hr where staff_id = v_a) then '✅' else '🔴' end
        || ' ② 只改住址，其他每一格都不會被清掉' || E'\n';
  v_r := public.admin_hr_save_tx(v_a, jsonb_build_object('bank_account', ''));
  v_msg := v_msg || case when (select bank_account_enc is null and bank_account_mask is null and id_no_enc is not null from staff_hr where staff_id = v_a) then '✅' else '🔴' end
        || ' ② 把帳號清空才會清掉' || E'\n';

  -- ③ 該擋的
  v_msg := v_msg || case when public.admin_hr_save_tx(v_a, '{"id_no":"12345"}')->>'reason' = 'bad_id_no'
      and public.admin_hr_save_tx(v_a, '{"bank_account":"12ab"}')->>'reason' = 'bad_account'
      and public.admin_hr_save_tx(v_a, '{"employment":"boss"}')->>'reason' = 'bad_employment'
      and public.admin_hr_save_tx(v_a, jsonb_build_object('birthday', v_today + 1))->>'reason' = 'bad_birthday'
      and public.admin_hr_save_tx(v_a, jsonb_build_object('birthday', v_today - 3650, 'hired_on', v_today))->>'reason' = 'too_young'
      and public.admin_hr_save_tx(v_a, jsonb_build_object('hired_on', '2005-01-01'))->>'reason' = 'too_young'
      and public.admin_hr_save_tx(gen_random_uuid(), '{}')->>'reason' = 'not_found'
      then '✅' else '🔴' end || ' ③ 字號格式不對、帳號有英文、生日在未來、到職未滿 15 歲、找不到人都擋下' || E'\n';

  -- ④ 時薪：低於基本工資擋下；同一天不能兩筆
  v_msg := v_msg || case when public.admin_hr_wage_save_tx(v_a, jsonb_build_object('effective_on', v_today - 10, 'pay_type', 'hourly', 'amount', v_min - 1))->>'reason' = 'below_min'
      and public.admin_hr_wage_save_tx(v_a, jsonb_build_object('effective_on', v_today - 10, 'pay_type', 'hourly', 'amount', 196.5))->>'reason' = 'bad_amount'
      and public.admin_hr_wage_save_tx(v_a, jsonb_build_object('pay_type', 'hourly', 'amount', 200))->>'reason' = 'no_day'
      then '✅' else '🔴' end || ' ④ 時薪低於基本工資 ' || v_min || '、有小數、沒填生效日都擋下' || E'\n';
  v_r := public.admin_hr_wage_save_tx(v_a, jsonb_build_object('effective_on', v_today - 10, 'pay_type', 'hourly', 'amount', v_min, 'reason', '到職'));
  v_msg := v_msg || case when (v_r->>'ok')::boolean
      and public.admin_hr_wage_save_tx(v_a, jsonb_build_object('effective_on', v_today - 10, 'pay_type', 'hourly', 'amount', v_min + 4))->>'reason' = 'dup_day'
      and (select amount = v_min and effective_on = v_today - 10 from public._staff_wage_on(v_a, v_today))
      and (select count(*) = 0 from public._staff_wage_on(v_a, v_today - 11))
      then '✅' else '🔴' end || ' ④ 登記時薪 ' || v_min || '；同一天第二筆擋下；到職前那天沒有薪資' || E'\n';
  select i into v_row from jsonb_array_elements(public.admin_hr_staff_tx()->'rows') i where i->>'staff_id' = v_a::text;
  v_msg := v_msg || case when (v_row->>'wage')::int = v_min and not (v_row->>'below_min')::boolean
                          and not (v_row->>'gone')::boolean and not (v_row->>'sys')::boolean
                          and (v_next is null or (v_row->>'below_next')::boolean = (v_min < v_next)) then '✅' else '🔴' end
        || ' ④ 清單：時薪 ' || (v_row->>'wage') || '、還要做的事 ' || (v_row->>'todo') || ' 件、明年要不要調：' || (v_row->>'below_next') || E'\n';
  -- 還要做的事：薪資登記了 ⇒ 那一項自己變成做完；帳號剛被清掉 ⇒ 資料只缺薪資帳戶；保險 5 種
  v_t := public.admin_hr_card_tx(v_a)->'todos';
  select count(*) into v_n from jsonb_array_elements(v_t) t where not (t->>'done')::boolean;
  v_msg := v_msg || case when exists (select 1 from jsonb_array_elements(v_t) t where t->>'key' = 'wage' and (t->>'done')::boolean)
      and exists (select 1 from jsonb_array_elements(v_t) t where t->>'key' = 'card' and not (t->>'done')::boolean and t->'lack' = '["薪資帳戶"]')
      and exists (select 1 from jsonb_array_elements(v_t) t where t->>'key' = 'ins' and not (t->>'done')::boolean and (t->>'left')::int = 5)
      and not exists (select 1 from jsonb_array_elements(v_t) t where t->>'flow' = 'offboard')
      and v_n = (v_row->>'todo')::int then '✅' else '🔴' end
        || ' ④ 還要做的事：薪資自己變成做完、資料只差薪資帳戶、保險 5 種；資料卡與清單的件數一樣（' || v_n || '）' || E'\n';
  if v_next is not null and v_min < v_next then
    v_msg := v_msg || case when public.admin_hr_wage_save_tx(v_a, jsonb_build_object('effective_on', v_next_day, 'pay_type', 'hourly', 'amount', v_next - 1))->>'reason' = 'below_min' then '✅' else '🔴' end
          || ' ④ ' || v_next_day || ' 起時薪低於 ' || v_next || ' 擋下' || E'\n';
    v_r := public.admin_hr_raise_to_min_tx(v_next_day);
    select i into v_row from jsonb_array_elements(public.admin_hr_staff_tx()->'rows') i where i->>'staff_id' = v_a::text;
    v_msg := v_msg || case when (v_r->>'n')::int >= 1 and v_r->'names' ? '測試新人甲' and not (v_row->>'below_next')::boolean and (v_row->>'wage')::int = v_min
                            and (select amount = v_next from public._staff_wage_on(v_a, v_next_day))
                            and (public.admin_hr_raise_to_min_tx(v_next_day)->>'n')::int = 0 then '✅' else '🔴' end
          || ' ④ 一次調到新基本工資：' || (v_r->>'n') || ' 位，今天照舊 ' || v_min || '、' || v_next_day || ' 起 ' || v_next || '；再按一次是 0 位' || E'\n';
  else
    v_msg := v_msg || '⚪ ④ 沒有下一期基本工資，一次調整那一格測不了' || E'\n';
  end if;

  -- ⑤ 投保
  v_msg := v_msg || case when public.admin_hr_insurance_save_tx(v_a, '[{"kind":"pension","status":"insured","employer_rate":5}]')->>'reason' = 'low_rate'
      and public.admin_hr_insurance_save_tx(v_a, '[{"kind":"life","status":"insured"}]')->>'reason' = 'bad_kind'
      and public.admin_hr_insurance_save_tx(v_a, '[{"kind":"labor","status":"insured","start_on":"2026-05-01","end_on":"2026-04-01"}]')->>'reason' = 'bad_dates'
      and (select count(*) from staff_insurance where staff_id = v_a) = 0
      then '✅' else '🔴' end || ' ⑤ 勞退低於 6%、種類不對、日期顛倒都擋下，而且沒有存到一半' || E'\n';
  v_r := public.admin_hr_insurance_save_tx(v_a, jsonb_build_array(
           jsonb_build_object('kind', 'accident', 'status', 'insured', 'insured_amount', 29500, 'start_on', v_today - 10),
           jsonb_build_object('kind', 'health', 'status', 'elsewhere', 'insured_amount', 11100, 'note', '跟著爸爸保'),
           jsonb_build_object('kind', 'pension', 'status', 'insured', 'insured_amount', 11100, 'start_on', v_today - 10)));
  select t into v_row from jsonb_array_elements(public._staff_todos(v_a)) t where t->>'key' = 'ins';
  v_msg := v_msg || case when (v_r->>'ok')::boolean and (v_row->>'left')::int = 2 and not (v_row->>'done')::boolean
                          and (select employer_rate = 6 from staff_insurance where staff_id = v_a and kind = 'pension')
                          and (select insured_amount is null and note = '跟著爸爸保' from staff_insurance where staff_id = v_a and kind = 'health')
                          and jsonb_array_length(public.admin_hr_card_tx(v_a)->'insurance') = 5 then '✅' else '🔴' end
        || ' ⑤ 存投保：登記了 3 種、還有 2 種；勞退沒填就是 6%；在別處保的不留投保薪資' || E'\n';
  v_r := public.admin_hr_insurance_save_tx(v_a, '[{"kind":"labor","status":"none"},{"kind":"employment","status":"none"}]');
  v_msg := v_msg || case when exists (select 1 from jsonb_array_elements(public._staff_todos(v_a)) t where t->>'key' = 'ins' and (t->>'done')::boolean)
                          and (select count(*) from staff_insurance where staff_id = v_a and status <> 'unknown') = 5 then '✅' else '🔴' end
        || ' ⑤ 剩下兩種分開存，前三種還在；五種都有答案，「登記保險」自己變成做完' || E'\n';

  -- ⑥ 綁會員
  v_r := public.admin_hr_link_member_tx(v_a, v_mem);
  v_msg := v_msg || case when (v_r->>'ok')::boolean and (select member_id = v_mem from staff where id = v_a) then '✅' else '🔴' end || ' ⑥ 綁上會員：' || v_r::text || E'\n';
  v_b := (public.admin_hr_create_tx(jsonb_build_object('name', '測試新人乙', 'store_id', v_store))->>'staff_id')::uuid;
  v_msg := v_msg || case when public.admin_hr_link_member_tx(v_b, v_mem)->>'reason' = 'duplicate'
                          and public.admin_hr_link_member_tx(v_b, gen_random_uuid())->>'reason' = 'member_not_found' then '✅' else '🔴' end
        || ' ⑥ 同一位會員在同一間店綁第二次、不存在的會員都擋下' || E'\n';

  -- ⑦ 轉角色：異動紀錄與修改紀錄自己長出來
  v_r := public.admin_update_staff_tx(v_a, v_store, 'manager', '測試新人甲');
  v_msg := v_msg || case when (v_r->>'ok')::boolean
                          and (select count(*) = 1 and min(from_role) = 'floor' and min(to_role) = 'manager' and min(effective_on) = v_today from staff_changes where staff_id = v_a)
                          and exists (select 1 from staff_hr_audit where staff_id = v_a and tbl = 'staff' and action = 'edit' and field = 'role' and old_value = 'floor' and new_value = 'manager' and by_staff_id = v_me)
                          and exists (select 1 from staff_hr_audit where staff_id = v_a and tbl = 'staff_hr' and field = 'address' and new_value = '改過的地址')
                          and not exists (select 1 from staff_hr_audit where staff_id = v_a and (coalesce(old_value, '') || coalesce(new_value, '')) like '%A223456789%')
                          then '✅' else '🔴' end || ' ⑦ 改成店長：異動一列、修改紀錄記到是誰改的，而且紀錄裡沒有完整字號' || E'\n';

  -- ⑧ 文件
  v_path := v_org || '/hr/' || v_a || '/contract.pdf';
  v_r := public.admin_hr_file_add_tx(v_a, v_path, jsonb_build_object('kind', 'contract', 'name', '勞動契約.pdf', 'doc_version', '2026-12', 'signed_on', v_today - 10));
  v_file := (v_r->>'id')::uuid;
  v_msg := v_msg || case when (v_r->>'ok')::boolean and public._asset_file_ok(v_path, true) and public._asset_file_ok(v_path, false)
                          and public.admin_hr_file_add_tx(v_a, v_org || '/hr/' || v_b || '/x.pdf', '{"kind":"contract"}')->>'reason' = 'bad_path'
                          and public.admin_hr_file_add_tx(v_a, v_path || '2', '{"kind":"selfie"}')->>'reason' = 'bad_kind'
                          and not public._asset_file_ok(v_org || '/hr/' || gen_random_uuid() || '/a.pdf', true) then '✅' else '🔴' end
        || ' ⑧ 附契約：執行長傳得上去、看得到；別人的路徑、不存在的人、種類不對都擋下' || E'\n';
  v_r2 := public.admin_hr_file_add_tx(v_a, v_path || '3', jsonb_build_object('kind', 'health', 'name', '體檢.jpg', 'expires_on', v_today + 20));
  v_r3 := public.admin_hr_file_add_tx(v_a, v_path || '4', jsonb_build_object('kind', 'cert', 'name', '很久才到期', 'expires_on', v_today + 200));
  v_t := public._staff_todos(v_a);
  v_msg := v_msg || case when exists (select 1 from jsonb_array_elements(v_t) t where t->>'key' = 'contract' and (t->>'done')::boolean)
      and exists (select 1 from jsonb_array_elements(v_t) t where t->>'key' = 'consent' and not (t->>'done')::boolean)
      and (select count(*) = 1 and min(t->>'label') = '體檢.jpg' from jsonb_array_elements(v_t) t where t->>'flow' = 'expire') then '✅' else '🔴' end
        || ' ⑧ 契約傳了自己變成做完、同意書還沒；60 天內到期的體檢列進來，很久才到期的沒有' || E'\n';
  v_r  := public.admin_hr_file_delete_tx(v_file);
  v_r2 := public.admin_hr_file_delete_tx(v_file);
  v_msg := v_msg || case when v_r->>'path' = v_path and v_r2->>'reason' = 'not_found' then '✅' else '🔴' end
        || ' ⑧ 刪除文件回傳要清掉的路徑，刪第二次說找不到' || E'\n';

  -- ⑨ 人按「做完了」的那幾項；系統判斷的不給按
  select id into v_item from hr_check_items where org_id = v_org and flow = 'training' and auto_key is null order by sort limit 1;
  select count(*) into v_n  from jsonb_array_elements(public._staff_todos(v_a)) t where not (t->>'done')::boolean;
  v_r := public.admin_hr_check_set_tx(v_a, v_item, true, '當面確認');
  select count(*) into v_n2 from jsonb_array_elements(public._staff_todos(v_a)) t where not (t->>'done')::boolean;
  v_msg := v_msg || case when (v_r->>'ok')::boolean and v_n2 = v_n - 1
                          and exists (select 1 from jsonb_array_elements(public._staff_todos(v_a)) t where t->>'id' = v_item::text and (t->>'done')::boolean and t->>'by' is not null) then '✅' else '🔴' end
        || ' ⑨ 按「做完了」少一件（' || v_n || ' → ' || v_n2 || '），記下是誰按的' || E'\n';
  v_r := public.admin_hr_check_set_tx(v_a, v_item, false);
  v_msg := v_msg || case when (select count(*) from staff_checks where staff_id = v_a) = 0
                          and exists (select 1 from staff_hr_audit where staff_id = v_a and tbl = 'staff_checks' and action = 'remove') then '✅' else '🔴' end
        || ' ⑨ 取消，修改紀錄留著' || E'\n';
  v_r := public.admin_hr_save_tx(v_a, jsonb_build_object('hired_on', v_today - 200));
  v_t := public._staff_todos(v_a);
  v_r := public.admin_hr_save_tx(v_a, jsonb_build_object('hired_on', v_today - 10));
  v_msg := v_msg || case when not exists (select 1 from jsonb_array_elements(v_t) t where not t ? 'key')
      and exists (select 1 from jsonb_array_elements(v_t) t where t->>'key' = 'ins')
      and exists (select 1 from jsonb_array_elements(public._staff_todos(v_a)) t where t->>'flow' = 'training') then '✅' else '🔴' end
        || ' ⑨ 到職超過 90 天的老店員不列訓練與交付鑰匙；10 天的新人有列' || E'\n';
  v_r := public.admin_hr_check_set_tx(v_a, (select id from hr_check_items where org_id = v_org and auto_key = 'ins'), true);
  v_msg := v_msg || case when v_r->>'reason' = 'auto' and (select count(*) from staff_checks where staff_id = v_a) = 0 then '✅' else '🔴' end || ' ⑨ 系統自己判斷的那幾項不能手動按' || E'\n';
  v_r := public.admin_hr_check_item_save_tx(null, '{"flow":"onboard","label":"測試項目"}');
  v_r2 := public.admin_hr_check_item_save_tx(null, '{"flow":"x","label":"a"}');
  v_r3 := public.admin_hr_check_item_save_tx((v_r->>'id')::uuid, '{"label":"改名","active":false}');
  v_msg := v_msg || case when (v_r->>'ok')::boolean and v_r2->>'reason' = 'bad_flow' and (v_r3->>'ok')::boolean
                          and (select label = '改名' and not is_active from hr_check_items where id = (v_r->>'id')::uuid) then '✅' else '🔴' end
        || ' ⑨ 清單項目可以新增、改名、停用' || E'\n';

  -- ⑩ 離職與復職
  v_msg := v_msg || case when public.admin_hr_leave_tx(v_a, jsonb_build_object('left_on', v_today + 1, 'reason', 'resign'))->>'reason' = 'future'
      and public.admin_hr_leave_tx(v_a, jsonb_build_object('left_on', v_today))->>'reason' = 'bad_reason'
      and public.admin_hr_leave_tx(v_a, jsonb_build_object('left_on', v_today - 30, 'reason', 'resign'))->>'reason' = 'bad_dates'
      and public.admin_hr_leave_tx(v_me, jsonb_build_object('left_on', v_today, 'reason', 'resign'))->>'reason' = 'self'
      then '✅' else '🔴' end || ' ⑩ 離職日在未來、沒選原因、早於到職日、辦自己的離職都擋下' || E'\n';
  update stores set on_duty_staff_id = v_a, on_duty_since = now() where id = v_store;
  v_r := public.admin_hr_leave_tx(v_a, jsonb_build_object('left_on', v_today, 'reason', 'resign', 'note', '回學校'));
  select i into v_row from jsonb_array_elements(public.admin_hr_staff_tx()->'rows') i where i->>'staff_id' = v_a::text;
  v_msg := v_msg || case when (v_r->>'ok')::boolean and (select deleted_at is not null from staff where id = v_a)
                          and (select left_on = v_today and leave_reason = 'resign' from staff_hr where staff_id = v_a)
                          and (select on_duty_staff_id is null from stores where id = v_store)
                          and (v_row->>'gone')::boolean and public.admin_hr_card_tx(v_a) #>> '{staff,leave_note}' = '回學校'
                          and not exists (select 1 from jsonb_array_elements(public.list_staff_tx(v_org)->'rows') i where i->>'staff_id' = v_a::text) then '✅' else '🔴' end
        || ' ⑩ 辦離職：登不進去、當班清掉、資料卡還查得到，舊的店員清單不再列他' || E'\n';
  v_t := public._staff_todos(v_a);
  v_r2 := public.admin_hr_insurance_save_tx(v_a, jsonb_build_array(
            jsonb_build_object('kind', 'accident', 'status', 'insured', 'insured_amount', 29500, 'start_on', v_today - 10, 'end_on', v_today),
            jsonb_build_object('kind', 'pension', 'status', 'insured', 'insured_amount', 11100, 'start_on', v_today - 10, 'end_on', v_today)));
  v_msg := v_msg || case when not exists (select 1 from jsonb_array_elements(v_t) t where t->>'flow' <> 'offboard')
      and exists (select 1 from jsonb_array_elements(v_t) t where t->>'key' = 'ins_end' and not (t->>'done')::boolean and (t->>'left')::int = 2) then '✅' else '🔴' end
        || ' ⑩ 離職之後只列離職要做的事，還有 2 種保險要退' || E'\n';
  v_msg := v_msg || case when exists (select 1 from jsonb_array_elements(public._staff_todos(v_a)) t where t->>'key' = 'ins_end' and (t->>'done')::boolean) then '✅' else '🔴' end
        || ' ⑩ 兩種都填了退保日，「退保」自己變成做完' || E'\n';
  v_msg := v_msg || case when public.admin_hr_link_member_tx(v_a, v_mem)->>'reason' = 'gone' then '✅' else '🔴' end || ' ⑩ 離職的人不能再綁會員' || E'\n';
  v_r := public.admin_hr_rejoin_tx(v_a, v_today);
  v_msg := v_msg || case when (v_r->>'ok')::boolean and (select deleted_at is null from staff where id = v_a)
                          and (select left_on is null and leave_reason is null and hired_on = v_today from staff_hr where staff_id = v_a)
                          and public.admin_hr_rejoin_tx(v_a)->>'reason' = 'not_gone' then '✅' else '🔴' end || ' ⑩ 復職：恢復登入、離職日清掉；在職的人再按一次被擋' || E'\n';

  -- ⑪ 店長：看不到人事資料（把測試新人甲綁上一個登入身分，用他的身分叫）
  update staff set auth_uid = v_guest where id = v_a;
  perform set_config('request.jwt.claims', json_build_object('sub', v_guest, 'role', 'authenticated')::text, true);
  v_msg := v_msg || case when (select role from public.current_staff()) = 'manager'
      and public.admin_hr_staff_tx()->>'reason' = 'forbidden' and public.admin_hr_card_tx(v_a)->>'reason' = 'forbidden'
      and public.admin_hr_reveal_tx(v_a, 'id_no')->>'reason' = 'forbidden' and public.admin_hr_save_tx(v_a, '{}')->>'reason' = 'forbidden'
      and public.admin_hr_wage_save_tx(v_a, '{}')->>'reason' = 'forbidden' and public.admin_hr_leave_tx(v_b, '{}')->>'reason' = 'forbidden'
      and not coalesce(public._asset_file_ok(v_path, false), false)
      then '✅' else '🔴' end || ' ⑪ 店長：清單、資料卡、看字號、改資料、改薪資、辦離職、看文件全部被擋' || E'\n';
  perform set_config('request.jwt.claims', json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  v_msg := v_msg || case when public.admin_hr_link_member_tx(v_a, v_mem)->>'reason' = 'signed_in' then '✅' else '🔴' end || ' ⑪ 已經登入過的身分不能換成另一位會員' || E'\n';
  update staff set auth_uid = null where id = v_a;

  -- ⑫ 一般客人：全部被擋
  perform set_config('request.jwt.claims', (select json_build_object('sub', u.id, 'role', 'authenticated', 'app_metadata', u.raw_app_meta_data)::text from auth.users u where u.id = v_guest), true);
  v_msg := v_msg || case when public.admin_hr_staff_tx()->>'reason' = 'forbidden' and public.admin_hr_card_tx(v_a)->>'reason' = 'forbidden'
      and public.admin_hr_create_tx('{"name":"a"}')->>'reason' = 'forbidden' and public.admin_hr_link_member_tx(v_b, v_mem)->>'reason' = 'forbidden'
      and public.admin_hr_save_tx(v_a, '{}')->>'reason' = 'forbidden' and public.admin_hr_reveal_tx(v_a, 'id_no')->>'reason' = 'forbidden'
      and public.admin_hr_wage_save_tx(v_a, '{}')->>'reason' = 'forbidden' and public.admin_hr_wage_delete_tx(gen_random_uuid())->>'reason' = 'forbidden'
      and public.admin_hr_raise_to_min_tx(v_today)->>'reason' = 'forbidden' and public.admin_hr_insurance_save_tx(v_a, '[]')->>'reason' = 'forbidden'
      and public.admin_hr_file_add_tx(v_a, 'x', '{}')->>'reason' = 'forbidden' and public.admin_hr_file_delete_tx(v_file)->>'reason' = 'forbidden'
      and public.admin_hr_check_set_tx(v_a, v_item, true)->>'reason' = 'forbidden' and public.admin_hr_check_item_save_tx(null, '{}')->>'reason' = 'forbidden'
      and public.admin_hr_leave_tx(v_a, '{}')->>'reason' = 'forbidden' and public.admin_hr_rejoin_tx(v_a)->>'reason' = 'forbidden'
      and not coalesce(public._asset_file_ok(v_path, false), false)
      then '✅' else '🔴' end || ' ⑫ 一般客人：十六支全部被擋，文件也看不到' || E'\n';

  raise exception 'migi_rollback';
exception when others then
  if sqlerrm = 'migi_rollback' then
    perform set_config('migi.t', v_msg, true);
  else
    perform set_config('migi.t', v_msg || '🔴 中途出錯：' || sqlerrm, true);
  end if;
end $$;
select coalesce(nullif(current_setting('migi.t', true), ''), '🔴 沒有訊息') as "行為測試（全部回滾）";
