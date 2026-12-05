/* ============================================================
   行為測試：財產履歷（移轉、維修、盤點）（2026-12-06）
   先跑 sql/pending/2026-12-06_財產履歷_移轉維修盤點.sql，再跑這一份。
   用老闆的身分真的叫一次每支函式、看回傳；最後故意 raise 讓整筆退回 —— 一筆都不留（硬規則 1.8 允許的那一種 raise）。
   結果用 set_config 寫在 exception 處理器裡（硬規則 3.9），最後一支 SELECT 讀出來。
   ============================================================ */
do $$
declare
  v_uid   uuid;
  v_msg   text := '';
  v_r     jsonb;
  v_wh    uuid;
  v_ev    uuid;
  v_ent   uuid;
  v_lines jsonb;
  v_miss  uuid;
  a       fin_assets%rowtype;
  b       fin_assets%rowtype;
  ok      int := 0;
  n       int := 0;
begin
  select s.auth_uid into v_uid from staff s where s.role in ('owner', 'hq') and s.auth_uid is not null and s.deleted_at is null
   order by (s.role = 'owner') desc limit 1;
  if v_uid is null then
    v_msg := '⚪ 找不到有登入帳號的老闆或總部，測不了';
    raise exception 'migi_rollback';
  end if;
  perform set_config('request.jwt.claims', jsonb_build_object('sub', v_uid, 'role', 'authenticated')::text, true);

  -- 樣本：同一間店兩項使用中的財產，都放在所屬門市
  select * into a from fin_assets where deleted_at is null and status = 'in_use' and place_id is null order by code limit 1;
  select * into b from fin_assets where deleted_at is null and status = 'in_use' and place_id is null
     and store_id = a.store_id and id <> a.id order by code limit 1;
  if a.id is null or b.id is null then
    v_msg := '⚪ 找不到兩項同店、放在門市的財產，測不了';
    raise exception 'migi_rollback';
  end if;
  v_wh := (public.admin_place_save_tx(null, 'warehouse', '測試倉庫＿履歷測試', null, null, true)->>'id')::uuid;

  -- ① 移轉 A 到倉庫：財產卡現況跟著改、履歷記從哪到哪
  n := n + 1;
  v_r := public.admin_fin_asset_move_tx(a.id, a.acquired_on, v_wh, '二樓', '店長', '測試移轉');
  select * into a from fin_assets where id = a.id;
  if (v_r->>'ok')::boolean and a.place_id = v_wh and a.place_store_id is null and a.location = '二樓' and a.custodian = '店長'
     and exists (select 1 from fin_asset_events e where e.asset_id = a.id and e.kind = 'move' and e.to_place_id = v_wh
                   and e.from_store_id = a.store_id and e.deleted_at is null) then
    ok := ok + 1; v_msg := v_msg || E'\n✅ ① 移轉：財產卡換到倉庫，履歷記「門市 → 倉庫」';
  else v_msg := v_msg || E'\n🔴 ① 移轉：' || v_r::text; end if;

  -- ② 什麼都沒改的移轉擋下（正對照在 ①）
  n := n + 1;
  v_r := public.admin_fin_asset_move_tx(a.id, a.acquired_on, v_wh, '二樓', '店長', null);
  if v_r->>'reason' = 'unchanged' then ok := ok + 1; v_msg := v_msg || E'\n✅ ② 沒改任何東西的移轉擋下'; else v_msg := v_msg || E'\n🔴 ② 沒擋：' || v_r::text; end if;

  -- ③ 未來的日期擋下
  n := n + 1;
  v_r := public.admin_fin_asset_move_tx(a.id, (now() at time zone 'Asia/Taipei')::date + 1, a.store_id, null, null, null);
  if v_r->>'reason' = 'bad_date' then ok := ok + 1; v_msg := v_msg || E'\n✅ ③ 未來的日期擋下'; else v_msg := v_msg || E'\n🔴 ③ 沒擋：' || v_r::text; end if;

  -- ④ 登記維修＋同時記修繕費：每月費用多一筆 ops_repair、記在所屬門市
  n := n + 1;
  v_r := public.admin_fin_asset_repair_tx(a.id, a.acquired_on, '測試廠商', '測試維修內容', 3500, true);
  v_ent := (v_r->>'entry_id')::uuid;
  if (v_r->>'ok')::boolean and exists (select 1 from fin_entries e where e.id = v_ent and e.category_code = 'ops_repair' and e.kind = 'expense'
                                         and e.amount = 3500 and e.store_id = a.store_id and e.deleted_at is null
                                         and e.note like a.name || '維修：測試維修內容（測試廠商）%') then
    ok := ok + 1; v_msg := v_msg || E'\n✅ ④ 登記維修，修繕費 3,500 記進所屬門市的每月費用';
  else v_msg := v_msg || E'\n🔴 ④ 維修：' || v_r::text; end if;

  -- ⑤ 沒填修了什麼擋下；不勾修繕費就不會多一筆費用
  n := n + 1;
  if public.admin_fin_asset_repair_tx(a.id, a.acquired_on, null, '  ', null, false)->>'reason' = 'no_content'
     and (public.admin_fin_asset_repair_tx(a.id, a.acquired_on, null, '保固內免費', 1200, false)->>'entry_id') is null then
    ok := ok + 1; v_msg := v_msg || E'\n✅ ⑤ 沒填內容擋下；沒勾修繕費就不記費用';
  else v_msg := v_msg || E'\n🔴 ⑤ 判斷不對'; end if;

  -- ⑥ 資產清冊回履歷：移轉有起訖名稱、維修有 entry_id
  n := n + 1;
  v_r := public.admin_fin_assets_tx(a.store_id);
  if exists (select 1 from jsonb_array_elements(v_r->'assets') x, jsonb_array_elements(x->'events') e
              where x->>'id' = a.id::text and e->>'kind' = 'move' and e->>'to_name' = '測試倉庫＿履歷測試' and e->>'from_name' is not null)
     and exists (select 1 from jsonb_array_elements(v_r->'assets') x, jsonb_array_elements(x->'events') e
              where x->>'id' = a.id::text and e->>'kind' = 'repair' and e->>'entry_id' = v_ent::text) then
    ok := ok + 1; v_msg := v_msg || E'\n✅ ⑥ 清冊回履歷：移轉起訖名稱、維修連到修繕費';
  else v_msg := v_msg || E'\n🔴 ⑥ 清冊的履歷不對'; end if;

  -- ⑦ 刪掉那一筆維修：修繕費一起刪
  n := n + 1;
  select id into v_ev from fin_asset_events where entry_id = v_ent;
  v_r := public.admin_fin_asset_event_delete_tx(v_ev);
  if (v_r->>'ok')::boolean and (select deleted_at is not null from fin_entries where id = v_ent)
     and (select deleted_at is not null from fin_asset_events where id = v_ev) then
    ok := ok + 1; v_msg := v_msg || E'\n✅ ⑦ 刪維修紀錄，順便記的修繕費一起刪';
  else v_msg := v_msg || E'\n🔴 ⑦ ' || v_r::text; end if;

  -- ⑧ 盤點所屬門市：B 不在、其餘都在（A 已經移到倉庫，不在這份清單裡）
  n := n + 1;
  select jsonb_agg(jsonb_build_object('asset', x.id, 'result', case when x.id = b.id then 'missing' else 'found' end)) into v_lines
    from fin_assets x where x.org_id = a.org_id and x.store_id = a.store_id and x.deleted_at is null and x.status = 'in_use'
     and x.place_id is null and coalesce(x.place_store_id, x.store_id) = a.store_id;
  v_r := public.admin_fin_count_tx(a.store_id, a.store_id, a.acquired_on, v_lines);
  if (v_r->>'ok')::boolean and (v_r->>'missing')::int = 1 and (v_r->>'n')::int = jsonb_array_length(v_lines)
     and not exists (select 1 from jsonb_array_elements(v_lines) l where l->>'asset' = a.id::text)
     and exists (select 1 from fin_asset_events e where e.asset_id = b.id and e.kind = 'count' and e.result = 'missing' and e.deleted_at is null) then
    ok := ok + 1; v_msg := v_msg || E'\n✅ ⑧ 盤點完成：' || (v_r->>'n') || ' 項、不在 1（移到倉庫的不在清單裡）';
  else v_msg := v_msg || E'\n🔴 ⑧ 盤點：' || v_r::text; end if;

  -- ⑨ 少一項就不收
  n := n + 1;
  v_r := public.admin_fin_count_tx(a.store_id, a.store_id, a.acquired_on, v_lines - 0);
  if v_r->>'reason' = 'list_changed' then ok := ok + 1; v_msg := v_msg || E'\n✅ ⑨ 少一項的盤點擋下'; else v_msg := v_msg || E'\n🔴 ⑨ 沒擋：' || v_r::text; end if;

  -- ⑩ 清冊回上次盤點：所屬門市那一格不在 1
  n := n + 1;
  v_r := public.admin_fin_assets_tx(a.store_id);
  if exists (select 1 from jsonb_array_elements(v_r->'counts') c
              where c->>'place_id' = a.store_id::text and (c->>'missing')::int = 1 and (c->>'n')::int = jsonb_array_length(v_lines)) then
    ok := ok + 1; v_msg := v_msg || E'\n✅ ⑩ 清冊回上次盤點（門市那一格：不在 1）';
  else v_msg := v_msg || E'\n🔴 ⑩ 上次盤點不對：' || coalesce((v_r->'counts')::text, 'null'); end if;

  -- ⑪ 已報廢的不能移轉
  n := n + 1;
  perform public.admin_fin_asset_status_tx(b.id, 'disposed', null, '測試報廢');
  v_r := public.admin_fin_asset_move_tx(b.id, b.acquired_on, v_wh, null, null, null);
  if v_r->>'reason' = 'not_in_use' then ok := ok + 1; v_msg := v_msg || E'\n✅ ⑪ 已報廢的不能移轉'; else v_msg := v_msg || E'\n🔴 ⑪ 沒擋：' || v_r::text; end if;

  -- ⑫ 負對照：沒有身分的人什麼都做不了
  n := n + 1;
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  if public.admin_fin_asset_move_tx(a.id, a.acquired_on, a.store_id, null, null, null)->>'reason' = 'forbidden'
     and public.admin_fin_count_tx(a.store_id, a.store_id, a.acquired_on, v_lines)->>'reason' = 'forbidden'
     and public.admin_fin_asset_repair_tx(a.id, a.acquired_on, null, 'x', null, false)->>'reason' = 'forbidden' then
    ok := ok + 1; v_msg := v_msg || E'\n✅ ⑫ 沒有身分：移轉、維修、盤點都擋下';
  else v_msg := v_msg || E'\n🔴 ⑫ 沒有身分卻沒擋'; end if;

  v_msg := '共 ' || ok || '/' || n || ' 格通過' || v_msg;
  raise exception 'migi_rollback';
exception when others then
  if sqlerrm <> 'migi_rollback' then v_msg := '🔴 跑到一半出錯：' || sqlerrm || E'\n' || coalesce(v_msg, ''); end if;
  perform set_config('migi.hist_test', v_msg, true);
end $$;
select coalesce(nullif(current_setting('migi.hist_test', true), ''), '🔴 沒有訊息') as "行為測試（已整筆退回）";
