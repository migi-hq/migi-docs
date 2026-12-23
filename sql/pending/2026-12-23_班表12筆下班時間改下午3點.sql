/* 2026-12-23 · 自由店 2025/08–09 班表上有 12 筆寫「1100-0300」「1200-0300」「0700-0300」，
   意思是下午 3 點下班（那幾天 15:00–23:00 都另外排了孝孝），匯入時照字面變成上到半夜 3 點，時數多算 12 小時。
   改成 15:00，備註留原本的寫法。2024/12/01 小眼睛 03:00–15:00 是真的連上 12 小時，不動。可以重跑 */
with fixed as (
  update staff_shifts
     set end_at = time '15:00', note = coalesce(note || '；', '') || '班表上寫 ' || to_char(start_at, 'HH24MI') || '-0300，是下午 3 點'
   where work_on between date '2025-08-01' and date '2025-09-30'
     and start_at in (time '07:00', time '11:00', time '12:00') and end_at = time '03:00'
  returning 1
)
select set_config('migi.fix_n', count(*)::text, true) from fixed;

select concat_ws(E'\n',
  case when current_setting('migi.fix_n', true) in ('12', '0') then '✅' else '🔴' end || ' ① 這次改了 ' || current_setting('migi.fix_n', true) || ' 筆（第一次是 12，重跑是 0）',
  (select case when count(*) = 12 then '✅' else '🔴' end || ' ② 改成下午 3 點的共 ' || count(*) || ' 筆：' || string_agg(to_char(work_on, 'MM/DD') || ' ' || staff_name, '、' order by work_on)
     from staff_shifts where note like '%-0300，是下午 3 點%' and end_at = time '15:00'),
  (select case when count(*) = 0 then '✅' else '🔴' end || ' ③ 沒有白天上到半夜 3 點的班了' from staff_shifts where start_at between time '05:00' and time '14:00' and end_at = time '03:00'),
  (select case when count(*) = 2169 then '✅' else '🔴' end || ' ④ 班表總數沒變：' || count(*) from staff_shifts)
) as "驗證";
