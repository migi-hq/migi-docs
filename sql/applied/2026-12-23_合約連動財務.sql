-- ============================================================
-- 2026-12-23 合約連動財務：店租、加盟月費從合約自動記進費用明細，押金連到開店投資
-- 使用者：「店面押金跟每月房租，是不是建立在合約，然後可以連動到財務」→「照建議」
--   房東有些是個人、有些是公司；39,822 是幫房東代扣稅（實拿 35,000）；
--   加盟月費從 2024/11/01 開始，每月月底繳（歷史紀錄的日期也改成月底），一直到結束營業；租約起訖日看合約再填
--
-- 做什麼
--   ① 合約多：付款對象、每月自動記帳、每月幾號、記在哪個細項、押金是哪一筆、押金拿回來沒、要不要代扣、沒有到期日
--   ② 每天凌晨 00:25 排程：到了那一天就記一筆（那個月已經有同一筆就只掛上，不重複記；到期之後不記）
--   ③ 自動記的那幾筆在費用明細鎖住，要改到合約改；「這個月沒付」從合約拿掉
--   ④ 現金與銀行：店租、代扣所得稅（次月 10 日）、補充保費（次月底）分開列；首頁提醒押金還沒拿回的
--   ⑤ 資料：建「自由店店面租約」「MAYU 加盟約」，過去 32 筆店租、25 筆加盟月費掛上合約，加盟月費日期改成月底；
--      12 月那筆加盟月費（12/13 系統帶的）拿掉，12/31 由合約自己記；付款對象先叫「自由店房東」（到付款對象頁改名字就好）
-- 🔴 金額不動，只有 12 月那筆加盟月費 14,000 先拿掉（12/31 會記回來）。整份在一個交易裡，數字對不上就整份不做
-- ============================================================

-- ── ① 欄位 ──
alter table public.contracts add column if not exists supplier_id uuid references public.inv_suppliers(id);
alter table public.contracts add column if not exists auto boolean not null default false;
alter table public.contracts add column if not exists auto_from date;
alter table public.contracts add column if not exists pay_day smallint check (pay_day between 1 and 31);
alter table public.contracts add column if not exists category_code text references public.fin_categories(code);
alter table public.contracts add column if not exists deposit_entry_id uuid references public.fin_entries(id);
alter table public.contracts add column if not exists deposit_back boolean not null default false;
alter table public.contracts add column if not exists withhold boolean not null default false;
alter table public.contracts add column if not exists open_end boolean not null default false;
alter table public.fin_entries add column if not exists contract_id uuid references public.contracts(id);
alter table public.fin_entries add column if not exists contract_month date;
comment on column public.contracts.auto_from is '從哪一天起自動記帳（打開自動記帳那天），更早的不補記';
comment on column public.contracts.withhold is '房東是個人：付租金要先代扣所得稅與補充保費，amount 是租金總額（含代扣）';
comment on column public.contracts.open_end is '沒有到期日，做到結束營業或解約為止（不算漏填）';
comment on column public.fin_entries.contract_id is '照哪一份合約付的（自動記的 source = contract；以前手動記的也掛上來）';
comment on column public.fin_entries.contract_month is '付的是合約的哪個月（那個月 1 號）；已結算的月份會記在下一個月，所以不能看 entry_date';
create unique index if not exists uq_fin_entries_contract_month on public.fin_entries (contract_id, contract_month) where source = 'contract';
create index if not exists ix_fin_entries_contract on public.fin_entries (contract_id) where contract_id is not null;
create unique index if not exists uq_contracts_deposit on public.contracts (deposit_entry_id) where deposit_entry_id is not null and deleted_at is null;
alter table public.fin_entries drop constraint if exists fin_entries_source_check;
alter table public.fin_entries add constraint fin_entries_source_check
  check (source = any (array['manual', 'carried', 'import', 'receipt', 'return', 'transfer', 'sub', 'contract']));

-- ── ② 算法與排程 ──
-- 房東是個人的代扣：所得稅 10%（超過 2,000 元才扣，次月 10 日前繳）、二代健保補充保費 2.11%（一次 20,000 元以上才扣，次月底前繳）
-- 🔴 前端 migi-admin/src/lib/contractPay.js 是同一套，改稅率兩邊一起改
create or replace function public._rent_split(p_amount bigint)
returns table (tax bigint, nhi bigint, net bigint)
language sql immutable set search_path to 'public'
as $f$
  select x.t, x.n, p_amount - x.t - x.n
    from (select case when p_amount / 10 > 2000 then p_amount / 10 else 0 end as t,
                 case when p_amount >= 20000 then round(p_amount * 0.0211)::bigint else 0 end as n) x
$f$;

-- 費用明細上的名稱（同前端 payName）
create or replace function public._contract_pay_name(p_kind text, p_name text, p_month date)
returns text language sql immutable set search_path to 'public'
as $f$
  select extract(year from p_month)::int || '年' || extract(month from p_month)::int || '月' ||
         case when p_kind = 'lease' and p_name ~ '店面|店租' then '店租' when p_kind = 'franchise' then '加盟月費' else p_name end
$f$;

create or replace function public._contract_post(p_today date default null)
returns integer language plpgsql security definer set search_path to 'public'
as $f$
declare
  v_today date := coalesce(p_today, (now() at time zone 'Asia/Taipei')::date);
  c contracts%rowtype;
  v_m date; v_d date; v_day date; v_end date; v_store uuid; v_name text; v_e uuid; v_n int := 0; v_memo text;
begin
  for c in select * from contracts
            where auto and is_active and deleted_at is null and per = 'month' and amount > 0
              and pay_day is not null and category_code is not null and auto_from <= v_today
            order by created_at for update loop
    v_store := coalesce(c.store_id, public._hq_store(c.org_id));
    continue when v_store is null;
    v_m := date_trunc('month', c.auto_from)::date;
    while v_m <= v_today loop
      v_d := public._month_day(v_m, c.pay_day);
      if v_d >= c.auto_from and v_d <= v_today
         and (c.start_on is null or v_d >= c.start_on) and (c.end_on is null or v_d <= c.end_on)
         -- 記過的、按過「這個月沒付」的（留著刪除記號）都不再記
         and not exists (select 1 from fin_entries e where e.contract_id = c.id and e.contract_month = v_m) then
        v_name := public._contract_pay_name(c.kind, c.name, v_m);
        -- 那個月已經有人手動記了同一筆 ⇒ 掛上合約就好，不重複記
        select e.id into v_e from fin_entries e
         where e.store_id = v_store and e.kind = 'expense' and e.deleted_at is null and e.contract_id is null
           and e.category_code = c.category_code and public._fin_note_key(e.note) = public._fin_note_key(v_name)
           and e.entry_date >= v_m and e.entry_date < (v_m + interval '1 month')::date
         order by e.entry_date limit 1;
        if v_e is not null then
          update fin_entries set contract_id = c.id, contract_month = v_m, is_fixed = false, updated_at = now() where id = v_e;
        else
          -- 月結：付款日落在已結算的月份 ⇒ 記在下一個還沒結算的月份 1 號（同訂閱）
          v_end := public._fin_closed_through(v_store);
          v_day := case when v_end is not null and v_d <= v_end then v_end + 1 else v_d end;
          select case when c.withhold and s.tax + s.nhi > 0 then
                   '房東實拿 ' || to_char(s.net, 'FM999,999,999')
                   || case when s.tax > 0 then '、代扣所得稅 ' || to_char(s.tax, 'FM999,999,999') else '' end
                   || case when s.nhi > 0 then '、補充保費 ' || to_char(s.nhi, 'FM999,999,999') else '' end end
            into v_memo from public._rent_split(c.amount) s;
          insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note, memo, source, supplier_id, contract_id, contract_month)
          values (c.org_id, v_store, v_day, 'expense', c.category_code, c.amount, v_name, v_memo, 'contract', c.supplier_id, c.id, v_m);
          v_n := v_n + 1;
        end if;
      end if;
      v_m := (v_m + interval '1 month')::date;
    end loop;
  end loop;
  return v_n;
end $f$;

-- 「這個月沒付」：拿掉自動記的那一筆，留著刪除記號 ⇒ 那個月不會再記
create or replace function public.admin_contract_pay_delete_tx(p_entry uuid)
returns jsonb language plpgsql security definer set search_path to 'public'
as $f$
declare
  v_org uuid := public.current_org_id();
  v_staff uuid := (select staff_id from public.current_staff());
begin
  if not coalesce(public.can('finance.write'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長可以改合約的付款');
  end if;
  update fin_entries set deleted_at = now(), updated_by_staff_id = v_staff, updated_at = now()
   where id = p_entry and org_id = v_org and source = 'contract' and deleted_at is null;
  if not found then return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這一筆，請重新整理'); end if;
  return jsonb_build_object('ok', true);
end $f$;

-- ── 合約：讀、存 ──
create or replace function public.admin_contracts_tx()
returns jsonb language plpgsql stable security definer set search_path to 'public'
as $f$
declare
  v_org   uuid := public.current_org_id();
  v_today date := (now() at time zone 'Asia/Taipei')::date;
begin
  if not coalesce(public.can('finance.read'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長可以看合約');
  end if;
  return jsonb_build_object('ok', true, 'org', v_org, 'today', v_today,
    'stores', (select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name) order by s.code), '[]'::jsonb)
                 from stores s where s.org_id = v_org and s.deleted_at is null and not coalesce(s.is_virtual, false)),
    'staff', (select coalesce(jsonb_agg(jsonb_build_object('id', t.id, 'name', t.name, 'role', t.role) order by t.name), '[]'::jsonb)
                from staff t where t.org_id = v_org and t.deleted_at is null and t.member_id is not null),
    -- 房東、加盟總部、電信排前面，其他照名稱
    'suppliers', (select coalesce(jsonb_agg(jsonb_build_object('name', s.name)
                             order by (s.payee_kind in ('landlord', 'franchise', 'telecom', 'utility')) desc, s.name), '[]'::jsonb)
                    from inv_suppliers s where s.org_id = v_org and s.is_active),
    'cats', (select coalesce(jsonb_agg(jsonb_build_object('code', k.code, 'label', k.label) order by g.sort, k.sort), '[]'::jsonb)
               from fin_categories k join fin_categories g on g.code = k.parent_code
              where k.kind = 'expense' and not k.is_group and k.is_active),
    'deposits', (select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'store_id', e.store_id, 'note', e.note, 'amount', e.amount, 'date', e.entry_date,
                                   'contract_id', (select c.id from contracts c where c.deposit_entry_id = e.id and c.deleted_at is null)) order by e.entry_date), '[]'::jsonb)
                   from fin_entries e join fin_categories k on k.code = e.category_code
                  where e.org_id = v_org and e.kind = 'capex' and e.deleted_at is null and k.parent_code = 'cg_deposit'),
    'items', (select coalesce(jsonb_agg(jsonb_build_object(
                'id', c.id, 'kind', c.kind, 'name', c.name, 'party', coalesce(sp.name, c.party), 'store_id', c.store_id,
                'start_on', c.start_on, 'end_on', c.end_on, 'open_end', c.open_end, 'notice_days', c.notice_days,
                'amount', c.amount, 'per', c.per, 'withhold', c.withhold,
                'auto', c.auto, 'pay_day', c.pay_day, 'category', c.category_code,
                'deposit', coalesce(de.amount, c.deposit), 'deposit_entry', de.id, 'deposit_back', c.deposit_back,
                'owner_id', c.owner_staff_id, 'note', c.note, 'active', c.is_active,
                'due_on', c.due_on, 'left', c.due_on - v_today, 'end_left', c.end_on - v_today,
                'pays', (select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'date', e.entry_date, 'note', e.note, 'amount', e.amount, 'auto', e.source = 'contract')
                                                   order by e.contract_month desc, e.entry_date desc), '[]'::jsonb)
                           from fin_entries e where e.contract_id = c.id and e.deleted_at is null),
                'files', (select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'path', x.path, 'name', x.name) order by x.created_at), '[]'::jsonb)
                            from contract_files x where x.contract_id = c.id and x.deleted_at is null),
                'terms', (select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'start_on', x.start_on, 'end_on', x.end_on, 'amount', x.amount, 'per', x.per) order by x.end_on desc), '[]'::jsonb)
                            from contract_terms x where x.contract_id = c.id)
              ) order by c.due_on nulls last, c.name), '[]'::jsonb)
                from contracts c
                left join inv_suppliers sp on sp.id = c.supplier_id
                left join fin_entries de on de.id = c.deposit_entry_id and de.deleted_at is null
               where c.org_id = v_org and c.deleted_at is null));
end $f$;

create or replace function public.admin_contract_save_tx(p_id uuid, p_data jsonb)
returns jsonb language plpgsql security definer set search_path to 'public'
as $f$
declare
  v_org     uuid := public.current_org_id();
  v_staff   uuid := (select staff_id from public.current_staff());
  v_today   date := (now() at time zone 'Asia/Taipei')::date;
  v_name    text := btrim(coalesce(p_data->>'name', ''));
  v_kind    text := p_data->>'kind';
  v_per     text := coalesce(nullif(p_data->>'per', ''), 'month');
  v_party   text := left(nullif(btrim(p_data->>'party'), ''), 60);
  v_store   uuid := nullif(p_data->>'store_id', '')::uuid;
  v_owner   uuid := nullif(p_data->>'owner_id', '')::uuid;
  v_start   date := nullif(p_data->>'start_on', '')::date;
  v_end     date := nullif(p_data->>'end_on', '')::date;
  v_notice  int  := nullif(p_data->>'notice_days', '')::int;
  v_amount  bigint := round(nullif(p_data->>'amount', '')::numeric)::bigint;
  v_deposit bigint := round(nullif(p_data->>'deposit', '')::numeric)::bigint;
  v_active  boolean := coalesce((p_data->>'active')::boolean, true);
  v_link    boolean := p_data ? 'auto';       -- 還沒更新的舊畫面不送這幾格 ⇒ 原本的設定不動
  v_auto    boolean := coalesce((p_data->>'auto')::boolean, false) and coalesce(nullif(p_data->>'per', ''), 'month') = 'month';
  v_day     int  := nullif(p_data->>'pay_day', '')::int;
  v_cat     text := nullif(p_data->>'category', '');
  v_dep     uuid := nullif(p_data->>'deposit_entry', '')::uuid;
  v_back    boolean := coalesce((p_data->>'deposit_back')::boolean, false);
  v_hold    boolean := coalesce((p_data->>'withhold')::boolean, false);
  v_open    boolean := coalesce((p_data->>'open_end')::boolean, false);
  v_sup     uuid;
  v_id      uuid;
  o         contracts%rowtype;
begin
  if not coalesce(public.can('finance.write'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長可以改合約');
  end if;
  if p_id is not null then
    select * into o from contracts where id = p_id and org_id = v_org and deleted_at is null for update;
    if not found then return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這份合約，請重新整理'); end if;
  end if;
  if v_name = '' then return jsonb_build_object('ok', false, 'reason', 'no_name', 'message', '名稱要填'); end if;
  if v_kind is null or v_kind not in ('lease', 'insurance', 'franchise', 'permit', 'telecom', 'other') then
    return jsonb_build_object('ok', false, 'reason', 'bad_kind', 'message', '請選種類'); end if;
  if v_per not in ('month', 'year', 'once') then return jsonb_build_object('ok', false, 'reason', 'bad_per', 'message', '請選多久付一次'); end if;
  if v_open then v_end := null; v_notice := null; end if;
  if v_end < v_start then return jsonb_build_object('ok', false, 'reason', 'bad_dates', 'message', '到期日要在開始日之後'); end if;
  if v_notice not between 0 and 365 then return jsonb_build_object('ok', false, 'reason', 'bad_notice', 'message', '提前通知的天數要在 0 到 365 之間'); end if;
  if v_notice is not null and v_end is null then return jsonb_build_object('ok', false, 'reason', 'no_end', 'message', '要先填到期日，才算得出哪天要通知'); end if;
  if v_amount <= 0 or v_deposit <= 0 then return jsonb_build_object('ok', false, 'reason', 'bad_amount', 'message', '金額要大於 0，沒有就留空'); end if;
  if v_kind <> 'lease' then v_deposit := null; v_dep := null; v_hold := false; end if;   -- 押金、代扣只有租約有
  if v_store is not null and not exists (select 1 from stores where id = v_store and org_id = v_org and deleted_at is null and not coalesce(is_virtual, false)) then
    return jsonb_build_object('ok', false, 'reason', 'bad_store', 'message', '找不到這間門市'); end if;
  if v_owner is not null and not exists (select 1 from staff where id = v_owner and org_id = v_org) then
    return jsonb_build_object('ok', false, 'reason', 'bad_owner', 'message', '找不到這位管理者'); end if;

  if v_link then
    -- 對象從付款對象名單選；證照的主管機關不是付款對象，照舊自己打
    if v_kind <> 'permit' and v_party is not null then
      v_sup := public._fin_supplier_id(v_org, v_party);
      if v_sup is null then
        return jsonb_build_object('ok', false, 'reason', 'no_supplier', 'message', '付款對象名單上沒有「' || v_party || '」，請先到「付款對象」新增'); end if;
    end if;
    if v_auto then
      if v_sup is null then return jsonb_build_object('ok', false, 'reason', 'no_party', 'message', '要自動記帳，請先選對象'); end if;
      if v_amount is null then return jsonb_build_object('ok', false, 'reason', 'no_amount', 'message', '要自動記帳，請先填金額'); end if;
      if v_day is null or v_day not between 1 and 31 then return jsonb_build_object('ok', false, 'reason', 'bad_day', 'message', '請選每月幾號'); end if;
      if not exists (select 1 from fin_categories where code = v_cat and kind = 'expense' and not is_group and is_active) then
        return jsonb_build_object('ok', false, 'reason', 'bad_category', 'message', '請選記在哪一個細項'); end if;
    end if;
    if v_dep is not null then
      if not exists (select 1 from fin_entries e join fin_categories k on k.code = e.category_code
                      where e.id = v_dep and e.org_id = v_org and e.kind = 'capex' and e.deleted_at is null and k.parent_code = 'cg_deposit'
                        and e.store_id = coalesce(v_store, public._hq_store(v_org))) then
        return jsonb_build_object('ok', false, 'reason', 'bad_deposit', 'message', '找不到這筆押金，請重新整理'); end if;
      if exists (select 1 from contracts where deposit_entry_id = v_dep and deleted_at is null and id is distinct from p_id) then
        return jsonb_build_object('ok', false, 'reason', 'deposit_used', 'message', '這筆押金已經連到另一份合約了'); end if;
      select amount into v_deposit from fin_entries where id = v_dep;
    else
      v_deposit := null;
    end if;
  end if;

  if p_id is null then
    insert into contracts (org_id, store_id, kind, name, party, start_on, end_on, notice_days, amount, per, deposit, owner_staff_id, note, is_active, created_by_staff_id, updated_by_staff_id)
    values (v_org, v_store, v_kind, left(v_name, 60), v_party, v_start, v_end, v_notice, v_amount, v_per, v_deposit, v_owner,
            left(nullif(btrim(p_data->>'note'), ''), 200), v_active, v_staff, v_staff)
    returning id into v_id;
  else
    update contracts set store_id = v_store, kind = v_kind, name = left(v_name, 60), party = v_party,
           start_on = v_start, end_on = v_end, notice_days = v_notice, amount = v_amount, per = v_per, deposit = v_deposit, owner_staff_id = v_owner,
           note = left(nullif(btrim(p_data->>'note'), ''), 200), is_active = v_active, updated_by_staff_id = v_staff, updated_at = now()
     where id = p_id
    returning id into v_id;
  end if;
  if v_link then
    update contracts set supplier_id = v_sup, auto = v_auto,
           pay_day = case when v_auto then v_day end, category_code = case when v_auto then v_cat end,
           -- 剛打開自動記帳、或結束之後又恢復 ⇒ 從今天起記，之前的不補
           auto_from = case when not v_auto then null when o.auto and o.is_active then o.auto_from else v_today end,
           deposit_entry_id = v_dep, deposit_back = v_back and not v_active and v_dep is not null,
           withhold = v_hold, open_end = v_open
     where id = v_id;
  end if;
  return jsonb_build_object('ok', true, 'id', v_id);
end $f$;

-- 權限：前端只叫得到三支（讀、存、這個月沒付），算法與排程前端叫不到
revoke execute on function public._rent_split(bigint) from public, anon, authenticated;
revoke execute on function public._contract_pay_name(text, text, date) from public, anon, authenticated;
revoke execute on function public._contract_post(date) from public, anon, authenticated;
revoke execute on function public.admin_contract_pay_delete_tx(uuid) from public, anon;
grant execute on function public.admin_contract_pay_delete_tx(uuid) to authenticated;
grant execute on function public.admin_contracts_tx() to authenticated;
grant execute on function public.admin_contract_save_tx(uuid, jsonb) to authenticated;

-- ── ③④ 接到既有的函式（只換那幾行；對不到就整份中止）──
do $$
declare
  r record; v_def text; v_new text; v_cnt int;
begin
  for r in select * from (values
    -- 費用明細：自動記的標「合約」、鎖住；算每月固定
    ('admin_fin_range_tx', $a$'doc', case when e.source = 'sub' then$a$,
     $b$'doc', case when e.source = 'contract' then (select jsonb_build_object('kind', 'contract', 'doc_no', c.name, 'id', c.id, 'supplier', (select s.name from inv_suppliers s where s.id = c.supplier_id)) from contracts c where c.id = e.contract_id and c.deleted_at is null)
                                                               when e.source = 'sub' then$b$),
    ('admin_fin_range_tx', $a$'series', e.is_fixed or exists ($a$, $b$'series', e.is_fixed or e.contract_id is not null or exists ($b$),
    ('admin_fin_save_entry_tx', $a$  -- 2026-12-23 供應商只能從名單選$a$,
     $b$  -- 2026-12-23 合約自動記的：到「合約與到期」改（合約刪掉之後就能改）
  if p_id is not null and exists (select 1 from fin_entries e join contracts c on c.id = e.contract_id and c.deleted_at is null
                                   where e.id = p_id and e.org_id = v_org and e.deleted_at is null and e.source = 'contract') then
    return jsonb_build_object('ok', false, 'reason', 'from_contract', 'message', '這筆是合約自動記的，請到「合約與到期」改');
  end if;
  -- 2026-12-23 供應商只能從名單選$b$),
    ('admin_fin_delete_entry_tx', $a$  -- 2026-12-09 進貨單入庫時記的：要到$a$,
     $b$  if exists (select 1 from fin_entries e join contracts c on c.id = e.contract_id and c.deleted_at is null
              where e.id = p_id and e.org_id = v_org and e.deleted_at is null and e.source = 'contract') then
    return jsonb_build_object('ok', false, 'reason', 'from_contract', 'message', '這筆是合約自動記的，那個月沒付的話，請到「合約與到期」拿掉');
  end if;
  -- 2026-12-09 進貨單入庫時記的：要到$b$),
    ('_fin_pending', $a$e.source not in ('return', 'transfer', 'sub')$a$, $b$e.source not in ('return', 'transfer', 'sub', 'contract') and e.contract_id is null$b$),
    ('_fin_recall', $a$e.source not in ('return', 'transfer', 'sub')$a$, $b$e.source not in ('return', 'transfer', 'sub', 'contract')$b$),
    -- 現金預估：合約的付款照日子列；要代扣的拆成房東實拿、代扣所得稅、補充保費三個日子
    ('_cash_events', $a$     and not exists (select 1 from sub_charges c where c.entry_id = e.id)$a$,
     $b$     and not exists (select 1 from sub_charges c where c.entry_id = e.id)
     and e.contract_id is null$b$),
    ('_cash_events', $a$  -- 訂閱：從下次扣款日一次一次往後推$a$,
     $b$  -- 合約每月自動記的（2026-12-23）
  return query
    with t as (
      select c.name as nm, c.kind as kd, gs::date as m, public._month_day(gs::date, c.pay_day) as d, sp.tax, sp.nhi,
             c.amount - case when c.withhold then sp.tax + sp.nhi else 0 end as net, c.withhold as wh,
             (select e.deleted_at is null from fin_entries e where e.contract_id = c.id and e.contract_month = gs::date order by e.deleted_at nulls first limit 1) as posted,
             c.start_on, c.end_on
        from contracts c
        cross join lateral public._rent_split(c.amount) sp
        cross join generate_series(v_m0 - interval '1 month', date_trunc('month', p_upto), interval '1 month') gs
       where c.org_id = p_org and c.auto and c.is_active and c.deleted_at is null and c.per = 'month' and c.amount > 0 and c.pay_day is not null),
    ok as (select t.*, public._contract_pay_name(t.kd, t.nm, t.m) as lb from t
            where t.posted or (t.posted is null and t.d > v_today
                               and (t.start_on is null or t.d >= t.start_on) and (t.end_on is null or t.d <= t.end_on)))
    select ok.d, ok.lb, 'fixed'::text, -ok.net, false, 0, null::uuid, null::text from ok where ok.posted is null and ok.d <= p_upto
    union all
    select x.d, x.n || '（' || ok.lb || '）', 'fixed'::text, -x.a, false, 0, null::uuid, null::text
      from ok cross join lateral (values (public._month_day((ok.m + interval '1 month')::date, 10), '代扣所得稅', ok.tax),
                                         (public._month_day((ok.m + interval '1 month')::date, 31), '補充保費', ok.nhi)) x(d, n, a)
     where ok.wh and x.a > 0 and x.d between v_today and p_upto;

  -- 訂閱：從下次扣款日一次一次往後推$b$),
    -- 首頁：已經結束、押金還沒拿回來的也要列
    ('admin_home_tx', $a$c.org_id = v_org and c.deleted_at is null and c.is_active and (c.store_id is null or c.store_id = any(v_stores))$a$,
     $b$c.org_id = v_org and c.deleted_at is null and (c.store_id is null or c.store_id = any(v_stores))$b$),
    ('admin_home_tx', $a$                       and c.due_on <= (now() at time zone 'Asia/Taipei')::date + 60),$a$,
     $b$                       and ((c.is_active and c.due_on <= (now() at time zone 'Asia/Taipei')::date + 60)
                            or (not c.is_active and c.deposit_entry_id is not null and not c.deposit_back))),$b$)
  ) as t(fn, a, b) loop
    select replace(pg_get_functiondef(p.oid), E'\r', '') into v_def from pg_proc p
     where p.pronamespace = 'public'::regnamespace and p.proname = r.fn and p.prokind = 'f';
    v_cnt := (length(v_def) - length(replace(v_def, r.a, ''))) / length(r.a);
    if v_def is null or v_cnt <> 1 then raise exception '% 對到 % 處（應該剛好 1 處），整份不做：%', r.fn, coalesce(v_cnt, 0), left(r.a, 60); end if;
    v_new := replace(v_def, r.a, r.b);
    execute v_new;
  end loop;
end $$;

-- ── ⑤ 資料 ──
do $$
declare
  v_store uuid := '22222222-2222-2222-2222-222222222222';   -- MAYU 高雄自由店
  v_org uuid; v_today date := (now() at time zone 'Asia/Taipei')::date;
  v_land uuid; v_mayu uuid; v_dep uuid; v_lease uuid; v_fee uuid; v_n int; v_sum bigint; v_sum2 bigint;
begin
  select org_id into v_org from stores where id = v_store;
  if exists (select 1 from contracts where org_id = v_org and deleted_at is null and name in ('自由店店面租約', 'MAYU 加盟約')) then
    raise exception '這兩份合約已經建過了，不重複跑'; end if;
  select coalesce(sum(amount), 0) into v_sum from fin_entries where org_id = v_org and deleted_at is null;
  select id into v_mayu from inv_suppliers where org_id = v_org and name = 'MAYU 總部';
  select id into v_dep from fin_entries where org_id = v_org and store_id = v_store and kind = 'capex' and deleted_at is null and note = '店面租賃押金' and amount = 105000;
  if v_mayu is null or v_dep is null then raise exception '找不到 MAYU 總部或店面租賃押金，整份不做'; end if;

  insert into inv_suppliers (org_id, name, payee_kind, pay_terms, note) values (v_org, '自由店房東', 'landlord', null, '個人，付租金要代扣所得稅與補充保費') returning id into v_land;

  insert into contracts (org_id, store_id, kind, name, party, supplier_id, amount, per, withhold, auto, auto_from, pay_day, category_code, deposit, deposit_entry_id)
  values (v_org, v_store, 'lease', '自由店店面租約', '自由店房東', v_land, 39822, 'month', true, true, v_today, 1, 'occ_rent', 105000, v_dep) returning id into v_lease;
  insert into contracts (org_id, store_id, kind, name, party, supplier_id, start_on, open_end, amount, per, auto, auto_from, pay_day, category_code)
  values (v_org, v_store, 'franchise', 'MAYU 加盟約', 'MAYU 總部', v_mayu, date '2024-11-01', true, 14000, 'month', true, v_today, 31, 'adm_royalty') returning id into v_fee;

  update fin_entries set contract_id = v_lease, contract_month = date_trunc('month', entry_date)::date, is_fixed = false, supplier_id = v_land,
         memo = case when amount = 39822 and memo is null then '房東實拿 35,000、代扣所得稅 3,982、補充保費 840' else memo end, updated_at = now()
   where org_id = v_org and store_id = v_store and kind = 'expense' and category_code = 'occ_rent' and deleted_at is null and note ~ '月店租$';
  get diagnostics v_n = row_count;
  if v_n <> 32 then raise exception '店租對到 % 筆（應該是 32），整份不做', v_n; end if;
  -- 12 月那筆是「每月固定」在 12/13 自動帶的，月底才付 ⇒ 拿掉（不掛合約，合約 12/31 才會記）
  update fin_entries set deleted_at = now(), is_fixed = false, updated_at = now()
   where org_id = v_org and store_id = v_store and kind = 'expense' and category_code = 'adm_royalty' and deleted_at is null
     and note = '2026年12月加盟月費' and entry_date = date '2026-12-13' and amount = 14000 and source = 'carried';
  get diagnostics v_n = row_count;
  if v_n <> 1 then raise exception '12 月的加盟月費對到 % 筆（應該是 1），整份不做', v_n; end if;
  update fin_entries set contract_id = v_fee, contract_month = date_trunc('month', entry_date)::date, is_fixed = false, updated_at = now(),
         entry_date = (date_trunc('month', entry_date) + interval '1 month - 1 day')::date
   where org_id = v_org and store_id = v_store and kind = 'expense' and category_code = 'adm_royalty' and deleted_at is null and note ~ '月加盟月費$';
  get diagnostics v_n = row_count;
  if v_n <> 25 then raise exception '加盟月費對到 % 筆（應該是 25），整份不做', v_n; end if;
  update fin_entries set supplier_id = v_land, updated_at = now() where id = v_dep and supplier_id is null;

  select coalesce(sum(amount), 0) into v_sum2 from fin_entries where org_id = v_org and deleted_at is null;
  if v_sum - 14000 <> v_sum2 then raise exception '金額不對（% → %，應該剛好少 14,000），整份不做', v_sum, v_sum2; end if;
end $$;

select cron.schedule('contract-post', '25 16 * * *', 'select public._contract_post()');   -- 台北 00:25，在訂閱（00:20）後面

-- ── 驗證 ──
with c as (select * from contracts where deleted_at is null)
select '① 兩份合約' as "檢查", case when count(*) = 2 and bool_and(auto) then '✅ ' else '🔴 ' end || string_agg(name || ' 每月' || case when pay_day = 31 then '月底 ' else ' ' || pay_day || ' 號 ' end || to_char(amount, 'FM999,999'), '、' order by name) as "結果" from c
union all
select '② 過去的付款掛上合約（店租 32、加盟月費 25）', case when count(*) filter (where k.kind = 'lease') = 32 and count(*) filter (where k.kind = 'franchise') = 25 then '✅ ' else '🔴 ' end
       || count(*) || ' 筆，' || to_char(sum(e.amount), 'FM999,999,999')
  from fin_entries e join c k on k.id = e.contract_id where e.deleted_at is null
union all
select '② 加盟月費的日期都是月底', case when bool_and(e.entry_date = (date_trunc('month', e.entry_date) + interval '1 month - 1 day')::date) then '✅ ' else '🔴 ' end
       || min(e.entry_date) || ' ～ ' || max(e.entry_date)
  from fin_entries e join c k on k.id = e.contract_id and k.kind = 'franchise' where e.deleted_at is null
union all
select '③ 原本的「每月固定」都關掉（免得 1 月記兩筆）', case when count(*) = 0 then '✅' else '🔴 還有 ' || count(*) || ' 筆' end
  from fin_entries where is_fixed and deleted_at is null and category_code in ('occ_rent', 'adm_royalty')
union all
select '④ 代扣算法：39,822 ⇒ 稅 3,982、保費 840、實拿 35,000', case when (tax, nhi, net) = (3982, 840, 35000) then '✅' else '🔴 ' || tax || '/' || nhi || '/' || net end from public._rent_split(39822)
union all
select '⑤ 押金連到合約', case when count(*) = 1 then '✅ $' || max(e.amount) else '🔴' end from c join fin_entries e on e.id = c.deposit_entry_id
union all
select '⑥ 排程', case when count(*) = 1 then '✅ 每天 00:25' else '🔴' end from cron.job where jobname = 'contract-post' and active
union all
select '⑦ 前端叫得到該叫的、叫不到不該叫的',
       case when has_function_privilege('authenticated', 'public.admin_contract_pay_delete_tx(uuid)', 'execute')
             and has_function_privilege('authenticated', 'public.admin_contracts_tx()', 'execute')
             and has_function_privilege('authenticated', 'public.admin_contract_save_tx(uuid,jsonb)', 'execute')
             and not has_function_privilege('anon', 'public.admin_contract_pay_delete_tx(uuid)', 'execute')
             and not has_function_privilege('authenticated', 'public._contract_post(date)', 'execute')
             and not has_function_privilege('authenticated', 'public._rent_split(bigint)', 'execute') then '✅' else '🔴' end
union all
select '⑧ 接好的 7 支函式', case when count(*) = 7 then '✅' else '🔴 ' || count(*) || ' 支' end
  from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f'
   and ((p.proname in ('admin_fin_range_tx', 'admin_fin_save_entry_tx', 'admin_fin_delete_entry_tx', '_fin_pending', '_fin_recall', '_cash_events') and p.prosrc like '%''contract''%' or p.proname = '_cash_events' and p.prosrc like '%_contract_pay_name%')
        or (p.proname = 'admin_home_tx' and p.prosrc like '%deposit_back%'))
union all
select '⑨ 公開函式數', count(*) || ' 支（原本 689 ＋ 這次 4 ＝ 693）' from pg_proc where pronamespace = 'public'::regnamespace;
