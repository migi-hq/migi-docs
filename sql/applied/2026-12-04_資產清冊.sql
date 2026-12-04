/* ============================================================
   2026-12-04 資產清冊（財產目錄）＋ 每月損益的折舊與攤提 ＋ 自由店開店投資搬進清冊
   使用者：「這些列品項用備註的方式很奇怪，應該要列為資產」→「同意，先整理」→「照妳建議改 5 年」→「維持，開始做系統」
   📄 預覽：docs/_資產/資產清冊_預覽.html（https://claude.ai/artifact/KCAAitR1nEXpFpdYjZDuCw）
   📄 整理結果：docs/_資產/自由店財產目錄.xlsx

   分兩層，各記各的：
   · 付款（fin_entries，kind = capex）＝「付了一筆錢」—— 開店投資那一頁登記的，不動
   · 財產（fin_assets）＝「店裡有這個東西」—— 名稱、規格、數量、科目、取得與啟用日、耐用年數、狀態
     一筆付款屬於一項財產（fin_entries.asset_id）；財產的成本 ＝ 掛在它底下的付款加總（不存欄位，不會兩邊對不上）
   兩種處理（treatment）：
   · depreciate 照年數攤：直線法，殘值 ＝ 成本 ÷（年數＋1），從啟用月起每月攤 ⇒ 每月損益「折舊與攤提」
   · expensed   費用化列管：單項未達 8 萬，付款那個月一次算進每月損益，但仍列冊管理（查核準則雜項購置）
   押金（存出保證金）不是財產，不能掛。

   每月損益（_fin_pnl_core）多一項 exp.dep ＝ 當月折舊 ＋ 當月費用化列管的付款，併進 exp_total。
   🔴 殘值與月折舊只有一份算法（_fin_dep_residual／_fin_dep_monthly），清冊與損益都叫它們。

   自由店的資料（使用者 12-04 逐項確認過）：財產 33 項（照年數攤 4、費用化列管 29，其中氣炸鍋 1 台已報廢），
   連上 46 筆付款；另外 32 筆會用完的麻將用品、小器具、工具改列每月費用（kind capex → expense）。
   混了好幾樣東西的那張運費單（1,172）使用者決定併入金額最大的監視器（S01-LV-006）。
   ⚠ 耐用年數 5 年、殘值算法要請會計師確認；改年數之後清冊與損益會自己重算。
   ============================================================ */

-- ① 財產
create table if not exists public.fin_assets (
  id                  uuid primary key default gen_random_uuid(),
  org_id              uuid not null references public.orgs(id),
  store_id            uuid not null references public.stores(id),
  code                text not null,
  name                text not null check (char_length(btrim(name)) between 1 and 40),
  spec                text check (char_length(spec) <= 200),
  qty                 numeric not null default 1 check (qty > 0),
  unit                text not null default '個' check (char_length(unit) between 1 and 6),
  account             text not null references public.fin_accounts(name),
  treatment           text not null check (treatment in ('depreciate', 'expensed')),
  acquired_on         date not null,
  in_service_on       date not null,
  useful_years        int check (useful_years between 1 and 50),
  status              text not null default 'in_use' check (status in ('in_use', 'disposed', 'sold')),
  disposed_on         date,
  disposal_note       text check (char_length(disposal_note) <= 200),
  location            text check (char_length(location) <= 40),
  note                text check (char_length(note) <= 200),
  created_by_staff_id uuid references public.staff(id),
  updated_by_staff_id uuid references public.staff(id),
  created_at          timestamptz not null default now(),
  updated_at          timestamptz not null default now(),
  deleted_at          timestamptz,
  constraint fin_assets_years_by_treatment check ((treatment = 'depreciate') = (useful_years is not null)),
  constraint fin_assets_service_after_acquired check (in_service_on >= acquired_on),
  constraint fin_assets_in_use_no_disposal check (status <> 'in_use' or (disposed_on is null and disposal_note is null))
);
create unique index if not exists uq_fin_assets_code on public.fin_assets (org_id, code) where deleted_at is null;
create index if not exists ix_fin_assets_store on public.fin_assets (store_id) where deleted_at is null;
alter table public.fin_assets enable row level security;   -- 0 policy：只有 DEFINER 函式進得去
comment on table public.fin_assets is
  '財產目錄（2026-12-04）。成本＝掛在它底下的 fin_entries（capex）加總，不另存。treatment：depreciate 照年數直線攤／expensed 費用化列管';
comment on column public.fin_assets.disposed_on is '報廢或出售的日期；不確定就留空（折舊照算到今天）';

-- ② 付款連到財產
alter table public.fin_entries add column if not exists asset_id uuid references public.fin_assets(id);
alter table public.fin_entries drop constraint if exists fin_entries_asset_capex_only;
alter table public.fin_entries add constraint fin_entries_asset_capex_only check (asset_id is null or kind = 'capex');
create index if not exists ix_fin_entries_asset on public.fin_entries (asset_id) where asset_id is not null;

-- ③ 折舊的兩個數字，全系統只有這一份
create or replace function public._fin_dep_residual(p_cost bigint, p_years int)
 returns bigint language sql immutable set search_path to 'public'
as $$ select round(p_cost::numeric / (p_years + 1))::bigint $$;   -- 殘值 ＝ 成本 ÷（年數＋1），四捨五入到元

create or replace function public._fin_dep_monthly(p_cost bigint, p_years int)
 returns bigint language sql immutable set search_path to 'public'
as $$ select round((p_cost - public._fin_dep_residual(p_cost, p_years))::numeric / (p_years * 12))::bigint $$;
-- 最後一個月攤「剩下的」，讓總額剛好等於 成本 − 殘值（四捨五入的差補在最後一個月）

-- ④ 每項財產算到某一天：成本、殘值、月折舊、已提月數、累計、帳面
create or replace function public._fin_asset_calc(p_org uuid, p_store uuid, p_asof date)
 returns table (asset_id uuid, cost bigint, residual bigint, monthly bigint, months int, accum bigint, book bigint)
 language sql stable security definer set search_path to 'public'
as $$
  with c as (
    select a.id, a.treatment, a.useful_years as y, a.acquired_on,
           date_trunc('month', a.in_service_on)::date as s0,
           -- 停算月：報廢或出售有日期就停在那個月；沒有日期照算到基準日
           case when a.status <> 'in_use' and a.disposed_on is not null
                then least(date_trunc('month', p_asof)::date, date_trunc('month', a.disposed_on)::date)
                else date_trunc('month', p_asof)::date end as e0,
           coalesce((select sum(e.amount) from fin_entries e where e.asset_id = a.id and e.deleted_at is null), 0)::bigint as cost
      from fin_assets a
     where a.org_id = p_org and a.deleted_at is null and (p_store is null or a.store_id = p_store)
  ), d as (
    select c.*,
           case when c.treatment = 'depreciate' then public._fin_dep_residual(c.cost, c.y) else 0 end as res,
           case when c.treatment = 'depreciate' then public._fin_dep_monthly(c.cost, c.y) else 0 end as mon,
           case when c.treatment = 'depreciate'
                then greatest(0, least(c.y * 12,
                       (extract(year from c.e0)::int - extract(year from c.s0)::int) * 12
                       + extract(month from c.e0)::int - extract(month from c.s0)::int + 1))
                else 0 end as n
      from c
  )
  select d.id, d.cost, d.res, d.mon, d.n,
         case when d.treatment = 'expensed' then (case when d.acquired_on <= p_asof then d.cost else 0 end)
              when d.n = d.y * 12 then d.cost - d.res
              else d.mon * d.n end as accum,
         d.cost - case when d.treatment = 'expensed' then (case when d.acquired_on <= p_asof then d.cost else 0 end)
                       when d.n = d.y * 12 then d.cost - d.res
                       else d.mon * d.n end as book
    from d
$$;

-- ⑤ 讀清冊：財產（含算好的數字與付款）、還沒列冊的開店投資、押金、可選的科目
create or replace function public.admin_fin_assets_tx(p_store uuid)
 returns jsonb language plpgsql stable security definer set search_path to 'public'
as $function$
declare
  v_org   uuid := public.current_org_id();
  v_today date := (now() at time zone 'Asia/Taipei')::date;
begin
  if not public.can('finance.read') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以看資產清冊');
  end if;
  if not exists (select 1 from stores where id = p_store and org_id = v_org and deleted_at is null) then
    return jsonb_build_object('ok', false, 'reason', 'bad_store', 'message', '找不到這間門市');
  end if;
  return jsonb_build_object(
    'ok', true,
    'today', v_today,
    'accounts', (select coalesce(jsonb_agg(a.name order by a.sort), '[]'::jsonb)
                   from fin_accounts a where a.kind = 'capex' and a.name <> '存出保證金'),
    'assets', (
      select coalesce(jsonb_agg(jsonb_build_object(
               'id', a.id, 'code', a.code, 'name', a.name, 'spec', a.spec, 'qty', a.qty, 'unit', a.unit,
               'account', a.account, 'treatment', a.treatment, 'acquired_on', a.acquired_on, 'in_service_on', a.in_service_on,
               'useful_years', a.useful_years, 'status', a.status, 'disposed_on', a.disposed_on, 'disposal_note', a.disposal_note,
               'location', a.location, 'note', a.note,
               'cost', k.cost, 'residual', k.residual, 'monthly', k.monthly, 'months', k.months, 'accum', k.accum, 'book', k.book,
               'pays', (select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'date', e.entry_date, 'note', e.note,
                                                                     'amount', e.amount, 'code', e.category_code)
                                                  order by e.entry_date, e.amount desc), '[]'::jsonb)
                          from fin_entries e where e.asset_id = a.id and e.deleted_at is null))
             order by a.treatment desc, a.code), '[]'::jsonb)
        from fin_assets a join public._fin_asset_calc(v_org, p_store, v_today) k on k.asset_id = a.id),
    'unlinked', (
      select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'date', e.entry_date, 'note', e.note, 'amount', e.amount,
                                                   'code', e.category_code, 'label', c.label)
                                order by e.entry_date, e.created_at), '[]'::jsonb)
        from fin_entries e join fin_categories c on c.code = e.category_code
       where e.store_id = p_store and e.kind = 'capex' and e.deleted_at is null and e.asset_id is null
         and c.parent_code <> 'cg_deposit'),
    'deposits', (
      select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'date', e.entry_date, 'note', e.note, 'amount', e.amount,
                                                   'label', c.label) order by e.entry_date), '[]'::jsonb)
        from fin_entries e join fin_categories c on c.code = e.category_code
       where e.store_id = p_store and e.kind = 'capex' and e.deleted_at is null and c.parent_code = 'cg_deposit')
  );
end $function$;

-- ⑥ 新增或修改一項財產；p_entries ＝ 它來自哪幾筆付款（整份清單，沒列到的會被移出）
create or replace function public.admin_fin_asset_save_tx(
  p_id uuid, p_store uuid, p_name text, p_spec text, p_qty numeric, p_unit text, p_account text,
  p_treatment text, p_acquired date, p_in_service date, p_years int, p_location text, p_note text, p_entries uuid[])
 returns jsonb language plpgsql security definer set search_path to 'public'
as $function$
declare
  v_org   uuid := public.current_org_id();
  v_staff uuid := (select staff_id from public.current_staff());
  v_today date := (now() at time zone 'Asia/Taipei')::date;
  v_name  text := btrim(coalesce(p_name, ''));
  v_unit  text := coalesce(nullif(btrim(coalesce(p_unit, '')), ''), '個');
  v_svc   date := coalesce(p_in_service, p_acquired);
  v_store text;
  v_old   fin_assets%rowtype;
  v_pre   text;
  v_code  text;
  v_id    uuid;
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以管理資產');
  end if;
  select s.code into v_store from stores s
   where s.id = p_store and s.org_id = v_org and s.deleted_at is null and not coalesce(s.is_virtual, false);
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'bad_store', 'message', '找不到這間門市');
  end if;
  if p_id is not null then
    select * into v_old from fin_assets where id = p_id and org_id = v_org and deleted_at is null;
    if not found then
      return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這項財產，可能已經被刪除');
    end if;
    if v_old.store_id <> p_store then
      return jsonb_build_object('ok', false, 'reason', 'store_changed', 'message', '財產不能換門市；要搬到別間店請另外登記');
    end if;
  end if;

  if v_name = '' or char_length(v_name) > 40 then
    return jsonb_build_object('ok', false, 'reason', 'bad_name', 'message', '名稱要填，最多 40 個字');
  end if;
  if p_qty is null or p_qty <= 0 then
    return jsonb_build_object('ok', false, 'reason', 'bad_qty', 'message', '數量要大於 0');
  end if;
  if char_length(v_unit) > 6 then
    return jsonb_build_object('ok', false, 'reason', 'bad_unit', 'message', '單位最多 6 個字');
  end if;
  if not exists (select 1 from fin_accounts a where a.name = p_account and a.kind = 'capex' and a.name <> '存出保證金') then
    return jsonb_build_object('ok', false, 'reason', 'bad_account', 'message', '請從清單選一個資產科目');
  end if;
  if p_treatment is null or p_treatment not in ('depreciate', 'expensed') then
    return jsonb_build_object('ok', false, 'reason', 'bad_treatment', 'message', '請選「照年數攤」或「費用化列管」');
  end if;
  if p_treatment = 'depreciate' and (p_years is null or p_years < 1 or p_years > 50) then
    return jsonb_build_object('ok', false, 'reason', 'bad_years', 'message', '照年數攤要填耐用年數（1～50 年）');
  end if;
  if p_acquired is null or p_acquired > v_today then
    return jsonb_build_object('ok', false, 'reason', 'bad_date', 'message', '取得日期要填，而且不能是未來');
  end if;
  if v_svc < p_acquired then
    return jsonb_build_object('ok', false, 'reason', 'bad_service', 'message', '啟用日期不能早於取得日期');
  end if;
  if p_entries is null or cardinality(p_entries) = 0 then
    return jsonb_build_object('ok', false, 'reason', 'no_entries', 'message', '至少要選一筆它來自哪一筆付款（成本從付款加總）');
  end if;
  if exists (select 1 from unnest(p_entries) x(id)
               left join fin_entries e on e.id = x.id
              where e.id is null or e.org_id <> v_org or e.store_id <> p_store or e.kind <> 'capex'
                 or e.deleted_at is not null or (e.asset_id is not null and e.asset_id is distinct from p_id)) then
    return jsonb_build_object('ok', false, 'reason', 'bad_entries', 'message', '選的付款有一筆不能用：不是這間店的開店投資，或已經屬於別的財產。請重新整理');
  end if;
  if exists (select 1 from fin_entries e join fin_categories c on c.code = e.category_code
              where e.id = any(p_entries) and c.parent_code = 'cg_deposit') then
    return jsonb_build_object('ok', false, 'reason', 'deposit', 'message', '押金退得回來，不是財產，不能掛在財產底下');
  end if;

  if p_id is null then
    -- 財產編號：門市代號－類別－流水號（類別：TI 租賃權益改良／EQ 機具及設備／FF 生財器具／LV 費用化列管／OT 其他）
    v_pre := coalesce(v_store, 'S00') || '-' ||
             case when p_treatment = 'expensed' then 'LV'
                  when p_account = '租賃權益改良' then 'TI'
                  when p_account = '機（器）具及設備' then 'EQ'
                  when p_account = '生財器具' then 'FF' else 'OT' end;
    select v_pre || '-' || lpad((coalesce(max(substring(a.code from '-(\d+)$')::int), 0) + 1)::text, 3, '0') into v_code
      from fin_assets a where a.org_id = v_org and a.code like v_pre || '-%';   -- 含已刪除的，編號不重用
    insert into fin_assets (org_id, store_id, code, name, spec, qty, unit, account, treatment, acquired_on, in_service_on,
                            useful_years, location, note, created_by_staff_id, updated_by_staff_id)
    values (v_org, p_store, v_code, v_name, nullif(btrim(coalesce(p_spec, '')), ''), p_qty, v_unit, p_account, p_treatment,
            p_acquired, v_svc, case when p_treatment = 'depreciate' then p_years end,
            nullif(btrim(coalesce(p_location, '')), ''), nullif(btrim(coalesce(p_note, '')), ''), v_staff, v_staff)
    returning id into v_id;
  else
    v_id := p_id; v_code := v_old.code;   -- 編號一旦發出就不改
    update fin_assets
       set name = v_name, spec = nullif(btrim(coalesce(p_spec, '')), ''), qty = p_qty, unit = v_unit, account = p_account,
           treatment = p_treatment, acquired_on = p_acquired, in_service_on = v_svc,
           useful_years = case when p_treatment = 'depreciate' then p_years end,
           location = nullif(btrim(coalesce(p_location, '')), ''), note = nullif(btrim(coalesce(p_note, '')), ''),
           updated_by_staff_id = v_staff, updated_at = now()
     where id = v_id;
  end if;

  update fin_entries set asset_id = null where asset_id = v_id and not (id = any(p_entries));
  update fin_entries set asset_id = v_id where id = any(p_entries);
  return jsonb_build_object('ok', true, 'id', v_id, 'code', v_code, 'created', p_id is null);
end $function$;

-- ⑦ 狀態：使用中／已報廢／已出售。日期不確定可以留空（報廢時間不確定的氣炸鍋）
create or replace function public.admin_fin_asset_status_tx(p_id uuid, p_status text, p_date date, p_note text)
 returns jsonb language plpgsql security definer set search_path to 'public'
as $function$
declare
  v_org   uuid := public.current_org_id();
  v_staff uuid := (select staff_id from public.current_staff());
  v_today date := (now() at time zone 'Asia/Taipei')::date;
  v_acq   date;
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以管理資產');
  end if;
  select acquired_on into v_acq from fin_assets where id = p_id and org_id = v_org and deleted_at is null;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這項財產，可能已經被刪除');
  end if;
  if p_status is null or p_status not in ('in_use', 'disposed', 'sold') then
    return jsonb_build_object('ok', false, 'reason', 'bad_status', 'message', '狀態只能是使用中、已報廢或已出售');
  end if;
  if p_status <> 'in_use' and p_date is not null and (p_date > v_today or p_date < v_acq) then
    return jsonb_build_object('ok', false, 'reason', 'bad_date', 'message', '日期要在取得日期之後、今天以前；不確定就留空');
  end if;
  update fin_assets
     set status = p_status,
         disposed_on = case when p_status = 'in_use' then null else p_date end,
         disposal_note = case when p_status = 'in_use' then null else nullif(btrim(coalesce(p_note, '')), '') end,
         updated_by_staff_id = v_staff, updated_at = now()
   where id = p_id;
  return jsonb_build_object('ok', true);
end $function$;

-- ⑧ 刪除一項財產（登記錯了才用；壞掉、賣掉要用狀態）：付款留在開店投資，只是不再掛在它底下
create or replace function public.admin_fin_asset_delete_tx(p_id uuid)
 returns jsonb language plpgsql security definer set search_path to 'public'
as $function$
declare
  v_org   uuid := public.current_org_id();
  v_staff uuid := (select staff_id from public.current_staff());
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以管理資產');
  end if;
  update fin_assets set deleted_at = now(), updated_by_staff_id = v_staff, updated_at = now()
   where id = p_id and org_id = v_org and deleted_at is null;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這項財產，可能已經被刪除');
  end if;
  update fin_entries set asset_id = null where asset_id = p_id;
  return jsonb_build_object('ok', true);
end $function$;

grant execute on function public.admin_fin_assets_tx(uuid) to authenticated;
grant execute on function public.admin_fin_asset_save_tx(uuid, uuid, text, text, numeric, text, text, text, date, date, int, text, text, uuid[]) to authenticated;
grant execute on function public.admin_fin_asset_status_tx(uuid, text, date, text) to authenticated;
grant execute on function public.admin_fin_asset_delete_tx(uuid) to authenticated;

-- ⑨ 開店投資刪付款：掛在財產底下的要先移出（不然財產成本會悄悄變少）。其餘照 2026-12-04 線上版
create or replace function public.admin_fin_delete_entry_tx(p_id uuid)
 returns jsonb language plpgsql security definer set search_path to 'public'
as $function$
declare
  v_org   uuid := public.current_org_id();
  v_staff uuid := (select staff_id from public.current_staff());
  v_id    uuid;
  v_asset text;
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以登記營收與費用');
  end if;
  select a.code || ' ' || a.name into v_asset
    from fin_entries e join fin_assets a on a.id = e.asset_id and a.deleted_at is null
   where e.id = p_id and e.org_id = v_org;
  if v_asset is not null then
    return jsonb_build_object('ok', false, 'reason', 'in_asset',
                              'message', '這筆付款屬於財產「' || v_asset || '」，請先到資產清冊把它移出再刪');
  end if;
  update fin_entries
     set deleted_at = now(), updated_by_staff_id = v_staff, updated_at = now()
   where id = p_id and org_id = v_org and deleted_at is null and kind in ('expense', 'capex')
  returning id into v_id;
  if v_id is null then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這一筆，可能已經被刪除');
  end if;
  return jsonb_build_object('ok', true);
end $function$;

-- ⑩ 每月損益：多一項折舊與攤提（exp.dep ＋ dep），併進 exp_total。其餘照 2026-12-04 線上版
create or replace function public._fin_pnl_core(p_org uuid, p_store uuid)
 returns jsonb
 language sql
 stable security definer
 set search_path to 'public'
as $function$
  with st as (
    select s.id from stores s
     where s.org_id = p_org and s.deleted_at is null and not coalesce(s.is_virtual, false)
       and (p_store is null or s.id = p_store)
  ),
  cur as (select date_trunc('month', (now() at time zone 'Asia/Taipei')::date)::date as m),
  cut as (select (select o.live_from from orgs o where o.id = p_org) as lv),   -- 上線日（2026-12-04 併入原本的 POS 營收起算日；null ＝ 都不算）
  os_all as (   -- 已付款、排除測試帳號（同報表 _ops_report_core 的 _os）
    select o.id, o.paid_at, public._biz_date(o.paid_at) as d, date_trunc('month', public._biz_date(o.paid_at))::date as m, o.payable,
           coalesce(o.coupon_discount, 0) + coalesce(o.tier_discount, 0) + coalesce(o.advisor_discount, 0) as disc
      from orders o join members mb on mb.id = o.member_id
     where o.store_id in (select id from st) and o.status = 'paid' and o.deleted_at is null
       and not mb.is_test and o.paid_at is not null
  ),
  os as (select os_all.* from os_all, cut where cut.lv is not null and os_all.paid_at >= cut.lv),   -- 上線日之後付款的才算營收（同 v_real_orders、_tier_spend）
  sys as (select m, sum(payable) as tot, sum(disc) as disc from os group by m),
  sys_t as (select os.m, oi.revenue_type as t, sum(oi.line_total) as a
              from order_items oi join os on os.id = oi.order_id group by 1, 2),
  fe as (select e.*, date_trunc('month', e.entry_date)::date as m
           from fin_entries e where e.store_id in (select id from st) and e.deleted_at is null),
  man_t as (select m, category_code as t, sum(amount) as a from fe where kind = 'revenue' group by 1, 2),
  exp_g as (select fe.m, c.parent_code as g, sum(fe.amount) as a
              from fe join fin_categories c on c.code = fe.category_code
             where fe.kind = 'expense' group by 1, 2),
  -- 2026-12-04 資產清冊：照年數攤的每月折舊（直線法，最後一個月攤剩下的）＋ 費用化列管在付款那個月一次算
  ad as (
    select a.id, a.treatment, a.useful_years as y, a.status, a.disposed_on,
           date_trunc('month', a.in_service_on)::date as s0,
           coalesce((select sum(e.amount) from fin_entries e where e.asset_id = a.id and e.deleted_at is null), 0)::bigint as cost
      from fin_assets a
     where a.store_id in (select id from st) and a.deleted_at is null
  ),
  dep_m as (
    select (ad.s0 + make_interval(months => k))::date as m,
           case when k < ad.y * 12 - 1 then public._fin_dep_monthly(ad.cost, ad.y)
                else (ad.cost - public._fin_dep_residual(ad.cost, ad.y)) - public._fin_dep_monthly(ad.cost, ad.y) * (ad.y * 12 - 1)
           end as a
      from ad cross join lateral generate_series(0, ad.y * 12 - 1) as k
     where ad.treatment = 'depreciate' and ad.cost > 0
       and (ad.status = 'in_use' or ad.disposed_on is null
            or (ad.s0 + make_interval(months => k))::date <= date_trunc('month', ad.disposed_on)::date)
    union all
    select date_trunc('month', e.entry_date)::date, e.amount
      from fe e join ad on ad.id = e.asset_id
     where ad.treatment = 'expensed'
  ),
  dep as (select m, sum(a)::bigint as a from dep_m group by m),
  -- 起點：第一筆訂單（不管起算日）或第一筆登記，取早的 ⇒ 不算 POS 的月份也列得出來給人補
  bounds as (select least((select min(m) from os_all), (select min(m) from fe)) as s),
  ms as (select gs::date as m from bounds, cur, generate_series(bounds.s, cur.m, interval '1 month') gs
          where bounds.s is not null)
  select coalesce(jsonb_agg(jsonb_build_object(
           'month', ms.m,
           'src', case when s.m is not null and mn.m is not null then 'mix'
                       when s.m is not null then 'sys'
                       when mn.m is not null then 'man' else 'miss' end,
           'rev_total', case when s.m is null and mn.m is null then null
                             else coalesce(s.tot, 0) + coalesce(mn.a, 0) end,
           'rev', (select coalesce(jsonb_object_agg(z.t, z.a), '{}'::jsonb)
                     from (select u.t, sum(u.a) as a
                             from (select t, a from sys_t where sys_t.m = ms.m
                                   union all select t, a from man_t where man_t.m = ms.m) u
                            group by u.t) z),
           'discount', coalesce(s.disc, 0),
           'dep', coalesce(dp.a, 0),
           'exp_total', coalesce((select sum(a) from exp_g where exp_g.m = ms.m), 0) + coalesce(dp.a, 0),
           'exp', (select coalesce(jsonb_object_agg(g, a), '{}'::jsonb) from exp_g where exp_g.m = ms.m)
                  || case when dp.a is not null then jsonb_build_object('dep', dp.a) else '{}'::jsonb end
         ) order by ms.m), '[]'::jsonb)
    from ms
    left join sys s on s.m = ms.m
    left join (select m, sum(a) as a from man_t group by m) mn on mn.m = ms.m
    left join dep dp on dp.m = ms.m
$function$;

create or replace function public.admin_fin_pnl_tx(p_store uuid)
 returns jsonb
 language plpgsql
 stable security definer
 set search_path to 'public'
as $function$
declare
  v_org uuid := public.current_org_id();
begin
  if not public.can('finance.read') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以看損益');
  end if;
  if p_store is not null and not exists (select 1 from stores where id = p_store and org_id = v_org and deleted_at is null) then
    return jsonb_build_object('ok', false, 'reason', 'bad_store', 'message', '找不到這間門市');
  end if;
  return jsonb_build_object(
    'ok', true,
    'today', (now() at time zone 'Asia/Taipei')::date,
    'revenue_types', (select coalesce(jsonb_agg(jsonb_build_object('code', c.code, 'label', c.label) order by c.sort), '[]'::jsonb)
                        from fin_categories c where c.kind = 'revenue' and c.is_active),
    -- 只取費用的大類（2026-12-04 開店投資也有大類之後）＋ 資產清冊算出來的「折舊與攤提」（代碼 dep，不在分類表裡）
    'groups', (select coalesce(jsonb_agg(jsonb_build_object('code', c.code, 'label', c.label) order by c.sort), '[]'::jsonb)
                 from fin_categories c where c.kind = 'expense' and c.is_group and c.is_active)
              || jsonb_build_array(jsonb_build_object('code', 'dep', 'label', '折舊與攤提')),
    'months', public._fin_pnl_core(v_org, p_store));
end $function$;

-- ⑪ 搬資料：自由店（使用者 12-04 逐項確認過的財產目錄）。已經搬過就不會再插（財產以編號認）
-- 財產（33 項：提折舊 4 ＋ 費用化列管 29，其中 1 項已報廢）
insert into public.fin_assets (org_id, store_id, code, name, spec, qty, unit, account, treatment, acquired_on, in_service_on, useful_years, status, disposal_note, created_by_staff_id, updated_by_staff_id)
select '11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222', v.*, 'dce83044-ee32-4764-8732-66fbcc77aa9e', 'dce83044-ee32-4764-8732-66fbcc77aa9e'
  from (values
  ('S01-TI-001', '室內裝修工程', '商業空間設計（分 5 期付款）、3F 至 9F 光纖網路佈線、營業用電申請', 1, '式', '租賃權益改良', 'depreciate', date '2024-05-13', date '2024-08-12', 5, 'in_use', null),
  ('S01-EQ-001', '空調設備', '總價 342,000，政府補助 121,250 已沖減成本', 1, '式', '機（器）具及設備', 'depreciate', date '2024-08-12', date '2024-08-12', 5, 'in_use', null),
  ('S01-EQ-002', '自動麻將桌', null, 14, '組', '機（器）具及設備', 'depreciate', date '2024-06-24', date '2024-08-12', 5, 'in_use', null),
  ('S01-FF-001', '麻將椅', '含國內運費 815', 60, '張', '生財器具', 'depreciate', date '2024-06-24', date '2024-08-12', 5, 'in_use', null),
  ('S01-LV-001', '淨水設備', '新世膜，含安裝', 1, '組', '機（器）具及設備', 'expensed', date '2024-06-24', date '2024-06-24', null, 'in_use', null),
  ('S01-LV-002', '製冰機', '含安裝費 5,000', 1, '台', '機（器）具及設備', 'expensed', date '2024-06-09', date '2024-06-09', null, 'in_use', null),
  ('S01-LV-003', '數位看板', '含軟體；含運費 3,511（該筆運費單據含坐墊，未拆分）', 1, '套', '機（器）具及設備', 'expensed', date '2024-08-12', date '2024-08-12', null, 'in_use', null),
  ('S01-LV-004', '電腦主機', '含周邊配件', 1, '組', '機（器）具及設備', 'expensed', date '2024-06-24', date '2024-06-24', null, 'in_use', null),
  ('S01-LV-005', '液晶電視', null, 1, '台', '機（器）具及設備', 'expensed', date '2024-07-21', date '2024-07-21', null, 'in_use', null),
  ('S01-LV-006', '網路監視攝影機', '小米，含記憶卡 10 張；含運費 1,172（該張運費單也含坐墊樣品、會員卡、刷卡機，使用者決定併入金額最大的監視器）', 10, '組', '機（器）具及設備', 'expensed', date '2024-06-24', date '2024-06-24', null, 'in_use', null),
  ('S01-LV-007', '商用冷凍櫃', null, 1, '台', '機（器）具及設備', 'expensed', date '2024-07-16', date '2024-07-16', null, 'in_use', null),
  ('S01-LV-008', '圓形邊桌', null, 28, '張', '生財器具', 'expensed', date '2024-06-24', date '2024-06-24', null, 'in_use', null),
  ('S01-LV-009', '麻將桌邊條燈', null, 15, '組', '生財器具', 'expensed', date '2024-06-24', date '2024-06-24', null, 'in_use', null),
  ('S01-LV-010', 'POS 收銀系統', null, 1, '套', '機（器）具及設備', 'expensed', date '2024-06-24', date '2024-06-24', null, 'in_use', null),
  ('S01-LV-011', '會員卡刷卡設備', '啟點：讀卡機＋消費機；原讀卡機故障（時間不確定），已另購一台（S01-LV-027）', 1, '套', '機（器）具及設備', 'expensed', date '2024-06-24', date '2024-06-24', null, 'in_use', null),
  ('S01-LV-012', '垃圾分類回收桶', null, 1, '組', '生財器具', 'expensed', date '2024-08-05', date '2024-08-05', null, 'in_use', null),
  ('S01-LV-013', '飲料封膜機', null, 1, '台', '機（器）具及設備', 'expensed', date '2024-08-23', date '2024-08-23', null, 'in_use', null),
  ('S01-LV-014', '智慧型手機（公務機）', 'iPhone', 1, '支', '機（器）具及設備', 'expensed', date '2024-05-31', date '2024-05-31', null, 'in_use', null),
  ('S01-LV-015', '商用擴大機', '120W', 1, '台', '機（器）具及設備', 'expensed', date '2024-06-24', date '2024-06-24', null, 'in_use', null),
  ('S01-LV-016', '電磁爐', 'IH', 1, '台', '機（器）具及設備', 'expensed', date '2024-08-02', date '2024-08-02', null, 'in_use', null),
  ('S01-LV-017', '電磁爐', 'IH', 1, '台', '機（器）具及設備', 'expensed', date '2024-11-19', date '2024-11-19', null, 'in_use', null),
  ('S01-LV-018', '氣炸鍋', null, 1, '台', '機（器）具及設備', 'expensed', date '2024-09-19', date '2024-09-19', null, 'in_use', null),
  ('S01-LV-019', '擴香機', null, 2, '組', '生財器具', 'expensed', date '2024-08-12', date '2024-08-12', null, 'in_use', null),
  ('S01-LV-020', '無線路由器', null, 1, '台', '機（器）具及設備', 'expensed', date '2024-08-19', date '2024-08-19', null, 'in_use', null),
  ('S01-LV-021', '電鑽', null, 1, '支', '機（器）具及設備', 'expensed', date '2024-07-17', date '2024-07-17', null, 'in_use', null),
  ('S01-LV-022', '大型垃圾桶', '分 3 張單據購入', 3, '個', '生財器具', 'expensed', date '2024-09-19', date '2024-09-19', null, 'in_use', null),
  ('S01-LV-023', '錢箱', '含出票箱、運費', 1, '組', '生財器具', 'expensed', date '2024-08-12', date '2024-08-12', null, 'in_use', null),
  ('S01-LV-024', '油炸鍋', null, 1, '台', '機（器）具及設備', 'expensed', date '2024-08-19', date '2024-08-19', null, 'in_use', null),
  ('S01-LV-025', '折疊床', null, 1, '張', '生財器具', 'expensed', date '2024-09-19', date '2024-09-19', null, 'in_use', null),
  ('S01-LV-026', '垃圾桶', null, 1, '個', '生財器具', 'expensed', date '2024-08-24', date '2024-08-24', null, 'in_use', null),
  ('S01-LV-027', '讀卡機', '啟點；汰換故障的原讀卡機（原讀卡機在 S01-LV-011 那一套裡）', 1, '台', '機（器）具及設備', 'expensed', date '2024-08-12', date '2024-08-12', null, 'in_use', null),
  ('S01-LV-028', '氣炸鍋', '與 S01-LV-018 同款；故障報廢（時間不確定），由 S01-LV-029 汰換', 1, '台', '機（器）具及設備', 'expensed', date '2024-09-19', date '2024-09-19', null, 'disposed', '故障報廢，時間不確定'),
  ('S01-LV-029', '氣炸鍋', '汰換故障的 S01-LV-028', 1, '台', '機（器）具及設備', 'expensed', date '2024-09-19', date '2024-09-19', null, 'in_use', null)
  ) as v(code, name, spec, qty, unit, account, treatment, acquired_on, in_service_on, useful_years, status, disposal_note)
 where not exists (select 1 from public.fin_assets x where x.store_id = '22222222-2222-2222-2222-222222222222' and x.code = v.code);

-- 付款連到財產（46 筆）：日期＋品項＋金額對；兩台同日同價的氣炸鍋用付款 id 對
update public.fin_entries e set asset_id = a.id
  from (values
  (date '2024-08-02', 'IH爐', 7885, null::uuid, 'S01-LV-016'),
  (date '2024-11-19', 'IH爐', 6900, null::uuid, 'S01-LV-017'),
  (date '2024-06-24', 'POS系統', 13015, null::uuid, 'S01-LV-010'),
  (date '2024-05-31', 'IPHONE公務機', 8000, null::uuid, 'S01-LV-014'),
  (date '2024-07-16', '冷凍櫃', 18600, null::uuid, 'S01-LV-007'),
  (date '2024-06-24', '商用功放120W', 7952, null::uuid, 'S01-LV-015'),
  (date '2024-06-24', '啟點卡機+消費機', 8835, null::uuid, 'S01-LV-011'),
  (date '2024-08-12', '啟點讀卡機', 2261, null::uuid, 'S01-LV-027'),
  (date '2024-06-24', '圓形邊桌28組', 16744, null::uuid, 'S01-LV-008'),
  (date '2024-08-05', '垃圾分類桶', 10000, null::uuid, 'S01-LV-012'),
  (date '2024-08-24', '垃圾桶', 1330, null::uuid, 'S01-LV-026'),
  (date '2024-09-19', '大垃圾桶', 935, null::uuid, 'S01-LV-022'),
  (date '2024-09-19', '大垃圾桶', 935, null::uuid, 'S01-LV-022'),
  (date '2024-11-19', '大垃圾桶', 783, null::uuid, 'S01-LV-022'),
  (date '2024-09-19', '折疊床', 1408, null::uuid, 'S01-LV-025'),
  (date '2024-08-12', '擴香機2組', 3894, null::uuid, 'S01-LV-019'),
  (null::date, null::text, null::bigint, '8867c281-5aaa-4743-ac75-e2fc2c8cf058'::uuid, 'S01-LV-018'),
  (null::date, null::text, null::bigint, '60c54101-7d17-4029-a936-83cd5f0367d3'::uuid, 'S01-LV-028'),
  (date '2024-09-19', '氣炸鍋', 2602, null::uuid, 'S01-LV-029'),
  (date '2024-08-19', '油炸鍋', 1600, null::uuid, 'S01-LV-024'),
  (date '2024-06-24', '新世膜淨水器+安裝', 39800, null::uuid, 'S01-LV-001'),
  (date '2024-06-24', '小米監視器10組', 14833, null::uuid, 'S01-LV-006'),
  (date '2024-06-24', '監視器記憶卡10張(含運)', 3790, null::uuid, 'S01-LV-006'),
  (date '2024-06-24', '坐墊樣品+攝影機+會員卡+刷卡機運費', 1172, null::uuid, 'S01-LV-006'),
  (date '2024-06-09', '製冰機', 29000, null::uuid, 'S01-LV-002'),
  (date '2024-08-02', '製冰機安裝費', 5000, null::uuid, 'S01-LV-002'),
  (date '2024-08-19', '路由器', 2969, null::uuid, 'S01-LV-020'),
  (date '2024-08-12', '錢箱+出票箱(含運)', 2593, null::uuid, 'S01-LV-023'),
  (date '2024-08-12', '電子看板+軟體', 21545, null::uuid, 'S01-LV-003'),
  (date '2024-08-12', '電子看板+坐墊運費', 3511, null::uuid, 'S01-LV-003'),
  (date '2024-06-24', '電腦主機+配件', 22778, null::uuid, 'S01-LV-004'),
  (date '2024-07-21', '電視', 19710, null::uuid, 'S01-LV-005'),
  (date '2024-07-17', '電鑽', 2694, null::uuid, 'S01-LV-021'),
  (date '2024-08-23', '飲料封膜機', 9000, null::uuid, 'S01-LV-013'),
  (date '2024-06-24', '麻將桌邊條燈15組', 16500, null::uuid, 'S01-LV-009'),
  (date '2024-08-12', '空調（總價 342,000，政府補助 121,250）', 220750, null::uuid, 'S01-EQ-001'),
  (date '2024-05-13', '商業空間設計', 625000, null::uuid, 'S01-TI-001'),
  (date '2024-06-24', '商業空間設計', 750000, null::uuid, 'S01-TI-001'),
  (date '2024-06-24', '商業空間設計', 750000, null::uuid, 'S01-TI-001'),
  (date '2024-06-24', '商業空間設計', 375000, null::uuid, 'S01-TI-001'),
  (date '2024-06-24', '商業空間設計', 48000, null::uuid, 'S01-TI-001'),
  (date '2024-06-24', '網路線3樓拉光纖到9樓', 3600, null::uuid, 'S01-TI-001'),
  (date '2024-11-19', '申請營業用電', 25000, null::uuid, 'S01-TI-001'),
  (date '2024-06-24', '麻將桌14組', 245000, null::uuid, 'S01-EQ-002'),
  (date '2024-06-24', '麻將椅60張', 156000, null::uuid, 'S01-FF-001'),
  (date '2024-06-24', '麻將椅國內運費', 815, null::uuid, 'S01-FF-001')
  ) as v(d, n, amt, eid, code)
  join public.fin_assets a on a.store_id = '22222222-2222-2222-2222-222222222222' and a.code = v.code and a.deleted_at is null
 where e.source = 'import' and e.store_id = '22222222-2222-2222-2222-222222222222' and e.kind = 'capex' and e.deleted_at is null
   and e.asset_id is null
   and (case when v.eid is not null then e.id = v.eid else e.entry_date = v.d and e.note = v.n and e.amount = v.amt end);

-- 改列每月費用（32 筆）：會用完的牌具、廚房小器具、工具、單獨的運費
update public.fin_entries e set kind = 'expense', category_code = v.c, updated_at = now(), updated_by_staff_id = 'dce83044-ee32-4764-8732-66fbcc77aa9e'
  from (values
  (date '2024-08-02', '工業電扇', 950, 'adm_misc'),
  (date '2024-09-19', '雨傘架', 480, 'adm_misc'),
  (date '2024-09-24', '好神拖', 849, 'ops_clean_sup'),
  (date '2024-11-19', '肥皂盤', 223, 'ops_clean_sup'),
  (date '2024-08-19', '延長線', 1100, 'ops_repair'),
  (date '2024-10-19', '監視器記憶卡256G', 599, 'ops_repair'),
  (date '2024-11-19', '螺絲起子、掛勾', 438, 'ops_repair'),
  (date '2025-02-28', '拉線器', 149, 'ops_repair'),
  (date '2024-08-12', '香氛+擴香機運費', 2137, 'ops_supplies'),
  (date '2024-08-12', '鍋具+糖桶+冷水壺', 1700, 'ops_supplies'),
  (date '2024-08-20', '廚房用具', 620, 'ops_supplies'),
  (date '2024-08-23', '廚房用具', 290, 'ops_supplies'),
  (date '2024-09-19', '廚房用具', 486, 'ops_supplies'),
  (date '2024-09-19', '廚房用具', 577, 'ops_supplies'),
  (date '2024-09-19', '廚房用具', 698, 'ops_supplies'),
  (date '2024-09-19', '廚房用具', 442, 'ops_supplies'),
  (date '2024-09-19', '廚房用具', 904, 'ops_supplies'),
  (date '2024-09-19', '廚房用具', 1128, 'ops_supplies'),
  (date '2024-10-11', '保溫杯', 1200, 'ops_supplies'),
  (date '2024-10-19', '廚房用具', 316, 'ops_supplies'),
  (date '2024-11-19', '廚房用具', 1615, 'ops_supplies'),
  (date '2024-11-19', '廚房用具', 747, 'ops_supplies'),
  (date '2024-12-18', '雪平鍋、湯匙', 448, 'ops_supplies'),
  (date '2025-02-28', '濾網', 79, 'ops_supplies'),
  (date '2025-02-28', '濾網', 45, 'ops_supplies'),
  (date '2024-06-24', '備用麻將2組', 2604, 'ops_tiles'),
  (date '2024-06-24', '牌尺17組', 1785, 'ops_tiles'),
  (date '2024-06-24', '籌碼卡8000張', 4874, 'ops_tiles'),
  (date '2024-06-24', '坐墊樣品2個', 457, 'ops_tiles'),
  (date '2024-06-24', '籌碼卡運費', 1023, 'ops_tiles'),
  (date '2024-08-12', '坐墊13個', 2910, 'ops_tiles'),
  (date '2024-08-12', '風骰16個(含運)', 1328, 'ops_tiles')
  ) as v(d, n, amt, c)
 where e.source = 'import' and e.store_id = '22222222-2222-2222-2222-222222222222' and e.kind = 'capex' and e.deleted_at is null
   and e.entry_date = v.d and e.note = v.n and e.amount = v.amt;

-- 驗證（單一 SELECT，不用 raise）。期望值的算式寫在每一格裡
with k as (select * from public._fin_asset_calc('11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222',
                                                (now() at time zone 'Asia/Taipei')::date)),
a as (select a.*, k.cost, k.monthly, k.accum, k.book from fin_assets a join k on k.asset_id = a.id),
n as (select ((extract(year from (now() at time zone 'Asia/Taipei')) - 2024) * 12
              + extract(month from (now() at time zone 'Asia/Taipei')) - 8 + 1)::int as m),   -- 2024/08 起到這個月共幾個月
p as (select sum((x->>'dep')::bigint) as dep
        from jsonb_array_elements(public._fin_pnl_core('11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222')) x)
select concat_ws(E'\n',
  (select case when c.relrowsecurity and not exists (select 1 from pg_policies where tablename = 'fin_assets') then '✅' else '🔴' end
          || ' fin_assets 開了 RLS、0 policy（只有函式進得去）' from pg_class c where c.oid = 'public.fin_assets'::regclass),
  (select case when count(*) = 33 and count(*) filter (where treatment = 'depreciate') = 4 and count(*) filter (where status = 'disposed') = 1
               then '✅' else '🔴' end
          || ' 財產 ' || count(*) || ' 項：照年數攤 ' || count(*) filter (where treatment = 'depreciate')
          || '、費用化列管 ' || count(*) filter (where treatment = 'expensed') || '、已報廢 ' || count(*) filter (where status = 'disposed')
          || '（期望 33：4 ＋ 29，報廢 1）' from a),
  (select case when sum(cost) filter (where treatment = 'depreciate') = 3199165 and sum(cost) filter (where treatment = 'expensed') = 311712
               then '✅' else '🔴' end
          || ' 成本：照年數攤 ' || sum(cost) filter (where treatment = 'depreciate') || '（期望 3199165）、費用化列管 '
          || sum(cost) filter (where treatment = 'expensed') || '（期望 311712）' from a),
  (select case when count(*) filter (where asset_id is not null) = 46 and count(*) filter (where kind = 'capex') = 47
                and count(*) filter (where kind = 'expense') = 1055 then '✅' else '🔴' end
          || ' 匯入的付款：連到財產 ' || count(*) filter (where asset_id is not null) || '（期望 46）、開店投資剩 '
          || count(*) filter (where kind = 'capex') || '（期望 47 ＝ 46 ＋ 押金 1）、每月費用 '
          || count(*) filter (where kind = 'expense') || '（期望 1055 ＝ 1023 ＋ 改列 32）'
     from fin_entries where source = 'import' and store_id = '22222222-2222-2222-2222-222222222222' and deleted_at is null),
  (select case when count(*) = 0 then '✅' else '🔴' end || ' 自由店還沒列冊的開店投資（押金除外）' || count(*) || ' 筆（期望 0）'
     from fin_entries e join fin_categories c on c.code = e.category_code
    where e.store_id = '22222222-2222-2222-2222-222222222222' and e.kind = 'capex' and e.deleted_at is null
      and e.asset_id is null and c.parent_code <> 'cg_deposit'),
  (select case when sum(monthly) filter (where treatment = 'depreciate') = 44433
                and sum(accum) filter (where treatment = 'depreciate') = 44433 * (select m from n)
               then '✅' else '🔴' end
          || ' 折舊：每月 ' || sum(monthly) filter (where treatment = 'depreciate') || '（期望 44433）、累計 '
          || sum(accum) filter (where treatment = 'depreciate') || '（另算：44433 × ' || (select m from n) || ' 個月 ＝ '
          || 44433 * (select m from n) || '）、帳面 ' || sum(book) filter (where treatment = 'depreciate') from a),
  (select case when p.dep = (select sum(accum) from a where treatment = 'depreciate') + 311712 then '✅' else '🔴' end
          || ' 每月損益的折舊與攤提加總 ' || p.dep || ' ＝ 清冊累計折舊 ＋ 費用化列管 311712（兩支函式算出同一個數字）' from p),
  (select case when count(*) = 4 and bool_and(has_function_privilege('authenticated', p.oid, 'execute'))
                and not bool_or(has_function_privilege('anon', p.oid, 'execute')) then '✅' else '🔴' end
          || ' 後台 4 支：登入的人叫得動、沒登入的叫不動（' || count(*) || ' 支）'
     from pg_proc p where p.pronamespace = 'public'::regnamespace
      and p.proname in ('admin_fin_assets_tx', 'admin_fin_asset_save_tx', 'admin_fin_asset_status_tx', 'admin_fin_asset_delete_tx')),
  (select case when pg_get_functiondef('public.admin_fin_delete_entry_tx(uuid)'::regprocedure) like '%in_asset%' then '✅' else '🔴' end
          || ' 開店投資刪付款前會先檢查有沒有掛在財產底下'),
  (select case when (select code || ' ' || status || ' ' || coalesce(disposed_on::text, '日期不確定') from fin_assets
                      where code = 'S01-LV-028' and deleted_at is null) = 'S01-LV-028 disposed 日期不確定'
               then '✅' else '🔴' end || ' 報廢的氣炸鍋 S01-LV-028：已報廢、日期不確定')
) as "驗證";
