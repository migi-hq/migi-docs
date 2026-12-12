/* ============================================================
   庫存品項：四種麵（2026-12-13 使用者：「先跑麵的SQL就好 一個一個來」），同時補進還沒填的期初盤點單

   帳上的「牛肉麵」「刀削麵」其實是這四種（43 筆金額用 40、80、90 都湊得出來）
     刀削牛肉麵、刀削豬肉麵 90（原本 80，後來漲價）、炸醬乾麵 40、椒麻乾麵 40
     炸醬、椒麻各買 25 包送 1 包 ⇒ 整箱單位「組」，1 組 ＝ 26 包 1,000 元（每包實際 38.46）
   同名的已經有就跳過，重跑不會重複；不動任何庫存數量
   ============================================================ */
with src(name, unit, price, buy_unit, buy_ratio, note) as (values
  ('刀削牛肉麵', '包', 90::numeric, null::text, null::numeric, '原本 80，後來漲到 90'),
  ('刀削豬肉麵', '包', 90, null, null, '原本 80，後來漲到 90'),
  ('炸醬乾麵', '包', round(1000 / 26.0, 6), '組', 26, '買 25 包送 1 包，1 組 1,000 元'),
  ('椒麻乾麵', '包', round(1000 / 26.0, 6), '組', 26, '買 25 包送 1 包，1 組 1,000 元'))
insert into public.inv_items (org_id, name, kind, unit, buy_unit, buy_ratio, cost_category, count_cycle, is_stock, note, buy_price, buy_tax, created_by_staff_id, updated_by_staff_id)
select o.id, s.name, 'food', s.unit, s.buy_unit, s.buy_ratio, 'cogs_food', 'weekly', true, s.note, s.price, 'incl', w.id, w.id
  from src s
  cross join (select id from public.orgs where id = '11111111-1111-1111-1111-111111111111') o
  left join lateral (select id from public.staff where role = 'owner' and deleted_at is null limit 1) w on true
 where not exists (select 1 from public.inv_items i where i.org_id = o.id and lower(btrim(i.name)) = lower(s.name));

-- 補進還沒完成的全盤（期初）：已經在裡面的不動；單價先帶好
insert into public.inv_count_lines (org_id, count_id, item_id, unit_cost, sort)
select c.org_id, c.id, i.id, round(i.buy_price, 2), (select coalesce(max(sort), 0) from public.inv_count_lines where count_id = c.id) + row_number() over (partition by c.id order by i.name)
  from public.inv_counts c join public.inv_items i on i.org_id = c.org_id and i.is_stock and i.is_active
 where c.status = 'draft' and c.scope = 'full'
   and i.name in ('刀削牛肉麵', '刀削豬肉麵', '炸醬乾麵', '椒麻乾麵')
   and not exists (select 1 from public.inv_count_lines l where l.count_id = c.id and l.item_id = i.id);

with it as (select * from public.inv_items where is_stock and name in ('刀削牛肉麵', '刀削豬肉麵', '炸醬乾麵', '椒麻乾麵')),
     dl as (select l.*, i.name from public.inv_count_lines l join public.inv_counts c on c.id = l.count_id and c.status = 'draft' join it i on i.id = l.item_id)
select * from (values
  (1, '四種麵都建好', (select string_agg(name || ' ' || round(buy_price, 2), '、' order by name) from it), (select count(*) from it) = 4),
  (2, '買 25 送 1 的兩種', (select string_agg(name || ' 1 ' || buy_unit || '＝' || trim_scale(buy_ratio) || ' 包 ' || round(buy_price * buy_ratio) || ' 元', '、' order by name) from it where buy_unit is not null),
      (select count(*) from it where buy_ratio = 26 and round(buy_price * buy_ratio) = 1000) = 2),
  (3, '盤點單裡四種都在、單價帶好', (select string_agg(name || ' ' || trim_scale(unit_cost), '、' order by name) from dl), (select count(*) from dl where unit_cost > 0) = 4),
  (4, '沒有動到庫存數量', (select count(*)::text || ' 筆流水' from public.inv_moves where created_at > now() - interval '1 minute'),
      not exists (select 1 from public.inv_moves where created_at > now() - interval '1 minute'))
) v(序, 檢查, 實際, 通過);
