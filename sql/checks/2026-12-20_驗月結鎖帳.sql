-- ============================================================
-- 2026-12-20 行為測試：月結鎖帳（配 sql/pending/2026-12-20_月結與匯出.sql）
-- 🔴 要在 Supabase Dashboard 跑（唯讀 MCP 寫不進去）；整段在交易裡做完就 raise migi_rollback，
--   **一列都不會留下**（硬規則 1：故意不要提交的那一種才用 raise）
-- 用執行長、總部兩個真的身分（JWT 的 sub ＝ staff.auth_uid）叫後台的函式，跟按畫面上的按鈕走同一條路
-- ============================================================
do $$
declare
  v_msg text := '';
  v_store uuid := '22222222-2222-2222-2222-222222222222';   -- MAYU 高雄自由店
  v_org uuid; v_owner uuid; v_hq uuid; v_r jsonb; v_e uuid; v_item uuid; v_asset uuid; v_sub uuid; v_d date; v_code text;
begin
  select org_id into v_org from stores where id = v_store;
  select auth_uid into v_owner from staff where role = 'owner' and deleted_at is null and auth_uid is not null order by created_at limit 1;
  select auth_uid into v_hq from staff where role = 'hq' and deleted_at is null and auth_uid is not null order by created_at limit 1;
  select code into v_code from fin_categories where kind = 'expense' and not is_group and is_active order by sort limit 1;
  if v_org is null or v_owner is null or v_hq is null or v_code is null then
    raise exception '🔴 樣本不齊：門市 % 執行長 % 總部 % 細項 %', v_org, v_owner, v_hq, v_code;
  end if;
  if exists (select 1 from fin_close_state where store_id = v_store) then
    raise exception '🔴 自由店已經有結算狀態，這份測試假設還沒結算過（先看清楚再跑）';
  end if;

  -- 用執行長的身分
  perform set_config('request.jwt.claims', json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);

  -- ① 第一次結算 11 月
  v_r := public.admin_fin_close_do_tx(v_store, date '2026-11-01');
  v_msg := v_msg || case when (v_r->>'ok')::boolean and (select closed_month = first_month and closed_month = date '2026-11-01' from fin_close_state where store_id = v_store)
                         then '✅' else '🔴' end || ' ① 第一次結算 11 月：' || v_r::text || E'\n';

  -- ② 不能跳著結（10 月已經鎖了、12 月還沒過完）
  v_r := public.admin_fin_close_do_tx(v_store, date '2026-10-01');
  v_msg := v_msg || case when v_r->>'reason' = 'out_of_order' then '✅' else '🔴' end || ' ② 再結 10 月被擋：' || coalesce(v_r->>'message', v_r::text) || E'\n';
  v_r := public.admin_fin_close_do_tx(v_store, date '2026-12-01');
  v_msg := v_msg || case when v_r->>'reason' = 'not_over' then '✅' else '🔴' end || ' ② 結 12 月被擋：' || coalesce(v_r->>'message', v_r::text) || E'\n';

  -- ③ 新增 11 月的費用 ⇒ 擋；12 月的 ⇒ 可以（正對照）
  begin
    insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note, source)
    values (v_org, v_store, date '2026-11-15', 'expense', v_code, 100, '測試', 'manual');
    v_msg := v_msg || '🔴 ③ 11 月的費用竟然記得進去' || E'\n';
  exception when others then
    v_msg := v_msg || case when sqlerrm ~ '已經結算' then '✅' else '🔴' end || ' ③ 11 月擋下：' || sqlerrm || E'\n';
  end;
  begin
    insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note, source)
    values (v_org, v_store, date '2026-12-01', 'expense', v_code, 100, '測試', 'manual') returning id into v_e;
    v_msg := v_msg || '✅ ③ 12 月的費用記得進去（正對照）' || E'\n';
  exception when others then
    v_msg := v_msg || '🔴 ③ 12 月也被擋：' || sqlerrm || E'\n';
  end;

  -- ④ 改 11 月一筆舊費用：改金額、刪除 ⇒ 擋；改備註 ⇒ 可以
  select id into v_e from fin_entries where store_id = v_store and deleted_at is null and entry_date >= date '2026-11-01' and entry_date < date '2026-12-01' order by entry_date limit 1;
  if v_e is null then
    v_msg := v_msg || '⚪ ④ 自由店 11 月沒有費用，測不了' || E'\n';
  else
    begin update fin_entries set amount = amount + 1 where id = v_e; v_msg := v_msg || '🔴 ④ 改金額沒被擋' || E'\n';
    exception when others then v_msg := v_msg || case when sqlerrm ~ '已經結算' then '✅' else '🔴' end || ' ④ 改金額擋下' || E'\n'; end;
    begin update fin_entries set deleted_at = now() where id = v_e; v_msg := v_msg || '🔴 ④ 刪除沒被擋' || E'\n';
    exception when others then v_msg := v_msg || case when sqlerrm ~ '已經結算' then '✅' else '🔴' end || ' ④ 刪除擋下' || E'\n'; end;
    begin update fin_entries set note = coalesce(note, '') || '（測試）' where id = v_e; v_msg := v_msg || '✅ ④ 改備註可以（正對照）' || E'\n';
    exception when others then v_msg := v_msg || '🔴 ④ 改備註也被擋：' || sqlerrm || E'\n'; end;
  end if;

  -- ⑤ 庫存異動落在 11 月 ⇒ 擋
  select id into v_item from inv_items where org_id = v_org order by created_at limit 1;
  if v_item is null then
    v_msg := v_msg || '⚪ ⑤ 沒有進貨品項，測不了' || E'\n';
  else
    begin
      insert into inv_moves (org_id, store_id, item_id, moved_at, type, qty, unit_cost, balance_after)
      values (v_org, v_store, v_item, timestamptz '2026-11-20 12:00+08', 'waste', -1, 0, 0);
      v_msg := v_msg || '🔴 ⑤ 11 月的庫存異動沒被擋' || E'\n';
    exception when others then
      v_msg := v_msg || case when sqlerrm ~ '庫存' then '✅' else '🔴' end || ' ⑤ 11 月的庫存異動擋下' || E'\n';
    end;
  end if;

  -- ⑥ 照年數提折舊、11 月以前啟用的財產：改年數 ⇒ 擋；改名稱 ⇒ 可以
  select a.id into v_asset from fin_assets a
   where a.store_id = v_store and a.deleted_at is null and a.treatment = 'depreciate' and a.in_service_on < date '2026-12-01'
     and exists (select 1 from fin_entries e where e.asset_id = a.id and e.deleted_at is null) limit 1;
  if v_asset is null then
    v_msg := v_msg || '⚪ ⑥ 沒有照年數攤的財產，測不了' || E'\n';
  else
    begin update fin_assets set useful_years = useful_years + 1 where id = v_asset; v_msg := v_msg || '🔴 ⑥ 改年數沒被擋' || E'\n';
    exception when others then v_msg := v_msg || case when sqlerrm ~ '折舊' then '✅' else '🔴' end || ' ⑥ 改年數擋下' || E'\n'; end;
    begin update fin_assets set name = name || '（測試）' where id = v_asset; v_msg := v_msg || '✅ ⑥ 改名稱可以（正對照）' || E'\n';
    exception when others then v_msg := v_msg || '🔴 ⑥ 改名稱也被擋：' || sqlerrm || E'\n'; end;
  end if;

  -- ⑦ 固定費用帶入跑得動（不會往 11 月塞東西）
  begin
    perform public._fin_carry(v_store, date '2026-12-31');
    v_msg := v_msg || '✅ ⑦ 每月固定費用帶入照常跑' || E'\n';
  exception when others then v_msg := v_msg || '🔴 ⑦ 固定費用帶入失敗：' || sqlerrm || E'\n'; end;

  -- ⑧ 訂閱扣款日在 11 月 ⇒ 記到 12 月 1 號
  insert into subscriptions (org_id, store_id, name, cycle, currency, amount, twd, next_on, anchor_day, category_code)
  values (v_org, v_store, '月結測試訂閱', 'month', 'TWD', 99, 99, date '2026-11-10', 10, v_code) returning id into v_sub;
  begin
    perform public._sub_post(date '2026-11-30');
    select e.entry_date into v_d from sub_charges c join fin_entries e on e.id = c.entry_id where c.sub_id = v_sub and c.charge_on = date '2026-11-10';
    v_msg := v_msg || case when v_d = date '2026-12-01' then '✅' else '🔴' end || ' ⑧ 11/10 的訂閱扣款記在 ' || coalesce(v_d::text, '（沒記）') || E'\n';
  exception when others then v_msg := v_msg || '🔴 ⑧ 訂閱自動記帳失敗：' || sqlerrm || E'\n'; end;

  -- ⑨ 頁面要讀的三支真的跑得動
  v_r := public.admin_fin_close_tx(v_store);
  v_msg := v_msg || case when (v_r->>'ok')::boolean and v_r->>'closed_month' = '2026-11-01' and (v_r->>'can_reopen')::boolean then '✅' else '🔴' end
        || ' ⑨ 月份清單：結到 ' || coalesce(v_r->>'closed_month', '—') || '，' || jsonb_array_length(coalesce(v_r->'months', '[]')) || ' 個月' || E'\n';
  v_r := public.admin_fin_close_month_tx(v_store, date '2026-11-01');
  v_msg := v_msg || case when (v_r->>'ok')::boolean and jsonb_array_length(v_r->'log') = 1 then '✅' else '🔴' end
        || ' ⑨ 11 月內容：紀錄 ' || jsonb_array_length(coalesce(v_r->'log', '[]')) || ' 筆' || E'\n';
  v_r := public.admin_fin_export_tx(v_store, date '2026-11-01', date '2026-11-30');
  v_msg := v_msg || case when (v_r->>'ok')::boolean and (v_r->>'closed')::boolean then '✅' else '🔴' end
        || ' ⑨ 匯出 11 月：已結算＝' || coalesce(v_r->>'closed', '—') || E'\n';

  -- ⑩ 總部帳號不能重新打開（只有執行長）
  perform set_config('request.jwt.claims', json_build_object('sub', v_hq, 'role', 'authenticated')::text, true);
  v_r := public.admin_fin_reopen_tx(v_store, date '2026-11-01', '測試');
  v_msg := v_msg || case when v_r->>'reason' = 'forbidden' then '✅' else '🔴' end || ' ⑩ 總部帳號重新打開被擋' || E'\n';
  perform set_config('request.jwt.claims', json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);

  -- ⑪ 執行長：沒寫原因 ⇒ 擋；寫了 ⇒ 打開，第一次結算的那一段整個打開
  v_r := public.admin_fin_reopen_tx(v_store, date '2026-11-01', '  ');
  v_msg := v_msg || case when v_r->>'reason' = 'reason_required' then '✅' else '🔴' end || ' ⑪ 沒寫原因被擋' || E'\n';
  v_r := public.admin_fin_reopen_tx(v_store, date '2026-11-01', '測試：漏記勞健保');
  v_msg := v_msg || case when (v_r->>'ok')::boolean and not exists (select 1 from fin_close_state where store_id = v_store)
                              and exists (select 1 from fin_close_log where store_id = v_store and action = 'reopen' and reason = '測試：漏記勞健保')
                         then '✅' else '🔴' end || ' ⑪ 重新打開 11 月，原因有記下' || E'\n';

  -- ⑫ 打開之後 11 月記得進去（正對照）
  begin
    insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note, source)
    values (v_org, v_store, date '2026-11-15', 'expense', v_code, 100, '測試', 'manual');
    v_msg := v_msg || '✅ ⑫ 重新打開之後 11 月記得進去' || E'\n';
  exception when others then v_msg := v_msg || '🔴 ⑫ 重新打開了還是被擋：' || sqlerrm || E'\n'; end;

  -- ⑬ 依序結：結 10 月（第一次）→ 11 月 → 重開 11 月只退回到 10 月
  v_r := public.admin_fin_close_do_tx(v_store, date '2026-10-01');
  v_r := public.admin_fin_close_do_tx(v_store, date '2026-11-01');
  v_r := public.admin_fin_reopen_tx(v_store, date '2026-10-01', '測試');
  v_msg := v_msg || case when v_r->>'reason' = 'not_last' then '✅' else '🔴' end || ' ⑬ 不是最近一個月不能重開' || E'\n';
  v_r := public.admin_fin_reopen_tx(v_store, date '2026-11-01', '測試');
  v_msg := v_msg || case when (select closed_month from fin_close_state where store_id = v_store) = date '2026-10-01' then '✅' else '🔴' end
        || ' ⑬ 重開 11 月之後結到 10 月' || E'\n';

  raise exception 'migi_rollback';
exception when others then
  if sqlerrm = 'migi_rollback' then
    perform set_config('migi.t', v_msg, true);
  else
    perform set_config('migi.t', v_msg || '🔴 中途出錯：' || sqlerrm, true);
  end if;
end $$;
select coalesce(nullif(current_setting('migi.t', true), ''), '🔴 沒有訊息') as "行為測試（全部回滾）";
