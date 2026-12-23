/* 2026-12-23 · 班表上「柏睿」的 12 個午班（8、9、10 月的 6、8、9、10 日，11:00–15:00）是複製上個月的表沒清掉的，刪掉
   柏睿＝柏叡＝boban（使用者確認同一人）。為什麼判定沒上班：
     · 三個月都剛好是 6、8、9、10 日，時段一樣
     · 薪資：8 月、10 月沒有他；9 月 7,218 元大約就是他那 6 個大夜（34 小時），再加 4 個午班就不夠了
     · 那 12 班他一桌都沒配，有配的都是別人（KCC、yuhsin、小田、艾琳）
   只刪匯入的這 12 列；可以重跑 */
delete from public.staff_shifts
 where src = 'excel' and staff_name = '柏睿' and start_at = '11:00' and end_at = '15:00'
   and work_on in ('2026-08-06','2026-08-08','2026-08-09','2026-08-10','2026-09-06','2026-09-08','2026-09-09','2026-09-10','2026-10-06','2026-10-08','2026-10-09','2026-10-10');

select case when count(*) filter (where staff_name = '柏睿') = 0 and count(*) filter (where staff_name = 'boban') = 6 and count(*) = 2169 then '✅' else '🔴' end
       || ' 柏睿剩 ' || count(*) filter (where staff_name = '柏睿') || ' 班（應該是 0），boban ' || count(*) filter (where staff_name = 'boban')
       || ' 班（應該是 6），全部 ' || count(*) || ' 班（應該是 2169）' as "驗證"
  from public.staff_shifts;
