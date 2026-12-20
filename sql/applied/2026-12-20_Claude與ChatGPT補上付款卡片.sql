-- 2026-12-20 補上付款卡片（使用者：「4-7月都是9097」「CHATGPT都是停用的台新 補上去」）
--   Claude Max 4/18、5/2、6/2、7/2 ⇒ 中信 MUJI 9097
--   ChatGPT Go 5/21～11/23 七筆 ⇒ 台新 Richart 7506（這張卡現在是停用）
-- ⚠ ChatGPT 訂閱「目前用的卡」這份不動（現在是國泰 CUBE 9119）：7506 已停用，12/23 之後刷哪張要使用者確認。
-- 只改資料。

update public.sub_charges set card_id = '32ee3953-aa88-4f5d-a8a8-bf048cc9e0b1', updated_at = now()   -- 中信 MUJI 9097
 where sub_id = '12f9a197-f822-44d0-88b6-522cf5b10f34' and deleted_at is null and charge_on < date '2026-08-01';

update public.sub_charges set card_id = '8fb74434-e9e3-4604-a21f-34a1a32ef2c3', updated_at = now()   -- 台新 Richart 7506
 where sub_id = 'edd818dc-1f11-42db-8c9a-8bdf0cf54855' and deleted_at is null;

-- 驗證（單一 SELECT；期望全是 true）
select
  (select count(*) from public.sub_charges where sub_id = '12f9a197-f822-44d0-88b6-522cf5b10f34' and deleted_at is null
      and charge_on < date '2026-08-01' and card_id = '32ee3953-aa88-4f5d-a8a8-bf048cc9e0b1') = 4 as "① Claude 4～7 月四筆是中信 MUJI 9097",
  (select count(*) from public.sub_charges where sub_id = '12f9a197-f822-44d0-88b6-522cf5b10f34' and deleted_at is null and card_id is null) = 0 as "② Claude 每一筆都有卡",
  (select count(*) from public.sub_charges where sub_id = 'edd818dc-1f11-42db-8c9a-8bdf0cf54855' and deleted_at is null
      and card_id = '8fb74434-e9e3-4604-a21f-34a1a32ef2c3') = 7 as "③ ChatGPT 七筆是台新 Richart 7506";
