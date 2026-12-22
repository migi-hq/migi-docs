-- 整理手動登記的費用（2026-12-23 使用者：「你查一下手動登記 有哪些可以整理的」，逐項確認後）
--   MAYU 高雄自由店。每個月的損益合計不變，只動名稱、細項、放在哪一頁。
--
--   ① 加盟月費 24 筆、網路月租費 29 筆、公務手機月租費 30 筆：名稱補上年月（「2025年4月加盟月費」，跟店租、電費一致）
--   ② 小便斗清潔 4 筆改成「小便斗疏通」（使用者：同一件事）
--   ③ 營業登記代辦費 6,150：會計師 → 律師及顧問（跟另外兩筆登記代辦放一起）
--   ④ 籌碼卡收納盒 2 筆、花牌收納盒 1 筆，共 2,243：文具用品 → 麻將用品
--   ⑤ 吸菸區窗簾、滅火器、工業電扇、雨傘架，共 11,930：改成財產清冊的低價值資產（付款那個月一次算成費用，損益不變）
--   ⑥ 文具用品、原子筆、橡皮筋、印泥、膠帶、便條紙，共 17 筆 4,256：都是跟九乘九買的（使用者）⇒ 做成補登的進貨單，供應商才查得到。
--      帳上沒寫數量，品名照原本的寫、不編數量；is_history，不動庫存、不進應付
--
-- 🔴 筆數或金額有一項對不上 ⇒ 整份中止，什麼都不會改。重跑也會中止。

do $$
declare
  v_store uuid := '22222222-2222-2222-2222-222222222222';   -- MAYU 高雄自由店
  v_org   uuid := (select org_id from stores where id = v_store);
  v_code  text := (select code from stores where id = v_store);
  v_owner uuid := (select id from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1);
  v_sup   uuid;
  v_n int; v_sum bigint; v_was bigint; v_now bigint; v_seq int; v_id uuid; v_no text; v_entry uuid; r record;
begin
  -- 整理前的總支出：費用 ＋ 掛在低價值資產底下的付款（兩種都是付款那個月算成費用）
  select coalesce(sum(e.amount), 0) into v_was
    from fin_entries e left join fin_assets a on a.id = e.asset_id
   where e.store_id = v_store and e.deleted_at is null
     and (e.kind = 'expense' or (e.kind = 'capex' and a.treatment = 'expensed' and a.deleted_at is null));

  -- ① 補上年月
  update fin_entries set note = extract(year from entry_date)::int || '年' || extract(month from entry_date)::int || '月' || note,
         updated_at = now(), updated_by_staff_id = v_owner
   where store_id = v_store and kind = 'expense' and deleted_at is null and note in ('加盟月費', '網路月租費', '公務手機月租費');
  get diagnostics v_n = row_count;
  if v_n <> 83 then raise exception '① 月費對到 % 筆（應該是 83）', v_n; end if;

  -- ② 小便斗
  update fin_entries set note = '小便斗疏通', updated_at = now(), updated_by_staff_id = v_owner
   where store_id = v_store and kind = 'expense' and deleted_at is null and note = '小便斗清潔';
  get diagnostics v_n = row_count;
  if v_n <> 4 then raise exception '② 小便斗清潔對到 % 筆（應該是 4）', v_n; end if;

  -- ③ 登記代辦
  update fin_entries set category_code = 'adm_legal', updated_at = now(), updated_by_staff_id = v_owner
   where store_id = v_store and kind = 'expense' and deleted_at is null and category_code = 'adm_accounting'
     and note = '營業登記代辦費（會計師事務所）' and amount = 6150;
  get diagnostics v_n = row_count;
  if v_n <> 1 then raise exception '③ 營業登記代辦費對到 % 筆（應該是 1）', v_n; end if;

  -- ④ 收納盒
  with u as (
    update fin_entries set category_code = 'ops_tiles', updated_at = now(), updated_by_staff_id = v_owner
     where store_id = v_store and kind = 'expense' and deleted_at is null and category_code = 'adm_office' and note in ('籌碼卡收納盒', '花牌收納盒')
    returning amount)
  select count(*), coalesce(sum(amount), 0) into v_n, v_sum from u;
  if v_n <> 3 or v_sum <> 2243 then raise exception '④ 收納盒對到 % 筆 %（應該是 3 筆 2243）', v_n, v_sum; end if;

  -- ⑤ 四樣東西列進財產清冊（編號接著現有的往下排，含已刪除的，不重用）
  select coalesce(max(substring(code from '-(\d+)$')::int), 0) into v_seq from fin_assets where org_id = v_org and code like v_code || '-LV-%';
  v_n := 0;
  for r in
    select e.id, e.entry_date, e.note, v.unit
      from (values ('工業電扇', 'adm_misc', 950, '台'), ('雨傘架', 'adm_misc', 480, '個'), ('滅火器', 'ops_repair', 1500, '批'), ('吸菸區窗簾', 'ops_repair', 9000, '式')) v(nm, cat, amt, unit)
      join fin_entries e on e.store_id = v_store and e.kind = 'expense' and e.deleted_at is null and e.asset_id is null
                        and e.note = v.nm and e.category_code = v.cat and e.amount = v.amt
     order by e.entry_date
  loop
    v_n := v_n + 1;
    insert into fin_assets (org_id, store_id, code, name, qty, unit, account, treatment, acquired_on, in_service_on, place_store_id, created_by_staff_id, updated_by_staff_id)
    values (v_org, v_store, v_code || '-LV-' || lpad((v_seq + v_n)::text, 3, '0'), r.note, 1, r.unit, '生財器具', 'expensed', r.entry_date, r.entry_date, v_store, v_owner, v_owner)
    returning id into v_id;
    update fin_entries set kind = 'capex', category_code = 'cap_furniture', asset_id = v_id, updated_at = now(), updated_by_staff_id = v_owner where id = r.id;
  end loop;
  if v_n <> 4 then raise exception '⑤ 要列進財產清冊的對到 % 筆（應該是 4）', v_n; end if;

  -- ⑥ 九乘九
  insert into inv_suppliers (org_id, name, order_via, pay_terms, pay_methods, voucher, tax_mode, created_by_staff_id, updated_by_staff_id)
  select v_org, '九乘九', 'self', 'on_receipt', array['card', 'cash'], 'invoice', 'incl', v_owner, v_owner
   where not exists (select 1 from inv_suppliers where org_id = v_org and name = '九乘九');
  select id into strict v_sup from inv_suppliers where org_id = v_org and name = '九乘九';
  v_n := 0; v_sum := 0;
  for r in
    select id, entry_date, amount, note from fin_entries
     where store_id = v_store and kind = 'expense' and deleted_at is null and source = 'import' and category_code = 'adm_office'
       and note in ('文具用品', '原子筆', '橡皮筋', '印泥', '膠帶、便條紙', '原子筆、便條紙')
     order by entry_date, amount
  loop
    v_n := v_n + 1; v_sum := v_sum + r.amount;
    update fin_entries set deleted_at = now(), updated_at = now(), updated_by_staff_id = v_owner where id = r.id;
    select 'PR-' || v_code || '-' || to_char(r.entry_date, 'YYMMDD') || '-' || lpad((count(*) + 1)::text, 4, '0') into v_no
      from inv_receipts where doc_no like 'PR-' || v_code || '-' || to_char(r.entry_date, 'YYMMDD') || '-%';
    insert into inv_receipts (org_id, store_id, doc_no, supplier_id, received_on, note, total, other, tax_mode, tax, is_history, created_by_staff_id)
    values (v_org, v_store, v_no, v_sup, r.entry_date, '從帳還原；帳上沒寫數量', r.amount, 0, 'incl', round(r.amount * 5 / 105.0), true, v_owner)
    returning id into v_id;
    insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note, source, receipt_id, voucher, created_by_staff_id, updated_by_staff_id)
    values (v_org, v_store, r.entry_date, 'expense', 'adm_office', r.amount, r.note, 'receipt', v_id, 'invoice', v_owner, v_owner)
    returning id into v_entry;
    insert into inv_receipt_lines (org_id, receipt_id, line_no, kind, item_id, qty, amount, category_code, note, other, fin_entry_id)
    values (v_org, v_id, 1, 'expense', null, null, r.amount, 'adm_office', r.note, 0, v_entry);
  end loop;
  if v_n <> 17 or v_sum <> 4256 then raise exception '⑥ 九乘九對到 % 筆 %（應該是 17 筆 4256）', v_n, v_sum; end if;

  select coalesce(sum(e.amount), 0) into v_now
    from fin_entries e left join fin_assets a on a.id = e.asset_id
   where e.store_id = v_store and e.deleted_at is null
     and (e.kind = 'expense' or (e.kind = 'capex' and a.treatment = 'expensed' and a.deleted_at is null));
  if v_was <> v_now then raise exception '總支出變了（% → %），整份不做', v_was, v_now; end if;
  perform set_config('migi.was', v_was::text, true);
end $$;

-- 驗證（單一 SELECT）
with e as (select * from fin_entries where store_id = '22222222-2222-2222-2222-222222222222' and deleted_at is null),
     r as (select r.* from inv_receipts r join inv_suppliers s on s.id = r.supplier_id where s.name = '九乘九' and r.status = 'posted'),
     a as (select a.*, x.amount from fin_assets a join e x on x.asset_id = a.id
            where a.deleted_at is null and a.treatment = 'expensed' and a.name in ('工業電扇', '雨傘架', '滅火器', '吸菸區窗簾'))
select '① 沒有年月的月費還剩幾筆' as 檢查,
       case when count(*) filter (where note in ('加盟月費', '網路月租費', '公務手機月租費')) = 0 then '✅ 0 筆' else '🔴 還有' end
       || '；補好的 ' || count(*) filter (where note ~ '^\d{4}年\d{1,2}月(加盟月費|網路月租費|公務手機月租費)$') || ' 筆' as 結果 from e
union all
select '② 小便斗疏通', case when count(*) filter (where note = '小便斗疏通') = 7 and count(*) filter (where note = '小便斗清潔') = 0 then '✅ 7 筆' else '🔴 不對' end from e
union all
select '③ 登記代辦都在律師及顧問', case when count(*) filter (where category_code = 'adm_accounting') = 0 and count(*) filter (where category_code = 'adm_legal') = 5 then '✅ 5 筆' else '🔴 不對' end from e
union all
select '④ 收納盒在麻將用品', case when count(*) = 3 and sum(amount) = 2243 then '✅ 3 筆 2,243' else '🔴 不對' end from e where category_code = 'ops_tiles' and note like '%收納盒'
union all
select '⑤ 新的財產卡', case when count(*) = 4 and sum(amount) = 11930 then '✅ ' else '🔴 ' end || coalesce(string_agg(code || ' ' || name, '、' order by code), '沒有') from a
union all
select '⑥ 九乘九的進貨單', case when count(*) = 17 and sum(total) = 4256
         and (select count(*) = 17 and sum(amount) = 4256 from e where receipt_id in (select id from r) and category_code = 'adm_office')
         and not exists (select 1 from inv_moves where ref_id in (select id from r)) and bool_and(is_history and not pay_later) then '✅ 17 張 4,256' else '🔴 不對' end from r
union all
select '⑦ 總支出沒有變',
       case when sum(e.amount)::text = current_setting('migi.was', true) then '✅ ' else '🔴 ' end || to_char(sum(e.amount), 'FM999,999,999') || ' 元'
  from e left join fin_assets f on f.id = e.asset_id
 where e.kind = 'expense' or (e.kind = 'capex' and f.treatment = 'expensed' and f.deleted_at is null);
