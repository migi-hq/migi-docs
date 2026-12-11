-- ============================================================
-- 2026-12-11 行為測試：店長盤點時看不到帳面數，完成之後才看得到；老闆與總部隨時看得到
-- 在 Dashboard 跑（要切身分）；整段最後 raise migi_rollback，一筆都不留
-- 先跑 sql/pending/2026-12-11_店長盤點看不到帳面數.sql
-- ============================================================
do $$
declare
  v_org   uuid := (select id from orgs order by created_at limit 1);
  v_st    uuid;
  v_today date := (now() at time zone 'Asia/Taipei')::date;
  v_mem   uuid;
  v_mem2  uuid;
  v_line  text := 'Utestbl' || replace(gen_random_uuid()::text, '-', '');
  v_line2 text := 'Utestblmgr' || replace(gen_random_uuid()::text, '-', '');
  v_hq    text;
  v_mgr   text;
  v_a     uuid;
  v_sup   uuid;
  v_c     uuid;
  v_fill  jsonb;
  r       jsonb;
  x       jsonb;
  v_msg   text := '';
begin
  select s.id into v_st from stores s
   where s.org_id = v_org and s.deleted_at is null and not coalesce(s.is_virtual, false)
     and not exists (select 1 from inv_counts c where c.store_id = s.id and c.status = 'draft')
   order by (s.code = 'S04') desc, s.code desc limit 1;
  insert into members (org_id, display_name, line_user_id, is_test) values (v_org, '盲盤測試總部', v_line, true) returning id into v_mem;
  insert into staff (org_id, name, role, store_id, member_id) values (v_org, '盲盤測試總部', 'hq', null, v_mem);
  insert into members (org_id, display_name, line_user_id, is_test) values (v_org, '盲盤測試主管', v_line2, true) returning id into v_mem2;   -- 暱稱不可以含「店長」
  insert into staff (org_id, name, role, store_id, member_id) values (v_org, '盲盤測試店長', 'manager', v_st, v_mem2);
  v_hq  := json_build_object('sub', gen_random_uuid(), 'role', 'authenticated', 'app_metadata', json_build_object('line_user_id', v_line))::text;
  v_mgr := json_build_object('sub', gen_random_uuid(), 'role', 'authenticated', 'app_metadata', json_build_object('line_user_id', v_line2))::text;

  -- 總部：一個品項、進 24 包（帳面 24、平均成本 100）
  perform set_config('request.jwt.claims', v_hq, true);
  r := public.admin_inv_item_save_tx(null, '測試盲盤水餃包', 'food', '包', '箱', 24, 'cogs_food', 'weekly', null, null, true);
  v_a := (r->>'id')::uuid;
  r := public.admin_inv_supplier_save_tx(null, '測試盲盤冷凍行', null, null, null, true);
  v_sup := (r->>'id')::uuid;
  perform public.admin_inv_receipt_post_tx(v_st, v_sup, v_today, null, null,
            jsonb_build_array(jsonb_build_object('kind', 'item', 'item_id', v_a, 'buy_qty', 1, 'amount', 2400)));

  -- 店長開一張盤點單
  perform set_config('request.jwt.claims', v_mgr, true);
  r := public.admin_inv_count_start_tx(v_st, 'full');
  v_c := (r->>'id')::uuid;
  r := public.admin_inv_count_tx(v_c);
  select e into x from jsonb_array_elements(r->'lines') e where e->>'item_id' = v_a::text;
  v_msg := v_msg || case when (r->>'ok')::boolean and x is not null and x->>'book' is null and (x->>'cost')::numeric = 100
                         then '✅' else '🔴 ' || coalesce(x::text, left(r::text, 120)) end || ' ① 店長盤的時候拿不到帳面數（平均成本照樣有）' || E'\n';

  -- 同一張草稿，總部看得到帳面 24
  perform set_config('request.jwt.claims', v_hq, true);
  r := public.admin_inv_count_tx(v_c);
  select e into x from jsonb_array_elements(r->'lines') e where e->>'item_id' = v_a::text;
  v_msg := v_msg || case when (x->>'book')::numeric = 24 then '✅' else '🔴 ' || coalesce(x::text, '沒有那一行') end || ' ② 同一張草稿，總部看得到帳面 24' || E'\n';

  -- 店長打 20、完成 ⇒ 完成之後他也看得到帳面 24 與實點 20
  perform set_config('request.jwt.claims', v_mgr, true);
  select coalesce(jsonb_agg(jsonb_build_object('item_id', l.item_id, 'counted', public._inv_qty(v_st, l.item_id))), '[]'::jsonb) into v_fill
    from inv_count_lines l where l.count_id = v_c and l.item_id <> v_a;
  perform public.admin_inv_count_save_tx(v_c, v_fill);
  perform public.admin_inv_count_save_tx(v_c, jsonb_build_array(jsonb_build_object('item_id', v_a, 'counted', 20, 'unit_cost', 100)));
  r := public.admin_inv_count_post_tx(v_c);
  v_msg := v_msg || case when (r->>'ok')::boolean then '✅' else '🔴 ' || r::text end || ' ③ 店長看不到帳面數照樣能完成盤點' || E'\n';
  r := public.admin_inv_count_tx(v_c);
  select e into x from jsonb_array_elements(r->'lines') e where e->>'item_id' = v_a::text;
  v_msg := v_msg || case when (x->>'book')::numeric = 24 and (x->>'counted')::numeric = 20 then '✅' else '🔴 ' || coalesce(x::text, '沒有那一行') end
           || ' ④ 完成之後店長看得到帳面 24、實點 20' || E'\n';

  raise exception 'migi_rollback';
exception when others then
  perform set_config('migi.t', case when sqlerrm = 'migi_rollback' then v_msg else '🔴 中途出錯：' || sqlerrm || E'\n' || v_msg end, true);
end $$;
select coalesce(nullif(current_setting('migi.t', true), ''), '🔴 沒有訊息') as "驗店長盤點看不到帳面數";
