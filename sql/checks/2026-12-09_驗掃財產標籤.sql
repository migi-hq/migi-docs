/* ============================================================
   驗掃財產標籤（2026-12-09）—— 行為測試，交易內造一位假店員，最後故意回滾（一筆都不留）
   對應 sql/applied/2026-12-09_掃財產標籤_店員看與回報.sql

   🔴 要在 Supabase SQL Editor 跑（唯讀 MCP 不能切換身分）
   線上只有老闆與總部兩個店員 ⇒「一般店員只看自己門市」只能這樣驗
   ① 自由店的一般店員掃自由店的財產 ⇒ 看得到，而且回傳裡沒有任何金額欄位
   ② 前鎮店的一般店員掃同一項 ⇒ other_store（正對照：①② 同一項財產，只換門市）
   ③ 回報：空白擋下、照片路徑不存在擋下、正常一句話寫得進去
   ④ 檔案權限：自由店店員能傳回報照片、不能傳一般檔；前鎮店店員連回報照片都不行
   ⑤ 不是店員（只是會員）⇒ not_staff
   ============================================================ */
do $$
declare
  v_org   uuid := '11111111-1111-1111-1111-111111111111';
  v_s01   uuid := '22222222-2222-2222-2222-222222222222';
  v_s02   uuid := '931cd0ee-b6bd-4fc5-9f25-16d618d6994a';
  v_asset fin_assets%rowtype;
  v_mem   uuid;
  v_st    uuid;
  v_line  text := 'Utestscan' || replace(gen_random_uuid()::text, '-', '');
  r       jsonb;
  v_msg   text := '';
  ok      boolean;
begin
  select * into v_asset from fin_assets where org_id = v_org and code = 'S01-EQ-002';
  if not found then
    perform set_config('migi.t', '⚪ 找不到 S01-EQ-002，這份測不了', true);
    return;
  end if;

  insert into members (org_id, display_name, line_user_id, is_test) values (v_org, '掃碼測試店員', v_line, true) returning id into v_mem;
  insert into staff (org_id, name, role, store_id, member_id) values (v_org, '掃碼測試店員', 'floor', v_s01, v_mem) returning id into v_st;

  perform set_config('request.jwt.claims',
    json_build_object('sub', gen_random_uuid(), 'role', 'authenticated', 'app_metadata', json_build_object('line_user_id', v_line))::text, true);
  set local role authenticated;

  -- ① 自由店店員看自由店的財產
  r := public.staff_scan_asset_tx(v_asset.code);
  v_msg := v_msg || case when (r->>'ok')::boolean and not (r::text ~ '"(cost|amount|book|accum|monthly|invoice_no|pays)"')
                          and (r->>'can_admin')::boolean = false
                         then '✅' else '🔴' end || ' ① 自由店店員看得到、沒有金額、沒有後台連結：' || left(coalesce(r->>'reason', 'ok'), 20) || E'\n';

  -- ④ 檔案權限（自由店店員）
  ok := public._asset_file_ok(v_org || '/' || v_asset.id || '/report/test.webp', true)
        and not public._asset_file_ok(v_org || '/' || v_asset.id || '/test.pdf', true)
        and not public._asset_file_ok(v_org || '/' || v_asset.id || '/test.pdf', false);
  v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ④a 自由店店員：能傳回報照片，不能傳也不能看一般檔' || E'\n';

  -- ③ 回報
  r := public.staff_report_asset_tx(v_asset.id, '   ', '{}');
  v_msg := v_msg || case when r->>'reason' = 'no_content' then '✅' else '🔴' end || ' ③a 空白擋下：' || coalesce(r->>'reason', 'ok') || E'\n';
  r := public.staff_report_asset_tx(v_asset.id, '桌燈閃', array[v_org || '/' || v_asset.id || '/report/沒有這張.webp']);
  v_msg := v_msg || case when r->>'reason' = 'bad_photo' then '✅' else '🔴' end || ' ③b 照片沒傳上去擋下：' || coalesce(r->>'reason', 'ok') || E'\n';
  r := public.staff_report_asset_tx(v_asset.id, 'A3 洗牌機會卡牌', '{}');
  v_msg := v_msg || case when (r->>'ok')::boolean then '✅' else '🔴' end || ' ③c 一句話寫得進去：' || coalesce(r->>'reason', 'ok') || E'\n';
  r := public.staff_scan_asset_tx(v_asset.code);
  v_msg := v_msg || case when jsonb_array_length(r->'open_reports') >= 1 then '✅' else '🔴' end
                 || ' ③d 掃碼頁看得到待處理回報（' || jsonb_array_length(r->'open_reports') || ' 筆）' || E'\n';

  -- ② 同一個人換到前鎮店（正對照：同一項財產）
  reset role;
  update staff set store_id = v_s02 where id = v_st;
  set local role authenticated;
  r := public.staff_scan_asset_tx(v_asset.code);
  v_msg := v_msg || case when r->>'reason' = 'other_store' and r->'asset' is null then '✅' else '🔴' end
                 || ' ② 前鎮店店員看不到、也沒拿到內容：' || coalesce(r->>'reason', 'ok') || E'\n';
  ok := not public._asset_file_ok(v_org || '/' || v_asset.id || '/report/test.webp', true);
  v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ④b 前鎮店店員連回報照片都不能傳' || E'\n';
  r := public.staff_report_asset_tx(v_asset.id, '偷偷回報', '{}');
  v_msg := v_msg || case when r->>'reason' = 'forbidden' then '✅' else '🔴' end || ' ④c 前鎮店店員回報被擋：' || coalesce(r->>'reason', 'ok') || E'\n';

  -- ⑤ 不是店員
  reset role;
  update staff set deleted_at = now() where id = v_st;
  set local role authenticated;
  r := public.staff_scan_asset_tx(v_asset.code);
  v_msg := v_msg || case when r->>'reason' = 'not_staff' then '✅' else '🔴' end || ' ⑤ 只是會員：' || coalesce(r->>'reason', 'ok');

  reset role;
  raise exception 'migi_rollback';   -- 故意回滾：上面造的會員、店員、回報一筆都不留
exception when others then
  perform set_config('migi.t', case when sqlerrm = 'migi_rollback' then v_msg else '🔴 中途出錯：' || sqlerrm || E'\n' || v_msg end, true);
end $$;
select coalesce(nullif(current_setting('migi.t', true), ''), '🔴 沒有訊息') as "驗掃財產標籤";
