-- 立牌統一叫「A4立牌」，跟標籤紙拆開（2026-12-23 使用者）
--   2025/02/04　立牌、標籤貼紙 198 → A4立牌 108（印刷品）＋ 標籤紙 90（文具用品）；108 照 2025/03/16 單買的價錢推估
--   2025/03/16　立牌 108　　 → A4立牌
--   2025/12/08　A4 立牌 204 → A4立牌
-- 合計 510 不變。對不上就整份中止；重跑也會中止。
do $$
declare
  v_store uuid := '22222222-2222-2222-2222-222222222222';   -- MAYU 高雄自由店
  v_owner uuid := (select id from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1);
  v_n int;
begin
  update fin_entries set note = 'A4立牌', updated_at = now(), updated_by_staff_id = v_owner
   where store_id = v_store and kind = 'expense' and deleted_at is null and category_code = 'mkt_print'
     and (entry_date, note, amount) in ((date '2025-03-16', '立牌', 108), (date '2025-12-08', 'A4 立牌', 204));
  get diagnostics v_n = row_count;
  if v_n <> 2 then raise exception '立牌對到 % 筆（應該是 2）', v_n; end if;

  -- 拆開：先照原本那一筆多記一筆標籤紙，再把原本那一筆改成立牌
  insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note, source, voucher, voucher_note, created_by_staff_id, updated_by_staff_id)
  select org_id, store_id, entry_date, kind, 'adm_office', 90, '標籤紙', source, voucher, voucher_note, v_owner, v_owner
    from fin_entries
   where store_id = v_store and kind = 'expense' and deleted_at is null and category_code = 'mkt_print'
     and entry_date = date '2025-02-04' and note = '立牌、標籤貼紙' and amount = 198;
  get diagnostics v_n = row_count;
  if v_n <> 1 then raise exception '立牌、標籤貼紙對到 % 筆（應該是 1）', v_n; end if;
  update fin_entries set note = 'A4立牌', amount = 108, updated_at = now(), updated_by_staff_id = v_owner
   where store_id = v_store and kind = 'expense' and deleted_at is null and category_code = 'mkt_print'
     and entry_date = date '2025-02-04' and note = '立牌、標籤貼紙' and amount = 198;
end $$;

-- 驗證（單一 SELECT）
with e as (select * from fin_entries where store_id = '22222222-2222-2222-2222-222222222222' and kind = 'expense' and deleted_at is null)
select '① A4立牌 3 筆 420' as 檢查, case when count(*) = 3 and sum(amount) = 420 then '✅' else '🔴' end || ' ' || count(*) || ' 筆 ' || coalesce(sum(amount), 0) as 結果 from e where note = 'A4立牌'
union all
select '② 標籤紙 1 筆 90，在文具用品', case when count(*) = 1 and sum(amount) = 90 and bool_and(category_code = 'adm_office') then '✅' else '🔴' end from e where note = '標籤紙'
union all
select '③ 舊的寫法都沒有了', case when count(*) = 0 then '✅' else '🔴 還有 ' || count(*) || ' 筆' end from e where note in ('立牌', 'A4 立牌', '立牌、標籤貼紙')
union all
select '④ 三筆加起來還是 510', case when sum(amount) = 510 then '✅' else '🔴 ' || sum(amount) end from e where note in ('A4立牌', '標籤紙');
