-- ============================================================
-- Gandi 網域：日期改成付款日（2026-12-20，使用者給了 Gandi 的 PDF 帳單）
--
-- Gandi 帳單 2026062000038：2026/6/20 信用卡付款 NT$744，「migi.tw 建立 1 年」⇒ 2027/6/20 到期
-- 早上補登時記成 6/23，那是綠界電子發票（BK03361224）開立的日期，不是付款日
-- ⇒ 扣款日、每月費用改 6/20；下次續約改 2027/6/20；備註補上 Gandi 帳單編號
-- ============================================================

update public.sub_charges c set charge_on = date '2026-06-20', updated_at = now()
  from public.subscriptions s
 where s.id = c.sub_id and s.name = 'Gandi 網域' and c.charge_on = date '2026-06-23';

update public.fin_entries e set entry_date = date '2026-06-20', voucher_note = 'BK03361224（Gandi 帳單 2026062000038）', updated_at = now()
  from public.sub_charges c join public.subscriptions s on s.id = c.sub_id
 where e.id = c.entry_id and s.name = 'Gandi 網域';

update public.subscriptions set next_on = date '2027-06-20', anchor_day = 20,
       note = '每年 6/20 續約（migi.tw 2026/6/20 建立）；Gandi 開台灣電子發票（綠界）', updated_at = now()
 where name = 'Gandi 網域';

-- ── 驗證（單一 SELECT）──
with s as (select * from subscriptions where name = 'Gandi 網域')
select
  (select next_on = '2027-06-20' and anchor_day = 20 from s) as "① 下次續約 2027/6/20",
  (select count(*) = 1 and bool_and(c.charge_on = '2026-06-20' and e.entry_date = '2026-06-20' and e.amount = 744)
     from sub_charges c join s on s.id = c.sub_id join fin_entries e on e.id = c.entry_id where e.deleted_at is null) as "② 那一筆改到 6/20";
