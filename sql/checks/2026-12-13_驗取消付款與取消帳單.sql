/* 補驗「應付與付款排程」第 9 項（2026-12-13）：取消付款 → 取消帳單 → 進貨單回到還沒收到發票 → 又可以作廢。
   原本那一項紅了，是因為把「取消」和「查取消後的結果」寫在同一句 —— 一句 SQL 看到的是它開始執行時的資料，看不到自己叫的函式剛改的。
   這裡一步一句。全部在子交易裡做完退掉，不留資料 */
do $$
declare
  v_s uuid := '22222222-2222-2222-2222-222222222222';
  t   date := (now() at time zone 'Asia/Taipei')::date;
  j jsonb; v_sup uuid; r1 uuid; b uuid; m text := ''; v_no text; v_bill uuid; v_vch text; v_st text;
begin
  begin
    perform set_config('request.jwt.claims', jsonb_build_object('sub', (select auth_uid from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1), 'role', 'authenticated')::text, true);
    j := public.admin_inv_supplier_save_tx(null, '{"name":"測試月結行","pay_terms":"monthly","close_day":31,"pay_month":1,"pay_day":10,"voucher":"invoice","pay_methods":["transfer"]}');
    v_sup := (j->>'id')::uuid;
    j := public.admin_inv_receipt_post_tx(v_s, v_sup, t, null, null, '[{"kind":"expense","category_code":"ops_clean_sup","amount":1000,"note":"測試衛生紙"}]');
    r1 := (j->>'id')::uuid;
    j := public.admin_inv_bill_save_tx(v_s, v_sup, array[r1], 'zz11223344', 1000, t + 20);
    b := (j->>'id')::uuid;
    j := public.admin_inv_bill_pay_tx(jsonb_build_array(jsonb_build_object('id', b, 'method', 'transfer')), t);

    j := public.admin_inv_bill_unpay_tx(b);
    select status into v_st from inv_bills where id = b;
    m := m || case when (j->>'ok')::boolean and v_st = 'open' then '✅' else '🔴 ' || j::text end || ' 取消付款 → 回到還沒付' || E'\n';

    j := public.admin_inv_bill_cancel_tx(b);
    select invoice_no, bill_id into v_no, v_bill from inv_receipts where id = r1;
    select max(voucher) into v_vch from fin_entries where receipt_id = r1 and deleted_at is null;
    m := m || case when (j->>'ok')::boolean and v_no is null and v_bill is null and v_vch is null then '✅' else '🔴 ' || j::text || ' 號碼 ' || coalesce(v_no, '空') end
           || ' 取消帳單 → 進貨單的號碼與帳單都清掉、每月費用的憑證也還原' || E'\n';

    j := public.admin_inv_payables_tx(v_s);
    m := m || case when exists (select 1 from jsonb_array_elements(j->'unbilled') x where x->>'supplier_id' = v_sup::text) then '✅' else '🔴' end || ' 回到「還沒收到發票」' || E'\n';

    j := public.admin_inv_receipt_void_tx(r1, '測試');
    m := m || case when (j->>'ok')::boolean then '✅' else '🔴 ' || j::text end || ' 進貨單又可以作廢' || E'\n';
    raise exception 'migi_rollback';
  exception when others then
    perform set_config('request.jwt.claims', '', true);
    perform set_config('migi.a', m || case when sqlerrm = 'migi_rollback' then '（測試資料都退掉了）' else '🔴 中途出錯：' || sqlerrm end, true);
  end;
end $$;
select current_setting('migi.a', true) as 結果,
       (length(current_setting('migi.a', true)) - length(replace(current_setting('migi.a', true), '✅', ''))) = 4 and current_setting('migi.a', true) not like '%🔴%' as 通過;
