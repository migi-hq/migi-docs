/* ============================================================
   應付與付款排程（2026-12-13 使用者：「未來月結會有無數家」→ 看過預覽「照妳建議」）

   只管月結的供應商。當場付清的（全聯、紅家…）完全不進這裡。
     貨到了      開進貨單，費用照舊記在收貨那天（這一份不動）
     發票來了    登記帳單：勾這張發票包含哪幾張進貨單，號碼填一次 ⇒ 帶進每一張進貨單
     付錢了      按已付款，只記錢付出去了，不會再記一筆費用

   使用者拍板：
     · 每家各自設「結帳日」「付款日」（例：月底結、隔月 10 號付），取代原本的「月結幾天」
     · 只給收據的月結廠商，帳單的發票號碼可以空著
     · 水電、電話、房租先不放進來，只做進貨單

   「算不算月結」記在進貨單自己身上（pay_later，入庫那一刻照供應商當時的設定）：
   供應商日後改條件，不會讓以前付過錢的單突然變成還沒付。補登的歷史進貨一律不算。
   ============================================================ */

-- ── ① 供應商：結帳日、付款日 ───────────────────────────────────
alter table public.inv_suppliers
  add column if not exists close_day smallint check (close_day between 1 and 31),   -- 31 ＝ 月底
  add column if not exists pay_month smallint check (pay_month between 0 and 3),    -- 0 當月、1 隔月、2 隔兩個月…
  add column if not exists pay_day   smallint check (pay_day between 1 and 31);     -- 31 ＝ 月底
comment on column public.inv_suppliers.close_day is '月結：每月幾號結帳，31 ＝ 月底。只有 pay_terms = monthly 才有值';
comment on column public.inv_suppliers.pay_month is '月結：結帳之後隔幾個月付（0 當月、1 隔月）';
comment on column public.inv_suppliers.pay_day   is '月結：幾號付，31 ＝ 月底';
comment on column public.inv_suppliers.pay_days  is '停用（2026-12-13 起改用 close_day／pay_month／pay_day）';

-- ── ② 帳單 ───────────────────────────────────────────────
create table if not exists public.inv_bills (
  id          uuid primary key default gen_random_uuid(),
  org_id      uuid not null references public.orgs(id),
  store_id    uuid not null references public.stores(id),
  supplier_id uuid not null references public.inv_suppliers(id),
  period_on   date not null,                        -- 這張帳單的結帳日（畫面上寫「11 月」）
  invoice_no  text check (char_length(invoice_no) <= 30),
  amount      bigint not null check (amount > 0),   -- 廠商要收的錢
  due_on      date not null,
  note        text check (char_length(note) <= 200),
  status      text not null default 'open' check (status in ('open', 'paid', 'cancelled')),
  paid_on     date,
  pay_method  text check (pay_method in ('cash', 'transfer', 'card')),
  paid_by_staff_id    uuid references public.staff(id),
  created_by_staff_id uuid references public.staff(id),
  updated_by_staff_id uuid references public.staff(id),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  constraint inv_bills_paid check ((status = 'paid') = (paid_on is not null and pay_method is not null))
);
alter table public.inv_bills enable row level security;   -- 0 policy：只有下面的函式進得去
create index if not exists ix_inv_bills_store on public.inv_bills (store_id, status, due_on);
comment on table public.inv_bills is '月結供應商的帳單：一張發票對好幾張進貨單（inv_receipts.bill_id）。付款只記在這裡，不寫 fin_entries（費用收貨那天就記了）';

alter table public.inv_receipts
  add column if not exists pay_later boolean not null default false,
  add column if not exists bill_id uuid references public.inv_bills(id);
create index if not exists ix_inv_receipts_bill on public.inv_receipts (bill_id) where bill_id is not null;
create index if not exists ix_inv_receipts_unbilled on public.inv_receipts (store_id, supplier_id) where pay_later and bill_id is null;
comment on column public.inv_receipts.pay_later is '入庫那一刻這家是月結 ⇒ true（觸發器寫，之後供應商改條件不影響）';

create or replace function public._inv_receipt_pay_later() returns trigger
language plpgsql security definer set search_path to 'public' as $f$
begin
  new.pay_later := not coalesce(new.is_history, false)
                   and exists (select 1 from inv_suppliers s where s.id = new.supplier_id and s.pay_terms = 'monthly');
  return new;
end $f$;
revoke execute on function public._inv_receipt_pay_later() from public, anon, authenticated;
drop trigger if exists trg_inv_receipts_pay_later on public.inv_receipts;
create trigger trg_inv_receipts_pay_later before insert on public.inv_receipts
  for each row execute function public._inv_receipt_pay_later();

-- ── ③ 日期怎麼算，只有這兩支 ─────────────────────────────────
-- 某年某月的第 N 天；31 或超過那個月的天數 ⇒ 月底
create or replace function public._month_day(p_month date, p_day int) returns date
language sql immutable set search_path to 'public' as $f$
  select least(date_trunc('month', p_month)::date + greatest(p_day, 1) - 1,
               (date_trunc('month', p_month) + interval '1 month - 1 day')::date);
$f$;
-- 這一天收的貨算在哪一次結帳（結帳日當天收的算這一次）
create or replace function public._inv_close_on(p_date date, p_close int) returns date
language sql immutable set search_path to 'public' as $f$
  select case when p_date <= public._month_day(p_date, coalesce(p_close, 31)) then public._month_day(p_date, coalesce(p_close, 31))
              else public._month_day((date_trunc('month', p_date) + interval '1 month')::date, coalesce(p_close, 31)) end;
$f$;
create or replace function public._inv_due_on(p_close_on date, p_month int, p_day int) returns date
language sql immutable set search_path to 'public' as $f$
  select public._month_day((date_trunc('month', p_close_on) + make_interval(months => coalesce(p_month, 1)))::date, coalesce(p_day, 31));
$f$;
revoke execute on function public._month_day(date, int), public._inv_close_on(date, int), public._inv_due_on(date, int, int) from public, anon, authenticated;

-- 發票號碼寫進進貨單，那幾筆每月費用的憑證跟著改（原本寫在 admin_inv_receipt_invoice_tx 裡，帳單也要用 ⇒ 搬出來共用）
create or replace function public._inv_set_invoice(p_receipts uuid[], p_no text, p_staff uuid) returns void
language plpgsql security definer set search_path to 'public' as $f$
begin
  update inv_receipts set invoice_no = p_no where id = any(p_receipts);
  update fin_entries e
     set voucher = case when p_no is not null then 'invoice'
                        else (select s.voucher from inv_receipts r join inv_suppliers s on s.id = r.supplier_id
                               where r.id = e.receipt_id and s.voucher in ('receipt', 'none')) end,
         updated_by_staff_id = p_staff, updated_at = now()
   where e.receipt_id = any(p_receipts) and e.deleted_at is null;
end $f$;
revoke execute on function public._inv_set_invoice(uuid[], text, uuid) from public, anon, authenticated;

-- ── ④ 應付頁要的全部資料 ──────────────────────────────────────
create or replace function public.admin_inv_payables_tx(p_store uuid) returns jsonb
language plpgsql stable security definer set search_path to 'public' as $f$
declare
  v_org uuid := public.current_org_id();
begin
  if not coalesce(public.can('finance.write'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與老闆可以看應付與付款');
  end if;
  return jsonb_build_object('ok', true,
    'today', (now() at time zone 'Asia/Taipei')::date,
    -- 有幾家設成月結：一家都沒有時，畫面要說怎麼開始
    'monthly', (select count(*) from inv_suppliers where org_id = v_org and is_active and pay_terms = 'monthly'),
    'suppliers', (
      select coalesce(jsonb_object_agg(s.id, jsonb_build_object('name', s.name, 'voucher', s.voucher,
               'pay_methods', coalesce(to_jsonb(s.pay_methods), '[]'::jsonb),
               'bank', jsonb_build_object('name', s.bank_name, 'branch', s.bank_branch, 'account', s.bank_account, 'holder', s.bank_holder))), '{}'::jsonb)
        from inv_suppliers s
       where s.org_id = v_org
         and (s.pay_terms = 'monthly' or exists (select 1 from inv_bills b where b.supplier_id = s.id))),
    'bills', (
      select coalesce(jsonb_agg(jsonb_build_object('id', b.id, 'supplier_id', b.supplier_id, 'period_on', b.period_on, 'invoice_no', b.invoice_no,
               'amount', b.amount, 'due_on', b.due_on, 'note', b.note, 'status', b.status, 'paid_on', b.paid_on, 'pay_method', b.pay_method,
               'paid_by', (select name from staff where id = b.paid_by_staff_id),
               'by_name', (select name from staff where id = b.created_by_staff_id),
               'receipts', (select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'doc_no', r.doc_no, 'date', r.received_on, 'total', r.total)
                                                      order by r.received_on, r.doc_no), '[]'::jsonb) from inv_receipts r where r.bill_id = b.id))
               order by b.due_on, b.created_at), '[]'::jsonb)
        from inv_bills b
       where b.org_id = v_org and b.store_id = p_store
         and (b.status = 'open' or (b.status = 'paid' and b.paid_on > current_date - 400))),
    -- 還沒收到發票的：一家一次結帳一列
    'unbilled', (
      select coalesce(jsonb_agg(jsonb_build_object('supplier_id', g.supplier_id, 'close_on', g.close_on,
               'due_on', public._inv_due_on(g.close_on, g.pay_month, g.pay_day), 'receipts', g.receipts) order by g.close_on, g.name), '[]'::jsonb)
        from (select r.supplier_id, s.name, s.pay_month, s.pay_day, public._inv_close_on(r.received_on, s.close_day) as close_on,
                     jsonb_agg(jsonb_build_object('id', r.id, 'doc_no', r.doc_no, 'date', r.received_on, 'total', r.total, 'invoice_no', r.invoice_no)
                               order by r.received_on, r.doc_no) as receipts
                from inv_receipts r join inv_suppliers s on s.id = r.supplier_id
               where r.org_id = v_org and r.store_id = p_store and r.pay_later and r.bill_id is null and r.status = 'posted'
               group by r.supplier_id, s.name, s.pay_month, s.pay_day, public._inv_close_on(r.received_on, s.close_day)) g));
end $f$;

-- ── ⑤ 收到發票：登記帳單 ──────────────────────────────────────
create or replace function public.admin_inv_bill_save_tx(p_store uuid, p_supplier uuid, p_receipts uuid[], p_invoice_no text, p_amount bigint, p_due date, p_note text default null)
returns jsonb
language plpgsql security definer set search_path to 'public' as $f$
declare
  v_org   uuid := public.current_org_id();
  v_staff uuid := (select staff_id from public.current_staff());
  v_no    text := nullif(upper(btrim(coalesce(p_invoice_no, ''))), '');
  v_note  text := nullif(left(btrim(coalesce(p_note, '')), 200), '');
  v_ids   uuid[];
  v_n     int;
  v_sum   bigint;
  v_last  date;
  v_id    uuid;
  s       inv_suppliers%rowtype;
begin
  if not coalesce(public.can('finance.write'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與老闆可以登記帳單');
  end if;
  select * into s from inv_suppliers where id = p_supplier and org_id = v_org;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'bad_supplier', 'message', '找不到這個供應商');
  end if;
  v_ids := (select array_agg(distinct x) from unnest(p_receipts) x where x is not null);
  if v_ids is null then
    return jsonb_build_object('ok', false, 'reason', 'no_receipts', 'message', '至少要勾一張進貨單');
  end if;
  perform 1 from inv_receipts where id = any(v_ids) for update;
  select count(*), coalesce(sum(total), 0), max(received_on) into v_n, v_sum, v_last
    from inv_receipts
   where id = any(v_ids) and org_id = v_org and store_id = p_store and supplier_id = p_supplier
     and status = 'posted' and pay_later and bill_id is null;
  if v_n <> cardinality(v_ids) then
    return jsonb_build_object('ok', false, 'reason', 'stale', 'message', '有進貨單已經作廢或登記在別張帳單了，請重新整理再試一次');
  end if;
  if char_length(v_no) > 30 then
    return jsonb_build_object('ok', false, 'reason', 'too_long', 'message', '發票號碼最多 30 個字');
  end if;
  if v_no is null and s.voucher = 'invoice' then
    return jsonb_build_object('ok', false, 'reason', 'need_invoice', 'message', '這家會給統一發票，請填發票號碼');
  end if;
  -- 同一家、同一個號碼已經登記過 ⇒ 擋，不然會付兩次
  if v_no is not null and exists (select 1 from inv_bills where org_id = v_org and supplier_id = p_supplier and invoice_no = v_no and status <> 'cancelled') then
    return jsonb_build_object('ok', false, 'reason', 'dup_invoice', 'message', s.name || ' 的發票 ' || v_no || ' 已經登記過了');
  end if;
  if p_amount is null or p_amount <= 0 then
    return jsonb_build_object('ok', false, 'reason', 'bad_amount', 'message', '帳單金額要大於 0');
  end if;
  if p_amount <> v_sum and v_note is null then
    return jsonb_build_object('ok', false, 'reason', 'need_note', 'sum', v_sum,
      'message', '帳單金額跟進貨單合計差 ' || to_char(abs(p_amount - v_sum), 'FM999,999,999') || ' 元，請在備註寫原因');
  end if;
  if p_due is null or p_due < v_last then
    return jsonb_build_object('ok', false, 'reason', 'bad_due', 'message', '到期日不能比最後一次收貨早');
  end if;
  insert into inv_bills (org_id, store_id, supplier_id, period_on, invoice_no, amount, due_on, note, created_by_staff_id, updated_by_staff_id)
  values (v_org, p_store, p_supplier, public._inv_close_on(v_last, s.close_day), v_no, p_amount, p_due, v_note, v_staff, v_staff)
  returning id into v_id;
  update inv_receipts set bill_id = v_id where id = any(v_ids);
  if v_no is not null then
    perform public._inv_set_invoice(v_ids, v_no, v_staff);
  end if;
  return jsonb_build_object('ok', true, 'id', v_id, 'n', v_n, 'amount', p_amount, 'due_on', p_due);
end $f$;

-- ── ⑥ 已付款（可以一次好幾張）：只記錄，不會真的轉帳、不寫每月費用 ───────────
-- p_items：[{ id, method }]
create or replace function public.admin_inv_bill_pay_tx(p_items jsonb, p_paid_on date) returns jsonb
language plpgsql security definer set search_path to 'public' as $f$
declare
  v_org   uuid := public.current_org_id();
  v_staff uuid := (select staff_id from public.current_staff());
  v_today date := (now() at time zone 'Asia/Taipei')::date;
  v_n     int;
  v_sum   bigint;
begin
  if not coalesce(public.can('finance.write'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與老闆可以登記付款');
  end if;
  if p_paid_on is null or p_paid_on > v_today or p_paid_on < v_today - 400 then
    return jsonb_build_object('ok', false, 'reason', 'bad_date', 'message', '付款日不對：不能是未來的日期');
  end if;
  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    return jsonb_build_object('ok', false, 'reason', 'no_items', 'message', '至少要選一筆');
  end if;
  if exists (select 1 from jsonb_array_elements(p_items) x where coalesce(x->>'method', '') not in ('cash', 'transfer', 'card')) then
    return jsonb_build_object('ok', false, 'reason', 'bad_method', 'message', '請選付款方式');
  end if;
  perform 1 from inv_bills where id in (select (x->>'id')::uuid from jsonb_array_elements(p_items) x) for update;
  select count(*), coalesce(sum(b.amount), 0) into v_n, v_sum
    from inv_bills b where b.org_id = v_org and b.status = 'open' and b.id in (select (x->>'id')::uuid from jsonb_array_elements(p_items) x);
  if v_n <> jsonb_array_length(p_items) then
    return jsonb_build_object('ok', false, 'reason', 'stale', 'message', '有帳單已經付過或取消了，請重新整理再試一次');
  end if;
  update inv_bills b set status = 'paid', paid_on = p_paid_on, pay_method = x.i->>'method',
         paid_by_staff_id = v_staff, updated_by_staff_id = v_staff, updated_at = now()
    from jsonb_array_elements(p_items) x(i) where b.id = (x.i->>'id')::uuid;
  return jsonb_build_object('ok', true, 'n', v_n, 'amount', v_sum);
end $f$;

-- 按錯了：已付款 → 回到還沒付
create or replace function public.admin_inv_bill_unpay_tx(p_id uuid) returns jsonb
language plpgsql security definer set search_path to 'public' as $f$
declare v_org uuid := public.current_org_id(); v_staff uuid := (select staff_id from public.current_staff());
begin
  if not coalesce(public.can('finance.write'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與老闆可以改付款紀錄');
  end if;
  update inv_bills set status = 'open', paid_on = null, pay_method = null, paid_by_staff_id = null, updated_by_staff_id = v_staff, updated_at = now()
   where id = p_id and org_id = v_org and status = 'paid';
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'stale', 'message', '這張帳單現在不是已付款，請重新整理');
  end if;
  return jsonb_build_object('ok', true);
end $f$;

-- 登記錯了：取消帳單，進貨單回到「還沒收到發票」。付過的要先取消付款
create or replace function public.admin_inv_bill_cancel_tx(p_id uuid) returns jsonb
language plpgsql security definer set search_path to 'public' as $f$
declare
  v_org uuid := public.current_org_id(); v_staff uuid := (select staff_id from public.current_staff());
  b inv_bills%rowtype; v_ids uuid[];
begin
  if not coalesce(public.can('finance.write'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與老闆可以取消帳單');
  end if;
  select * into b from inv_bills where id = p_id and org_id = v_org for update;
  if not found or b.status = 'cancelled' then
    return jsonb_build_object('ok', false, 'reason', 'stale', 'message', '這張帳單已經取消了，請重新整理');
  end if;
  if b.status = 'paid' then
    return jsonb_build_object('ok', false, 'reason', 'paid', 'message', '這張已經付款了，要先取消付款才能取消帳單');
  end if;
  v_ids := (select array_agg(id) from inv_receipts where bill_id = p_id);
  if b.invoice_no is not null then
    perform public._inv_set_invoice(v_ids, null, v_staff);
  end if;
  update inv_receipts set bill_id = null where bill_id = p_id;
  update inv_bills set status = 'cancelled', updated_by_staff_id = v_staff, updated_at = now() where id = p_id;
  return jsonb_build_object('ok', true);
end $f$;

revoke execute on function public.admin_inv_payables_tx(uuid), public.admin_inv_bill_save_tx(uuid, uuid, uuid[], text, bigint, date, text),
  public.admin_inv_bill_pay_tx(jsonb, date), public.admin_inv_bill_unpay_tx(uuid), public.admin_inv_bill_cancel_tx(uuid) from public, anon;
grant execute on function public.admin_inv_payables_tx(uuid), public.admin_inv_bill_save_tx(uuid, uuid, uuid[], text, bigint, date, text),
  public.admin_inv_bill_pay_tx(jsonb, date), public.admin_inv_bill_unpay_tx(uuid), public.admin_inv_bill_cancel_tx(uuid) to authenticated;

-- ── ⑦ 既有函式各改一小段（對不上就整份停，不會改到一半）─────────────────
create function pg_temp._rep(d text, o text, n text) returns text language plpgsql as $p$
begin
  d := replace(d, chr(13), ''); o := replace(o, chr(13), ''); n := replace(n, chr(13), '');
  if (length(d) - length(replace(d, o, ''))) / length(o) <> 1 then raise exception '對不上：%', left(o, 80); end if;
  return replace(d, o, n);
end $p$;

do $$
declare d text;
begin
  -- 補發票號碼：改用共用那一支；已經登記帳單的到應付頁改
  d := pg_get_functiondef('public.admin_inv_receipt_invoice_tx(uuid,text)'::regprocedure);
  d := pg_temp._rep(d, $q$  if char_length(v_no) > 30 then$q$, $q$  if r.bill_id is not null then
    return jsonb_build_object('ok', false, 'reason', 'in_bill', 'message', '這張已經登記在帳單裡，發票號碼請到「應付與付款排程」改');
  end if;
  if char_length(v_no) > 30 then$q$);
  d := pg_temp._rep(d, $q$  update inv_receipts set invoice_no = v_no where id = p_id;
  -- 每月費用那幾筆的憑證：有號碼＝統一發票；拿掉＝回到這家供應商通常給的
  update fin_entries
     set voucher = case when v_no is not null then 'invoice'
                        else (select s.voucher from inv_suppliers s where s.id = r.supplier_id and s.voucher in ('receipt', 'none')) end,
         updated_by_staff_id = v_staff, updated_at = now()
   where receipt_id = p_id and deleted_at is null;$q$, $q$  perform public._inv_set_invoice(array[p_id], v_no, v_staff);$q$);
  execute d;

  -- 作廢進貨單：登記在帳單裡的要先取消帳單（不然帳單金額會多出一張不存在的貨）
  d := pg_get_functiondef('public.admin_inv_receipt_void_tx(uuid,text)'::regprocedure);
  execute pg_temp._rep(d, $q$'message', '這張已經作廢了');
  end if;$q$, $q$'message', '這張已經作廢了');
  end if;
  if r.bill_id is not null then
    return jsonb_build_object('ok', false, 'reason', 'in_bill', 'message', '這張已經登記在帳單裡，請先到「應付與付款排程」取消那張帳單');
  end if;$q$);

  -- 進貨單明細：多回「月結」與那張帳單
  d := pg_get_functiondef('public.admin_inv_receipt_tx(uuid)'::regprocedure);
  execute pg_temp._rep(d, $q$'po_id', r.po_id, 'po_no',$q$, $q$'pay_later', r.pay_later,
                                  'bill', (select jsonb_build_object('id', b.id, 'status', b.status, 'due_on', b.due_on, 'paid_on', b.paid_on)
                                             from inv_bills b where b.id = r.bill_id),
                                  'po_id', r.po_id, 'po_no',$q$);

  -- 進貨清單：「還沒收到發票」看這張單自己是不是月結
  d := pg_get_functiondef('public.admin_inv_receipts_tx(uuid,date,date)'::regprocedure);
  execute pg_temp._rep(d, $q$'invoice_no', r.invoice_no, 'note', r.note,$q$, $q$'invoice_no', r.invoice_no, 'pay_later', r.pay_later, 'billed', r.bill_id is not null, 'note', r.note,$q$);

  -- 供應商：讀
  d := pg_get_functiondef('public.admin_inv_overview_tx(uuid)'::regprocedure);
  execute pg_temp._rep(d, $q$'pay_days', p.pay_days,$q$, $q$'pay_days', p.pay_days, 'close_day', p.close_day, 'pay_month', p.pay_month, 'pay_day', p.pay_day,$q$);

  -- 供應商：存。舊版畫面不會送 pay_day ⇒ 保留原值（沒有就月底結、隔月底付）
  d := pg_get_functiondef('public.admin_inv_supplier_save_tx(uuid,jsonb)'::regprocedure);
  d := pg_temp._rep(d, $q$  v_id      uuid;
begin$q$, $q$  v_id      uuid;
  v_close   int;
  v_pm      int;
  v_pd      int;
begin$q$);
  d := pg_temp._rep(d, $q$    if v_pdays <> round(v_pdays) or v_pdays not between 1 and 180 then
      return jsonb_build_object('ok', false, 'reason', 'bad_pay_days', 'message', '月結天數要是 1～180 的整數');
    end if;
  else$q$, $q$    if v_pdays <> round(v_pdays) or v_pdays not between 1 and 180 then
      return jsonb_build_object('ok', false, 'reason', 'bad_pay_days', 'message', '月結天數要是 1～180 的整數');
    end if;
    if d ? 'pay_day' then
      if coalesce(d->>'pay_day', '') !~ '^[0-9]{1,2}$' or (d->>'pay_day')::int not between 1 and 31 then
        return jsonb_build_object('ok', false, 'reason', 'bad_pay_day', 'message', '月結的供應商要選幾號付款');
      end if;
      if coalesce(d->>'close_day', '31') !~ '^[0-9]{1,2}$' or coalesce(d->>'close_day', '31')::int not between 1 and 31
         or coalesce(d->>'pay_month', '1') !~ '^[0-3]$' then
        return jsonb_build_object('ok', false, 'reason', 'bad_close', 'message', '結帳日或付款月份不對');
      end if;
      v_close := coalesce(d->>'close_day', '31')::int; v_pm := coalesce(d->>'pay_month', '1')::int; v_pd := (d->>'pay_day')::int;
      if v_pm = 0 and v_pd <= v_close then
        return jsonb_build_object('ok', false, 'reason', 'bad_pay_day', 'message', '當月付款的話，付款日要在結帳日之後');
      end if;
    else
      select coalesce(x.close_day, 31), coalesce(x.pay_month, 1), coalesce(x.pay_day, 31) into v_close, v_pm, v_pd from inv_suppliers x where x.id = p_id;
      v_close := coalesce(v_close, 31); v_pm := coalesce(v_pm, 1); v_pd := coalesce(v_pd, 31);
    end if;
  else$q$);
  execute pg_temp._rep(d, $q$         pay_days     = v_pdays,$q$, $q$         pay_days     = v_pdays, close_day = v_close, pay_month = v_pm, pay_day = v_pd,$q$);

  -- 首頁「要處理的事」：已過期或 3 天內要付的
  d := pg_get_functiondef('public.admin_home_tx(uuid,text)'::regprocedure);
  execute pg_temp._rep(d, $q$    'todo', jsonb_build_object($q$, $q$    'todo', jsonb_build_object(
      'payables', (select jsonb_build_object('n', count(*), 'amount', coalesce(sum(b.amount), 0),
                            'late', count(*) filter (where b.due_on < (now() at time zone 'Asia/Taipei')::date),
                            'store', (array_agg(b.store_id order by b.due_on))[1])
                     from inv_bills b where b.store_id = any(v_stores) and b.status = 'open'
                      and b.due_on <= (now() at time zone 'Asia/Taipei')::date + 3),$q$);
end $$;

-- ⚠ 跑的時候第 9 項紅了，函式沒錯：把「取消」和「查結果」寫在同一句，那一句看不到自己剛改的資料。
--   已用 sql/checks/2026-12-13_驗取消付款與取消帳單.sql 一步一句重驗，四項全過
-- ── ⑧ 驗證：子交易裡用老闆的身分走一遍，走完退掉 ─────────────────────
do $$
declare
  v_org uuid := '11111111-1111-1111-1111-111111111111';
  v_s   uuid := '22222222-2222-2222-2222-222222222222';
  t     date := (now() at time zone 'Asia/Taipei')::date;
  j jsonb; v_sup uuid; v_one uuid; r1 uuid; r2 uuid; r3 uuid; b uuid; b2 uuid; v_e0 int; m text := '';
  ok boolean;
begin
  begin
    perform set_config('request.jwt.claims', jsonb_build_object('sub', (select auth_uid from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1), 'role', 'authenticated')::text, true);
    -- 日期：月底結隔月 10 號、25 號結隔月底（含 2 月）、結帳日隔天收的算下一次
    ok := public._inv_due_on(public._inv_close_on('2026-11-05', 31), 1, 10) = '2026-12-10' and public._inv_close_on('2026-11-26', 25) = '2026-12-25'
      and public._inv_close_on('2026-11-25', 25) = '2026-11-25' and public._inv_due_on('2027-01-31', 1, 31) = '2027-02-28' and public._inv_close_on('2026-12-28', 25) = '2027-01-25';
    m := m || case when ok then '✅' else '🔴' end || ' 日期算法五種都對' || E'\n';

    j := public.admin_inv_supplier_save_tx(null, '{"name":"測試月結行","pay_terms":"monthly","close_day":31,"pay_month":1,"pay_day":10,"voucher":"invoice","pay_methods":["transfer"]}');
    v_sup := (j->>'id')::uuid;
    j := public.admin_inv_supplier_save_tx(null, '{"name":"測試現付行","pay_terms":"on_receipt","voucher":"invoice"}');
    v_one := (j->>'id')::uuid;
    j := public.admin_inv_supplier_save_tx(null, '{"name":"測試壞設定","pay_terms":"monthly","close_day":20,"pay_month":0,"pay_day":10}');
    m := m || case when v_sup is not null and v_one is not null and j->>'reason' = 'bad_pay_day' then '✅' else '🔴' end || ' 供應商存得進去；當月付但比結帳日早會擋' || E'\n';

    j := public.admin_inv_receipt_post_tx(v_s, v_sup, t - 1, null, null, '[{"kind":"expense","category_code":"ops_clean_sup","amount":1000,"note":"測試衛生紙"}]'); r1 := (j->>'id')::uuid;
    j := public.admin_inv_receipt_post_tx(v_s, v_sup, t, null, null, '[{"kind":"expense","category_code":"ops_clean_sup","amount":920,"note":"測試芳香劑"}]'); r2 := (j->>'id')::uuid;
    j := public.admin_inv_receipt_post_tx(v_s, v_one, t, null, null, '[{"kind":"expense","category_code":"ops_clean_sup","amount":500,"note":"測試現付"}]'); r3 := (j->>'id')::uuid;
    select count(*) into v_e0 from fin_entries where receipt_id in (r1, r2) and deleted_at is null;
    ok := (select bool_and(pay_later) from inv_receipts where id in (r1, r2)) and not (select pay_later from inv_receipts where id = r3);
    m := m || case when ok then '✅' else '🔴' end || ' 月結的進貨單進應付，當場付清的不進' || E'\n';

    j := public.admin_inv_bill_save_tx(v_s, v_sup, array[r1, r2], '', 1920, t + 20);
    ok := j->>'reason' = 'need_invoice';
    j := public.admin_inv_bill_save_tx(v_s, v_sup, array[r1, r2], 'zz11223344', 1900, t + 20);
    ok := ok and j->>'reason' = 'need_note';
    j := public.admin_inv_bill_save_tx(v_s, v_sup, array[r1, r3], 'zz11223344', 1500, t + 20);
    ok := ok and j->>'reason' = 'stale';
    m := m || case when ok then '✅' else '🔴' end || ' 沒填號碼、金額不合沒寫原因、混到別家的單：三種都擋' || E'\n';

    j := public.admin_inv_bill_save_tx(v_s, v_sup, array[r1, r2], 'zz11223344', 1920, t + 20); b := (j->>'id')::uuid;
    ok := (j->>'ok')::boolean and (select count(*) from inv_receipts where bill_id = b and invoice_no = 'ZZ11223344') = 2
      and (select bool_and(voucher = 'invoice') from fin_entries where receipt_id in (r1, r2) and deleted_at is null);
    m := m || case when ok then '✅' else '🔴 ' || j::text end || ' 登記帳單：號碼帶進兩張進貨單、每月費用憑證跟著變發票' || E'\n';

    ok := (public.admin_inv_receipt_void_tx(r1, '測試'))->>'reason' = 'in_bill' and (public.admin_inv_receipt_invoice_tx(r1, 'AA'))->>'reason' = 'in_bill';
    m := m || case when ok then '✅' else '🔴' end || ' 在帳單裡的進貨單不能作廢、不能單獨改號碼' || E'\n';

    j := public.admin_inv_payables_tx(v_s);
    ok := exists (select 1 from jsonb_array_elements(j->'bills') x where x->>'id' = b::text and jsonb_array_length(x->'receipts') = 2)
      and not exists (select 1 from jsonb_array_elements(j->'unbilled') x where x->>'supplier_id' in (v_sup::text, v_one::text));
    m := m || case when ok then '✅' else '🔴' end || ' 應付頁讀得到那張帳單' || E'\n';

    j := public.admin_inv_bill_pay_tx(jsonb_build_array(jsonb_build_object('id', b, 'method', 'transfer')), t);
    ok := (j->>'ok')::boolean and (public.admin_inv_bill_pay_tx(jsonb_build_array(jsonb_build_object('id', b, 'method', 'cash')), t))->>'reason' = 'stale'
      and (select count(*) from fin_entries where receipt_id in (r1, r2) and deleted_at is null) = v_e0
      and (public.admin_inv_bill_cancel_tx(b))->>'reason' = 'paid';
    m := m || case when ok then '✅' else '🔴 ' || j::text end || ' 已付款：不能付兩次、每月費用沒有多一筆、付過的不能直接取消' || E'\n';

    ok := ((public.admin_inv_bill_unpay_tx(b))->>'ok')::boolean and ((public.admin_inv_bill_cancel_tx(b))->>'ok')::boolean
      and (select bool_and(bill_id is null and invoice_no is null) from inv_receipts where id in (r1, r2));
    j := public.admin_inv_payables_tx(v_s);
    ok := ok and exists (select 1 from jsonb_array_elements(j->'unbilled') x where x->>'supplier_id' = v_sup::text)
      and ((public.admin_inv_receipt_void_tx(r1, '測試'))->>'ok')::boolean;
    m := m || case when ok then '✅' else '🔴' end || ' 取消付款、取消帳單：進貨單回到還沒收到發票，又可以作廢' || E'\n';

    perform set_config('request.jwt.claims', '', true);
    raise exception 'migi_rollback';
  exception when others then
    perform set_config('request.jwt.claims', '', true);
    perform set_config('migi.a', m || case when sqlerrm = 'migi_rollback' then '（測試資料都退掉了）' else '🔴 中途出錯：' || sqlerrm end, true);
  end;
end $$;

select * from (values
  (1, '行為（九項都要打勾）', current_setting('migi.a', true), (length(current_setting('migi.a', true)) - length(replace(current_setting('migi.a', true), '✅', ''))) = 9 and current_setting('migi.a', true) not like '%🔴%'),
  (2, '沒有留下測試資料', (select count(*) from inv_suppliers where name like '測試%')::text, not exists (select 1 from inv_suppliers where name like '測試%') and not exists (select 1 from inv_bills)),
  (3, '五支要登入才叫得動、各一個版本', null, (select count(*) = 5 and bool_and(has_function_privilege('authenticated', oid, 'execute') and not has_function_privilege('anon', oid, 'execute')) from pg_proc where proname in ('admin_inv_payables_tx','admin_inv_bill_save_tx','admin_inv_bill_pay_tx','admin_inv_bill_unpay_tx','admin_inv_bill_cancel_tx'))),
  (4, '內部五支前端叫不到', null, (select count(*) = 5 and not bool_or(has_function_privilege('authenticated', oid, 'execute') or has_function_privilege('anon', oid, 'execute')) from pg_proc where proname in ('_month_day','_inv_close_on','_inv_due_on','_inv_set_invoice','_inv_receipt_pay_later'))),
  (5, '改過的七支都還叫得動', null, (select count(*) = 7 and bool_and(has_function_privilege('authenticated', oid, 'execute')) from pg_proc where proname in ('admin_inv_receipt_invoice_tx','admin_inv_receipt_void_tx','admin_inv_receipt_tx','admin_inv_receipts_tx','admin_inv_overview_tx','admin_inv_supplier_save_tx','admin_home_tx'))),
  (6, '既有的進貨單都不算月結', (select count(*) from inv_receipts where pay_later)::text, not exists (select 1 from inv_receipts where pay_later)),
  (7, '帳單表前端讀不到', null, (select relrowsecurity from pg_class where oid = 'public.inv_bills'::regclass) and not has_table_privilege('anon', 'public.inv_bills', 'select') and not has_table_privilege('authenticated', 'public.inv_bills', 'select'))
) v(序, 檢查, 實際, 通過);
