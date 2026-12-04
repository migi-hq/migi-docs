/* ============================================================
   2026-12-04 刪掉匯入的「8月薪資」那一筆（使用者：「這筆也刪掉」）
   自由店支出匯入（2026-12-04_匯入自由店期初與營運支出.sql）裡，薪資只有這一筆
   （2024-09-07 記的 104,174），其他月份的薪資在 Excel 月份表、日後一起匯 ⇒ 先拿掉，免得只有一個月有薪資。
   做法同後台「刪除」：設 deleted_at（軟刪），不真的刪掉那一列。
   ============================================================ */

update public.fin_entries
   set deleted_at = now(), updated_at = now(),
       updated_by_staff_id = 'dce83044-ee32-4764-8732-66fbcc77aa9e'
 where id = 'a35719f3-2f4a-457f-ab61-49a5dac1fbb5'
   and source = 'import' and category_code = 'pay_salary' and note = '8月薪資'
   and deleted_at is null;

-- 驗證（單一 SELECT）
select concat_ws(E'\n',
  case when exists (select 1 from public.fin_entries where id = 'a35719f3-2f4a-457f-ab61-49a5dac1fbb5' and deleted_at is not null)
       then '✅' else '🔴' end || ' 8月薪資那一筆已刪除',
  case when (select count(*) from public.fin_entries where source = 'import' and category_code = 'pay_salary' and deleted_at is null) = 0
       then '✅' else '🔴' end || ' 匯入的資料裡已經沒有薪資',
  (select case when count(*) = 1023 and sum(amount) = 2205912 then '✅' else '🔴' end
          || ' 匯入的每月費用剩 ' || count(*) || ' 筆 ' || sum(amount) || '（期望 1023 筆 2205912 ＝ 2310086 − 104174）'
     from public.fin_entries where source = 'import' and kind = 'expense' and deleted_at is null)
) as "驗證";
