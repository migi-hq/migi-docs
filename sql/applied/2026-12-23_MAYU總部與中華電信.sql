-- 加盟月費付給 MAYU 總部、網路與公務手機付給中華電信；「MAYU 大順店」改名「MAYU 總部」（2026-12-23 使用者）
--
-- ① 付款對象「MAYU 大順店」改名「MAYU 總部」：跟它買紙杯那些的 49 張進貨單、4 個品項跟著顯示新名字（同一筆資料，不用動）
--    類型維持「進貨」：跟它進過貨，改成加盟總部的話，開單時會找不到它
--    2024/09/10 那張進貨單的備註也寫著「跟大順店買」，一起改
-- ② 加盟月費 26 筆 359,000 ⇒ MAYU 總部
-- ③ 新增付款對象「中華電信」（電信）；網路月租費、公務手機月租費 60 筆 41,644 ⇒ 中華電信
--    每月固定帶入的會跟著帶，之後不用再填。店租的房東還沒確定，先空著
--
-- 🔴 筆數或金額對不上 ⇒ 整份中止，什麼都不會改。重跑也會中止。

do $$
declare
  v_store uuid := '22222222-2222-2222-2222-222222222222';   -- MAYU 高雄自由店
  v_org   uuid := (select org_id from stores where id = v_store);
  v_owner uuid := (select id from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1);
  v_mayu uuid; v_cht uuid; v_n int; v_sum bigint; v_was bigint; v_now bigint;
begin
  select coalesce(sum(amount), 0) into v_was from fin_entries where store_id = v_store and kind = 'expense' and deleted_at is null;

  -- ① 改名
  if exists (select 1 from inv_suppliers where org_id = v_org and name in ('MAYU 總部', '中華電信')) then raise exception '名單上已經有 MAYU 總部或中華電信'; end if;
  select id into strict v_mayu from inv_suppliers where org_id = v_org and name = 'MAYU 大順店';
  update inv_suppliers set name = 'MAYU 總部', updated_at = now(), updated_by_staff_id = v_owner where id = v_mayu;
  update inv_receipts set note = replace(note, '跟大順店買', '跟 MAYU 總部買') where supplier_id = v_mayu and note like '%跟大順店買%';
  get diagnostics v_n = row_count;
  if v_n <> 1 then raise exception '進貨單備註對到 % 張（應該是 1）', v_n; end if;

  -- ② 加盟月費
  with u as (
    update fin_entries set supplier_id = v_mayu, updated_at = now(), updated_by_staff_id = v_owner
     where store_id = v_store and kind = 'expense' and deleted_at is null and category_code = 'adm_royalty' and note like '%加盟月費%'
       and source in ('import', 'manual', 'carried') and supplier_id is null and receipt_id is null
    returning amount)
  select count(*), coalesce(sum(amount), 0) into v_n, v_sum from u;
  if v_n <> 26 or v_sum <> 359000 then raise exception '加盟月費對到 % 筆 % 元（應該是 26 筆 359000）', v_n, v_sum; end if;

  -- ③ 中華電信
  insert into inv_suppliers (org_id, name, payee_kind, created_by_staff_id, updated_by_staff_id)
  values (v_org, '中華電信', 'telecom', v_owner, v_owner) returning id into v_cht;
  with u as (
    update fin_entries set supplier_id = v_cht, updated_at = now(), updated_by_staff_id = v_owner
     where store_id = v_store and kind = 'expense' and deleted_at is null and category_code = 'ops_net' and (note like '%網路月租費%' or note like '%公務手機月租費%')
       and source in ('import', 'manual', 'carried') and supplier_id is null and receipt_id is null
    returning amount)
  select count(*), coalesce(sum(amount), 0) into v_n, v_sum from u;
  if v_n <> 60 or v_sum <> 41644 then raise exception '網路與公務手機對到 % 筆 % 元（應該是 60 筆 41644）', v_n, v_sum; end if;

  select coalesce(sum(amount), 0) into v_now from fin_entries where store_id = v_store and kind = 'expense' and deleted_at is null;
  if v_was <> v_now then raise exception '費用合計變了（% → %），整份不做', v_was, v_now; end if;
  perform set_config('migi.was', v_was::text, true);
end $$;

-- 驗證（單一 SELECT）
with e as (select * from fin_entries where store_id = '22222222-2222-2222-2222-222222222222' and deleted_at is null and kind = 'expense'),
     s as (select * from inv_suppliers)
select '① 大順店改成 MAYU 總部' as 檢查,
       case when exists (select 1 from s where name = 'MAYU 總部') and not exists (select 1 from s where name like '%大順%') then '✅ ' else '🔴 ' end
       || (select count(*) from inv_receipts r join s on s.id = r.supplier_id where s.name = 'MAYU 總部' and r.status = 'posted') || ' 張進貨單跟著改名' as 結果
union all
select '② 加盟月費', case when count(*) = 26 and count(*) = count(*) filter (where s.name = 'MAYU 總部') then '✅ ' else '🔴 ' end || count(*) || ' 筆 ' || to_char(sum(e.amount), 'FM999,999') || ' 元'
  from e left join s on s.id = e.supplier_id where e.category_code = 'adm_royalty'
union all
select '③ 網路與公務手機', case when count(*) = 60 and count(*) = count(*) filter (where s.name = '中華電信' and s.payee_kind = 'telecom') then '✅ ' else '🔴 ' end || count(*) || ' 筆 ' || to_char(sum(e.amount), 'FM999,999') || ' 元'
  from e left join s on s.id = e.supplier_id where e.category_code = 'ops_net'
union all
select '④ 費用合計沒有變', case when sum(amount)::text = current_setting('migi.was', true) then '✅ ' else '🔴 ' end || to_char(sum(amount), 'FM999,999,999') || ' 元' from e;
