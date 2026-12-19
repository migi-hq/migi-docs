-- ============================================================
-- 補登 Claude 訂閱（2026-12-20 使用者：總部有網域、Claude、ChatGPT 的費用；這份是 Claude，帳單截圖）
--
-- 先付再用：扣款那天付的就是那個月 ⇒ 費用記在扣款日（跟 Google Workspace 不同，不改月底）
--   4/18 US$20（開始訂閱）    5/2 US$89.08（中途升級，按天數補差額）
--   6/2、7/2、8/2 US$100       9/2～12/2 US$105（帳單上有稅的標記，100 ＋ 5%）
--   下次 2027/1/2，系統自動記
-- 台幣先用 1 美元 ＝ 32 元估（標成估計值），信用卡帳單出來到「訂閱與月費」按「填實際金額」改掉
-- 記在總部、細項 其他費用－軟體使用費；付款卡片沒給 ⇒ 先空著，到畫面上選（清單會排在「還沒填卡片」）
-- ============================================================

with org as (select '11111111-1111-1111-1111-111111111111'::uuid as id),
sub as (
  insert into public.subscriptions (org_id, store_id, name, purpose, owner_staff_id, cycle, currency, amount, twd, next_on, anchor_day,
                                    card_id, category_code, note, is_active)
  select org.id, null, 'Claude Max', '開發 MIGI 系統',
         (select owner_staff_id from subscriptions where name = 'YouTube Music Premium' and org_id = org.id limit 1),
         'month', 'USD', 105, 3360, date '2027-01-02', 2,
         null, 'ops_software', '先付再用：每月 2 號扣當月；帳單金額含 5% 稅', true
    from org
   where not exists (select 1 from subscriptions s where s.org_id = org.id and s.name = 'Claude Max')
  returning id, org_id, name, category_code
),
h(charge_on, usd) as (values
  (date '2026-04-18', 20.00), (date '2026-05-02', 89.08), (date '2026-06-02', 100.00), (date '2026-07-02', 100.00),
  (date '2026-08-02', 100.00), (date '2026-09-02', 105.00), (date '2026-10-02', 105.00), (date '2026-11-02', 105.00),
  (date '2026-12-02', 105.00)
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
with s as (select * from subscriptions where name = 'Claude Max')
select
  (select count(*) = 1 and bool_and(store_id is null and currency = 'USD' and next_on = '2027-01-02' and anchor_day = 2 and is_active) from s) as "① 訂閱一筆，記在總部、每月 2 號",
  (select count(*) = 9 and bool_and(c.estimated) from sub_charges c join s on s.id = c.sub_id where c.deleted_at is null) as "② 九筆扣款，都是估計值",
  (select count(*) = 9 and sum(e.amount) = 640 + 2851 + 3200 * 3 + 3360 * 4
     from sub_charges c join s on s.id = c.sub_id join fin_entries e on e.id = c.entry_id
     join stores st on st.id = e.store_id
    where st.store_type = '總部' and e.deleted_at is null) as "③ 九筆都進總部的每月費用，合計 26,531",
  (select string_agg(to_char(c.charge_on, 'MM/DD') || ' ' || c.amount, '、' order by c.charge_on) from sub_charges c join s on s.id = c.sub_id) as "④ 各月（參考）";
