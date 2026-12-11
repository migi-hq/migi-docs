-- ============================================================
-- 2026-12-11 行為測試：店長沒掛採購單的進貨上限、從採購單收貨超過預估要老闆核准、三個門檻
-- 在 Dashboard 跑（要切身分）；整段最後 raise migi_rollback，一筆都不留
-- 先跑 sql/pending/2026-12-11_店長進貨上限與超收核准.sql
-- 每一道擋牆都配一格「該通的有通」：剛好等於上限可以、超過預估但沒過門檻可以、容許範圍內可以、總部不受限
-- ============================================================
do $$
declare
  v_org   uuid := (select id from orgs order by created_at limit 1);
  v_s01   uuid := '22222222-2222-2222-2222-222222222222';
  v_today date := (now() at time zone 'Asia/Taipei')::date;
  v_mem   uuid;
  v_mem2  uuid;
  v_line  text := 'Utestlim' || replace(gen_random_uuid()::text, '-', '');
  v_line2 text := 'Utestlimmgr' || replace(gen_random_uuid()::text, '-', '');
  v_hq    text;
  v_mgr   text;
  v_item  uuid;
  v_sup   uuid;
  v_exp   text := 'cogs_food';
  r       jsonb;
  v_msg   text := '';
  v_n     int;
  v_big   uuid;   -- 大單：90 包、估 9,000
  v_bigl  uuid;
  v_po2   uuid;   -- 小單：10 包、預估 1,000
  v_po2l  uuid;
  v_po3   uuid;   -- 小單：10 包、預估 1,000（拿來收 8,500）
  v_po3l  uuid;
  v_po4   uuid;   -- 小單：拿來試「調高但沒過門檻」
  v_rc    uuid;
begin
  insert into members (org_id, display_name, line_user_id, is_test) values (v_org, '上限測試總部', v_line, true) returning id into v_mem;
  insert into staff (org_id, name, role, store_id, member_id) values (v_org, '上限測試總部', 'hq', null, v_mem);
  insert into members (org_id, display_name, line_user_id, is_test) values (v_org, '上限測試主管', v_line2, true) returning id into v_mem2;   -- 暱稱不可以含「店長」
  insert into staff (org_id, name, role, store_id, member_id) values (v_org, '上限測試店長', 'manager', v_s01, v_mem2);
  v_hq  := json_build_object('sub', gen_random_uuid(), 'role', 'authenticated', 'app_metadata', json_build_object('line_user_id', v_line))::text;
  v_mgr := json_build_object('sub', gen_random_uuid(), 'role', 'authenticated', 'app_metadata', json_build_object('line_user_id', v_line2))::text;

  -- ══ 總部：把門檻設成已知的值、建品項與供應商、進一批貨（平均成本 100）══════════════
  perform set_config('request.jwt.claims', v_hq, true);
  r := public.admin_inv_set_po_limit_tx(8000, 1500, 10);
  v_msg := v_msg || case when (r->>'ok')::boolean and (r->>'limit')::int = 8000 and (r->>'direct_limit')::int = 1500 and (r->>'po_tolerance')::int = 10
                         then '✅' else '🔴 ' || r::text end || ' ⓐ 總部設三個門檻 8,000／1,500／10%' || E'\n';
  r := public.admin_inv_item_save_tx(null, '測試上限水餃包', 'food', '包', '箱', 24, 'cogs_food', null, null, null, true);
  v_item := (r->>'id')::uuid;
  r := public.admin_inv_supplier_save_tx(null, '測試上限冷凍行', null, null, null, true);
  v_sup := (r->>'id')::uuid;
  r := public.admin_inv_receipt_post_tx(v_s01, v_sup, v_today, null, null,
         jsonb_build_array(jsonb_build_object('kind', 'item', 'item_id', v_item, 'buy_qty', 1, 'amount', 2400)));
  v_msg := v_msg || case when (r->>'ok')::boolean then '✅' else '🔴 ' || r::text end || ' ⓑ 總部沒掛採購單 2,400 照樣入庫（不受上限）' || E'\n';

  -- ══ 店長：沒掛採購單的進貨單 ══════════════════════════════════════════
  perform set_config('request.jwt.claims', v_mgr, true);
  r := public.admin_inv_receipt_post_tx(v_s01, null, v_today, null, null,
         jsonb_build_array(jsonb_build_object('kind', 'expense', 'category_code', v_exp, 'amount', 1500, 'note', '雞蛋與青菜')));
  v_msg := v_msg || case when (r->>'ok')::boolean then '✅' else '🔴 ' || r::text end || ' ⓒ 店長沒掛採購單、剛好 1,500 可以' || E'\n';
  select count(*) into v_n from inv_receipts where store_id = v_s01;
  r := public.admin_inv_receipt_post_tx(v_s01, null, v_today, null, null,
         jsonb_build_array(jsonb_build_object('kind', 'expense', 'category_code', v_exp, 'amount', 1501, 'note', '雞蛋與青菜')));
  v_msg := v_msg || case when r->>'reason' = 'need_po' and (r->>'limit')::int = 1500
                          and (select count(*) from inv_receipts where store_id = v_s01) = v_n
                         then '✅' else '🔴 ' || r::text end || ' ⓓ 店長沒掛採購單 1,501 擋下，沒留下進貨單' || E'\n';

  -- ══ 店長：開採購單（估 9,000 ⇒ 等核准；預估 1,000 ⇒ 直接叫貨），預估有存下來 ══════════
  r := public.admin_inv_po_save_tx(v_s01, v_sup, v_today, null, null,
         jsonb_build_array(jsonb_build_object('kind', 'item', 'item_id', v_item, 'qty', 90)));
  v_big := (r->>'id')::uuid;
  select id into v_bigl from inv_po_lines where po_id = v_big;
  v_msg := v_msg || case when r->>'status' = 'pending' and (select est_total from inv_pos where id = v_big) = 9000
                         then '✅' else '🔴 ' || r::text end || ' ⓔ 店長大單（沒填金額、估 9,000 ＞ 8,000）等核准，預估存 9,000' || E'\n';
  r := public.admin_inv_po_save_tx(v_s01, v_sup, v_today, null, null,
         jsonb_build_array(jsonb_build_object('kind', 'item', 'item_id', v_item, 'qty', 10, 'amount', 1000)));
  v_po2 := (r->>'id')::uuid;
  select id into v_po2l from inv_po_lines where po_id = v_po2;
  r := public.admin_inv_po_save_tx(v_s01, v_sup, v_today, null, null,
         jsonb_build_array(jsonb_build_object('kind', 'item', 'item_id', v_item, 'qty', 10, 'amount', 1000)));
  v_po3 := (r->>'id')::uuid;
  select id into v_po3l from inv_po_lines where po_id = v_po3;
  v_msg := v_msg || case when r->>'status' = 'sent' and (select est_total from inv_pos where id = v_po3) = 1000
                         then '✅' else '🔴 ' || r::text end || ' ⓕ 店長小單（預估 1,000）直接叫貨' || E'\n';

  -- 小單收貨 3,000：比預估多很多，但沒過核准門檻 ⇒ 可以
  r := public.admin_inv_receipt_post_tx(v_s01, v_sup, v_today, null, null,
         jsonb_build_array(jsonb_build_object('kind', 'item', 'item_id', v_item, 'qty', 10, 'amount', 3000, 'po_line_id', v_po2l)), v_po2);
  v_msg := v_msg || case when (r->>'ok')::boolean then '✅' else '🔴 ' || r::text end || ' ⓖ 預估 1,000 收 3,000：沒過核准門檻，可以' || E'\n';
  -- 小單收貨 8,500：過了核准門檻、又比預估多 ⇒ 擋
  select count(*) into v_n from inv_receipts where store_id = v_s01;
  r := public.admin_inv_receipt_post_tx(v_s01, v_sup, v_today, null, null,
         jsonb_build_array(jsonb_build_object('kind', 'item', 'item_id', v_item, 'qty', 10, 'amount', 8500, 'po_line_id', v_po3l)), v_po3);
  v_msg := v_msg || case when r->>'reason' = 'over_po' and (r->>'got')::int = 8500 and (r->>'est')::int = 1000
                          and (select count(*) from inv_receipts where store_id = v_s01) = v_n
                          and (select received_qty from inv_po_lines where id = v_po3l) = 0
                         then '✅' else '🔴 ' || r::text end || ' ⓗ 預估 1,000 收 8,500：擋下，什麼都沒寫' || E'\n';

  -- ══ 總部：核准大單；總部自己收那張 8,500 不受限 ══════════════════════════════
  perform set_config('request.jwt.claims', v_hq, true);
  r := public.admin_inv_po_approve_tx(v_big);
  v_msg := v_msg || case when (r->>'ok')::boolean and (select status from inv_pos where id = v_big) = 'sent' then '✅' else '🔴 ' || r::text end
           || ' ⓘ 總部核准大單 ⇒ 已叫貨' || E'\n';
  r := public.admin_inv_receipt_post_tx(v_s01, v_sup, v_today, null, null,
         jsonb_build_array(jsonb_build_object('kind', 'item', 'item_id', v_item, 'qty', 10, 'amount', 8500, 'po_line_id', v_po3l)), v_po3);
  v_msg := v_msg || case when (r->>'ok')::boolean then '✅' else '🔴 ' || r::text end || ' ⓙ 同一張 8,500 換總部收：可以' || E'\n';

  -- ══ 店長：大單分批收 ════════════════════════════════════════════════
  perform set_config('request.jwt.claims', v_mgr, true);
  r := public.admin_inv_receipt_post_tx(v_s01, v_sup, v_today, null, null,
         jsonb_build_array(jsonb_build_object('kind', 'item', 'item_id', v_item, 'qty', 45, 'amount', 4800, 'po_line_id', v_bigl)), v_big);
  v_msg := v_msg || case when (r->>'ok')::boolean and (select status from inv_pos where id = v_big) = 'partial' then '✅' else '🔴 ' || r::text end
           || ' ⓚ 第一批 4,800 ⇒ 部分到貨' || E'\n';
  -- 第二批 5,000 ⇒ 累計 9,800，預估 9,000 的 110% 是 9,900 ⇒ 容許範圍內
  r := public.admin_inv_receipt_post_tx(v_s01, v_sup, v_today, null, null,
         jsonb_build_array(jsonb_build_object('kind', 'item', 'item_id', v_item, 'qty', 45, 'amount', 5000, 'po_line_id', v_bigl)), v_big);
  v_rc := (r->>'id')::uuid;
  v_msg := v_msg || case when (r->>'ok')::boolean and (select status from inv_pos where id = v_big) = 'received' then '✅' else '🔴 ' || r::text end
           || ' ⓛ 第二批 5,000（累計 9,800 ≤ 9,900）：容許範圍內，可以' || E'\n';
  r := public.admin_inv_receipt_void_tx(v_rc, '金額打錯');
  -- 改成 5,200 ⇒ 累計 10,000 ＞ 9,900 ⇒ 擋
  r := public.admin_inv_receipt_post_tx(v_s01, v_sup, v_today, null, null,
         jsonb_build_array(jsonb_build_object('kind', 'item', 'item_id', v_item, 'qty', 45, 'amount', 5200, 'po_line_id', v_bigl)), v_big);
  v_msg := v_msg || case when r->>'reason' = 'over_po' and (r->>'got')::int = 10000 and (r->>'est')::int = 9000
                          and (select received_qty from inv_po_lines where id = v_bigl) = 45
                         then '✅' else '🔴 ' || r::text end || ' ⓜ 第二批 5,200（累計 10,000 ＞ 9,900）：擋下；作廢的那張不算進累計' || E'\n';

  -- ══ 店長：送老闆核准 ═══════════════════════════════════════════════
  r := public.admin_inv_po_raise_tx(v_big, 10000, '  ');
  v_msg := v_msg || case when r->>'reason' = 'need_reason' then '✅' else '🔴 ' || r::text end || ' ⓝ 送核准沒寫原因擋下' || E'\n';
  r := public.admin_inv_po_raise_tx(v_big, 9000, '廠商漲價');
  v_msg := v_msg || case when r->>'reason' = 'no_need' then '✅' else '🔴 ' || r::text end || ' ⓞ 金額沒有比原本的預估高擋下' || E'\n';
  r := public.admin_inv_po_raise_tx(v_big, 10000, '廠商漲價');
  v_msg := v_msg || case when r->>'status' = 'pending' and (select est_total from inv_pos where id = v_big) = 10000
                          and (select approved_at from inv_pos where id = v_big) is null
                          and (select raise_note from inv_pos where id = v_big) = '廠商漲價'
                         then '✅' else '🔴 ' || r::text end || ' ⓟ 送核准 ⇒ 等老闆核准、預估改 10,000、原本的核准清掉' || E'\n';
  r := public.admin_inv_receipt_post_tx(v_s01, v_sup, v_today, null, null,
         jsonb_build_array(jsonb_build_object('kind', 'item', 'item_id', v_item, 'qty', 45, 'amount', 5200, 'po_line_id', v_bigl)), v_big);
  v_msg := v_msg || case when r->>'reason' = 'po_pending' then '✅' else '🔴 ' || r::text end || ' ⓠ 等核准的這段時間不能收貨' || E'\n';
  r := public.admin_inv_po_approve_tx(v_big);
  v_msg := v_msg || case when r->>'reason' = 'forbidden' then '✅' else '🔴 ' || r::text end || ' ⓡ 店長不能自己核准' || E'\n';
  r := public.admin_inv_po_tx(v_big);
  v_msg := v_msg || case when (r->'po'->>'est_total')::int = 10000 and r->'po'->>'raise_note' = '廠商漲價' and r->'po'->>'raised_by' = '上限測試店長'
                         then '✅' else '🔴 ' || left(r::text, 120) end || ' ⓢ 採購單明細看得到申請的金額、原因、是誰' || E'\n';

  -- 總部核准 ⇒ 收過一部分的回到「部分到貨」（不是「已叫貨」）
  perform set_config('request.jwt.claims', v_hq, true);
  r := public.admin_inv_po_approve_tx(v_big);
  v_msg := v_msg || case when (r->>'ok')::boolean and (select status from inv_pos where id = v_big) = 'partial' then '✅' else '🔴 ' || r::text end
           || ' ⓣ 總部核准 ⇒ 回到部分到貨' || E'\n';
  perform set_config('request.jwt.claims', v_mgr, true);
  r := public.admin_inv_receipt_post_tx(v_s01, v_sup, v_today, null, null,
         jsonb_build_array(jsonb_build_object('kind', 'item', 'item_id', v_item, 'qty', 45, 'amount', 5200, 'po_line_id', v_bigl)), v_big);
  v_msg := v_msg || case when (r->>'ok')::boolean and (select status from inv_pos where id = v_big) = 'received' then '✅' else '🔴 ' || r::text end
           || ' ⓤ 核准後店長收 5,200 ⇒ 已到齊' || E'\n';

  -- 調高但沒過核准門檻 ⇒ 直接改，不用等核准
  r := public.admin_inv_po_save_tx(v_s01, v_sup, v_today, null, null,
         jsonb_build_array(jsonb_build_object('kind', 'item', 'item_id', v_item, 'qty', 10, 'amount', 1000)));
  v_po4 := (r->>'id')::uuid;
  r := public.admin_inv_po_raise_tx(v_po4, 2000, '多叫一箱');
  v_msg := v_msg || case when r->>'status' = 'sent' and (select est_total from inv_pos where id = v_po4) = 2000 then '✅' else '🔴 ' || r::text end
           || ' ⓥ 調高到 2,000（沒過門檻）⇒ 直接改、不用核准' || E'\n';

  -- ══ 門檻設定 ══════════════════════════════════════════════════════
  r := public.admin_inv_set_po_limit_tx(1, 1, 1);
  v_msg := v_msg || case when r->>'reason' = 'forbidden' then '✅' else '🔴 ' || r::text end || ' ⓦ 店長不能改門檻' || E'\n';
  perform set_config('request.jwt.claims', v_hq, true);
  r := public.admin_inv_set_po_limit_tx(9000, 2000, 101);
  v_msg := v_msg || case when r->>'reason' = 'bad_tolerance' and (select inv_po_approval_limit from orgs where id = v_org) = 8000
                         then '✅' else '🔴 ' || r::text end || ' ⓧ 比例 101 擋下，另外兩個也沒被改' || E'\n';
  r := public.admin_inv_set_po_limit_tx(9000);
  v_msg := v_msg || case when (r->>'limit')::int = 9000 and (r->>'direct_limit')::int = 1500 and (r->>'po_tolerance')::int = 10
                         then '✅' else '🔴 ' || r::text end || ' ⓨ 只給核准門檻（舊版前端的叫法）⇒ 另外兩個不變' || E'\n';
  r := public.admin_inv_overview_tx(v_s01);
  v_msg := v_msg || case when (r->>'po_limit')::int = 9000 and (r->>'direct_limit')::int = 1500 and (r->>'po_tolerance')::int = 10
                         then '✅' else '🔴 ' || left(r::text, 120) end || ' ⓩ 總覽回三個門檻' || E'\n';

  raise exception 'migi_rollback';
exception when others then
  perform set_config('migi.t', case when sqlerrm = 'migi_rollback' then v_msg else '🔴 中途出錯：' || sqlerrm || E'\n' || v_msg end, true);
end $$;
select coalesce(nullif(current_setting('migi.t', true), ''), '🔴 沒有訊息') as "驗店長進貨上限與超收核准";
