-- ============================================================================
-- 2026-12-05 勞健保、店租、電費記在它屬於的月份（權責發生制）
-- 使用者：「每月健保費用呢」→ 選「改成屬於的月份（建議）」
--
-- 原本日期是付款日 ⇒ 每月損益算錯月份：10 月勞健保（11/29 付）算進 11 月、5 月店租（3/29 預付）算進 3 月、
--   6–8 月電費（9/18 付一張單）整筆算進 9 月。台灣大企業用權責發生制：費用記在它屬於的那個月。
-- 這裡沒有「應付費用／預付費用」科目，手動帳的做法就是把日期記在所屬月份，付款日寫進名稱括號，對帳查得到。
--   勞健保 10 筆：日期 → 那個月月底
--   店租 6 筆　 ：日期 → 那個月 1 號
--   電費 36,008 ：拆成 6、7、8 月各一筆（12,003／12,003／12,002，記在各月月底），總額不變
-- 金額不動（電費拆成三筆但合計一樣）。2025 年 4 月起的勞健保在 Excel 的月份工作表，之後跟薪資一起匯。
-- ============================================================================

-- 勞健保：「2024年10月勞健保費」→ 2024-10-31，名稱加付款日
update fin_entries e
   set entry_date = (make_date(v.y, v.m, 1) + interval '1 month' - interval '1 day')::date,
       note = e.note || '（' || to_char(e.entry_date, 'YYYY/MM/DD') || ' 付款）',
       updated_at = now()
  from (select id, (regexp_match(note, '^(\d{4})年(\d{1,2})月勞健保費$'))[1]::int as y,
               (regexp_match(note, '^(\d{4})年(\d{1,2})月勞健保費$'))[2]::int as m
          from fin_entries
         where kind = 'expense' and deleted_at is null and category_code = 'pay_insurance'
           and note ~ '^\d{4}年\d{1,2}月勞健保費$') v
 where e.id = v.id;

-- 店租：「2024年5月店租」→ 2024-05-01，名稱加付款日
update fin_entries e
   set entry_date = make_date(v.y, v.m, 1),
       note = e.note || '（' || to_char(e.entry_date, 'YYYY/MM/DD') || ' 付款）',
       updated_at = now()
  from (select id, (regexp_match(note, '^(\d{4})年(\d{1,2})月店租$'))[1]::int as y,
               (regexp_match(note, '^(\d{4})年(\d{1,2})月店租$'))[2]::int as m
          from fin_entries
         where kind = 'expense' and deleted_at is null and category_code = 'occ_rent'
           and note ~ '^\d{4}年\d{1,2}月店租$') v
 where e.id = v.id;

-- 電費：6–8 月一張單 36,008 拆成三筆。原本那筆改成 6 月，再新增 7、8 月（認得回來：同一個 org／store、source = import）
with src as (
  select * from fin_entries
   where kind = 'expense' and deleted_at is null and category_code = 'ops_power'
     and note = '2024年6–8月電費' and amount = 36008
), ins as (
  insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note, source, created_by_staff_id)
  select s.org_id, s.store_id, v.d, 'expense', 'ops_power', v.a,
         v.n || '（6–8 月帳單 36,008，' || to_char(s.entry_date, 'YYYY/MM/DD') || ' 付款）', 'import', s.created_by_staff_id
    from src s cross join (values (date '2024-07-31', 12003, '2024年7月電費'), (date '2024-08-31', 12002, '2024年8月電費')) as v(d, a, n)
  returning id
)
update fin_entries e
   set entry_date = date '2024-06-30', amount = 12003,
       note = '2024年6月電費（6–8 月帳單 36,008，' || to_char(e.entry_date, 'YYYY/MM/DD') || ' 付款）',
       updated_at = now()
  from src where e.id = src.id;

-- 驗證（單一 SELECT，不用 raise）
with x as (select * from fin_entries where kind = 'expense' and deleted_at is null)
select concat_ws(E'\n',
  (select case when count(*) = 1057 and sum(amount) = 2239113 then '✅' else '🔴' end
          || ' 費用 ' || count(*) || ' 筆（期望 1055 ＋ 電費拆出 2 ＝ 1057）、總額 ' || sum(amount) || '（期望 2239113，金額沒動）' from x),
  (select case when count(*) = 10 and count(*) filter (where entry_date = (date_trunc('month', entry_date) + interval '1 month' - interval '1 day')::date
                  and to_char(entry_date, 'FMYYYY"年"FMMM"月"') = substring(note from '^\d{4}年\d{1,2}月')) = 10
               then '✅' else '🔴' end
          || ' 勞健保 ' || count(*) || ' 筆都記在所屬月份的月底（期望 10）' from x where category_code = 'pay_insurance'),
  (select case when count(*) = 6 and count(*) filter (where extract(day from entry_date) = 1
                  and to_char(entry_date, 'FMYYYY"年"FMMM"月"') = substring(note from '^\d{4}年\d{1,2}月')) = 6
               then '✅' else '🔴' end
          || ' 店租 ' || count(*) || ' 筆都記在所屬月份 1 號（期望 6）' from x where category_code = 'occ_rent'),
  (select case when count(*) = 3 and sum(amount) = 36008 and string_agg(to_char(entry_date, 'MM/DD') || ' ' || amount, '、' order by entry_date) = '06/30 12003、07/31 12003、08/31 12002'
               then '✅' else '🔴' end
          || ' 電費拆成 ' || count(*) || ' 筆：' || coalesce(string_agg(to_char(entry_date, 'MM/DD') || ' ' || amount, '、' order by entry_date), '—')
          || '（期望 06/30 12003、07/31 12003、08/31 12002，合計 36008）'
     from x where category_code = 'ops_power' and note like '%6–8 月帳單%'),
  (select '⚪ 抽查：' || string_agg(to_char(entry_date, 'YYYY/MM/DD') || ' ' || note, '｜' order by entry_date)
     from x where note in ('2024年10月勞健保費（2024/11/29 付款）', '2024年5月店租（2024/03/29 付款）'))
) as "驗證";
