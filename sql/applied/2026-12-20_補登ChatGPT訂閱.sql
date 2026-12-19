-- ============================================================
-- 補登 ChatGPT 訂閱（2026-12-20 使用者：總部的 ChatGPT 費用，交易記錄截圖）
--
-- 帳單是台幣（Plus 每月 690、Go 每月 270）⇒ 直接記實際金額，不用估匯率、不標估計值
-- 先付再用 ⇒ 費用記在扣款日
--   4/21 Plus $0（試用）不記
--   5/21、6/21 Plus 690
--   7/23 起改 Go 270：7/23、8/23、9/23、10/23、11/23
--   下次 2026/12/23，系統自動記
-- 記在總部、細項 其他費用－軟體使用費；付款卡片沒給 ⇒ 先空著，到畫面上選
-- ============================================================

with org as (select '11111111-1111-1111-1111-111111111111'::uuid as id),
sub as (
  insert into public.subscriptions (org_id, store_id, name, purpose, owner_staff_id, cycle, currency, amount, twd, next_on, anchor_day,
                                    card_id, category_code, note, is_active)
  select org.id, null, 'ChatGPT Go', '開發 MIGI 系統',
         (select owner_staff_id from subscriptions where name = 'YouTube Music Premium' and org_id = org.id limit 1),
         'month', 'TWD', 270, 270, date '2026-12-23', 23,
         null, 'ops_software', '先付再用：每月 23 號扣當月；2026/7 前是 Plus 每月 690', true
    from org
   where not exists (select 1 from subscriptions s where s.org_id = org.id and s.name = 'ChatGPT Go')
  returning id, org_id, name, category_code
),
h(charge_on, twd) as (values
  (date '2026-05-21', 690), (date '2026-06-21', 690),
  (date '2026-07-23', 270), (date '2026-08-23', 270), (date '2026-09-23', 270), (date '2026-10-23', 270), (date '2026-11-23', 270)
),
ent as (
  insert into public.fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note, source)
  select sub.org_id, public._hq_store(sub.org_id), h.charge_on, 'expense', sub.category_code, h.twd, sub.name, 'sub'
    from sub cross join h
  returning id, entry_date, amount
)
insert into public.sub_charges (org_id, sub_id, charge_on, amount, estimated, entry_id)
select sub.org_id, sub.id, ent.entry_date, ent.amount, false, ent.id
  from sub cross join ent;

-- ── 驗證（單一 SELECT）──
with s as (select * from subscriptions where name = 'ChatGPT Go')
select
  (select count(*) = 1 and bool_and(store_id is null and currency = 'TWD' and next_on = '2026-12-23' and anchor_day = 23 and is_active) from s) as "① 訂閱一筆，記在總部、每月 23 號",
  (select count(*) = 7 and not bool_or(c.estimated) from sub_charges c join s on s.id = c.sub_id where c.deleted_at is null) as "② 七筆扣款，都是實際金額",
  (select count(*) = 7 and sum(e.amount) = 690 * 2 + 270 * 5
     from sub_charges c join s on s.id = c.sub_id join fin_entries e on e.id = c.entry_id
     join stores st on st.id = e.store_id
    where st.store_type = '總部' and e.deleted_at is null) as "③ 七筆都進總部的每月費用，合計 2,730",
  (select string_agg(to_char(c.charge_on, 'MM/DD') || ' ' || c.amount, '、' order by c.charge_on) from sub_charges c join s on s.id = c.sub_id) as "④ 各月（參考）";
