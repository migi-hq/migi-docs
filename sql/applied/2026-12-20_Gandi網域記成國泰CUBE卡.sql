-- 2026-12-20 Gandi 網域的付款卡片 ＝ 國泰 CUBE 卡 9119（使用者：「網域當時是哪張卡刷的」）
-- 依據：Gandi 後台「帳務」只存一張卡 Visa ••••9119，儲存時間 2026/6/20 ＝ 付款那天；
--       Gandi 帳單 2026062000038 付款方式「信用卡 NT$744」。
-- 改兩處：訂閱「目前用的卡」、6/20 那一筆扣款的卡。只改資料。

update public.subscriptions set card_id = '3900bee9-24f2-4cc9-bec5-79d4cb89d2e7', updated_at = now()
 where id = 'a19dfdaf-52ca-45c9-b335-a52e808558a5' and card_id is null;

update public.sub_charges set card_id = '3900bee9-24f2-4cc9-bec5-79d4cb89d2e7', updated_at = now()
 where id = 'b81272f5-a3a1-4fb0-bb98-44f642d742af' and card_id is null;

-- 驗證（單一 SELECT；期望全是 true）
select
  (select card_id from public.subscriptions where id = 'a19dfdaf-52ca-45c9-b335-a52e808558a5') = '3900bee9-24f2-4cc9-bec5-79d4cb89d2e7' as "① 訂閱目前用的卡是 9119",
  (select card_id from public.sub_charges where id = 'b81272f5-a3a1-4fb0-bb98-44f642d742af') = '3900bee9-24f2-4cc9-bec5-79d4cb89d2e7' as "② 6/20 那筆扣款是 9119";
