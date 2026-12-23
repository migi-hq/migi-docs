-- 登記代辦 3 筆 14,150 → 林木吟記帳事務所；公證費 3,050 → 鼓山美術聯合事務所（2026-12-23 使用者）；MAYU 高雄自由店，金額、日期、細項不變
--   兩家都是新的付款對象，類型「其他」；公證人的完整名稱放在「公司全名」
--   「營業登記代辦費（會計師事務所）」→「營業登記代辦費」：已經有付款對象，名稱不重複寫
-- 有一筆對不上 ⇒ 整份中止，什麼都不會改。重跑也會中止。
do $$
declare
  v_store uuid := '22222222-2222-2222-2222-222222222222';
  v_org   uuid := (select org_id from stores where id = v_store);
  v_owner uuid := (select id from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1);
  v_lin uuid; v_gu uuid; v_n int;
begin
  if exists (select 1 from inv_suppliers where org_id = v_org and btrim(name) in ('林木吟記帳事務所', '鼓山美術聯合事務所')) then raise exception '名單上已經有了'; end if;
  insert into inv_suppliers (org_id, name, payee_kind, created_by_staff_id, updated_by_staff_id)
  values (v_org, '林木吟記帳事務所', 'other', v_owner, v_owner) returning id into v_lin;
  insert into inv_suppliers (org_id, name, full_name, payee_kind, created_by_staff_id, updated_by_staff_id)
  values (v_org, '鼓山美術聯合事務所', '台灣地方法院民間公證人鼓山美術聯合事務所', 'other', v_owner, v_owner) returning id into v_gu;

  update fin_entries set supplier_id = case when note = '公證費' then v_gu else v_lin end,
         note = case when note = '營業登記代辦費（會計師事務所）' then '營業登記代辦費' else note end,
         updated_at = now(), updated_by_staff_id = v_owner
   where store_id = v_store and kind = 'expense' and deleted_at is null and supplier_id is null and category_code = 'adm_legal'
     and (entry_date, note, amount) in ((date '2024-05-13', '營業登記代辦費（會計師事務所）', 6150), (date '2025-06-11', '商業登記設立代辦費', 5000),
                                        (date '2025-08-04', '營業登記變更代辦費', 3000), (date '2026-01-23', '公證費', 3050));
  get diagnostics v_n = row_count;
  if v_n <> 4 then raise exception '對到 % 筆（應該是 4）', v_n; end if;
end $$;

-- 驗證（單一 SELECT）
with e as (select e.*, s.name as sup from fin_entries e left join inv_suppliers s on s.id = e.supplier_id
            where e.store_id = '22222222-2222-2222-2222-222222222222' and e.kind = 'expense' and e.deleted_at is null)
select '① 登記代辦 3 筆 14,150 → 林木吟記帳事務所' as 檢查, case when count(*) = 3 and sum(amount) = 14150 then '✅' else '🔴' end as 結果 from e where sup = '林木吟記帳事務所'
union all
select '② 公證費 3,050 → 鼓山美術聯合事務所', case when count(*) = 1 and sum(amount) = 3050 then '✅' else '🔴' end from e where sup = '鼓山美術聯合事務所' and note = '公證費'
union all
select '③ 名稱沒有「會計師事務所」了', case when count(*) = 0 then '✅' else '🔴' end from e where note like '%會計師事務所%'
union all
select '④ 費用合計 7,058,588', case when sum(amount) = 7058588 then '✅' else '⚠ 跑之前有新登記就會不同：' || sum(amount) end from e;
