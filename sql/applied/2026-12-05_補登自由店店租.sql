-- ============================================================================
-- 2026-12-05 補登自由店店租 2024/11～2026/12
--
-- 盤點每月固定支出時發現：店租只登記到 2024/10，之後 25 個月都沒有（2026/12 已經開始，一起補）。
-- 使用者：「店租 202502 開始變 39822，之前都是 35000」
--   2024/11～2025/01   35,000 × 3  ＝   105,000
--   2025/02～2026/12   39,822 × 23 ＝   915,906
--   合計 26 筆                       1,020,906
-- 照權責發生制記在所屬月份 1 號（同既有 2024/05～10 那 6 筆）；付款日不知道，名稱不寫括號。
-- source = import（要撤回：刪掉 note 符合「YYYY年M月店租」且 source = import、entry_date ≥ 2024-11-01 的列）
-- 刻意不設成「每月固定」：自動帶入只會改名稱開頭的「N 月」，「2026年12月店租」帶到下個月名稱會不對。
-- ============================================================================

insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note, source)
select '11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222',
       m::date, 'expense', 'occ_rent',
       case when m < date '2025-02-01' then 35000 else 39822 end,
       to_char(m, 'YYYY') || '年' || extract(month from m)::int || '月店租',
       'import'
  from generate_series(date '2024-11-01', date '2026-12-01', interval '1 month') m
 where not exists (select 1 from fin_entries e
                    where e.store_id = '22222222-2222-2222-2222-222222222222'
                      and e.category_code = 'occ_rent' and e.deleted_at is null
                      and date_trunc('month', e.entry_date) = date_trunc('month', m));

-- 驗證（單一 SELECT，不用 raise）
with r as (select * from fin_entries
            where store_id = '22222222-2222-2222-2222-222222222222' and category_code = 'occ_rent' and deleted_at is null)
select concat_ws(E'\n',
  (select case when count(*) = 26 and sum(amount) = 1020906 then '✅' else '🔴' end
          || ' 補登 ' || count(*) || ' 筆、' || coalesce(sum(amount), 0) || '（期望 26 筆、1020906 ＝ 35000×3 ＋ 39822×23）'
     from r where entry_date >= date '2024-11-01'),
  (select case when count(*) = 32 and count(distinct date_trunc('month', entry_date)) = 32 then '✅' else '🔴' end
          || ' 店租總共 ' || count(*) || ' 筆、' || count(distinct date_trunc('month', entry_date)) || ' 個月（期望 32，一個月一筆：2024/05～2026/12）'
     from r),
  (select case when count(*) = 0 then '✅' else '🔴' end || ' 2025/02 起不是 39822 的 ' || count(*) || ' 筆（期望 0）'
     from r where entry_date >= date '2025-02-01' and amount <> 39822),
  (select case when count(*) = 1259 + 26 then '✅' else '🔴' end
          || ' 費用總筆數 ' || count(*) || '（期望 1259 ＋ 26）、總額 ' || sum(amount) || '（期望 5170470 ＋ 1020906 ＝ ' || (5170470 + 1020906) || '）'
     from fin_entries where kind = 'expense' and deleted_at is null),
  (select '⚪ 抽查：' || string_agg(note || ' ' || amount, '｜' order by entry_date) from r
    where entry_date in (date '2025-01-01', date '2025-02-01', date '2026-12-01'))
) as "驗證";
