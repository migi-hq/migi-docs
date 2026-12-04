/* ============================================================
   驗費用分類管理：新增、改名、同名、科目清單、停用、刪除、停用後的帶入與提醒、權限
   2026-12-04 · 搭配 sql/pending/2026-12-04_費用分類管理.sql（要先跑那一份）

   🔴 會寫入，但最後一定整個回滾（raise 'migi_rollback'），資料庫不會留下任何一筆。要在 Supabase SQL Editor 跑。
   身分：用總部 Email 帳號（staff.role = hq 的 auth_uid）當 JWT，跟後台登入的人走同一條 can('finance.write')。
   樣本：一間實體門市、2019 年的日期（那一年沒有任何登記）。
   ============================================================ */
do $$
declare
  v_uid   uuid;
  v_store uuid;
  v_msg   text := '';
  v_j     jsonb;
  v_code  text;
  v_x     text;
  v_e1    uuid;
  v_e2    uuid;
  v_n     int;
begin
  begin
    select s.auth_uid into v_uid from staff s
     where s.deleted_at is null and s.role in ('hq', 'owner') and s.auth_uid is not null
     order by s.role limit 1;
    select s.id into v_store from stores s
     where s.deleted_at is null and not coalesce(s.is_virtual, false)
       and not exists (select 1 from fin_entries e where e.store_id = s.id and e.entry_date < '2020-01-01')
     order by s.created_at limit 1;
    if v_uid is null or v_store is null then
      v_msg := '🔴 找不到總部帳號或門市，整份測不了';
      raise exception 'migi_rollback';
    end if;
    perform set_config('request.jwt.claims', json_build_object('sub', v_uid, 'role', 'authenticated')::text, true);

    -- ⓐ 新增：掛在營運底下，代碼由後端產生
    v_j := public.admin_fin_category_save_tx(null, 'grp_ops', '測試冷氣保養', '修繕費', 'variable');
    v_code := v_j->>'code';
    v_msg := v_msg || E'\n' || case when (v_j->>'ok')::boolean and v_code like 'ops\_%'
                                     and exists (select 1 from fin_categories where code = v_code and parent_code = 'grp_ops'
                                                  and label = '測試冷氣保養' and account = '修繕費' and cost_behavior = 'variable' and is_active)
                                    then '✅' else '🔴' end || ' ⓐ 新增：' || coalesce(v_j::text, 'null');

    -- ⓑ 同名（前後多空白）擋下
    v_j := public.admin_fin_category_save_tx(null, 'grp_adm', '  測試冷氣保養 ', '修繕費', 'variable');
    v_msg := v_msg || E'\n' || case when v_j->>'reason' = 'dup_label' then '✅' else '🔴' end || ' ⓑ 同名：' || coalesce(v_j->>'reason', 'null');

    -- ⓒ 科目不在清單擋下；空白名稱擋下；大類找不到擋下
    v_x := coalesce(public.admin_fin_category_save_tx(null, 'grp_ops', '亂打一個', '亂打的科目', 'variable')->>'reason', 'null')
        || '／' || coalesce(public.admin_fin_category_save_tx(null, 'grp_ops', '   ', '修繕費', 'variable')->>'reason', 'null')
        || '／' || coalesce(public.admin_fin_category_save_tx(null, 'grp_nope', '亂打一個', '修繕費', 'variable')->>'reason', 'null');
    v_msg := v_msg || E'\n' || case when v_x = 'bad_account／empty_label／bad_parent' then '✅' else '🔴' end || ' ⓒ 不合法的輸入：' || v_x;

    -- ⓓ 改名、改科目、改固定；大類不跟著換（p_parent 傳別的也一樣）
    v_j := public.admin_fin_category_save_tx(v_code, 'grp_adm', '冷氣保養', '雜項購置', 'fixed');
    v_msg := v_msg || E'\n' || case when (v_j->>'ok')::boolean
                                     and exists (select 1 from fin_categories where code = v_code and parent_code = 'grp_ops'
                                                  and label = '冷氣保養' and account = '雜項購置' and cost_behavior = 'fixed'
                                                  and updated_by_staff_id is not null)
                                    then '✅' else '🔴' end || ' ⓓ 修改（大類維持營運、記了誰改的）：' || coalesce(v_j::text, 'null');

    -- ⓔ 管理面板讀得到它，沒登記過
    v_j := public.admin_fin_categories_tx();
    v_msg := v_msg || E'\n' || case when (v_j->>'ok')::boolean
                                     and jsonb_array_length(v_j->'accounts') = 26 and jsonb_array_length(v_j->'groups') = 6
                                     and exists (select 1 from jsonb_array_elements(v_j->'items') i
                                                  where i->>'code' = v_code and (i->>'n')::int = 0 and not (i->>'used')::boolean)
                                    then '✅' else '🔴' end
          || ' ⓔ 面板：科目 ' || coalesce(jsonb_array_length(v_j->'accounts')::text, '?') || '、大類 ' || coalesce(jsonb_array_length(v_j->'groups')::text, '?');

    -- ⓕ 沒登記過的可以刪
    v_j := public.admin_fin_category_delete_tx(v_code);
    v_msg := v_msg || E'\n' || case when (v_j->>'ok')::boolean and not exists (select 1 from fin_categories where code = v_code)
                                    then '✅' else '🔴' end || ' ⓕ 刪掉沒用過的：' || coalesce(v_j::text, 'null');

    -- 重建一個來測「登記過」：2019-03 一筆每月固定、一筆不固定
    v_code := public.admin_fin_category_save_tx(null, 'grp_ops', '測試除濕機', '修繕費', 'variable')->>'code';
    v_e1 := (public.admin_fin_save_entry_tx(null, v_store, '2019-03-10', v_code, 1200, '除濕機租', true, null)->>'id')::uuid;
    v_e2 := (public.admin_fin_save_entry_tx(null, v_store, '2019-03-12', v_code, 300, '除濕機濾網', false, null)->>'id')::uuid;

    -- ⓖ 登記過的不能刪
    v_j := public.admin_fin_category_delete_tx(v_code);
    v_msg := v_msg || E'\n' || case when v_j->>'reason' = 'used' then '✅' else '🔴' end || ' ⓖ 登記過的不能刪：' || coalesce(v_j->>'reason', 'null');

    -- ⓗ 停用之後：4 月不帶入固定那一筆、不提醒不固定那一筆、備註不帶出
    perform public.admin_fin_category_active_tx(v_code, false);
    v_n := public._fin_carry(v_store, '2019-04-01');
    v_msg := v_msg || E'\n' || case when v_n = 0
                                     and jsonb_array_length(public._fin_pending(v_store, '2019-04-01')) = 0
                                     and not exists (select 1 from jsonb_array_elements(public._fin_recall(v_store, '2019-04-01')) r where r->>'code' = v_code)
                                    then '✅' else '🔴' end || ' ⓗ 停用：帶入 ' || v_n || ' 筆、提醒 '
          || jsonb_array_length(public._fin_pending(v_store, '2019-04-01')) || ' 筆（期望都是 0）';

    -- ⓘ 停用之後：新登記擋下；改已經登記的那一筆（金額）照樣能存
    v_x := coalesce(public.admin_fin_save_entry_tx(null, v_store, '2019-03-20', v_code, 500, null, false, null)->>'reason', 'null')
        || '／' || coalesce(public.admin_fin_save_entry_tx(v_e2, v_store, '2019-03-12', v_code, 350, '除濕機濾網', false, null)->>'ok', 'null');
    v_msg := v_msg || E'\n' || case when v_x = 'bad_category／true' and (select amount from fin_entries where id = v_e2) = 350
                                    then '✅' else '🔴' end || ' ⓘ 停用後新登記擋下、改舊的可以：' || v_x;

    -- ⓙ 讀一個月：停用的細項照樣回（active = false），舊的費用才有名稱
    v_j := public.admin_fin_month_tx(v_store, '2019-03-01');
    v_msg := v_msg || E'\n' || case when exists (select 1 from jsonb_array_elements(v_j->'categories') c
                                                  where c->>'code' = v_code and c->>'active' = 'false')
                                     and exists (select 1 from jsonb_array_elements(v_j->'categories') c
                                                  where c->>'code' = 'occ_rent' and c->>'active' = 'true')
                                    then '✅' else '🔴' end || ' ⓙ 一個月的類別含停用的（active 欄位）';

    -- ⓚ 正對照：重新啟用 ⇒ 提醒 1 筆（不固定那一筆）、4 月帶入 1 筆（固定那一筆）
    --   ⚠ 提醒要在帶入之前看：帶入的那一筆同細項，會照「同細項一筆抵一筆」把提醒抵掉（既有規則）
    perform public.admin_fin_category_active_tx(v_code, true);
    v_x := jsonb_array_length(public._fin_pending(v_store, '2019-04-01'))::text;
    v_n := public._fin_carry(v_store, '2019-04-01');
    v_msg := v_msg || E'\n' || case when v_n = 1 and v_x = '1' then '✅' else '🔴' end
          || ' ⓚ 重新啟用：提醒 ' || v_x || ' 筆、帶入 ' || v_n || ' 筆（期望都是 1）';

    -- ⓛ 大類、開店投資、營收都動不了
    v_x := coalesce(public.admin_fin_category_save_tx('grp_ops', null, '營運改名', '修繕費', 'fixed')->>'reason', 'null')
        || '／' || coalesce(public.admin_fin_category_active_tx('grp_ops', false)->>'reason', 'null')
        || '／' || coalesce(public.admin_fin_category_delete_tx('cap_opening')->>'reason', 'null')
        || '／' || coalesce(public.admin_fin_category_active_tx('venue_fee', false)->>'reason', 'null');
    v_msg := v_msg || E'\n' || case when v_x = 'not_found／not_found／not_found／not_found' then '✅' else '🔴' end || ' ⓛ 大類／開店投資／營收：' || v_x;

    -- ⓜ 不是總部擋下（隨便一個不存在的身分）
    perform set_config('request.jwt.claims', json_build_object('sub', gen_random_uuid(), 'role', 'authenticated')::text, true);
    v_x := coalesce(public.admin_fin_categories_tx()->>'reason', 'null')
        || '／' || coalesce(public.admin_fin_category_save_tx(null, 'grp_ops', '偷加', '修繕費', 'fixed')->>'reason', 'null')
        || '／' || coalesce(public.admin_fin_category_delete_tx(v_code)->>'reason', 'null');
    v_msg := v_msg || E'\n' || case when v_x = 'forbidden／forbidden／forbidden' then '✅' else '🔴' end || ' ⓜ 沒權限：' || v_x;

    raise exception 'migi_rollback';
  exception when others then
    perform set_config('migi.t', v_msg || case when sqlerrm = 'migi_rollback' then '' else E'\n🔴 中途出錯：' || sqlerrm end, true);
  end;
end $$;

select coalesce(nullif(current_setting('migi.t', true), ''), '🔴 沒有訊息') as "行為測試（全部回滾）";
