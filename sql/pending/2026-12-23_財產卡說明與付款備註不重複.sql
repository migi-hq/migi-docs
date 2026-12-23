-- 財產卡的說明與付款的備註不重複（2026-12-23 使用者：「備註跟財產卡的說明有重複嗎」→「照妳建議」；IH 是 IH 爐不是廠牌）
--   財產卡講「這樣東西」：廠牌搬到「廠牌型號」（iPhone、小米、新世膜、啟點），規格留在「規格／說明」（IH 爐、含記憶卡 10 張…）
--   付款備註講「這筆錢」：原單多少、怎麼拆、含運費、扣補助；財產卡說明裡重複的那幾句拿掉（財產卡的付款清單本來就列出每筆的備註）
-- 只改文字，金額、日期、折舊都不動。每一筆都對「改之前的內容」，對不上就整份中止；重跑也會中止。
do $$
declare
  v_org uuid := (select org_id from fin_assets where code = 'S01-EQ-001' and deleted_at is null);
  v_n int; v_s0 bigint; v_s1 bigint;
begin
  select sum(amount) into v_s0 from fin_entries where deleted_at is null and kind = 'capex';

  -- ① 財產卡：廠牌型號、規格／說明
  with x(code, old_spec, new_brand, new_spec) as (values
    ('S01-LV-014', 'iPhone', 'iPhone', null),
    ('S01-LV-016', 'IH', null, 'IH 爐'),
    ('S01-LV-017', 'IH', null, 'IH 爐'),
    ('S01-LV-001', '新世膜，含安裝', '新世膜', '含安裝'),
    ('S01-LV-006', '小米，含記憶卡 10 張；含運費 1,172（該張運費單也含坐墊樣品、會員卡、刷卡機，使用者決定併入金額最大的監視器）', '小米', '含記憶卡 10 張'),
    ('S01-LV-011', '啟點；原與讀卡機同一張單據（2024/06/24 整套 8,835），讀卡機以汰換價 2,261 推估拆出（S01-LV-030）', '啟點', null),
    ('S01-LV-030', '啟點；原與消費機同一張單據（2024/06/24 整套 8,835），成本以汰換價 2,261 推估拆出', '啟點', null),
    ('S01-LV-027', '啟點；汰換故障的原讀卡機（S01-LV-030）', '啟點', '汰換故障的原讀卡機（S01-LV-030）'),
    ('S01-TI-003', '水電公司施工，含台電申請規費', null, '水電公司施工'),
    ('S01-EQ-001', '總價 342,000，政府補助 121,250 已沖減成本', null, null),
    ('S01-LV-023', '含出票箱、運費', null, '含出票箱'),
    ('S01-LV-003', '含軟體；含運費 3,511（該筆運費單據含坐墊，未拆分）', null, '含播放軟體'),
    ('S01-FF-001', '含國內運費 774', null, null),
    ('S01-FF-002', '含國內運費 41', null, null),
    ('S01-LV-002', '含安裝費 5,000', null, null))
  update fin_assets a
     set spec = x.new_spec, brand_model = coalesce(x.new_brand, a.brand_model), updated_at = now()
    from x
   where a.org_id = v_org and a.code = x.code and a.deleted_at is null and a.spec = x.old_spec and a.brand_model is null;
  get diagnostics v_n = row_count;
  if v_n <> 15 then raise exception '財產卡對到 % 張（應該是 15），整份不做', v_n; end if;

  -- ② 付款備註：跟財產卡重複的拿掉，講這筆錢的留著
  with x(code, note, amount, old_memo, new_memo) as (values
    ('S01-LV-014', '公務手機', 8000, 'iPhone', null),
    ('S01-LV-016', '電磁爐', 7885, 'IH', null),
    ('S01-LV-017', '電磁爐', 6900, 'IH', null),
    ('S01-LV-001', '淨水器、安裝費', 39800, '新世膜', null),
    ('S01-LV-006', '網路監視攝影機 10 組', 14833, '小米', null),
    ('S01-LV-027', '會員卡讀卡機', 2261, '啟點', null),
    ('S01-TI-002', '網路光纖佈線', 3600, '3 樓至 9 樓', null),
    ('S01-LV-011', '會員卡消費機', 6574, '啟點；與讀卡機同一張單據 8,835，讀卡機以汰換價 2,261 推估拆出', '與讀卡機同一張單據 8,835，讀卡機以汰換價 2,261 推估拆出'),
    ('S01-LV-030', '會員卡讀卡機', 2261, '啟點；與消費機同一張單據 8,835，以汰換價 2,261 推估拆出', '與消費機同一張單據 8,835，以汰換價 2,261 推估拆出'),
    ('S01-TI-003', '營業用電工程', 25000, '含申請規費', '含台電申請規費'))
  update fin_entries e
     set memo = x.new_memo, updated_at = now()
    from x join fin_assets a on a.org_id = v_org and a.code = x.code and a.deleted_at is null
   where e.asset_id = a.id and e.deleted_at is null and e.kind = 'capex'
     and e.note = x.note and e.amount = x.amount and e.memo = x.old_memo;
  get diagnostics v_n = row_count;
  if v_n <> 10 then raise exception '付款對到 % 筆（應該是 10），整份不做', v_n; end if;

  select sum(amount) into v_s1 from fin_entries where deleted_at is null and kind = 'capex';
  if v_s0 <> v_s1 then raise exception '開店投資金額變了，整份不做'; end if;
end $$;

-- 驗證（單一 SELECT）
select '① 廠牌型號填了 6 張（iPhone、新世膜、小米、啟點 ×3）' as 檢查,
       case when count(*) = 6 then '✅ ' else '🔴 ' end || coalesce(string_agg(code || ' ' || brand_model, '、' order by code), '') as 結果
  from fin_assets where deleted_at is null and brand_model is not null
union all
select '② 兩台電磁爐的規格是 IH 爐', case when count(*) = 2 then '✅' else '🔴 ' || count(*) end
  from fin_assets where deleted_at is null and name = '電磁爐' and spec = 'IH 爐' and brand_model is null
union all
select '③ 財產卡說明不再寫運費、補助、怎麼拆', case when count(*) = 0 then '✅' else '🔴 ' || string_agg(code, '、') end
  from fin_assets where deleted_at is null and spec ~ '運費|補助|拆出|安裝費'
union all
select '④ 開店投資還有備註的剩 13 筆，沒有只寫廠牌的', case when count(*) = 13 and count(*) filter (where memo in ('iPhone', 'IH', '小米', '新世膜', '啟點') or memo like '啟點；%') = 0 then '✅ 13 筆' else '🔴 ' || count(*) || ' 筆' end
  from fin_entries where deleted_at is null and kind = 'capex' and memo is not null
union all
select '⑤ 開店投資金額沒變', case when sum(amount) = 3637744 then '✅ $3,637,744' else '🔴 ' || sum(amount) end
  from fin_entries where deleted_at is null and kind = 'capex';
