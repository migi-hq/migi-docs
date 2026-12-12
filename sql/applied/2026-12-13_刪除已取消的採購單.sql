/* ============================================================
   刪除已取消的採購單（2026-12-13 使用者：「新增一個可以刪除取消的按鈕」，順便刪掉測試的 PO-S01-261212-0002）

   規則：只有總部與老闆（finance.write）；只能刪「已取消」而且一張進貨單都沒掛過的。
     · 店長不能刪 —— 不然取消再刪掉，叫過什麼貨就沒人知道
     · 有收過貨的（狀態會是「結案」不是「已取消」）不能刪，進貨單還指著它
     · 單號不回收：刪掉的那一號就空著，下一張照樣往後編
   前端要叫 ⇒ 明確 grant authenticated（硬規則 2.7：新建的函式預設全關）
   ============================================================ */

create or replace function public.admin_inv_po_delete_tx(p_id uuid)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_org uuid := public.current_org_id();
  o     inv_pos%rowtype;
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
  if exists (select 1 from inv_receipts where po_id = p_id) then
    return jsonb_build_object('ok', false, 'reason', 'has_receipt', 'message', '這張採購單有進貨單，不能刪除');
  end if;
  delete from inv_po_lines where po_id = p_id;
  delete from inv_pos where id = p_id;
  return jsonb_build_object('ok', true, 'doc_no', o.doc_no);
end $function$;

revoke execute on function public.admin_inv_po_delete_tx(uuid) from public, anon;
grant  execute on function public.admin_inv_po_delete_tx(uuid) to authenticated;

/* 用老闆的身分實際跑：沒身分要擋、沒有取消的要擋、測試那一張真的刪掉。
   這裡不接例外：有任何錯就整份回滾，不會留下半套 */
do $$
declare
  v_owner uuid := (select auth_uid from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1);
  v_sent  uuid := (select id from inv_pos where doc_no = 'PO-S01-261212-0001');
  v_test  uuid := (select id from inv_pos where doc_no = 'PO-S01-261212-0002');
  a jsonb; b jsonb; c jsonb;
begin
  perform set_config('request.jwt.claims', '', true);
  a := public.admin_inv_po_delete_tx(v_test);
  perform set_config('request.jwt.claims', jsonb_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  b := public.admin_inv_po_delete_tx(v_sent);
  c := public.admin_inv_po_delete_tx(v_test);
  perform set_config('request.jwt.claims', '', true);
  perform set_config('migi.t1', coalesce(a->>'reason', '沒擋'), true);
  perform set_config('migi.t2', coalesce(b->>'reason', '沒擋'), true);
  perform set_config('migi.t3', coalesce(c->>'doc_no', c->>'reason', '沒有回傳'), true);
end $$;

select * from (values
  (1, '沒登入的人不能刪', current_setting('migi.t1', true), current_setting('migi.t1', true) = 'forbidden'),
  (2, '沒有取消的不能刪', current_setting('migi.t2', true), current_setting('migi.t2', true) = 'not_cancelled'),
  (3, '測試那一張刪掉了', current_setting('migi.t3', true),
      current_setting('migi.t3', true) = 'PO-S01-261212-0002' and not exists (select 1 from inv_pos where doc_no = 'PO-S01-261212-0002')),
  (4, '可樂那一張還在、明細 7 行', coalesce((select p.status || ' ' || (select count(*) from inv_po_lines l where l.po_id = p.id) || ' 行' from inv_pos p where p.doc_no = 'PO-S01-261212-0001'), '不見了'),
      exists (select 1 from inv_pos p where p.doc_no = 'PO-S01-261212-0001' and (select count(*) from inv_po_lines l where l.po_id = p.id) = 7)),
  (5, '登入的人叫得動、沒登入叫不動', (select proacl::text from pg_proc where proname = 'admin_inv_po_delete_tx'),
      has_function_privilege('authenticated', 'public.admin_inv_po_delete_tx(uuid)', 'execute')
      and not has_function_privilege('anon', 'public.admin_inv_po_delete_tx(uuid)', 'execute'))
) v(序, 檢查, 實際, 通過);
