-- 開店投資名稱裡的括號搬到備註 ＋ 兩筆更正（2026-12-23 使用者）；金額、日期、筆數都不變
--   ① 開店投資 20 筆：名稱裡每一組括號都搬到 fin_entries.memo（兩組的用「；」接起來）
--      例「會員卡消費機（啟點）（與讀卡機同一張單據…）」→ 名稱「會員卡消費機」、備註「啟點；與讀卡機同一張單據…」
--   ② 讀開店投資（admin_fin_month_tx）與財產清冊（admin_fin_assets_tx）的函式多回備註
--   ③ 2025/06/03 紙杯 50 個 110 元（PR-S01-250603-0002）是跟旺來昌買：供應商、品項（紙杯）、統一發票、含稅
--   ④ 2024/12/28 會員卡 7,000 元是 1,000 張：名稱改「會員卡 1,000 張」
-- 任何一處對不上就整份中止，什麼都不改；重跑也會中止。
do $$
declare
  v_org   uuid := '11111111-1111-1111-1111-111111111111';
  v_store uuid := '22222222-2222-2222-2222-222222222222';
  v_owner uuid := (select id from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1);
  v text; v_n int; s inv_suppliers%rowtype; v_item uuid; v_id uuid;
  v_s0 bigint; v_c0 int; v_s1 bigint; v_c1 int;
begin
  select sum(amount), count(*) into v_s0, v_c0 from fin_entries where deleted_at is null and store_id = v_store;

  -- ② 函式
  v := replace(pg_get_functiondef('public.admin_fin_month_tx(uuid,date)'::regprocedure), E'\r', '');
  if (length(v) - length(replace(v, '''note'', e.note)', ''))) / length('''note'', e.note)') <> 1 then raise exception '開店投資那支對不上，整份不做'; end if;
  execute replace(v, '''note'', e.note)', '''note'', e.note, ''memo'', e.memo)');
  v := replace(pg_get_functiondef('public.admin_fin_assets_tx(uuid)'::regprocedure), E'\r', '');
  if (length(v) - length(replace(v, '''note'', e.note,', ''))) / length('''note'', e.note,') <> 3 then raise exception '財產清冊那支對不上，整份不做'; end if;
  execute replace(v, '''note'', e.note,', '''note'', e.note, ''memo'', e.memo,');

  -- ① 括號搬到備註
  update fin_entries e
     set memo = (select string_agg(m[1], '；') from regexp_matches(e.note, '（([^（）]+)）', 'g') m),
         note = btrim(regexp_replace(e.note, '（[^（）]+）', '', 'g')),
         updated_at = now(), updated_by_staff_id = v_owner
   where e.deleted_at is null and e.kind = 'capex' and e.memo is null and e.note ~ '（[^（）]+）';
  get diagnostics v_n = row_count;
  if v_n <> 20 then raise exception '開店投資搬到 % 筆（應該是 20），整份不做', v_n; end if;

  -- ③ 2025/06/03 紙杯 → 旺來昌
  select * into strict s from inv_suppliers where org_id = v_org and name = '旺來昌';
  select id into strict v_item from inv_items where org_id = v_org and name = '紙杯';
  select r.id into v_id from inv_receipts r join inv_suppliers m on m.id = r.supplier_id
   where r.org_id = v_org and r.doc_no = 'PR-S01-250603-0002' and r.received_on = date '2025-06-03' and r.total = 110 and m.name = 'MAYU 總部'
     and r.is_history and r.status = 'posted' and r.bill_id is null;
  if v_id is null then raise exception '6/3 那張進貨單對不上，整份不做'; end if;
  update inv_receipts set supplier_id = s.id, tax_mode = s.tax_mode, tax = case when s.tax_mode = 'incl' then round(total * 5 / 105.0) else 0 end where id = v_id;
  update inv_receipt_lines set item_id = v_item, note = '紙杯' where receipt_id = v_id and qty = 50 and amount = 110;
  get diagnostics v_n = row_count;
  if v_n <> 1 then raise exception '6/3 明細對到 % 行', v_n; end if;
  update fin_entries e set note = public._inv_receipt_names(e.receipt_id, e.category_code), voucher = s.voucher, updated_at = now(), updated_by_staff_id = v_owner
   where e.receipt_id = v_id and e.deleted_at is null and e.amount = 110;
  get diagnostics v_n = row_count;
  if v_n <> 1 then raise exception '6/3 費用對到 % 筆', v_n; end if;

  -- ④ 會員卡 1,000 張
  update inv_receipt_lines l set note = '會員卡 1,000 張' from inv_receipts r
   where r.id = l.receipt_id and r.org_id = v_org and r.doc_no = 'PR-S01-241228-0006' and l.note = '會員卡' and l.amount = 7000;
  get diagnostics v_n = row_count;
  if v_n <> 1 then raise exception '會員卡明細對到 % 行', v_n; end if;
  update fin_entries e set note = '會員卡 1,000 張', updated_at = now(), updated_by_staff_id = v_owner from inv_receipts r
   where r.id = e.receipt_id and r.org_id = v_org and r.doc_no = 'PR-S01-241228-0006' and e.deleted_at is null and e.note = '會員卡' and e.amount = 7000;
  get diagnostics v_n = row_count;
  if v_n <> 1 then raise exception '會員卡費用對到 % 筆', v_n; end if;

  select sum(amount), count(*) into v_s1, v_c1 from fin_entries where deleted_at is null and store_id = v_store;
  if v_s0 <> v_s1 or v_c0 <> v_c1 then raise exception '金額或筆數變了，整份不做'; end if;
end $$;

-- 驗證（單一 SELECT）
select '① 開店投資名稱沒有括號了，20 筆有備註' as 檢查,
       case when count(*) filter (where note ~ '[（）]') = 0 and count(memo) = 20 and count(*) filter (where memo is not null and btrim(note) = '') = 0 then '✅' else '🔴' end as 結果
  from fin_entries where deleted_at is null and kind = 'capex'
union all
select '② 開店投資合計 3,637,744（55 筆）', case when sum(amount) = 3637744 and count(*) = 55 then '✅' else '⚠ ' || sum(amount) || '／' || count(*) end from fin_entries where deleted_at is null and kind = 'capex'
union all
select '③ 兩支函式都會回備註、登入的人叫得動', case when count(*) = 2 and bool_and(pg_get_functiondef(p.oid) like '%''memo'', e.memo%' and has_function_privilege('authenticated', p.oid, 'execute')) then '✅' else '🔴' end
  from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('admin_fin_month_tx', 'admin_fin_assets_tx')
union all
select '④ 2025/06/03 紙杯 50 個 → 旺來昌', case when count(*) = 1 and bool_and(s.name = '旺來昌' and e.note = '紙杯 50 個' and e.amount = 110) then '✅' else '🔴' end
  from inv_receipts r join inv_suppliers s on s.id = r.supplier_id join fin_entries e on e.receipt_id = r.id and e.deleted_at is null where r.doc_no = 'PR-S01-250603-0002'
union all
select '⑤ 會員卡 1,000 張 7,000', case when count(*) = 1 and bool_and(e.note = '會員卡 1,000 張' and e.amount = 7000) then '✅' else '🔴' end
  from inv_receipts r join fin_entries e on e.receipt_id = r.id and e.deleted_at is null where r.doc_no = 'PR-S01-241228-0006'
union all
(select '⑥ 舉例', note || '　｜　' || memo from fin_entries where deleted_at is null and kind = 'capex' and memo like '%；%' limit 1)
union all
(select '⑥ 舉例', note || '　｜　' || memo from fin_entries where deleted_at is null and kind = 'capex' and note like '麻將椅 57%' limit 1);
