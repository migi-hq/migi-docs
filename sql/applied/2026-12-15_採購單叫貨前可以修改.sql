-- ============================================================
-- 2026-12-15 採購單：跟廠商叫貨之前都能修改
--
-- 使用者：「送出前都要能修改」。在此之前開了就不能改，打錯只能取消重開。
--   能改   還沒叫貨的（等老闆核准、待叫貨），供應商、品項、數量、金額、日期鐘點、備註全部都能改；單號不變
--   不能改 已經叫貨（傳到群組或標記已叫貨）、收過貨、已結束的 —— 那是跟廠商講好的內容，要改就取消重開
--   核准   老闆與總部改 ⇒ 狀態不變；店長改 ⇒ 超過門檻而且比原本更貴才要（重新）核准，改便宜或只改日期不用
--   紀錄   edited_at、edited_by_staff_id：最後一次誰在什麼時候改的
--
-- 同日使用者：「叫貨日系統自動抓時間，所以只有收貨日要指定」⇒ 開單不再填叫貨日與幾點：
--   叫貨內容寫的是按下傳送（或複製）那一刻的時間，例 12/15 23:53；真的叫了之後固定成 called_at
--   ordered_on（清單上的日期）開單時是今天，真的叫貨那天自動改成那一天；ordered_hour 拿掉（今天稍早才加的）
--
-- 沒有另外寫一支「修改」：開單那支多收一個 p_id，兩邊用同一套檢查。改簽名 ⇒ 先刪舊的、授權補回。
-- p_ordered、p_ordered_hour 留著只是為了還沒更新的畫面送來不會出錯，函式不看它們。
-- ============================================================
drop function if exists public.admin_inv_po_save_tx(uuid, uuid, date, date, text, jsonb, int, int);

alter table public.inv_pos add column if not exists edited_at timestamptz;
alter table public.inv_pos add column if not exists edited_by_staff_id uuid references public.staff(id);
comment on column public.inv_pos.edited_at is '最後一次修改的時間（叫貨之前才能改）；空的＝開單之後沒改過';
comment on column public.inv_pos.edited_by_staff_id is '最後一次是誰改的（從登入身分取）';

create function public.admin_inv_po_save_tx(p_store uuid, p_supplier uuid, p_expected date, p_note text, p_lines jsonb,
                                            p_expected_hour int default null, p_id uuid default null,
                                            p_ordered date default null, p_ordered_hour int default null)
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
  o        inv_pos%rowtype;   -- 修改時：原本那一張
  v_est    numeric := 0;   -- 比門檻用的估計：沒填金額的品項用這間店的平均成本 × 數量估（不然空著就永遠不用核准）
begin
  if not public._inv_can(p_store) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與這間店的店長可以開採購單');
  end if;
  if not exists (select 1 from stores where id = p_store and org_id = v_org and deleted_at is null) then
    return jsonb_build_object('ok', false, 'reason', 'bad_store', 'message', '找不到這間門市');
  end if;
  -- 修改：還沒跟廠商叫貨的才行（叫了就是講好的內容，要改得取消重開）
  if p_id is not null then
    select * into o from inv_pos where id = p_id and org_id = v_org and store_id = p_store for update;
    if not found then
      return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這張採購單');
    end if;
    if o.status not in ('pending', 'sent') or o.called_at is not null or o.line_sent_at is not null
       or exists (select 1 from inv_receipts where po_id = o.id) then
      return jsonb_build_object('ok', false, 'reason', 'locked', 'message', '這張已經叫貨、收過貨或結束了，不能修改。要改請取消後重開一張');
    end if;
  end if;
  if not exists (select 1 from inv_suppliers where id = p_supplier and org_id = v_org and is_active) then
    return jsonb_build_object('ok', false, 'reason', 'bad_supplier', 'message', '請選供應商');
  end if;
  if p_expected is not null and p_expected < v_today then
    return jsonb_build_object('ok', false, 'reason', 'bad_expected', 'message', '希望到貨日不能比今天早');
  end if;
  if coalesce(p_expected_hour, 0) not between 0 and 23 then
    return jsonb_build_object('ok', false, 'reason', 'bad_hour', 'message', '時間要在 0 點到 23 點之間');
  end if;
  if p_expected_hour is not null and p_expected is null then
    return jsonb_build_object('ok', false, 'reason', 'bad_hour', 'message', '請先選希望到貨的日期');
  end if;
  if p_expected = v_today and p_expected_hour < extract(hour from now() at time zone 'Asia/Taipei') then
    return jsonb_build_object('ok', false, 'reason', 'bad_expected', 'message', '希望到貨的時間已經過了');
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
  if p_id is not null then
    /* 修改之後要不要（再）核准：
         老闆、總部改 ⇒ 狀態不變（等核准的還是要按核准）；
         店長改 ⇒ 超過門檻、而且原本就在等核准或比原本更貴，才要（重新）核准；改便宜、只改日期不用 */
    v_status := case when public.can('finance.write') then o.status
                     when v_est > v_limit and (o.status = 'pending' or round(v_est) > o.est_total) then 'pending' else 'sent' end;
    v_id := o.id; v_no := o.doc_no;
    update inv_pos set supplier_id = p_supplier, expected_on = p_expected, expected_hour = p_expected_hour,
                       note = nullif(left(btrim(coalesce(p_note, '')), 200), ''), total = v_total, est_total = round(v_est), status = v_status,
                       approved_by_staff_id = case when v_status = 'pending' then null when public.can('finance.write') then coalesce(approved_by_staff_id, v_staff) else approved_by_staff_id end,
                       approved_at = case when v_status = 'pending' then null when public.can('finance.write') then coalesce(approved_at, now()) else approved_at end,
                       raise_note = null, raised_by_staff_id = null, raised_at = null,
                       edited_at = now(), edited_by_staff_id = v_staff
     where id = v_id;
    delete from inv_po_lines where po_id = v_id;
  else
  v_no := public.next_doc_no(v_org, p_store, 'po');
  insert into inv_pos (org_id, store_id, doc_no, supplier_id, ordered_on, expected_on, expected_hour, note, total, est_total, status, created_by_staff_id,
                       approved_by_staff_id, approved_at)
  values (v_org, p_store, v_no, p_supplier, v_today, p_expected, p_expected_hour, nullif(left(btrim(coalesce(p_note, '')), 200), ''), v_total, round(v_est), v_status, v_staff,
          case when v_status = 'sent' and public.can('finance.write') then v_staff end, case when v_status = 'sent' and public.can('finance.write') then now() end)
  returning id into v_id;
  end if;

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
grant execute on function public.admin_inv_po_save_tx(uuid, uuid, date, text, jsonb, int, uuid, date, int) to authenticated;

-- 一張採購單：多回能不能改、最後誰改的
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

-- 叫貨內容：時間自動
create or replace function public._inv_po_order_text(p_id uuid)
returns text language plpgsql stable security definer set search_path to 'public' as $function$
declare
  o      inv_pos%rowtype;
  v      text;
  v_cust text;
  v_tail text := '';
  v_who  text;
  v_tel  text;
  l      record;
  q      numeric;
  t      text;
  nl     constant text := chr(10);
begin
  select * into o from inv_pos where id = p_id;
  if not found then return null; end if;
  v := '【叫貨】' || coalesce((select name from stores where id = o.store_id), '') || nl
       -- 叫貨時間不用人填：叫過了寫當時的時間，還沒叫就是現在這一刻（按下傳送或複製的時候）
       || to_char(coalesce(o.called_at, now()) at time zone 'Asia/Taipei', 'FMMM/FMDD HH24:MI')
       || nl || '單號 ' || o.doc_no;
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
  if v_tail <> '' then v := v || nl || v_tail; end if;

  -- 採購人：開單的人與他自己的手機；沒有手機就帶門市電話
  select nullif(btrim(coalesce(s.name, '')), ''), nullif(btrim(coalesce(m.phone, '')), '') into v_who, v_tel
    from staff s left join members m on m.id = s.member_id and m.deleted_at is null
   where s.id = o.created_by_staff_id;
  v_tel := coalesce(v_tel, nullif(btrim(coalesce((select phone from stores where id = o.store_id), '')), ''));
  if v_tel ~ '^09[0-9]{8}$' then v_tel := substr(v_tel, 1, 4) || '-' || substr(v_tel, 5, 3) || '-' || substr(v_tel, 8, 3); end if;
  if v_who is not null then v := v || nl || nl || '採購人 ' || v_who || coalesce(nl || v_tel, ''); end if;
  return v;
end $function$;

-- 真的叫貨那一刻：清單上的日期跟著改成那一天
create or replace function public.order_bot_sent_tx(p_po uuid, p_staff uuid)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare
  v_at timestamptz;
begin
  update inv_pos set line_sent_at = now(), line_sent_n = line_sent_n + 1,
                     line_sent_by_staff_id = (select id from staff where id = p_staff),
                     called_by_staff_id = case when called_at is null then (select id from staff where id = p_staff) else called_by_staff_id end,
                     ordered_on = case when called_at is null then (now() at time zone 'Asia/Taipei')::date else ordered_on end,
                     called_at = coalesce(called_at, now())
   where id = p_po returning line_sent_at into v_at;
  if v_at is null then return jsonb_build_object('ok', false, 'reason', 'not_found'); end if;
  return jsonb_build_object('ok', true, 'sent_at', v_at);
end $function$;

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
    update inv_pos set called_at = now(), ordered_on = (now() at time zone 'Asia/Taipei')::date, called_by_staff_id = (select staff_id from public.current_staff())
     where id = o.id and called_at is null;
  else
    if o.line_sent_at is not null then
      return jsonb_build_object('ok', false, 'reason', 'already_sent', 'message', '已經傳到叫貨群組了，不能改回待叫貨');
    end if;
    update inv_pos set called_at = null, called_by_staff_id = null, ordered_on = (created_at at time zone 'Asia/Taipei')::date where id = o.id;
  end if;
  return jsonb_build_object('ok', true);
end $function$;

alter table public.inv_pos drop column if exists ordered_hour;

-- ── 行為測試：造假的店員、供應商、品項跑一遍，整段包在會還原的區塊裡，一筆都不留 ──
do $$
declare
  v_org   uuid := (select id from orgs order by created_at limit 1);
  v_s01   uuid := '22222222-2222-2222-2222-222222222222';
  v_today date := (now() at time zone 'Asia/Taipei')::date;
  v_l1    text := 'Utestpoe' || replace(gen_random_uuid()::text, '-', '');
  v_l2    text := 'Utestpom' || replace(gen_random_uuid()::text, '-', '');
  v_m1 uuid; v_m2 uuid; v_hq text; v_mgr text; v_sup uuid; v_item uuid; v_po uuid; v_no text; v_lim bigint;
  r jsonb; d jsonb; v_msg text := '';
begin
  begin
    select inv_po_approval_limit into v_lim from orgs where id = v_org;
    insert into members (org_id, display_name, line_user_id, is_test) values (v_org, '改單測試總部', v_l1, true) returning id into v_m1;
    insert into staff (org_id, name, role, store_id, member_id) values (v_org, '改單測試總部', 'hq', null, v_m1);
    insert into members (org_id, display_name, line_user_id, is_test) values (v_org, '改單測試主管', v_l2, true) returning id into v_m2;
    insert into staff (org_id, name, role, store_id, member_id) values (v_org, '改單測試店長', 'manager', v_s01, v_m2);
    v_hq  := json_build_object('sub', gen_random_uuid(), 'role', 'authenticated', 'app_metadata', json_build_object('line_user_id', v_l1))::text;
    v_mgr := json_build_object('sub', gen_random_uuid(), 'role', 'authenticated', 'app_metadata', json_build_object('line_user_id', v_l2))::text;
    perform set_config('request.jwt.claims', v_hq, true);
    v_sup  := (public.admin_inv_supplier_save_tx(null, jsonb_build_object('name', '改單測試冷凍行', 'store_id', v_s01))->>'id')::uuid;
    v_item := (public.admin_inv_item_save_tx(null, '改單測試水餃包', 'food', '包', null, null, 'cogs_food', null, null, null, true)->>'id')::uuid;

    -- ⓐ 店長開一張門檻內的 → 改數量、金額、鐘點：單號不變、只有一行、不用核准
    perform set_config('request.jwt.claims', v_mgr, true);
    r := public.admin_inv_po_save_tx(v_s01, v_sup, null, null, jsonb_build_array(jsonb_build_object('kind', 'item', 'item_id', v_item, 'qty', 2, 'amount', 100)));
    v_po := (r->>'id')::uuid; v_no := r->>'doc_no';
    r := public.admin_inv_po_save_tx(v_s01, v_sup, v_today + 1, '改過了', jsonb_build_array(jsonb_build_object('kind', 'item', 'item_id', v_item, 'qty', 5, 'amount', 250)), 14, v_po);
    d := public.admin_inv_po_tx(v_po);
    v_msg := v_msg || case when (r->>'ok')::boolean and r->>'doc_no' = v_no and r->>'status' = 'sent' and jsonb_array_length(d->'lines') = 1
                            and (d->'lines'->0->>'qty')::numeric = 5 and d->'po'->>'note' = '改過了' and (d->'po'->>'expected_hour')::int = 14
                            and d->'po'->>'edited_by' = '改單測試店長' and (d->'po'->>'can_edit')::boolean
                            and public._inv_po_order_text(v_po) like '%' || chr(10) || to_char(now() at time zone 'Asia/Taipei', 'FMMM/FMDD HH24:MI') || chr(10) || '單號 %改單測試水餃包 × 5 包%14:00 到貨%'
                           then '✅' else '🔴 ' || coalesce(r::text, '') end || ' ⓐ 店長改數量、日期、備註：單號不變，叫貨內容跟著變，時間是現在' || chr(10);
    -- ⓑ 店長改到超過門檻 ⇒ 等核准；老闆改等核准的 ⇒ 還是等核准；核准後店長改便宜 ⇒ 不用再核准
    r := public.admin_inv_po_save_tx(v_s01, v_sup, null, null, jsonb_build_array(jsonb_build_object('kind', 'item', 'item_id', v_item, 'qty', 5, 'amount', v_lim + 500)), null, v_po);
    v_msg := v_msg || case when r->>'status' = 'pending' then '✅' else '🔴 ' || coalesce(r::text, '') end || ' ⓑ 店長改到超過門檻：變成等老闆核准' || chr(10);
    perform set_config('request.jwt.claims', v_hq, true);
    r := public.admin_inv_po_save_tx(v_s01, v_sup, null, null, jsonb_build_array(jsonb_build_object('kind', 'item', 'item_id', v_item, 'qty', 5, 'amount', v_lim + 400)), null, v_po);
    perform public.admin_inv_po_approve_tx(v_po);
    perform set_config('request.jwt.claims', v_mgr, true);
    d := public.admin_inv_po_save_tx(v_s01, v_sup, null, null, jsonb_build_array(jsonb_build_object('kind', 'item', 'item_id', v_item, 'qty', 5, 'amount', v_lim + 300)), null, v_po);
    v_msg := v_msg || case when r->>'status' = 'pending' and d->>'status' = 'sent' and (select approved_by_staff_id is not null from inv_pos where id = v_po)
                           then '✅' else '🔴 ' || coalesce(r::text, '') || coalesce(d::text, '') end || ' ⓒ 老闆改完仍要按核准；核准之後店長改便宜，不用再核准一次' || chr(10);
    r := public.admin_inv_po_save_tx(v_s01, v_sup, null, null, jsonb_build_array(jsonb_build_object('kind', 'item', 'item_id', v_item, 'qty', 5, 'amount', v_lim + 900)), null, v_po);
    v_msg := v_msg || case when r->>'status' = 'pending' and (select approved_by_staff_id is null from inv_pos where id = v_po)
                           then '✅' else '🔴 ' || coalesce(r::text, '') end || ' ⓓ 核准之後店長又改貴：要重新核准' || chr(10);
    -- ⓔ 叫貨之後不能改
    perform set_config('request.jwt.claims', v_hq, true);
    perform public.admin_inv_po_approve_tx(v_po);
    update inv_pos set ordered_on = v_today - 2 where id = v_po;   -- 假裝前天開的單
    perform public.admin_inv_po_called_tx(v_po, true);
    r := public.admin_inv_po_save_tx(v_s01, v_sup, null, null, jsonb_build_array(jsonb_build_object('kind', 'item', 'item_id', v_item, 'qty', 1, 'amount', 1)), null, v_po);
    d := public.admin_inv_po_tx(v_po);
    v_msg := v_msg || case when r->>'reason' = 'locked' and not (d->'po'->>'can_edit')::boolean and (d->'lines'->0->>'qty')::numeric = 5
                            and (d->'po'->>'ordered_on')::date = v_today
                           then '✅' else '🔴 ' || coalesce(r::text, '') end || ' ⓔ 標記已叫貨之後不能改，內容沒被動到；叫貨日自動變成今天' || chr(10);
    -- ⓕ 沒登入
    perform set_config('request.jwt.claims', '', true);
    r := public.admin_inv_po_save_tx(v_s01, v_sup, null, null, '[]'::jsonb, null, v_po);
    v_msg := v_msg || case when r->>'reason' = 'forbidden' then '✅' else '🔴 ' || coalesce(r::text, '') end || ' ⓕ 沒登入的改不了';
    raise exception 'migi_rollback';
  exception when others then
    perform set_config('request.jwt.claims', '', true);
    perform set_config('migi.poe', v_msg || case when sqlerrm = 'migi_rollback' then '' else chr(10) || '🔴 測到一半出錯：' || sqlerrm end, true);
  end;
end $$;

-- 驗證
select
  case when (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname in ('admin_inv_po_save_tx', 'admin_inv_po_tx', '_inv_po_order_text', 'order_bot_sent_tx', 'admin_inv_po_called_tx')) = 5
        and has_function_privilege('authenticated', 'public.admin_inv_po_save_tx(uuid, uuid, date, text, jsonb, int, uuid, date, int)', 'execute')
        and not has_function_privilege('anon', 'public.admin_inv_po_save_tx(uuid, uuid, date, text, jsonb, int, uuid, date, int)', 'execute')
       then '✅' else '🔴' end || ' 五支各只有一個版本，登入的人才能用'  as "① 函式與權限",
  coalesce(nullif(current_setting('migi.poe', true), ''), '🔴 沒有測試訊息')  as "② 行為測試",
  case when not exists (select 1 from staff where name like '改單測試%') and not exists (select 1 from inv_suppliers where name like '改單測試%')
       then '✅' else '🔴' end || ' 測試造的東西都還原了，現在有 ' || (select count(*) from inv_pos) || ' 張採購單'  as "③ 沒留東西";
