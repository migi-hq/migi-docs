-- 擦手紙與紙巾改記「其他費用－營業耗材」（2026-12-17 使用者拍板）
-- 起點：分類說明把擦手紙寫在「營業耗材」，以前單獨買的擦手紙、衛生紙 32 筆也都記在那裡，
--   只有樂清這兩個品項建在「清潔用品」。
-- 改：兩個品項 ＋ 已經用它們開過的採購單、進貨單明細（各 1 行）＋ 那張進貨單自動記的每月費用（1 筆，360 元）。
-- 不改：金額、數量、日期；也不動「衛生紙、廁所芳香劑…」這種一張單混著買、拆不開的舊費用。
-- 可以重跑：第二次跑沒有東西可以改。

-- 每月費用：整張進貨單只有這兩個品項的才改（同一張單混了別的清潔用品就不動）
update fin_entries e
   set category_code = 'ops_supplies'
 where e.category_code = 'ops_clean_sup' and e.deleted_at is null and e.receipt_id is not null
   and exists (select 1 from inv_receipt_lines l where l.receipt_id = e.receipt_id and l.category_code = 'ops_clean_sup')
   and not exists (
     select 1 from inv_receipt_lines l left join inv_items i on i.id = l.item_id
      where l.receipt_id = e.receipt_id and l.category_code = 'ops_clean_sup'
        and coalesce(i.name, '') not in ('樂清抽取式擦手紙4000', '樂清柔拭紙巾300'));

update inv_receipt_lines l
   set category_code = 'ops_supplies'
  from inv_items i
 where i.id = l.item_id and i.name in ('樂清抽取式擦手紙4000', '樂清柔拭紙巾300') and l.category_code = 'ops_clean_sup';

update inv_po_lines l
   set category_code = 'ops_supplies'
  from inv_items i
 where i.id = l.item_id and i.name in ('樂清抽取式擦手紙4000', '樂清柔拭紙巾300') and l.category_code = 'ops_clean_sup';

update inv_items
   set cost_category = 'ops_supplies', updated_at = now()
 where name in ('樂清抽取式擦手紙4000', '樂清柔拭紙巾300') and cost_category = 'ops_clean_sup';

-- 驗證：四列都要是 ✅
select "項目", "結果" from (
  select 1 as s, '兩個品項都在營業耗材' as "項目",
         case when count(*) filter (where cost_category = 'ops_supplies') = 2 and count(*) = 2 then '✅ 2 個' else '🔴 ' || count(*) filter (where cost_category = 'ops_supplies') || ' / ' || count(*) end as "結果"
    from inv_items where name in ('樂清抽取式擦手紙4000', '樂清柔拭紙巾300')
  union all
  select 2, '採購單、進貨單明細沒有留在清潔用品',
         case when (select count(*) from inv_receipt_lines l join inv_items i on i.id = l.item_id where i.name in ('樂清抽取式擦手紙4000', '樂清柔拭紙巾300') and l.category_code = 'ops_clean_sup')
                 + (select count(*) from inv_po_lines l join inv_items i on i.id = l.item_id where i.name in ('樂清抽取式擦手紙4000', '樂清柔拭紙巾300') and l.category_code = 'ops_clean_sup') = 0
              then '✅' else '🔴 還有沒改到的' end
  union all
  select 3, '進貨單 PR-S01-261216-0001 的費用在營業耗材、金額仍是 360',
         coalesce((select case when e.category_code = 'ops_supplies' and e.amount = 360 then '✅' else '🔴 ' || e.category_code || ' ' || e.amount end
                     from fin_entries e join inv_receipts r on r.id = e.receipt_id
                    where r.doc_no = 'PR-S01-261216-0001' and e.deleted_at is null limit 1), '🔴 找不到那一筆')
  union all
  select 4, '清潔用品的舊費用還在（沒有被一起改走）',
         case when count(*) >= 100 then '✅ ' || count(*) || ' 筆' else '🔴 只剩 ' || count(*) || ' 筆' end
    from fin_entries where category_code = 'ops_clean_sup' and deleted_at is null
) x order by s;
