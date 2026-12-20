-- 2026-12-20 Claude Max 的付款卡片（使用者：「CLAUDE可以登記了 卡片我建好了」）
-- 依據：Anthropic 收據（個人 Gmail，invoice+statements@mail.anthropic.com）
--   9/1、10/1、11/1、12/1（台灣時間隔天 2 號）Max US$105 ⇒ 卡號末四碼 3779 ＝ 富邦 Costco 卡
--   8/1 Max US$100 ⇒ 9097 ＝ 中信 MUJI 卡
--   4～7 月沒有收據信 ⇒ 不動
-- 改：訂閱目前用的卡 ＝ 富邦 Costco 3779；9/2～12/2 四筆扣款 ＝ 3779。只改資料，金額不動（還是估計值）。

update public.subscriptions set card_id = '591500dc-98f6-49b0-aa65-c8ee2d45f2ec', updated_at = now()
 where id = '12f9a197-f822-44d0-88b6-522cf5b10f34';

update public.sub_charges set card_id = '591500dc-98f6-49b0-aa65-c8ee2d45f2ec', updated_at = now()
 where id in ('d584d2e9-fd3b-4c80-be63-0a5ee9af199c',   -- 2026-09-02
              'ce43b394-4e56-492c-8c1b-e63f1d45d1a4',   -- 2026-10-02
              '108c3d31-4b84-43c8-b0b7-87a638f97e44',   -- 2026-11-02
              '4ed43782-2e26-4c65-97e1-ff0d3dd8afa6')   -- 2026-12-02
   and sub_id = '12f9a197-f822-44d0-88b6-522cf5b10f34';

-- 8/1 那筆（台灣 8/2）：9097 ＝ 中信 MUJI 卡（使用者同日新增）
update public.sub_charges set card_id = '32ee3953-aa88-4f5d-a8a8-bf048cc9e0b1', updated_at = now()
 where id = 'f9b370ab-39f3-4562-8c2d-99f7ec10c0e8' and sub_id = '12f9a197-f822-44d0-88b6-522cf5b10f34';

-- 驗證（單一 SELECT；期望全是 true）
select
  (select card_id from public.subscriptions where id = '12f9a197-f822-44d0-88b6-522cf5b10f34') = '591500dc-98f6-49b0-aa65-c8ee2d45f2ec' as "① 訂閱目前用的卡是富邦 Costco 3779",
  (select count(*) from public.sub_charges where sub_id = '12f9a197-f822-44d0-88b6-522cf5b10f34' and deleted_at is null
      and card_id = '591500dc-98f6-49b0-aa65-c8ee2d45f2ec' and charge_on between '2026-09-01' and '2026-12-31') = 4 as "② 9～12 月四筆是 3779",
  (select count(*) from public.sub_charges where sub_id = '12f9a197-f822-44d0-88b6-522cf5b10f34' and deleted_at is null
      and card_id is null and charge_on < '2026-08-01') = 4 as "③ 4～7 月四筆還空著",
  (select card_id from public.sub_charges where id = 'f9b370ab-39f3-4562-8c2d-99f7ec10c0e8') = '32ee3953-aa88-4f5d-a8a8-bf048cc9e0b1' as "④ 8 月那筆是中信 MUJI 9097";
