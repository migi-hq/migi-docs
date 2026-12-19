-- ============================================================
-- 補登網域（Gandi）訂閱（2026-12-20 使用者：總部有網域費用，綠界電子發票截圖）
--
-- 2026/06/23 Gandi 網域 NT$744（銷售額 709 ＋ 稅 35），統一發票 BK03361224（管地有限公司 24566511，Gandi 備註 Invoice 2026062000038）
-- 台幣計價 ⇒ 實際金額，不標估計值；年繳，下次 2027/06/23；記在總部、細項 其他費用－軟體使用費
-- 付款卡片沒給 ⇒ 先空著；這張發票的買受人沒有統編（打的是會員載具），進項稅額不能扣抵
-- ============================================================

with org as (select '11111111-1111-1111-1111-111111111111'::uuid as id),
sub as (
  insert into public.subscriptions (org_id, store_id, name, purpose, owner_staff_id, cycle, currency, amount, twd, next_on, anchor_day,
                                    card_id, category_code, note, is_active)
  select org.id, null, 'Gandi 網域', '官網與系統網域（migi.tw）',
         (select owner_staff_id from subscriptions where name = 'YouTube Music Premium' and org_id = org.id limit 1),
         'year', 'TWD', 744, 744, date '2027-06-23', 23,
         null, 'ops_software', '每年 6/23 續約；Gandi 開台灣電子發票（綠界）', true
    from org
   where not exists (select 1 from subscriptions s where s.org_id = org.id and s.name = 'Gandi 網域')
  returning id, org_id, name, category_code
),
ent as (
  insert into public.fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note, source, voucher, voucher_note)
  select sub.org_id, public._hq_store(sub.org_id), date '2026-06-23', 'expense', sub.category_code, 744, sub.name, 'sub', 'invoice', 'BK03361224'
    from sub
  returning id, entry_date, amount
)
insert into public.sub_charges (org_id, sub_id, charge_on, amount, estimated, entry_id)
select sub.org_id, sub.id, ent.entry_date, ent.amount, false, ent.id
  from sub cross join ent;

-- ── 驗證（單一 SELECT）──
with s as (select * from subscriptions where name = 'Gandi 網域')
select
  (select count(*) = 1 and bool_and(store_id is null and cycle = 'year' and currency = 'TWD' and next_on = '2027-06-23' and is_active) from s) as "① 訂閱一筆，記在總部、年繳、下次 2027/6/23",
  (select count(*) = 1 and sum(e.amount) = 744 and bool_and(e.voucher = 'invoice' and e.voucher_note = 'BK03361224' and st.store_type = '總部')
     from sub_charges c join s on s.id = c.sub_id join fin_entries e on e.id = c.entry_id join stores st on st.id = e.store_id
    where e.deleted_at is null and not c.estimated) as "② 6/23 那筆 744 進總部、記了發票號碼";
