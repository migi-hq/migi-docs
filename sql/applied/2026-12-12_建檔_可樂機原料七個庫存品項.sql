-- 2026-12-12 建檔：可樂機原料七個庫存品項
--
-- 使用者給的品名與單價（2026-12-12，準備記 12/11 那批進貨）：
--   二氧化碳7.5公斤桶裝               225
--   可口可樂汽水糖漿袋20L             2,030
--   可口可樂ZERO汽水糖漿袋10L         1,015
--   雪碧汽水糖漿袋10L                 1,015
--   美粒果清果汁柳橙糖漿袋10L         1,075
--   美粒果清果汁蘋果糖漿袋10L         1,075
--   飛想茶檸檬紅茶糖漿袋10L           1,015
--
-- · 品名照使用者給的，一個字都沒有改
-- · 單位：二氧化碳「桶」、糖漿「袋」；每週盤；進貨時記「進貨－飲料」
-- · 單價不存在品項上（每次進貨的金額在進貨單，平均成本系統自己算），只寫在備註供核對
-- · 只建品項：庫存數量是 0，沒有進貨單、沒有每月費用
-- · 可以重複跑：同名的已經在就跳過，不會蓋掉後台改過的內容

insert into public.inv_items (org_id, name, kind, unit, cost_category, count_cycle, note)
select '11111111-1111-1111-1111-111111111111'::uuid, v.name, 'drink', v.unit, 'cogs_drink', 'weekly', v.note
  from (values
    ('二氧化碳7.5公斤桶裝',         '桶', '2026/12 單價 225'),
    ('可口可樂汽水糖漿袋20L',       '袋', '2026/12 單價 2,030'),
    ('可口可樂ZERO汽水糖漿袋10L',   '袋', '2026/12 單價 1,015'),
    ('雪碧汽水糖漿袋10L',           '袋', '2026/12 單價 1,015'),
    ('美粒果清果汁柳橙糖漿袋10L',   '袋', '2026/12 單價 1,075'),
    ('美粒果清果汁蘋果糖漿袋10L',   '袋', '2026/12 單價 1,075'),
    ('飛想茶檸檬紅茶糖漿袋10L',     '袋', '2026/12 單價 1,015')
  ) v(name, unit, note)
 where not exists (select 1 from public.inv_items i
                    where i.org_id = '11111111-1111-1111-1111-111111111111'::uuid
                      and lower(btrim(i.name)) = lower(btrim(v.name)));

-- ── 驗證（單一 SELECT）────────────────────────────────────────
with want(name, unit) as (values
    ('二氧化碳7.5公斤桶裝', '桶'), ('可口可樂汽水糖漿袋20L', '袋'), ('可口可樂ZERO汽水糖漿袋10L', '袋'), ('雪碧汽水糖漿袋10L', '袋'),
    ('美粒果清果汁柳橙糖漿袋10L', '袋'), ('美粒果清果汁蘋果糖漿袋10L', '袋'), ('飛想茶檸檬紅茶糖漿袋10L', '袋')),
got as (
  select w.name, i.id, (i.unit = w.unit and i.kind = 'drink' and i.cost_category = 'cogs_drink' and i.count_cycle = 'weekly' and i.is_active) as good
    from want w left join public.inv_items i
      on i.org_id = '11111111-1111-1111-1111-111111111111'::uuid and i.name = w.name)
select '① 七個品項都在' as "檢查", case when count(id) = 7 then '✅ ' else '🔴 ' end || count(id) || ' / 7' as "結果" from got
union all
select '② 單位、種類、費用細項、每週盤都對', case when count(*) filter (where good) = 7 then '✅ ' else '🔴 ' end || count(*) filter (where good) || ' / 7' from got
union all
select '③ 只建品項，庫存沒有動', case when count(*) = 0 then '✅ ' else '🔴 ' end || count(*) || ' 筆異動'
  from public.inv_moves m where m.item_id in (select id from got)
order by 1;
