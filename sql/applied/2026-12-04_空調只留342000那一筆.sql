/* ============================================================
   2026-12-04 空調只留 342,000 那一筆（使用者：「342,000 只有這筆，其他 10000 的都刪除」）
   自由店支出匯入時，空調記了 15 筆：2024-08-12 的 342,000 ＋ 2025-09～2026-10 的 14 期 × 10,000。
   使用者確認空調總價就是 342,000，那 14 期分期付款不另外算 ⇒ 軟刪那 14 筆（同後台「刪除」）。
   ============================================================ */

update public.fin_entries
   set deleted_at = now(), updated_at = now(),
       updated_by_staff_id = 'dce83044-ee32-4764-8732-66fbcc77aa9e'
 where source = 'import'
   and store_id = '22222222-2222-2222-2222-222222222222'
   and category_code = 'cap_aircon'
   and amount = 10000
   and deleted_at is null;

-- 驗證（單一 SELECT）
select concat_ws(E'\n',
  (select case when count(*) = 1 and sum(amount) = 342000 and min(entry_date) = date '2024-08-12' then '✅' else '🔴' end
          || ' 空調剩 ' || count(*) || ' 筆 ' || coalesce(sum(amount), 0) || '（期望 1 筆 342000，2024-08-12）'
     from public.fin_entries where source = 'import' and category_code = 'cap_aircon' and deleted_at is null),
  (select case when count(*) = 14 then '✅' else '🔴' end || ' 刪掉的 10000 那幾筆 ' || count(*) || ' 筆（期望 14）'
     from public.fin_entries where source = 'import' and category_code = 'cap_aircon' and amount = 10000 and deleted_at is not null),
  (select case when count(*) = 79 and sum(amount) = 3770328 then '✅' else '🔴' end
          || ' 匯入的開店投資剩 ' || count(*) || ' 筆 ' || sum(amount) || '（期望 79 筆 3770328 ＝ 3910328 − 140000）'
     from public.fin_entries where source = 'import' and kind = 'capex' and deleted_at is null)
) as "驗證";
