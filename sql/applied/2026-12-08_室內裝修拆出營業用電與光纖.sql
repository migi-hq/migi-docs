-- ════════════════════════════════════════════════════════════════
-- 2026-12-08 自由店：室內裝修工程拆出「營業用電工程」「網路光纖佈線」兩張財產卡
--
-- 使用者：「營業用電申請費跟室內裝修工程不太一樣，室內裝修工程是請設計公司整體規劃」
--         「網路光纖是弱電公司，營業用電是水電公司」「營業用電不只規費，包含水電的施工費」
-- ⇒ 三個不同廠商的三項工程，各開一張財產卡（同 SAP／NetSuite：一項改良一張卡，叫修找得到廠商）。
--    性質都是租賃權益改良、5 年、直線法殘值 0（跟室內裝修工程一致）。
--
--   S01-TI-001 室內裝修工程（設計公司）  2,576,600 → 2,548,000，開始提列 2024/08 不變
--   S01-TI-002 網路光纖佈線（弱電公司）       3,600，2024/06/24 付款、2024/08/12 開幕啟用
--   S01-TI-003 營業用電工程（水電公司）      25,000，2024/11/19，從 2024/11 開始提列
--     ⚠ 這一筆原本跟著裝修從 2024/08 開始提，多提了 3 個月；拆開之後折舊從對的月份開始
--
-- 編號照 admin_fin_asset_save_tx 的規則：門市代號－TI－流水號（含已刪除的取最大 +1；目前只有 S01-TI-001）
-- 付款兩筆：6b6113a0…（光纖 3,600）、1c77fea3…（用電 25,000），用 id 認，不用備註猜
-- 營業用電那筆付款的名稱同步改成「營業用電工程（含申請規費）」（使用者：不只規費，包含施工費）
-- 重跑安全：已經拆過（兩筆付款都不在 S01-TI-001 底下）就什麼都不做
-- ════════════════════════════════════════════════════════════════

do $$
declare
  v_org   uuid := '11111111-1111-1111-1111-111111111111';
  v_store uuid := '22222222-2222-2222-2222-222222222222';
  v_ti1   uuid;
  v_fiber uuid := '6b6113a0-982b-4d1b-8b47-5eb71dbff108';
  v_power uuid := '1c77fea3-6d7c-4857-92ce-9a07442cf9b8';
  v_next  int;
  v_id2   uuid;
  v_id3   uuid;
begin
  select id into v_ti1 from fin_assets where org_id = v_org and code = 'S01-TI-001' and deleted_at is null;
  if v_ti1 is null then
    perform set_config('migi.split', '🔴 找不到 S01-TI-001', true);
    return;
  end if;
  if not exists (select 1 from fin_entries where id in (v_fiber, v_power) and asset_id = v_ti1) then
    perform set_config('migi.split', '⚪ 已經拆過了，這次沒有動任何東西', true);
    return;
  end if;

  select coalesce(max(substring(code from '-(\d+)$')::int), 0) + 1 into v_next
    from fin_assets where org_id = v_org and code like 'S01-TI-%';

  -- ① 網路光纖佈線（弱電公司）
  insert into fin_assets (org_id, store_id, code, name, spec, qty, unit, account, treatment, acquired_on, in_service_on,
                          useful_years, place_store_id)
  values (v_org, v_store, 'S01-TI-' || lpad(v_next::text, 3, '0'), '網路光纖佈線', '3 樓至 9 樓；弱電公司施工', 1, '式',
          '租賃權益改良', 'depreciate', '2024-06-24', '2024-08-12', 5, v_store)
  returning id into v_id2;

  -- ② 營業用電工程（水電公司）
  insert into fin_assets (org_id, store_id, code, name, spec, qty, unit, account, treatment, acquired_on, in_service_on,
                          useful_years, place_store_id)
  values (v_org, v_store, 'S01-TI-' || lpad((v_next + 1)::text, 3, '0'), '營業用電工程', '水電公司施工，含台電申請規費', 1, '式',
          '租賃權益改良', 'depreciate', '2024-11-19', '2024-11-19', 5, v_store)
  returning id into v_id3;

  -- ③ 付款改掛到新的財產卡；用電那筆改名
  update fin_entries set asset_id = v_id2, updated_at = now() where id = v_fiber;
  update fin_entries set asset_id = v_id3, note = '營業用電工程（含申請規費）', updated_at = now() where id = v_power;

  -- ④ 室內裝修工程的說明拿掉已經拆出去的兩項
  update fin_assets set spec = '商業空間設計（分 5 期付款），設計公司整體規劃施工', updated_at = now() where id = v_ti1;

  perform set_config('migi.split', '✅ 拆好了', true);
end $$;

-- 驗證（單一 SELECT）：三張卡的成本、開始提列月份、付款筆數；用電那筆的名稱
select coalesce(current_setting('migi.split', true), '🔴 沒有訊息') as 結果,
  (select string_agg(a.code || ' ' || a.name || '　成本 ' || coalesce(s.cost, 0) || '　開始 ' || to_char(a.in_service_on, 'YYYY-MM')
                     || '　付款 ' || coalesce(s.n, 0) || ' 筆', E'\n' order by a.code)
     from fin_assets a
     left join lateral (select sum(e.amount) cost, count(*) n from fin_entries e where e.asset_id = a.id and e.deleted_at is null) s on true
    where a.org_id = '11111111-1111-1111-1111-111111111111' and a.code like 'S01-TI-%' and a.deleted_at is null) as 三張卡,
  case when (select sum(e.amount) from fin_entries e join fin_assets a on a.id = e.asset_id
              where a.code = 'S01-TI-001' and e.deleted_at is null) = 2548000
       then '✅ 室內裝修工程 2,548,000' else '🔴 室內裝修工程金額不對' end as 裝修金額,
  (select note from fin_entries where id = '1c77fea3-6d7c-4857-92ce-9a07442cf9b8') as 用電那筆付款;
