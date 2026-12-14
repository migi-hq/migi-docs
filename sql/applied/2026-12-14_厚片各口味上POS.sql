-- ============================================================
-- 2026-12-14 厚片每一種口味都上 POS
-- 使用者：「幫我加厚片每種口味到POS」（厚片都賣 60）
--
-- ① 商品分類多一個子類「厚片」（TST，排在甜點後面）⇒ POS 結帳頁多一個「厚片」分頁，15 種口味放在裡面。
--    POS 的分頁與名稱讀 product_taxonomy，所以不用改 POS 程式、不用部署。
--    理由：甜點分頁原本 7 樣，再塞 15 種會變 21 樣；而且鹹的（鮪魚洋蔥、起士火腿）不是甜點。
-- ② 15 種口味各一個商品（現在還在叫貨的那 15 種；藍莓、草莓、花生大王、南瓜已經沒在叫，不建），都是 60 元。
--    品名跟進銷存的品項同名（巧克力厚片），收據與報表上一眼看得出是哪一種。
-- ③ 原本那一個不分口味的「厚片」（FNB-DES-TOAST）停用 —— 留著的話店員兩邊都點得到，報表就分不出口味。
--    舊訂單不受影響（訂單存的是當時的品名）；要恢復到管理後台商品管理把它改回上架就好。
-- ④ 「一份用掉」：每一種口味 ＝ 自己那個品項 1 片做 1 份（成本、毛利就是那一種口味自己的，不是平均）。
--    要先跑過 2026-12-14_商品一份用掉與毛利.sql 才有那張表；還沒跑的話這一步先跳過，
--    🔴 這份可以重跑：跑完那一份之後再跑一次這一份，就會補上。
--
-- 線上 12-14 查過：沒有 FNB-TST- 開頭的貨號；優惠券的適用範圍只有營收類別（沒有指定子類的券）；
--   成就觸發器「點餐」只認主食、炸物、零嘴，甜點本來就不算 ⇒ 厚片換子類不影響任何券與成就。
-- ============================================================

insert into public.product_taxonomy (dimension, code, label, parent_code, sku_prefix, sort, is_active, note)
values ('subcategory', 'TST', '厚片', 'fnb', 'TST', 23, true, '馬芬厚片，一種口味一個商品（跟進銷存的品項一對一）')
on conflict (dimension, code) do nothing;

insert into public.products (org_id, sku, name, category, subcategory, revenue_type, unit_price, unit_cost,
                             tracks_stock, stock_qty, is_active, is_available, created_by, updated_by)
select o.id, v.sku, v.name, 'fnb', 'TST', 'fnb', 60, 0, false, 0, true, true, s.id, s.id
  from (values
    ('FNB-TST-CHOC',    '巧克力厚片'),
    ('FNB-TST-CRUMB',   '奶酥厚片'),
    ('FNB-TST-CREAM',   '爆漿奶油厚片'),
    ('FNB-TST-COFFEE',  '曼特寧咖啡厚片'),
    ('FNB-TST-SESAME',  '芝麻花生厚片'),
    ('FNB-TST-TOFFEE',  '太妃糖厚片'),
    ('FNB-TST-REDBEAN', '萬丹紅豆厚片'),
    ('FNB-TST-TARO',    '甲仙芋頭厚片'),
    ('FNB-TST-GARLIC',  '濃郁蒜香厚片'),
    ('FNB-TST-CORN',    '玉米焗烤厚片'),
    ('FNB-TST-PIZZA',   '茄汁披薩厚片'),
    ('FNB-TST-BACON',   '蔥花培根厚片'),
    ('FNB-TST-HAM',     '起士火腿厚片'),
    ('FNB-TST-FLOSS',   '起士肉鬆厚片'),
    ('FNB-TST-TUNA',    '鮪魚洋蔥厚片')
  ) as v(sku, name)
  cross join (select id from public.orgs order by created_at limit 1) o
  left join lateral (select id from public.staff where org_id = o.id and role = 'owner' and deleted_at is null order by created_at limit 1) s on true
 where not exists (select 1 from public.products p where p.org_id = o.id and p.sku = v.sku and p.deleted_at is null);

update public.products set is_active = false
 where sku = 'FNB-DES-TOAST' and deleted_at is null and is_active;

-- ④ 一份用掉（那張表在才做；已經有設定的口味不動）
do $do$
begin
  if to_regclass('public.product_recipes') is not null then
    execute $q$
      insert into public.product_recipes (org_id, product_id, line_no, item_id, yield)
      select p.org_id, p.id, 1, i.id, 1
        from public.products p
        join public.inv_items i on i.org_id = p.org_id and i.name = p.name
       where p.sku like 'FNB-TST-%' and p.deleted_at is null
         and not exists (select 1 from public.product_recipes r where r.product_id = p.id)
    $q$;
  end if;
end $do$;

-- ============================================================
-- 驗證（單一 SELECT）
-- ============================================================
select
  (select case when count(*) = 1 and bool_and(is_active and parent_code = 'fnb' and label = '厚片') then '✅' else '🔴' end
     from product_taxonomy where dimension = 'subcategory' and code = 'TST') as "① 多一個子類「厚片」",
  (select case when (r->'subcategory') @> '[{"code": "TST", "label": "厚片"}]'::jsonb then '✅ ' else '🔴 ' end
          || (select string_agg(e->>'label', '・') from jsonb_array_elements(r->'subcategory') e)
     from (select public.list_product_taxonomy_tx() r) x) as "② POS 分頁由左到右（厚片在甜點後面）",
  (select case when count(*) = 15 and bool_and(unit_price = 60 and is_active and is_available and revenue_type = 'fnb' and discountable) then '✅ ' else '🔴 ' end
          || count(*) || ' 種、都 ' || min(unit_price) || '～' || max(unit_price) || ' 元'
     from products where sku like 'FNB-TST-%' and deleted_at is null) as "③ 15 種口味都上架、都 60 元",
  (select case when count(*) = 15 then '✅' else '🔴 只對到 ' || count(*) || ' 種' end
     from products p join inv_items i on i.org_id = p.org_id and i.name = p.name and i.is_active
    where p.sku like 'FNB-TST-%' and p.deleted_at is null) as "④ 每一種都對得到進銷存裡同名、還在用的品項",
  (select case when not is_active and deleted_at is null then '✅' else '🔴' end
     from products where sku = 'FNB-DES-TOAST') as "⑤ 不分口味的那一個停用了（沒有刪）",
  (select case when to_regclass('public.product_recipes') is null
               then '⚪ 還沒跑「商品一份用掉與毛利」那一份 —— 跑完它之後，這一份再跑一次就會補上'
               else (select case when count(*) = 15 then '✅ 15 種都設好（1 片做 1 份）' else '🔴 只有 ' || count(*) || ' 種' end
                       from products p
                      where p.sku like 'FNB-TST-%' and p.deleted_at is null
                        and (xpath('/row/n/text()', query_to_xml(format(
                               'select count(*) as n from public.product_recipes where product_id = %L and item_id is not null and yield = 1', p.id),
                               false, true, '')))[1]::text::int = 1) end) as "⑥ 一份用掉";
