-- ============================================================
-- 2026-12-16 訂閱與月費（使用者：「我每個月有各種線上訂閱服務」「我想看是哪張卡」）
--
-- 一項服務一列：名稱、用途、負責人、月繳或年繳、金額與幣別、下次扣款日、最晚取消日、哪張卡、登入帳號。
--   卡片只記名稱與末四碼，密碼不存。
-- 扣款日到了自動記一筆（排程 sub-charge，每天台北 00:20）：
--   費用記在門市 ⇒ 同時寫進那間店的每月費用（來源 sub，在那一頁鎖住，要改回訂閱頁改）
--   費用記在總部 ⇒ 只留在訂閱頁，不進任何一間店的損益（使用者 12-16 同意）
--   外幣先用估計的台幣，帳單來了在訂閱頁填實際金額，每月費用那一筆跟著改
-- 提醒（首頁「要處理的事」與清單共用 _sub_notice 一份規則）：最晚取消日、年繳扣款前 30 天；月繳前 3 天
-- YouTube 260 從「每月固定自動帶入」改由這裡記：過去 29 筆掛上來當扣款紀錄，下個月起不會重複。
-- ============================================================

-- ── 一、資料表 ──
create table if not exists public.pay_cards (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references public.orgs(id),
  name text not null check (char_length(name) between 1 and 30),
  last4 text check (last4 ~ '^[0-9]{4}$'),                          -- 可以之後再補
  exp text check (exp ~ '^20[0-9]{2}-(0[1-9]|1[0-2])$'),             -- 到期年月 YYYY-MM，那個月底之前還能刷
  holder text check (char_length(holder) <= 30),
  is_active boolean not null default true,
  created_by_staff_id uuid references public.staff(id),
  updated_by_staff_id uuid references public.staff(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
comment on table public.pay_cards is '付款卡片：只記名稱與末四碼。🔴 不存完整卡號、安全碼';

create table if not exists public.subscriptions (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references public.orgs(id),
  store_id uuid references public.stores(id),                        -- null ＝ 總部（不進任何一間店的損益）
  name text not null check (char_length(name) between 1 and 60),
  purpose text check (char_length(purpose) <= 80),
  owner_staff_id uuid references public.staff(id),
  cycle text not null check (cycle in ('month', 'year')),
  currency text not null default 'TWD' check (currency in ('TWD', 'USD', 'JPY', 'EUR')),
  amount numeric(12, 2) not null check (amount > 0),                 -- 原幣，一次扣多少
  twd bigint not null check (twd > 0),                               -- 換成台幣大約多少（台幣的就是 amount）
  next_on date not null,
  anchor_day smallint not null check (anchor_day between 1 and 31),  -- 原本是幾號扣：1/31 → 2/28 → 3/31
  cancel_by date,                                                    -- 最晚取消日（在 next_on 之前或同一天）
  card_id uuid references public.pay_cards(id),
  account text check (char_length(account) <= 80),
  url text check (char_length(url) <= 200),
  category_code text not null references public.fin_categories(code),
  note text check (char_length(note) <= 200),
  is_active boolean not null default true,
  ended_on date,
  created_by_staff_id uuid references public.staff(id),
  updated_by_staff_id uuid references public.staff(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (cancel_by is null or cancel_by <= next_on)
);
comment on table public.subscriptions is '線上訂閱與月費。🔴 密碼不存，只記登入帳號。扣款日由 _sub_post 記帳並往後推一期';

create table if not exists public.sub_charges (
  id uuid primary key default gen_random_uuid(),
  org_id uuid not null references public.orgs(id),
  sub_id uuid not null references public.subscriptions(id),
  charge_on date not null,
  amount bigint not null check (amount > 0),                         -- 台幣
  estimated boolean not null default false,                          -- 外幣估的，還沒對過帳單
  entry_id uuid references public.fin_entries(id),                   -- 每月費用那一筆；總部的是 null
  deleted_at timestamptz,
  updated_by_staff_id uuid references public.staff(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (sub_id, charge_on)                                         -- 同一天只會記一次
);
create index if not exists ix_sub_charges_entry on public.sub_charges (entry_id) where entry_id is not null;

alter table public.pay_cards enable row level security;      -- 0 policy：只有下面的函式進得去
alter table public.subscriptions enable row level security;
alter table public.sub_charges enable row level security;
revoke all on public.pay_cards, public.subscriptions, public.sub_charges from public, anon, authenticated;

alter table public.fin_entries drop constraint if exists fin_entries_source_check;
alter table public.fin_entries add constraint fin_entries_source_check
  check (source in ('manual', 'carried', 'import', 'receipt', 'return', 'transfer', 'sub'));

-- ── 二、日期與提醒的規則，各只有一份 ──
create or replace function public._sub_next(p_on date, p_cycle text, p_day int) returns date
language sql immutable set search_path to 'public' as $f$
  select public._month_day((date_trunc('month', p_on) + case p_cycle when 'year' then interval '1 year' else interval '1 month' end)::date, p_day);
$f$;

create or replace function public._sub_notice(p_cycle text, p_next date, p_cancel date, p_today date) returns text
language sql immutable set search_path to 'public' as $f$
  select case
    when p_cancel = p_today then '今天是最晚取消日'
    when p_cancel > p_today and p_cancel - p_today <= 30 then '剩 ' || (p_cancel - p_today) || ' 天可以取消'
    when p_next = p_today then '今天扣款'
    when p_next > p_today and p_next - p_today <= case p_cycle when 'year' then 30 else 3 end then (p_next - p_today) || ' 天後扣款'
  end;
$f$;

-- ── 三、扣款日到了就記一筆（排程叫的；p_today 只給測試用） ──
create or replace function public._sub_post(p_today date default null) returns int
language plpgsql security definer set search_path to 'public' as $f$
declare
  v_today date := coalesce(p_today, (now() at time zone 'Asia/Taipei')::date);
  s subscriptions%rowtype; v_next date; v_entry uuid; v_charge uuid; v_n int := 0;
begin
  for s in select * from subscriptions where is_active and next_on <= v_today order by next_on for update loop
    while s.next_on <= v_today loop
      insert into sub_charges (org_id, sub_id, charge_on, amount, estimated)
      values (s.org_id, s.id, s.next_on, s.twd, s.currency <> 'TWD')
      on conflict (sub_id, charge_on) do nothing returning id into v_charge;
      if v_charge is not null then
        if s.store_id is not null then
          insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note, source)
          values (s.org_id, s.store_id, s.next_on, 'expense', s.category_code, s.twd, s.name, 'sub') returning id into v_entry;
          update sub_charges set entry_id = v_entry where id = v_charge;
        end if;
        v_n := v_n + 1;
      end if;
      v_next := public._sub_next(s.next_on, s.cycle, s.anchor_day);
      -- 最晚取消日跟著往後推，離扣款日的天數不變
      if s.cancel_by is not null then s.cancel_by := v_next - (s.next_on - s.cancel_by); end if;
      s.next_on := v_next;
    end loop;
    update subscriptions set next_on = s.next_on, cancel_by = s.cancel_by where id = s.id;
  end loop;
  return v_n;
end $f$;
revoke execute on function public._sub_next(date, text, int), public._sub_notice(text, date, date, date), public._sub_post(date) from public, anon, authenticated;

-- ── 四、後台用的五支 ──
create or replace function public.admin_subs_tx() returns jsonb
language plpgsql stable security definer set search_path to 'public' as $f$
declare
  v_org uuid := public.current_org_id();
  v_today date := (now() at time zone 'Asia/Taipei')::date;
begin
  if not coalesce(public.can('finance.write'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長可以看訂閱與月費');
  end if;
  return jsonb_build_object('ok', true, 'today', v_today,
    'cards', (select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'last4', c.last4, 'exp', c.exp, 'holder', c.holder, 'active', c.is_active) order by c.created_at), '[]'::jsonb)
                from pay_cards c where c.org_id = v_org),
    'stores', (select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name) order by s.code), '[]'::jsonb)
                 from stores s where s.org_id = v_org and s.deleted_at is null and not coalesce(s.is_virtual, false)),
    'staff', (select coalesce(jsonb_agg(jsonb_build_object('id', t.id, 'name', t.name) order by t.name), '[]'::jsonb)
                from staff t where t.org_id = v_org and t.deleted_at is null and t.member_id is not null),
    'categories', (select coalesce(jsonb_agg(jsonb_build_object('code', k.code, 'label', k.label) order by k.sort), '[]'::jsonb)
                     from fin_categories k where k.kind = 'expense' and not k.is_group and k.code not like 'cogs%'
                      and (k.is_active or exists (select 1 from subscriptions x where x.org_id = v_org and x.category_code = k.code))),
    'subs', (select coalesce(jsonb_agg(jsonb_build_object(
               'id', b.id, 'name', b.name, 'purpose', b.purpose, 'owner_id', b.owner_staff_id, 'store_id', b.store_id, 'cycle', b.cycle, 'currency', b.currency,
               'amount', b.amount, 'twd', b.twd, 'next_on', b.next_on, 'cancel_by', b.cancel_by, 'card_id', b.card_id, 'account', b.account, 'url', b.url,
               'category_code', b.category_code, 'note', b.note, 'active', b.is_active, 'ended_on', b.ended_on,
               'notice', case when b.is_active then public._sub_notice(b.cycle, b.next_on, b.cancel_by, v_today) end,
               'charges', (select coalesce(jsonb_agg(jsonb_build_object('id', h.id, 'date', h.charge_on, 'amount', h.amt, 'estimated', h.estimated) order by h.charge_on desc), '[]'::jsonb)
                             from (select c.id, c.charge_on, coalesce(e.amount, c.amount) as amt, c.estimated
                                     from sub_charges c left join fin_entries e on e.id = c.entry_id
                                    where c.sub_id = b.id and c.deleted_at is null and (c.entry_id is null or e.deleted_at is null)
                                    order by c.charge_on desc limit 12) h)
             ) order by b.next_on), '[]'::jsonb)
               from subscriptions b where b.org_id = v_org));
end $f$;

create or replace function public.admin_sub_save_tx(p_id uuid, p_data jsonb) returns jsonb
language plpgsql security definer set search_path to 'public' as $f$
declare
  v_org uuid := public.current_org_id();
  v_staff uuid := (select staff_id from public.current_staff());
  v_today date := (now() at time zone 'Asia/Taipei')::date;
  o subscriptions%rowtype;
  v_name text := btrim(coalesce(p_data->>'name', ''));
  v_store uuid := nullif(p_data->>'store_id', '')::uuid;
  v_owner uuid := nullif(p_data->>'owner_id', '')::uuid;
  v_card uuid := nullif(p_data->>'card_id', '')::uuid;
  v_cycle text := p_data->>'cycle';
  v_cur text := coalesce(nullif(p_data->>'currency', ''), 'TWD');
  v_amt numeric := round(nullif(p_data->>'amount', '')::numeric, 2);
  v_twd bigint := round(nullif(p_data->>'twd', '')::numeric)::bigint;
  v_next date := nullif(p_data->>'next_on', '')::date;
  v_cancel date := nullif(p_data->>'cancel_by', '')::date;
  v_code text := p_data->>'category_code';
  v_active boolean := coalesce((p_data->>'active')::boolean, true);
  v_day int; v_id uuid;
begin
  if not coalesce(public.can('finance.write'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長可以改訂閱與月費');
  end if;
  if p_id is not null then
    select * into o from subscriptions where id = p_id and org_id = v_org for update;
    if not found then return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這項訂閱，請重新整理'); end if;
  end if;
  if v_name = '' then return jsonb_build_object('ok', false, 'reason', 'no_name', 'message', '名稱要填'); end if;
  if v_cycle is null or v_cycle not in ('month', 'year') then return jsonb_build_object('ok', false, 'reason', 'bad_cycle', 'message', '請選月繳或年繳'); end if;
  if v_cur not in ('TWD', 'USD', 'JPY', 'EUR') then return jsonb_build_object('ok', false, 'reason', 'bad_currency', 'message', '沒有這個幣別'); end if;
  if v_cur = 'TWD' then v_amt := round(v_amt); v_twd := v_amt::bigint; end if;
  if v_amt is null or v_amt <= 0 or v_twd is null or v_twd <= 0 then return jsonb_build_object('ok', false, 'reason', 'bad_amount', 'message', '金額要大於 0'); end if;
  if v_next is null then return jsonb_build_object('ok', false, 'reason', 'no_next', 'message', '下次扣款日要填'); end if;
  -- 以前的日期會讓系統把過去的每一期都補記一遍 ⇒ 新增、改日期、重新訂閱時只能填今天以後
  if v_active and v_next < v_today and (o.id is null or o.next_on <> v_next or not o.is_active) then
    return jsonb_build_object('ok', false, 'reason', 'past', 'message', '下次扣款日要填今天或之後');
  end if;
  if v_cancel > v_next then return jsonb_build_object('ok', false, 'reason', 'bad_cancel', 'message', '最晚取消日要在下次扣款日之前'); end if;
  if v_store is not null and not exists (select 1 from stores where id = v_store and org_id = v_org and deleted_at is null and not coalesce(is_virtual, false)) then
    return jsonb_build_object('ok', false, 'reason', 'bad_store', 'message', '找不到這間門市'); end if;
  if v_owner is not null and not exists (select 1 from staff where id = v_owner and org_id = v_org) then
    return jsonb_build_object('ok', false, 'reason', 'bad_owner', 'message', '找不到這位負責人'); end if;
  if v_card is not null and not exists (select 1 from pay_cards where id = v_card and org_id = v_org) then
    return jsonb_build_object('ok', false, 'reason', 'bad_card', 'message', '找不到這張卡片'); end if;
  if not exists (select 1 from fin_categories where code = v_code and kind = 'expense' and not is_group and code not like 'cogs%' and (is_active or code = o.category_code)) then
    return jsonb_build_object('ok', false, 'reason', 'bad_category', 'message', '請選一個費用細項'); end if;
  v_day := case when o.next_on = v_next then o.anchor_day else extract(day from v_next)::int end;

  if p_id is null then
    insert into subscriptions (org_id, store_id, name, purpose, owner_staff_id, cycle, currency, amount, twd, next_on, anchor_day, cancel_by, card_id, account, url,
                               category_code, note, is_active, ended_on, created_by_staff_id, updated_by_staff_id)
    values (v_org, v_store, left(v_name, 60), nullif(btrim(p_data->>'purpose'), ''), v_owner, v_cycle, v_cur, v_amt, v_twd, v_next, v_day, v_cancel, v_card,
            nullif(btrim(p_data->>'account'), ''), nullif(btrim(p_data->>'url'), ''), v_code, nullif(btrim(p_data->>'note'), ''),
            v_active, case when not v_active then v_today end, v_staff, v_staff)
    returning id into v_id;
  else
    update subscriptions set store_id = v_store, name = left(v_name, 60), purpose = nullif(btrim(p_data->>'purpose'), ''), owner_staff_id = v_owner, cycle = v_cycle,
           currency = v_cur, amount = v_amt, twd = v_twd, next_on = v_next, anchor_day = v_day, cancel_by = v_cancel, card_id = v_card,
           account = nullif(btrim(p_data->>'account'), ''), url = nullif(btrim(p_data->>'url'), ''), category_code = v_code, note = nullif(btrim(p_data->>'note'), ''),
           is_active = v_active, ended_on = case when v_active then null else coalesce(o.ended_on, v_today) end, updated_by_staff_id = v_staff, updated_at = now()
     where id = p_id;
    v_id := p_id;
  end if;
  return jsonb_build_object('ok', true, 'id', v_id);
end $f$;

create or replace function public.admin_pay_card_save_tx(p_id uuid, p_data jsonb) returns jsonb
language plpgsql security definer set search_path to 'public' as $f$
declare
  v_org uuid := public.current_org_id();
  v_staff uuid := (select staff_id from public.current_staff());
  v_name text := btrim(coalesce(p_data->>'name', ''));
  v_last text := nullif(btrim(p_data->>'last4'), '');
  v_exp text := nullif(p_data->>'exp', '');
  v_id uuid;
begin
  if not coalesce(public.can('finance.write'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長可以改付款卡片');
  end if;
  if v_name = '' then return jsonb_build_object('ok', false, 'reason', 'no_name', 'message', '卡片名稱要填'); end if;
  if v_name ~ '[0-9]{8,}' then return jsonb_build_object('ok', false, 'reason', 'full_no', 'message', '不要填完整卡號，只填末四碼'); end if;
  if v_last !~ '^[0-9]{4}$' then return jsonb_build_object('ok', false, 'reason', 'bad_last4', 'message', '末四碼是 4 個數字'); end if;
  if v_exp !~ '^20[0-9]{2}-(0[1-9]|1[0-2])$' then return jsonb_build_object('ok', false, 'reason', 'bad_exp', 'message', '到期年月不對'); end if;
  if exists (select 1 from pay_cards where org_id = v_org and id is distinct from p_id and name = v_name and last4 is not distinct from v_last) then
    return jsonb_build_object('ok', false, 'reason', 'dup', 'message', '已經有這張卡片'); end if;
  if p_id is null then
    insert into pay_cards (org_id, name, last4, exp, holder, created_by_staff_id, updated_by_staff_id)
    values (v_org, left(v_name, 30), v_last, v_exp, nullif(btrim(p_data->>'holder'), ''), v_staff, v_staff) returning id into v_id;
  else
    update pay_cards set name = left(v_name, 30), last4 = v_last, exp = v_exp, holder = nullif(btrim(p_data->>'holder'), ''),
           is_active = coalesce((p_data->>'active')::boolean, is_active), updated_by_staff_id = v_staff, updated_at = now()
     where id = p_id and org_id = v_org returning id into v_id;
    if v_id is null then return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這張卡片'); end if;
  end if;
  return jsonb_build_object('ok', true, 'id', v_id);
end $f$;

-- 改一筆扣款的實際金額（每月費用那一筆一起改）
create or replace function public.admin_sub_charge_amount_tx(p_id uuid, p_amount bigint) returns jsonb
language plpgsql security definer set search_path to 'public' as $f$
declare v_org uuid := public.current_org_id(); v_staff uuid := (select staff_id from public.current_staff()); v_entry uuid;
begin
  if not coalesce(public.can('finance.write'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長可以改扣款金額');
  end if;
  if p_amount is null or p_amount <= 0 then return jsonb_build_object('ok', false, 'reason', 'bad_amount', 'message', '金額要大於 0'); end if;
  update sub_charges set amount = p_amount, estimated = false, updated_by_staff_id = v_staff, updated_at = now()
   where id = p_id and org_id = v_org and deleted_at is null returning entry_id into v_entry;
  if not found then return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這一筆扣款，請重新整理'); end if;
  update fin_entries set amount = p_amount, updated_by_staff_id = v_staff, updated_at = now() where id = v_entry and deleted_at is null;
  return jsonb_build_object('ok', true);
end $f$;

-- 系統記了、實際上沒扣（例如在網站上先取消了）：拿掉這一筆，每月費用那一筆一起拿掉
create or replace function public.admin_sub_charge_delete_tx(p_id uuid) returns jsonb
language plpgsql security definer set search_path to 'public' as $f$
declare v_org uuid := public.current_org_id(); v_staff uuid := (select staff_id from public.current_staff()); v_entry uuid;
begin
  if not coalesce(public.can('finance.write'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長可以刪扣款紀錄');
  end if;
  update sub_charges set deleted_at = now(), updated_by_staff_id = v_staff, updated_at = now()
   where id = p_id and org_id = v_org and deleted_at is null returning entry_id into v_entry;
  if not found then return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這一筆扣款，請重新整理'); end if;
  update fin_entries set deleted_at = now(), updated_by_staff_id = v_staff, updated_at = now() where id = v_entry and deleted_at is null;
  return jsonb_build_object('ok', true);
end $f$;

grant execute on function public.admin_subs_tx(), public.admin_sub_save_tx(uuid, jsonb), public.admin_pay_card_save_tx(uuid, jsonb),
  public.admin_sub_charge_amount_tx(uuid, bigint), public.admin_sub_charge_delete_tx(uuid) to authenticated;

-- ── 五、既有的函式補上這種來源 ──
-- 要剛好找到一次才換，找不到就整份停掉，不會改到一半
create or replace function pg_temp.sub(p_fn regprocedure, p_old text, p_new text) returns void language plpgsql as $sub$
declare d text := pg_get_functiondef(p_fn); n int := (length(d) - length(replace(d, p_old, ''))) / length(p_old);
begin
  if n <> 1 then raise exception '% 要換的地方找到 % 次：%', p_fn, n, left(p_old, 60); end if;
  execute replace(d, p_old, p_new);
end $sub$;

select pg_temp.sub('public.admin_fin_save_entry_tx(uuid, uuid, date, text, bigint, text, boolean, uuid)',
  '  if p_amount is null or p_amount <= 0 then',
  '  -- 2026-12-16 訂閱自動記的：到「訂閱與月費」改
  if p_id is not null and exists (select 1 from fin_entries where id = p_id and org_id = v_org and deleted_at is null and source = ''sub'') then
    return jsonb_build_object(''ok'', false, ''reason'', ''from_sub'', ''message'', ''這筆是訂閱自動記的，請到「訂閱與月費」改'');
  end if;
  if p_amount is null or p_amount <= 0 then');
select pg_temp.sub('public.admin_fin_delete_entry_tx(uuid)',
  '  if exists (select 1 from fin_entries where id = p_id and org_id = v_org and deleted_at is null and source in (''return'', ''transfer'')) then',
  '  if exists (select 1 from fin_entries where id = p_id and org_id = v_org and deleted_at is null and source = ''sub'') then
    return jsonb_build_object(''ok'', false, ''reason'', ''from_sub'', ''message'', ''這筆是訂閱自動記的，請到「訂閱與月費」刪那一筆扣款'');
  end if;
  if exists (select 1 from fin_entries where id = p_id and org_id = v_org and deleted_at is null and source in (''return'', ''transfer'')) then');
-- 「上個月有、這個月還沒登記」與「記住上次」都不看訂閱的（到期自己會記）
select pg_temp.sub('public._fin_pending(uuid, date)', 'not in (''return'', ''transfer'')', 'not in (''return'', ''transfer'', ''sub'')');
select pg_temp.sub('public._fin_recall(uuid, date)', 'not in (''return'', ''transfer'')', 'not in (''return'', ''transfer'', ''sub'')');
select pg_temp.sub('public.admin_fin_range_tx(uuid, date, date)', '''doc'', case when e.return_id is not null then',
  '''doc'', case when e.source = ''sub'' then (select jsonb_build_object(''kind'', ''sub'', ''doc_no'', b.name, ''id'', b.id) from sub_charges c join subscriptions b on b.id = c.sub_id where c.entry_id = e.id limit 1)
                                                               when e.return_id is not null then');
select pg_temp.sub('public.admin_home_tx(uuid, text)', '      ''reviews'', (select count(*) from member_reviews r',
  '      -- 2026-12-16 訂閱快扣款或快到取消期限（總部的一律看得到，門市的跟著上方選的店）
      ''subs'', (select jsonb_build_object(''n'', count(*), ''first'', (array_agg(x.name || '' '' || x.notice order by x.due))[1])
                 from (select b.name, least(b.next_on, b.cancel_by) as due,
                              public._sub_notice(b.cycle, b.next_on, b.cancel_by, (now() at time zone ''Asia/Taipei'')::date) as notice
                         from subscriptions b
                        where b.org_id = v_org and b.is_active and (b.store_id is null or b.store_id = any(v_stores))) x
                where x.notice is not null),
      ''reviews'', (select count(*) from member_reviews r');
select pg_temp.sub('public._health_checks()', '                 when ''season-close''            then',
  '                 when ''sub-charge''              then ''訂閱扣款記帳''
                 when ''season-close''            then');

-- ── 六、排程：每天台北 00:20 ──
select cron.schedule('sub-charge', '20 16 * * *', 'select public._sub_post()');

-- ── 七、YouTube 搬過來（重跑不會重複） ──
do $$
declare
  v_org uuid := '11111111-1111-1111-1111-111111111111'; v_store uuid := (select id from stores where code = 'S01');
  v_card uuid; v_sub uuid;
begin
  if exists (select 1 from subscriptions where org_id = v_org and name = 'YouTube Music Premium') then return; end if;
  insert into pay_cards (org_id, name) values (v_org, '國泰') returning id into v_card;   -- 末四碼等使用者補
  insert into subscriptions (org_id, store_id, name, owner_staff_id, cycle, amount, twd, next_on, anchor_day, card_id, category_code)
  values (v_org, v_store, 'YouTube Music Premium', (select id from staff where org_id = v_org and role = 'owner' and deleted_at is null limit 1),
          'month', 260, 260, date '2027-01-13', 13, v_card, 'ops_software')
  returning id into v_sub;
  -- 過去的扣款掛上來（同一天只掛一筆）
  insert into sub_charges (org_id, sub_id, charge_on, amount, entry_id)
  select distinct on (e.entry_date) e.org_id, v_sub, e.entry_date, e.amount, e.id
    from fin_entries e where e.store_id = v_store and e.note = 'YouTube 月租費' and e.kind = 'expense' and e.deleted_at is null
   order by e.entry_date, e.created_at;
  -- 不再由「每月固定」帶入，不然 1/13 會記兩筆
  update fin_entries set is_fixed = false, updated_at = now()
   where store_id = v_store and note = 'YouTube 月租費' and kind = 'expense' and is_fixed and deleted_at is null;
end $$;

-- ── 八、行為測試：包在會還原的區塊裡，一筆都不留 ──
do $$
declare
  v_org uuid := '11111111-1111-1111-1111-111111111111'; s1 uuid := (select id from stores where code = 'S01');
  t date := (now() at time zone 'Asia/Taipei')::date;
  k1 text := 'Utestsub' || replace(gen_random_uuid()::text, '-', ''); m uuid; hq text;
  c uuid; a uuid; b uuid; e uuid; h uuid; r jsonb; x jsonb; d jsonb; n int; msg text := '';
begin
  begin
    insert into members (org_id, display_name, line_user_id, is_test) values (v_org, '訂閱測試總部', k1, true) returning id into m;
    insert into staff (org_id, name, role, store_id, member_id) values (v_org, '訂閱測試總部', 'hq', null, m);
    hq := json_build_object('sub', gen_random_uuid(), 'role', 'authenticated', 'app_metadata', json_build_object('line_user_id', k1))::text;
    perform set_config('request.jwt.claims', hq, true);

    -- ⓐ 卡片與兩項訂閱：總部的美金年繳、自由店的台幣月繳
    c := (public.admin_pay_card_save_tx(null, '{"name":"訂閱測試卡","last4":"1234","exp":"2028-09"}')->>'id')::uuid;
    a := (public.admin_sub_save_tx(null, jsonb_build_object('name', '訂閱測試網域', 'cycle', 'year', 'currency', 'USD', 'amount', 20.99, 'twd', 660, 'next_on', t + 20,
            'cancel_by', t + 10, 'card_id', c, 'store_id', '', 'category_code', 'ops_software'))->>'id')::uuid;
    b := (public.admin_sub_save_tx(null, jsonb_build_object('name', '訂閱測試打卡', 'cycle', 'month', 'currency', 'TWD', 'amount', 399, 'twd', 1, 'next_on', date '2028-01-31',
            'card_id', c, 'store_id', s1, 'category_code', 'ops_software'))->>'id')::uuid;
    msg := msg || case when c is not null and a is not null and b is not null and (select twd from subscriptions where id = b) = 399 and (select amount from subscriptions where id = a) = 20.99
                       then '✅' else '🔴' end || ' ⓐ 新增卡片、美金年繳、台幣月繳（台幣的估計金額以原價為準）' || chr(10);
    -- ⓑ 該擋的
    msg := msg || case when public.admin_sub_save_tx(null, jsonb_build_object('name', '訂閱測試x', 'cycle', 'month', 'amount', 1, 'next_on', t - 1, 'category_code', 'ops_software'))->>'reason' = 'past'
                        and public.admin_sub_save_tx(null, jsonb_build_object('name', '訂閱測試x', 'cycle', 'month', 'amount', 1, 'next_on', t + 1, 'cancel_by', t + 2, 'category_code', 'ops_software'))->>'reason' = 'bad_cancel'
                        and public.admin_pay_card_save_tx(null, '{"name":"4311123412341234"}')->>'reason' = 'full_no'
                        and public.admin_pay_card_save_tx(null, '{"name":"訂閱測試卡","last4":"1234"}')->>'reason' = 'dup'
                       then '✅' else '🔴' end || ' ⓑ 過去的扣款日、取消日太晚、完整卡號、重複的卡都擋下' || chr(10);
    -- ⓒ 提醒：取消期限先講；首頁也有
    d := public.admin_subs_tx();
    msg := msg || case when (select q->>'notice' from jsonb_array_elements(d->'subs') q where (q->>'id')::uuid = a) = '剩 10 天可以取消'
                        and public._sub_notice('month', t + 3, null, t) = '3 天後扣款' and public._sub_notice('month', t + 4, null, t) is null
                        and public._sub_notice('year', t + 30, null, t) = '30 天後扣款' and public._sub_notice('year', t + 31, null, t) is null
                        and (public.admin_home_tx(null, 'week')->'todo'->'subs'->>'n')::int >= 1
                       then '✅' else '🔴 ' || coalesce((public.admin_home_tx(null, 'week')->'todo'->'subs')::text, '') end || ' ⓒ 年繳 30 天、月繳 3 天、取消期限 30 天提醒，首頁看得到' || chr(10);
    -- ⓓ 總部的到期：只有扣款紀錄，沒有每月費用；日期與取消日往後推一年；同一天再跑不會重複
    perform public._sub_post(t + 20); n := public._sub_post(t + 20);
    msg := msg || case when n = 0 and (select count(*) from sub_charges where sub_id = a and entry_id is null and estimated and amount = 660) = 1
                        and (select next_on - cancel_by from subscriptions where id = a) = 10 and (select next_on from subscriptions where id = a) > t + 360
                       then '✅' else '🔴' end || ' ⓓ 總部的不進每月費用；往後推一年；重跑不會記兩筆' || chr(10);
    -- ⓔ 門市的到期：1/31 → 2/29 → 3/31，三筆都進自由店每月費用
    perform public._sub_post(date '2028-03-31');
    msg := msg || case when (select array_agg(f.entry_date order by f.entry_date) from sub_charges q join fin_entries f on f.id = q.entry_id where q.sub_id = b and f.source = 'sub' and f.store_id = s1 and f.amount = 399)
                              = array[date '2028-01-31', date '2028-02-29', date '2028-03-31']
                        and (select next_on from subscriptions where id = b) = date '2028-04-30'
                       then '✅' else '🔴' end || ' ⓔ 門市的進每月費用；31 號扣的遇到小月落在月底' || chr(10);
    -- ⓕ 每月費用那一頁改不了也刪不掉，認得是哪個訂閱；訂閱頁改實際金額兩邊一起變
    select q.id, q.entry_id into h, e from sub_charges q where q.sub_id = b and q.charge_on = date '2028-02-29';
    r := public.admin_sub_charge_amount_tx(h, 420);
    d := public.admin_fin_range_tx(s1, date '2028-02-29', date '2028-02-29');
    msg := msg || case when public.admin_fin_delete_entry_tx(e)->>'reason' = 'from_sub' and public.admin_fin_save_entry_tx(e, s1, t, 'ops_software', 1, null)->>'reason' = 'from_sub'
                        and (r->>'ok')::boolean and (select amount from fin_entries where id = e) = 420
                        and exists (select 1 from jsonb_array_elements(d->'expenses') q where (q->>'id')::uuid = e and q->'doc'->>'kind' = 'sub' and q->'doc'->>'doc_no' = '訂閱測試打卡')
                       then '✅' else '🔴 ' || coalesce(r::text, '') end || ' ⓕ 每月費用裡鎖住；填實際金額兩邊一起變' || chr(10);
    -- ⓖ 沒扣款就拿掉；取消訂閱之後不再記
    r := public.admin_sub_charge_delete_tx(h);
    d := (select q from jsonb_array_elements(public.admin_subs_tx()->'subs') q where (q->>'id')::uuid = b);
    x := public.admin_sub_save_tx(b, d || '{"active": false}');
    perform public._sub_post(date '2028-06-30');
    msg := msg || case when (r->>'ok')::boolean and (select deleted_at is not null from fin_entries where id = e) and (x->>'ok')::boolean
                        and (select count(*) from sub_charges where sub_id = b and deleted_at is null) = 2 and (select ended_on from subscriptions where id = b) = t
                       then '✅' else '🔴 ' || coalesce(x::text, '') end || ' ⓖ 沒扣款的拿掉，每月費用一起拿掉；取消訂閱後不再記帳' || chr(10);
    -- ⓗ 沒登入
    perform set_config('request.jwt.claims', '', true);
    msg := msg || case when public.admin_subs_tx()->>'reason' = 'forbidden' and public.admin_sub_save_tx(null, '{}')->>'reason' = 'forbidden'
                        and public.admin_sub_charge_delete_tx(h)->>'reason' = 'forbidden' then '✅' else '🔴' end || ' ⓗ 沒登入的看不到也改不了';
    raise exception 'migi_rollback';
  exception when others then
    perform set_config('request.jwt.claims', '', true);
    perform set_config('migi.sb', msg || case when sqlerrm = 'migi_rollback' then '' else chr(10) || '🔴 測到一半出錯：' || sqlerrm end, true);
  end;
end $$;

-- 驗證
select
  case when (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname in ('admin_subs_tx', 'admin_sub_save_tx', 'admin_pay_card_save_tx', 'admin_sub_charge_amount_tx', 'admin_sub_charge_delete_tx')
                and has_function_privilege('authenticated', oid, 'execute') and not has_function_privilege('anon', oid, 'execute')) = 5
        and not has_function_privilege('authenticated', 'public._sub_post(date)', 'execute')
        and not has_table_privilege('anon', 'public.pay_cards', 'select') and not has_table_privilege('authenticated', 'public.subscriptions', 'select')
        and exists (select 1 from cron.job where jobname = 'sub-charge' and active)
       then '✅' else '🔴' end || ' 五支函式只有登入的人能用，三張表外面讀不到，排程已開'  as "① 函式、權限、排程",
  coalesce(nullif(current_setting('migi.sb', true), ''), '🔴 沒有測試訊息')  as "② 行為測試",
  case when not exists (select 1 from staff where name like '訂閱測試%') and not exists (select 1 from subscriptions where name like '訂閱測試%') and not exists (select 1 from pay_cards where name like '訂閱測試%')
       then '✅' else '🔴' end || ' 測試造的東西都還原了'  as "③ 沒留東西",
  (select case when b.next_on = date '2027-01-13' and n.k = n.f and not exists (select 1 from fin_entries where note = 'YouTube 月租費' and is_fixed and deleted_at is null) then '✅' else '🔴' end
          || ' 卡片「國泰」，下次 ' || b.next_on || ' 扣 ' || b.twd || '；掛上過去 ' || n.k || ' 筆（每月費用有 ' || n.f || ' 筆），每月固定已關'
     from subscriptions b cross join lateral (select (select count(*) from sub_charges where sub_id = b.id) k,
            (select count(*) from fin_entries where note = 'YouTube 月租費' and deleted_at is null and kind = 'expense') f) n
    where b.name = 'YouTube Music Premium')  as "④ YouTube 搬過來";
