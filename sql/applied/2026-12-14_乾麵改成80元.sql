-- ============================================================
-- 2026-12-14 炸醬乾麵、椒麻乾麵 100 → 80
-- 使用者：「炸醬乾麵、椒麻乾麵 售價都80」→「改80」
-- 只改這兩個商品的售價；POS 馬上照新價錢收（結帳時後端即時查主檔）。舊訂單不受影響（訂單存的是當時的價錢）。
-- 線上 12-14 查過：FNB-MEAL-ZHAJ 炸醬乾麵 100、FNB-MEAL-MALA 椒麻乾麵 100。
-- ============================================================

update public.products p
   set unit_price = 80,
       updated_by = (select s.id from public.staff s where s.org_id = p.org_id and s.role = 'owner' and s.deleted_at is null order by s.created_at limit 1)
 where p.sku in ('FNB-MEAL-ZHAJ', 'FNB-MEAL-MALA') and p.deleted_at is null and p.unit_price <> 80;

-- 驗證（單一 SELECT）
select
  (select case when count(*) = 2 and bool_and(unit_price = 80) then '✅ ' else '🔴 ' end || string_agg(name || ' ' || unit_price, '、' order by sku)
     from products where sku in ('FNB-MEAL-ZHAJ', 'FNB-MEAL-MALA') and deleted_at is null) as "① 兩種乾麵都是 80",
  (select string_agg(e->>'name' || ' ' || (e->>'unit_price'), '、')
     from jsonb_array_elements(public.list_products_tx((select id from orgs order by created_at limit 1))) e
    where e->>'sku' in ('FNB-MEAL-ZHAJ', 'FNB-MEAL-MALA')) as "② POS 現在看到的價錢",
  (select name || ' ' || unit_price from products where sku = 'FNB-MEAL-BEEF') as "③ 牛肉麵沒動（請確認是不是 160）";
