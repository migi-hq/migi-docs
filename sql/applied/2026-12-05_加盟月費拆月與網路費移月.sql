-- ============================================================================
-- 2026-12-05 固定支出盤點的兩個收尾（使用者回答）
--
-- ① 加盟月費：2025/02 沒有、2025/03/31 記了 23,000。使用者：「02 是 9000，03 是 14000」
--    ⇒ 2025/03/31 那筆改成 14,000；新增 2025/02/28 9,000（同一天一起付，名稱寫付款日）
--    權責發生制：費用記在它屬於的月份（同日店租、勞健保的做法）
-- ② 網路月租費：2024/08 有兩筆（08/01、08/29）、2024/09 沒有。使用者：08/29 那筆是 9 月的
--    ⇒ 日期改 2024-09-01，名稱寫付款日
-- 網路費同日核過：其餘每個月都是網路一筆＋公務手機一筆，只有這一個月錯位。
-- ============================================================================

update fin_entries
   set amount = 14000, note = '2025年3月加盟月費', updated_at = now()
 where id = '6c017281-b9e4-42c5-bddb-463be04b3b3f' and deleted_at is null and amount = 23000;

insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note, source)
select '11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222',
       date '2025-02-28', 'expense', 'adm_royalty', 9000, '2025年2月加盟月費（2025/03/31 與 3 月一起付款）', 'import'
 where not exists (select 1 from fin_entries where deleted_at is null and category_code = 'adm_royalty'
                      and store_id = '22222222-2222-2222-2222-222222222222'
                      and entry_date between date '2025-02-01' and date '2025-02-28');

update fin_entries
   set entry_date = date '2024-09-01', note = '2024年9月網路月租費（2024/08/29 付款）', updated_at = now()
 where id = 'e35b9c6f-41d7-4e77-bbaf-5b3caf87cd61' and deleted_at is null and entry_date = date '2024-08-29';

-- 驗證（單一 SELECT，不用 raise）—— 只看這兩項，不看費用總數（跟擴香機那份誰先跑都可以）
with r as (select * from fin_entries where deleted_at is null and store_id = '22222222-2222-2222-2222-222222222222')
select concat_ws(E'\n',
  (select case when string_agg(to_char(entry_date,'YYYY-MM') || ' ' || amount, '｜' order by entry_date) = '2025-02 9000｜2025-03 14000' then '✅' else '🔴' end
          || ' 加盟月費 2025/02～03：' || string_agg(to_char(entry_date,'YYYY-MM') || ' ' || amount, '｜' order by entry_date) || '（期望 2025-02 9000｜2025-03 14000）'
     from r where category_code = 'adm_royalty' and entry_date between date '2025-02-01' and date '2025-03-31'),
  (select case when count(*) = 25 and sum(amount) = 345000 then '✅' else '🔴' end
          || ' 加盟月費共 ' || count(*) || ' 筆、' || sum(amount) || '（期望 25 筆、345000：多一筆、總額不變）'
     from r where category_code = 'adm_royalty'),
  (select case when count(*) = 1 then '✅' else '🔴' end || ' 2024/08 網路月租費 ' || count(*) || ' 筆（期望 1）'
     from r where category_code = 'ops_net' and note like '%網路月租費%' and entry_date between date '2024-08-01' and date '2024-08-31'),
  (select case when count(*) = 1 then '✅' else '🔴' end || ' 2024/09 網路月租費 ' || count(*) || ' 筆（期望 1）'
     from r where category_code = 'ops_net' and note like '%網路月租費%' and entry_date between date '2024-09-01' and date '2024-09-30')
) as "驗證";
