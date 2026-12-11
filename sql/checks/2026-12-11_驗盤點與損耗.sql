-- ============================================================
-- 2026-12-11 行為測試：盤點（期初、每週、全盤、放棄）、損耗、歷史進貨分析
-- 在 Dashboard 跑（要切身分）；整段最後 raise migi_rollback，一筆都不留
-- 對象：sql/applied/2026-12-10_進銷存_盤點損耗與歷史進貨分析.sql 的 9 支函式（12-11 上線時還沒有實際執行過）
-- 用一間還沒有任何進銷存紀錄的店測（優先台南東區店），才測得到「第一次盤點＝期初」
-- ============================================================
do $$
declare
  v_org   uuid := (select id from orgs order by created_at limit 1);
  v_st    uuid;
  v_other uuid;
  v_today date := (now() at time zone 'Asia/Taipei')::date;
  v_mem   uuid;
  v_mem2  uuid;
  v_line  text := 'Utestcnt' || replace(gen_random_uuid()::text, '-', '');
  v_line2 text := 'Utestcntmgr' || replace(gen_random_uuid()::text, '-', '');
  v_hq    text;
  v_mgr   text;
  v_a     uuid;   -- 水餃：每週盤、一箱 24 包、有進過貨（平均成本 100）
  v_b     uuid;   -- 零食：每月盤、沒進過貨（平均成本 0）
  v_sup   uuid;
  v_c1    uuid;
  v_c2    uuid;
  v_c3    uuid;
  v_c4    uuid;
  v_fill  jsonb;
  v_fin   int;
  r       jsonb;
  v_msg   text := '';
  v_q     numeric;
  v_avg   numeric;
begin
  select s.id into v_st from stores s
   where s.org_id = v_org and s.deleted_at is null and not coalesce(s.is_virtual, false)
     and not exists (select 1 from inv_counts c where c.store_id = s.id)
     and not exists (select 1 from inv_moves m where m.store_id = s.id)
   order by (s.code = 'S04') desc, s.code desc limit 1;
  if v_st is null then
    perform set_config('migi.t', '⚪ 每一間店都已經有進銷存紀錄，這份測不了「第一次盤點＝期初」，要改寫', true);
    return;
  end if;
  select id into v_other from stores where org_id = v_org and deleted_at is null and id <> v_st limit 1;

  insert into members (org_id, display_name, line_user_id, is_test) values (v_org, '盤點測試總部', v_line, true) returning id into v_mem;
  insert into staff (org_id, name, role, store_id, member_id) values (v_org, '盤點測試總部', 'hq', null, v_mem);
  insert into members (org_id, display_name, line_user_id, is_test) values (v_org, '盤點測試主管', v_line2, true) returning id into v_mem2;   -- 暱稱不可以含「店長」
  insert into staff (org_id, name, role, store_id, member_id) values (v_org, '盤點測試店長', 'manager', v_st, v_mem2);
  v_hq  := json_build_object('sub', gen_random_uuid(), 'role', 'authenticated', 'app_metadata', json_build_object('line_user_id', v_line))::text;
  v_mgr := json_build_object('sub', gen_random_uuid(), 'role', 'authenticated', 'app_metadata', json_build_object('line_user_id', v_line2))::text;

  -- ══ 總部：兩個品項、進一批水餃（24 包 2,400 ⇒ 平均成本 100）══════════════════
  perform set_config('request.jwt.claims', v_hq, true);
  r := public.admin_inv_item_save_tx(null, '測試盤點水餃包', 'food', '包', '箱', 24, 'cogs_food', 'weekly', '冷凍櫃', null, true);
  v_a := (r->>'id')::uuid;
  r := public.admin_inv_item_save_tx(null, '測試盤點零食', 'snack', '包', null, null, 'cogs_snack', 'monthly', '倉庫', null, true);
  v_b := (r->>'id')::uuid;
  r := public.admin_inv_supplier_save_tx(null, '測試盤點冷凍行', null, null, null, true);
  v_sup := (r->>'id')::uuid;
  r := public.admin_inv_receipt_post_tx(v_st, v_sup, v_today, null, null,
         jsonb_build_array(jsonb_build_object('kind', 'item', 'item_id', v_a, 'buy_qty', 1, 'amount', 2400)));
  select count(*) into v_fin from fin_entries where store_id = v_st and deleted_at is null;
  v_msg := v_msg || case when v_a is not null and v_b is not null and (r->>'ok')::boolean then '✅' else '🔴 ' || r::text end
           || ' ① 準備：兩個品項、水餃進 24 包（平均成本 100）' || E'\n';

  -- ══ 第一次盤點＝期初 ═══════════════════════════════════════════════
  r := public.admin_inv_count_start_tx(v_st, 'weekly');
  v_c1 := (r->>'id')::uuid;
  v_msg := v_msg || case when (r->>'is_opening')::boolean and r->>'scope' = 'full'
                          and (select count(*) from inv_count_lines where count_id = v_c1 and item_id in (v_a, v_b)) = 2
                         then '✅' else '🔴 ' || r::text end || ' ② 第一次就算選「只盤每週」也是全盤、期初，兩個品項都在單上' || E'\n';
  r := public.admin_inv_count_start_tx(v_st, 'full');
  v_msg := v_msg || case when (r->>'resumed')::boolean and (r->>'id')::uuid = v_c1 then '✅' else '🔴 ' || r::text end
           || ' ③ 有草稿時再開一次 ⇒ 回同一張' || E'\n';
  -- 線上如果已經有別的品項：照帳面數填（差異 0，不影響這份測試）
  select coalesce(jsonb_agg(jsonb_build_object('item_id', l.item_id, 'counted', public._inv_qty(v_st, l.item_id))), '[]'::jsonb) into v_fill
    from inv_count_lines l where l.count_id = v_c1 and l.item_id not in (v_a, v_b);
  perform public.admin_inv_count_save_tx(v_c1, v_fill);

  r := public.admin_inv_count_save_tx(v_c1, jsonb_build_array(jsonb_build_object('item_id', v_a, 'counted', -1)));
  v_msg := v_msg || case when r->>'reason' = 'bad_qty' then '✅' else '🔴 ' || r::text end || ' ④ 數量打負的擋下' || E'\n';
  r := public.admin_inv_count_save_tx(v_c1, jsonb_build_array(jsonb_build_object('item_id', v_a, 'counted', 30)), '開幕前盤一次');
  r := public.admin_inv_count_post_tx(v_c1);
  v_msg := v_msg || case when r->>'reason' = 'missing' and r->>'message' like '%測試盤點零食%' then '✅' else '🔴 ' || r::text end
           || ' ⑤ 全盤有一項沒填 ⇒ 擋下並說是哪一項' || E'\n';
  r := public.admin_inv_count_save_tx(v_c1, jsonb_build_array(jsonb_build_object('item_id', v_b, 'counted', 10)));
  r := public.admin_inv_count_post_tx(v_c1);
  v_msg := v_msg || case when r->>'reason' = 'need_cost' and r->>'message' like '%測試盤點零食%' and r->>'message' not like '%測試盤點水餃包%'
                         then '✅' else '🔴 ' || r::text end || ' ⑥ 期初：沒有平均成本的要填單價（水餃有成本，不用填）' || E'\n';
  r := public.admin_inv_count_tx(v_c1);
  v_msg := v_msg || case when r->'count'->>'status' = 'draft' and r->'count'->>'note' = '開幕前盤一次'
                          and (select (x->>'book')::numeric from jsonb_array_elements(r->'lines') x where x->>'item_id' = v_a::text) = 24
                          and (select (x->>'counted')::numeric from jsonb_array_elements(r->'lines') x where x->>'item_id' = v_a::text) = 30
                         then '✅' else '🔴 ' || left(r::text, 160) end || ' ⑦ 草稿讀得回來：帳面 24、實點 30、備註有存' || E'\n';
  r := public.admin_inv_count_save_tx(v_c1, jsonb_build_array(jsonb_build_object('item_id', v_b, 'counted', 10, 'unit_cost', 15)));
  r := public.admin_inv_count_post_tx(v_c1);
  select avg_cost into v_avg from inv_store_items where store_id = v_st and item_id = v_b;
  v_msg := v_msg || case when (r->>'ok')::boolean and (r->>'is_opening')::boolean and (r->>'adjusted')::int = 2
                          and public._inv_qty(v_st, v_a) = 30 and public._inv_qty(v_st, v_b) = 10 and v_avg = 15
                          and (select avg_cost from inv_store_items where store_id = v_st and item_id = v_a) = 100
                          and (select count(*) from inv_moves where store_id = v_st and type = 'opening' and ref_id = v_c1) = 2
                          and (select book_qty from inv_count_lines where count_id = v_c1 and item_id = v_a) = 24
                          and (select counted_on from inv_counts where id = v_c1) = v_today
                         then '✅' else '🔴 ' || r::text || ' 零食平均 ' || coalesce(v_avg::text, 'null') end
           || ' ⑧ 完成期初：水餃 30（成本維持 100）、零食 10（成本 15），帳面快照留下' || E'\n';
  r := public.admin_inv_count_save_tx(v_c1, jsonb_build_array(jsonb_build_object('item_id', v_a, 'counted', 1)));
  v_msg := v_msg || case when r->>'reason' = 'posted' and (public.admin_inv_count_discard_tx(v_c1))->>'reason' = 'posted'
                          and (public.admin_inv_count_post_tx(v_c1))->>'reason' = 'posted'
                         then '✅' else '🔴 ' || r::text end || ' ⑨ 完成的盤點不能改、不能放棄、不能再完成一次' || E'\n';

  -- ══ 損耗 ══════════════════════════════════════════════════════
  r := public.admin_inv_waste_tx(v_st, v_a, 2, 'expired');
  v_msg := v_msg || case when (r->>'ok')::boolean and (r->>'left')::numeric = 28
                          and exists (select 1 from inv_moves where store_id = v_st and item_id = v_a and type = 'waste' and qty = -2 and unit_cost = 100 and reason = '過期')
                         then '✅' else '🔴 ' || r::text end || ' ⑩ 損耗 2 包（過期）⇒ 剩 28，照平均成本 100 記' || E'\n';
  v_msg := v_msg || case when (public.admin_inv_waste_tx(v_st, v_a, 0, 'expired'))->>'reason' = 'bad_qty'
                          and (public.admin_inv_waste_tx(v_st, v_a, 1, 'stolen'))->>'reason' = 'bad_reason'
                          and (public.admin_inv_waste_tx(v_st, v_a, 1, 'other', '  '))->>'reason' = 'need_note'
                          and public._inv_qty(v_st, v_a) = 28
                         then '✅' else '🔴' end || ' ⑪ 數量 0、不認得的原因、「其他」沒寫說明都擋下，庫存沒動' || E'\n';
  r := public.admin_inv_waste_tx(v_st, v_a, 1, 'other', '客人打翻');
  r := public.admin_inv_wastes_tx(v_st, v_today - 1, v_today);
  v_msg := v_msg || case when jsonb_array_length(r->'wastes') = 2
                          and exists (select 1 from jsonb_array_elements(r->'wastes') x where x->>'reason' = '其他：客人打翻' and (x->>'value')::int = 100)
                          and exists (select 1 from jsonb_array_elements(r->'wastes') x where x->>'reason' = '過期' and (x->>'value')::int = 200 and (x->>'qty')::numeric = 2)
                         then '✅' else '🔴 ' || left(r::text, 200) end || ' ⑫ 損耗紀錄兩筆：過期 2 包 200 元、其他（客人打翻）1 包 100 元' || E'\n';

  -- ══ 第二次：只盤每週的（少了 2 包）══════════════════════════════════════
  r := public.admin_inv_count_start_tx(v_st, 'weekly');
  v_c2 := (r->>'id')::uuid;
  v_msg := v_msg || case when (r->>'is_opening')::boolean = false and r->>'scope' = 'weekly'
                          and exists (select 1 from inv_count_lines where count_id = v_c2 and item_id = v_a)
                          and not exists (select 1 from inv_count_lines where count_id = v_c2 and item_id = v_b)
                         then '✅' else '🔴 ' || r::text end || ' ⑬ 第二次選只盤每週 ⇒ 不是期初，單上只有每週盤的品項' || E'\n';
  r := public.admin_inv_count_post_tx(v_c2);
  v_msg := v_msg || case when r->>'reason' = 'empty' then '✅' else '🔴 ' || r::text end || ' ⑭ 一項都沒盤不能完成' || E'\n';
  r := public.admin_inv_count_save_tx(v_c2, jsonb_build_array(jsonb_build_object('item_id', v_a, 'counted', 25, 'unit_cost', 999)));
  r := public.admin_inv_count_post_tx(v_c2);
  v_msg := v_msg || case when (r->>'ok')::boolean and (r->>'adjusted')::int = 1 and public._inv_qty(v_st, v_a) = 25
                          and (select avg_cost from inv_store_items where store_id = v_st and item_id = v_a) = 100
                          and exists (select 1 from inv_moves where store_id = v_st and item_id = v_a and type = 'count_adjust' and qty = -2 and ref_id = v_c2)
                          and (select unit_cost from inv_count_lines where count_id = v_c2 and item_id = v_a) is null
                         then '✅' else '🔴 ' || r::text end || ' ⑮ 帳面 27、實點 25 ⇒ 盤點差異 −2，平均成本不變；不是期初就不收單價' || E'\n';

  -- ══ 第三次：全盤，多出來 1 包（不是期初 ⇒ 記盤點差異，不是期初入庫）════════════════
  r := public.admin_inv_count_start_tx(v_st, 'full');
  v_c3 := (r->>'id')::uuid;
  select coalesce(jsonb_agg(jsonb_build_object('item_id', l.item_id, 'counted', public._inv_qty(v_st, l.item_id))), '[]'::jsonb) into v_fill
    from inv_count_lines l where l.count_id = v_c3 and l.item_id <> v_a;
  perform public.admin_inv_count_save_tx(v_c3, v_fill);
  r := public.admin_inv_count_save_tx(v_c3, jsonb_build_array(jsonb_build_object('item_id', v_a, 'counted', 26)));
  r := public.admin_inv_count_post_tx(v_c3);
  v_msg := v_msg || case when (r->>'ok')::boolean and (r->>'adjusted')::int = 1 and public._inv_qty(v_st, v_a) = 26 and public._inv_qty(v_st, v_b) = 10
                          and exists (select 1 from inv_moves where store_id = v_st and item_id = v_a and type = 'count_adjust' and qty = 1 and ref_id = v_c3)
                         then '✅' else '🔴 ' || r::text end || ' ⑯ 全盤多 1 包 ⇒ 盤點差異 ＋1；跟帳面一樣的零食不寫流水' || E'\n';

  r := public.admin_inv_counts_tx(v_st);
  v_msg := v_msg || case when (r->>'has_opening')::boolean and jsonb_array_length(r->'counts') = 3
                          and exists (select 1 from jsonb_array_elements(r->'counts') x where x->>'id' = v_c2::text and (x->>'diff_n')::int = 1 and (x->>'diff_value')::int = -200)
                          and exists (select 1 from jsonb_array_elements(r->'counts') x where x->>'id' = v_c1::text and (x->>'is_opening')::boolean)
                         then '✅' else '🔴 ' || left(r::text, 200) end || ' ⑰ 盤點紀錄三張：第二張差異 1 項、−200 元' || E'\n';

  -- ══ 放棄草稿 ═══════════════════════════════════════════════════
  r := public.admin_inv_count_start_tx(v_st, 'full');
  v_c4 := (r->>'id')::uuid;
  r := public.admin_inv_count_discard_tx(v_c4);
  v_msg := v_msg || case when (r->>'ok')::boolean and not exists (select 1 from inv_counts where id = v_c4)
                          and not exists (select 1 from inv_count_lines where count_id = v_c4)
                         then '✅' else '🔴 ' || r::text end || ' ⑱ 放棄草稿 ⇒ 整張刪掉' || E'\n';

  -- ══ 每月費用沒被碰到、歷史進貨分析 ══════════════════════════════════════
  v_msg := v_msg || case when (select count(*) from fin_entries where store_id = v_st and deleted_at is null) = v_fin then '✅'
                         else '🔴 ' || (select count(*) from fin_entries where store_id = v_st and deleted_at is null) || ' ≠ ' || v_fin end
           || ' ⑲ 盤點與損耗都沒有動到每月費用' || E'\n';
  r := public.admin_inv_purchase_history_tx(v_st, v_today - 30, v_today);
  v_msg := v_msg || case when (r->>'ok')::boolean and (r->>'entries')::int >= 1
                          and exists (select 1 from jsonb_array_elements(r->'items') x where x->>'name' = '測試盤點水餃包' and (x->>'single_amt')::int = 2400)
                         then '✅' else '🔴 ' || left(r::text, 200) end || ' ⑳ 歷史進貨分析讀得到剛剛那張進貨單（水餃 2,400）' || E'\n';
  r := public.admin_inv_purchase_history_tx('22222222-2222-2222-2222-222222222222', date '2020-01-01', v_today);
  v_msg := v_msg || case when (r->>'ok')::boolean and (r->>'entries')::int >= 400 then '✅ ' else '⚪ ' end
           || '㉑ 自由店的歷史進貨：' || coalesce(r->>'entries', '—') || ' 筆、' || coalesce(r->>'total', '—') || ' 元、拆出 '
           || coalesce(jsonb_array_length(r->'items')::text, '—') || ' 樣東西（12-10 查是 486 筆）' || E'\n';

  -- ══ 店長：自己的店可以，別間店不行 ══════════════════════════════════════
  perform set_config('request.jwt.claims', v_mgr, true);
  r := public.admin_inv_count_start_tx(v_st, 'weekly');
  v_c4 := (r->>'id')::uuid;
  v_msg := v_msg || case when (r->>'ok')::boolean and ((public.admin_inv_waste_tx(v_st, v_a, 1, 'tasting'))->>'ok')::boolean
                          and ((public.admin_inv_count_discard_tx(v_c4))->>'ok')::boolean
                         then '✅' else '🔴 ' || r::text end || ' ㉒ 店長在自己的店可以盤點、登記損耗、放棄草稿' || E'\n';
  v_msg := v_msg || case when (public.admin_inv_count_start_tx(v_other, 'full'))->>'reason' = 'forbidden'
                          and (public.admin_inv_waste_tx(v_other, v_a, 1, 'tasting'))->>'reason' = 'forbidden'
                          and (public.admin_inv_counts_tx(v_other))->>'reason' = 'forbidden'
                          and (public.admin_inv_wastes_tx(v_other, v_today, v_today))->>'reason' = 'forbidden'
                          and (public.admin_inv_purchase_history_tx(v_other, v_today, v_today))->>'reason' = 'forbidden'
                          and (public.admin_inv_count_tx(v_c1))->>'ok' = 'true'
                         then '✅' else '🔴' end || ' ㉓ 店長碰不到別間店的盤點、損耗、分析（自己店的盤點單看得到）' || E'\n';

  raise exception 'migi_rollback';
exception when others then
  perform set_config('migi.t', case when sqlerrm = 'migi_rollback' then v_msg else '🔴 中途出錯：' || sqlerrm || E'\n' || v_msg end, true);
end $$;
select coalesce(nullif(current_setting('migi.t', true), ''), '🔴 沒有訊息') as "驗盤點與損耗";
