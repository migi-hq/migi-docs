-- ============================================================
-- 補登 Google Workspace（2026-12-19 使用者：「先把這幾筆 WORKSPACE 建進去」，Google 付款中心 migi.tw 的交易截圖）
--
-- Google 是「用完再收」：每個月的期末餘額＝那個月的使用費，下個月 1 號自動扣款
--   （12/1 扣的 US$14 付的是 11 月；12 月的 US$14 會在 2027/1/1 扣）
-- ⇒ 費用照所屬月份記（權責發生制，同勞健保、店租），扣款日設「月底」：每個月最後一天記那個月的費用
--
--   7 月 US$6.32（月中開始，按天數算）  8 月 US$7.00  9 月 US$7.00
--   10 月 US$13.33（月中加一個帳號）     11 月 US$14.00   6 月 US$0 不記
--   12 月 US$14.00 ⇒ 不在這裡補，12/31 系統自動記（下次扣款日就是 12/31）
--
-- 台幣先用 1 美元 ＝ 32 元估（標成估計值），信用卡帳單出來到「訂閱與月費」按「填實際金額」改掉
-- 記在總部（使用者：雲端服務算總部）、細項 其他費用－軟體使用費、卡片 國泰 CUBE 卡（9119）、負責人同 YouTube 那一項
-- ============================================================

with org as (select '11111111-1111-1111-1111-111111111111'::uuid as id),
sub as (
  insert into public.subscriptions (org_id, store_id, name, purpose, owner_staff_id, cycle, currency, amount, twd, next_on, anchor_day,
                                    card_id, category_code, note, is_active)
  select org.id, null, 'Google Workspace Business Standard', '公司信箱（migi.tw）',
         (select owner_staff_id from subscriptions where name = 'YouTube Music Premium' and org_id = org.id limit 1),
         'month', 'USD', 14, 448, date '2026-12-31', 31,
         (select id from pay_cards where org_id = org.id and last4 = '9119' limit 1),
         'ops_software', '用完再收：每月 1 號扣上個月的費用；人數一變金額就變', true
    from org
   where not exists (select 1 from subscriptions s where s.org_id = org.id and s.name = 'Google Workspace Business Standard')
  returning id, org_id, name, category_code
),
h(charge_on, usd) as (values
  (date '2026-07-31', 6.32), (date '2026-08-31', 7.00), (date '2026-09-30', 7.00),
  (date '2026-10-31', 13.33), (date '2026-11-30', 14.00)
),
ent as (
  insert into public.fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note, source)
  select sub.org_id, public._hq_store(sub.org_id), h.charge_on, 'expense', sub.category_code, round(h.usd * 32)::bigint, sub.name, 'sub'
    from sub cross join h
  returning id, entry_date, amount
)
insert into public.sub_charges (org_id, sub_id, charge_on, amount, estimated, entry_id)
select sub.org_id, sub.id, ent.entry_date, ent.amount, true, ent.id
  from sub cross join ent;

-- ── 驗證（單一 SELECT）──
with s as (select * from subscriptions where name = 'Google Workspace Business Standard')
select
  (select count(*) = 1 and bool_and(store_id is null and currency = 'USD' and next_on = '2026-12-31' and anchor_day = 31 and card_id is not null and is_active) from s) as "① 訂閱一筆，記在總部、月底扣、有卡片",
  (select count(*) = 5 and bool_and(c.estimated) from sub_charges c join s on s.id = c.sub_id where c.deleted_at is null) as "② 五筆扣款，都是估計值",
  (select count(*) = 5 and sum(e.amount) = 202 + 224 + 224 + 427 + 448
     from sub_charges c join s on s.id = c.sub_id join fin_entries e on e.id = c.entry_id
    where e.store_id = public._hq_store(s.org_id) and e.deleted_at is null) as "③ 五筆都進總部的每月費用，合計 1,525",
  (select string_agg(to_char(c.charge_on, 'MM/DD') || ' ' || c.amount, '、' order by c.charge_on) from sub_charges c join s on s.id = c.sub_id) as "④ 各月（參考）";
