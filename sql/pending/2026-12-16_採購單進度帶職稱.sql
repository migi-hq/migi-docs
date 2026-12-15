-- ============================================================
-- 2026-12-16 採購單進度：每一關那個人的職稱
--
-- 使用者：「右邊流程，名字左邊加頭銜」。只多回一格 roles（開單、核准、叫貨、結束、最後修改的人各是什麼職稱），其他不變。
-- ============================================================
create or replace function public.admin_inv_po_tx(p_id uuid)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $function$
declare
  v_org uuid := public.current_org_id();
  o     inv_pos%rowtype;
begin
  select * into o from inv_pos where id = p_id and org_id = v_org;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這張採購單');
  end if;
  if not public._inv_can(o.store_id) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與這間店的店長可以查看採購單');
  end if;
  return jsonb_build_object('ok', true,
    'can_approve', public.can('finance.write'),
    'po', jsonb_build_object('id', o.id, 'doc_no', o.doc_no, 'store_id', o.store_id, 'supplier_id', o.supplier_id,
                             'supplier', (select name from inv_suppliers where id = o.supplier_id),
                             'supplier_phone', (select phone from inv_suppliers where id = o.supplier_id),
                             'ordered_on', o.ordered_on,
                             'expected_on', o.expected_on, 'expected_hour', o.expected_hour, 'note', o.note, 'total', o.total,
                             'status', o.status, 'by_name', (select name from staff where id = o.created_by_staff_id),
                             'approved_by', (select name from staff where id = o.approved_by_staff_id), 'approved_at', o.approved_at,
                             -- 能不能改：跟 admin_inv_po_save_tx 的擋牆同一個條件
                             'can_edit', o.status in ('pending', 'sent') and o.called_at is null and o.line_sent_at is null
                                         and not exists (select 1 from inv_receipts r where r.po_id = o.id),
                             'edited_at', o.edited_at, 'edited_by', (select name from staff where id = o.edited_by_staff_id),
                             'called_at', o.called_at, 'called_by', (select name from staff where id = o.called_by_staff_id),
                             'ended_by', (select name from staff where id = o.ended_by_staff_id), 'ended_at', o.ended_at,
                             'end_reason', o.end_reason, 'created_at', o.created_at,
                             -- 每一關那個人的職稱（2026-12-16 使用者：「名字左邊加頭銜」）；中文由畫面翻，跟「店員」頁同一份
                             'roles', (select jsonb_object_agg(k, s.role) from (values ('by', o.created_by_staff_id), ('approved', o.approved_by_staff_id),
                                         ('called', o.called_by_staff_id), ('ended', o.ended_by_staff_id), ('edited', o.edited_by_staff_id)) v(k, sid)
                                       join staff s on s.id = v.sid),
                             'est_total', o.est_total, 'raise_note', o.raise_note,
                             'raised_by', (select name from staff where id = o.raised_by_staff_id), 'raised_at', o.raised_at),
    'lines', (select coalesce(jsonb_agg(jsonb_build_object('id', l.id, 'line_no', l.line_no, 'kind', l.kind, 'item_id', l.item_id,
                                                          'item', i.name, 'unit', i.unit, 'buy_unit', i.buy_unit, 'buy_ratio', i.buy_ratio,
                                                          'qty', l.qty, 'free_qty', l.free_qty, 'buy_qty', l.buy_qty, 'amount', l.amount,
                                                          'category_code', l.category_code, 'category', c.label, 'note', l.note,
                                                          'received_qty', l.received_qty) order by l.line_no), '[]'::jsonb)
                from inv_po_lines l left join inv_items i on i.id = l.item_id join fin_categories c on c.code = l.category_code
               where l.po_id = o.id),
    'receipts', (select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'doc_no', r.doc_no, 'date', r.received_on,
                                                             'total', r.total, 'status', r.status) order by r.received_on, r.created_at), '[]'::jsonb)
                   from inv_receipts r where r.po_id = o.id));
end $function$;

-- 驗證
select
  case when (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname = 'admin_inv_po_tx') = 1
        and has_function_privilege('authenticated', 'public.admin_inv_po_tx(uuid)', 'execute')
        and not has_function_privilege('anon', 'public.admin_inv_po_tx(uuid)', 'execute')
        and (select pg_get_functiondef('public.admin_inv_po_tx'::regproc) ~ 'jsonb_object_agg')
       then '✅' else '🔴' end || ' 採購單會多回每一關的職稱，只有登入的人能看'  as "結果";
