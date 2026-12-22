/* ============================================================
   現金與銀行：錢放在哪幾個帳戶、各剩多少，接下來要付什麼、付完剩多少
   2026-12-22 · 使用者看過預覽說「推」；薪水每月 7 號發（使用者同日）

   ── 怎麼放 ──────────────────────────────────────────
   cash_accounts   一個帳戶一列（銀行、收銀機現金、電子支付），store_id 空的＝總部
   cash_balances   人看了之後打進來的餘額，一天一筆；同一天再打一次＝改掉那天的
   cash_plans      系統不會知道的預計收支（年終、營業稅、換冷氣），只影響推算，不記成費用
   orgs.cash_floor 安全存量：帳上至少要留多少

   🔴 沒有連銀行，也不逐筆登記進出：花了什麼錢在每月費用，這裡只管「現在有多少、夠不夠付」。不進損益。

   ── 接下來要付的（_cash_events，唯一一份）────────────────
   廠商帳單   還沒付的帳單照付款日；過期的算今天要付。已進貨、還沒收到帳單的照供應商的付款日先估
   每月固定   每月費用勾了「每月固定」的，照 _fin_carry 同一套日期往後推（已經斷掉的不推）
   訂閱       照下次扣款日往後推
   薪水       下個月 7 號付上個月的；勞健保下個月底繳。帳上有登記照登記的，還沒有就照最近一個月估
   其他費用   近 3 個完整月份的平均，一週一筆。扣掉上面四種，不會算兩次
   營收       近 3 個完整月份裡補好的那幾個月平均，一週一筆（跟每月損益讀同一支）
   · 三張表 RLS 開、0 policy；函式只給登入的人，總部與執行長才做得了事
   ============================================================ */

create table public.cash_accounts (
  id          uuid primary key default gen_random_uuid(),
  org_id      uuid not null references public.orgs(id),
  store_id    uuid references public.stores(id),
  kind        text not null check (kind in ('bank', 'cash', 'wallet', 'other')),
  name        text not null check (char_length(name) between 1 and 40),
  note        text check (char_length(note) <= 60),
  is_active   boolean not null default true,
  created_by_staff_id uuid references public.staff(id),
  updated_by_staff_id uuid references public.staff(id),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create index idx_cash_accounts_org on public.cash_accounts (org_id);
comment on table  public.cash_accounts is '現金與銀行：錢放在哪幾個地方。沒有連銀行，餘額是人打進來的（cash_balances）';
comment on column public.cash_accounts.store_id is '空的＝總部';

create table public.cash_balances (
  account_id  uuid not null references public.cash_accounts(id) on delete cascade,
  on_date     date not null,
  amount      bigint not null check (amount >= 0),
  by_staff_id uuid references public.staff(id),
  updated_at  timestamptz not null default now(),
  primary key (account_id, on_date)
);
comment on table public.cash_balances is '帳戶某一天的餘額；一天一筆，同一天再更新就改掉那天的';

create table public.cash_plans (
  id          uuid primary key default gen_random_uuid(),
  org_id      uuid not null references public.orgs(id),
  name        text not null check (char_length(name) between 1 and 40),
  amount      bigint not null check (amount <> 0),
  on_date     date not null,
  every       text not null default '' check (every in ('', 'month')),
  created_by_staff_id uuid references public.staff(id),
  updated_by_staff_id uuid references public.staff(id),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create index idx_cash_plans_org on public.cash_plans (org_id);
comment on table  public.cash_plans is '預計的收支：系統不會知道的（年終、營業稅、換設備）。只影響現金與銀行的推算，不記成費用';
comment on column public.cash_plans.amount is '正的＝會收進來，負的＝要付出去';

alter table public.orgs add column cash_floor bigint not null default 0 check (cash_floor >= 0);
comment on column public.orgs.cash_floor is '安全存量：帳上至少要留多少，現金與銀行頁快跌破就提醒；0＝沒設';

alter table public.cash_accounts enable row level security;
alter table public.cash_balances enable row level security;
alter table public.cash_plans    enable row level security;
revoke all on public.cash_accounts, public.cash_balances, public.cash_plans from public, anon, authenticated;

/* ── 接下來的進出 ── */
create or replace function public._cash_events(p_org uuid, p_upto date)
 returns table(on_date date, name text, src text, amount bigint, est boolean, late integer, plan_id uuid, every text)
 language plpgsql stable security definer set search_path to 'public'
as $function$
#variable_conflict use_column
declare
  c_payday constant int := 7;    -- 薪水每月幾號發（使用者 2026-12-22）；改日子只改這裡
  v_today date := (now() at time zone 'Asia/Taipei')::date;
  v_m0    date := date_trunc('month', v_today)::date;
  v_from  date := (v_m0 - interval '3 months')::date;     -- 近 3 個完整月份
  v_days  int  := v_m0 - v_from;
  v_cost  numeric := 0;
  v_rev   numeric := 0;
  v_d     numeric;
  r       record;
begin
  -- 廠商帳單：還沒付的
  return query
    select greatest(b.due_on, v_today), s.name || '（' || extract(month from b.period_on)::int || ' 月帳單）', 'bill'::text,
           -b.amount, false, greatest(v_today - b.due_on, 0), null::uuid, null::text
      from inv_bills b join inv_suppliers s on s.id = b.supplier_id
     where b.org_id = p_org and b.status = 'open' and b.due_on <= p_upto;

  -- 已經進貨、還沒收到帳單的（跟「應付與付款排程」同一套分法）
  return query
    select greatest(z.due, v_today), z.nm || '（' || extract(month from z.close_on)::int || ' 月，還沒收到帳單）', 'bill'::text,
           -z.a, true, greatest(v_today - z.due, 0), null::uuid, null::text
      from (select g.nm, g.close_on, public._inv_due_on(g.close_on, g.pay_month, g.pay_day) as due, sum(g.total)::bigint as a
              from (select s.name as nm, s.id as sid, r2.store_id, s.pay_month, s.pay_day, public._inv_close_on(r2.received_on, s.close_day) as close_on, r2.total
                      from inv_receipts r2 join inv_suppliers s on s.id = r2.supplier_id
                     where r2.org_id = p_org and r2.pay_later and r2.bill_id is null and r2.status = 'posted') g
             group by g.sid, g.nm, g.store_id, g.close_on, g.pay_month, g.pay_day) z
     where z.due <= p_upto and z.a > 0;

  -- 每月固定：從最近一次的那一筆往後推（已經帶出下一筆的、那個月另外登記過的，不從舊的推）
  return query
    select y.d, coalesce(nullif(public._fin_note_shift(h.note, y.m), ''), k.label), 'fixed'::text, -h.amount, false, 0, null::uuid, null::text
      from fin_entries h
      join fin_categories k on k.code = h.category_code and k.is_active
      cross join lateral (
        select gs::date as m,
               case when h.entry_date = public._month_day(h.entry_date, 31) then public._month_day(gs::date, 31)
                    else public._month_day(gs::date, extract(day from h.entry_date)::int) end as d
          from generate_series(date_trunc('month', h.entry_date) + interval '1 month', date_trunc('month', p_upto), interval '1 month') gs) y
     where h.org_id = p_org and h.kind = 'expense' and h.is_fixed and h.deleted_at is null and h.amount > 0
       and h.entry_date >= (v_m0 - interval '1 month')::date
       and h.category_code not in ('pay_salary', 'pay_hourly', 'pay_bonus', 'pay_insurance', 'pay_pension')
       and not exists (select 1 from fin_entries c where c.from_entry_id = h.id and c.source = 'carried')
       and not exists (select 1 from fin_entries t
                        where t.store_id = h.store_id and t.kind = 'expense' and t.deleted_at is null and t.id <> h.id
                          and t.category_code = h.category_code and public._fin_note_key(t.note) = public._fin_note_key(h.note)
                          and date_trunc('month', t.entry_date) > date_trunc('month', h.entry_date))
       and y.d > v_today and y.d <= p_upto;

  -- 訂閱：從下次扣款日一次一次往後推
  return query
    with recursive t as (
      select b.id, b.name, b.twd, b.cycle, b.anchor_day::int as dy, b.currency, b.next_on as d
        from subscriptions b where b.org_id = p_org and b.is_active
      union all
      select t.id, t.name, t.twd, t.cycle, t.dy, t.currency, public._sub_next(t.d, t.cycle, t.dy) from t where t.d < p_upto)
    select t.d, t.name, 'sub'::text, -t.twd, t.currency <> 'TWD', 0, null::uuid, null::text
      from t where t.d between v_today and p_upto and t.twd > 0;

  -- 薪水與勞健保：w ＝ 哪個月的薪水
  return query
    with pay as (
      select e.store_id, date_trunc('month', e.entry_date)::date as w,
             case when e.category_code in ('pay_insurance', 'pay_pension') then 'ins' else 'pay' end as t, sum(e.amount) as a
        from fin_entries e
       where e.org_id = p_org and e.kind = 'expense' and e.deleted_at is null and e.entry_date >= v_from and e.entry_date < v_m0
         and e.category_code in ('pay_salary', 'pay_hourly', 'pay_bonus', 'pay_insurance', 'pay_pension')
       group by 1, 2, 3),
    last as (select distinct on (pay.store_id, pay.t) pay.store_id, pay.t, pay.a from pay order by pay.store_id, pay.t, pay.w desc),
    due as (
      select gs::date as w, l.t, coalesce(p.a, l.a) as a, p.a is null as e,
             public._month_day((gs + interval '1 month')::date, case when l.t = 'pay' then c_payday else 31 end) as d
        from generate_series(v_m0 - interval '1 month', date_trunc('month', p_upto), interval '1 month') gs
        cross join last l
        left join pay p on p.store_id = l.store_id and p.t = l.t and p.w = gs::date)
    select due.d, extract(month from due.w)::int || case when due.t = 'pay' then ' 月薪水' else ' 月勞健保' end, 'labor'::text,
           -sum(due.a)::bigint, bool_or(due.e), 0, null::uuid, null::text
      from due where due.d between v_today and p_upto group by due.d, due.w, due.t;

  -- 其他費用：近 3 個月平均，扣掉上面已經列的
  select coalesce(sum(e.amount), 0)::numeric / v_days into v_cost
    from fin_entries e
   where e.org_id = p_org and e.kind = 'expense' and e.deleted_at is null and e.entry_date >= v_from and e.entry_date < v_m0
     and not e.is_fixed
     and e.category_code not in ('pay_salary', 'pay_hourly', 'pay_bonus', 'pay_insurance', 'pay_pension')
     and not exists (select 1 from sub_charges c where c.entry_id = e.id)
     and not exists (select 1 from inv_receipts i where i.id = e.receipt_id and i.pay_later)
     -- 後來才勾成每月固定的（店租、加盟月費）：勾之前那幾個月也不算進平均
     and not exists (select 1 from fin_entries h
                      where h.store_id = e.store_id and h.kind = 'expense' and h.is_fixed and h.deleted_at is null
                        and h.entry_date >= (v_m0 - interval '1 month')::date
                        and h.category_code = e.category_code and public._fin_note_key(h.note) = public._fin_note_key(e.note));

  -- 營收：每間店拿近 3 個月裡補好的那幾個月，換成一天多少再加起來
  for r in select s.id from stores s where s.org_id = p_org and s.deleted_at is null
              and (exists (select 1 from fin_entries e where e.store_id = s.id and e.kind = 'revenue' and e.deleted_at is null)
                   or exists (select 1 from orders o where o.store_id = s.id and o.status = 'paid')) loop
    select sum((x->>'rev_total')::numeric) / nullif(sum(((x->>'month')::date + interval '1 month')::date - (x->>'month')::date), 0) into v_d
      from jsonb_array_elements(public._fin_pnl_core(p_org, r.id)) x
     where (x->>'month')::date >= v_from and (x->>'month')::date < v_m0 and x->>'rev_total' is not null;
    v_rev := v_rev + coalesce(v_d, 0);
  end loop;

  return query
    select gs::date, w.n, w.t, w.a, true, 0, null::uuid, null::text
      from generate_series(v_today + 7, p_upto, interval '7 days') gs
      cross join (values ('一週營收', 'rev', round(v_rev * 7)::bigint), ('一週進貨與雜支', 'other', -round(v_cost * 7)::bigint)) w(n, t, a)
     where w.a <> 0;

  -- 自己加的
  return query
    select y.d, p.name, 'plan'::text, p.amount, false, 0, p.id, p.every
      from cash_plans p
      cross join lateral (
        select p.on_date as d where p.every = ''
        union all
        select public._month_day(gs::date, extract(day from p.on_date)::int)
          from generate_series(date_trunc('month', p.on_date), date_trunc('month', p_upto), interval '1 month') gs where p.every = 'month') y
     where p.org_id = p_org and y.d between v_today and p_upto;
end $function$;

/* ── 讀整頁 ── */
create or replace function public.admin_cash_tx()
 returns jsonb language plpgsql stable security definer set search_path to 'public'
as $function$
declare
  v_org   uuid := public.current_org_id();
  v_today date := (now() at time zone 'Asia/Taipei')::date;
begin
  if not coalesce(public.can('finance.read'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長可以看現金與銀行');
  end if;
  return jsonb_build_object('ok', true, 'today', v_today,
    'floor', (select o.cash_floor from orgs o where o.id = v_org),
    -- 客人儲值還沒用掉的本金（贈點不算、測試帳號不算）
    'stored', (select coalesce(sum(t.amount - t.bonus_amount), 0)::bigint from wallet_txns t join members m on m.id = t.member_id
                where m.org_id = v_org and not m.is_test and t.status = 'completed'),
    'stores', (select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name) order by s.code), '[]'::jsonb)
                 from stores s where s.org_id = v_org and s.deleted_at is null and not coalesce(s.is_virtual, false)),
    'accounts', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'kind', a.kind, 'name', a.name, 'store_id', a.store_id, 'note', a.note, 'active', a.is_active,
                          'balance', coalesce(b.amount, 0), 'on', coalesce(b.on_date, (a.created_at at time zone 'Asia/Taipei')::date),
                          'logs', (select coalesce(jsonb_agg(jsonb_build_object('on', g.on_date, 'amount', g.amount, 'by', g.nm) order by g.on_date desc), '[]'::jsonb)
                                     from (select x.on_date, x.amount, st.name as nm from cash_balances x left join staff st on st.id = x.by_staff_id
                                            where x.account_id = a.id order by x.on_date desc limit 26) g)) order by a.created_at), '[]'::jsonb)
                   from cash_accounts a
                   left join lateral (select x.amount, x.on_date from cash_balances x where x.account_id = a.id order by x.on_date desc limit 1) b on true
                  where a.org_id = v_org),
    'plans', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name, 'amount', p.amount, 'on', p.on_date, 'every', p.every) order by p.on_date), '[]'::jsonb)
                from cash_plans p where p.org_id = v_org),
    'events', (select coalesce(jsonb_agg(jsonb_build_object('date', e.on_date, 'name', e.name, 'src', e.src, 'amount', e.amount, 'est', e.est, 'late', e.late,
                        'plan_id', e.plan_id, 'every', e.every) order by e.on_date, e.amount desc), '[]'::jsonb)
                 from public._cash_events(v_org, v_today + 90) e));
end $function$;

/* ── 帳戶：新增（連同現在的餘額）、修改 ── */
create or replace function public.admin_cash_account_save_tx(p_id uuid, p_data jsonb)
 returns jsonb language plpgsql security definer set search_path to 'public'
as $function$
declare
  v_org    uuid := public.current_org_id();
  v_staff  uuid := (select staff_id from public.current_staff());
  v_name   text := left(btrim(coalesce(p_data->>'name', '')), 40);
  v_kind   text := p_data->>'kind';
  v_store  uuid := nullif(p_data->>'store_id', '')::uuid;
  v_note   text := left(nullif(btrim(p_data->>'note'), ''), 60);
  v_active boolean := coalesce((p_data->>'active')::boolean, true);
  v_bal    bigint := round(nullif(p_data->>'balance', '')::numeric)::bigint;
  v_id     uuid;
begin
  if not coalesce(public.can('finance.write'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長可以改帳戶'); end if;
  if v_name = '' then return jsonb_build_object('ok', false, 'reason', 'no_name', 'message', '名稱要填'); end if;
  if v_kind is null or v_kind not in ('bank', 'cash', 'wallet', 'other') then
    return jsonb_build_object('ok', false, 'reason', 'bad_kind', 'message', '請選種類'); end if;
  if v_store is not null and not exists (select 1 from stores where id = v_store and org_id = v_org and deleted_at is null and not coalesce(is_virtual, false)) then
    return jsonb_build_object('ok', false, 'reason', 'bad_store', 'message', '找不到這間門市'); end if;
  if p_id is null then
    if v_bal is null or v_bal < 0 then return jsonb_build_object('ok', false, 'reason', 'bad_amount', 'message', '現在的餘額要填，沒有錢就打 0'); end if;
    insert into cash_accounts (org_id, store_id, kind, name, note, is_active, created_by_staff_id, updated_by_staff_id)
    values (v_org, v_store, v_kind, v_name, v_note, v_active, v_staff, v_staff) returning id into v_id;
    insert into cash_balances (account_id, on_date, amount, by_staff_id) values (v_id, (now() at time zone 'Asia/Taipei')::date, v_bal, v_staff);
  else
    update cash_accounts set store_id = v_store, kind = v_kind, name = v_name, note = v_note, is_active = v_active, updated_by_staff_id = v_staff, updated_at = now()
     where id = p_id and org_id = v_org returning id into v_id;
    if v_id is null then return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這個帳戶，請重新整理'); end if;
  end if;
  return jsonb_build_object('ok', true, 'id', v_id);
end $function$;

create or replace function public.admin_cash_account_delete_tx(p_id uuid)
 returns jsonb language plpgsql security definer set search_path to 'public'
as $function$
begin
  if not coalesce(public.can('finance.write'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長可以刪帳戶'); end if;
  delete from cash_accounts where id = p_id and org_id = public.current_org_id();
  if not found then return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這個帳戶，請重新整理'); end if;
  return jsonb_build_object('ok', true);
end $function$;

/* ── 更新餘額：一次好幾個帳戶，全部成功才算 ── */
create or replace function public.admin_cash_update_tx(p_on date, p_items jsonb)
 returns jsonb language plpgsql security definer set search_path to 'public'
as $function$
declare
  v_org   uuid := public.current_org_id();
  v_staff uuid := (select staff_id from public.current_staff());
  v_n     int;
begin
  if not coalesce(public.can('finance.write'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長可以更新餘額'); end if;
  if p_on is null or p_on > (now() at time zone 'Asia/Taipei')::date then
    return jsonb_build_object('ok', false, 'reason', 'bad_date', 'message', '日期不能是今天之後'); end if;
  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    return jsonb_build_object('ok', false, 'reason', 'empty', 'message', '至少要填一個帳戶'); end if;
  if exists (select 1 from jsonb_array_elements(p_items) i where coalesce((i->>'amount')::numeric, -1) < 0) then
    return jsonb_build_object('ok', false, 'reason', 'bad_amount', 'message', '金額要是 0 或以上'); end if;
  if exists (select 1 from jsonb_array_elements(p_items) i
              where not exists (select 1 from cash_accounts a where a.id = (i->>'id')::uuid and a.org_id = v_org and a.is_active)) then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '有帳戶不在了或已經停用，請重新整理'); end if;
  insert into cash_balances (account_id, on_date, amount, by_staff_id)
  select distinct on ((i->>'id')::uuid) (i->>'id')::uuid, p_on, round((i->>'amount')::numeric)::bigint, v_staff from jsonb_array_elements(p_items) i
  on conflict (account_id, on_date) do update set amount = excluded.amount, by_staff_id = excluded.by_staff_id, updated_at = now();
  get diagnostics v_n = row_count;
  return jsonb_build_object('ok', true, 'n', v_n);
end $function$;

/* ── 預計的收支 ── */
create or replace function public.admin_cash_plan_save_tx(p_id uuid, p_data jsonb)
 returns jsonb language plpgsql security definer set search_path to 'public'
as $function$
declare
  v_org   uuid := public.current_org_id();
  v_staff uuid := (select staff_id from public.current_staff());
  v_name  text := left(btrim(coalesce(p_data->>'name', '')), 40);
  v_amt   bigint := round(nullif(p_data->>'amount', '')::numeric)::bigint;
  v_on    date := nullif(p_data->>'on', '')::date;
  v_every text := coalesce(p_data->>'every', '');
  v_id    uuid;
begin
  if not coalesce(public.can('finance.write'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長可以加預計的收支'); end if;
  if v_name = '' then return jsonb_build_object('ok', false, 'reason', 'no_name', 'message', '名稱要填'); end if;
  if coalesce(v_amt, 0) = 0 then return jsonb_build_object('ok', false, 'reason', 'bad_amount', 'message', '金額要大於 0'); end if;
  if v_every not in ('', 'month') then return jsonb_build_object('ok', false, 'reason', 'bad_every', 'message', '請選多久一次'); end if;
  if v_on is null or (v_every = '' and v_on < (now() at time zone 'Asia/Taipei')::date) then
    return jsonb_build_object('ok', false, 'reason', 'bad_date', 'message', '日期要填今天或之後'); end if;
  if p_id is null then
    insert into cash_plans (org_id, name, amount, on_date, every, created_by_staff_id, updated_by_staff_id)
    values (v_org, v_name, v_amt, v_on, v_every, v_staff, v_staff) returning id into v_id;
  else
    update cash_plans set name = v_name, amount = v_amt, on_date = v_on, every = v_every, updated_by_staff_id = v_staff, updated_at = now()
     where id = p_id and org_id = v_org returning id into v_id;
    if v_id is null then return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這一筆，請重新整理'); end if;
  end if;
  return jsonb_build_object('ok', true, 'id', v_id);
end $function$;

create or replace function public.admin_cash_plan_delete_tx(p_id uuid)
 returns jsonb language plpgsql security definer set search_path to 'public'
as $function$
begin
  if not coalesce(public.can('finance.write'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長可以刪預計的收支'); end if;
  delete from cash_plans where id = p_id and org_id = public.current_org_id();
  if not found then return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這一筆，請重新整理'); end if;
  return jsonb_build_object('ok', true);
end $function$;

/* ── 安全存量 ── */
create or replace function public.admin_cash_floor_tx(p_amount bigint)
 returns jsonb language plpgsql security definer set search_path to 'public'
as $function$
begin
  if not coalesce(public.can('finance.write'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長可以改安全存量'); end if;
  if coalesce(p_amount, -1) < 0 then return jsonb_build_object('ok', false, 'reason', 'bad_amount', 'message', '金額要是 0 或以上'); end if;
  update orgs set cash_floor = p_amount where id = public.current_org_id();
  return jsonb_build_object('ok', true);
end $function$;

revoke execute on function public._cash_events(uuid, date) from public, anon, authenticated;
revoke execute on function public.admin_cash_tx() from public, anon;
revoke execute on function public.admin_cash_account_save_tx(uuid, jsonb) from public, anon;
revoke execute on function public.admin_cash_account_delete_tx(uuid) from public, anon;
revoke execute on function public.admin_cash_update_tx(date, jsonb) from public, anon;
revoke execute on function public.admin_cash_plan_save_tx(uuid, jsonb) from public, anon;
revoke execute on function public.admin_cash_plan_delete_tx(uuid) from public, anon;
revoke execute on function public.admin_cash_floor_tx(bigint) from public, anon;
grant execute on function public.admin_cash_tx() to authenticated;
grant execute on function public.admin_cash_account_save_tx(uuid, jsonb) to authenticated;
grant execute on function public.admin_cash_account_delete_tx(uuid) to authenticated;
grant execute on function public.admin_cash_update_tx(date, jsonb) to authenticated;
grant execute on function public.admin_cash_plan_save_tx(uuid, jsonb) to authenticated;
grant execute on function public.admin_cash_plan_delete_tx(uuid) to authenticated;
grant execute on function public.admin_cash_floor_tx(bigint) to authenticated;

/* ── 驗證（一次看完；⑤⑥ 是拿現在帳上的資料真的推一次）── */
with ev as materialized (
  select e.* from public._cash_events((select org_id from stores where id = '22222222-2222-2222-2222-222222222222'), (now() at time zone 'Asia/Taipei')::date + 45) e),
fn as (select p.oid, p.proname, p.prosecdef from pg_proc p where p.pronamespace = 'public'::regnamespace and (p.proname like 'admin\_cash\_%' or p.proname = '_cash_events'))
select '① 三張表' as "項目", case when count(*) = 3 and bool_and(c.relrowsecurity) then '✅' else '🔴' end || ' ' || count(*) || ' 張，RLS 都開' as "結果"
  from pg_class c where c.relnamespace = 'public'::regnamespace and c.relname in ('cash_accounts', 'cash_balances', 'cash_plans')
union all
select '② 前端直接讀不到表', case when count(*) = 0 then '✅ 沒有任何一張開給前端' else '🔴 ' || string_agg(t, '、') end
  from unnest(array['cash_accounts', 'cash_balances', 'cash_plans']) t where has_table_privilege('anon', 'public.' || t, 'select') or has_table_privilege('authenticated', 'public.' || t, 'select')
union all
select '③ 函式', case when count(*) = 8 and bool_and(prosecdef) then '✅' else '🔴' end || ' ' || count(*) || ' 支（要 8 支）' from fn
union all
select '④ 權限', case when count(*) filter (where has_function_privilege('anon', oid, 'execute')) = 0
                       and count(*) filter (where has_function_privilege('authenticated', oid, 'execute')) = 7
                       and not has_function_privilege('authenticated', 'public._cash_events(uuid,date)', 'execute') then '✅ 登入的人 7 支、沒登入 0 支、內部那支前端叫不到' else '🔴 權限不對' end from fn
union all
select '⑤ 未來 45 天推得出來', case when count(distinct src) >= 5 then '✅ ' else '🔴 ' end || string_agg(distinct src, '、') || '，共 ' || count(*) || ' 筆' from ev
union all
select '⑥ 每一筆', string_agg(to_char(on_date, 'MM/DD') || '　' || name || '　' || case when est then '約 ' else '' end || amount, E'\n' order by on_date, amount desc) from ev;
