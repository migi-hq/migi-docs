/* ============================================================
   每月費用：自由店 29 筆「YouTube 月租費」改名「YouTube Music Premium」
   2026-12-22 使用者指定，跟訂閱與月費那一項同名

   · 只改名稱，日期、金額、細項都不動 ⇒ 每月損益不變
   · 下個月起的自動記帳本來就用訂閱的名稱（_sub_post 寫 s.name），不用另外改
   · 可以重跑：改過的就不會再對到
   ============================================================ */
update fin_entries
   set note = 'YouTube Music Premium', updated_at = now(),
       updated_by_staff_id = (select id from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1)
 where org_id = '11111111-1111-1111-1111-111111111111' and kind = 'expense' and source = 'sub' and note = 'YouTube 月租費';

-- 驗證（單一 SELECT）
select * from (values
  (1, '新名稱的筆數與金額', (select count(*) || ' 筆 ' || sum(amount) from fin_entries where note = 'YouTube Music Premium' and deleted_at is null),
      (select count(*) = 29 and sum(amount) = 7540 from fin_entries where note = 'YouTube Music Premium' and deleted_at is null)),
  (2, '舊名稱沒有了', (select count(*) || ' 筆' from fin_entries where note = 'YouTube 月租費' and deleted_at is null),
      not exists (select 1 from fin_entries where note = 'YouTube 月租費' and deleted_at is null)),
  (3, '訂閱的名稱一樣（之後自動記帳用這個）', (select string_agg(name, '、') from subscriptions where name ilike '%youtube%'),
      exists (select 1 from subscriptions where name = 'YouTube Music Premium'))
) v(序, 檢查, 實際, 通過);
