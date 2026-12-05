/* ============================================================
   行為測試：維修順便記的修繕費在每月費用鎖住（2026-12-06）
   先跑 sql/pending/2026-12-06_維修費在每月費用鎖住.sql，再跑這一份。
   用老闆的身分真的叫一次；最後故意 raise 讓整筆退回 —— 一筆都不留（硬規則 1.8 允許的那一種 raise）。
   ============================================================ */
do $$
declare
  v_uid  uuid;
  v_msg  text := '';
  v_r    jsonb;
  v_ent  uuid;
  v_ev   uuid;
  v_ent2 uuid;
  v_oth  fin_entries%rowtype;
  a      fin_assets%rowtype;
  e      fin_entries%rowtype;
  ok     int := 0;
  n      int := 0;
begin
  select s.auth_uid into v_uid from staff s where s.role in ('owner', 'hq') and s.auth_uid is not null and s.deleted_at is null
   order by (s.role = 'owner') desc limit 1;
  if v_uid is null then v_msg := '⚪ 找不到有登入帳號的老闆或總部，測不了'; raise exception 'migi_rollback'; end if;
  perform set_config('request.jwt.claims', jsonb_build_object('sub', v_uid, 'role', 'authenticated')::text, true);

  select * into a from fin_assets where deleted_at is null and status = 'in_use' order by code limit 1;
  if a.id is null then v_msg := '⚪ 找不到財產，測不了'; raise exception 'migi_rollback'; end if;
  v_ent := (public.admin_fin_asset_repair_tx(a.id, a.acquired_on, '測試廠商', '鎖住測試', 2000, true)->>'entry_id')::uuid;
  select * into e from fin_entries where id = v_ent;

  -- ① 期間清單：那一筆帶 repair（財產編號對得上）
  n := n + 1;
  v_r := public.admin_fin_range_tx(e.store_id, e.entry_date, e.entry_date);
  if exists (select 1 from jsonb_array_elements(v_r->'expenses') x where x->>'id' = v_ent::text and x->'repair'->>'asset_code' = a.code) then
    ok := ok + 1; v_msg := v_msg || E'\n✅ ① 期間清單：那筆修繕費帶「來自 ' || a.code || ' 的維修」';
  else v_msg := v_msg || E'\n🔴 ① 清單沒帶 repair'; end if;

  -- ② 負對照：同一天其他費用的 repair 是 null
  n := n + 1;
  if not exists (select 1 from jsonb_array_elements(v_r->'expenses') x where x->>'id' <> v_ent::text and x->'repair' <> 'null'::jsonb) then
    ok := ok + 1; v_msg := v_msg || E'\n✅ ② 其他費用沒有被標成維修';
  else v_msg := v_msg || E'\n🔴 ② 有別的費用被標成維修'; end if;

  -- ③ 改金額擋下
  n := n + 1;
  v_r := public.admin_fin_save_entry_tx(v_ent, e.store_id, e.entry_date, e.category_code, 2500, e.note, false, null);
  if v_r->>'reason' = 'from_repair' then ok := ok + 1; v_msg := v_msg || E'\n✅ ③ 改金額擋下'; else v_msg := v_msg || E'\n🔴 ③ 沒擋：' || v_r::text; end if;

  -- ④ 改細項擋下
  n := n + 1;
  v_r := public.admin_fin_save_entry_tx(v_ent, e.store_id, e.entry_date,
           (select code from fin_categories where kind = 'expense' and not is_group and is_active and code <> 'ops_repair' order by code limit 1),
           e.amount, e.note, false, null);
  if v_r->>'reason' = 'from_repair' then ok := ok + 1; v_msg := v_msg || E'\n✅ ④ 改細項擋下'; else v_msg := v_msg || E'\n🔴 ④ 沒擋：' || v_r::text; end if;

  -- ⑤ 改備註可以（正對照：鎖的只有金額、細項、門市）
  n := n + 1;
  v_r := public.admin_fin_save_entry_tx(v_ent, e.store_id, e.entry_date, e.category_code, e.amount, '改過的備註', false, null);
  if (v_r->>'ok')::boolean and (select note from fin_entries where id = v_ent) = '改過的備註' then
    ok := ok + 1; v_msg := v_msg || E'\n✅ ⑤ 改備註照樣可以';
  else v_msg := v_msg || E'\n🔴 ⑤ 改備註被擋：' || v_r::text; end if;

  -- ⑥ 在每月費用刪除擋下
  n := n + 1;
  v_r := public.admin_fin_delete_entry_tx(v_ent);
  if v_r->>'reason' = 'from_repair' and (select deleted_at is null from fin_entries where id = v_ent) then
    ok := ok + 1; v_msg := v_msg || E'\n✅ ⑥ 在每月費用刪除擋下';
  else v_msg := v_msg || E'\n🔴 ⑥ 沒擋：' || v_r::text; end if;

  -- ⑦ 到資產清冊刪那筆維修紀錄：修繕費一起刪（原本的路還是通的）
  n := n + 1;
  select id into v_ev from fin_asset_events where entry_id = v_ent;
  v_r := public.admin_fin_asset_event_delete_tx(v_ev);
  if (v_r->>'ok')::boolean and (select deleted_at is not null from fin_entries where id = v_ent) then
    ok := ok + 1; v_msg := v_msg || E'\n✅ ⑦ 從資產清冊刪維修紀錄，修繕費一起刪';
  else v_msg := v_msg || E'\n🔴 ⑦ ' || v_r::text; end if;

  -- ⑧ 財產被刪掉之後就不再鎖（免得那筆費用永遠改不動）
  n := n + 1;
  v_ent2 := (public.admin_fin_asset_repair_tx(a.id, a.acquired_on, null, '鎖住測試二', 900, true)->>'entry_id')::uuid;
  perform public.admin_fin_asset_delete_tx(a.id);
  v_r := public.admin_fin_save_entry_tx(v_ent2, a.store_id, a.acquired_on, 'ops_repair', 950, null, false, null);
  if (v_r->>'ok')::boolean and (select amount from fin_entries where id = v_ent2) = 950 then
    ok := ok + 1; v_msg := v_msg || E'\n✅ ⑧ 財產刪掉之後，那筆修繕費可以改了';
  else v_msg := v_msg || E'\n🔴 ⑧ 還鎖著：' || v_r::text; end if;

  -- ⑨ 負對照：一般費用改金額、刪除照舊可以
  n := n + 1;
  select * into v_oth from fin_entries x where x.kind = 'expense' and x.deleted_at is null and x.asset_id is null
     and not exists (select 1 from fin_asset_events v where v.entry_id = x.id) order by x.created_at desc limit 1;
  if (public.admin_fin_save_entry_tx(v_oth.id, v_oth.store_id, v_oth.entry_date, v_oth.category_code, v_oth.amount + 1, v_oth.note, v_oth.is_fixed, null)->>'ok')::boolean
     and (public.admin_fin_delete_entry_tx(v_oth.id)->>'ok')::boolean then
    ok := ok + 1; v_msg := v_msg || E'\n✅ ⑨ 一般費用改金額、刪除照舊可以';
  else v_msg := v_msg || E'\n🔴 ⑨ 一般費用被誤擋'; end if;

  v_msg := '共 ' || ok || '/' || n || ' 格通過' || v_msg;
  raise exception 'migi_rollback';
exception when others then
  if sqlerrm <> 'migi_rollback' then v_msg := '🔴 跑到一半出錯：' || sqlerrm || E'\n' || coalesce(v_msg, ''); end if;
  perform set_config('migi.lock_test', v_msg, true);
end $$;
select coalesce(nullif(current_setting('migi.lock_test', true), ''), '🔴 沒有訊息') as "行為測試（已整筆退回）";
