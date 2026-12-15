-- ============================================================
-- 2026-12-15 採購單的叫貨日、希望到貨日加「幾點」（畫面上「預計到貨」同日改名「希望到貨日」）
--
-- 使用者：「叫貨日跟預計到貨日，新增每小時，然後出現在複製廠商與傳到群組的訊息」。
--   inv_pos.ordered_hour、expected_hour：0～23，空的＝沒指定（舊單都是空的，訊息照舊只寫日期）
--   訊息：【叫貨】MAYU 高雄自由店 12/15 14:00 …… 希望 12/17 10:00 到貨
--
-- 開單那支多兩個參數（有預設值）⇒ 先刪舊的再建，不然會有兩個版本；刪掉會連授權一起丟，所以下面補回。
-- 現在線上那一版前端沒送這兩個，照舊可以開單。
-- ============================================================
drop function if exists public.admin_inv_po_save_tx(uuid, uuid, date, date, text, jsonb);

alter table public.inv_pos add column if not exists ordered_hour smallint check (ordered_hour between 0 and 23);
alter table public.inv_pos add column if not exists expected_hour smallint check (expected_hour between 0 and 23);
comment on column public.inv_pos.ordered_hour is '叫貨日的幾點（0～23）；空的＝沒指定';
comment on column public.inv_pos.expected_hour is '希望幾點到貨（0～23）；空的＝沒指定';

create function public.admin_inv_po_save_tx(p_store uuid, p_supplier uuid, p_ordered date, p_expected date, p_note text, p_lines jsonb,
                                            p_ordered_hour int default null, p_expected_hour int default null)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare
  v_org    uuid := public.current_org_id();
  v_staff  uuid := (select staff_id from public.current_staff());
  v_today  date := (now() at time zone 'Asia/Taipei')::date;
  v_limit  bigint := (select inv_po_approval_limit from orgs where id = public.current_org_id());
  v_id     uuid;
  v_no     text;
  v_total  bigint := 0;
  v_n      int := 0;
  l        jsonb;
  it       inv_items%rowtype;
  v_kind   text;
  v_qty    numeric;
  v_buy    numeric;
  v_amtn   numeric;
  v_chk    jsonb;
  v_item   uuid;
  v_status text;
  v_est    numeric := 0;   -- 比門檻用的估計：沒填金額的品項用這間店的平均成本 × 數量估（不然空著就永遠不用核准）
begin
  if not public._inv_can(p_store) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與這間店的店長可以開採購單');
  end if;
  if not exists (select 1 from stores where id = p_store and org_id = v_org and deleted_at is null) then
    return jsonb_build_object('ok', false, 'reason', 'bad_store', 'message', '找不到這間門市');
  end if;
  if not exists (select 1 from inv_suppliers where id = p_supplier and org_id = v_org and is_active) then
    return jsonb_build_object('ok', false, 'reason', 'bad_supplier', 'message', '請選供應商');
  end if;
  if p_ordered is null or p_ordered > v_today or p_ordered < v_today - 60 then
    return jsonb_build_object('ok', false, 'reason', 'bad_date', 'message', '叫貨日不對');
  end if;
  if p_expected is not null and p_expected < p_ordered then
    return jsonb_build_object('ok', false, 'reason', 'bad_expected', 'message', '希望到貨日不能比叫貨日早');
  end if;
  if coalesce(p_ordered_hour, 0) not between 0 and 23 or coalesce(p_expected_hour, 0) not between 0 and 23 then
    return jsonb_build_object('ok', false, 'reason', 'bad_hour', 'message', '時間要在 0 點到 23 點之間');
  end if;
  if p_expected_hour is not null and p_expected is null then
    return jsonb_build_object('ok', false, 'reason', 'bad_hour', 'message', '請先選希望到貨的日期');
  end if;
  if p_expected = p_ordered and p_expected_hour < p_ordered_hour then
    return jsonb_build_object('ok', false, 'reason', 'bad_expected', 'message', '希望到貨的時間不能比叫貨早');
  end if;
  if p_lines is null or jsonb_typeof(p_lines) <> 'array' or jsonb_array_length(p_lines) = 0 then
    return jsonb_build_object('ok', false, 'reason', 'no_lines', 'message', '至少要有一行');
  end if;
  if jsonb_array_length(p_lines) > 60 then
    return jsonb_build_object('ok', false, 'reason', 'too_many', 'message', '一張採購單最多 60 行');
  end if;
  for l in select * from jsonb_array_elements(p_lines) loop
    v_n := v_n + 1;
    v_kind := l->>'kind';
    v_amtn := coalesce(nullif(l->>'amount', '')::numeric, 0);
    if v_amtn < 0 or v_amtn <> round(v_amtn) then
      return jsonb_build_object('ok', false, 'reason', 'bad_amount', 'message', '第 ' || v_n || ' 行：預估金額要是整數');
    end if;
    if v_kind = 'item' then
      select * into it from inv_items where id = nullif(l->>'item_id', '')::uuid and org_id = v_org and is_active and is_stock;
      if not found then
        return jsonb_build_object('ok', false, 'reason', 'bad_item', 'message', '第 ' || v_n || ' 行：找不到這個品項（或已停用）');
      end if;
      v_buy := nullif(l->>'buy_qty', '')::numeric;
      v_qty := case when v_buy is not null and it.buy_ratio is not null then v_buy * it.buy_ratio else nullif(l->>'qty', '')::numeric end;
      if v_qty is null or v_qty <= 0 then
        return jsonb_build_object('ok', false, 'reason', 'bad_qty', 'message', '第 ' || v_n || ' 行：「' || it.name || '」的數量要大於 0');
      end if;
      if coalesce(nullif(l->>'free', '')::numeric, 0) < 0 then
        return jsonb_build_object('ok', false, 'reason', 'bad_free', 'message', '第 ' || v_n || ' 行：送的數量不能是負的');
      end if;
    elsif v_kind = 'expense' then
      if not exists (select 1 from fin_categories c where c.code = l->>'category_code' and c.kind = 'expense' and not c.is_group and c.is_active) then
        return jsonb_build_object('ok', false, 'reason', 'bad_category', 'message', '第 ' || v_n || ' 行：請選費用細項');
      end if;
      if char_length(btrim(coalesce(l->>'note', ''))) = 0 then
        return jsonb_build_object('ok', false, 'reason', 'bad_note', 'message', '第 ' || v_n || ' 行：寫一下要叫什麼（例：雞蛋）');
      end if;
      v_chk := public._inv_misc_check(v_org, l, v_n);
      if v_chk is not null then return v_chk; end if;
    else
      return jsonb_build_object('ok', false, 'reason', 'bad_kind', 'message', '第 ' || v_n || ' 行：不認得的種類');
    end if;
    v_total := v_total + v_amtn;
    v_est := v_est + case when v_amtn > 0 or v_kind <> 'item' then v_amtn
                          else coalesce((select avg_cost from inv_store_items where store_id = p_store and item_id = it.id), 0) * v_qty end;
  end loop;

  v_status := case when not public.can('finance.write') and v_est > v_limit then 'pending' else 'sent' end;
  v_no := public.next_doc_no(v_org, p_store, 'po');
  insert into inv_pos (org_id, store_id, doc_no, supplier_id, ordered_on, ordered_hour, expected_on, expected_hour, note, total, est_total, status, created_by_staff_id,
                       approved_by_staff_id, approved_at)
  values (v_org, p_store, v_no, p_supplier, p_ordered, p_ordered_hour, p_expected, p_expected_hour, nullif(left(btrim(coalesce(p_note, '')), 200), ''), v_total, round(v_est), v_status, v_staff,
          case when v_status = 'sent' and public.can('finance.write') then v_staff end, case when v_status = 'sent' and public.can('finance.write') then now() end)
  returning id into v_id;

  v_n := 0;
  for l in select * from jsonb_array_elements(p_lines) loop
    v_n := v_n + 1;
    v_kind := l->>'kind';
    if v_kind = 'item' then
      select * into it from inv_items where id = (l->>'item_id')::uuid;
      v_buy := case when it.buy_ratio is not null then nullif(l->>'buy_qty', '')::numeric end;
      v_qty := case when v_buy is not null then v_buy * it.buy_ratio else (l->>'qty')::numeric end;
      insert into inv_po_lines (org_id, po_id, line_no, kind, item_id, free_qty, qty, buy_qty, amount, category_code, note)
      values (v_org, v_id, v_n, 'item', it.id, coalesce(nullif(l->>'free', '')::numeric, 0), v_qty + coalesce(nullif(l->>'free', '')::numeric, 0), v_buy, coalesce(nullif(l->>'amount', '')::numeric, 0), it.cost_category,
              nullif(left(btrim(coalesce(l->>'note', '')), 100), ''));
    else
      v_item := public._inv_misc_item(v_org, v_staff, l);
      insert into inv_po_lines (org_id, po_id, line_no, kind, item_id, qty, amount, category_code, note)
      values (v_org, v_id, v_n, 'expense', v_item, case when v_item is not null then (l->>'qty')::numeric else 1 end, coalesce(nullif(l->>'amount', '')::numeric, 0), l->>'category_code',
              nullif(left(btrim(coalesce(l->>'note', '')), 100), ''));
    end if;
  end loop;
  return jsonb_build_object('ok', true, 'id', v_id, 'doc_no', v_no, 'status', v_status, 'total', v_total, 'estimate', round(v_est), 'limit', v_limit);
end $function$;
grant execute on function public.admin_inv_po_save_tx(uuid, uuid, date, date, text, jsonb, int, int) to authenticated;

-- 一張採購單：多回兩個鐘點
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
                             'ordered_on', o.ordered_on, 'ordered_hour', o.ordered_hour,
                             'expected_on', o.expected_on, 'expected_hour', o.expected_hour, 'note', o.note, 'total', o.total,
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

-- 叫貨內容：日期後面接幾點（沒指定就只寫日期）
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
       || extract(month from o.ordered_on)::int || '/' || extract(day from o.ordered_on)::int
       || case when o.ordered_hour is null then '' else ' ' || lpad(o.ordered_hour::text, 2, '0') || ':00' end;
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
    v_tail := v_tail || nl || '希望 ' || extract(month from o.expected_on)::int || '/' || extract(day from o.expected_on)::int
              || case when o.expected_hour is null then '' else ' ' || lpad(o.expected_hour::text, 2, '0') || ':00' end || ' 到貨';
  end if;
  if nullif(btrim(coalesce(o.note, '')), '') is not null then v_tail := v_tail || nl || btrim(o.note); end if;
  return v || nl || v_tail || nl || '單號 ' || o.doc_no;
end $function$;

-- 驗證
select
  case when (select count(*) from information_schema.columns where table_schema = 'public' and table_name = 'inv_pos'
              and column_name in ('ordered_hour', 'expected_hour')) = 2 then '✅' else '🔴' end || ' 採購單多了叫貨與到貨的鐘點'  as "① 欄位",
  case when (select count(*) from pg_proc where pronamespace = 'public'::regnamespace
              and proname in ('admin_inv_po_save_tx', 'admin_inv_po_tx', '_inv_po_order_text')) = 3
       then '✅' else '🔴' end || ' 三支函式各只有一個版本'  as "② 版本",
  case when has_function_privilege('authenticated', 'public.admin_inv_po_save_tx(uuid, uuid, date, date, text, jsonb, int, int)', 'execute')
        and not has_function_privilege('anon', 'public.admin_inv_po_save_tx(uuid, uuid, date, date, text, jsonb, int, int)', 'execute')
        and has_function_privilege('authenticated', 'public.admin_inv_po_tx(uuid)', 'execute')
        and not has_function_privilege('authenticated', 'public._inv_po_order_text(uuid)', 'execute')
       then '✅' else '🔴' end || ' 登入的人能開單，沒登入的不行'  as "③ 權限",
  coalesce((select public._inv_po_order_text(id) from inv_pos where doc_no = 'PO-S01-261215-0001'), '（找不到樂清那張採購單）')  as "④ 舊單沒有鐘點，內容照舊";
