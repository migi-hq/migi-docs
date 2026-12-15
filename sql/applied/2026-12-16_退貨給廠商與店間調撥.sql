-- ============================================================
-- 2026-12-16 進銷存：退貨給廠商、調撥到別店
--
-- 使用者 12-16 定的規則：
--   退貨   廠商退現金或匯款（不做抵下次貨款、不做換貨）；店長可以自己退，老闆看得到紀錄
--   調撥   對方按「收到」才加庫存，中間是運送中；貨的進貨成本跟著貨走
--
-- 退貨（inv_returns）：從那張進貨單退，一行退幾個、廠商實際退多少錢。
--   登記當下：庫存扣掉（return_supplier）、每月費用那個月減掉退款（一個費用細項一筆負的，來源 return）
--   退的數量不能超過「買的 − 已經退的」；退款不能超過當初付的。廠商不退錢的不是退貨，是損耗
--   匯款還沒到的先記「等退款」，收到再按一次
--   補登的歷史進貨（is_history）沒有動過庫存，不能從它退
-- 調撥（inv_transfers）：
--   送出 ⇒ 寄出的店先扣（transfer_out）；收到 ⇒ 收貨的店加（transfer_in），每月費用寄出的店減、收貨的店加（來源 transfer）
--   收到的比寄出的少 ⇒ 要寫原因；少掉的成本留在寄出的店
--   🔴 兩間店要是同一家公司（stores.entity_id）。不同公司之間搬貨是賣貨，要開發票，這裡擋下來
--   運送中可以取消（加回寄出的店）；收到之後不能取消，要的話再調回來
-- 帳面不夠也能退、能調（跟損耗一樣，不擋人做事），盤點會對出來。
-- 每月費用裡這兩種都鎖住，要改就作廢退貨單／不能改調撥單。
-- ============================================================

-- ── 一、資料表 ──
create table if not exists public.inv_returns (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references public.orgs(id),
  store_id uuid not null references public.stores(id),
  doc_no text not null unique,
  receipt_id uuid not null references public.inv_receipts(id),
  supplier_id uuid references public.inv_suppliers(id),
  returned_on date not null,
  reason text not null check (char_length(reason) between 1 and 100),
  refund_method text not null check (refund_method in ('cash', 'transfer')),
  refunded_on date,                                  -- 空的＝錢還沒拿到
  total bigint not null check (total > 0),            -- 廠商實際退多少
  status text not null default 'posted' check (status in ('posted', 'void')),
  void_reason text check (char_length(void_reason) <= 200),
  voided_at timestamptz,
  voided_by_staff_id uuid references public.staff(id),
  created_by_staff_id uuid references public.staff(id),
  created_at timestamptz not null default now()
);
create index if not exists ix_inv_returns_receipt on public.inv_returns (receipt_id);
create table if not exists public.inv_return_lines (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references public.orgs(id),
  return_id uuid not null references public.inv_returns(id),
  line_no int not null,
  receipt_line_id uuid not null references public.inv_receipt_lines(id),
  item_id uuid references public.inv_items(id),
  qty numeric not null check (qty > 0),
  amount bigint not null check (amount >= 0),         -- 退款攤到這一行多少
  category_code text not null references public.fin_categories(code),
  unique (return_id, line_no)
);
create index if not exists ix_inv_return_lines_rl on public.inv_return_lines (receipt_line_id);
create table if not exists public.inv_transfers (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references public.orgs(id),
  doc_no text not null unique,
  from_store_id uuid not null references public.stores(id),
  to_store_id uuid not null references public.stores(id),
  status text not null default 'in_transit' check (status in ('in_transit', 'received', 'cancelled')),
  note text check (char_length(note) <= 200),
  created_by_staff_id uuid references public.staff(id),
  created_at timestamptz not null default now(),
  received_by_staff_id uuid references public.staff(id),
  received_at timestamptz,
  receive_note text check (char_length(receive_note) <= 200),
  cancelled_by_staff_id uuid references public.staff(id),
  cancelled_at timestamptz,
  cancel_reason text check (char_length(cancel_reason) <= 200),
  check (from_store_id <> to_store_id)
);
create index if not exists ix_inv_transfers_from on public.inv_transfers (from_store_id, status);
create index if not exists ix_inv_transfers_to on public.inv_transfers (to_store_id, status);
create table if not exists public.inv_transfer_lines (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references public.orgs(id),
  transfer_id uuid not null references public.inv_transfers(id),
  line_no int not null,
  item_id uuid not null references public.inv_items(id),
  qty numeric not null check (qty > 0),
  received_qty numeric check (received_qty >= 0 and received_qty <= qty),
  unit_cost numeric not null default 0 check (unit_cost >= 0),   -- 送出當下一個單位多少錢
  unique (transfer_id, line_no),
  unique (transfer_id, item_id)
);
alter table public.inv_returns enable row level security;
alter table public.inv_return_lines enable row level security;
alter table public.inv_transfers enable row level security;
alter table public.inv_transfer_lines enable row level security;
revoke all on public.inv_returns, public.inv_return_lines, public.inv_transfers, public.inv_transfer_lines from public, anon, authenticated;

-- 每月費用：退貨與調撥的那幾筆可以是負的，而且認得回是哪一張單
alter table public.fin_entries add column if not exists return_id uuid references public.inv_returns(id);
alter table public.fin_entries add column if not exists transfer_id uuid references public.inv_transfers(id);
create index if not exists ix_fin_entries_return on public.fin_entries (return_id) where return_id is not null;
create index if not exists ix_fin_entries_transfer on public.fin_entries (transfer_id) where transfer_id is not null;
alter table public.fin_entries drop constraint if exists fin_entries_source_check;
alter table public.fin_entries add constraint fin_entries_source_check check (source in ('manual', 'carried', 'import', 'receipt', 'return', 'transfer'));
alter table public.fin_entries drop constraint if exists fin_entries_amount_check;
alter table public.fin_entries add constraint fin_entries_amount_check check (amount >= 0 or source in ('return', 'transfer'));
alter table public.fin_entries drop constraint if exists fin_entries_doc_source;
alter table public.fin_entries add constraint fin_entries_doc_source check ((return_id is not null) = (source = 'return') and (transfer_id is not null) = (source = 'transfer'));
alter table public.inv_moves drop constraint if exists inv_moves_type_check;
alter table public.inv_moves add constraint inv_moves_type_check check (type in ('opening', 'receive', 'receive_void', 'return_supplier', 'return_void',
  'sale', 'sale_void', 'waste', 'count_adjust', 'transfer_out', 'transfer_in'));

-- ── 二、既有的函式補上這兩種單 ──
-- 只改一兩行的用這個小工具：要剛好找到一次才換，找不到就整份停掉，不會改到一半
create or replace function pg_temp.sub(p_fn regprocedure, p_old text, p_new text) returns void language plpgsql as $sub$
declare d text := pg_get_functiondef(p_fn); n int := (length(d) - length(replace(d, p_old, ''))) / length(p_old);
begin
  if n <> 1 then raise exception '% 要換的地方找到 % 次：%', p_fn, n, left(p_old, 60); end if;
  execute replace(d, p_old, p_new);
end $sub$;

select pg_temp.sub('public.next_doc_no(uuid, uuid, text)', 'when ''po''      then ''PO''', 'when ''return''   then ''RT''   -- 退貨單（2026-12-16）
                when ''transfer'' then ''TR''   -- 調撥單（2026-12-16）
                when ''po''      then ''PO''');
-- 調入跟進貨一樣要重算平均成本；作廢退貨＝那批貨照原本的成本回來
select pg_temp.sub('public._inv_move(uuid, uuid, uuid, text, numeric, numeric, text, uuid, text, uuid, timestamptz)',
  'if p_type in (''receive'', ''opening'') then', 'if p_type in (''receive'', ''opening'', ''transfer_in'', ''return_void'') then');
-- 庫存異動看得到單號
select pg_temp.sub('public.admin_inv_moves_tx(uuid, uuid, int)', 'coalesce(rc.doc_no, o.order_no) as doc_no', 'coalesce(rc.doc_no, o.order_no, rt.doc_no, tr.doc_no) as doc_no');
select pg_temp.sub('public.admin_inv_moves_tx(uuid, uuid, int)', 'left join staff st on st.id = m.staff_id', 'left join inv_returns rt   on m.ref_table = ''inv_returns''   and rt.id = m.ref_id
                left join inv_transfers tr on m.ref_table = ''inv_transfers'' and tr.id = m.ref_id
                left join staff st on st.id = m.staff_id');
-- 進貨紀錄、進貨統計：退掉的不算買過（整行都退了就不列）
select pg_temp.sub('public.admin_inv_buys_tx(uuid, date, date, uuid)', 'i.unit, l.qty, l.free_qty, l.amount, r.created_at as ord',
  'i.unit, l.qty - coalesce(rt.qty, 0) as qty, l.free_qty, l.amount - coalesce(rt.amount, 0) as amount, r.created_at as ord');
select pg_temp.sub('public.admin_inv_buys_tx(uuid, date, date, uuid)', 'left join inv_suppliers p on p.id = r.supplier_id', 'left join inv_suppliers p on p.id = r.supplier_id
              left join lateral (select sum(x.qty) as qty, sum(x.amount) as amount from inv_return_lines x join inv_returns y on y.id = x.return_id and y.status = ''posted''
                                  where x.receipt_line_id = l.id) rt on true');
select pg_temp.sub('public.admin_inv_buys_tx(uuid, date, date, uuid)', 'and (p_item is null or l.item_id = p_item)', 'and (p_item is null or l.item_id = p_item)
               and (rt.qty is null or l.qty > rt.qty)');
-- 進貨單清單：退了多少錢
select pg_temp.sub('public.admin_inv_receipts_tx(uuid, date, date)', '''by_name'', s.name, ''created_at'', r.created_at,',
  '''returned'', (select coalesce(sum(y.total), 0) from inv_returns y where y.receipt_id = r.id and y.status = ''posted''), ''by_name'', s.name, ''created_at'', r.created_at,');
-- 一張進貨單：每一行退過幾個、退貨紀錄、能不能退
select pg_temp.sub('public.admin_inv_receipt_tx(uuid)', 'jsonb_build_object(''line_no'', l.line_no, ''kind'', l.kind,', 'jsonb_build_object(''id'', l.id, ''other'', l.other,
                                                          ''returned_qty'', (select coalesce(sum(x.qty), 0) from inv_return_lines x join inv_returns y on y.id = x.return_id and y.status = ''posted'' where x.receipt_line_id = l.id),
                                                          ''line_no'', l.line_no, ''kind'', l.kind,');
select pg_temp.sub('public.admin_inv_receipt_tx(uuid)', '''pay_later'', r.pay_later,', '''pay_later'', r.pay_later, ''can_return'', r.status = ''posted'' and not r.is_history,');
select pg_temp.sub('public.admin_inv_receipt_tx(uuid)', '''entries'', (select', '''returns'', (select coalesce(jsonb_agg(jsonb_build_object(''id'', y.id, ''doc_no'', y.doc_no, ''date'', y.returned_on, ''reason'', y.reason,
                   ''method'', y.refund_method, ''refunded_on'', y.refunded_on, ''total'', y.total, ''status'', y.status, ''void_reason'', y.void_reason,
                   ''by_name'', (select name from staff where id = y.created_by_staff_id),
                   ''summary'', (select string_agg(coalesce(i.name, rl.note, ''費用'') || case when rl.item_id is null then '''' else '' '' || public._inv_po_qty(x.qty) || '' '' || coalesce(i.unit, '''') end, ''、'' order by x.line_no)
                                 from inv_return_lines x join inv_receipt_lines rl on rl.id = x.receipt_line_id left join inv_items i on i.id = x.item_id where x.return_id = y.id))
                   order by y.created_at), ''[]''::jsonb) from inv_returns y where y.receipt_id = r.id),
    ''entries'', (select');
-- 退過貨的進貨單不能作廢：先作廢退貨單
select pg_temp.sub('public.admin_inv_receipt_void_tx(uuid, text)', 'if r.bill_id is not null then', 'if exists (select 1 from inv_returns y where y.receipt_id = r.id and y.status = ''posted'') then
    return jsonb_build_object(''ok'', false, ''reason'', ''has_return'', ''message'', ''這張退過貨，請先作廢那張退貨單'');
  end if;
  if r.bill_id is not null then');
-- 每月費用：這兩種自動記的不能在那裡改或刪
select pg_temp.sub('public.admin_fin_delete_entry_tx(uuid)', '  -- 2026-12-09 進貨單入庫時記的：要到「採購與進貨」作廢那張進貨單（庫存一起扣回）', '  if exists (select 1 from fin_entries where id = p_id and org_id = v_org and deleted_at is null and source in (''return'', ''transfer'')) then
    return jsonb_build_object(''ok'', false, ''reason'', ''from_doc'', ''message'', ''這筆是退貨或調撥自動記的，不能在這裡刪。退貨請到那張進貨單作廢退貨'');
  end if;
  -- 2026-12-09 進貨單入庫時記的：要到「採購與進貨」作廢那張進貨單（庫存一起扣回）');
select pg_temp.sub('public.admin_fin_save_entry_tx(uuid, uuid, date, text, bigint, text, boolean, uuid)', '  if p_amount is null or p_amount <= 0 then', '  if p_id is not null and exists (select 1 from fin_entries where id = p_id and org_id = v_org and deleted_at is null and source in (''return'', ''transfer'')) then
    return jsonb_build_object(''ok'', false, ''reason'', ''from_doc'', ''message'', ''這筆是退貨或調撥自動記的，不能在這裡改'');
  end if;
  if p_amount is null or p_amount <= 0 then');
select pg_temp.sub('public.admin_fin_range_tx(uuid, date, date)', '''amount'', e.amount, ''note'', e.note, ''fixed'', e.is_fixed, ''source'', e.source,', '''amount'', e.amount, ''note'', e.note, ''fixed'', e.is_fixed, ''source'', e.source,
                                                   -- 2026-12-16 退貨、調撥自動記的：哪一張單
                                                   ''doc'', case when e.return_id is not null then (select jsonb_build_object(''kind'', ''return'', ''doc_no'', y.doc_no, ''id'', y.receipt_id) from inv_returns y where y.id = e.return_id)
                                                               when e.transfer_id is not null then (select jsonb_build_object(''kind'', ''transfer'', ''doc_no'', y.doc_no, ''id'', y.id) from inv_transfers y where y.id = e.transfer_id) end,');
-- 「上次登記過」的提示不要把這兩種拿出來
select pg_temp.sub('public._fin_recall(uuid, date)', 'and btrim(coalesce(e.note, '''')) <> ''''', 'and btrim(coalesce(e.note, '''')) <> '''' and e.source not in (''return'', ''transfer'')');
select pg_temp.sub('public._fin_pending(uuid, date)', 'e.kind = ''expense'' and e.deleted_at is null and not e.is_fixed', 'e.kind = ''expense'' and e.deleted_at is null and not e.is_fixed and e.source not in (''return'', ''transfer'')');

-- ── 三、退貨 ──
/* p_lines：[{ line_id（進貨單的那一行）, qty }]；p_total：廠商實際退多少（不能超過當初付的）；p_refunded：錢拿到了沒 */
create or replace function public.admin_inv_return_save_tx(p_receipt uuid, p_lines jsonb, p_total bigint, p_reason text, p_method text, p_refunded boolean default true)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare
  v_org   uuid := public.current_org_id();
  v_staff uuid := (select staff_id from public.current_staff());
  v_today date := (now() at time zone 'Asia/Taipei')::date;
  r       inv_receipts%rowtype;
  rl      inv_receipt_lines%rowtype;
  l       jsonb;
  g       record;
  v_why   text := left(btrim(coalesce(p_reason, '')), 100);
  v_name  text;
  v_qty   numeric;
  v_left  numeric;
  v_n     int := 0;
  v_max   bigint := 0;      -- 這幾個當初付了多少
  v_cum   bigint := 0;
  v_base  bigint;
  v_share bigint;
  v_id    uuid;
  v_no    text;
  v_sup   text;
begin
  select * into r from inv_receipts where id = p_receipt and org_id = v_org for update;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這張進貨單');
  end if;
  if not public._inv_can(r.store_id) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與這間店的店長可以退貨');
  end if;
  if r.status <> 'posted' or r.is_history then
    return jsonb_build_object('ok', false, 'reason', 'bad_receipt', 'message', '作廢的、補登的歷史進貨單不能退貨');
  end if;
  if v_why = '' then
    return jsonb_build_object('ok', false, 'reason', 'need_reason', 'message', '請寫退貨的原因（例：過期、包裝破損、送錯）');
  end if;
  if p_method is null or p_method not in ('cash', 'transfer') then
    return jsonb_build_object('ok', false, 'reason', 'bad_method', 'message', '請選廠商怎麼退錢');
  end if;
  if p_lines is null or jsonb_typeof(p_lines) <> 'array' or jsonb_array_length(p_lines) = 0 then
    return jsonb_build_object('ok', false, 'reason', 'no_lines', 'message', '請打要退幾個');
  end if;
  if (select count(distinct x->>'line_id') from jsonb_array_elements(p_lines) x) <> jsonb_array_length(p_lines) then
    return jsonb_build_object('ok', false, 'reason', 'dup_line', 'message', '同一行打了兩次，請重新整理');
  end if;
  for l in select * from jsonb_array_elements(p_lines) loop
    select * into rl from inv_receipt_lines where id = nullif(l->>'line_id', '')::uuid and receipt_id = r.id;
    if not found then
      return jsonb_build_object('ok', false, 'reason', 'bad_line', 'message', '跟進貨單對不起來，請重新整理');
    end if;
    v_name := coalesce((select name from inv_items where id = rl.item_id), rl.note, '這一行');
    v_qty := nullif(l->>'qty', '')::numeric;
    -- 沒有數量的費用行（例：一筆清潔用品）整行算 1
    v_left := coalesce(rl.qty, 1) - coalesce((select sum(x.qty) from inv_return_lines x join inv_returns y on y.id = x.return_id and y.status = 'posted' where x.receipt_line_id = rl.id), 0);
    if v_qty is null or v_qty <= 0 then
      return jsonb_build_object('ok', false, 'reason', 'bad_qty', 'message', '「' || v_name || '」要退的數量要大於 0');
    end if;
    if v_qty > v_left then
      return jsonb_build_object('ok', false, 'reason', 'too_many', 'message', '「' || v_name || '」最多只能退 ' || public._inv_po_qty(v_left));
    end if;
    v_max := v_max + round((rl.amount + rl.other) * v_qty / coalesce(rl.qty, 1));
  end loop;
  if p_total is null or p_total <= 0 then
    return jsonb_build_object('ok', false, 'reason', 'bad_total', 'message', '退款要大於 0。廠商不退錢的話，請到「庫存盤點與損耗」登記損耗');
  end if;
  if p_total > v_max then
    return jsonb_build_object('ok', false, 'reason', 'over_total', 'message', '退款不能超過當初付的 ' || to_char(v_max, 'FM999,999,990') || ' 元');
  end if;

  v_sup := (select name from inv_suppliers where id = r.supplier_id);
  v_no := public.next_doc_no(v_org, r.store_id, 'return');
  insert into inv_returns (org_id, store_id, doc_no, receipt_id, supplier_id, returned_on, reason, refund_method, refunded_on, total, created_by_staff_id)
  values (v_org, r.store_id, v_no, r.id, r.supplier_id, v_today, v_why, p_method, case when coalesce(p_refunded, true) then v_today end, p_total, v_staff)
  returning id into v_id;
  for l in select * from jsonb_array_elements(p_lines) loop
    v_n := v_n + 1;
    select * into rl from inv_receipt_lines where id = (l->>'line_id')::uuid;
    v_qty := (l->>'qty')::numeric;
    v_base := round((rl.amount + rl.other) * v_qty / coalesce(rl.qty, 1));
    -- 退款照當初的金額比例攤，用累計相減，加起來一定等於整張
    v_share := round(p_total * (v_cum + v_base)::numeric / v_max) - round(p_total * v_cum::numeric / v_max);
    v_cum := v_cum + v_base;
    insert into inv_return_lines (org_id, return_id, line_no, receipt_line_id, item_id, qty, amount, category_code)
    values (v_org, v_id, v_n, rl.id, rl.item_id, v_qty, v_share, rl.category_code);
    if rl.kind = 'item' then
      perform public._inv_move(v_org, r.store_id, rl.item_id, 'return_supplier', -v_qty, null, 'inv_returns', v_id, v_why, v_staff, now());
    end if;
  end loop;
  for g in
    select x.category_code, sum(x.amount) amt,
           string_agg(coalesce(i.name || ' ' || public._inv_po_qty(x.qty) || ' ' || coalesce(i.unit, ''), q.note), '、' order by x.line_no) names
      from inv_return_lines x join inv_receipt_lines q on q.id = x.receipt_line_id left join inv_items i on i.id = x.item_id
     where x.return_id = v_id group by x.category_code having sum(x.amount) > 0
  loop
    insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note, source, return_id, created_by_staff_id, updated_by_staff_id)
    values (v_org, r.store_id, v_today, 'expense', g.category_code, -g.amt, left('退貨・' || coalesce(v_sup || '：', '') || g.names, 200), 'return', v_id, v_staff, v_staff);
  end loop;
  return jsonb_build_object('ok', true, 'id', v_id, 'doc_no', v_no, 'total', p_total);
end $function$;

/* 匯款收到了（或按錯改回還沒收到） */
create or replace function public.admin_inv_return_refunded_tx(p_id uuid, p_done boolean default true)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare v_org uuid := public.current_org_id(); y inv_returns%rowtype;
begin
  select * into y from inv_returns where id = p_id and org_id = v_org for update;
  if not found or y.status <> 'posted' then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這張退貨單，或已經作廢');
  end if;
  if not public._inv_can(y.store_id) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與這間店的店長可以改退貨單');
  end if;
  update inv_returns set refunded_on = case when p_done then coalesce(refunded_on, (now() at time zone 'Asia/Taipei')::date) end where id = p_id;
  return jsonb_build_object('ok', true);
end $function$;

/* 作廢退貨：貨加回來、每月費用減掉的那幾筆拿掉 */
create or replace function public.admin_inv_return_void_tx(p_id uuid, p_reason text)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare v_org uuid := public.current_org_id(); v_staff uuid := (select staff_id from public.current_staff()); y inv_returns%rowtype; m record;
begin
  if btrim(coalesce(p_reason, '')) = '' then
    return jsonb_build_object('ok', false, 'reason', 'need_reason', 'message', '請寫作廢的原因（例：數量打錯）');
  end if;
  select * into y from inv_returns where id = p_id and org_id = v_org for update;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這張退貨單');
  end if;
  if not public._inv_can(y.store_id) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與這間店的店長可以作廢退貨單');
  end if;
  if y.status = 'void' then
    return jsonb_build_object('ok', false, 'reason', 'already', 'message', '這張已經作廢了');
  end if;
  for m in select item_id, -qty as qty, unit_cost from inv_moves where ref_table = 'inv_returns' and ref_id = p_id and type = 'return_supplier' order by id loop
    perform public._inv_move(v_org, y.store_id, m.item_id, 'return_void', m.qty, m.qty * m.unit_cost, 'inv_returns', p_id, left(btrim(p_reason), 100), v_staff, now());
  end loop;
  update fin_entries set deleted_at = now(), updated_at = now(), updated_by_staff_id = v_staff where return_id = p_id and deleted_at is null;
  update inv_returns set status = 'void', void_reason = left(btrim(p_reason), 200), voided_at = now(), voided_by_staff_id = v_staff where id = p_id;
  return jsonb_build_object('ok', true);
end $function$;

-- ── 四、調撥 ──
/* 這間店寄出去的與要收的：運送中的不管日期都列，其他照期間 */
create or replace function public.admin_inv_transfers_tx(p_store uuid, p_from date, p_to date)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $function$
declare v_org uuid := public.current_org_id();
begin
  if not public._inv_can(p_store) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與這間店的店長可以查看調撥');
  end if;
  if p_from is null or p_to is null or p_from > p_to then
    return jsonb_build_object('ok', false, 'reason', 'bad_range', 'message', '期間的起日要在訖日之前');
  end if;
  return jsonb_build_object('ok', true,
    -- 可以調去哪：同一家公司的其他店
    'stores', (select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name) order by s.code), '[]'::jsonb)
                 from stores s join stores me on me.id = p_store
                where s.org_id = v_org and s.deleted_at is null and not s.is_virtual and s.id <> p_store and s.entity_id = me.entity_id),
    'transfers', (select coalesce(jsonb_agg(jsonb_build_object('id', t.id, 'doc_no', t.doc_no, 'status', t.status, 'at', t.created_at,
                    'from_store', f.name, 'to_store', d.name, 'out', t.from_store_id = p_store, 'note', t.note,
                    'value', (select round(sum(coalesce(l.received_qty, l.qty) * l.unit_cost)) from inv_transfer_lines l where l.transfer_id = t.id),
                    'short', (select coalesce(bool_or(l.received_qty < l.qty), false) from inv_transfer_lines l where l.transfer_id = t.id),
                    'summary', (select string_agg(i.name, '、' order by l.line_no) from inv_transfer_lines l join inv_items i on i.id = l.item_id where l.transfer_id = t.id))
                    order by (t.status = 'in_transit') desc, t.created_at desc), '[]'::jsonb)
                    from inv_transfers t join stores f on f.id = t.from_store_id join stores d on d.id = t.to_store_id
                   where t.org_id = v_org and p_store in (t.from_store_id, t.to_store_id)
                     and (t.status = 'in_transit' or (t.created_at at time zone 'Asia/Taipei')::date between p_from and p_to)));
end $function$;

create or replace function public.admin_inv_transfer_tx(p_id uuid)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $function$
declare v_org uuid := public.current_org_id(); t inv_transfers%rowtype;
begin
  select * into t from inv_transfers where id = p_id and org_id = v_org;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這張調撥單');
  end if;
  if not (public._inv_can(t.from_store_id) or public._inv_can(t.to_store_id)) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與這兩間店的店長可以查看這張調撥單');
  end if;
  return jsonb_build_object('ok', true,
    'can_receive', t.status = 'in_transit' and public._inv_can(t.to_store_id),
    'can_cancel', t.status = 'in_transit' and public._inv_can(t.from_store_id),
    'transfer', jsonb_build_object('id', t.id, 'doc_no', t.doc_no, 'status', t.status, 'note', t.note,
       'from_store', (select name from stores where id = t.from_store_id), 'to_store', (select name from stores where id = t.to_store_id),
       'created_at', t.created_at, 'by', (select jsonb_build_object('name', name, 'role', role) from staff where id = t.created_by_staff_id),
       'received_at', t.received_at, 'received', (select jsonb_build_object('name', name, 'role', role) from staff where id = t.received_by_staff_id), 'receive_note', t.receive_note,
       'cancelled_at', t.cancelled_at, 'cancelled', (select jsonb_build_object('name', name, 'role', role) from staff where id = t.cancelled_by_staff_id), 'cancel_reason', t.cancel_reason),
    'lines', (select coalesce(jsonb_agg(jsonb_build_object('id', l.id, 'item_id', l.item_id, 'item', i.name, 'unit', i.unit, 'qty', l.qty,
                                                          'received_qty', l.received_qty, 'unit_cost', l.unit_cost) order by l.line_no), '[]'::jsonb)
                from inv_transfer_lines l join inv_items i on i.id = l.item_id where l.transfer_id = t.id));
end $function$;

/* p_lines：[{ item_id, qty }]。送出那一刻寄出的店就扣庫存 */
create or replace function public.admin_inv_transfer_save_tx(p_from uuid, p_to uuid, p_note text, p_lines jsonb)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare
  v_org uuid := public.current_org_id(); v_staff uuid := (select staff_id from public.current_staff());
  a stores%rowtype; b stores%rowtype; it inv_items%rowtype; l jsonb; v_n int := 0; v_qty numeric; v_cost numeric; v_id uuid; v_no text;
begin
  if not public._inv_can(p_from) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與寄出那間店的店長可以調撥');
  end if;
  select * into a from stores where id = p_from and org_id = v_org and deleted_at is null;
  select * into b from stores where id = p_to and org_id = v_org and deleted_at is null and not is_virtual;
  if a.id is null or b.id is null or a.id = b.id then
    return jsonb_build_object('ok', false, 'reason', 'bad_store', 'message', '請選要調去哪一間店');
  end if;
  if a.entity_id is distinct from b.entity_id or a.entity_id is null then
    return jsonb_build_object('ok', false, 'reason', 'cross_entity', 'message', a.name || '跟' || b.name || '不是同一家公司，把貨給它等於賣貨，要開發票，不能用調撥');
  end if;
  if p_lines is null or jsonb_typeof(p_lines) <> 'array' or jsonb_array_length(p_lines) = 0 then
    return jsonb_build_object('ok', false, 'reason', 'no_lines', 'message', '至少要有一樣東西');
  end if;
  if jsonb_array_length(p_lines) > 60 then
    return jsonb_build_object('ok', false, 'reason', 'too_many', 'message', '一張調撥單最多 60 行');
  end if;
  for l in select * from jsonb_array_elements(p_lines) loop
    v_n := v_n + 1;
    select * into it from inv_items where id = nullif(l->>'item_id', '')::uuid and org_id = v_org and is_active and is_stock;
    if not found then
      return jsonb_build_object('ok', false, 'reason', 'bad_item', 'message', '第 ' || v_n || ' 行：請選品項');
    end if;
    v_qty := nullif(l->>'qty', '')::numeric;
    if v_qty is null or v_qty <= 0 then
      return jsonb_build_object('ok', false, 'reason', 'bad_qty', 'message', '第 ' || v_n || ' 行：「' || it.name || '」的數量要大於 0');
    end if;
  end loop;
  if (select count(distinct x->>'item_id') from jsonb_array_elements(p_lines) x) <> jsonb_array_length(p_lines) then
    return jsonb_build_object('ok', false, 'reason', 'dup_item', 'message', '同一樣東西打了兩行，請併成一行');
  end if;
  v_no := public.next_doc_no(v_org, p_from, 'transfer');
  insert into inv_transfers (org_id, doc_no, from_store_id, to_store_id, note, created_by_staff_id)
  values (v_org, v_no, p_from, p_to, nullif(left(btrim(coalesce(p_note, '')), 200), ''), v_staff) returning id into v_id;
  v_n := 0;
  for l in select * from jsonb_array_elements(p_lines) loop
    v_n := v_n + 1;
    v_qty := (l->>'qty')::numeric;
    -- 成本：這間店的平均成本；沒進過貨的用品項記的進貨單價（跟商品毛利同一個算法）
    v_cost := coalesce((select nullif(avg_cost, 0) from inv_store_items where store_id = p_from and item_id = (l->>'item_id')::uuid), public._inv_item_cost((l->>'item_id')::uuid), 0);
    insert into inv_transfer_lines (org_id, transfer_id, line_no, item_id, qty, unit_cost) values (v_org, v_id, v_n, (l->>'item_id')::uuid, v_qty, round(v_cost, 4));
    perform public._inv_move(v_org, p_from, (l->>'item_id')::uuid, 'transfer_out', -v_qty, v_qty * v_cost, 'inv_transfers', v_id, '調去' || b.name, v_staff, now());
  end loop;
  return jsonb_build_object('ok', true, 'id', v_id, 'doc_no', v_no);
end $function$;

/* 收貨的店按「收到」。p_lines：[{ line_id, qty }] 實際收到幾個；少了要寫原因 */
create or replace function public.admin_inv_transfer_receive_tx(p_id uuid, p_lines jsonb, p_note text default null)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare
  v_org uuid := public.current_org_id(); v_staff uuid := (select staff_id from public.current_staff()); v_today date := (now() at time zone 'Asia/Taipei')::date;
  t inv_transfers%rowtype; l inv_transfer_lines%rowtype; g record; v_qty numeric; v_short boolean := false; v_note text := nullif(left(btrim(coalesce(p_note, '')), 200), '');
  v_fn text; v_tn text;
begin
  select * into t from inv_transfers where id = p_id and org_id = v_org for update;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這張調撥單');
  end if;
  if not public._inv_can(t.to_store_id) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與收貨那間店的店長可以按收到');
  end if;
  if t.status <> 'in_transit' then
    return jsonb_build_object('ok', false, 'reason', 'bad_status', 'message', '這張已經收過或取消了，請重新整理');
  end if;
  for l in select * from inv_transfer_lines where transfer_id = p_id order by line_no loop
    v_qty := (select nullif(x->>'qty', '')::numeric from jsonb_array_elements(coalesce(p_lines, '[]'::jsonb)) x where x->>'line_id' = l.id::text limit 1);
    if v_qty is null or v_qty < 0 or v_qty > l.qty then
      return jsonb_build_object('ok', false, 'reason', 'bad_qty', 'message', '「' || (select name from inv_items where id = l.item_id) || '」收到的數量要在 0 到 ' || public._inv_po_qty(l.qty) || ' 之間');
    end if;
    v_short := v_short or v_qty < l.qty;
  end loop;
  if v_short and v_note is null then
    return jsonb_build_object('ok', false, 'reason', 'need_note', 'message', '收到的比寄出的少，請寫一下原因');
  end if;
  select name into v_fn from stores where id = t.from_store_id;
  select name into v_tn from stores where id = t.to_store_id;
  for l in select * from inv_transfer_lines where transfer_id = p_id order by line_no loop
    v_qty := (select (x->>'qty')::numeric from jsonb_array_elements(p_lines) x where x->>'line_id' = l.id::text limit 1);
    update inv_transfer_lines set received_qty = v_qty where id = l.id;
    if v_qty > 0 then
      perform public._inv_move(v_org, t.to_store_id, l.item_id, 'transfer_in', v_qty, v_qty * l.unit_cost, 'inv_transfers', p_id, '從' || v_fn || '調來', v_staff, now());
    end if;
  end loop;
  update inv_transfers set status = 'received', received_at = now(), received_by_staff_id = v_staff, receive_note = v_note where id = p_id;
  -- 成本跟著貨走：寄出的店減、收貨的店加，同一個金額
  for g in
    select i.cost_category code, round(sum(x.received_qty * x.unit_cost))::bigint amt,
           string_agg(i.name || ' ' || public._inv_po_qty(x.received_qty) || ' ' || i.unit, '、' order by x.line_no) names
      from inv_transfer_lines x join inv_items i on i.id = x.item_id where x.transfer_id = p_id and x.received_qty > 0
     group by i.cost_category having round(sum(x.received_qty * x.unit_cost)) > 0
  loop
    insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note, source, transfer_id, created_by_staff_id, updated_by_staff_id)
    values (v_org, t.from_store_id, v_today, 'expense', g.code, -g.amt, left('調撥・調去' || v_tn || '：' || g.names, 200), 'transfer', p_id, v_staff, v_staff),
           (v_org, t.to_store_id,   v_today, 'expense', g.code,  g.amt, left('調撥・從' || v_fn || '調來：' || g.names, 200), 'transfer', p_id, v_staff, v_staff);
  end loop;
  return jsonb_build_object('ok', true, 'doc_no', t.doc_no, 'short', v_short);
end $function$;

/* 運送中取消：貨加回寄出的店 */
create or replace function public.admin_inv_transfer_cancel_tx(p_id uuid, p_reason text)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare v_org uuid := public.current_org_id(); v_staff uuid := (select staff_id from public.current_staff()); t inv_transfers%rowtype; l inv_transfer_lines%rowtype;
begin
  if btrim(coalesce(p_reason, '')) = '' then
    return jsonb_build_object('ok', false, 'reason', 'need_reason', 'message', '請寫取消的原因');
  end if;
  select * into t from inv_transfers where id = p_id and org_id = v_org for update;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這張調撥單');
  end if;
  if not public._inv_can(t.from_store_id) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與寄出那間店的店長可以取消');
  end if;
  if t.status <> 'in_transit' then
    return jsonb_build_object('ok', false, 'reason', 'bad_status', 'message', '已經收到或取消了，不能取消。要拿回來請再調一張回來');
  end if;
  for l in select * from inv_transfer_lines where transfer_id = p_id order by line_no loop
    perform public._inv_move(v_org, t.from_store_id, l.item_id, 'transfer_in', l.qty, l.qty * l.unit_cost, 'inv_transfers', p_id, '取消調撥', v_staff, now());
  end loop;
  update inv_transfers set status = 'cancelled', cancelled_at = now(), cancelled_by_staff_id = v_staff, cancel_reason = left(btrim(p_reason), 200) where id = p_id;
  return jsonb_build_object('ok', true);
end $function$;

grant execute on function public.admin_inv_return_save_tx(uuid, jsonb, bigint, text, text, boolean), public.admin_inv_return_refunded_tx(uuid, boolean), public.admin_inv_return_void_tx(uuid, text),
  public.admin_inv_transfers_tx(uuid, date, date), public.admin_inv_transfer_tx(uuid), public.admin_inv_transfer_save_tx(uuid, uuid, text, jsonb),
  public.admin_inv_transfer_receive_tx(uuid, jsonb, text), public.admin_inv_transfer_cancel_tx(uuid, text) to authenticated;

-- ── 五、行為測試：造假的店員、供應商、品項跑一遍，整段包在會還原的區塊裡，一筆都不留 ──
do $$
declare
  v_org uuid := (select id from orgs order by created_at limit 1);
  s1 uuid := (select id from stores where code = 'S01'); s2 uuid := (select id from stores where code = 'S02'); s3 uuid := (select id from stores where code = 'S03');
  v_today date := (now() at time zone 'Asia/Taipei')::date;
  k1 text := 'Utestrt1' || replace(gen_random_uuid()::text, '-', ''); k2 text := 'Utestrt2' || replace(gen_random_uuid()::text, '-', ''); k3 text := 'Utestrt3' || replace(gen_random_uuid()::text, '-', '');
  m uuid; hq text; mg1 text; mg2 text; v_sup uuid; i1 uuid; rec uuid; ln1 uuid; ln2 uuid; rt uuid; tr uuid; r jsonb; d jsonb; x jsonb; msg text := '';
begin
  begin
    insert into members (org_id, display_name, line_user_id, is_test) values (v_org, '退調測試總部', k1, true) returning id into m;
    insert into staff (org_id, name, role, store_id, member_id) values (v_org, '退調測試總部', 'hq', null, m);
    insert into members (org_id, display_name, line_user_id, is_test) values (v_org, '退調測試一', k2, true) returning id into m;
    insert into staff (org_id, name, role, store_id, member_id) values (v_org, '退調測試店長一', 'manager', s1, m);
    insert into members (org_id, display_name, line_user_id, is_test) values (v_org, '退調測試二', k3, true) returning id into m;
    insert into staff (org_id, name, role, store_id, member_id) values (v_org, '退調測試店長二', 'manager', s2, m);
    hq  := json_build_object('sub', gen_random_uuid(), 'role', 'authenticated', 'app_metadata', json_build_object('line_user_id', k1))::text;
    mg1 := json_build_object('sub', gen_random_uuid(), 'role', 'authenticated', 'app_metadata', json_build_object('line_user_id', k2))::text;
    mg2 := json_build_object('sub', gen_random_uuid(), 'role', 'authenticated', 'app_metadata', json_build_object('line_user_id', k3))::text;
    perform set_config('request.jwt.claims', hq, true);
    v_sup := (public.admin_inv_supplier_save_tx(null, jsonb_build_object('name', '退調測試行', 'store_id', s1))->>'id')::uuid;
    i1 := (public.admin_inv_item_save_tx(null, '退調測試水餃', 'food', '包', null, null, 'cogs_food', null, null, null, true)->>'id')::uuid;
    -- 進 10 包 1,000 元 ＋ 一筆沒數量的清潔用品 300 元
    r := public.admin_inv_receipt_post_tx(s1, v_sup, v_today, null, null, jsonb_build_array(
           jsonb_build_object('kind', 'item', 'item_id', i1, 'qty', 10, 'amount', 1000),
           jsonb_build_object('kind', 'expense', 'category_code', 'ops_clean_sup', 'note', '退調測試漂白水', 'amount', 300)));
    rec := (r->>'id')::uuid;
    d := public.admin_inv_receipt_tx(rec); ln1 := (d->'lines'->0->>'id')::uuid; ln2 := (d->'lines'->1->>'id')::uuid;

    -- ⓐ 店長退 3 包，廠商只退 270
    perform set_config('request.jwt.claims', mg1, true);
    r := public.admin_inv_return_save_tx(rec, jsonb_build_array(jsonb_build_object('line_id', ln1, 'qty', 3)), 270, '包裝破損', 'transfer', false);
    rt := (r->>'id')::uuid; d := public.admin_inv_receipt_tx(rec);
    msg := msg || case when (r->>'ok')::boolean and public._inv_qty(s1, i1) = 7 and (select avg_cost from inv_store_items where store_id = s1 and item_id = i1) = 100
                        and (select sum(amount) from fin_entries where return_id = rt and deleted_at is null) = -270
                        and (d->'lines'->0->>'returned_qty')::numeric = 3 and d->'returns'->0->>'refunded_on' is null and d->'returns'->0->>'summary' = '退調測試水餃 3 包'
                       then '✅' else '🔴 ' || coalesce(r::text, '') || coalesce((d->'returns')::text, '') end || ' ⓐ 店長退 3 包：庫存剩 7、每月費用減 270、錢還沒到先記著' || chr(10);
    -- ⓑ 擋：退太多、退款超過、進貨單作廢、每月費用刪除；收到退款
    perform public.admin_inv_return_refunded_tx(rt, true);
    r := public.admin_inv_return_save_tx(rec, jsonb_build_array(jsonb_build_object('line_id', ln1, 'qty', 8)), 100, '過期', 'cash');
    x := public.admin_inv_return_save_tx(rec, jsonb_build_array(jsonb_build_object('line_id', ln1, 'qty', 1)), 101, '過期', 'cash');
    d := public.admin_inv_receipt_void_tx(rec, '測試');
    perform set_config('request.jwt.claims', hq, true);
    msg := msg || case when r->>'reason' = 'too_many' and x->>'reason' = 'over_total' and d->>'reason' = 'has_return' and (select refunded_on from inv_returns where id = rt) = v_today
                        and (public.admin_fin_delete_entry_tx((select id from fin_entries where return_id = rt)))->>'reason' = 'from_doc'
                       then '✅' else '🔴 ' || coalesce(r::text, '') || coalesce(x::text, '') || coalesce(d::text, '') end || ' ⓑ 退太多、退款超過、退過貨還要作廢進貨單、在每月費用刪：都擋；匯款收到可以補記' || chr(10);
    -- ⓒ 沒數量的那一行整筆退，再作廢第一張退貨
    r := public.admin_inv_return_save_tx(rec, jsonb_build_array(jsonb_build_object('line_id', ln2, 'qty', 1)), 300, '送錯', 'cash');
    x := public.admin_inv_return_void_tx(rt, '數量打錯');
    msg := msg || case when (r->>'ok')::boolean and (x->>'ok')::boolean and public._inv_qty(s1, i1) = 10 and (select avg_cost from inv_store_items where store_id = s1 and item_id = i1) = 100
                        and not exists (select 1 from fin_entries where return_id = rt and deleted_at is null)
                        and (select sum(amount) from fin_entries where return_id = (r->>'id')::uuid) = -300
                       then '✅' else '🔴 ' || coalesce(r::text, '') || coalesce(x::text, '') end || ' ⓒ 非庫存整筆退只動錢；作廢退貨：貨回來、費用恢復' || chr(10);

    -- ⓓ 調 4 包到前鎮：送出先扣，對方還沒加
    perform set_config('request.jwt.claims', mg1, true);
    r := public.admin_inv_transfer_save_tx(s1, s2, null, jsonb_build_array(jsonb_build_object('item_id', i1, 'qty', 4)));
    tr := (r->>'id')::uuid; d := public.admin_inv_transfer_tx(tr);
    msg := msg || case when (r->>'ok')::boolean and public._inv_qty(s1, i1) = 6 and public._inv_qty(s2, i1) = 0 and (d->>'can_cancel')::boolean and not (d->>'can_receive')::boolean
                        and not exists (select 1 from fin_entries where transfer_id = tr) and (public.admin_inv_transfer_receive_tx(tr, '[]'::jsonb))->>'reason' = 'forbidden'
                       then '✅' else '🔴 ' || coalesce(r::text, '') || coalesce(d::text, '') end || ' ⓓ 調 4 包去前鎮：自由先扣、前鎮還沒加；寄出的店不能自己按收到' || chr(10);
    -- ⓔ 前鎮收到 3 包，少 1 包要寫原因；成本跟著走 300
    perform set_config('request.jwt.claims', mg2, true);
    ln1 := (d->'lines'->0->>'id')::uuid;
    r := public.admin_inv_transfer_receive_tx(tr, jsonb_build_array(jsonb_build_object('line_id', ln1, 'qty', 3)));
    x := public.admin_inv_transfer_receive_tx(tr, jsonb_build_array(jsonb_build_object('line_id', ln1, 'qty', 3)), '路上破了一包');
    msg := msg || case when r->>'reason' = 'need_note' and (x->>'ok')::boolean and public._inv_qty(s2, i1) = 3 and (select avg_cost from inv_store_items where store_id = s2 and item_id = i1) = 100
                        and (select sum(amount) from fin_entries where transfer_id = tr and store_id = s1) = -300 and (select sum(amount) from fin_entries where transfer_id = tr and store_id = s2) = 300
                       then '✅' else '🔴 ' || coalesce(r::text, '') || coalesce(x::text, '') end || ' ⓔ 前鎮收到 3 包（少 1 包要寫原因）：成本 300 從自由搬到前鎮' || chr(10);
    -- ⓕ 運送中取消；加盟店擋下
    perform set_config('request.jwt.claims', mg1, true);
    r := public.admin_inv_transfer_save_tx(s1, s2, '再調', jsonb_build_array(jsonb_build_object('item_id', i1, 'qty', 2)));
    x := public.admin_inv_transfer_cancel_tx((r->>'id')::uuid, '不用了');
    d := public.admin_inv_transfer_save_tx(s1, s3, null, jsonb_build_array(jsonb_build_object('item_id', i1, 'qty', 1)));
    msg := msg || case when (x->>'ok')::boolean and public._inv_qty(s1, i1) = 6 and d->>'reason' = 'cross_entity'
                        and not exists (select 1 from jsonb_array_elements((public.admin_inv_transfers_tx(s1, v_today, v_today))->'stores') e where (e->>'id')::uuid = s3)
                        and jsonb_array_length((public.admin_inv_transfers_tx(s1, v_today, v_today))->'transfers') >= 2
                       then '✅' else '🔴 ' || coalesce(x::text, '') || coalesce(d::text, '') end || ' ⓕ 運送中取消：貨回到自由；調給加盟店擋下：' || coalesce(d->>'message', '') || chr(10);
    -- ⓖ 讀得到：庫存異動有單號、每月費用認得是哪張單、進貨紀錄扣掉退的、每月損益跑得動
    perform set_config('request.jwt.claims', hq, true);
    d := public.admin_fin_range_tx(s1, v_today, v_today);
    msg := msg || case when exists (select 1 from jsonb_array_elements((public.admin_inv_moves_tx(s1, i1))->'rows') e where e->>'doc_no' like 'TR-S01-%')
                        and exists (select 1 from jsonb_array_elements(d->'expenses') e where e->'doc'->>'kind' = 'transfer' and (e->>'amount')::int = -300)
                        and not exists (select 1 from jsonb_array_elements((public.admin_inv_buys_tx(s1, v_today, v_today))->'rows') e where e->>'name' = '退調測試漂白水')
                        and (select (e->>'returned')::int from jsonb_array_elements((public.admin_inv_receipts_tx(s1, v_today, v_today))->'receipts') e where (e->>'id')::uuid = rec) = 300
                       then '✅' else '🔴' end || ' ⓖ 庫存異動、每月費用、進貨紀錄、進貨單清單都認得退貨與調撥' || chr(10);
    -- ⓗ 沒登入
    perform set_config('request.jwt.claims', '', true);
    msg := msg || case when (public.admin_inv_transfers_tx(s1, v_today, v_today))->>'reason' = 'forbidden' and coalesce((public.admin_inv_return_void_tx(rt, 'x'))->>'reason', '') in ('not_found', 'forbidden')
                       then '✅' else '🔴' end || ' ⓗ 沒登入的看不到也改不了';
    raise exception 'migi_rollback';
  exception when others then
    perform set_config('request.jwt.claims', '', true);
    perform set_config('migi.rt', msg || case when sqlerrm = 'migi_rollback' then '' else chr(10) || '🔴 測到一半出錯：' || sqlerrm end, true);
  end;
end $$;

-- 驗證
select
  case when (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname in ('admin_inv_return_save_tx', 'admin_inv_return_refunded_tx', 'admin_inv_return_void_tx',
              'admin_inv_transfers_tx', 'admin_inv_transfer_tx', 'admin_inv_transfer_save_tx', 'admin_inv_transfer_receive_tx', 'admin_inv_transfer_cancel_tx')) = 8
        and not exists (select 1 from pg_proc where pronamespace = 'public'::regnamespace and (proname like 'admin\_inv\_return%' or proname like 'admin\_inv\_transfer%') and has_function_privilege('anon', oid, 'execute'))
        and (select bool_and(relrowsecurity) from pg_class where oid in ('public.inv_returns'::regclass, 'public.inv_return_lines'::regclass, 'public.inv_transfers'::regclass, 'public.inv_transfer_lines'::regclass))
        and not has_table_privilege('anon', 'public.inv_returns', 'select') and not has_table_privilege('authenticated', 'public.inv_transfers', 'select')
       then '✅' else '🔴' end || ' 八支新函式只有登入的人能用，四張表外面讀不到'  as "① 函式與權限",
  coalesce(nullif(current_setting('migi.rt', true), ''), '🔴 沒有測試訊息')  as "② 行為測試",
  case when not exists (select 1 from staff where name like '退調測試%') and not exists (select 1 from inv_items where name like '退調測試%') and (select count(*) from inv_returns) = 0 and (select count(*) from inv_transfers) = 0
       then '✅' else '🔴' end || ' 測試造的東西都還原了'  as "③ 沒留東西";
