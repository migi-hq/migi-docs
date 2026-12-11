-- ============================================================
-- 2026-12-11 行為測試：歷史進貨還原的品項對照（讀、存、擋牆、權限），以及歷史進貨分析改寫後數字沒變
-- 在 Dashboard 跑（要切身分）；整段最後 raise migi_rollback，一筆都不留（測試裡存的對照也會回滾）
-- 先跑 sql/pending/2026-12-11_歷史進貨還原_品項對照.sql
-- ============================================================
do $$
declare
  v_org   uuid := (select id from orgs order by created_at limit 1);
  v_s01   uuid := '22222222-2222-2222-2222-222222222222';
  v_today date := (now() at time zone 'Asia/Taipei')::date;
  v_mem   uuid;
  v_mem2  uuid;
  v_line  text := 'Utestbf' || replace(gen_random_uuid()::text, '-', '');
  v_line2 text := 'Utestbfmgr' || replace(gen_random_uuid()::text, '-', '');
  v_hq    text;
  v_mgr   text;
  r       jsonb;
  h       jsonb;
  x       jsonb;
  v_msg   text := '';
  v_name  text;
  p1      jsonb := jsonb_build_array(jsonb_build_object('from', null, 'price', 2090));
begin
  insert into members (org_id, display_name, line_user_id, is_test) values (v_org, '還原測試總部', v_line, true) returning id into v_mem;
  insert into staff (org_id, name, role, store_id, member_id) values (v_org, '還原測試總部', 'hq', null, v_mem);
  insert into members (org_id, display_name, line_user_id, is_test) values (v_org, '還原測試主管', v_line2, true) returning id into v_mem2;   -- 暱稱不可以含「店長」
  insert into staff (org_id, name, role, store_id, member_id) values (v_org, '還原測試店長', 'manager', v_s01, v_mem2);
  v_hq  := json_build_object('sub', gen_random_uuid(), 'role', 'authenticated', 'app_metadata', json_build_object('line_user_id', v_line))::text;
  v_mgr := json_build_object('sub', gen_random_uuid(), 'role', 'authenticated', 'app_metadata', json_build_object('line_user_id', v_line2))::text;

  perform set_config('request.jwt.claims', v_hq, true);
  r := public.admin_inv_backfill_tx(v_s01);
  -- 拿歷史裡買最多次的那一樣當樣本（12-11 是可樂機原料）
  select e->>'name' into v_name from jsonb_array_elements(r->'items') e order by (e->>'times')::int desc limit 1;
  select e into x from jsonb_array_elements(r->'items') e where e->>'name' = v_name;
  v_msg := v_msg || case when (r->>'ok')::boolean and (r->>'entries')::int > 0 and jsonb_array_length(r->'items') > 0 and jsonb_array_length(r->'parts') >= (r->>'entries')::int
                         then '✅' else '🔴 ' || left(r::text, 160) end
           || ' ① 讀得到：' || coalesce(r->>'entries', '—') || ' 筆、' || coalesce(r->>'total', '—') || ' 元、' || coalesce(jsonb_array_length(r->'items')::text, '—')
           || ' 樣；買最多次的是「' || coalesce(v_name, '—') || '」' || coalesce(x->>'times', '—') || ' 次' || E'\n';

  -- 歷史進貨分析改成叫同一支拆品名 ⇒ 筆數與金額要跟這一頁一樣
  h := public.admin_inv_purchase_history_tx(v_s01, date '2015-01-01', v_today);
  v_msg := v_msg || case when (h->>'entries')::int = (r->>'entries')::int and (h->>'total')::numeric = (r->>'total')::numeric
                          and jsonb_array_length(h->'items') = jsonb_array_length(r->'items')
                         then '✅' else '🔴 分析 ' || coalesce(h->>'entries', '—') || ' 筆 ' || coalesce(h->>'total', '—') || ' 元' end
           || ' ② 歷史進貨分析的筆數、金額、樣數跟這一頁一樣' || E'\n';

  -- 擋牆
  v_msg := v_msg || case when (public.admin_inv_backfill_save_tx(v_s01, '歷史裡沒有的東西', 'expense', null, null, null, 'unit', null, null, null))->>'reason' = 'bad_name' then '✅' else '🔴' end
           || ' ③ 歷史裡沒有的品名擋下' || E'\n';
  v_msg := v_msg || case when (public.admin_inv_backfill_save_tx(v_s01, v_name, null, null, null, null, 'unit', null, null, null))->>'reason' = 'bad_mode'
                          and (public.admin_inv_backfill_save_tx(v_s01, v_name, 'item', '  ', null, null, 'unit', p1, null, null))->>'reason' = 'bad_unit'
                          and (public.admin_inv_backfill_save_tx(v_s01, v_name, 'item', '桶', '箱', null, 'unit', p1, null, null))->>'reason' = 'bad_ratio'
                          and (public.admin_inv_backfill_save_tx(v_s01, v_name, 'item', '桶', null, null, 'buy', p1, null, null))->>'reason' = 'bad_per'
                          and (public.admin_inv_backfill_save_tx(v_s01, v_name, 'item', '桶', null, null, 'unit', '[]'::jsonb, null, null))->>'reason' = 'need_price'
                         then '✅' else '🔴' end || ' ④ 沒選種類、沒填單位、有箱沒填幾個、每箱價卻沒有箱、沒填單價，都擋下' || E'\n';
  v_msg := v_msg || case when (public.admin_inv_backfill_save_tx(v_s01, v_name, 'item', '桶', null, null, 'unit',
                                 jsonb_build_array(jsonb_build_object('from', '2025-01-01', 'price', 2090)), null, null))->>'reason' = 'bad_first'
                          and (public.admin_inv_backfill_save_tx(v_s01, v_name, 'item', '桶', null, null, 'unit',
                                 p1 || jsonb_build_array(jsonb_build_object('from', null, 'price', 2255)), null, null))->>'reason' = 'bad_from'
                          and (public.admin_inv_backfill_save_tx(v_s01, v_name, 'item', '桶', null, null, 'unit',
                                 p1 || jsonb_build_array(jsonb_build_object('from', '2025-07-01', 'price', 2255), jsonb_build_object('from', '2025-03-01', 'price', 2300)), null, null))->>'reason' = 'bad_from'
                          and (public.admin_inv_backfill_save_tx(v_s01, v_name, 'item', '桶', null, null, 'unit',
                                 jsonb_build_array(jsonb_build_object('from', null, 'price', 0)), null, null))->>'reason' = 'bad_price'
                          and not exists (select 1 from inv_backfill_items where store_id = v_s01 and name = v_name and confirmed)
                         then '✅' else '🔴' end || ' ⑤ 第一個單價帶日期、調價沒日期、日期沒有越來越晚、單價 0，都擋下；被擋的沒有存進去' || E'\n';

  -- 存得進去、讀得回來
  r := public.admin_inv_backfill_save_tx(v_s01, v_name, 'item', ' 桶 ', '箱', 4, 'buy',
         p1 || jsonb_build_array(jsonb_build_object('from', '2025-07-01', 'price', 2255)), '  測試經銷商  ', '2025/07 漲價');
  select to_jsonb(b) into x from inv_backfill_items b where b.store_id = v_s01 and b.name = v_name;
  v_msg := v_msg || case when (r->>'ok')::boolean and x->>'mode' = 'item' and x->>'unit' = '桶' and x->>'buy_unit' = '箱' and (x->>'buy_ratio')::numeric = 4
                          and x->>'price_per' = 'buy' and jsonb_array_length(x->'prices') = 2 and (x->'prices'->1->>'price')::numeric = 2255
                          and x->>'supplier' = '測試經銷商' and (x->>'confirmed')::boolean
                         then '✅' else '🔴 ' || coalesce(x::text, r::text) end || ' ⑥ 存進去：單位去空白、兩段單價、供應商、標成已確認' || E'\n';
  r := public.admin_inv_backfill_tx(v_s01);
  select e into x from jsonb_array_elements(r->'items') e where e->>'name' = v_name;
  v_msg := v_msg || case when (x->>'confirmed')::boolean and x->>'supplier' = '測試經銷商'
                          and exists (select 1 from jsonb_array_elements_text(r->'suppliers') s where s = '測試經銷商')
                         then '✅' else '🔴 ' || coalesce(x::text, '沒有那一樣') end || ' ⑦ 讀回來是已確認，供應商出現在可以選的名單裡' || E'\n';
  -- 改成只記費用 ⇒ 單位與單價清掉
  r := public.admin_inv_backfill_save_tx(v_s01, v_name, 'expense', '桶', '箱', 4, 'buy', p1, null, null);
  select to_jsonb(b) into x from inv_backfill_items b where b.store_id = v_s01 and b.name = v_name;
  v_msg := v_msg || case when (r->>'ok')::boolean and x->>'mode' = 'expense' and x->>'unit' is null and x->>'buy_unit' is null and x->>'buy_ratio' is null
                          and jsonb_array_length(x->'prices') = 0 and x->>'price_per' = 'unit'
                          and (select count(*) from inv_backfill_items where store_id = v_s01 and name = v_name) = 1
                         then '✅' else '🔴 ' || coalesce(x::text, r::text) end || ' ⑧ 改成只記費用 ⇒ 單位、單價清掉，還是同一列' || E'\n';

  -- 店長不能碰（這是補歷史帳）
  perform set_config('request.jwt.claims', v_mgr, true);
  v_msg := v_msg || case when (public.admin_inv_backfill_tx(v_s01))->>'reason' = 'forbidden'
                          and (public.admin_inv_backfill_save_tx(v_s01, v_name, 'expense', null, null, null, 'unit', null, null, null))->>'reason' = 'forbidden'
                          and ((public.admin_inv_purchase_history_tx(v_s01, v_today - 30, v_today))->>'ok')::boolean
                         then '✅' else '🔴' end || ' ⑨ 店長讀不到也存不了這一頁（歷史進貨分析照舊看得到）' || E'\n';

  raise exception 'migi_rollback';
exception when others then
  perform set_config('migi.t', case when sqlerrm = 'migi_rollback' then v_msg else '🔴 中途出錯：' || sqlerrm || E'\n' || v_msg end, true);
end $$;
select coalesce(nullif(current_setting('migi.t', true), ''), '🔴 沒有訊息') as "驗歷史進貨還原品項對照";
