-- ============================================================
-- 2026-12-15 採購單記下「什麼時候真的叫貨了、誰叫的」
--
-- 使用者：「傳到叫貨群組，pill 才顯示已叫貨」。在此之前採購單一開好（核准過）就寫「已叫貨」，其實還沒有人跟廠商講。
--
--   called_at 是空的   ⇒ 畫面寫「待叫貨」
--   傳到叫貨群組       ⇒ 叫貨小幫手傳成功那一刻自動記上（order_bot_sent_tx，Edge Function 不用改）
--   電話、自己的 LINE  ⇒ 後台按「標記已叫貨」（admin_inv_po_called_tx；按錯可以復原，已經傳進群組的不能復原）
--
-- status 的值不動（sent 照舊代表「可以收貨了」），收貨、取消、核准的規則都沒變。
-- 同一份順便重排叫貨內容（使用者：「感覺訊息黏在一起」）：門市、明細、到貨與單號分三段，中間空一行；
-- 每一樣前面一點、數量前面加 ×（「樂清柔拭紙巾300 1 箱」會看成 3001 箱）。
--
-- 舊的採購單不回填：那兩張沒有叫貨的紀錄，填了就是編的。
-- ============================================================
alter table public.inv_pos add column if not exists called_at timestamptz;
alter table public.inv_pos add column if not exists called_by_staff_id uuid references public.staff(id);
comment on column public.inv_pos.called_at is '真的跟廠商叫貨的時間（傳到叫貨群組自動記，或人按「標記已叫貨」）；空的＝還沒叫';
comment on column public.inv_pos.called_by_staff_id is '誰叫的（從登入身分取，前端不能指定）';

-- 叫貨小幫手傳成功：多記 called_at（第一次那一次；再傳一次不改）
create or replace function public.order_bot_sent_tx(p_po uuid, p_staff uuid)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare
  v_at timestamptz;
begin
  update inv_pos set line_sent_at = now(), line_sent_n = line_sent_n + 1,
                     line_sent_by_staff_id = (select id from staff where id = p_staff),
                     called_by_staff_id = case when called_at is null then (select id from staff where id = p_staff) else called_by_staff_id end,
                     called_at = coalesce(called_at, now())
   where id = p_po returning line_sent_at into v_at;
  if v_at is null then return jsonb_build_object('ok', false, 'reason', 'not_found'); end if;
  return jsonb_build_object('ok', true, 'sent_at', v_at);
end $function$;

-- 電話、自己的 LINE、現場叫的：人按一下。p_called = false 是「復原」
create or replace function public.admin_inv_po_called_tx(p_id uuid, p_called boolean default true)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare
  v_org uuid := public.current_org_id();
  o     inv_pos%rowtype;
begin
  select * into o from inv_pos where id = p_id and org_id = v_org for update;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這張採購單');
  end if;
  if not public._inv_can(o.store_id) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與這間店的店長可以標記叫貨');
  end if;
  if o.status not in ('sent', 'partial') then
    return jsonb_build_object('ok', false, 'reason', 'bad_status', 'message', '等老闆核准或已經結束的採購單不能標記叫貨');
  end if;
  if p_called then
    update inv_pos set called_at = now(), called_by_staff_id = (select staff_id from public.current_staff())
     where id = o.id and called_at is null;
  else
    if o.line_sent_at is not null then
      return jsonb_build_object('ok', false, 'reason', 'already_sent', 'message', '已經傳到叫貨群組了，不能改回待叫貨');
    end if;
    update inv_pos set called_at = null, called_by_staff_id = null where id = o.id;
  end if;
  return jsonb_build_object('ok', true);
end $function$;
grant execute on function public.admin_inv_po_called_tx(uuid, boolean) to authenticated;

-- 清單：多回 called_at
create or replace function public.admin_inv_pos_tx(p_store uuid, p_from date, p_to date)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $function$
declare
  v_org uuid := public.current_org_id();
begin
  if not public._inv_can(p_store) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與這間店的店長可以查看採購單');
  end if;
  if p_from is null or p_to is null or p_from > p_to then
    return jsonb_build_object('ok', false, 'reason', 'bad_range', 'message', '期間的起日要在訖日之前');
  end if;
  -- 還沒結束的（等核准、待叫貨、已叫貨、部分到貨）不管日期都列；結束的照期間
  return jsonb_build_object('ok', true, 'pos', (
    select coalesce(jsonb_agg(jsonb_build_object(
             'id', o.id, 'doc_no', o.doc_no, 'ordered_on', o.ordered_on, 'expected_on', o.expected_on,
             'supplier_id', o.supplier_id, 'supplier', p.name, 'total', o.total, 'est_total', o.est_total, 'status', o.status, 'note', o.note,
             'called_at', o.called_at,
             'by_name', s.name, 'approved_by', a.name,
             'summary', (select string_agg(coalesce(i.name, l.note, '費用'), '、' order by l.line_no)
                           from inv_po_lines l left join inv_items i on i.id = l.item_id where l.po_id = o.id))
           order by case o.status when 'pending' then 0 when 'sent' then 1 when 'partial' then 2 else 3 end,
                    o.ordered_on desc, o.created_at desc), '[]'::jsonb)
      from inv_pos o
      join inv_suppliers p on p.id = o.supplier_id
      left join staff s on s.id = o.created_by_staff_id
      left join staff a on a.id = o.approved_by_staff_id
     where o.org_id = v_org and o.store_id = p_store
       and (o.status in ('pending', 'sent', 'partial') or o.ordered_on between p_from and p_to)));
end $function$;

-- 一張採購單：多回 called_at、called_by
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
                             'ordered_on', o.ordered_on, 'expected_on', o.expected_on, 'note', o.note, 'total', o.total,
                             'status', o.status, 'by_name', (select name from staff where id = o.created_by_staff_id),
                             'approved_by', (select name from staff where id = o.approved_by_staff_id), 'approved_at', o.approved_at,
                             'called_at', o.called_at, 'called_by', (select name from staff where id = o.called_by_staff_id),
                             'ended_by', (select name from staff where id = o.ended_by_staff_id), 'ended_at', o.ended_at,
                             'end_reason', o.end_reason, 'created_at', o.created_at,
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

-- 叫貨內容（傳到群組、LINE 叫貨、複製給廠商三個都用這一份）
create or replace function public._inv_po_order_text(p_id uuid)
returns text language plpgsql stable security definer set search_path to 'public' as $function$
declare
  o      inv_pos%rowtype;
  v      text;
  v_cust text;
  v_tail text := '';
  l      record;
  q      numeric;
  t      text;
  nl     constant text := chr(10);
begin
  select * into o from inv_pos where id = p_id;
  if not found then return null; end if;
  v := '【叫貨】' || coalesce((select name from stores where id = o.store_id), '') || ' '
       || extract(month from o.ordered_on)::int || '/' || extract(day from o.ordered_on)::int;
  -- 客戶編號：廠商給這間店的，對方靠它查
  v_cust := nullif(btrim(coalesce((select customer_nos ->> o.store_id::text from inv_suppliers where id = o.supplier_id), '')), '');
  if v_cust is not null then v := v || nl || '客戶編號 ' || v_cust; end if;
  v := v || nl;                                  -- 空一行再開始列明細
  for l in
    select pl.item_id, pl.qty, pl.buy_qty, pl.free_qty, pl.note, i.name, i.unit, i.buy_unit, i.buy_ratio
      from inv_po_lines pl left join inv_items i on i.id = pl.item_id
     where pl.po_id = o.id order by pl.line_no
  loop
    if l.item_id is null then
      t := nullif(btrim(coalesce(l.note, '')), '');
    else
      q := l.qty - coalesce(l.free_qty, 0);   -- 寫給廠商的是買的數量，送的另外括號寫
      -- 當初用整箱打的、而且剛好整箱 ⇒ 寫幾箱；不然寫幾個
      if coalesce(l.buy_qty, 0) <> 0 and coalesce(l.buy_ratio, 0) > 0 and mod(q, l.buy_ratio) = 0 then
        t := l.name || ' × ' || public._inv_po_qty(q / l.buy_ratio) || ' ' || coalesce(l.buy_unit, '');
      else
        t := l.name || ' × ' || public._inv_po_qty(q) || ' ' || coalesce(l.unit, '');
      end if;
      t := rtrim(t);
      if coalesce(l.free_qty, 0) > 0 then
        t := t || '（送 ' || public._inv_po_qty(l.free_qty) || ' ' || coalesce(l.unit, '') || '）';
      end if;
    end if;
    if t is not null then v := v || nl || '・' || t; end if;
  end loop;
  if o.expected_on is not null then
    v_tail := v_tail || nl || '希望 ' || extract(month from o.expected_on)::int || '/' || extract(day from o.expected_on)::int || ' 到貨';
  end if;
  if nullif(btrim(coalesce(o.note, '')), '') is not null then v_tail := v_tail || nl || btrim(o.note); end if;
  return v || nl || v_tail || nl || '單號 ' || o.doc_no;
end $function$;

-- 驗證
select
  case when (select count(*) from information_schema.columns where table_schema = 'public' and table_name = 'inv_pos'
              and column_name in ('called_at', 'called_by_staff_id')) = 2 then '✅' else '🔴' end || ' 採購單多了叫貨時間與誰叫的'  as "① 欄位",
  case when (select count(*) from pg_proc where pronamespace = 'public'::regnamespace
              and proname in ('order_bot_sent_tx', 'admin_inv_po_called_tx', 'admin_inv_pos_tx', 'admin_inv_po_tx')) = 4
       then '✅' else '🔴' end || ' 四支函式各只有一個版本'  as "② 版本",
  case when has_function_privilege('authenticated', 'public.admin_inv_po_called_tx(uuid, boolean)', 'execute')
        and not has_function_privilege('anon', 'public.admin_inv_po_called_tx(uuid, boolean)', 'execute')
        and has_function_privilege('authenticated', 'public.admin_inv_pos_tx(uuid, date, date)', 'execute')
        and has_function_privilege('authenticated', 'public.admin_inv_po_tx(uuid)', 'execute')
        and has_function_privilege('service_role', 'public.order_bot_sent_tx(uuid, uuid)', 'execute')
        and not has_function_privilege('authenticated', 'public.order_bot_sent_tx(uuid, uuid)', 'execute')
       then '✅' else '🔴' end || ' 登入的人能標記，沒登入的不行；記傳送那支只有系統能叫'  as "③ 權限",
  (select count(*) from inv_pos where called_at is null) || ' 張採購單還沒有叫貨紀錄（舊的不回填）'  as "④ 現況",
  coalesce((select public._inv_po_order_text(id) from inv_pos where doc_no = 'PO-S01-261215-0001'), '（找不到樂清那張採購單）')  as "⑤ 樂清那張的叫貨內容";
