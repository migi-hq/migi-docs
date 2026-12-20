-- ============================================================
-- 2026-12-20 月結與匯出（管理後台「ERP 財務 › 月結與匯出」）
-- 使用者 12-19 看過預覽後說「可以推」；四件事照建議拍板：
--   ① 一次結一間店（總部記帳單位也算一間）
--   ② 檢查清單沒過也能結，只提醒不擋
--   ③ 只有執行長能重新打開，原因必填、留紀錄；只能重開最近一個已結算的月份
--   ④ POS 訂單作廢碰到已結算的月份照樣能作廢（這一份不鎖訂單，見檔尾「刻意不做」）
--
-- 規則照世界級（NetSuite／QuickBooks／Xero／Sage Intacct 的鎖帳）：
--   · 鎖帳用「已結到哪一個月」：一個月一個月依序結；第一次結算選開始的月份，那個月和更早的一起鎖
--   · 漏記的錢記在還沒結算的月份（Sage Intacct 的做法），真的要改才請執行長重新打開
--   · 本月還沒過完不能結
--
-- 擋在哪裡（觸發器，不改各支寫入函式 ⇒ 之後新加的寫入路徑也自動被擋）：
--   fin_entries   新增、刪除，或改日期／金額／細項／門市／種類／刪除／掛哪項財產（備註、憑證、固定與否照樣能改）
--   inv_moves     日期落在已結算月份的庫存異動（盤點、補登進貨…）；POS 賣出用現在的時間，不受影響
--   fin_assets    改啟用日、年數、處理方式、門市、刪除、處分日 ⇒ 會改到已結算月份的折舊時擋
--   另外：照年數提折舊的財產，啟用月份已結算時，不能再加付款（會改到過去每個月的折舊）
-- 自動寫入的兩支同批修：
--   _fin_carry   每月固定費用帶入：跳過已結算的月份（不然打開舊月份會整頁失敗）
--   _sub_post    訂閱自動記帳：扣款日落在已結算月份 ⇒ 改記在下一個還沒結算的月份的 1 號
--
-- 🔴 驗證段不准 raise（硬規則 1.8）；行為測試在 sql/checks/2026-12-20_驗月結鎖帳.sql
-- ============================================================

-- ── 1. 資料表 ───────────────────────────────────────────────
create table if not exists public.fin_close_state (
  store_id     uuid primary key references public.stores(id),
  org_id       uuid not null references public.orgs(id),
  closed_month date not null check (closed_month = date_trunc('month', closed_month)::date),
  first_month  date not null check (first_month = date_trunc('month', first_month)::date),
  updated_at   timestamptz not null default now(),
  constraint fin_close_state_order check (first_month <= closed_month)
);
comment on table public.fin_close_state is '月結：每間店（含總部記帳單位）已經結到哪一個月。closed_month 和更早的月份鎖住；first_month ＝ 第一次結算選的月份（重新打開到它之前就整列刪掉）';
alter table public.fin_close_state enable row level security;
revoke all on public.fin_close_state from anon, authenticated;

create table if not exists public.fin_close_log (
  id         uuid primary key default gen_random_uuid(),
  org_id     uuid not null references public.orgs(id),
  store_id   uuid not null references public.stores(id),
  month      date not null check (month = date_trunc('month', month)::date),
  action     text not null check (action in ('close', 'reopen')),
  reason     text check (char_length(reason) <= 200),
  snapshot   jsonb not null default '{}'::jsonb,
  staff_id   uuid references public.staff(id),
  created_at timestamptz not null default now(),
  constraint fin_close_log_reopen_reason check (action <> 'reopen' or char_length(btrim(coalesce(reason, ''))) >= 1)
);
comment on table public.fin_close_log is '月結紀錄：誰在什麼時候結算或重新打開哪個月、為什麼。snapshot ＝ 結算當下的營收、費用、損益與還沒處理的項目。只增不改';
create index if not exists fin_close_log_store_idx on public.fin_close_log (store_id, created_at desc);
alter table public.fin_close_log enable row level security;
revoke all on public.fin_close_log from anon, authenticated;

-- ── 2. 小工具 ───────────────────────────────────────────────
create or replace function public._fin_month_label(p_d date)
returns text language sql immutable set search_path to 'public' as $$
  select to_char(p_d, 'YYYY') || ' 年 ' || extract(month from p_d)::int || ' 月'
$$;

/* 這間店鎖到哪一天（已結算最後一個月的月底）；沒結算過 ⇒ null */
create or replace function public._fin_closed_through(p_store uuid)
returns date language sql stable security definer set search_path to 'public' as $$
  select (s.closed_month + interval '1 month' - interval '1 day')::date
    from public.fin_close_state s where s.store_id = p_store
$$;

/* 日期落在已結算的月份 ⇒ 擋下。訊息是寫給人看的（後台會原樣顯示 P0001 的訊息） */
create or replace function public._fin_close_guard(p_store uuid, p_date date, p_what text default null)
returns void language plpgsql stable security definer set search_path to 'public' as $$
declare v_end date;
begin
  if p_store is null or p_date is null then return; end if;
  v_end := public._fin_closed_through(p_store);
  if v_end is null or p_date > v_end then return; end if;
  raise exception '%', coalesce(p_what, public._fin_month_label(p_date) || '已經結算，這一筆不能新增、修改或刪除。')
    || '漏記的請記在還沒結算的月份；真的要改，請執行長到「月結與匯出」重新打開 '
    || public._fin_month_label(date_trunc('month', v_end)::date) || '。'
    using errcode = 'P0001';
end $$;

/* 照年數提折舊的財產：啟用月份已結算時，改它的成本會改到已結算月份的折舊 */
create or replace function public._fin_close_asset_guard(p_asset uuid)
returns void language plpgsql stable security definer set search_path to 'public' as $$
declare a record;
begin
  select store_id, treatment, in_service_on, code, name into a from public.fin_assets where id = p_asset;
  if not found or a.treatment <> 'depreciate' or a.in_service_on is null then return; end if;
  perform public._fin_close_guard(a.store_id, date_trunc('month', a.in_service_on)::date,
    format('「%s %s」從 %s開始提折舊，那個月已經結算；改它的付款會改到已結算月份的折舊。',
           a.code, a.name, public._fin_month_label(a.in_service_on)));
end $$;

-- ── 3. 擋寫入的觸發器 ──────────────────────────────────────
create or replace function public._fin_entries_close_guard()
returns trigger language plpgsql security definer set search_path to 'public' as $$
begin
  if tg_op = 'INSERT' then
    perform public._fin_close_guard(new.store_id, new.entry_date);
    if new.asset_id is not null and new.deleted_at is null then perform public._fin_close_asset_guard(new.asset_id); end if;
    return new;
  end if;
  if tg_op = 'DELETE' then
    if old.deleted_at is null then perform public._fin_close_guard(old.store_id, old.entry_date); end if;
    return old;
  end if;
  -- UPDATE：只擋會動到數字的欄位；備註、憑證、固定與否照樣能改（漏傳的發票結算後也補得上）
  if (new.entry_date, new.amount, new.category_code, new.store_id, new.kind, new.deleted_at, new.asset_id)
     is distinct from (old.entry_date, old.amount, old.category_code, old.store_id, old.kind, old.deleted_at, old.asset_id) then
    if old.deleted_at is null then perform public._fin_close_guard(old.store_id, old.entry_date); end if;
    if new.deleted_at is null then perform public._fin_close_guard(new.store_id, new.entry_date); end if;
    if (new.amount, new.deleted_at, new.asset_id) is distinct from (old.amount, old.deleted_at, old.asset_id) then
      if old.asset_id is not null then perform public._fin_close_asset_guard(old.asset_id); end if;
      if new.asset_id is not null and new.asset_id is distinct from old.asset_id then perform public._fin_close_asset_guard(new.asset_id); end if;
    end if;
  end if;
  return new;
end $$;

drop trigger if exists trg_fin_entries_close_guard on public.fin_entries;
create trigger trg_fin_entries_close_guard
  before insert or update or delete on public.fin_entries
  for each row execute function public._fin_entries_close_guard();

create or replace function public._inv_moves_close_guard()
returns trigger language plpgsql security definer set search_path to 'public' as $$
declare v_d date := (new.moved_at at time zone 'Asia/Taipei')::date;
begin
  perform public._fin_close_guard(new.store_id, v_d,
    public._fin_month_label(v_d) || '已經結算，那個月的庫存（進貨、盤點、損耗）不能再改。');
  return new;
end $$;

drop trigger if exists trg_inv_moves_close_guard on public.inv_moves;
create trigger trg_inv_moves_close_guard
  before insert on public.inv_moves
  for each row execute function public._inv_moves_close_guard();

create or replace function public._fin_assets_close_guard()
returns trigger language plpgsql security definer set search_path to 'public' as $$
declare v_from date; v_first date;
begin
  if tg_op = 'INSERT' then return new; end if;   -- 新的財產卡沒有成本，掛付款那一刻由 fin_entries 那一關擋
  select min(e.entry_date) into v_first from public.fin_entries e where e.asset_id = old.id and e.deleted_at is null;
  if v_first is null then return new; end if;     -- 沒有付款 ⇒ 沒有成本 ⇒ 改什麼都不影響損益
  -- 啟用日、年數、處理方式、門市、刪除：影響從啟用（費用化列管是付款那個月）起的每個月
  if (new.in_service_on, new.useful_years, new.treatment, new.store_id, new.deleted_at)
     is distinct from (old.in_service_on, old.useful_years, old.treatment, old.store_id, old.deleted_at)
     and not (old.treatment = 'expensed' and new.treatment = 'expensed' and new.store_id = old.store_id
              and new.deleted_at is not distinct from old.deleted_at) then
    v_from := least(date_trunc('month', coalesce(old.in_service_on, v_first))::date,
                    date_trunc('month', coalesce(new.in_service_on, v_first))::date,
                    date_trunc('month', v_first)::date);
    perform public._fin_close_guard(old.store_id, v_from,
      format('「%s %s」的折舊從 %s開始算，那個月已經結算；這個改動會改到已結算月份的折舊。', old.code, old.name, public._fin_month_label(v_from)));
    if new.store_id is distinct from old.store_id then perform public._fin_close_guard(new.store_id, v_from); end if;
  end if;
  -- 處分與撤銷處分：處分那個月之後就不再提折舊
  if old.treatment = 'depreciate' and new.disposed_on is distinct from old.disposed_on then
    v_from := (date_trunc('month', least(coalesce(old.disposed_on, 'infinity'::date), coalesce(new.disposed_on, 'infinity'::date)))
               + interval '1 month')::date;
    perform public._fin_close_guard(old.store_id, v_from,
      format('「%s %s」處分後的月份（%s起）已經結算；改處分日會改到已結算月份的折舊。', old.code, old.name, public._fin_month_label(v_from)));
  end if;
  return new;
end $$;

drop trigger if exists trg_fin_assets_close_guard on public.fin_assets;
create trigger trg_fin_assets_close_guard
  before update on public.fin_assets
  for each row execute function public._fin_assets_close_guard();

-- ── 4. 自動寫入的兩支：跳過已結算的月份（函式體照線上版，只加標了「月結」的幾行）──
create or replace function public._fin_carry(p_store uuid, p_upto date)
 returns integer
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare
  v_today date := (now() at time zone 'Asia/Taipei')::date;
  v_last  date := least(date_trunc('month', p_upto)::date, date_trunc('month', v_today)::date);
  v_m     date;
  v_eom   date;
  v_day   date;
  v_n     int := 0;
  v_closed date;   -- 月結（2026-12-20）
  r       record;
begin
  -- 從最早一筆固定費用的下一個月開始，一個月一個月往下帶（前一個月帶出來的，下一圈會再往下帶）
  select date_trunc('month', min(e.entry_date))::date into v_m
    from fin_entries e
   where e.store_id = p_store and e.kind = 'expense' and e.is_fixed and e.deleted_at is null;
  if v_m is null then return 0; end if;
  v_m := (v_m + interval '1 month')::date;
  -- 月結（2026-12-20）：已結算的月份不再帶（帶進去會被鎖帳擋下，整頁失敗）
  select closed_month into v_closed from fin_close_state where store_id = p_store;
  if v_closed is not null then v_m := greatest(v_m, (v_closed + interval '1 month')::date); end if;

  while v_m <= v_last loop
    v_eom := (v_m + interval '1 month' - interval '1 day')::date;
    for r in
      select e.* from fin_entries e
       where e.store_id = p_store and e.kind = 'expense' and e.is_fixed and e.deleted_at is null
         and e.entry_date >= (v_m - interval '1 month')::date and e.entry_date < v_m
         -- 停用的細項不再帶（2026-12-04 費用分類管理）
         and exists (select 1 from fin_categories k where k.code = e.category_code and k.is_active)
         and not exists (select 1 from fin_entries c where c.from_entry_id = e.id and c.source = 'carried')
         -- 那個月已經有同類別、同備註（開頭的年月不算，2026-12-05 起也認「2026年11月」）的一筆就不帶
         and not exists (select 1 from fin_entries t
                          where t.store_id = p_store and t.kind = 'expense' and t.deleted_at is null
                            and t.entry_date >= v_m and t.entry_date <= v_eom
                            and t.category_code = e.category_code
                            and public._fin_note_key(t.note) = public._fin_note_key(e.note))
       order by e.entry_date, e.created_at
    loop
      -- 月底那天帶到月底；其他照同一天，超過那個月的天數就落在月底
      if r.entry_date = (date_trunc('month', r.entry_date) + interval '1 month' - interval '1 day')::date then
        v_day := v_eom;
      else
        v_day := least(v_m + (extract(day from r.entry_date)::int - 1), v_eom);
      end if;
      continue when v_day > v_today;   -- 還沒到那一天，之後打開再帶

      insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note,
                               is_fixed, from_entry_id, source)
      values (r.org_id, p_store, v_day, 'expense', r.category_code, r.amount,
              public._fin_note_shift(r.note, v_m),
              true, r.id, 'carried')
      on conflict (from_entry_id) where source = 'carried' do nothing;
      if found then v_n := v_n + 1; end if;
    end loop;
    v_m := (v_m + interval '1 month')::date;
  end loop;
  return v_n;
end $function$;

create or replace function public._sub_post(p_today date default null::date)
 returns integer
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare
  v_today date := coalesce(p_today, (now() at time zone 'Asia/Taipei')::date);
  s subscriptions%rowtype; v_next date; v_entry uuid; v_charge uuid; v_n int := 0;
  v_store uuid; v_day date; v_end date;   -- 月結（2026-12-20）
begin
  for s in select * from subscriptions where is_active and next_on <= v_today order by next_on for update loop
    while s.next_on <= v_today loop
      insert into sub_charges (org_id, sub_id, charge_on, amount, estimated)
      values (s.org_id, s.id, s.next_on, s.twd, s.currency <> 'TWD')
      on conflict (sub_id, charge_on) do nothing returning id into v_charge;
      if v_charge is not null then
        v_store := coalesce(s.store_id, public._hq_store(s.org_id));
        if v_store is not null then
          -- 月結（2026-12-20）：扣款日落在已結算的月份 ⇒ 記在下一個還沒結算的月份的 1 號（扣款紀錄照舊是真的扣款日）
          v_end := public._fin_closed_through(v_store);
          v_day := case when v_end is not null and s.next_on <= v_end then v_end + 1 else s.next_on end;
          insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note, source)
          values (s.org_id, v_store, v_day, 'expense', s.category_code, s.twd, s.name, 'sub') returning id into v_entry;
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
end $function$;

-- ── 5. 權限：重新打開只有執行長（can() 多一個碼，其他碼不變）──
create or replace function public.can(p_perm text)
 returns boolean
 language sql
 stable security definer
 set search_path to 'public'
as $function$
  /* 🎯 判斷點一律呼叫 can('動詞.名詞')，不要在 policy 裡比對 role 字串（CLAUDE.md 待辦 29 ①）。
     「權限怎麼決定」與「誰有權限」分家：日後換成查 role_permissions 表時，所有呼叫點一行都不用改。
     ⚠ 權限碼用動詞不用頁面名；控制在 10–15 個以內。
     · member.lookup：前場每天在做的事（櫃檯查客人）⇒ 只要是店員（2026-09-09）
     · admin.access：能不能進管理後台 ⇒ 總部、老闆、店長（2026-12-09 店長叫貨；店長只看得到進銷存那幾頁，
       那些函式用 _inv_can 限在他自己的店；其他頁的函式照舊只有總部與老闆過得了）
     · finance.reopen：重新打開已結算的月份 ⇒ 只有執行長（2026-12-20 月結，使用者照建議拍板）
     · 其他：總部與老闆 */
  select case
    when p_perm = 'member.lookup'
      then exists (select 1 from public.current_staff())
    when p_perm = 'admin.access'
      then exists (select 1 from public.current_staff() cs where cs.role in ('hq', 'owner', 'manager'))
    when p_perm = 'finance.reopen'
      then exists (select 1 from public.current_staff() cs where cs.role = 'owner')
    else exists (
      select 1 from public.current_staff() cs
       where cs.role in ('hq', 'owner')
    )
  end;
$function$;

-- ── 6. 一個月的內容：要看的事、結轉、數字（頁面與結算共用）──
create or replace function public._fin_close_detail(p_org uuid, p_store uuid, p_month date, p_pnl jsonb)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare
  m0 date := date_trunc('month', p_month)::date;
  m1 date := (date_trunc('month', p_month) + interval '1 month')::date;
  mend date := (date_trunc('month', p_month) + interval '1 month' - interval '1 day')::date;
  p0 date := (date_trunc('month', p_month) - interval '1 month')::date;
  t0 timestamptz := (date_trunc('month', p_month)::timestamp) at time zone 'Asia/Taipei';
  t1 timestamptz := ((date_trunc('month', p_month) + interval '1 month')::timestamp) at time zone 'Asia/Taipei';
  v_hq boolean := exists (select 1 from stores where id = p_store and store_type = '總部');
  v_cur jsonb; v_prev jsonb;
  v_checks jsonb := '[]'::jsonb;
  v_n int; v_has_stock boolean; v_count record;
  v_stock jsonb := null; v_points jsonb;
begin
  select x into v_cur from jsonb_array_elements(p_pnl) x where (x->>'month')::date = m0;
  select x into v_prev from jsonb_array_elements(p_pnl) x where (x->>'month')::date = p0;

  -- 要看的事（只提醒不擋）。每一項：key、label（有問題時那一句）、ok（沒問題時那一句）、n、unit、bad、go
  if not v_hq then
    v_checks := v_checks || jsonb_build_object('key', 'rev', 'label', '營收還沒補', 'ok', '營收補好了',
      'bad', coalesce(v_cur->>'src', 'miss') = 'miss', 'go', jsonb_build_object('report', 'pnl'));
  end if;

  select count(*) into v_n from fin_entries e join fin_categories c on c.code = e.category_code
   where e.store_id = p_store and e.kind = 'capex' and e.deleted_at is null and e.asset_id is null
     and coalesce(c.parent_code, '') <> 'cg_deposit' and e.entry_date >= m0 and e.entry_date < m1;
  v_checks := v_checks || jsonb_build_object('key', 'capex', 'label', '開店投資還沒建財產卡', 'ok', '開店投資都建好財產卡',
    'n', v_n, 'unit', '筆', 'bad', v_n > 0, 'go', jsonb_build_object('nav', 'capex'));

  select count(*) into v_n from fin_entries e
   where e.store_id = p_store and e.asset_id is not null and e.deleted_at is null
     and e.entry_date >= m0 and e.entry_date < m1 and coalesce(e.voucher, 'invoice') <> 'none'
     and not exists (select 1 from fin_asset_files f where f.entry_id = e.id and f.deleted_at is null);
  v_checks := v_checks || jsonb_build_object('key', 'asset_doc', 'label', '財產付款缺憑證', 'ok', '財產付款都有憑證',
    'n', v_n, 'unit', '筆', 'bad', v_n > 0, 'go', jsonb_build_object('nav', 'assets'));

  select count(*) into v_n from sub_charges c join fin_entries e on e.id = c.entry_id
   where e.store_id = p_store and e.deleted_at is null and c.deleted_at is null and c.estimated
     and e.entry_date >= m0 and e.entry_date < m1;
  v_checks := v_checks || jsonb_build_object('key', 'sub', 'label', '訂閱費還是估計金額', 'ok', '訂閱費都是實際金額',
    'n', v_n, 'unit', '筆', 'bad', v_n > 0, 'go', jsonb_build_object('nav', 'subs'));

  if exists (select 1 from inv_receipts r where r.store_id = p_store and r.pay_later) then
    select count(*) into v_n from inv_receipts r
     where r.store_id = p_store and r.status = 'posted' and not r.is_history and r.pay_later
       and coalesce(btrim(r.invoice_no), '') = '' and r.received_on >= m0 and r.received_on < m1;
    v_checks := v_checks || jsonb_build_object('key', 'rc_inv', 'label', '月結廠商的進貨單沒有發票號碼', 'ok', '月結進貨單都有發票號碼',
      'n', v_n, 'unit', '張', 'bad', v_n > 0, 'go', jsonb_build_object('nav', 'purchasing'));
    select count(*) into v_n from inv_bills b where b.store_id = p_store and b.status = 'open' and b.due_on < m1;
    v_checks := v_checks || jsonb_build_object('key', 'bills', 'label', '到期還沒付的帳單', 'ok', '到期的帳單都付了',
      'n', v_n, 'unit', '張', 'bad', v_n > 0, 'go', jsonb_build_object('nav', 'payables'));
  end if;

  if exists (select 1 from inv_pos p where p.store_id = p_store) then
    select count(*) into v_n from inv_pos p
     where p.store_id = p_store and p.status in ('sent', 'partial') and p.expected_on < m1;
    v_checks := v_checks || jsonb_build_object('key', 'po', 'label', '叫了貨還沒入庫', 'ok', '叫的貨都入庫了',
      'n', v_n, 'unit', '張', 'bad', v_n > 0, 'go', jsonb_build_object('nav', 'purchasing'));
  end if;

  v_has_stock := exists (select 1 from inv_moves mv where mv.store_id = p_store and mv.moved_at < t1);
  if v_has_stock then
    -- 月底盤點：月底前 3 天到下個月 5 號之間完成的全盤
    select c.id, c.counted_on into v_count from inv_counts c
     where c.store_id = p_store and c.status = 'posted' and c.scope = 'full'
       and c.counted_on between mend - 3 and mend + 5
     order by c.counted_on desc, c.posted_at desc limit 1;
    v_checks := v_checks || jsonb_build_object('key', 'count', 'label', extract(month from m0)::int || ' 月底的盤點還沒做',
      'ok', extract(month from m0)::int || ' 月底盤點過了', 'bad', v_count.id is null, 'go', jsonb_build_object('nav', 'stocktake'));

    select count(*) into v_n from (
      select distinct on (mv.item_id) mv.balance_after from inv_moves mv
       where mv.store_id = p_store and mv.moved_at < t1 order by mv.item_id, mv.moved_at desc, mv.id desc) z
     where z.balance_after < 0;
    v_checks := v_checks || jsonb_build_object('key', 'neg', 'label', '庫存是負數', 'ok', '沒有庫存是負數',
      'n', v_n, 'unit', '項', 'bad', v_n > 0, 'go', jsonb_build_object('nav', 'stock'));

    -- 庫存（成本）結轉：每一筆異動的 數量 × 單位成本 加起來就是庫存金額
    select jsonb_build_object(
      'open',    round(coalesce(sum(mv.qty * mv.unit_cost) filter (where mv.moved_at < t0), 0)),
      'opening', round(coalesce(sum(mv.qty * mv.unit_cost) filter (where mv.moved_at >= t0 and mv.type = 'opening'), 0)),
      'buy',     round(coalesce(sum(mv.qty * mv.unit_cost) filter (where mv.moved_at >= t0 and mv.type in ('receive', 'receive_void')), 0)),
      'ret',     round(coalesce(sum(mv.qty * mv.unit_cost) filter (where mv.moved_at >= t0 and mv.type in ('return_supplier', 'return_void')), 0)),
      'sold',    round(coalesce(sum(mv.qty * mv.unit_cost) filter (where mv.moved_at >= t0 and mv.type in ('sale', 'sale_void')), 0)),
      'loss',    round(coalesce(sum(mv.qty * mv.unit_cost) filter (where mv.moved_at >= t0 and mv.type = 'waste'), 0)),
      'xfer',    round(coalesce(sum(mv.qty * mv.unit_cost) filter (where mv.moved_at >= t0 and mv.type in ('transfer_in', 'transfer_out')), 0)),
      'adj',     round(coalesce(sum(mv.qty * mv.unit_cost) filter (where mv.moved_at >= t0 and mv.type = 'count_adjust'
                                    and (v_count.id is null or mv.ref_id is distinct from v_count.id)), 0)),
      'count',   case when v_count.id is null then null else jsonb_build_object(
                   'date', v_count.counted_on,
                   'diff', round(coalesce((select sum(x.qty * x.unit_cost) from inv_moves x
                                            where x.store_id = p_store and x.ref_id = v_count.id and x.type = 'count_adjust'), 0))) end)
      into v_stock
      from inv_moves mv where mv.store_id = p_store and mv.moved_at < t1;
  end if;

  -- 會員點數（全公司、不含測試帳號）。錢包現在加總只能跟「到今天為止的流水」比
  select jsonb_build_object(
    'open',  coalesce(sum(w.amount) filter (where w.created_at < t0), 0),
    'topup', coalesce(sum(w.amount) filter (where w.created_at >= t0 and w.created_at < t1 and w.type = 'topup'), 0),
    'bonus', coalesce(sum(w.amount) filter (where w.created_at >= t0 and w.created_at < t1 and w.type = 'adjust'
                                            and w.counter_account = 'promo_expense' and w.amount > 0), 0),
    'spend', coalesce(sum(w.amount) filter (where w.created_at >= t0 and w.created_at < t1 and w.type = 'spend'), 0),
    'other', coalesce(sum(w.amount) filter (where w.created_at >= t0 and w.created_at < t1 and not (w.type in ('topup', 'spend')
                                            or (w.type = 'adjust' and w.counter_account = 'promo_expense' and w.amount > 0))), 0),
    'ledger_now', coalesce(sum(w.amount), 0),
    'wallets_now', (select coalesce(sum(wl.balance), 0) from wallets wl join members mb on mb.id = wl.member_id
                     where wl.org_id = p_org and not mb.is_test))
    into v_points
    from wallet_txns w join members mb on mb.id = w.member_id
   where w.org_id = p_org and w.status = 'completed' and not mb.is_test;

  return jsonb_build_object(
    'month', m0,
    'checks', v_checks,
    'stock', v_stock,
    'points', v_points,
    'nums', jsonb_build_object(
      'rev', v_cur->'rev_total', 'exp', coalesce(v_cur->'exp_total', '0'::jsonb), 'src', coalesce(v_cur->>'src', 'miss'),
      'prev', case when v_prev is null then null else jsonb_build_object('month', p0, 'rev', v_prev->'rev_total', 'exp', v_prev->'exp_total') end),
    -- 跟上個月差很多的費用（細項）：差 3,000 以上而且差三成以上（上個月沒有也算）
    'big', (select coalesce(jsonb_agg(jsonb_build_object('code', z.code, 'label', z.label, 'amount', z.a, 'prev', z.p, 'diff', z.a - z.p)
                                      order by abs(z.a - z.p) desc), '[]'::jsonb)
              from (select c.code, c.label,
                           coalesce(sum(e.amount) filter (where e.entry_date >= m0), 0) as a,
                           coalesce(sum(e.amount) filter (where e.entry_date < m0), 0) as p
                      from fin_entries e join fin_categories c on c.code = e.category_code
                     where e.store_id = p_store and e.kind = 'expense' and e.deleted_at is null
                       and e.entry_date >= p0 and e.entry_date < m1
                     group by c.code, c.label) z
             where abs(z.a - z.p) >= 3000 and (z.p = 0 or abs(z.a - z.p) >= z.p * 0.3)
             limit 5)
  );
end $$;

-- ── 7. 給後台的四支 ─────────────────────────────────────────
/* 月份清單 ＋ 上方三格。p_store 一定要給（一次結一間店） */
create or replace function public.admin_fin_close_tx(p_store uuid)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare
  v_org uuid := public.current_org_id();
  v_today date := (now() at time zone 'Asia/Taipei')::date;
  v_cur date := date_trunc('month', (now() at time zone 'Asia/Taipei')::date)::date;
  v_st fin_close_state%rowtype;
  v_pnl jsonb; v_next date; v_detail jsonb; v_ps date;
begin
  if not public.can('finance.read') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長可以看月結');
  end if;
  if not exists (select 1 from stores where id = p_store and org_id = v_org and deleted_at is null) then
    return jsonb_build_object('ok', false, 'reason', 'bad_store', 'message', '找不到這間門市');
  end if;
  select * into v_st from fin_close_state where store_id = p_store;
  v_pnl := public._fin_pnl_core(v_org, p_store);
  v_next := case when v_st.store_id is null then null else (v_st.closed_month + interval '1 month')::date end;
  if v_next is not null and v_next < v_cur then
    v_detail := public._fin_close_detail(v_org, p_store, v_next, v_pnl);
  end if;
  -- 營業稅這一期（兩個月一期，下一個單月 15 號前申報）：單月 1–15 號看剛結束的那一期，其他看進行中的那一期
  v_ps := case when extract(month from v_today)::int % 2 = 1
               then case when extract(day from v_today) <= 15 then (v_cur - interval '2 month')::date else v_cur end
               else (v_cur - interval '1 month')::date end;
  return jsonb_build_object(
    'ok', true,
    'today', v_today,
    'cur_month', v_cur,
    'hq', exists (select 1 from stores where id = p_store and store_type = '總部'),
    'can_close', public.can('finance.write'),
    'can_reopen', public.can('finance.reopen'),
    'closed_month', v_st.closed_month,
    'first_month', v_st.first_month,
    'next', case when v_next is null then null
                 else jsonb_build_object('month', v_next, 'open', v_next >= v_cur,
                        'issues', (select count(*) from jsonb_array_elements(coalesce(v_detail->'checks', '[]'::jsonb)) c where (c->>'bad')::boolean)) end,
    'tax', jsonb_build_object('from', v_ps, 'to', (v_ps + interval '1 month')::date,
                              'due', (v_ps + interval '2 month' + interval '14 day')::date,
                              'closed', v_st.closed_month is not null and v_st.closed_month >= (v_ps + interval '1 month')::date),
    'months', (select coalesce(jsonb_agg(jsonb_build_object(
                  'month', x->>'month', 'rev', x->'rev_total', 'exp', x->'exp_total', 'src', x->>'src',
                  'closed_by', case when v_st.store_id is not null and (x->>'month')::date <= v_st.closed_month then
                    (select jsonb_build_object('at', l.created_at, 'name', s.name) from fin_close_log l left join staff s on s.id = l.staff_id
                      where l.store_id = p_store and l.action = 'close'
                        and l.month = greatest((x->>'month')::date, v_st.first_month)
                      order by l.created_at desc limit 1) end)
                order by x->>'month'), '[]'::jsonb)
                 from jsonb_array_elements(v_pnl) x));
end $$;

/* 右邊卡片：一個月的內容 ＋ 這個月的結算紀錄 */
create or replace function public.admin_fin_close_month_tx(p_store uuid, p_month date)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare v_org uuid := public.current_org_id();
begin
  if not public.can('finance.read') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長可以看月結');
  end if;
  if p_month is null or not exists (select 1 from stores where id = p_store and org_id = v_org and deleted_at is null) then
    return jsonb_build_object('ok', false, 'reason', 'bad_store', 'message', '找不到這間門市');
  end if;
  return jsonb_build_object('ok', true)
    || public._fin_close_detail(v_org, p_store, date_trunc('month', p_month)::date, public._fin_pnl_core(v_org, p_store))
    || jsonb_build_object('log', (select coalesce(jsonb_agg(jsonb_build_object('action', l.action, 'at', l.created_at, 'name', s.name, 'reason', l.reason)
                                                             order by l.created_at desc), '[]'::jsonb)
                                    from fin_close_log l left join staff s on s.id = l.staff_id
                                   where l.store_id = p_store and l.month = date_trunc('month', p_month)::date));
end $$;

/* 結算一個月。檢查清單沒過也能結（只提醒）；當下的數字與還沒處理的項目存進紀錄 */
create or replace function public.admin_fin_close_do_tx(p_store uuid, p_month date)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare
  v_org uuid := public.current_org_id();
  v_staff uuid := (select staff_id from public.current_staff() limit 1);
  v_cur date := date_trunc('month', (now() at time zone 'Asia/Taipei')::date)::date;
  v_m date := date_trunc('month', p_month)::date;
  v_st fin_close_state%rowtype;
  v_pnl jsonb; v_d jsonb; v_row jsonb;
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長可以結算');
  end if;
  if not exists (select 1 from stores where id = p_store and org_id = v_org and deleted_at is null) then
    return jsonb_build_object('ok', false, 'reason', 'bad_store', 'message', '找不到這間門市');
  end if;
  if v_m is null or v_m >= v_cur then
    return jsonb_build_object('ok', false, 'reason', 'not_over', 'message', '這個月還沒過完，下個月才能結算');
  end if;
  select * into v_st from fin_close_state where store_id = p_store for update;
  if v_st.store_id is not null and v_m <> (v_st.closed_month + interval '1 month')::date then
    return jsonb_build_object('ok', false, 'reason', 'out_of_order',
      'message', '要一個月接一個月結，下一個要結的是 ' || public._fin_month_label((v_st.closed_month + interval '1 month')::date));
  end if;
  v_pnl := public._fin_pnl_core(v_org, p_store);
  v_d := public._fin_close_detail(v_org, p_store, v_m, v_pnl);
  select x into v_row from jsonb_array_elements(v_pnl) x where (x->>'month')::date = v_m;
  if v_st.store_id is null then
    insert into fin_close_state (store_id, org_id, closed_month, first_month) values (p_store, v_org, v_m, v_m);
  else
    update fin_close_state set closed_month = v_m, updated_at = now() where store_id = p_store;
  end if;
  insert into fin_close_log (org_id, store_id, month, action, snapshot, staff_id)
  values (v_org, p_store, v_m, 'close',
          jsonb_build_object('rev', v_row->'rev_total', 'exp', v_row->'exp_total', 'src', v_row->>'src',
                             'first', v_st.store_id is null,
                             'open_items', (select coalesce(jsonb_agg(c->>'label'), '[]'::jsonb)
                                              from jsonb_array_elements(v_d->'checks') c where (c->>'bad')::boolean)),
          v_staff);
  return jsonb_build_object('ok', true, 'closed_month', v_m);
end $$;

/* 重新打開最近一個已結算的月份（只有執行長、原因必填） */
create or replace function public.admin_fin_reopen_tx(p_store uuid, p_month date, p_reason text)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare
  v_org uuid := public.current_org_id();
  v_staff uuid := (select staff_id from public.current_staff() limit 1);
  v_m date := date_trunc('month', p_month)::date;
  v_why text := btrim(coalesce(p_reason, ''));
  v_st fin_close_state%rowtype;
begin
  if not public.can('finance.reopen') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有執行長可以重新打開已結算的月份');
  end if;
  if v_why = '' then
    return jsonb_build_object('ok', false, 'reason', 'reason_required', 'message', '請寫為什麼要重新打開');
  end if;
  if char_length(v_why) > 200 then
    return jsonb_build_object('ok', false, 'reason', 'too_long', 'message', '原因最多 200 個字');
  end if;
  select * into v_st from fin_close_state where store_id = p_store and org_id = v_org for update;
  if v_st.store_id is null then
    return jsonb_build_object('ok', false, 'reason', 'not_closed', 'message', '這間店還沒有結算過');
  end if;
  if v_m is distinct from v_st.closed_month then
    return jsonb_build_object('ok', false, 'reason', 'not_last',
      'message', '只能重新打開最近一個已結算的月份（' || public._fin_month_label(v_st.closed_month) || '）');
  end if;
  if v_m = v_st.first_month then
    delete from fin_close_state where store_id = p_store;   -- 第一次結算鎖的那一段整個打開
  else
    update fin_close_state set closed_month = (v_m - interval '1 month')::date, updated_at = now() where store_id = p_store;
  end if;
  insert into fin_close_log (org_id, store_id, month, action, reason, staff_id)
  values (v_org, p_store, v_m, 'reopen', v_why, v_staff);
  return jsonb_build_object('ok', true, 'closed_month', case when v_m = v_st.first_month then null else (v_m - interval '1 month')::date end);
end $$;

/* 給會計師：一段期間的支出明細、營收、進貨單、憑證檔清單（前端組成 Excel 與 zip） */
create or replace function public._fin_export_core(p_org uuid, p_store uuid, p_from date, p_to date)
returns jsonb language sql stable security definer set search_path to 'public' as $$
  with b as (select date_trunc('month', p_from)::date as f, (date_trunc('month', p_to) + interval '1 month')::date as t)
  select jsonb_build_object(
    'store', (select jsonb_build_object('name', s.name, 'code', s.code) from stores s where s.id = p_store),
    'from', b.f, 'to', (b.t - interval '1 day')::date,
    'closed', coalesce((select st.closed_month >= (b.t - interval '1 month')::date from fin_close_state st where st.store_id = p_store), false),
    'months', (select coalesce(jsonb_agg(x order by x->>'month'), '[]'::jsonb)
                 from jsonb_array_elements(public._fin_pnl_core(p_org, p_store)) x
                where (x->>'month')::date >= b.f and (x->>'month')::date < b.t),
    'revenue_types', (select coalesce(jsonb_agg(jsonb_build_object('code', c.code, 'label', c.label) order by c.sort), '[]'::jsonb)
                        from fin_categories c where c.kind = 'revenue'),
    'groups', (select coalesce(jsonb_agg(jsonb_build_object('code', c.code, 'label', c.label) order by c.sort), '[]'::jsonb)
                 from fin_categories c where c.kind = 'expense' and c.is_group),
    'entries', (select coalesce(jsonb_agg(jsonb_build_object(
                   'date', e.entry_date, 'kind', e.kind, 'group', g.label, 'label', c.label, 'account', c.account,
                   'amount', e.amount, 'note', e.note, 'voucher', e.voucher, 'voucher_note', e.voucher_note, 'source', e.source,
                   'supplier', sp.name, 'tax_id', sp.tax_id, 'doc_no', r.doc_no, 'invoice_no', r.invoice_no, 'asset', a.code)
                 order by e.entry_date, e.kind, c.sort, e.created_at), '[]'::jsonb)
                  from fin_entries e
                  join fin_categories c on c.code = e.category_code
                  left join fin_categories g on g.code = c.parent_code
                  left join inv_receipts r on r.id = e.receipt_id
                  left join inv_suppliers sp on sp.id = r.supplier_id
                  left join fin_assets a on a.id = e.asset_id
                 where e.store_id = p_store and e.deleted_at is null and e.entry_date >= b.f and e.entry_date < b.t),
    'receipts', (select coalesce(jsonb_agg(jsonb_build_object(
                   'doc_no', r.doc_no, 'date', r.received_on, 'supplier', sp.name, 'tax_id', sp.tax_id, 'invoice_no', r.invoice_no,
                   'total', r.total, 'tax', r.tax, 'tax_mode', r.tax_mode, 'pay_later', r.pay_later, 'history', r.is_history)
                 order by r.received_on, r.doc_no), '[]'::jsonb)
                   from inv_receipts r left join inv_suppliers sp on sp.id = r.supplier_id
                  where r.store_id = p_store and r.status = 'posted' and r.received_on >= b.f and r.received_on < b.t),
    'files', (select coalesce(jsonb_agg(z.j order by z.d, z.n), '[]'::jsonb) from (
                select distinct on (f.path) f.path, min(e.entry_date) over (partition by f.path) as d, f.name as n,
                       jsonb_build_object('path', f.path, 'name', f.name, 'date', min(e.entry_date) over (partition by f.path),
                                          'folder', '財產憑證', 'label', a.code || ' ' || a.name) as j
                  from fin_asset_files f join fin_entries e on e.id = f.entry_id join fin_assets a on a.id = f.asset_id
                 where e.store_id = p_store and e.deleted_at is null and f.deleted_at is null
                   and e.entry_date >= b.f and e.entry_date < b.t
                union all
                select c.file_path, c.charge_on, c.file_name,
                       jsonb_build_object('path', c.file_path, 'name', coalesce(c.file_name, '帳單'), 'date', c.charge_on,
                                          'folder', '訂閱帳單', 'label', s.name)
                  from sub_charges c join subscriptions s on s.id = c.sub_id join fin_entries e on e.id = c.entry_id
                 where e.store_id = p_store and e.deleted_at is null and c.deleted_at is null and c.file_path is not null
                   and e.entry_date >= b.f and e.entry_date < b.t) z)
  ) from b
$$;

create or replace function public.admin_fin_export_tx(p_store uuid, p_from date, p_to date)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare v_org uuid := public.current_org_id();
begin
  if not public.can('finance.read') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長可以匯出');
  end if;
  if not exists (select 1 from stores where id = p_store and org_id = v_org and deleted_at is null) then
    return jsonb_build_object('ok', false, 'reason', 'bad_store', 'message', '找不到這間門市');
  end if;
  if p_from is null or p_to is null or p_to < p_from or p_to > p_from + 400 then
    return jsonb_build_object('ok', false, 'reason', 'bad_range', 'message', '匯出期間最多一年');
  end if;
  return jsonb_build_object('ok', true) || public._fin_export_core(v_org, p_store, p_from, p_to);
end $$;

-- 授權：新建的預設全關（硬規則 2.7），給後台的四支＋匯出開給登入的人（函式自己問 can()）
revoke execute on function public._fin_month_label(date) from public, anon, authenticated;
revoke execute on function public._fin_closed_through(uuid) from public, anon, authenticated;
revoke execute on function public._fin_close_guard(uuid, date, text) from public, anon, authenticated;
revoke execute on function public._fin_close_asset_guard(uuid) from public, anon, authenticated;
revoke execute on function public._fin_close_detail(uuid, uuid, date, jsonb) from public, anon, authenticated;
revoke execute on function public._fin_export_core(uuid, uuid, date, date) from public, anon, authenticated;
grant execute on function public.admin_fin_close_tx(uuid) to authenticated;
grant execute on function public.admin_fin_close_month_tx(uuid, date) to authenticated;
grant execute on function public.admin_fin_close_do_tx(uuid, date) to authenticated;
grant execute on function public.admin_fin_reopen_tx(uuid, date, text) to authenticated;
grant execute on function public.admin_fin_export_tx(uuid, date, date) to authenticated;
-- 唯讀 MCP 盤點用（同 _health_checks 的做法）
grant execute on function public._fin_close_detail(uuid, uuid, date, jsonb) to supabase_read_only_user;

-- ── 驗證（只讀回、不 raise）────────────────────────────────
do $$
declare
  v_msg text := '';
  v_org uuid; v_store uuid; v_d jsonb; v_x jsonb; v_ok boolean;
begin
  select id into v_store from stores where id = '22222222-2222-2222-2222-222222222222';
  select org_id into v_org from stores where id = v_store;

  -- ① 兩張表在、RLS 開、0 條 policy
  select count(*) = 2 into v_ok from pg_class c where c.relnamespace = 'public'::regnamespace
     and c.relname in ('fin_close_state', 'fin_close_log') and c.relrowsecurity
     and not exists (select 1 from pg_policy p where p.polrelid = c.oid);
  v_msg := v_msg || case when v_ok then '✅' else '🔴' end || ' ① 兩張表在、RLS 開、沒有 policy' || E'\n';

  -- ② 三個觸發器都掛上
  select count(*) = 3 into v_ok from pg_trigger t where not t.tgisinternal
     and t.tgname in ('trg_fin_entries_close_guard', 'trg_inv_moves_close_guard', 'trg_fin_assets_close_guard');
  v_msg := v_msg || case when v_ok then '✅' else '🔴' end || ' ② 三個擋寫入的觸發器掛上了' || E'\n';

  -- ③ 兩支自動寫入的有跳過已結算月份
  v_ok := pg_get_functiondef('public._fin_carry(uuid,date)'::regprocedure) ~ 'from fin_close_state'
      and pg_get_functiondef('public._sub_post(date)'::regprocedure) ~ '_fin_closed_through\(v_store\)';
  v_msg := v_msg || case when v_ok then '✅' else '🔴' end || ' ③ 固定費用帶入、訂閱自動記帳會跳過已結算月份' || E'\n';

  -- ④ can() 多了 finance.reopen、只給 owner（逐行看那一行）
  v_ok := pg_get_functiondef('public.can(text)'::regprocedure) ~ 'finance\.reopen''\s*\n\s*then exists \(select 1 from public\.current_staff\(\) cs where cs\.role = ''owner''\)';
  v_msg := v_msg || case when v_ok then '✅' else '🔴' end || ' ④ 重新打開只有執行長' || E'\n';

  -- ⑤ 後台五支：authenticated 有、anon 沒有（明確與 PUBLIC 都看）
  select count(*) = 5 into v_ok from pg_proc p
   where p.pronamespace = 'public'::regnamespace
     and p.proname in ('admin_fin_close_tx', 'admin_fin_close_month_tx', 'admin_fin_close_do_tx', 'admin_fin_reopen_tx', 'admin_fin_export_tx')
     and has_function_privilege('authenticated', p.oid, 'execute')
     and not exists (select 1 from aclexplode(p.proacl) a where a.grantee in (0, 'anon'::regrole::oid) and a.privilege_type = 'EXECUTE');
  v_msg := v_msg || case when v_ok then '✅' else '🔴' end || ' ⑤ 後台五支只給登入的人' || E'\n';

  -- ⑥ 內部函式前端叫不到
  select count(*) = 0 into v_ok from pg_proc p
   where p.pronamespace = 'public'::regnamespace
     and p.proname in ('_fin_close_detail', '_fin_export_core', '_fin_close_guard', '_fin_closed_through', '_fin_close_asset_guard')
     and (has_function_privilege('anon', p.oid, 'execute') or has_function_privilege('authenticated', p.oid, 'execute'));
  v_msg := v_msg || case when v_ok then '✅' else '🔴' end || ' ⑥ 內部函式前端叫不到' || E'\n';

  -- ⑦ 真的跑一次：自由店 2026 年 11 月的內容（硬規則 7）
  if v_store is null then
    v_msg := v_msg || '⚪ ⑦ 找不到自由店，跑不了' || E'\n';
  else
    v_d := public._fin_close_detail(v_org, v_store, date '2026-11-01', public._fin_pnl_core(v_org, v_store));
    v_msg := v_msg || case when jsonb_array_length(v_d->'checks') >= 3 and v_d->'points' ? 'wallets_now' and v_d->'nums' ? 'exp'
                           then '✅' else '🔴' end
          || coalesce(format(' ⑦ 自由店 11 月：%s 項檢查（%s 項要看）、費用 %s、差很多的費用 %s 項',
               jsonb_array_length(v_d->'checks'),
               (select count(*) from jsonb_array_elements(v_d->'checks') c where (c->>'bad')::boolean),
               v_d->'nums'->>'exp', jsonb_array_length(v_d->'big')), ' ⑦ 🔴 回傳是空的') || E'\n';
    -- ⑧ 匯出也真的跑一次
    v_x := public._fin_export_core(v_org, v_store, date '2026-11-01', date '2026-11-30');
    v_msg := v_msg || case when jsonb_array_length(v_x->'entries') > 0 and jsonb_array_length(v_x->'months') = 1 then '✅' else '🔴' end
          || coalesce(format(' ⑧ 匯出 11 月：%s 筆支出、%s 張進貨單、%s 個憑證檔',
               jsonb_array_length(v_x->'entries'), jsonb_array_length(v_x->'receipts'), jsonb_array_length(v_x->'files')), ' ⑧ 🔴 回傳是空的') || E'\n';
  end if;

  -- ⑨ 還沒有任何一間店結算（這一份只建機制，不替使用者結）
  select not exists (select 1 from fin_close_state) into v_ok;
  v_msg := v_msg || case when v_ok then '✅' else '🔴' end || ' ⑨ 還沒有任何一間店被結算' || E'\n';

  perform set_config('migi.v', v_msg, true);
end $$;
select coalesce(nullif(current_setting('migi.v', true), ''), '🔴 沒有訊息') as "驗證";

-- ── 刻意不做（記下來，免得以為漏了）────────────────────────
-- · POS 訂單不鎖（使用者 ④）：上線日（orgs.live_from）還沒設，POS 訂單目前不算營收；
--   上線之後作廢一張已結算月份的訂單會改到那個月的營收 —— 要「算在今天」得有沖銷紀錄，上線前再做
-- · 錢包點數不鎖：它是全公司的、而且是客人的錢，月結頁只拿來對帳
-- · 報稅鎖、工作指派與簽核、數鈔票：不做（數鈔票留給 POS 交班日結與「現金與銀行」）
