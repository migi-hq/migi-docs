-- ============================================================================
-- 2026-12-05 每月費用：進貨運費、關稅併進貨品那一筆（一張進貨單據記一筆）
--
-- 使用者：「你看一下每月費用有沒有把運費合併？」
-- 同日稍早已經把運費改記在貨品的同一個細項（2026-12-05_進貨運費跟著東西記.sql），但仍是兩筆：
--   「紙杯 1,000 個 2,000」＋「紙杯運費 210」。大企業一張進貨單據一筆，運費算進貨品成本 ⇒ 合併成
--   「紙杯 1,000 個（含運費 210）2,210」。金額總數不變，只是筆數變少。
--
-- 對應用 id 一對一指定（2026-12-05 當場從線上撈出來的），不靠日期猜：
--   · 紙杯 40 對：一包紙杯配一筆運費；同一天有兩包、兩筆運費的（2026/07/25、2026/08/24）一包配一筆
--     同一天另外買了衛生紙、吸管的（2024/10/19、2024/11/23、2025/06/06、2025/09/26）只併進紙杯（使用者）
--   · 2026/02/10「紙杯 2,000 個 4,000」＋ 運費 220、176：使用者：其實是兩張單「2,000＋220」「2,000＋176」
--     ⇒ 原本那筆改成 1,000 個 2,220；運費 176 那筆改成「紙杯 1,000 個（含運費 176）」2,176
--   · 籌碼卡 8,000 張 ＋ 籌碼卡運費 1,023
--   · 香氛精油 10 公升 ＋「香氛精油、擴香機運費」2,137（擴香機那邊拆不出來，整筆併進精油）
--   · 辦公椅零件是兩張單（使用者）：03/31 零件免費只付運費 2,005 ⇒ 自己一筆、改名稱；
--     06/29 零件 6,975 ＋ 進口關稅 263 ⇒ 併成 7,238
-- 開店投資的運費不動：它們已經列進資產清冊，財產成本本來就會把運費加進去。
-- 運費那幾筆是標刪除（deleted_at），不是真的刪掉。
--
-- 預期：筆數 1,310 → 1,266（少 44：46 筆運費關稅，其中 02/10 那筆變成紙杯、03/31 那筆變成辦公椅零件），總額不變 6,872,837
-- ============================================================================

-- ① 一般的：貨品金額加上運費，名稱補「（含運費 N）」
with pair(item, frt) as (values
  ('8e76437f-d290-4a5b-94ff-c4b3ca2c06c3'::uuid, '41091d50-23ab-4889-a77f-5d23684a04d5'::uuid),  -- 2024-09-12
  ('1ec4317b-37b4-475e-b72b-48d8b1190140', '4587e658-fda6-49e1-b9f1-d1c4156548ec'),  -- 2024-10-19
  ('99e7c429-6fdf-4018-b175-da8855f281c4', 'dea40fa4-3c21-4e68-b7aa-7ecbe6ce4e4c'),  -- 2024-11-23
  ('55db8bab-a82a-4c5c-b14a-0ee1404745a0', '3720650b-eb91-4bdf-bd3a-171372261187'),  -- 2024-12-16
  ('2fe674b9-6e7a-460d-a1e1-aa7264c487f8', '029171c7-7599-46ac-9290-4ba698c2ee4f'),  -- 2025-01-09
  ('609f446f-a88a-47f2-b26e-54f45ac14de8', 'f629d98f-179c-4237-8a2c-9df06f6d580f'),  -- 2025-01-25
  ('c6040770-b36d-46bf-8bc0-992c2b4366f1', 'c017e5e6-2741-4e79-8b7e-b758dfae4903'),  -- 2025-02-11
  ('9c59cd1c-bcd2-4a94-82f8-44fc3fd67349', 'c07b3ad0-c7a8-47a5-aa88-5a5f87cea65c'),  -- 2025-02-28
  ('2636ba86-c377-4158-88c8-95df06a272d3', '3b89d23f-bc55-4d47-babf-ef66307e0aa8'),  -- 2025-03-21
  ('cda08fb1-3911-4d59-b5d3-708214b44679', '4bfbddf0-ae98-486c-98c1-e417e1b5dbfb'),  -- 2025-04-05
  ('9be634c7-bb9b-4eca-91c4-b7ba725e4473', '7da22f17-38a1-46ae-9186-ed7dd51eddef'),  -- 2025-04-26
  ('396120cb-78d0-4eca-9705-6d5095ad3d22', '6d07cf02-076d-4fb6-bcb6-7488152c2b8c'),  -- 2025-06-06
  ('1b5c01f0-c11b-4645-ad4e-f26ed0e40e23', '9d8e4def-0f69-44dd-94cc-0c7bd183a2c2'),  -- 2025-06-20
  ('1d0ed1af-3177-4d8a-a65d-4b7d26c4a82a', '0b290dc8-24e6-4d67-bab2-b741fc099c03'),  -- 2025-07-08
  ('bf7133b6-e93c-4404-adc3-38b050fad470', 'b53e1b4d-2495-457b-a2d6-3082ccec20b9'),  -- 2025-08-18
  ('30cb4738-61b8-47e9-a2f7-b1a5f1c8af1a', '9a4272fc-df69-4e47-9ec9-f96e3cd81d80'),  -- 2025-09-07
  ('b10d028c-4d8a-4e7a-ac70-01c641d64503', '468b8bd1-432a-4f47-b394-1d5ea9b53d31'),  -- 2025-09-26
  ('998ab63d-ecd1-4cac-9de3-ff08f3f31990', '0bb27324-5444-4ad9-a02f-e34bd4b274af'),  -- 2025-10-12
  ('8faaaaf8-325c-479b-8483-426abd679a46', '045fbf6c-739d-4838-8fcf-922e3dfe73c8'),  -- 2025-10-29
  ('ba28a8d6-9df5-43f0-8836-f74be5c4ce47', 'a88636b5-c5f4-47cb-88cd-a5a7e0d7466e'),  -- 2025-11-14
  ('449ae233-d444-4d9b-95fc-080c14da8c22', '3e04cdb2-2a9e-4020-97dd-865c8eda55b2'),  -- 2025-12-04
  ('d5cdb46a-2baf-4e88-ade9-c999ae893e15', 'e4d16c2a-5cac-44c8-a5ef-ac5352b6f3e9'),  -- 2025-12-24
  ('824fc42c-d53f-467e-a1d5-9fb263d406ea', 'e58d5466-8bff-4ae4-85f6-710c1f4b1d66'),  -- 2026-01-10
  ('60080a55-956e-4c80-8a0d-95f25aacc9a3', '925fab3b-1643-46f0-a98d-4f5ea2bf5d68'),  -- 2026-01-26（同天另有 50 個那筆不動）
  ('90883eb3-1b51-4fd8-8b98-99ce0615cece', '2f2033ca-491d-4cab-b56a-f57b3d33cc31'),  -- 2026-03-05
  ('638900c5-648d-481e-8a2b-fa8de23ec7fe', 'c1d52d48-2819-4935-9fd1-40532fed575c'),  -- 2026-03-31
  ('9956f218-2066-42f5-b05f-3a67a9e7960e', 'ac919272-2d6e-487b-b94e-c4d1f14e4b54'),  -- 2026-04-13
  ('ded6a9aa-6a06-4ca0-97cf-64054708144f', 'f41ab727-ad21-4180-8e69-8fa48e9674c4'),  -- 2026-04-29
  ('e69361db-ed4a-46dc-9446-a92b8bb1f6fc', '2ae7b7b8-f289-4490-9bdc-df65ff9eed7e'),  -- 2026-05-07
  ('60700b10-85eb-4ebf-a6bc-94d3374d204f', 'ef9f63ed-aa26-4ae8-8047-e97d25c65ace'),  -- 2026-05-23
  ('df67e074-3571-45c9-bdf2-490642616f93', '22284f38-7021-4fee-8dee-ce0f6b963994'),  -- 2026-06-05
  ('44807e6a-703e-428a-adb8-f677e4d8f20d', '6b8df716-e83e-4946-8afd-3903aae9eb22'),  -- 2026-06-22
  ('dddae64e-3495-43e8-9943-f1b46d7320da', 'a9f8ee4f-44c1-4542-960e-4446051b8323'),  -- 2026-06-29
  ('1f7aa4de-a5c7-4abc-8475-b4b8a3b530cd', '04184535-802e-4ed8-81ab-e6aa86e347dd'),  -- 2026-07-25 第一包 202
  ('33808501-7525-4a38-a7c6-38e35adff248', 'aee53fca-bae0-4c95-b08c-8287721ca16b'),  -- 2026-07-25 第二包 173
  ('276b5812-1552-40df-a01e-b0831bd26739', '6cb38680-043a-49be-8a8f-baf5f18b01f3'),  -- 2026-08-24 第一包 245
  ('cec8b189-746b-4857-81d7-1f623a8945a0', '7814e373-6bfe-456a-ba86-ca040ce585d7'),  -- 2026-08-24 第二包 202
  ('41f53353-4a47-49fb-aeb8-057a42d81f02', 'b3e67cce-e7a5-4b01-8167-c92cf7bcef85'),  -- 2026-09-04
  ('1699b38c-d110-4fe1-ac43-b663c3fce028', 'aa02d66e-f7fc-4048-949b-6c02c8242c9c'),  -- 2026-09-18
  ('9052df50-a7f7-4fb6-8c27-e5e3592aaad1', '26bbe265-3ef2-471a-b383-46c38b822ffd'),  -- 2026-10-01
  ('3214e02f-2aec-4ed9-90eb-85462dbaa7e8', 'ca9a0b6e-8c42-4f0e-be08-dec85505068d')   -- 籌碼卡 2024-06-24
)
update fin_entries i
   set amount = i.amount + f.amount,
       note   = i.note || '（含運費 ' || to_char(f.amount, 'FM999,999') || '）',
       updated_at = now()
  from pair p join fin_entries f on f.id = p.frt and f.deleted_at is null
 where i.id = p.item and i.deleted_at is null and i.note !~ '含運費';

-- ② 香氛精油：運費單同時包含擴香機，拆不出來 ⇒ 整筆併進精油
update fin_entries i
   set amount = i.amount + f.amount,
       note   = '香氛精油 10 公升（含運費 2,137，與擴香機同一張運費單）', updated_at = now()
  from fin_entries f
 where i.id = '7332581a-e0a6-498c-bf7a-37c56c9995e4' and i.deleted_at is null and i.note !~ '含運費'
   and f.id = 'b6f4075c-25a0-4242-ab63-c4e24aac23f4' and f.deleted_at is null;

-- ③ 辦公椅零件：兩張不同的單（使用者）
--    03/31 那張：零件免費、只付運費 2,005 ⇒ 自己一筆，只改名稱
--    06/29 那張：零件 6,975（本身已含運費，使用者）＋ 進口關稅 263 ⇒ 併成 7,238
update fin_entries
   set note = '辦公椅零件（零件免費，只付運費 2,005）', updated_at = now()
 where id = '5952f444-d6b6-4c6d-bf78-a1a3e1b8949f' and deleted_at is null and amount = 2005;
update fin_entries i
   set amount = i.amount + f.amount,
       note   = '辦公椅零件（含運費、進口關稅 263）', updated_at = now()
  from fin_entries f
 where i.id = '3be3d815-1ec1-4f4e-93c7-3ad0647da37a' and i.deleted_at is null and i.note !~ '含'
   and f.id = 'ca1a1af7-8108-4327-bece-05baadd4f031' and f.deleted_at is null;

-- ④ 2026/02/10：「紙杯 2,000 個 4,000」其實是兩張單（使用者）
update fin_entries
   set amount = 2220, note = '紙杯 1,000 個（含運費 220）', updated_at = now()
 where id = '9e99f6c0-8066-462a-b554-f88e00044924' and deleted_at is null and amount = 4000;
update fin_entries
   set amount = 2176, note = '紙杯 1,000 個（含運費 176）', updated_at = now()
 where id = '6b73cb5e-6bc5-4f15-adef-6f1fc584cb97' and deleted_at is null and amount = 176;

-- ⑤ 最後才把併掉的運費標刪除（前面幾步要讀它們的金額）
update fin_entries set deleted_at = now(), updated_at = now()
 where deleted_at is null and id in (
  '41091d50-23ab-4889-a77f-5d23684a04d5','4587e658-fda6-49e1-b9f1-d1c4156548ec','dea40fa4-3c21-4e68-b7aa-7ecbe6ce4e4c',
  '3720650b-eb91-4bdf-bd3a-171372261187','029171c7-7599-46ac-9290-4ba698c2ee4f','f629d98f-179c-4237-8a2c-9df06f6d580f',
  'c017e5e6-2741-4e79-8b7e-b758dfae4903','c07b3ad0-c7a8-47a5-aa88-5a5f87cea65c','3b89d23f-bc55-4d47-babf-ef66307e0aa8',
  '4bfbddf0-ae98-486c-98c1-e417e1b5dbfb','7da22f17-38a1-46ae-9186-ed7dd51eddef','6d07cf02-076d-4fb6-bcb6-7488152c2b8c',
  '9d8e4def-0f69-44dd-94cc-0c7bd183a2c2','0b290dc8-24e6-4d67-bab2-b741fc099c03','b53e1b4d-2495-457b-a2d6-3082ccec20b9',
  '9a4272fc-df69-4e47-9ec9-f96e3cd81d80','468b8bd1-432a-4f47-b394-1d5ea9b53d31','0bb27324-5444-4ad9-a02f-e34bd4b274af',
  '045fbf6c-739d-4838-8fcf-922e3dfe73c8','a88636b5-c5f4-47cb-88cd-a5a7e0d7466e','3e04cdb2-2a9e-4020-97dd-865c8eda55b2',
  'e4d16c2a-5cac-44c8-a5ef-ac5352b6f3e9','e58d5466-8bff-4ae4-85f6-710c1f4b1d66','925fab3b-1643-46f0-a98d-4f5ea2bf5d68',
  '2f2033ca-491d-4cab-b56a-f57b3d33cc31','c1d52d48-2819-4935-9fd1-40532fed575c','ac919272-2d6e-487b-b94e-c4d1f14e4b54',
  'f41ab727-ad21-4180-8e69-8fa48e9674c4','2ae7b7b8-f289-4490-9bdc-df65ff9eed7e','ef9f63ed-aa26-4ae8-8047-e97d25c65ace',
  '22284f38-7021-4fee-8dee-ce0f6b963994','6b8df716-e83e-4946-8afd-3903aae9eb22','a9f8ee4f-44c1-4542-960e-4446051b8323',
  '04184535-802e-4ed8-81ab-e6aa86e347dd','aee53fca-bae0-4c95-b08c-8287721ca16b','6cb38680-043a-49be-8a8f-baf5f18b01f3',
  '7814e373-6bfe-456a-ba86-ca040ce585d7','b3e67cce-e7a5-4b01-8167-c92cf7bcef85','aa02d66e-f7fc-4048-949b-6c02c8242c9c',
  '26bbe265-3ef2-471a-b383-46c38b822ffd','ca9a0b6e-8c42-4f0e-be08-dec85505068d',
  'b6f4075c-25a0-4242-ab63-c4e24aac23f4',                                              -- 香氛運費
  'ca1a1af7-8108-4327-bece-05baadd4f031',                                              -- 辦公椅進口關稅
  '6b611c70-54bf-4802-9def-be32609a5a60'                                               -- 2026/02/10 運費 220
 );

-- 驗證（單一 SELECT，不用 raise）
with x as (select * from fin_entries where deleted_at is null and store_id = '22222222-2222-2222-2222-222222222222')
select concat_ws(E'\n',
  (select case when count(*) = 0 then '✅' else '🔴' end || ' 還單獨一筆的運費、關稅（不含開店投資）' || count(*) || ' 筆（期望 0）'
     from x where kind = 'expense' and note ~ '運費|關稅' and note !~ '含運費|含進口關稅|只付運費'),
  (select case when count(*) = 42 then '✅' else '🔴' end || ' 紙杯含運費 ' || count(*) || ' 筆（期望 42 ＝ 40 對 ＋ 02/10 拆成 2 筆）'
     from x where note ~ '^紙杯 1,000 個（含運費|^紙杯 2,000 個（含運費'),
  -- 每個細項的合計不變，只有筆數少（合併前 2026-12-05 當場查：營業耗材 194 筆、麻將用品 9、清潔用品 110、修繕費 30）
  (select string_agg(case when (category_code, n, s) in (('ops_supplies',153,149400),('ops_tiles',8,22890),('ops_clean_sup',109,49495),('ops_repair',29,55958))
                          then '✅' else '🔴' end || ' ' || category_code || ' ' || n || ' 筆、' || s, E'\n' order by category_code)
     from (select category_code, count(*) n, sum(amount) s from x
            where category_code in ('ops_supplies','ops_tiles','ops_clean_sup','ops_repair') group by 1) t),
  '   （期望：營業耗材 153 筆／149400、麻將用品 8／22890、清潔用品 109／49495、修繕費 29／55958 —— 金額都跟合併前一樣）',
  (select case when count(*) = 1266 and sum(amount) = 6872837 then '✅' else '🔴' end
          || ' 費用總筆數 ' || count(*) || '、總額 ' || sum(amount) || '（期望 1310 － 44 ＝ 1266、6872837 不變）'
     from x where kind = 'expense'),
  (select '⚪ 抽查：' || string_agg(to_char(entry_date, 'MM/DD') || ' ' || note || ' ' || amount, '｜' order by entry_date, amount) from x
    where id in ('9e99f6c0-8066-462a-b554-f88e00044924','6b73cb5e-6bc5-4f15-adef-6f1fc584cb97',
                 '3be3d815-1ec1-4f4e-93c7-3ad0647da37a','5952f444-d6b6-4c6d-bf78-a1a3e1b8949f','7332581a-e0a6-498c-bf7a-37c56c9995e4','3214e02f-2aec-4ed9-90eb-85462dbaa7e8'))
) as "驗證";
