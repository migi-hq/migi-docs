-- 驗儲值方案的新增、修改、刪除（2026-12-23）。只測行為，做完整段回滾，線上資料一筆都不留。
-- 為什麼另外一份：migration 那一份的 ⓕ 格是紅的，錯的是測試不是函式 ——
--   「刪除」和「刪除後贈點算回原本的」寫在同一句裡。calc_topup_bonus_tx 是 STABLE，同一句裡看的是那一句開始時的資料，
--   看不到同一句裡剛刪掉的那一檔，所以永遠對不上。這裡一步一句，分開量。
do $$
declare
  v_uid uuid; v_org uuid; v_msg text := ''; v_j jsonb; v_id uuid;
  v0 bigint; v1 bigint; v2 bigint; v3 bigint; ok boolean;
begin
  select auth_uid, org_id into v_uid, v_org from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1;
  if v_uid is null then
    v_msg := '⚪ 找不到執行長的登入身分，測不了';
  else
    perform set_config('request.jwt.claims', jsonb_build_object('sub', v_uid, 'role', 'authenticated')::text, true);
    begin
      v0 := public.calc_topup_bonus_tx(v_org, null, 987654);

      -- ① 新增一檔：贈點照新的算、POS 讀得到、記下是誰
      v_j := public.admin_topup_plan_save_tx(null, 987654, 4321, false, true);
      v_id := (v_j ->> 'id')::uuid;
      v1 := public.calc_topup_bonus_tx(v_org, null, 987654);
      ok := (v_j ->> 'ok')::boolean and v1 = 4321;
      ok := ok and public.list_topup_plans_tx(v_org, null) @> jsonb_build_array(jsonb_build_object('amount', 987654, 'bonus', 4321, 'quick', false));
      ok := ok and (select updated_by_staff_id is not null and updated_at is not null from topup_plans where id = v_id);
      v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ① 新增一檔：儲值 987,654 算出送 ' || v1 || ' 點（原本 ' || v0 || '），POS 的方案清單讀得到，有記下是誰' || E'\n';

      -- ② 擋下：同金額再加一次、贈點比金額多、金額是 0
      ok := (public.admin_topup_plan_save_tx(null, 987654, 1, false, true) ->> 'reason') = 'dup';
      ok := ok and (public.admin_topup_plan_save_tx(null, 100, 101, false, true) ->> 'reason') = 'bonus_too_big';
      ok := ok and (public.admin_topup_plan_save_tx(null, 0, 0, false, true) ->> 'reason') = 'bad_amount';
      ok := ok and (select count(*) = 1 from topup_plans where org_id = v_org and min_amount in (987654, 100, 0));
      v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ② 同金額、贈點太多、金額是 0 都擋下，沒有多建出東西' || E'\n';

      -- ③ 修改：改贈點 ⇒ 照新的算；停用 ⇒ 算回原本的、POS 的清單不再列
      v_j := public.admin_topup_plan_save_tx(v_id, 987654, 999, true, true);
      v2 := public.calc_topup_bonus_tx(v_org, null, 987654);
      ok := (v_j ->> 'ok')::boolean and v2 = 999;
      v_j := public.admin_topup_plan_save_tx(v_id, 987654, 999, true, false);
      v2 := public.calc_topup_bonus_tx(v_org, null, 987654);
      ok := ok and (v_j ->> 'ok')::boolean and v2 = v0;
      ok := ok and not (public.list_topup_plans_tx(v_org, null) @> jsonb_build_array(jsonb_build_object('amount', 987654)));
      v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ③ 改贈點照新的算；停用之後算回 ' || v2 || ' 點，POS 的清單不再列' || E'\n';

      -- ④ 刪除：那一檔不見、贈點算回原本的；再刪一次說找不到；原本的五檔沒被動到
      v_j := public.admin_topup_plan_save_tx(v_id, 987654, 999, true, true);
      v_j := public.admin_topup_plan_delete_tx(v_id);
      v3 := public.calc_topup_bonus_tx(v_org, null, 987654);
      ok := (v_j ->> 'ok')::boolean and v3 = v0;
      ok := ok and not exists (select 1 from topup_plans where id = v_id);
      ok := ok and (public.admin_topup_plan_delete_tx(v_id) ->> 'reason') = 'not_found';
      ok := ok and (select count(*) = 5 and sum(bonus_points) = 500 from topup_plans where org_id = v_org and store_id is null);
      v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ④ 刪除後算回 ' || v3 || ' 點（原本 ' || v0 || '），再刪一次說找不到，原本的五檔沒被動到' || E'\n';

      raise exception 'migi_rollback';
    exception when others then
      if sqlerrm <> 'migi_rollback' then v_msg := v_msg || '🔴 測到一半出錯：' || sqlerrm || E'\n'; end if;
    end;
    perform set_config('request.jwt.claims', '', true);
  end if;
  perform set_config('migi.plan_check', v_msg, true);
end $$;

select coalesce(nullif(current_setting('migi.plan_check', true), ''), '🔴 沒有測試訊息') as "行為測試",
       case when not exists (select 1 from topup_plans where min_amount = 987654) and (select count(*) from topup_plans) = 5
            then '✅ 測試沒有留下東西，方案還是 5 檔' else '🔴 有東西留下來' end as "收尾";
