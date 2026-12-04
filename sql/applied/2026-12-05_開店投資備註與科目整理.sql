-- ============================================================================
-- 2026-12-05 開店投資：付款備註整理 ＋ 細項跟財產科目對齊（使用者：「開店投資備註也整理」）
--
-- 同每月費用那一份的寫法（2026-12-05_每月費用備註與科目整理.sql）：常用的一般名稱、多樣用「、」、數量「品名 數量單位」、
--   品牌與說明放括號（網路監視攝影機 10 組（小米）、電磁爐（IH））。金額一筆都不動。
-- 換細項 10 筆 —— 付款的細項要跟它所屬財產的資產科目一致（資產清冊以財產為準）：
--   麻將椅、麻將桌邊條燈、大型垃圾桶、錢箱　→ 生財器具（財產本來就記生財器具）
--   電鑽　　　　　　　　　　　　　　　　　 → 機（器）具及設備－營業設備（財產記機（器）具及設備）
--   數位看板、監視器那兩張運費單　　　　　 → 機（器）具及設備－資訊設備（跟它們所屬的財產同一類）
-- 開店投資 47 筆（財產底下 46 筆 ＋ 押金 1 筆），改 38 筆：改名 36、換細項 10。
-- ============================================================================

update fin_entries e
   set note = v.new_note, category_code = v.new_code, updated_at = now()
  from (values
  ('66375b9e-0b2d-49da-8c45-d49b746e2f79'::uuid, '空調（總價 342,000，政府補助 121,250）', '空調設備（總價 342,000，扣除政府補助 121,250）', 'cap_aircon', 'cap_aircon'),
  ('95613fc7-8316-44fc-9430-74236f22f0e9'::uuid, '麻將桌14組', '自動麻將桌 14 組', 'cap_equipment', 'cap_equipment'),
  ('30073c0c-3bf2-409a-aca7-e77f94d110ef'::uuid, '麻將椅60張', '麻將椅 60 張', 'cap_equipment', 'cap_furniture'),
  ('869838f8-aeff-4080-b7eb-3e691e42ea5f'::uuid, '麻將椅國內運費', '麻將椅國內運費', 'cap_equipment', 'cap_furniture'),
  ('b185e611-300c-4e91-949a-08def3b1ff0e'::uuid, '新世膜淨水器+安裝', '淨水器（新世膜）、安裝費', 'cap_kitchen', 'cap_kitchen'),
  ('338f2acb-a40e-4fbe-8150-f5a477b61540'::uuid, '電子看板+軟體', '數位看板、播放軟體', 'cap_it', 'cap_it'),
  ('f051d4be-61bb-47a5-ae0d-d768cacbdebb'::uuid, '電子看板+坐墊運費', '數位看板運費（與坐墊同一張運費單）', 'cap_equipment', 'cap_it'),
  ('e243df72-789c-469d-974f-a955016ce8eb'::uuid, '電腦主機+配件', '電腦主機、周邊配件', 'cap_it', 'cap_it'),
  ('353427db-7ab4-43d7-9208-20875e594b3e'::uuid, '電視', '液晶電視', 'cap_it', 'cap_it'),
  ('dac2291f-ba3e-45dc-aa18-78dea8e62163'::uuid, '小米監視器10組', '網路監視攝影機 10 組（小米）', 'cap_it', 'cap_it'),
  ('f670af1a-5df8-47e2-846a-e29a295b5c1e'::uuid, '監視器記憶卡10張(含運)', '監視器記憶卡 10 張（含運費）', 'cap_it', 'cap_it'),
  ('ce44de9e-b7d8-42d7-8097-6000930be532'::uuid, '坐墊樣品+攝影機+會員卡+刷卡機運費', '運費（監視器、坐墊樣品、會員卡、刷卡機同一張運費單）', 'cap_equipment', 'cap_it'),
  ('96e78abd-554a-4345-b804-5c58ae604580'::uuid, '冷凍櫃', '商用冷凍櫃', 'cap_kitchen', 'cap_kitchen'),
  ('5490efed-2c50-4c26-81e1-9837078af6aa'::uuid, '圓形邊桌28組', '圓形邊桌 28 張', 'cap_furniture', 'cap_furniture'),
  ('08d7a9c4-ae25-4596-8641-7d733f6f9948'::uuid, '麻將桌邊條燈15組', '麻將桌邊條燈 15 組', 'cap_equipment', 'cap_furniture'),
  ('6eb01fdc-1450-412e-90cf-1faa503e96ec'::uuid, 'POS系統', 'POS 收銀系統', 'cap_it', 'cap_it'),
  ('53b43a5f-72c1-4f7a-a02a-6d6a27790a46'::uuid, '啟點卡機+消費機', '會員卡讀卡機、消費機（啟點）', 'cap_it', 'cap_it'),
  ('3a1e0198-6574-4473-8039-fa8b6a4a0c49'::uuid, '垃圾分類桶', '垃圾分類回收桶', 'cap_furniture', 'cap_furniture'),
  ('b5b6124c-2345-4aaf-9bec-306968d9895d'::uuid, 'IPHONE公務機', '公務手機（iPhone）', 'cap_it', 'cap_it'),
  ('f59029e6-c4c0-46d9-a881-302e01e7a929'::uuid, '商用功放120W', '商用擴大機 120W', 'cap_it', 'cap_it'),
  ('d994d18f-0adb-4d9d-9d8f-d52ce11b640b'::uuid, 'IH爐', '電磁爐（IH）', 'cap_kitchen', 'cap_kitchen'),
  ('dad967d8-72ef-45a5-80f6-9d02ae56ad45'::uuid, 'IH爐', '電磁爐（IH）', 'cap_kitchen', 'cap_kitchen'),
  ('c11acf1e-e327-44b2-ad76-339c523a4d6e'::uuid, '擴香機2組', '擴香機 2 組', 'cap_furniture', 'cap_furniture'),
  ('3202fcae-1655-42e2-bafd-8bd5627ab9d1'::uuid, '路由器', '無線路由器', 'cap_it', 'cap_it'),
  ('9bb4a8da-047d-49a8-a554-f4ec166b5a15'::uuid, '電鑽', '電鑽', 'cap_furniture', 'cap_equipment'),
  ('aa7e16a2-4f72-43c2-b83b-a65901251d36'::uuid, '大垃圾桶', '大型垃圾桶', 'cap_kitchen', 'cap_furniture'),
  ('60726337-d141-4fd7-8d64-2b400e71fd3b'::uuid, '大垃圾桶', '大型垃圾桶', 'cap_kitchen', 'cap_furniture'),
  ('12551e32-352c-4a6d-8ba1-049b1c3e45c8'::uuid, '大垃圾桶', '大型垃圾桶', 'cap_kitchen', 'cap_furniture'),
  ('c6762cf9-6c4f-4470-bc92-fb9705e0e513'::uuid, '錢箱+出票箱(含運)', '錢箱、出票箱（含運費）', 'cap_it', 'cap_furniture'),
  ('dc570074-436e-4fc6-91f2-b6e6d9c05633'::uuid, '啟點讀卡機', '會員卡讀卡機（啟點）', 'cap_it', 'cap_it'),
  ('94d9f6ba-60c4-4cf8-bd45-2d9a94eaf937'::uuid, '商業空間設計', '室內裝修設計工程款', 'cap_fitout', 'cap_fitout'),
  ('4e2af0e8-a665-4117-9429-d004d87428df'::uuid, '商業空間設計', '室內裝修設計工程款', 'cap_fitout', 'cap_fitout'),
  ('aea94966-1442-4825-8620-e198ce1d2555'::uuid, '商業空間設計', '室內裝修設計工程款', 'cap_fitout', 'cap_fitout'),
  ('53a923f5-2f99-4dd1-ae7d-ef855efd0d88'::uuid, '商業空間設計', '室內裝修設計工程款', 'cap_fitout', 'cap_fitout'),
  ('410b3d63-64a7-444e-9788-ae0576ad94f7'::uuid, '商業空間設計', '室內裝修設計工程款', 'cap_fitout', 'cap_fitout'),
  ('6b6113a0-982b-4d1b-8b47-5eb71dbff108'::uuid, '網路線3樓拉光纖到9樓', '網路光纖佈線（3 樓至 9 樓）', 'cap_fitout', 'cap_fitout'),
  ('1c77fea3-6d7c-4857-92ce-9a07442cf9b8'::uuid, '申請營業用電', '營業用電申請費', 'cap_fitout', 'cap_fitout'),
  ('88a9cd8c-707a-4694-af27-b0ade51477ec'::uuid, '自由店房租押金', '店面租賃押金', 'cap_deposit', 'cap_deposit')
  ) as v(id, old_note, new_note, old_code, new_code)
 where e.id = v.id and e.note = v.old_note and e.category_code = v.old_code
   and e.kind = 'capex' and e.deleted_at is null;

-- 順手：每月費用那份把「辦公椅零件稅金」改成「辦公椅零件稅費」，使用者 12-05 說明那是進口關稅。
--   進口關稅算進買那樣東西的成本 ⇒ 跟零件同一個細項（修繕費），只改名稱
update fin_entries set note = '辦公椅零件進口關稅', updated_at = now()
 where kind = 'expense' and source = 'import' and deleted_at is null
   and note = '辦公椅零件稅費' and amount = 263 and category_code = 'ops_repair';

-- 驗證（單一 SELECT，不用 raise）
with x as (select * from fin_entries where kind = 'capex' and deleted_at is null)
select concat_ws(E'\n',
  (select case when count(*) = 47 and sum(amount) = 3615877 then '✅' else '🔴' end
          || ' 開店投資 ' || count(*) || ' 筆（期望 47）、總額 ' || sum(amount) || '（期望 3615877，金額沒動）' from x),
  (select case when count(*) = 0 then '✅' else '🔴' end || ' 付款細項跟財產科目對不上的 ' || count(*) || ' 筆（期望 0，原本 8）'
     from x join fin_assets a on a.id = x.asset_id join fin_categories c on c.code = x.category_code where a.account <> c.account),
  (select case when count(*) = 0 then '✅' else '🔴' end || ' 還留著舊寫法的 ' || count(*) || ' 筆（抽查：IH爐、IPHONE、商業空間設計、+ 號）'
     from x where note in ('IH爐', 'IPHONE公務機', '商業空間設計', '自由店房租押金') or note like '%+%'),
  (select case when count(*) filter (where category_code = 'cap_furniture') = 12 and count(*) filter (where category_code = 'cap_it') = 13
                and count(*) filter (where category_code = 'cap_equipment') = 2 and count(*) filter (where category_code = 'cap_kitchen') = 11
               then '✅' else '🔴' end
          || ' 細項筆數：生財器具 ' || count(*) filter (where category_code = 'cap_furniture') || '（期望 原本 6 ＋ 移入 7 － 電鑽 1 ＝ 12）、資訊設備 '
          || count(*) filter (where category_code = 'cap_it') || '（期望 原本 12 ＋ 運費 2 － 錢箱 1 ＝ 13）、營業設備 ' || count(*) filter (where category_code = 'cap_equipment')
          || '（期望 2：麻將桌、電鑽）、廚房設備 ' || count(*) filter (where category_code = 'cap_kitchen') || '（期望 原本 14 － 大型垃圾桶 3 ＝ 11）' from x),
  (select case when sum(cost) = 3510877 then '✅' else '🔴' end || ' 資產清冊成本合計 ' || sum(cost) || '（期望 3199165 ＋ 311712 ＝ 3510877，沒動）'
     from public._fin_asset_calc('11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222', (now() at time zone 'Asia/Taipei')::date)),
  (select case when count(*) = 1 then '✅' else '🔴' end || ' 每月費用「辦公椅零件進口關稅」263 在修繕費：' || count(*) || ' 筆（期望 1）'
     from fin_entries where kind = 'expense' and deleted_at is null and note = '辦公椅零件進口關稅' and amount = 263 and category_code = 'ops_repair')
) as "驗證";
