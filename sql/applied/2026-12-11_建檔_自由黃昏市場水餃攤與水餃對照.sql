-- ============================================================
-- 2026-12-11 建檔（使用者：「你直接建檔」）—— 改資料，不改結構；可以重跑
--
-- ① 供應商新增「自由黃昏市場水餃攤」：自己去買、當場付清、現金（憑證種類沒問過，先空著）
-- ② 自由店歷史進貨對照的「水餃」填好並標成已確認（12-11 查歷史金額、使用者逐項確認過）：
--      庫存品項、單位 包、供應商 友利水餃
--      單價三段：1 包 170 → 2024/08/28 起 180 → 2026/02/22 起 190
--      備註記下那 6 筆是在自由黃昏市場水餃攤買的（第二步還原時那 6 筆換供應商）
-- 在 Dashboard 跑沒有登入身分 ⇒ 建立人、修改人留空（不替任何人填）
-- ============================================================

insert into public.inv_suppliers (org_id, name, order_via, pay_terms, pay_methods)
select '11111111-1111-1111-1111-111111111111', '自由黃昏市場水餃攤', 'self', 'on_receipt', array['cash']
 where not exists (select 1 from public.inv_suppliers s
                    where s.org_id = '11111111-1111-1111-1111-111111111111' and lower(btrim(s.name)) = lower('自由黃昏市場水餃攤'));

update public.inv_backfill_items
   set mode = 'item', unit = '包', buy_unit = null, buy_ratio = null, price_per = 'unit',
       prices = '[{"from": null, "price": 170}, {"from": "2024-08-28", "price": 180}, {"from": "2026-02-22", "price": 190}]'::jsonb,
       supplier = '友利水餃',
       note = '有 6 筆是在自由黃昏市場水餃攤買的：2024/12/04、12/28、2025/01/15 各 700，2025/02/04 195、06/09 350、07/08 500',
       confirmed = true, updated_at = now()
 where store_id = '22222222-2222-2222-2222-222222222222' and name = '水餃';

-- ============================================================
-- 驗證（單一 SELECT）
-- ============================================================
select
  (select case when count(*) = 1 then '✅ ' || max(name) || '：' || max(order_via) || '／' || max(pay_terms) || '／' || max(array_to_string(pay_methods, '＋'))
               else '🔴 ' || count(*) || ' 家' end
     from public.inv_suppliers where name = '自由黃昏市場水餃攤') as "① 供應商建好了（只有一家）",
  (select count(*) || ' 家：' || string_agg(name, '、' order by created_at) from public.inv_suppliers) as "② 現在全部的供應商",
  (select case when confirmed and mode = 'item' and unit = '包' and supplier = '友利水餃' and jsonb_array_length(prices) = 3
               then '✅ ' || (select string_agg(coalesce(p->>'from', '一開始') || ' ' || (p->>'price'), ' → ' order by o) from jsonb_array_elements(prices) with ordinality t(p, o))
               else '🔴' end
     from public.inv_backfill_items where store_id = '22222222-2222-2222-2222-222222222222' and name = '水餃') as "③ 水餃的對照：包、友利水餃、三段單價、已確認",
  (select count(*) filter (where confirmed) || ' / ' || count(*) || ' 樣已確認'
     from public.inv_backfill_items where store_id = '22222222-2222-2222-2222-222222222222') as "④ 自由店的對照進度";
