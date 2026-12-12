/* ============================================================
   刪除作廢的進貨單（2026-12-13 使用者：「作廢的也要能刪除」，跟刪除已取消的採購單同一套）

   規則：只有總部與老闆（finance.write）；只能刪「已作廢」的。
     · 進貨單、明細、那幾筆已經刪掉的每月費用一起拿掉
     · 庫存異動紀錄（inv_moves）留著：那張表只增不改，入庫 +1、作廢 −1 加起來是 0，庫存不會變
     · 單號不回收
   順便改採購單那支的提示：被作廢的進貨單卡住時，說清楚要先刪哪一張
   ============================================================ */

create or replace function public.admin_inv_receipt_delete_tx(p_id uuid)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_org uuid := public.current_org_id();
  r     inv_receipts%rowtype;
begin
  if not coalesce(public.can('finance.write'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與老闆可以刪除進貨單');
  end if;
  select * into r from inv_receipts where id = p_id and org_id = v_org for update;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這張進貨單（可能已經刪掉了）');
  end if;
  if r.status <> 'void' then
    return jsonb_build_object('ok', false, 'reason', 'not_void', 'message', '只有已作廢的進貨單可以刪除');
  end if;
  delete from inv_receipt_lines where receipt_id = p_id;   -- 先刪明細：它的 fin_entry_id 指著費用那一筆
  delete from fin_entries where receipt_id = p_id and deleted_at is not null;
  delete from inv_receipts where id = p_id;
  return jsonb_build_object('ok', true, 'doc_no', r.doc_no);
end $function$;

revoke execute on function public.admin_inv_receipt_delete_tx(uuid) from public, anon;
grant  execute on function public.admin_inv_receipt_delete_tx(uuid) to authenticated;

create or replace function public.admin_inv_po_delete_tx(p_id uuid)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_org uuid := public.current_org_id();
  o     inv_pos%rowtype;
  v_r   text;
begin
  if not coalesce(public.can('finance.write'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與老闆可以刪除採購單');
  end if;
  select * into o from inv_pos where id = p_id and org_id = v_org for update;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這張採購單（可能已經刪掉了）');
  end if;
  if o.status <> 'cancelled' then
    return jsonb_build_object('ok', false, 'reason', 'not_cancelled', 'message', '只有已取消的採購單可以刪除');
  end if;
  select string_agg(doc_no, '、' order by doc_no) into v_r from inv_receipts where po_id = p_id;
  if v_r is not null then
    return jsonb_build_object('ok', false, 'reason', 'has_receipt', 'message', '先刪除作廢的進貨單 ' || v_r);
  end if;
  delete from inv_po_lines where po_id = p_id;
  delete from inv_pos where id = p_id;
  return jsonb_build_object('ok', true, 'doc_no', o.doc_no);
end $function$;

/* 用老闆的身分實際刪一次那張作廢的，量完整段退回（真正要刪，到後台按按鈕） */
do $$
declare
  v_owner uuid := (select auth_uid from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1);
  v_void  uuid := (select id from inv_receipts where status = 'void' order by created_at desc limit 1);
  v_post  uuid := (select id from inv_receipts where status = 'posted' order by created_at desc limit 1);
  v_q0 numeric := (select sum(qty) from inv_moves);
  t1 text := '⚪ 沒有樣本'; t2 text := '⚪ 沒有樣本'; t3 text := '⚪ 沒有樣本'; t4 text := '⚪ 沒有樣本';
  j jsonb;
begin
  begin
    perform set_config('request.jwt.claims', '', true);
    t1 := coalesce(public.admin_inv_receipt_delete_tx(v_void)->>'reason', '沒擋');
    perform set_config('request.jwt.claims', jsonb_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
    t2 := coalesce(public.admin_inv_receipt_delete_tx(v_post)->>'reason', '沒擋');
    j  := public.admin_inv_receipt_delete_tx(v_void);
    t3 := coalesce(j->>'doc_no', j->>'reason', '沒有回傳');
    t4 := '進貨單 ' || (select count(*) from inv_receipts where id = v_void) || '、明細 ' || (select count(*) from inv_receipt_lines where receipt_id = v_void)
          || '、費用 ' || (select count(*) from fin_entries where receipt_id = v_void) || '、庫存變動 ' || trim_scale((select sum(qty) from inv_moves) - v_q0);
    raise exception 'migi_rollback';
  exception when others then
    if sqlerrm <> 'migi_rollback' then t4 := '🔴 ' || sqlerrm; end if;
  end;
  perform set_config('request.jwt.claims', '', true);
  perform set_config('migi.t1', t1, true); perform set_config('migi.t2', t2, true);
  perform set_config('migi.t3', t3, true); perform set_config('migi.t4', t4, true);
end $$;

select * from (values
  (1, '沒登入的人不能刪', current_setting('migi.t1', true), current_setting('migi.t1', true) = 'forbidden'),
  (2, '沒有作廢的不能刪', current_setting('migi.t2', true), current_setting('migi.t2', true) = 'not_void'),
  (3, '作廢的刪得掉（試完退回）', current_setting('migi.t3', true), current_setting('migi.t3', true) like 'PR-%'),
  (4, '刪乾淨而且庫存沒變', current_setting('migi.t4', true), current_setting('migi.t4', true) = '進貨單 0、明細 0、費用 0、庫存變動 0'),
  (5, '登入的人叫得動、沒登入叫不動', (select proacl::text from pg_proc where proname = 'admin_inv_receipt_delete_tx'),
      has_function_privilege('authenticated', 'public.admin_inv_receipt_delete_tx(uuid)', 'execute')
      and not has_function_privilege('anon', 'public.admin_inv_receipt_delete_tx(uuid)', 'execute'))
) v(序, 檢查, 實際, 通過);
