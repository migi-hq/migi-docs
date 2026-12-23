/* 2026-12-23 · 使用者：柏睿跟 boban（柏叡）是同一個人
   班表上「柏睿」的 12 班改成跟配桌紀錄同一個稱呼 boban，原本的寫法留在 note。可以重跑 */
update public.staff_shifts set staff_name = 'boban', note = '班表上寫 柏睿' where staff_name = '柏睿';

select case when count(*) filter (where staff_name = 'boban') = 18 and count(*) filter (where staff_name = '柏睿') = 0 and count(*) = 2181 then '✅' else '🔴' end
       || ' boban 共 ' || count(*) filter (where staff_name = 'boban') || ' 班（應該是 18：原本 6 ＋ 柏睿 12），全部班數 ' || count(*) || '（應該還是 2181）' as "驗證"
  from public.staff_shifts;
