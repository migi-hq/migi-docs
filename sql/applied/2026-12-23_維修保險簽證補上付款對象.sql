-- 維修、保險、簽證等 12 筆 46,473 元補上付款對象（2026-12-23 使用者逐筆回答）；MAYU 高雄自由店，金額、日期、細項、名稱都不變
--   麻將椅腳架 3 筆 → MAYU 總部；公安檢查簽證 → 吉安工程；公共意外責任險 2 筆 → 泰安產物保險；公務手機送修 → 示成手機醫院
--   冷凍櫃送修 2 筆 → 冰友冷凍；電動起子租用 → 振宇五金；銀行開戶手續費 → 高雄銀行；監視器記憶卡 → 蝦皮
--   新的 5 家類型都是「其他」。財產卡的維修紀錄有「找誰修」的（7 筆）一起填，兩邊才一致
--   製冰機 2 筆是個人 ⇒ 留空；營業登記代辦 3 筆、公證費使用者沒有回答 ⇒ 留空
-- 有一筆對不上 ⇒ 整份中止，什麼都不會改。重跑也會中止。
do $$
declare
  v_store uuid := '22222222-2222-2222-2222-222222222222';
  v_org   uuid := (select org_id from stores where id = v_store);
  v_owner uuid := (select id from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1);
  r record; v_n int := 0; v_sum bigint := 0; v_ev int := 0; v_c int; v_sid uuid;
begin
  for r in select * from (values ('吉安工程'), ('泰安產物保險'), ('示成手機醫院'), ('冰友冷凍'), ('高雄銀行')) t(nm) loop
    if exists (select 1 from inv_suppliers where org_id = v_org and btrim(name) = r.nm) then raise exception '名單上已經有「%」', r.nm; end if;
    insert into inv_suppliers (org_id, name, payee_kind, created_by_staff_id, updated_by_staff_id) values (v_org, r.nm, 'other', v_owner, v_owner);
  end loop;

  for r in
    select e.id, e.amount, x.sup
      from (values
        (date '2026-03-31', '麻將椅維修：更換腳架（腳架免費，只付運費 2,005）', 2005, 'MAYU 總部'),
        (date '2026-06-29', '麻將椅維修：更換腳架（含運費、進口關稅 263）', 7238, 'MAYU 總部'),
        (date '2026-09-30', '麻將椅維修：更換腳架', 6455, 'MAYU 總部'),
        (date '2025-09-22', '建築物公共安全檢查簽證費', 9950, '吉安工程'),
        (date '2025-09-26', '公共意外責任險保費', 3660, '泰安產物保險'),
        (date '2026-10-01', '公共意外責任險保費', 3660, '泰安產物保險'),
        (date '2024-08-01', '智慧型手機（公務機）維修：送修', 5500, '示成手機醫院'),
        (date '2024-08-13', '商用冷凍櫃維修：送修', 2800, '冰友冷凍'),
        (date '2026-06-02', '商用冷凍櫃維修：送修', 2500, '冰友冷凍'),
        (date '2024-07-17', '電動起子租用', 1106, '振宇五金'),
        (date '2024-05-31', '銀行開戶手續費', 1000, '高雄銀行'),
        (date '2024-10-19', '網路監視攝影機維修：更換記憶卡 256GB', 599, '蝦皮')) x(d, note, amt, sup)
      join fin_entries e on e.store_id = v_store and e.kind = 'expense' and e.source = 'import' and e.deleted_at is null and e.supplier_id is null
                        and e.entry_date = x.d and e.note = x.note and e.amount = x.amt
  loop
    select id into strict v_sid from inv_suppliers where org_id = v_org and name = r.sup;
    update fin_entries set supplier_id = v_sid, updated_at = now(), updated_by_staff_id = v_owner where id = r.id;
    update fin_asset_events set vendor = r.sup where entry_id = r.id and kind = 'repair' and vendor is null and deleted_at is null;
    get diagnostics v_c = row_count;
    v_ev := v_ev + v_c; v_n := v_n + 1; v_sum := v_sum + r.amount;
  end loop;
  if v_n <> 12 or v_sum <> 46473 then raise exception '對到 % 筆 % 元（應該是 12 筆 46473），整份不做', v_n, v_sum; end if;
  if v_ev <> 7 then raise exception '財產卡維修紀錄對到 % 筆（應該是 7），整份不做', v_ev; end if;
end $$;

-- 驗證（單一 SELECT）
with e as (select e.*, s.name as sup, s.payee_kind from fin_entries e left join inv_suppliers s on s.id = e.supplier_id
            where e.store_id = '22222222-2222-2222-2222-222222222222' and e.kind = 'expense' and e.deleted_at is null and e.receipt_id is null)
select '① 新的 5 家 7 筆 29,070' as 檢查, case when count(*) = 7 and sum(amount) = 29070 and bool_and(payee_kind = 'other') then '✅ ' else '🔴 ' end || count(*) || ' 筆 ' || sum(amount) || ' 元' as 結果
  from e where sup in ('吉安工程', '泰安產物保險', '示成手機醫院', '冰友冷凍', '高雄銀行')
union all
select '② 麻將椅腳架 3 筆 15,698 → MAYU 總部', case when count(*) = 3 and sum(amount) = 15698 and bool_and(sup = 'MAYU 總部') then '✅' else '🔴' end from e where note like '麻將椅維修：更換腳架%'
union all
select '③ 起子租用 → 振宇五金、記憶卡 → 蝦皮', case when count(*) = 2 and bool_and(sup = case when note = '電動起子租用' then '振宇五金' else '蝦皮' end) then '✅' else '🔴' end from e where note in ('電動起子租用', '網路監視攝影機維修：更換記憶卡 256GB')
union all
select '④ 財產卡的維修紀錄跟費用同一家，7 筆', case when count(*) = 7 and bool_and(v.vendor = e.sup) then '✅' else '🔴 ' || count(*) end from fin_asset_events v join e on e.id = v.entry_id where v.vendor is not null and v.deleted_at is null and v.kind = 'repair'
union all
select '⑤ 費用合計 7,058,588', case when sum(amount) = 7058588 then '✅' else '⚠ 跑之前有新登記就會不同：' || sum(amount) end from fin_entries where store_id = '22222222-2222-2222-2222-222222222222' and kind = 'expense' and deleted_at is null;
