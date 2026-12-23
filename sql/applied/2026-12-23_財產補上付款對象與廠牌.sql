-- 自由店財產補上「跟誰買的」與廠牌型號（2026-12-23 使用者逐項回答；答案在 docs/07-營運商業/財產跟誰買的_已確認的答案.md）
--   ① 付款對象名單新增 7 家（類型先放「其他」，之後可以在「付款對象」改）
--   ② 開店投資 52 筆付款填上付款對象；財產卡的供應商會自己帶出來
--   ③ 6 張財產卡填廠牌型號；公務手機備註「二手機」；營業用電工程改成水電師傅個人施工
--   還空著的 3 筆：滅火器（沒回答）、營業用電（個人，不填）、店面押金（等合約那件事）
-- 金額、日期、折舊都不動。對不上就整份中止；重跑也會中止。
do $$
declare
  v_org uuid := (select org_id from fin_assets where code = 'S01-EQ-001' and deleted_at is null);
  v_n int; v_s0 bigint; v_s1 bigint;
begin
  select sum(amount) into v_s0 from fin_entries where deleted_at is null and kind = 'capex';

  -- ① 新增付款對象
  insert into inv_suppliers (org_id, name, payee_kind)
  select v_org, x.name, 'other' from (values ('言午設計'), ('莉豐電器工程行'), ('蔘天地餐飲設備'), ('新世膜'), ('南台灣'), ('DADO'), ('丁國益')) x(name)
   where not exists (select 1 from inv_suppliers s where s.org_id = v_org and lower(btrim(s.name)) = lower(x.name));
  get diagnostics v_n = row_count;
  if v_n <> 7 then raise exception '新增了 % 家（應該是 7），整份不做', v_n; end if;

  -- ② 付款對象
  with t_pay(code, note, sup) as (values
    ('S01-TI-001', '室內裝修設計工程款', '言午設計'),
    ('S01-LV-034', '吸菸區窗簾', '言午設計'),
    ('S01-EQ-001', '空調設備', '莉豐電器工程行'),
    ('S01-LV-001', '淨水器、安裝費', '新世膜'),
    ('S01-LV-002', '製冰機', '蔘天地餐飲設備'),
    ('S01-LV-002', '製冰機安裝費', '丁國益'),
    ('S01-LV-007', '商用冷凍櫃', '蔘天地餐飲設備'),
    ('S01-LV-013', '飲料封膜機', '南台灣'),
    ('S01-LV-014', '公務手機', 'DADO'),
    ('S01-EQ-002', '自動麻將桌 14 組', 'MAYU 總部'),
    ('S01-FF-001', '麻將椅 57 張', 'MAYU 總部'),
    ('S01-FF-001', '麻將椅國內運費', 'MAYU 總部'),
    ('S01-FF-002', '麻將椅 3 張', 'MAYU 總部'),
    ('S01-FF-002', '麻將椅國內運費', 'MAYU 總部'),
    ('S01-LV-035', '麻將椅 3 張', 'MAYU 總部'),
    ('S01-LV-008', '圓形邊桌 28 張', 'MAYU 總部'),
    ('S01-LV-009', '麻將桌邊條燈 15 組', 'MAYU 總部'),
    ('S01-LV-010', 'POS 收銀系統', 'MAYU 總部'),
    ('S01-LV-011', '會員卡消費機', 'MAYU 總部'),
    ('S01-LV-030', '會員卡讀卡機', 'MAYU 總部'),
    ('S01-LV-027', '會員卡讀卡機', 'MAYU 總部'),
    ('S01-LV-015', '商用擴大機 120W', 'MAYU 總部'),
    ('S01-LV-019', '擴香機 2 組', 'MAYU 總部'),
    ('S01-LV-023', '錢箱、出票箱', 'MAYU 總部'),
    ('S01-TI-002', '網路光纖佈線', 'MAYU 總部'),
    ('S01-LV-003', '數位看板、播放軟體', 'MAYU 總部'),
    ('S01-LV-003', '數位看板運費', 'MAYU 總部'),
    ('S01-LV-004', '電腦主機、周邊配件', 'MAYU 總部'),
    ('S01-LV-006', '網路監視攝影機 10 組', 'MAYU 總部'),
    ('S01-LV-006', '監視器記憶卡 10 張', 'MAYU 總部'),
    ('S01-LV-006', '運費', 'MAYU 總部'),
    ('S01-LV-005', '液晶電視', '好市多'),
    ('S01-LV-018', '氣炸鍋', '好市多'),
    ('S01-LV-028', '氣炸鍋', '好市多'),
    ('S01-LV-029', '氣炸鍋', '好市多'),
    ('S01-LV-012', '垃圾分類回收桶', '蝦皮'),
    ('S01-LV-016', '商用 4200 瓦電磁爐', '蝦皮'),
    ('S01-LV-017', '商用 4200 瓦電磁爐', '蝦皮'),
    ('S01-LV-020', '無線路由器', '蝦皮'),
    ('S01-LV-022', '大型垃圾桶', '蝦皮'),
    ('S01-LV-024', '油炸鍋', '蝦皮'),
    ('S01-LV-025', '折疊床', '蝦皮'),
    ('S01-LV-026', '垃圾桶', '蝦皮'),
    ('S01-LV-021', '電鑽', '振宇五金'),
    ('S01-LV-031', '工業電扇', '振宇五金'),
    ('S01-LV-032', '雨傘架', '振宇五金'))
  update fin_entries e set supplier_id = s.id, updated_at = now()
    from t_pay t
    join fin_assets a on a.org_id = v_org and a.code = t.code and a.deleted_at is null
    join inv_suppliers s on s.org_id = v_org and s.name = t.sup
   where e.asset_id = a.id and e.note = t.note and e.deleted_at is null and e.kind = 'capex' and e.supplier_id is null;
  get diagnostics v_n = row_count;
  if v_n <> 52 then raise exception '付款對到 % 筆（應該是 52），整份不做', v_n; end if;

  -- ③ 廠牌型號
  update fin_assets a set brand_model = x.brand, updated_at = now()
    from (values ('S01-EQ-001', null, '華菱'), ('S01-EQ-002', null, '四方城'), ('S01-LV-009', null, '四方城'),
                 ('S01-LV-002', null, 'LEADER 力頓 LD-300'), ('S01-LV-010', null, '銀豹'), ('S01-LV-014', 'iPhone', 'iPhone 12 Pro')) x(code, was, brand)
   where a.org_id = v_org and a.code = x.code and a.deleted_at is null and a.brand_model is not distinct from x.was;
  get diagnostics v_n = row_count;
  if v_n <> 6 then raise exception '廠牌對到 % 張（應該是 6），整份不做', v_n; end if;
  update fin_assets set note = '二手機', updated_at = now()
   where org_id = v_org and code = 'S01-LV-014' and deleted_at is null and note is null;
  get diagnostics v_n = row_count;
  if v_n <> 1 then raise exception '公務手機備註對不上，整份不做'; end if;
  update fin_assets set spec = '水電師傅施工（個人）', updated_at = now()
   where org_id = v_org and code = 'S01-TI-003' and deleted_at is null and spec = '水電公司施工';
  get diagnostics v_n = row_count;
  if v_n <> 1 then raise exception '營業用電工程對不上，整份不做'; end if;

  select sum(amount) into v_s1 from fin_entries where deleted_at is null and kind = 'capex';
  if v_s0 <> v_s1 then raise exception '開店投資金額變了，整份不做'; end if;
end $$;

-- 驗證（單一 SELECT）
select '① 新增 7 家付款對象' as 檢查, case when count(*) = 7 then '✅ ' else '🔴 ' end || coalesce(string_agg(name, '、' order by name), '') as 結果
  from inv_suppliers where name in ('言午設計', '莉豐電器工程行', '蔘天地餐飲設備', '新世膜', '南台灣', 'DADO', '丁國益') and payee_kind = 'other'
union all
select '② 開店投資填好 52 筆付款對象', case when count(*) = 52 then '✅' else '🔴 ' || count(*) end
  from fin_entries where deleted_at is null and kind = 'capex' and supplier_id is not null
union all
select '③ 財產卡帶得出供應商（製冰機是兩家）', case when public._fin_asset_supplier(id) = '蔘天地餐飲設備、丁國益' then '✅ ' else '🔴 ' end || coalesce(public._fin_asset_supplier(id), '空的')
  from fin_assets where code = 'S01-LV-002' and deleted_at is null
union all
select '④ 廠牌型號填好 11 張', case when count(*) = 11 then '✅ ' else '🔴 ' || count(*) || ' ' end || string_agg(name || ' ' || brand_model, '、' order by code)
  from fin_assets where deleted_at is null and brand_model is not null
union all
select '⑤ 還沒有付款對象的 3 筆（滅火器、營業用電、押金）', case when count(*) = 3 then '✅ ' else '🔴 ' || count(*) || ' ' end || string_agg(note, '、' order by entry_date, note)
  from fin_entries where deleted_at is null and kind = 'capex' and supplier_id is null
union all
select '⑥ 開店投資金額沒變', case when sum(amount) = 3637744 then '✅ $3,637,744' else '🔴 ' || sum(amount) end from fin_entries where deleted_at is null and kind = 'capex';
