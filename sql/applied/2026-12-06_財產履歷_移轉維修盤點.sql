/* ============================================================
   財產履歷：移轉、維修、盤點（2026-12-06 使用者：「都要做」→ 看過預覽「可以寫」）
   在 Supabase Dashboard 的 SQL Editor 整份貼上執行一次。

   ── 做了什麼 ──
   ① fin_asset_counts：一次盤點（哪一天、哪間所屬門市的財產、在哪個地點盤的）
   ② fin_asset_events：財產履歷，一件事一列（移轉／維修／盤點結果）
   ③ 四支新函式（總部才能用，finance.write）：
      admin_fin_asset_move_tx         移轉：換存放地點、細部位置、保管人，財產卡現況跟著改
      admin_fin_asset_repair_tx       登記維修：可以順便在每月費用記一筆修繕費（ops_repair）
      admin_fin_asset_event_delete_tx 刪一筆履歷；維修順便記的修繕費一起刪；移轉刪了不會把財產搬回去
      admin_fin_count_tx              完成一次盤點：那個地點使用中的財產要全部給結果，少一項就不收
   ④ admin_fin_assets_tx 多回：每項財產的 events（新的在上）、每個地點最近一次盤點 counts

   ── 規則 ──
   · 所屬門市（store_id，帳記在哪）不會因為移轉而改；移轉只換存放地點
   · 盤點的「不在／損壞」不會自動報廢 —— 查清楚了再到那一項改狀態
   · 盤點的筆數（在幾項、不在幾項）不存數字，從還沒刪掉的履歷算；刪一筆盤點結果，上次盤點的數字跟著變
   · 維修順便記的修繕費記在財產的所屬門市；在每月費用把那筆刪掉的話，履歷就不再顯示「已同時登記修繕費」

   ── 權限 ──
   兩張表 RLS 開、0 policy（只有 DEFINER 函式進得去），前端不給任何表權限（預設本來就全關，硬規則 2.7）
   四支函式只給 authenticated，函式裡再問 can('finance.write')
   ============================================================ */

-- ── ① 盤點 ──
create table if not exists public.fin_asset_counts (
  id                  uuid primary key default gen_random_uuid(),
  org_id              uuid not null references public.orgs(id),
  store_id            uuid not null references public.stores(id),   -- 盤的是哪間所屬門市的財產
  place_store_id      uuid references public.stores(id),            -- 在哪裡盤：門市
  place_id            uuid references public.places(id),            --          或倉庫、辦公室
  count_date          date not null,
  created_by_staff_id uuid references public.staff(id),
  created_at          timestamptz not null default now(),
  constraint fin_asset_counts_one_place check (num_nonnulls(place_store_id, place_id) = 1)
);
alter table public.fin_asset_counts enable row level security;
comment on table public.fin_asset_counts is '一次盤點（2026-12-06）。在幾項、不在幾項不存數字，從 fin_asset_events（kind = count）算';

-- ── ② 履歷 ──
create table if not exists public.fin_asset_events (
  id                  uuid primary key default gen_random_uuid(),
  org_id              uuid not null references public.orgs(id),
  asset_id            uuid not null references public.fin_assets(id),
  kind                text not null check (kind in ('move', 'repair', 'count')),
  event_date          date not null,
  -- 移轉：從哪裡到哪裡（門市或地點擇一）、移完的細部位置與保管人
  from_store_id       uuid references public.stores(id),
  from_place_id       uuid references public.places(id),
  to_store_id         uuid references public.stores(id),
  to_place_id         uuid references public.places(id),
  location            text check (char_length(location) <= 40),
  custodian           text check (char_length(custodian) <= 30),
  -- 維修
  vendor              text check (char_length(vendor) <= 60),
  content             text check (char_length(content) <= 200),
  amount              bigint check (amount is null or amount > 0),
  entry_id            uuid references public.fin_entries(id),       -- 順便記的修繕費
  -- 盤點
  count_id            uuid references public.fin_asset_counts(id),
  result              text check (result in ('found', 'missing', 'damaged')),
  note                text check (char_length(note) <= 200),
  created_by_staff_id uuid references public.staff(id),
  created_at          timestamptz not null default now(),
  deleted_at          timestamptz,
  constraint fin_asset_events_shape check (
    (kind = 'move'   and num_nonnulls(to_store_id, to_place_id) = 1)
 or (kind = 'repair' and content is not null)
 or (kind = 'count'  and count_id is not null and result is not null))
);
alter table public.fin_asset_events enable row level security;
create index if not exists ix_fin_asset_events_asset on public.fin_asset_events (asset_id, event_date desc) where deleted_at is null;
create index if not exists ix_fin_asset_events_count on public.fin_asset_events (count_id) where count_id is not null;
comment on table public.fin_asset_events is '財產履歷（2026-12-06）：移轉、維修、盤點結果，一件事一列';

revoke all on public.fin_asset_counts, public.fin_asset_events from public, anon, authenticated;

-- ── ③-1 移轉 ──
create or replace function public.admin_fin_asset_move_tx(p_id uuid, p_date date, p_place uuid, p_location text, p_custodian text, p_note text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_org   uuid := public.current_org_id();
  v_staff uuid := (select staff_id from public.current_staff());
  v_today date := (now() at time zone 'Asia/Taipei')::date;
  v_loc   text := nullif(btrim(coalesce(p_location, '')), '');
  v_cus   text := nullif(btrim(coalesce(p_custodian, '')), '');
  v_note  text := nullif(btrim(coalesce(p_note, '')), '');
  a       fin_assets%rowtype;
  v_fst   uuid;   -- 原本在哪間門市
  v_tst   uuid;   -- 移到哪間門市
  v_tpl   uuid;   -- 或移到哪個倉庫、辦公室
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以管理資產');
  end if;
  select * into a from fin_assets where id = p_id and org_id = v_org and deleted_at is null;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這項財產，可能已經被刪除');
  end if;
  if a.status <> 'in_use' then
    return jsonb_build_object('ok', false, 'reason', 'not_in_use', 'message', '已報廢或出售的財產不能移轉');
  end if;
  if p_date is null or p_date > v_today or p_date < a.acquired_on then
    return jsonb_build_object('ok', false, 'reason', 'bad_date', 'message', '日期要填，不能是未來，也不能早於取得日期');
  end if;
  if char_length(coalesce(v_loc, '')) > 40 or char_length(coalesce(v_cus, '')) > 30 or char_length(coalesce(v_note, '')) > 200 then
    return jsonb_build_object('ok', false, 'reason', 'too_long', 'message', '細部位置 40 字、保管人 30 字、原因 200 字以內');
  end if;
  -- 移到哪裡：門市（任何一間真的門市）或倉庫、辦公室（停用的不能新選）
  if exists (select 1 from stores s where s.id = p_place and s.org_id = v_org and s.deleted_at is null and not coalesce(s.is_virtual, false)) then
    v_tst := p_place;
  elsif exists (select 1 from places p where p.id = p_place and p.org_id = v_org and p.deleted_at is null and p.active) then
    v_tpl := p_place;
  else
    return jsonb_build_object('ok', false, 'reason', 'bad_place', 'message', '找不到這個地點，或它已經停用');
  end if;
  v_fst := case when a.place_id is null then coalesce(a.place_store_id, a.store_id) end;
  if v_tst is not distinct from v_fst and v_tpl is not distinct from a.place_id
     and v_loc is not distinct from a.location and v_cus is not distinct from a.custodian then
    return jsonb_build_object('ok', false, 'reason', 'unchanged', 'message', '地點、細部位置、保管人都沒有改');
  end if;

  insert into fin_asset_events (org_id, asset_id, kind, event_date, from_store_id, from_place_id, to_store_id, to_place_id,
                                location, custodian, note, created_by_staff_id)
  values (v_org, a.id, 'move', p_date, v_fst, a.place_id, v_tst, v_tpl, v_loc, v_cus, v_note, v_staff);
  update fin_assets
     set place_store_id = v_tst, place_id = v_tpl, location = v_loc, custodian = v_cus,
         updated_by_staff_id = v_staff, updated_at = now()
   where id = a.id;
  return jsonb_build_object('ok', true);
end $$;

-- ── ③-2 登記維修 ──
create or replace function public.admin_fin_asset_repair_tx(p_id uuid, p_date date, p_vendor text, p_content text, p_amount bigint, p_to_expense boolean)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_org   uuid := public.current_org_id();
  v_staff uuid := (select staff_id from public.current_staff());
  v_today date := (now() at time zone 'Asia/Taipei')::date;
  v_ven   text := nullif(btrim(coalesce(p_vendor, '')), '');
  v_con   text := nullif(btrim(coalesce(p_content, '')), '');
  a       fin_assets%rowtype;
  v_entry uuid;
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以管理資產');
  end if;
  select * into a from fin_assets where id = p_id and org_id = v_org and deleted_at is null;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這項財產，可能已經被刪除');
  end if;
  if p_date is null or p_date > v_today or p_date < a.acquired_on then
    return jsonb_build_object('ok', false, 'reason', 'bad_date', 'message', '日期要填，不能是未來，也不能早於取得日期');
  end if;
  if v_con is null then
    return jsonb_build_object('ok', false, 'reason', 'no_content', 'message', '修了什麼要填');
  end if;
  if char_length(v_con) > 200 or char_length(coalesce(v_ven, '')) > 60 then
    return jsonb_build_object('ok', false, 'reason', 'too_long', 'message', '修了什麼 200 字、廠商 60 字以內');
  end if;
  if p_amount is not null and p_amount <= 0 then
    return jsonb_build_object('ok', false, 'reason', 'bad_amount', 'message', '金額要大於 0；保固內免費就留空');
  end if;

  -- 順便在每月費用記一筆修繕費：記在財產的所屬門市，名稱寫「財產名稱維修：內容（廠商）」
  if coalesce(p_to_expense, false) and p_amount is not null then
    if not exists (select 1 from fin_categories where code = 'ops_repair' and kind = 'expense' and is_active) then
      return jsonb_build_object('ok', false, 'reason', 'no_category', 'message', '修繕費這個細項停用了，請先到管理分類打開，或不要勾「同時記一筆修繕費」');
    end if;
    insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note, source, created_by_staff_id, updated_by_staff_id)
    values (v_org, a.store_id, p_date, 'expense', 'ops_repair', p_amount,
            left(a.name || '維修：' || v_con || coalesce('（' || v_ven || '）', ''), 200), 'manual', v_staff, v_staff)
    returning id into v_entry;
  end if;

  insert into fin_asset_events (org_id, asset_id, kind, event_date, vendor, content, amount, entry_id, created_by_staff_id)
  values (v_org, a.id, 'repair', p_date, v_ven, v_con, p_amount, v_entry, v_staff);
  return jsonb_build_object('ok', true, 'entry_id', v_entry);
end $$;

-- ── ③-3 刪一筆履歷 ──
create or replace function public.admin_fin_asset_event_delete_tx(p_id uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_org   uuid := public.current_org_id();
  v_staff uuid := (select staff_id from public.current_staff());
  v_entry uuid;
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以管理資產');
  end if;
  update fin_asset_events set deleted_at = now()
   where id = p_id and org_id = v_org and deleted_at is null
  returning entry_id into v_entry;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這一筆，可能已經被刪除');
  end if;
  if v_entry is not null then
    update fin_entries set deleted_at = now(), updated_by_staff_id = v_staff, updated_at = now()
     where id = v_entry and deleted_at is null;
  end if;
  return jsonb_build_object('ok', true);
end $$;

-- ── ③-4 完成一次盤點 ──
create or replace function public.admin_fin_count_tx(p_store uuid, p_place uuid, p_date date, p_lines jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_org   uuid := public.current_org_id();
  v_staff uuid := (select staff_id from public.current_staff());
  v_today date := (now() at time zone 'Asia/Taipei')::date;
  v_pst   uuid;
  v_pl    uuid;
  v_need  int;
  v_ids   uuid[];
  v_id    uuid;
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以管理資產');
  end if;
  if not exists (select 1 from stores where id = p_store and org_id = v_org and deleted_at is null) then
    return jsonb_build_object('ok', false, 'reason', 'bad_store', 'message', '找不到這間門市');
  end if;
  if p_date is null or p_date > v_today or p_date < date '2015-01-01' then
    return jsonb_build_object('ok', false, 'reason', 'bad_date', 'message', '盤點日期不對：不能是未來');
  end if;
  if exists (select 1 from stores s where s.id = p_place and s.org_id = v_org and s.deleted_at is null) then
    v_pst := p_place;
  elsif exists (select 1 from places p where p.id = p_place and p.org_id = v_org and p.deleted_at is null) then
    v_pl := p_place;
  else
    return jsonb_build_object('ok', false, 'reason', 'bad_place', 'message', '找不到這個地點');
  end if;
  if p_lines is null or jsonb_typeof(p_lines) <> 'array' or jsonb_array_length(p_lines) = 0 then
    return jsonb_build_object('ok', false, 'reason', 'no_lines', 'message', '沒有任何一項的結果');
  end if;
  if exists (select 1 from jsonb_array_elements(p_lines) x
              where coalesce(x->>'result', '') not in ('found', 'missing', 'damaged')) then
    return jsonb_build_object('ok', false, 'reason', 'bad_result', 'message', '每一項都要選「在」「不在」或「損壞」');
  end if;

  -- 應該在這個地點的：這間所屬門市、使用中、存放在這裡（門市那一類：沒設存放地點的＝在所屬門市）
  select coalesce(array_agg(a.id), '{}') into v_ids from fin_assets a
   where a.org_id = v_org and a.store_id = p_store and a.deleted_at is null and a.status = 'in_use'
     and (case when v_pl is not null then a.place_id = v_pl
               else a.place_id is null and coalesce(a.place_store_id, a.store_id) = v_pst end);
  v_need := cardinality(v_ids);
  -- 每一項都要有、不能多、不能重複（清單在畫面打開後變過 ⇒ 請重新整理）
  if v_need = 0 or v_need <> jsonb_array_length(p_lines)
     or (select count(distinct (x->>'asset')) from jsonb_array_elements(p_lines) x) <> v_need
     or exists (select 1 from jsonb_array_elements(p_lines) x
                 where not (x->>'asset' = any (select unnest(v_ids)::text))) then
    return jsonb_build_object('ok', false, 'reason', 'list_changed',
      'message', '這個地點的財產跟畫面上的不一樣（有人剛移轉、新增或報廢），請重新整理再盤一次');
  end if;

  insert into fin_asset_counts (org_id, store_id, place_store_id, place_id, count_date, created_by_staff_id)
  values (v_org, p_store, v_pst, v_pl, p_date, v_staff)
  returning id into v_id;
  insert into fin_asset_events (org_id, asset_id, kind, event_date, count_id, result, note, created_by_staff_id)
  select v_org, (x->>'asset')::uuid, 'count', p_date, v_id, x->>'result', nullif(left(btrim(coalesce(x->>'note', '')), 200), ''), v_staff
    from jsonb_array_elements(p_lines) x;
  return jsonb_build_object('ok', true, 'id', v_id, 'n', v_need,
    'missing', (select count(*) from jsonb_array_elements(p_lines) x where x->>'result' = 'missing'),
    'damaged', (select count(*) from jsonb_array_elements(p_lines) x where x->>'result' = 'damaged'));
end $$;

revoke execute on function public.admin_fin_asset_move_tx(uuid, date, uuid, text, text, text) from public, anon;
revoke execute on function public.admin_fin_asset_repair_tx(uuid, date, text, text, bigint, boolean) from public, anon;
revoke execute on function public.admin_fin_asset_event_delete_tx(uuid) from public, anon;
revoke execute on function public.admin_fin_count_tx(uuid, uuid, date, jsonb) from public, anon;
grant execute on function public.admin_fin_asset_move_tx(uuid, date, uuid, text, text, text) to authenticated;
grant execute on function public.admin_fin_asset_repair_tx(uuid, date, text, text, bigint, boolean) to authenticated;
grant execute on function public.admin_fin_asset_event_delete_tx(uuid) to authenticated;
grant execute on function public.admin_fin_count_tx(uuid, uuid, date, jsonb) to authenticated;

-- ── ④ 資產清冊多回履歷與上次盤點（簽名沒變，create or replace 不會丟授權）──
create or replace function public.admin_fin_assets_tx(p_store uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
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
    -- 存放地點的選項：門市＋倉庫＋辦公室（停用的也回，前端只在「它原本就在那裡」時才列出來）
    'places', (
      select coalesce(jsonb_agg(x order by x.ord, x.code, x.name), '[]'::jsonb) from (
        select 0 as ord, s.code, s.id, 'store' as kind, s.name, coalesce(s.is_active, true) as active
          from stores s where s.org_id = v_org and s.deleted_at is null and not coalesce(s.is_virtual, false)
        union all
        select case p.kind when 'warehouse' then 1 when 'office' then 2 else 3 end, null, p.id, p.kind, p.name, p.active
          from places p where p.org_id = v_org and p.deleted_at is null
      ) x),
    'assets', (
      select coalesce(jsonb_agg(jsonb_build_object(
               'id', a.id, 'code', a.code, 'name', a.name, 'spec', a.spec, 'qty', a.qty, 'unit', a.unit,
               'account', a.account, 'treatment', a.treatment, 'acquired_on', a.acquired_on, 'in_service_on', a.in_service_on,
               'useful_years', a.useful_years, 'status', a.status, 'disposed_on', a.disposed_on, 'disposal_note', a.disposal_note,
               'location', a.location, 'note', a.note,
               'place_id', coalesce(a.place_id, a.place_store_id, a.store_id),
               'place_name', coalesce(pl.name, ps.name),
               'supplier', a.supplier, 'brand_model', a.brand_model, 'serial_no', a.serial_no, 'warranty_until', a.warranty_until,
               'invoice_no', a.invoice_no, 'custodian', a.custodian, 'tag_no', a.tag_no,
               'cost', k.cost, 'residual', k.residual, 'monthly', k.monthly, 'months', k.months, 'accum', k.accum, 'book', k.book,
               'pays', (select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'date', e.entry_date, 'note', e.note,
                                                                     'amount', e.amount, 'code', e.category_code)
                                                  order by e.entry_date, e.amount desc), '[]'::jsonb)
                          from fin_entries e where e.asset_id = a.id and e.deleted_at is null),
               -- 履歷（2026-12-06）：新的在上面；維修順便記的修繕費被刪掉的話 entry_id 回 null
               'events', (select coalesce(jsonb_agg(jsonb_build_object(
                                   'id', v.id, 'kind', v.kind, 'date', v.event_date,
                                   'from_name', coalesce(fp.name, fs.name), 'to_name', coalesce(tp.name, ts.name),
                                   'location', v.location, 'custodian', v.custodian,
                                   'vendor', v.vendor, 'content', v.content, 'amount', v.amount,
                                   'entry_id', case when fe.deleted_at is null then v.entry_id end,
                                   'result', v.result, 'place_name', coalesce(cp.name, cs.name),
                                   'note', v.note, 'by_name', st.name, 'created_at', v.created_at)
                                 order by v.event_date desc, v.created_at desc), '[]'::jsonb)
                            from fin_asset_events v
                            left join stores fs on fs.id = v.from_store_id
                            left join places fp on fp.id = v.from_place_id
                            left join stores ts on ts.id = v.to_store_id
                            left join places tp on tp.id = v.to_place_id
                            left join fin_entries fe on fe.id = v.entry_id
                            left join fin_asset_counts c on c.id = v.count_id
                            left join stores cs on cs.id = c.place_store_id
                            left join places cp on cp.id = c.place_id
                            left join staff st on st.id = v.created_by_staff_id
                           where v.asset_id = a.id and v.deleted_at is null))
             order by a.treatment desc, a.code), '[]'::jsonb)
        from fin_assets a
        join public._fin_asset_calc(v_org, p_store, v_today) k on k.asset_id = a.id
        left join stores ps on ps.id = coalesce(a.place_store_id, case when a.place_id is null then a.store_id end)
        left join places pl on pl.id = a.place_id),
    -- 每個地點最近一次盤點（這間所屬門市的財產）；筆數從還沒刪掉的履歷算，全部刪光的那一次不算
    'counts', (
      select coalesce(jsonb_agg(jsonb_build_object('place_id', z.place, 'date', z.count_date,
                                                   'n', z.n, 'missing', z.missing, 'damaged', z.damaged)), '[]'::jsonb)
        from (
          select distinct on (coalesce(c.place_id, c.place_store_id))
                 coalesce(c.place_id, c.place_store_id) as place, c.count_date, g.n, g.missing, g.damaged
            from fin_asset_counts c
            join lateral (select count(*) as n,
                                 count(*) filter (where v.result = 'missing') as missing,
                                 count(*) filter (where v.result = 'damaged') as damaged
                            from fin_asset_events v where v.count_id = c.id and v.deleted_at is null) g on g.n > 0
           where c.org_id = v_org and c.store_id = p_store
           order by coalesce(c.place_id, c.place_store_id), c.count_date desc, c.created_at desc) z),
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
end $$;

-- ============================================================
-- 驗證（單一 SELECT，不 raise —— 硬規則 1.8）
-- 函式數期望：516（2026-12-06 錯誤儀表）＋ 4 支新的 ＝ 520；admin_fin_assets_tx 是 replace 不算新的
-- ============================================================
select string_agg(格, E'\n' order by 序) as "驗證" from (
  select 1 as 序, case when to_regclass('public.fin_asset_events') is not null and to_regclass('public.fin_asset_counts') is not null
                  then '✅ ① 兩張表都在' else '🔴 ① 表沒建起來' end as 格
  union all
  select 2, case when (select bool_and(c.relrowsecurity) from pg_class c where c.oid in ('public.fin_asset_events'::regclass, 'public.fin_asset_counts'::regclass))
                  and not exists (select 1 from pg_policies where tablename in ('fin_asset_events', 'fin_asset_counts'))
            then '✅ ② 兩張表 RLS 開、0 policy' else '🔴 ② RLS 或 policy 不對' end
  union all
  select 3, case when not has_table_privilege('anon', 'public.fin_asset_events', 'SELECT')
                  and not has_table_privilege('authenticated', 'public.fin_asset_events', 'SELECT')
                  and not has_table_privilege('anon', 'public.fin_asset_counts', 'SELECT')
                  and not has_table_privilege('authenticated', 'public.fin_asset_counts', 'SELECT')
            then '✅ ③ 前端讀不到兩張表' else '🔴 ③ 前端讀得到表' end
  union all
  select 4, (select case when count(*) = 4 and bool_and(p.prosecdef)
                          and bool_and(has_function_privilege('authenticated', p.oid, 'EXECUTE'))
                          and not bool_or(exists (select 1 from aclexplode(coalesce(p.proacl, '{}')) x where x.grantee = 'anon'::regrole::oid))
                          and not bool_or(p.proacl is null or exists (select 1 from aclexplode(p.proacl) x where x.grantee = 0))
                     then '✅ ④ 四支新函式：各一個版本、DEFINER、authenticated 叫得動、anon 與 PUBLIC 都沒有'
                     else '🔴 ④ 新函式：' || count(*) || ' 支，授權或 DEFINER 不對' end
               from pg_proc p where p.pronamespace = 'public'::regnamespace
                and p.proname in ('admin_fin_asset_move_tx', 'admin_fin_asset_repair_tx', 'admin_fin_asset_event_delete_tx', 'admin_fin_count_tx'))
  union all
  select 5, case when pg_get_functiondef('public.admin_fin_assets_tx'::regproc) ~ '''events'',' and pg_get_functiondef('public.admin_fin_assets_tx'::regproc) ~ '''counts'','
                  and has_function_privilege('authenticated', 'public.admin_fin_assets_tx(uuid)', 'EXECUTE')
            then '✅ ⑤ 資產清冊多回 events 與 counts，後台照樣叫得動' else '🔴 ⑤ 資產清冊沒改到或授權掉了' end
  union all
  select 6, '⚪ ⑥ public 函式 ' || (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f')
            || ' 支（期望 520 ＝ 516 ＋ 4）'
) x;
