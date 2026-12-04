/* 2026-12-04 子目「牌具」改成「麻將用品」（使用者）
   科目前半段「雜項購置」是查核準則的正式科目；子目沒有官方標準，用店裡實際講的說法。只改名稱，代碼與會計科目不動 */

update public.fin_categories
   set label = '雜項購置－麻將用品', updated_at = now()
 where code = 'ops_tiles' and label = '雜項購置－牌具';

-- 驗證（單一 SELECT）
select case when label = '雜項購置－麻將用品' and account = '雜項購置' then '✅' else '🔴' end
       || ' ' || label || '（科目 ' || account || '，' || (select count(*) from fin_entries where category_code = 'ops_tiles' and deleted_at is null) || ' 筆照舊掛在這裡）' as "驗證"
  from fin_categories where code = 'ops_tiles';
