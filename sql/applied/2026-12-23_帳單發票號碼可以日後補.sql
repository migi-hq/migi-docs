-- 月結帳單：沒有發票號碼也能先登記，之後再補（2026-12-23 使用者：「我要可以日後補上」）
--   admin_inv_bill_save_tx      拿掉「這家會給統一發票，請填發票號碼」那道擋牆，其他檢查不變
--   admin_inv_bill_invoice_tx   新的：補上或改掉帳單的發票號碼；帳單裡的進貨單與費用的憑證跟著改；同一家同一個號碼已經登記過照樣擋
--   付過款的帳單也能補（常常是先付款、發票後到）；取消的不行。只有總部與執行長能用
do $$
declare
  v_def text := replace(pg_get_functiondef('public.admin_inv_bill_save_tx(uuid,uuid,uuid[],text,bigint,date,text)'::regprocedure), E'\r', '');
  v_old text := E'  if v_no is null and s.voucher = ''invoice'' then\n    return jsonb_build_object(''ok'', false, ''reason'', ''need_invoice'', ''message'', ''這家會給統一發票，請填發票號碼'');\n  end if;\n';
begin
  if (length(v_def) - length(replace(v_def, v_old, ''))) <> length(v_old) then raise exception '登記帳單那支跟查到的不一樣，沒有改'; end if;
  execute replace(v_def, v_old, '');
end $$;

create or replace function public.admin_inv_bill_invoice_tx(p_id uuid, p_invoice_no text)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare
  v_org   uuid := public.current_org_id();
  v_staff uuid := (select staff_id from public.current_staff());
  v_no    text := nullif(upper(btrim(coalesce(p_invoice_no, ''))), '');
  b       inv_bills%rowtype;
begin
  if not coalesce(public.can('finance.write'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長可以補發票號碼');
  end if;
  select * into b from inv_bills where id = p_id and org_id = v_org for update;
  if not found or b.status = 'cancelled' then
    return jsonb_build_object('ok', false, 'reason', 'stale', 'message', '這張帳單已經取消了，請重新整理');
  end if;
  if char_length(v_no) > 30 then
    return jsonb_build_object('ok', false, 'reason', 'too_long', 'message', '發票號碼最多 30 個字');
  end if;
  if v_no is not null and exists (select 1 from inv_bills x where x.org_id = v_org and x.supplier_id = b.supplier_id and x.id <> p_id and x.invoice_no = v_no and x.status <> 'cancelled') then
    return jsonb_build_object('ok', false, 'reason', 'dup_invoice', 'message', '這個發票號碼已經登記在這家的另一張帳單了');
  end if;
  update inv_bills set invoice_no = v_no, updated_by_staff_id = v_staff, updated_at = now() where id = p_id;
  perform public._inv_set_invoice((select array_agg(id) from inv_receipts where bill_id = p_id), v_no, v_staff);
  return jsonb_build_object('ok', true, 'invoice_no', v_no);
end $function$;
revoke execute on function public.admin_inv_bill_invoice_tx(uuid, text) from public, anon;
grant  execute on function public.admin_inv_bill_invoice_tx(uuid, text) to authenticated;

-- 驗證（單一 SELECT）
select '① 登記帳單不再擋沒有發票號碼' as 檢查, case when count(*) = 1 and bool_and(pg_get_functiondef(p.oid) not like '%need_invoice%' and pg_get_functiondef(p.oid) like '%dup_invoice%' and has_function_privilege('authenticated', p.oid, 'execute')) then '✅' else '🔴' end as 結果
  from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'admin_inv_bill_save_tx'
union all
select '② 補號碼那支建好了，登入的人叫得動、沒登入叫不到', case when count(*) = 1 and bool_and(p.prosecdef and has_function_privilege('authenticated', p.oid, 'execute') and not has_function_privilege('anon', p.oid, 'execute')) then '✅' else '🔴' end
  from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'admin_inv_bill_invoice_tx'
union all
select '③ 沒有店員身分會被擋下', case when public.admin_inv_bill_invoice_tx(gen_random_uuid(), 'AB12345678') ->> 'reason' = 'forbidden' then '✅' else '🔴' end;
