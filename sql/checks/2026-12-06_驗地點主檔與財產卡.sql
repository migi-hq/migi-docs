/* ============================================================
   行為測試：地點主檔與財產卡（2026-12-06）
   先跑 sql/pending/2026-12-06_地點主檔與財產卡欄位.sql，再跑這一份。
   用老闆的身分真的叫一次每支函式、看回傳；最後故意 raise 讓整筆退回 —— 一筆都不留（硬規則 1.8 允許的那一種 raise）。
   結果用 set_config 寫在 exception 處理器裡（硬規則 3.9），最後一支 SELECT 讀出來。
   ============================================================ */
do $$
declare
  v_uid   uuid;
  v_msg   text := '';
  v_r     jsonb;
  v_place uuid;
  a       fin_assets%rowtype;
  b       fin_assets%rowtype;
  v_ent   uuid[];
  v_entb  uuid[];
  ok      int := 0;
  n       int := 0;
begin
  -- 身分：老闆（有 auth_uid 的 owner／hq 那一列）
  select s.auth_uid into v_uid from staff s where s.role in ('owner', 'hq') and s.auth_uid is not null and s.deleted_at is null
   order by (s.role = 'owner') desc limit 1;
  if v_uid is null then
    v_msg := '⚪ 找不到有登入帳號的老闆或總部，測不了';
    raise exception 'migi_rollback';
  end if;
  perform set_config('request.jwt.claims', jsonb_build_object('sub', v_uid, 'role', 'authenticated')::text, true);

  -- 樣本：兩項使用中的財產（同一間店）
  select * into a from fin_assets where deleted_at is null and status = 'in_use' order by code limit 1;
  select * into b from fin_assets where deleted_at is null and status = 'in_use' and store_id = a.store_id and id <> a.id order by code limit 1;
  if a.id is null or b.id is null then
    v_msg := '⚪ 找不到兩項同店的財產，測不了';
    raise exception 'migi_rollback';
  end if;
  select array_agg(id) into v_ent  from fin_entries where asset_id = a.id and deleted_at is null;
  select array_agg(id) into v_entb from fin_entries where asset_id = b.id and deleted_at is null;

  -- ① 新增倉庫
  n := n + 1;
  v_r := public.admin_place_save_tx(null, 'warehouse', '測試倉庫＿行為測試', '測試地址', null, true);
  v_place := (v_r->>'id')::uuid;
  if (v_r->>'ok')::boolean then ok := ok + 1; v_msg := v_msg || E'\n✅ ① 新增倉庫'; else v_msg := v_msg || E'\n🔴 ① 新增倉庫：' || v_r::text; end if;

  -- ② 同名不行
  n := n + 1;
  v_r := public.admin_place_save_tx(null, 'office', '測試倉庫＿行為測試', null, null, true);
  if v_r->>'reason' = 'name_taken' then ok := ok + 1; v_msg := v_msg || E'\n✅ ② 同名擋下'; else v_msg := v_msg || E'\n🔴 ② 同名沒擋：' || v_r::text; end if;

  -- ③ 不能新增門市
  n := n + 1;
  v_r := public.admin_place_save_tx(null, 'store', '測試門市＿行為測試', null, null, true);
  if v_r->>'reason' = 'bad_kind' then ok := ok + 1; v_msg := v_msg || E'\n✅ ③ 門市擋下'; else v_msg := v_msg || E'\n🔴 ③ 門市沒擋：' || v_r::text; end if;

  -- ④ 地點清單有它，也有門市（正對照：不是空的）
  n := n + 1;
  v_r := public.admin_places_tx();
  if exists (select 1 from jsonb_array_elements(v_r->'places') x where x->>'id' = v_place::text and x->>'kind' = 'warehouse')
     and exists (select 1 from jsonb_array_elements(v_r->'places') x where x->>'kind' = 'store') then
    ok := ok + 1; v_msg := v_msg || E'\n✅ ④ 地點清單有新倉庫、也有門市（共 ' || jsonb_array_length(v_r->'places') || ' 個）';
  else v_msg := v_msg || E'\n🔴 ④ 地點清單不對：' || left(v_r::text, 300); end if;

  -- ⑤ 財產 A 搬到倉庫、填供應商與標籤
  n := n + 1;
  v_r := public.admin_fin_asset_save_tx(a.id, a.store_id, a.name, a.spec, a.qty, a.unit, a.account, a.treatment, a.acquired_on, a.in_service_on,
           a.useful_years, '二樓', a.note, v_ent, '測試供應商', '測試型號', 'SN-1', date '2027-01-01', 'AB-00000000', '店長', 'TAG-行為測試', v_place);
  select * into a from fin_assets where id = a.id;
  if (v_r->>'ok')::boolean and a.place_id = v_place and a.place_store_id is null and a.supplier = '測試供應商' and a.tag_no = 'TAG-行為測試'
     and a.location = '二樓' then
    ok := ok + 1; v_msg := v_msg || E'\n✅ ⑤ 財產搬到倉庫、七個欄位寫進去';
  else v_msg := v_msg || E'\n🔴 ⑤ 存不對：' || v_r::text; end if;

  -- ⑥ 讀資產清冊：存放地點名稱是那個倉庫、所屬門市不變
  n := n + 1;
  v_r := public.admin_fin_assets_tx(a.store_id);
  if exists (select 1 from jsonb_array_elements(v_r->'assets') x
              where x->>'id' = a.id::text and x->>'place_name' = '測試倉庫＿行為測試' and x->>'supplier' = '測試供應商')
     and a.store_id = (select store_id from fin_assets where id = a.id) then
    ok := ok + 1; v_msg := v_msg || E'\n✅ ⑥ 清冊回存放地點名稱與新欄位；所屬門市沒變';
  else v_msg := v_msg || E'\n🔴 ⑥ 清冊回傳不對'; end if;

  -- ⑦ 還放著財產的倉庫不能刪
  n := n + 1;
  v_r := public.admin_place_delete_tx(v_place);
  if v_r->>'reason' = 'in_use' then ok := ok + 1; v_msg := v_msg || E'\n✅ ⑦ 還放著財產的倉庫刪不掉'; else v_msg := v_msg || E'\n🔴 ⑦ 沒擋：' || v_r::text; end if;

  -- ⑧ 別的財產用同一個標籤不行
  n := n + 1;
  v_r := public.admin_fin_asset_save_tx(b.id, b.store_id, b.name, b.spec, b.qty, b.unit, b.account, b.treatment, b.acquired_on, b.in_service_on,
           b.useful_years, b.location, b.note, v_entb, null, null, null, null, null, null, 'TAG-行為測試', null);
  if v_r->>'reason' = 'tag_taken' then ok := ok + 1; v_msg := v_msg || E'\n✅ ⑧ 重複的財產標籤擋下'; else v_msg := v_msg || E'\n🔴 ⑧ 沒擋：' || v_r::text; end if;

  -- ⑨ 亂給一個地點不行
  n := n + 1;
  v_r := public.admin_fin_asset_save_tx(b.id, b.store_id, b.name, b.spec, b.qty, b.unit, b.account, b.treatment, b.acquired_on, b.in_service_on,
           b.useful_years, b.location, b.note, v_entb, null, null, null, null, null, null, null, gen_random_uuid());
  if v_r->>'reason' = 'bad_place' then ok := ok + 1; v_msg := v_msg || E'\n✅ ⑨ 不存在的地點擋下'; else v_msg := v_msg || E'\n🔴 ⑨ 沒擋：' || v_r::text; end if;

  -- ⑩ 停用的倉庫不能新選（B 原本不在那裡），但 A 原本就在那裡可以照存
  n := n + 1;
  perform public.admin_place_save_tx(v_place, 'warehouse', '測試倉庫＿行為測試', null, null, false);
  v_r := public.admin_fin_asset_save_tx(b.id, b.store_id, b.name, b.spec, b.qty, b.unit, b.account, b.treatment, b.acquired_on, b.in_service_on,
           b.useful_years, b.location, b.note, v_entb, null, null, null, null, null, null, null, v_place);
  if v_r->>'reason' = 'bad_place'
     and (public.admin_fin_asset_save_tx(a.id, a.store_id, a.name, a.spec, a.qty, a.unit, a.account, a.treatment, a.acquired_on, a.in_service_on,
           a.useful_years, a.location, a.note, v_ent, a.supplier, a.brand_model, a.serial_no, a.warranty_until, a.invoice_no, a.custodian, a.tag_no, v_place)->>'ok')::boolean then
    ok := ok + 1; v_msg := v_msg || E'\n✅ ⑩ 停用的倉庫：新選擋下、原本在那裡的照存';
  else v_msg := v_msg || E'\n🔴 ⑩ 停用的倉庫判斷不對：' || v_r::text; end if;

  -- ⑪ 存放地點留空＝回到所屬門市
  n := n + 1;
  v_r := public.admin_fin_asset_save_tx(a.id, a.store_id, a.name, a.spec, a.qty, a.unit, a.account, a.treatment, a.acquired_on, a.in_service_on,
           a.useful_years, null, a.note, v_ent, null, null, null, null, null, null, null, null);
  select * into a from fin_assets where id = a.id;
  if (v_r->>'ok')::boolean and a.place_store_id = a.store_id and a.place_id is null and a.supplier is null then
    ok := ok + 1; v_msg := v_msg || E'\n✅ ⑪ 存放地點留空＝所屬門市；清空的欄位真的清掉';
  else v_msg := v_msg || E'\n🔴 ⑪ ' || v_r::text; end if;

  -- ⑫ 負對照：沒有身分的人什麼都做不了
  n := n + 1;
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  if public.admin_places_tx()->>'reason' = 'forbidden' and public.admin_place_save_tx(null, 'office', 'x', null, null, true)->>'reason' = 'forbidden' then
    ok := ok + 1; v_msg := v_msg || E'\n✅ ⑫ 沒有身分：讀、寫都擋下';
  else v_msg := v_msg || E'\n🔴 ⑫ 沒有身分卻沒擋'; end if;

  v_msg := '共 ' || ok || '/' || n || ' 格通過' || v_msg;
  raise exception 'migi_rollback';
exception when others then
  if sqlerrm <> 'migi_rollback' then v_msg := '🔴 跑到一半出錯：' || sqlerrm || E'\n' || coalesce(v_msg, ''); end if;
  perform set_config('migi.place_test', v_msg, true);
end $$;
select coalesce(nullif(current_setting('migi.place_test', true), ''), '🔴 沒有訊息') as "行為測試（已整筆退回）";
