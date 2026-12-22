-- 供應商只留一個入口（2026-12-23 使用者：「世界級系統 建立供應商只會有一個入口嗎」→「改」）
-- 登記費用時供應商只能從名單選；名單上沒有的不收，也不會自動新增（取代同日「存檔時順便加進去」）。
-- 簽名不變，不用重新授權。有一處跟預期的不一樣就整份不做。
do $$
declare f text;
begin
  select pg_get_functiondef(p.oid) into strict f from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f' and p.proname = 'admin_fin_save_entry_tx';
  if (length(f) - length(replace(f, 'public._fin_supplier_id(v_org, v_staff, p_supplier)', ''))) / length('public._fin_supplier_id(v_org, v_staff, p_supplier)') <> 2
     or (length(f) - length(replace(f, '  if p_amount is null or p_amount <= 0 then', ''))) / length('  if p_amount is null or p_amount <= 0 then') <> 1 then
    raise exception '存檔那一支跟預期的不一樣，先不要改，請告訴 Claude';
  end if;
  f := replace(f, 'public._fin_supplier_id(v_org, v_staff, p_supplier)', 'public._fin_supplier_id(v_org, p_supplier)');
  f := replace(f, '  if p_amount is null or p_amount <= 0 then', '  -- 2026-12-23 供應商只能從名單選（新增只在「供應商」那一頁）
  if btrim(coalesce(p_supplier, '''')) <> '''' and public._fin_supplier_id(v_org, p_supplier) is null then
    return jsonb_build_object(''ok'', false, ''reason'', ''no_supplier'', ''message'', ''供應商名單上沒有「'' || btrim(p_supplier) || ''」，請先到「供應商」新增'');
  end if;
  if p_amount is null or p_amount <= 0 then');
  -- 照名稱找供應商，找不到回 null（不新增）。內部用，前端叫不到
  drop function public._fin_supplier_id(uuid, uuid, text);
  execute $q$create function public._fin_supplier_id(p_org uuid, p_name text) returns uuid
    language sql stable security definer set search_path to 'public' as
    'select id from inv_suppliers where org_id = p_org and lower(btrim(name)) = lower(btrim(coalesce(p_name, '''')))'$q$;
  execute 'revoke execute on function public._fin_supplier_id(uuid, text) from public, anon, authenticated';
  execute f;
end $$;

-- 用執行長的身分實際試，試完還原
do $$
declare
  v_store uuid := '22222222-2222-2222-2222-222222222222';
  v_today date := (now() at time zone 'Asia/Taipei')::date;
  v_n int := (select count(*) from inv_suppliers);
  j jsonb; t1 text := '🔴 沒跑到'; t2 text := '🔴 沒跑到'; t3 text := '🔴 沒跑到';
begin
  begin
    perform set_config('request.jwt.claims', jsonb_build_object('sub', (select auth_uid from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1), 'role', 'authenticated')::text, true);
    j := public.admin_fin_save_entry_tx(null, v_store, v_today, 'ops_repair', 100, '供應商測試', false, null, '名單上沒有的水電行');
    t1 := case when j->>'reason' = 'no_supplier' and (select count(*) from inv_suppliers) = v_n and not exists (select 1 from fin_entries where note = '供應商測試') then '✅ ' || (j->>'message') else '🔴 ' || j::text end;
    j := public.admin_fin_save_entry_tx(null, v_store, v_today, 'ops_repair', 100, '供應商測試', false, null, ' 小北百貨 ');
    t2 := case when (select s.name from fin_entries e join inv_suppliers s on s.id = e.supplier_id where e.id = (j->>'id')::uuid) = '小北百貨' then '✅' else '🔴 ' || j::text end;
    j := public.admin_fin_save_entry_tx((j->>'id')::uuid, v_store, v_today, 'ops_repair', 100, '供應商測試', false, null, '');
    t3 := case when (select supplier_id from fin_entries where id = (j->>'id')::uuid) is null then '✅' else '🔴' end;
    raise exception 'migi_rollback';
  exception when others then
    if sqlerrm <> 'migi_rollback' then t3 := '🔴 中途出錯：' || sqlerrm; end if;
  end;
  perform set_config('migi.t', concat_ws('|', t1, t2, t3), true);
end $$;

select '① 名單上沒有的：不收、不新增' as 檢查, split_part(current_setting('migi.t', true), '|', 1) as 結果
union all select '② 名單上有的：存得進去', split_part(current_setting('migi.t', true), '|', 2)
union all select '③ 可以清空', split_part(current_setting('migi.t', true), '|', 3)
union all select '④ 測試的資料都還原了', case when exists (select 1 from fin_entries where note = '供應商測試') then '🔴 還有留著' else '✅' end
union all select '⑤ 供應商名單沒有多出來', '共 ' || count(*) || ' 家' from inv_suppliers
union all select '⑥ 權限', case when count(*) = 2 and bool_and(has_function_privilege('authenticated', oid, 'execute') = (proname = 'admin_fin_save_entry_tx')) and not bool_or(has_function_privilege('anon', oid, 'execute')) then '✅' else '🔴' end
  from pg_proc where pronamespace = 'public'::regnamespace and proname in ('admin_fin_save_entry_tx', '_fin_supplier_id');
