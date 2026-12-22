/* ============================================================
   合約與到期：店租約、保險、加盟約、證照與安檢、電信約
   2026-12-22 · 使用者看過預覽說「推」

   ── 為什麼 ──────────────────────────────────────────
   有到期日、漏掉會出事的東西（店租到期、保單斷保、消防申報逾期）現在沒有任何地方記，
   帳上只看得到每個月付多少錢，看不到哪天到期。

   ── 怎麼放 ──────────────────────────────────────────
   contracts        一份合約（保單、證照）一列，store_id 空的＝總部
   contract_terms   歷次期限：登記續約時，把原本那一期的起訖與金額留一列
   contract_files   附上的 PDF、照片（檔案在不公開的 asset-files，路徑 <機構>/contracts/<合約>/<檔名>）

   🔴 不記帳：錢照舊在每月費用、訂閱登記，這裡的金額只給人對照，損益不讀它
   🔴「哪天之前要處理」只有一個答案：contracts.due_on ＝ 到期日 −「提前幾天通知」，資料庫自己算，
      合約頁與首頁「要處理的事」讀同一格
   · 刪除是標記（deleted_at）不是真的刪 —— 刪檔案的權限要靠合約那一列認得是哪個機構的
   · 三張表 RLS 開、0 policy；六支函式只給登入的人，總部與執行長才做得了事
   · admin_home_tx 照 12-22 線上那一版整支重建，只多 todo.contracts 一個鍵；簽名不變、授權不會掉
   ============================================================ */

create table public.contracts (
  id          uuid primary key default gen_random_uuid(),
  org_id      uuid not null references public.orgs(id),
  store_id    uuid references public.stores(id),
  kind        text not null check (kind in ('lease', 'insurance', 'franchise', 'permit', 'telecom', 'other')),
  name        text not null check (char_length(name) between 1 and 60),
  party       text check (char_length(party) <= 60),
  start_on    date,
  end_on      date,
  notice_days int check (notice_days between 0 and 365),
  due_on      date generated always as (end_on - coalesce(notice_days, 0)) stored,
  amount      bigint check (amount > 0),
  per         text not null default 'month' check (per in ('month', 'year', 'once')),
  deposit     bigint check (deposit > 0),
  owner_staff_id uuid references public.staff(id),
  note        text check (char_length(note) <= 200),
  is_active   boolean not null default true,
  created_by_staff_id uuid references public.staff(id),
  updated_by_staff_id uuid references public.staff(id),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  deleted_at  timestamptz,
  constraint contracts_dates_check  check (end_on >= start_on),
  constraint contracts_notice_check check (notice_days is null or end_on is not null)
);
create index idx_contracts_org on public.contracts (org_id) where deleted_at is null;
comment on table  public.contracts is '合約與到期：有到期日、漏掉會出事的約、保單與證照。不記帳，金額只供對照';
comment on column public.contracts.due_on is '哪天之前要處理＝到期日往前推「提前幾天通知」；合約頁與首頁提醒都讀這一格';
comment on column public.contracts.store_id is '空的＝總部';

create table public.contract_terms (
  id          uuid primary key default gen_random_uuid(),
  org_id      uuid not null references public.orgs(id),
  contract_id uuid not null references public.contracts(id),
  start_on    date,
  end_on      date not null,
  amount      bigint,
  per         text not null,
  created_by_staff_id uuid references public.staff(id),
  created_at  timestamptz not null default now()
);
create index idx_contract_terms on public.contract_terms (contract_id);
comment on table public.contract_terms is '合約的歷次期限：登記續約那一刻，原本那一期留在這裡';

create table public.contract_files (
  id          uuid primary key default gen_random_uuid(),
  org_id      uuid not null references public.orgs(id),
  contract_id uuid not null references public.contracts(id),
  path        text not null unique,
  name        text not null,
  created_by_staff_id uuid references public.staff(id),
  created_at  timestamptz not null default now(),
  deleted_at  timestamptz
);
create index idx_contract_files on public.contract_files (contract_id) where deleted_at is null;
comment on table public.contract_files is '合約附的 PDF 或照片；檔案本身在不公開的 asset-files';

alter table public.contracts      enable row level security;
alter table public.contract_terms enable row level security;
alter table public.contract_files enable row level security;
revoke all on public.contracts, public.contract_terms, public.contract_files from public, anon, authenticated;

/* ── 讀整頁 ── */
create or replace function public.admin_contracts_tx()
 returns jsonb language plpgsql stable security definer set search_path to 'public'
as $function$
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
    'items', (select coalesce(jsonb_agg(jsonb_build_object(
                'id', c.id, 'kind', c.kind, 'name', c.name, 'party', c.party, 'store_id', c.store_id,
                'start_on', c.start_on, 'end_on', c.end_on, 'notice_days', c.notice_days,
                'amount', c.amount, 'per', c.per, 'deposit', c.deposit, 'owner_id', c.owner_staff_id, 'note', c.note, 'active', c.is_active,
                'due_on', c.due_on, 'left', c.due_on - v_today, 'end_left', c.end_on - v_today,
                'files', (select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'path', x.path, 'name', x.name) order by x.created_at), '[]'::jsonb)
                            from contract_files x where x.contract_id = c.id and x.deleted_at is null),
                'terms', (select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'start_on', x.start_on, 'end_on', x.end_on, 'amount', x.amount, 'per', x.per) order by x.end_on desc), '[]'::jsonb)
                            from contract_terms x where x.contract_id = c.id)
              ) order by c.due_on nulls last, c.name), '[]'::jsonb)
                from contracts c where c.org_id = v_org and c.deleted_at is null));
end $function$;

/* ── 新增、修改 ── */
create or replace function public.admin_contract_save_tx(p_id uuid, p_data jsonb)
 returns jsonb language plpgsql security definer set search_path to 'public'
as $function$
declare
  v_org     uuid := public.current_org_id();
  v_staff   uuid := (select staff_id from public.current_staff());
  v_name    text := btrim(coalesce(p_data->>'name', ''));
  v_kind    text := p_data->>'kind';
  v_per     text := coalesce(nullif(p_data->>'per', ''), 'month');
  v_store   uuid := nullif(p_data->>'store_id', '')::uuid;
  v_owner   uuid := nullif(p_data->>'owner_id', '')::uuid;
  v_start   date := nullif(p_data->>'start_on', '')::date;
  v_end     date := nullif(p_data->>'end_on', '')::date;
  v_notice  int  := nullif(p_data->>'notice_days', '')::int;
  v_amount  bigint := round(nullif(p_data->>'amount', '')::numeric)::bigint;
  v_deposit bigint := round(nullif(p_data->>'deposit', '')::numeric)::bigint;
  v_active  boolean := coalesce((p_data->>'active')::boolean, true);
  v_id      uuid;
begin
  if not coalesce(public.can('finance.write'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長可以改合約');
  end if;
  if v_name = '' then return jsonb_build_object('ok', false, 'reason', 'no_name', 'message', '名稱要填'); end if;
  if v_kind is null or v_kind not in ('lease', 'insurance', 'franchise', 'permit', 'telecom', 'other') then
    return jsonb_build_object('ok', false, 'reason', 'bad_kind', 'message', '請選種類'); end if;
  if v_per not in ('month', 'year', 'once') then return jsonb_build_object('ok', false, 'reason', 'bad_per', 'message', '請選多久付一次'); end if;
  if v_end < v_start then return jsonb_build_object('ok', false, 'reason', 'bad_dates', 'message', '到期日要在開始日之後'); end if;
  if v_notice not between 0 and 365 then return jsonb_build_object('ok', false, 'reason', 'bad_notice', 'message', '提前通知的天數要在 0 到 365 之間'); end if;
  if v_notice is not null and v_end is null then return jsonb_build_object('ok', false, 'reason', 'no_end', 'message', '要先填到期日，才算得出哪天要通知'); end if;
  if v_amount <= 0 or v_deposit <= 0 then return jsonb_build_object('ok', false, 'reason', 'bad_amount', 'message', '金額要大於 0，沒有就留空'); end if;
  if v_kind <> 'lease' then v_deposit := null; end if;   -- 押金只有租約有這一格
  if v_store is not null and not exists (select 1 from stores where id = v_store and org_id = v_org and deleted_at is null and not coalesce(is_virtual, false)) then
    return jsonb_build_object('ok', false, 'reason', 'bad_store', 'message', '找不到這間門市'); end if;
  if v_owner is not null and not exists (select 1 from staff where id = v_owner and org_id = v_org) then
    return jsonb_build_object('ok', false, 'reason', 'bad_owner', 'message', '找不到這位管理者'); end if;

  if p_id is null then
    insert into contracts (org_id, store_id, kind, name, party, start_on, end_on, notice_days, amount, per, deposit, owner_staff_id, note, is_active, created_by_staff_id, updated_by_staff_id)
    values (v_org, v_store, v_kind, left(v_name, 60), left(nullif(btrim(p_data->>'party'), ''), 60), v_start, v_end, v_notice, v_amount, v_per, v_deposit, v_owner,
            left(nullif(btrim(p_data->>'note'), ''), 200), v_active, v_staff, v_staff)
    returning id into v_id;
  else
    update contracts set store_id = v_store, kind = v_kind, name = left(v_name, 60), party = left(nullif(btrim(p_data->>'party'), ''), 60),
           start_on = v_start, end_on = v_end, notice_days = v_notice, amount = v_amount, per = v_per, deposit = v_deposit, owner_staff_id = v_owner,
           note = left(nullif(btrim(p_data->>'note'), ''), 200), is_active = v_active, updated_by_staff_id = v_staff, updated_at = now()
     where id = p_id and org_id = v_org and deleted_at is null
    returning id into v_id;
    if v_id is null then return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這份合約，請重新整理'); end if;
  end if;
  return jsonb_build_object('ok', true, 'id', v_id);
end $function$;

/* ── 登記續約：原本那一期留在歷次期限，合約換成新的起訖與金額 ── */
create or replace function public.admin_contract_renew_tx(p_id uuid, p_data jsonb)
 returns jsonb language plpgsql security definer set search_path to 'public'
as $function$
declare
  v_org    uuid := public.current_org_id();
  v_staff  uuid := (select staff_id from public.current_staff());
  v_start  date := nullif(p_data->>'start_on', '')::date;
  v_end    date := nullif(p_data->>'end_on', '')::date;
  v_amount bigint := round(nullif(p_data->>'amount', '')::numeric)::bigint;
  o contracts%rowtype;
begin
  if not coalesce(public.can('finance.write'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長可以登記續約');
  end if;
  select * into o from contracts where id = p_id and org_id = v_org and deleted_at is null for update;
  if not found then return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這份合約，請重新整理'); end if;
  if o.end_on is null then return jsonb_build_object('ok', false, 'reason', 'no_end', 'message', '這份合約還沒填到期日，直接填上就好'); end if;
  if v_start is null or v_end is null then return jsonb_build_object('ok', false, 'reason', 'no_dates', 'message', '開始日和到期日都要填'); end if;
  if v_end < v_start then return jsonb_build_object('ok', false, 'reason', 'bad_dates', 'message', '到期日要在開始日之後'); end if;
  -- 按兩下、兩個人同時按：第二次的到期日不會比現在的晚 ⇒ 擋下，不會多留一期
  if v_end <= o.end_on then return jsonb_build_object('ok', false, 'reason', 'not_later', 'message', '新的到期日要比原本的晚'); end if;
  if v_amount <= 0 then return jsonb_build_object('ok', false, 'reason', 'bad_amount', 'message', '金額要大於 0，沒有就留空'); end if;
  insert into contract_terms (org_id, contract_id, start_on, end_on, amount, per, created_by_staff_id)
  values (v_org, o.id, o.start_on, o.end_on, o.amount, o.per, v_staff);
  update contracts set start_on = v_start, end_on = v_end, amount = v_amount, is_active = true, updated_by_staff_id = v_staff, updated_at = now() where id = o.id;
  return jsonb_build_object('ok', true, 'id', o.id);
end $function$;

/* ── 刪除（標記）：回傳檔案路徑，前端接著把檔案真的刪掉 ── */
create or replace function public.admin_contract_delete_tx(p_id uuid)
 returns jsonb language plpgsql security definer set search_path to 'public'
as $function$
declare
  v_org   uuid := public.current_org_id();
  v_staff uuid := (select staff_id from public.current_staff());
  v_paths jsonb;
begin
  if not coalesce(public.can('finance.write'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長可以刪除合約');
  end if;
  update contracts set deleted_at = now(), updated_by_staff_id = v_staff, updated_at = now() where id = p_id and org_id = v_org and deleted_at is null;
  if not found then return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這份合約，可能已經刪掉了'); end if;
  with gone as (update contract_files set deleted_at = now() where contract_id = p_id and deleted_at is null returning path)
  select coalesce(jsonb_agg(path), '[]'::jsonb) into v_paths from gone;
  return jsonb_build_object('ok', true, 'paths', v_paths);
end $function$;

/* ── 檔案 ── */
create or replace function public.admin_contract_file_add_tx(p_id uuid, p_path text, p_name text)
 returns jsonb language plpgsql security definer set search_path to 'public'
as $function$
declare v_org uuid := public.current_org_id(); v_id uuid;
begin
  if not coalesce(public.can('finance.write'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長可以附檔案');
  end if;
  if not exists (select 1 from contracts where id = p_id and org_id = v_org and deleted_at is null) then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這份合約，請重新整理');
  end if;
  if p_path is null or p_path not like v_org::text || '/contracts/' || p_id::text || '/%' then
    return jsonb_build_object('ok', false, 'reason', 'bad_path', 'message', '檔案位置不對，請重新上傳');
  end if;
  insert into contract_files (org_id, contract_id, path, name, created_by_staff_id)
  values (v_org, p_id, p_path, left(coalesce(nullif(btrim(p_name), ''), '合約'), 200), (select staff_id from public.current_staff()))
  returning id into v_id;
  return jsonb_build_object('ok', true, 'id', v_id);
end $function$;

create or replace function public.admin_contract_file_delete_tx(p_file uuid)
 returns jsonb language plpgsql security definer set search_path to 'public'
as $function$
declare v_path text;
begin
  if not coalesce(public.can('finance.write'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長可以刪除檔案');
  end if;
  update contract_files set deleted_at = now() where id = p_file and org_id = public.current_org_id() and deleted_at is null returning path into v_path;
  if v_path is null then return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這個檔案，可能已經刪掉了'); end if;
  return jsonb_build_object('ok', true, 'path', v_path);
end $function$;

revoke execute on function public.admin_contracts_tx(), public.admin_contract_save_tx(uuid, jsonb), public.admin_contract_renew_tx(uuid, jsonb),
  public.admin_contract_delete_tx(uuid), public.admin_contract_file_add_tx(uuid, text, text), public.admin_contract_file_delete_tx(uuid) from public, anon;
grant  execute on function public.admin_contracts_tx(), public.admin_contract_save_tx(uuid, jsonb), public.admin_contract_renew_tx(uuid, jsonb),
  public.admin_contract_delete_tx(uuid), public.admin_contract_file_add_tx(uuid, text, text), public.admin_contract_file_delete_tx(uuid) to authenticated;

/* ── 檔案空間的門：多認一種路徑，前面幾條照線上原樣 ── */
create or replace function public._asset_file_ok(p_name text, p_write boolean)
 returns boolean
 language sql
 stable security definer
 set search_path to 'public'
as $function$
  select split_part(p_name, '/', 1) = public.current_org_id()::text
     and (
       ( exists (select 1 from public.fin_assets a
                  where a.id::text = split_part(p_name, '/', 2) and a.org_id = public.current_org_id())
         and (
           -- 總部：照舊
           public.can(case when p_write then 'finance.write' else 'finance.read' end)
           -- 🆕 12-09 店員：回報照片（<機構>/<財產>/report/<檔名>），看得到這項財產就能傳、能看
           or (split_part(p_name, '/', 3) = 'report' and split_part(p_name, '/', 4) <> ''
               and public._asset_scan_ok(split_part(p_name, '/', 2)))
           -- 🆕 12-09 店員：只能看這項財產登記成「照片」的檔（憑證、保固書不給）
           or (not p_write and public._asset_scan_ok(split_part(p_name, '/', 2))
               and exists (select 1 from public.fin_asset_files f
                            where f.path = p_name and f.kind = 'photo' and f.deleted_at is null))))
       -- 🆕 12-20 訂閱扣款的帳單：<機構>/subs/<扣款>/<檔名>，有財務權限才能傳、能看
       or ( split_part(p_name, '/', 2) = 'subs' and split_part(p_name, '/', 4) <> ''
            and exists (select 1 from public.sub_charges c
                         where c.id::text = split_part(p_name, '/', 3) and c.org_id = public.current_org_id())
            and public.can(case when p_write then 'finance.write' else 'finance.read' end))
       -- 🆕 12-22 合約檔案：<機構>/contracts/<合約>/<檔名>，有財務權限才能傳、能看
       --    不看 deleted_at：刪掉合約之後，前端才接著來刪檔案
       or ( split_part(p_name, '/', 2) = 'contracts' and split_part(p_name, '/', 4) <> ''
            and exists (select 1 from public.contracts k
                         where k.id::text = split_part(p_name, '/', 3) and k.org_id = public.current_org_id())
            and public.can(case when p_write then 'finance.write' else 'finance.read' end))
     )
$function$;

/* ── 首頁「要處理的事」：多 todo.contracts ── */
create or replace function public.admin_home_tx(p_store uuid default null::uuid, p_cmp text default 'week'::text)
 returns jsonb
 language plpgsql
 stable security definer
 set search_path to 'public'
as $function$
declare
  v_org    uuid := public.current_org_id();
  v_live   timestamptz;
  v_d      date := public._biz_date(now());
  v_start  timestamptz := (public._biz_date(now()) + time '06:00') at time zone 'Asia/Taipei';
  v_off    interval := now() - ((public._biz_date(now()) + time '06:00') at time zone 'Asia/Taipei');
  v_cmp    text := case when p_cmp in ('yday', 'week', 'year') then p_cmp else 'week' end;
  v_cd     date;
  v_cstart timestamptz;
  v_has    boolean;
  v_stores uuid[];
begin
  if not public.can('ops.read') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部看得到首頁的數字');
  end if;
  v_live := (select g.live_from from orgs g where g.id = v_org);
  v_cd := v_d - case v_cmp when 'yday' then 1 when 'year' then 364 else 7 end;
  v_cstart := (v_cd + time '06:00') at time zone 'Asia/Taipei';

  select array_agg(s.id) into v_stores
    from stores s
   where s.org_id = v_org and s.deleted_at is null and not coalesce(s.is_virtual, false)
     and (p_store is null or s.id = p_store);

  -- 比較日有沒有資料：這幾間店在那一天結束之前就開始用 MIGI 開桌了
  v_has := exists (select 1 from table_sessions ts
                    where ts.store_id = any(v_stores) and ts.deleted_at is null
                      and ts.started_at < v_cstart + interval '1 day');

  return jsonb_build_object(
    'ok', true,
    'day', v_d,
    'now', now(),
    'rev_live', v_live is not null and v_live <= now(),
    'cmp', jsonb_build_object('key', v_cmp, 'day', v_cd, 'has_data', v_has),
    'today', public._home_window(v_org, p_store, v_start, now()),
    'base', case when v_has then public._home_window(v_org, p_store, v_cstart, v_cstart + v_off) end,
    -- 每小時營收累計：今天到現在、比較日一整天；營收還沒開始算（上線日）就不給
    'chart', case when v_live is not null and v_live <= now() then jsonb_build_object(
        'hours', round(extract(epoch from v_off) / 3600.0, 2),
        'today', (select jsonb_agg(coalesce((select sum(o.payable) from orders o join members m on m.id = o.member_id
                                              where o.store_id = any(v_stores) and o.status = 'paid' and o.deleted_at is null
                                                and not m.is_test and o.paid_at >= greatest(v_start, v_live)
                                                and o.paid_at < least(v_start + make_interval(hours => h), now())), 0) order by h)
                    from generate_series(0, ceil(extract(epoch from v_off) / 3600.0)::int) h),
        'base', case when v_has then (
                  select jsonb_agg(coalesce((select sum(o.payable) from orders o join members m on m.id = o.member_id
                                              where o.store_id = any(v_stores) and o.status = 'paid' and o.deleted_at is null
                                                and not m.is_test and o.paid_at >= greatest(v_cstart, v_live)
                                                and o.paid_at < v_cstart + make_interval(hours => h)), 0) order by h)
                    from generate_series(0, 24) h) end) end,
    'todo', jsonb_build_object(
      'payables', (select jsonb_build_object('n', count(*), 'amount', coalesce(sum(b.amount), 0),
                            'late', count(*) filter (where b.due_on < (now() at time zone 'Asia/Taipei')::date),
                            'store', (array_agg(b.store_id order by b.due_on))[1])
                     from inv_bills b where b.store_id = any(v_stores) and b.status = 'open'
                      and b.due_on <= (now() at time zone 'Asia/Taipei')::date + 3),
      -- 2026-12-16 訂閱快扣款或快到取消期限（總部的一律看得到，門市的跟著上方選的店）
      'subs', (select jsonb_build_object('n', count(*), 'first', (array_agg(x.name || ' ' || x.notice order by x.due))[1])
                 from (select b.name, least(b.next_on, b.cancel_by) as due,
                              public._sub_notice(b.cycle, b.next_on, b.cancel_by, (now() at time zone 'Asia/Taipei')::date) as notice
                         from subscriptions b
                        where b.org_id = v_org and b.is_active and (b.store_id is null or b.store_id = any(v_stores))) x
                where x.notice is not null),
      -- 🆕 2026-12-22 合約：已經過期，或 60 天內要通知對方、要到期的（總部的一律看得到，門市的跟著上方選的店）
      'contracts', (select jsonb_build_object('n', count(*),
                             'late', count(*) filter (where c.end_on < (now() at time zone 'Asia/Taipei')::date),
                             'first', (array_agg(c.name order by c.due_on))[1],
                             'first_on', min(c.due_on))
                      from contracts c
                     where c.org_id = v_org and c.deleted_at is null and c.is_active and (c.store_id is null or c.store_id = any(v_stores))
                       and c.due_on <= (now() at time zone 'Asia/Taipei')::date + 60),
      'reviews', (select count(*) from member_reviews r
                   where r.org_id = v_org and r.reported_at is not null and r.removed_at is null),
      'queues', (select jsonb_build_object('n', count(*),
                          'oldest_min', round(extract(epoch from (now() - min(q.matched_at))) / 60.0))
                   from match_queues q
                  where q.store_id = any(v_stores) and q.status = 'matched'
                    and q.matched_at < now() - interval '10 minutes'),
      'unclosed', (select jsonb_build_object('n', count(*),
                            'oldest_min', round(extract(epoch from (now() - min(x.last_hand))) / 60.0))
                     from (select (select max(h.confirmed_at) from hands h
                                    where h.session_id = ts.id and h.status = 'confirmed') as last_hand
                             from table_sessions ts
                            where ts.store_id = any(v_stores) and ts.status = 'open' and ts.deleted_at is null
                              and public._session_scored(ts.id)) x
                    where x.last_hand < now() - interval '30 minutes'),
      /* 牌局中斷線的計分板（平板與客人手機一樣）：有人坐在一場還開著的牌局、記分的那台超過 10 分鐘沒回報。
         🔴 12-06 第一版連「沒在用的平板」也算 ⇒ 自由店四台平板 10～11 月就沒開了，首頁會永遠掛著「4 台」而沒有人處理。
            長期沒開的平板照舊在智慧計分板頁看 */
      'devices', (select count(*) from table_devices dv
                   where dv.is_active and dv.revoked_at is null
                     and (dv.last_seen_at is null or dv.last_seen_at < now() - interval '10 minutes')
                     and exists (select 1 from session_players sp join table_sessions ts on ts.id = sp.session_id
                                  where sp.device_id = dv.id and sp.left_at is null and ts.status = 'open'
                                    and ts.deleted_at is null and ts.store_id = any(v_stores))),
      /* 🆕 12-09 店員掃財產標籤回報、還沒處理的（算所屬門市）。點了開財產清冊 */
      'asset_reports', (select jsonb_build_object('n', count(*), 'assets', count(distinct r.asset_id),
                                'store', (array_agg(a.store_id order by r.created_at))[1])
                          from fin_asset_reports r join fin_assets a on a.id = r.asset_id
                         where r.org_id = v_org and r.status = 'open' and a.deleted_at is null
                           and a.store_id = any(v_stores)),
      /* 🆕 12-22 健康檢查與串接服務的紅燈：只數，判斷在那兩支（全公司一份，不分門市） */
      'health', (select jsonb_build_object(
                          'bad',  count(*) filter (where i->>'status' = 'bad'),
                          'warn', count(*) filter (where i->>'status' = 'warn'),
                          'first', (array_agg(i->>'title' order by (i->>'status') = 'warn') filter (where i->>'status' in ('bad', 'warn')))[1])
                   from jsonb_array_elements(public._health_checks() -> 'items') i),
      'integrations', (select jsonb_build_object(
                          'bad',  count(*) filter (where i->>'status' = 'bad'),
                          'warn', count(*) filter (where i->>'status' = 'warn'),
                          'first', (array_agg(i->>'title' order by (i->>'status') = 'warn') filter (where i->>'status' in ('bad', 'warn')))[1])
                   from jsonb_array_elements(public._integration_checks() -> 'items') i)),
    'live', jsonb_build_object(
      'open_tables', (select count(distinct ts.table_id) from table_sessions ts
                       where ts.store_id = any(v_stores) and ts.status = 'open' and ts.deleted_at is null),
      'tables', (select count(*) from tables t
                  where t.store_id = any(v_stores) and t.is_active and t.deleted_at is null),
      'waiting', (select count(*) from match_queue_players p
                    join match_queues q on q.id = p.queue_id join members m on m.id = p.member_id
                   where q.store_id = any(v_stores) and q.status = 'waiting' and p.left_at is null and not m.is_test)));
end $function$;

/* ── 驗證（單一 SELECT）── */
select
  case when (select count(*) from pg_class where relname in ('contracts', 'contract_terms', 'contract_files') and relnamespace = 'public'::regnamespace and relrowsecurity) = 3
        and (select count(*) from pg_policies where schemaname = 'public' and tablename in ('contracts', 'contract_terms', 'contract_files')) = 0
       then '✅' else '🔴' end || ' ① 三張表都開了 RLS、沒有開任何直接讀寫的門' || E'\n' ||
  case when not exists (select 1 from unnest(array['contracts', 'contract_terms', 'contract_files']) t, unnest(array['anon', 'authenticated']) r
                         where has_table_privilege(r, 'public.' || t, 'select,insert,update,delete'))
       then '✅' else '🔴' end || ' ② 前端不能直接碰這三張表' || E'\n' ||
  (select case when count(*) = 6 and bool_and(p.prosecdef) and bool_and(has_function_privilege('authenticated', p.oid, 'execute')) and not bool_or(has_function_privilege('anon', p.oid, 'execute'))
               then '✅' else '🔴' end || ' ③ 六支函式：登入的人叫得動、沒登入叫不動（' || count(*) || ' 支）'
     from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname like 'admin\_contract%') || E'\n' ||
  case when (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname in ('admin_home_tx', '_asset_file_ok')) = 2
        and has_function_privilege('authenticated', 'public.admin_home_tx(uuid, text)', 'execute')
        and has_function_privilege('authenticated', 'public._asset_file_ok(text, boolean)', 'execute')
       then '✅' else '🔴' end || ' ④ 首頁與檔案空間那兩支各只有一個版本，後台照舊叫得動' || E'\n' ||
  case when pg_get_functiondef('public.admin_home_tx'::regproc) ~ 'from contracts c' and pg_get_functiondef('public.admin_home_tx'::regproc) ~ '_integration_checks\(\)'
        and pg_get_functiondef('public._asset_file_ok'::regproc) ~ 'public\.contracts' and pg_get_functiondef('public._asset_file_ok'::regproc) ~ 'public\.sub_charges'
       then '✅' else '🔴' end || ' ⑤ 兩支都多了合約、原本的也還在' || E'\n' ||
  (select case when count(*) = 1 then '✅' else '🔴' end || ' ⑥「哪天之前要處理」是資料庫自己算的欄位'
     from information_schema.columns where table_schema = 'public' and table_name = 'contracts' and column_name = 'due_on' and is_generated = 'ALWAYS')
  as "驗證";
