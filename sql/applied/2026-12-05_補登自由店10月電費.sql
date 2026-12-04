-- ============================================================================
-- 2026-12-05 補登 2026/10 電費 28,136
--
-- 使用者看每月損益覺得 10 月費用怪怪的 —— 查下來是少了電費（損益表 202611 工作表那一格還空著）。
-- 使用者：「10 月電費 28136」。照同日電費那份的規則：記在所屬月份月底、含水費、11 月付款。
-- ============================================================================

insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note, source)
select '11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222',
       date '2026-10-31', 'expense', 'ops_power', 28136, '2026年10月電費（含水費，2026年11月付款）', 'import'
 where not exists (select 1 from fin_entries e
                    where e.store_id = '22222222-2222-2222-2222-222222222222' and e.category_code = 'ops_power'
                      and e.deleted_at is null and e.entry_date between date '2026-10-01' and date '2026-10-31');

-- 驗證（單一 SELECT，不用 raise）
with p as (select * from fin_entries where deleted_at is null and category_code = 'ops_power'
             and store_id = '22222222-2222-2222-2222-222222222222')
select concat_ws(E'\n',
  (select case when count(*) = 1 and sum(amount) = 28136 then '✅' else '🔴' end || ' 2026/10 電費 ' || count(*) || ' 筆、' || coalesce(sum(amount), 0) || '（期望 1 筆、28136）'
     from p where entry_date between date '2026-10-01' and date '2026-10-31'),
  (select case when count(*) = 29 and count(distinct date_trunc('month', entry_date)) = 29 then '✅' else '🔴' end
          || ' 電費 ' || count(*) || ' 筆、' || count(distinct date_trunc('month', entry_date)) || ' 個月（期望 29：2024/06～2026/10 一個月一筆）' from p),
  (select case when count(*) = 1268 and sum(amount) = 6898836 then '✅' else '🔴' end
          || ' 費用 ' || count(*) || ' 筆、' || sum(amount) || '（期望 1268 筆、6898836 ＝ 6870700 ＋ 28136）'
     from fin_entries where kind = 'expense' and deleted_at is null)
) as "驗證";
