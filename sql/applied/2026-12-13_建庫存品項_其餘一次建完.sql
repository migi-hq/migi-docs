/* ============================================================
   照使用者 2026-12-13 線上表單的答案，一次建完其餘品項（第二版：補上厚片與零食）

   庫存 13 樣   厚片、炸物 5、鍋燒 6、鑰匙圈 ⇒ 補進還沒填的期初盤點單，單價先帶最近的（盤點時可改）
                厚片一片 17～23（看口味）⇒ 進貨單價空著，盤點先用中間的 20
   非庫存 10 樣 蛋菜、醬料、零食（種類太雜，數不出一樣東西），不盤點；價錢浮動的單價空著，進貨時記
   供應商       新增「尚青自由黃昏市場」「馬芬厚片」「全聯」；合懋食品商行＝已經有的「合懋」，宵賈宵旺也已經有
   同名的已經有就跳過，重跑不會重複；不動任何庫存數量、不碰每月費用
   ============================================================ */
insert into public.inv_suppliers (org_id, name, created_by_staff_id, updated_by_staff_id)
select o.id, n, w.id, w.id
  from (select id from public.orgs where id = '11111111-1111-1111-1111-111111111111') o
  cross join unnest(array['尚青自由黃昏市場', '馬芬厚片', '全聯']) n
  left join lateral (select id from public.staff where role = 'owner' and deleted_at is null limit 1) w on true
 where not exists (select 1 from public.inv_suppliers s where s.org_id = o.id and lower(btrim(s.name)) = n);

with src(name, kind, unit, buy_unit, buy_ratio, price, tax, cat, cycle, stock, note) as (values
  ('厚片',       'food',  '片', null::text, null::numeric, null::numeric, 'incl', 'cogs_food', 'weekly', true, '一片 17～23，看口味'::text),
  ('薯條',       'food',  '包', null, null, 210,   'incl',   'cogs_food',  'weekly',  true,  null),
  ('雞塊',       'food',  '包', null, null, 299,   'incl',   'cogs_food',  'weekly',  true,  null),
  ('雞米花',     'food',  '包', null, null, 180,   'incl',   'cogs_food',  'weekly',  true,  null),
  ('起司條',     'food',  '包', null, null, 295,   'incl',   'cogs_food',  'weekly',  true,  null),
  ('薯餅',       'food',  '包', null, null, 115,   'incl',   'cogs_food',  'weekly',  true,  null),
  ('鍋燒意麵',   'food',  '包', '箱', 50,   7.2,   'incl',   'cogs_food',  'weekly',  true,  '每包 70g'),
  ('鍋燒粉',     'food',  '包', null, null, 200,   'incl',   'cogs_food',  'weekly',  true,  '1 包 1kg'),
  ('豬肉片',     'food',  '包', null, null, 695,   'incl',   'cogs_food',  'weekly',  true,  '1 包 3kg'),
  ('長蟹肉棒',   'food',  '支', '包', 100,  12,    'incl',   'cogs_food',  'weekly',  true,  null),
  ('牡丹蝦卵',   'food',  '包', null, null, 750,   'incl',   'cogs_food',  'weekly',  true,  '1 包 3kg'),
  ('頂級小貢丸', 'food',  '包', null, null, 900,   'incl',   'cogs_food',  'weekly',  true,  '1 包 3kg'),
  ('鑰匙圈',     'merch', '個', null, null, 14.88, 'incl',   'cogs_merch', 'monthly', true,  null),
  ('雞蛋',       'food',  '盒', null, null, null,  'exempt', 'cogs_food',  'weekly',  false, null),
  ('青江菜',     'food',  '把', null, null, null,  'exempt', 'cogs_food',  'weekly',  false, null),
  ('醬油',       'food',  '瓶', null, null, 98,    'incl',   'cogs_food',  'weekly',  false, null),
  ('番茄醬',     'food',  '瓶', null, null, 96,    'incl',   'cogs_food',  'weekly',  false, null),
  ('沙茶醬',     'food',  '罐', null, null, 245,   'incl',   'cogs_food',  'weekly',  false, null),
  ('辣椒醬',     'food',  '瓶', null, null, 169,   'incl',   'cogs_food',  'weekly',  false, null),
  ('胡椒粉',     'food',  '罐', null, null, 159,   'incl',   'cogs_food',  'weekly',  false, null),
  ('沙拉油',     'food',  '瓶', null, null, 55,    'incl',   'cogs_food',  'weekly',  false, null),
  ('醋',         'food',  '瓶', null, null, 25,    'incl',   'cogs_food',  'weekly',  false, null),
  ('零食',       'snack', '包', null, null, null,  'incl',   'cogs_snack', 'monthly', false, null))
insert into public.inv_items (org_id, name, kind, unit, buy_unit, buy_ratio, buy_price, buy_tax, cost_category, count_cycle, is_stock, note, created_by_staff_id, updated_by_staff_id)
select o.id, s.name, s.kind, s.unit, s.buy_unit, s.buy_ratio, s.price, s.tax, s.cat, s.cycle, s.stock, s.note, w.id, w.id
  from src s
  cross join (select id from public.orgs where id = '11111111-1111-1111-1111-111111111111') o
  left join lateral (select id from public.staff where role = 'owner' and deleted_at is null limit 1) w on true
 where not exists (select 1 from public.inv_items i where i.org_id = o.id and lower(btrim(i.name)) = lower(s.name));

insert into public.inv_count_lines (org_id, count_id, item_id, unit_cost, sort)
select c.org_id, c.id, i.id, coalesce(i.buy_price, case when i.name = '厚片' then 20 end), (select coalesce(max(sort), 0) from public.inv_count_lines where count_id = c.id) + row_number() over (partition by c.id order by i.created_at, i.name)
  from public.inv_counts c join public.inv_items i on i.org_id = c.org_id and i.is_stock and i.is_active
 where c.status = 'draft' and c.scope = 'full'
   and not exists (select 1 from public.inv_count_lines l where l.count_id = c.id and l.item_id = i.id);

with dl as (select l.*, i.name, i.is_stock from public.inv_count_lines l join public.inv_counts c on c.id = l.count_id and c.status = 'draft' join public.inv_items i on i.id = l.item_id)
select * from (values
  (1, '庫存 25 樣、非庫存 10 樣', (select count(*) filter (where is_stock) || '／' || count(*) filter (where not is_stock) from public.inv_items),
      (select count(*) filter (where is_stock) = 25 and count(*) filter (where not is_stock) = 10 from public.inv_items)),
  (2, '盤點單 25 樣，非庫存的沒混進來', (select count(*)::text from dl), (select count(*) = 25 and bool_and(is_stock) from dl)),
  (3, '新的 13 樣都帶了單價', (select string_agg(name || ' ' || trim_scale(unit_cost), '、' order by sort) from dl where name in ('厚片','薯條','雞塊','雞米花','起司條','薯餅','鍋燒意麵','鍋燒粉','豬肉片','長蟹肉棒','牡丹蝦卵','頂級小貢丸','鑰匙圈')),
      (select count(unit_cost) = 13 from dl where name in ('厚片','薯條','雞塊','雞米花','起司條','薯餅','鍋燒意麵','鍋燒粉','豬肉片','長蟹肉棒','牡丹蝦卵','頂級小貢丸','鑰匙圈'))),
  (4, '整箱換算：鍋燒意麵 360、蟹肉棒 1,200', (select string_agg(name || ' ' || trim_scale(buy_price * buy_ratio), '、' order by name) from public.inv_items where buy_unit is not null),
      (select count(*) = 2 from public.inv_items where (name, buy_price * buy_ratio) in (('鍋燒意麵', 360), ('長蟹肉棒', 1200)))),
  (5, '供應商', (select string_agg(name, '、' order by created_at) from public.inv_suppliers), (select count(*) = 3 from public.inv_suppliers where name in ('尚青自由黃昏市場', '馬芬厚片', '全聯'))),
  (6, '沒有動到庫存數量', (select count(*)::text || ' 筆流水' from public.inv_moves where created_at > now() - interval '1 minute'),
      not exists (select 1 from public.inv_moves where created_at > now() - interval '1 minute'))
) v(序, 檢查, 實際, 通過);
