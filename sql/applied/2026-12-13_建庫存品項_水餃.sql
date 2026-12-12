/* ============================================================
   庫存品項：水餃（2026-12-13，一樣一樣建的第二份），同時補進還沒填的期初盤點單
   友利水餃 2026/02/22 起一包 190（更早 180、170），通常一次 10 包；沒有發票 ⇒ 免稅
   同名的已經有就跳過，重跑不會重複；不動任何庫存數量
   ============================================================ */
insert into public.inv_items (org_id, name, kind, unit, cost_category, count_cycle, is_stock, note, buy_price, buy_tax, created_by_staff_id, updated_by_staff_id)
select o.id, '水餃', 'food', '包', 'cogs_food', 'weekly', true, null, 190, 'exempt', w.id, w.id
  from (select id from public.orgs where id = '11111111-1111-1111-1111-111111111111') o
  left join lateral (select id from public.staff where role = 'owner' and deleted_at is null limit 1) w on true
 where not exists (select 1 from public.inv_items i where i.org_id = o.id and btrim(i.name) = '水餃');

insert into public.inv_count_lines (org_id, count_id, item_id, unit_cost, sort)
select c.org_id, c.id, i.id, 190, (select coalesce(max(sort), 0) from public.inv_count_lines where count_id = c.id) + 1
  from public.inv_counts c join public.inv_items i on i.org_id = c.org_id and i.is_stock and i.name = '水餃'
 where c.status = 'draft' and c.scope = 'full'
   and not exists (select 1 from public.inv_count_lines l where l.count_id = c.id and l.item_id = i.id);

select * from (values
  (1, '水餃建好、一包 190', (select name || ' ' || round(buy_price, 2) || ' ' || unit from public.inv_items where name = '水餃'), exists (select 1 from public.inv_items where name = '水餃' and is_stock and buy_price = 190 and buy_tax = 'exempt')),
  (2, '盤點單裡有水餃、一共 12 樣', (select count(*)::text from public.inv_count_lines l join public.inv_counts c on c.id = l.count_id where c.status = 'draft'),
      (select count(*) = 12 and bool_or(i.name = '水餃' and l.unit_cost = 190) from public.inv_count_lines l join public.inv_counts c on c.id = l.count_id join public.inv_items i on i.id = l.item_id where c.status = 'draft')),
  (3, '沒有動到庫存數量', (select count(*)::text || ' 筆流水' from public.inv_moves where created_at > now() - interval '1 minute'),
      not exists (select 1 from public.inv_moves where created_at > now() - interval '1 minute'))
) v(序, 檢查, 實際, 通過);
