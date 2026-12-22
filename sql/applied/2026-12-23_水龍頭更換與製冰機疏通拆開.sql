-- 2026/04/20「水龍頭更換、製冰機管路疏通」1,200 拆成兩筆（2026-12-23 使用者：水龍頭更換設 800）
--   水龍頭更換 800 → 修繕費　　製冰機管路疏通 400 → 勞務費－清潔（留在原本那一筆）
-- 另外：「2024年9月網路月租費（2024/08/29 付款）」後面的付款日拿掉（使用者：這不用寫），金額與日期不動
-- 合計 1,200 不變。對不上就整份中止；重跑也會中止。
do $$
declare
  v_store uuid := '22222222-2222-2222-2222-222222222222';   -- MAYU 高雄自由店
  v_owner uuid := (select id from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1);
  v_n int;
begin
  insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note, source, voucher, voucher_note, created_by_staff_id, updated_by_staff_id)
  select org_id, store_id, entry_date, kind, 'ops_repair', 800, '水龍頭更換', source, voucher, voucher_note, v_owner, v_owner
    from fin_entries
   where store_id = v_store and kind = 'expense' and deleted_at is null and category_code = 'ops_clean_svc'
     and entry_date = date '2026-04-20' and note = '水龍頭更換、製冰機管路疏通' and amount = 1200;
  get diagnostics v_n = row_count;
  if v_n <> 1 then raise exception '要拆的那一筆對到 % 筆（應該是 1）', v_n; end if;
  update fin_entries set note = '製冰機管路疏通', amount = 400, updated_at = now(), updated_by_staff_id = v_owner
   where store_id = v_store and kind = 'expense' and deleted_at is null and category_code = 'ops_clean_svc'
     and entry_date = date '2026-04-20' and note = '水龍頭更換、製冰機管路疏通' and amount = 1200;

  update fin_entries set note = '2024年9月網路月租費', updated_at = now(), updated_by_staff_id = v_owner
   where store_id = v_store and kind = 'expense' and deleted_at is null and category_code = 'ops_net'
     and note = '2024年9月網路月租費（2024/08/29 付款）' and amount = 1199;
  get diagnostics v_n = row_count;
  if v_n <> 1 then raise exception '網路月租費對到 % 筆（應該是 1）', v_n; end if;
end $$;

-- 驗證（單一 SELECT）
with e as (select * from fin_entries where store_id = '22222222-2222-2222-2222-222222222222' and kind = 'expense' and deleted_at is null and entry_date = date '2026-04-20')
select '① 水龍頭更換 800，在修繕費' as 檢查, case when count(*) = 1 and sum(amount) = 800 and bool_and(category_code = 'ops_repair') then '✅' else '🔴' end as 結果 from e where note = '水龍頭更換'
union all
select '② 製冰機管路疏通 400，在清潔', case when count(*) = 1 and sum(amount) = 400 and bool_and(category_code = 'ops_clean_svc') then '✅' else '🔴' end from e where note = '製冰機管路疏通'
union all
select '③ 合在一起的那筆沒有了', case when count(*) = 0 then '✅' else '🔴' end from e where note = '水龍頭更換、製冰機管路疏通'
union all
select '④ 2024年9月網路月租費', case when count(*) = 1 and sum(amount) = 1199 then '✅' else '🔴' end
  from fin_entries where store_id = '22222222-2222-2222-2222-222222222222' and deleted_at is null and note = '2024年9月網路月租費';
