-- 2026-12-17 樂清七樣品項建檔（使用者；酒精整桶 280：「4/8 號後有叫酒精整桶 280 一次」）
--   「網狀尿石去除劑 單個 200 通常進 2 個」「BF 複方精油芳香（櫻花） 200 進 1 個」「都含稅有發票」
--   2025-09-19 那筆 1,800 的明細：DS 洗手乳機台（白）2 × 200、抗菌保濕洗手乳（清香）800ml 4 × 100、
--                                按壓式酒精機 2 × 200、按壓式酒精除菌包（亞多芬酒精潔淨液）350ml 4 × 150
-- 照樂清現有的兩樣（擦手紙、柔拭紙巾）寫：用品、非庫存、預設供應商樂清、報價含稅
-- 費用細項：其他費用－清潔用品（ops_clean_sup）—— 這些過去一直記在這一類；機台單價 200，不到財產門檻，記費用
-- 重跑不會重複建（同名就跳過）

insert into public.inv_items (org_id, name, kind, unit, cost_category, count_cycle, buy_price, buy_tax, is_stock, supplier_id, is_active, sort)
select s.org_id, v.name, 'supply', v.unit, 'ops_clean_sup', 'weekly', v.price, 'incl', false, s.id, true, 0
  from public.inv_suppliers s
 cross join (values ('網狀尿石去除劑', '個', 200),
                    ('BF複方精油芳香（櫻花）', '個', 200),
                    ('DS洗手乳機台（白）', '台', 200),
                    ('抗菌保濕洗手乳（清香）800ml', '瓶', 100),
                    ('按壓式酒精機', '台', 200),
                    ('按壓式酒精除菌包（亞多芬酒精潔淨液）350ml', '包', 150),
                    ('清菌酒精75%（醫療用）4L', '桶', 280)) v(name, unit, price)
 where s.id = '7d19996f-c663-404b-8406-49d7f6e198e9'
   and not exists (select 1 from public.inv_items i where i.org_id = s.org_id and i.name = v.name);

-- 驗證（單一 SELECT）
with n(name, unit, price) as (values ('網狀尿石去除劑', '個', 200), ('BF複方精油芳香（櫻花）', '個', 200), ('DS洗手乳機台（白）', '台', 200),
                                    ('抗菌保濕洗手乳（清香）800ml', '瓶', 100), ('按壓式酒精機', '台', 200),
                                    ('按壓式酒精除菌包（亞多芬酒精潔淨液）350ml', '包', 150), ('清菌酒精75%（醫療用）4L', '桶', 280))
select
  (select count(*) from public.inv_items i join n on n.name = i.name) = 7 as "① 七樣都在、沒有重複",
  (select bool_and(i.supplier_id = '7d19996f-c663-404b-8406-49d7f6e198e9' and i.buy_price = n.price and i.unit = n.unit
                   and i.buy_tax = 'incl' and i.cost_category = 'ops_clean_sup' and not i.is_stock and i.is_active)
     from public.inv_items i join n on n.name = i.name) as "② 樂清、單價與單位對、含稅、清潔用品、非庫存",
  (select string_agg(name || ' ' || buy_price::int, '、' order by name) from public.inv_items
    where supplier_id = '7d19996f-c663-404b-8406-49d7f6e198e9') as "③ 樂清現在的品項";
