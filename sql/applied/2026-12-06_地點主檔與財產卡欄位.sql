/* ============================================================
   地點主檔 ＋ 財產的存放地點 ＋ 財產卡七個欄位（2026-12-06，使用者看過預覽後說「可以，寫 SQL」）
   ------------------------------------------------------------
   ① 地點主檔 places（倉庫、辦公室、其他）
      照 Shopify／NetSuite 的 Locations：一份清單大家共用（資產的存放地點、之後進銷存的倉庫）。
      🔴 門市不複製進來：「地點」＝ stores（門市）＋ places（倉庫、辦公室）。門市照舊在門市頁管理。
      RLS 開、0 policy：只能經過下面的 DEFINER 函式碰。
   ② 財產的存放地點
      「所屬門市」（store_id，列帳：折舊算哪間店）與「存放地點」（找東西：盤點、叫修去哪裡）分開。
      放在門市 → place_store_id；放在倉庫或辦公室 → place_id；兩欄最多填一個。
      現有的財產全部補成「放在所屬的門市」。
      另有 location 文字欄（原本就有）＝ 細部位置（吧台、二樓儲藏室）。
   ③ 財產卡七個欄位：供應商、廠牌型號、序號、保固到期日、發票號碼、保管人、財產標籤號碼（同一機構不重複）
   ④ 函式
      admin_places_tx()                     讀全部地點（門市＋倉庫＋辦公室，含每個地點放了幾項財產）
      admin_place_save_tx(...)              新增或修改倉庫、辦公室
      admin_place_delete_tx(id)             刪除（還放著財產的不能刪，請停用）
      admin_fin_asset_save_tx(...)          🔴 改簽名：多七個欄位 ＋ p_place ⇒ DROP 舊的重建、補授權（硬規則 2、2.7）
      admin_fin_assets_tx(store)            多回 place_id／place_name、七個欄位、地點清單（簽名不變）
   ⚠ 部署順序：先跑這份，再推 migi-admin。跑完到前端推上去之間，
     舊畫面按「保存修改」會把存放地點設回所屬門市、七格寫成空的（舊畫面沒有這些格子，所以不會有人填過）
   ============================================================ */

-- ① 地點主檔
create table if not exists public.places (
  id                  uuid primary key default gen_random_uuid(),
  org_id              uuid not null references public.orgs(id),
  kind                text not null check (kind in ('warehouse', 'office', 'other')),
  name                text not null,
  address             text,
  note                text,
  active              boolean not null default true,
  created_by_staff_id uuid,
  updated_by_staff_id uuid,
  created_at          timestamptz not null default now(),
  updated_at          timestamptz not null default now(),
  deleted_at          timestamptz
);
comment on table  public.places        is '地點主檔：倉庫與辦公室（門市在 stores）。資產的存放地點、之後進銷存的倉庫共用這一份';
comment on column public.places.kind   is 'warehouse 倉庫／office 辦公室／other 其他（外租倉儲、員工宿舍…）；門市不在這張表。「送修中」「借出去」是財產狀態，不是地點';
comment on column public.places.active is '停用＝之後選不到；已經放在這裡的財產照舊';
create unique index if not exists uq_places_name on public.places (org_id, name) where deleted_at is null;
alter table public.places enable row level security;

-- ② 財產的存放地點 ＋ ③ 七個欄位
alter table public.fin_assets
  add column if not exists place_store_id uuid references public.stores(id),
  add column if not exists place_id       uuid references public.places(id),
  add column if not exists supplier       text,
  add column if not exists brand_model    text,
  add column if not exists serial_no      text,
  add column if not exists warranty_until date,
  add column if not exists invoice_no     text,
  add column if not exists custodian      text,
  add column if not exists tag_no         text;

do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'fin_assets_one_place') then
    alter table public.fin_assets add constraint fin_assets_one_place check (num_nonnulls(place_store_id, place_id) <= 1);
  end if;
end $$;

comment on column public.fin_assets.place_store_id is '存放地點：放在哪間門市（找東西用）。列帳看 store_id';
comment on column public.fin_assets.place_id       is '存放地點：放在哪個倉庫或辦公室（places）。跟 place_store_id 最多填一個';
comment on column public.fin_assets.location       is '細部位置（吧台、二樓儲藏室）；地點本身看 place_store_id／place_id';
comment on column public.fin_assets.supplier       is '供應商（向誰買的；壞了找誰）';
comment on column public.fin_assets.brand_model    is '廠牌型號';
comment on column public.fin_assets.serial_no      is '序號（同一款好幾台時用來分辨；保固認這個）';
comment on column public.fin_assets.warranty_until is '保固到期日';
comment on column public.fin_assets.invoice_no     is '取得憑證：發票號碼或收據號碼';
comment on column public.fin_assets.custodian      is '保管人或使用單位（盤點時找誰負責）';
comment on column public.fin_assets.tag_no         is '財產標籤號碼（貼在實物上的條碼）；同一機構內不重複';

create unique index if not exists uq_fin_assets_tag_no
  on public.fin_assets (org_id, tag_no) where tag_no is not null and deleted_at is null;

-- 現有的財產：存放地點補成所屬的門市（2026-12-06 查過：33 項的 location 全是空的，沒有要搬的文字）
update public.fin_assets set place_store_id = store_id where place_store_id is null and place_id is null;

-- ④-1 讀全部地點
create or replace function public.admin_places_tx()
returns jsonb
language plpgsql
stable security definer
set search_path to 'public'
as $function$
declare
  v_org uuid := public.current_org_id();
begin
  if not public.can('finance.read') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以看地點');
  end if;
  return jsonb_build_object('ok', true, 'places', (
    select coalesce(jsonb_agg(x order by x.ord, x.code, x.name), '[]'::jsonb) from (
      select 0 as ord, s.code, s.id, 'store' as kind, s.name, s.address, null::text as note, coalesce(s.is_active, true) as active,
             (select count(*) from fin_assets a where a.place_store_id = s.id and a.deleted_at is null and a.status = 'in_use') as assets
        from stores s
       where s.org_id = v_org and s.deleted_at is null and not coalesce(s.is_virtual, false)
      union all
      select case p.kind when 'warehouse' then 1 when 'office' then 2 else 3 end, null, p.id, p.kind, p.name, p.address, p.note, p.active,
             (select count(*) from fin_assets a where a.place_id = p.id and a.deleted_at is null and a.status = 'in_use')
        from places p
       where p.org_id = v_org and p.deleted_at is null
    ) x));
end $function$;

-- ④-2 新增或修改倉庫、辦公室
create or replace function public.admin_place_save_tx(p_id uuid, p_kind text, p_name text, p_address text, p_note text, p_active boolean)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_org   uuid := public.current_org_id();
  v_staff uuid := (select staff_id from public.current_staff());
  v_name  text := btrim(coalesce(p_name, ''));
  v_addr  text := nullif(btrim(coalesce(p_address, '')), '');
  v_note  text := nullif(btrim(coalesce(p_note, '')), '');
  v_id    uuid;
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以管理地點');
  end if;
  if p_kind is null or p_kind not in ('warehouse', 'office', 'other') then
    return jsonb_build_object('ok', false, 'reason', 'bad_kind', 'message', '請選倉庫、辦公室或其他；門市請到門市頁新增');
  end if;
  if v_name = '' or char_length(v_name) > 30 then
    return jsonb_build_object('ok', false, 'reason', 'bad_name', 'message', '名稱要填，最多 30 個字');
  end if;
  if char_length(coalesce(v_addr, '')) > 120 or char_length(coalesce(v_note, '')) > 200 then
    return jsonb_build_object('ok', false, 'reason', 'too_long', 'message', '地址最多 120 字、備註最多 200 字');
  end if;
  if exists (select 1 from places p where p.org_id = v_org and p.name = v_name and p.deleted_at is null and p.id is distinct from p_id)
     or exists (select 1 from stores s where s.org_id = v_org and s.name = v_name and s.deleted_at is null) then
    return jsonb_build_object('ok', false, 'reason', 'name_taken', 'message', '已經有地點叫這個名字');
  end if;
  if p_id is null then
    insert into places (org_id, kind, name, address, note, active, created_by_staff_id, updated_by_staff_id)
    values (v_org, p_kind, v_name, v_addr, v_note, coalesce(p_active, true), v_staff, v_staff)
    returning id into v_id;
  else
    update places set kind = p_kind, name = v_name, address = v_addr, note = v_note, active = coalesce(p_active, true),
                      updated_by_staff_id = v_staff, updated_at = now()
     where id = p_id and org_id = v_org and deleted_at is null
    returning id into v_id;
    if v_id is null then
      return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這個地點，可能已經被刪除');
    end if;
  end if;
  return jsonb_build_object('ok', true, 'id', v_id, 'created', p_id is null);
end $function$;

-- ④-3 刪除（還放著財產的不能刪）
create or replace function public.admin_place_delete_tx(p_id uuid)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_org uuid := public.current_org_id();
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以管理地點');
  end if;
  if not exists (select 1 from places where id = p_id and org_id = v_org and deleted_at is null) then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這個地點，可能已經被刪除');
  end if;
  -- 已報廢、已出售的也算（清冊要留著它放在哪裡）
  if exists (select 1 from fin_assets a where a.place_id = p_id and a.deleted_at is null) then
    return jsonb_build_object('ok', false, 'reason', 'in_use', 'message', '這裡還放著財產，不能刪；請改成停用');
  end if;
  update places set deleted_at = now(), updated_by_staff_id = (select staff_id from public.current_staff()), updated_at = now()
   where id = p_id;
  return jsonb_build_object('ok', true);
end $function$;

revoke execute on function public.admin_places_tx() from public, anon;
revoke execute on function public.admin_place_save_tx(uuid, text, text, text, text, boolean) from public, anon;
revoke execute on function public.admin_place_delete_tx(uuid) from public, anon;
grant execute on function public.admin_places_tx() to authenticated, service_role;
grant execute on function public.admin_place_save_tx(uuid, text, text, text, text, boolean) to authenticated, service_role;
grant execute on function public.admin_place_delete_tx(uuid) to authenticated, service_role;

-- ④-4 儲存財產：改簽名（多七個欄位 ＋ 存放地點）
drop function if exists public.admin_fin_asset_save_tx(uuid, uuid, text, text, numeric, text, text, text, date, date, integer, text, text, uuid[]);

create or replace function public.admin_fin_asset_save_tx(
  p_id uuid, p_store uuid, p_name text, p_spec text, p_qty numeric, p_unit text, p_account text, p_treatment text,
  p_acquired date, p_in_service date, p_years integer, p_location text, p_note text, p_entries uuid[],
  p_supplier text default null, p_brand_model text default null, p_serial_no text default null,
  p_warranty_until date default null, p_invoice_no text default null, p_custodian text default null, p_tag_no text default null,
  p_place uuid default null)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_org   uuid := public.current_org_id();
  v_staff uuid := (select staff_id from public.current_staff());
  v_today date := (now() at time zone 'Asia/Taipei')::date;
  v_name  text := btrim(coalesce(p_name, ''));
  v_unit  text := coalesce(nullif(btrim(coalesce(p_unit, '')), ''), '個');
  v_svc   date := coalesce(p_in_service, p_acquired);
  -- 七個欄位：去頭尾空白，空字串當作沒填
  v_sup   text := nullif(btrim(coalesce(p_supplier, '')), '');
  v_bm    text := nullif(btrim(coalesce(p_brand_model, '')), '');
  v_sn    text := nullif(btrim(coalesce(p_serial_no, '')), '');
  v_inv   text := nullif(btrim(coalesce(p_invoice_no, '')), '');
  v_cus   text := nullif(btrim(coalesce(p_custodian, '')), '');
  v_tag   text := nullif(btrim(coalesce(p_tag_no, '')), '');
  v_pst   uuid;   -- 存放在哪間門市
  v_pl    uuid;   -- 存放在哪個倉庫或辦公室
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
  -- 存放地點：沒給＝所屬門市；給的是門市 ⇒ 記門市；給的是倉庫或辦公室 ⇒ 記地點（停用的不能新選，原本就在那裡的可以）
  if p_place is null or p_place = p_store then
    v_pst := p_store;
  elsif exists (select 1 from stores s where s.id = p_place and s.org_id = v_org and s.deleted_at is null and not coalesce(s.is_virtual, false)) then
    v_pst := p_place;
  elsif exists (select 1 from places p where p.id = p_place and p.org_id = v_org and p.deleted_at is null
                  and (p.active or p.id is not distinct from v_old.place_id)) then
    v_pl := p_place;
  else
    return jsonb_build_object('ok', false, 'reason', 'bad_place', 'message', '找不到這個存放地點，或它已經停用');
  end if;
  -- 七個欄位的長度（保固到期日可以早於取得日期：買二手、保固已過的都有）
  if char_length(coalesce(v_sup, '')) > 60 or char_length(coalesce(v_bm, '')) > 80 or char_length(coalesce(v_sn, '')) > 80
     or char_length(coalesce(v_inv, '')) > 30 or char_length(coalesce(v_cus, '')) > 30 or char_length(coalesce(v_tag, '')) > 40 then
    return jsonb_build_object('ok', false, 'reason', 'too_long', 'message',
      '有一格太長：供應商 60 字、廠牌型號與序號 80 字、發票號碼 30 字、保管人 30 字、財產標籤 40 字以內');
  end if;
  if v_tag is not null and exists (select 1 from fin_assets a where a.org_id = v_org and a.tag_no = v_tag
                                     and a.deleted_at is null and a.id is distinct from p_id) then
    return jsonb_build_object('ok', false, 'reason', 'tag_taken', 'message', '這個財產標籤號碼已經用在別的財產上');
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
                            useful_years, location, note, place_store_id, place_id,
                            supplier, brand_model, serial_no, warranty_until, invoice_no, custodian, tag_no,
                            created_by_staff_id, updated_by_staff_id)
    values (v_org, p_store, v_code, v_name, nullif(btrim(coalesce(p_spec, '')), ''), p_qty, v_unit, p_account, p_treatment,
            p_acquired, v_svc, case when p_treatment = 'depreciate' then p_years end,
            nullif(btrim(coalesce(p_location, '')), ''), nullif(btrim(coalesce(p_note, '')), ''), v_pst, v_pl,
            v_sup, v_bm, v_sn, p_warranty_until, v_inv, v_cus, v_tag, v_staff, v_staff)
    returning id into v_id;
  else
    v_id := p_id; v_code := v_old.code;   -- 編號一旦發出就不改
    update fin_assets
       set name = v_name, spec = nullif(btrim(coalesce(p_spec, '')), ''), qty = p_qty, unit = v_unit, account = p_account,
           treatment = p_treatment, acquired_on = p_acquired, in_service_on = v_svc,
           useful_years = case when p_treatment = 'depreciate' then p_years end,
           location = nullif(btrim(coalesce(p_location, '')), ''), note = nullif(btrim(coalesce(p_note, '')), ''),
           place_store_id = v_pst, place_id = v_pl,
           supplier = v_sup, brand_model = v_bm, serial_no = v_sn, warranty_until = p_warranty_until,
           invoice_no = v_inv, custodian = v_cus, tag_no = v_tag,
           updated_by_staff_id = v_staff, updated_at = now()
     where id = v_id;
  end if;

  update fin_entries set asset_id = null where asset_id = v_id and not (id = any(p_entries));
  update fin_entries set asset_id = v_id where id = any(p_entries);
  return jsonb_build_object('ok', true, 'id', v_id, 'code', v_code, 'created', p_id is null);
end $function$;

-- 🔴 DROP 重建＝新建 ⇒ 預設全關（硬規則 2.7）：要給後台叫就要明確授權；不給 anon
revoke execute on function public.admin_fin_asset_save_tx(uuid, uuid, text, text, numeric, text, text, text, date, date, integer, text, text, uuid[],
  text, text, text, date, text, text, text, uuid) from public, anon;
grant execute on function public.admin_fin_asset_save_tx(uuid, uuid, text, text, numeric, text, text, text, date, date, integer, text, text, uuid[],
  text, text, text, date, text, text, text, uuid) to authenticated, service_role;

-- ④-5 讀資產清冊：多回存放地點、七個欄位、地點清單（簽名不變）
create or replace function public.admin_fin_assets_tx(p_store uuid)
returns jsonb
language plpgsql
stable security definer
set search_path to 'public'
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
                          from fin_entries e where e.asset_id = a.id and e.deleted_at is null))
             order by a.treatment desc, a.code), '[]'::jsonb)
        from fin_assets a
        join public._fin_asset_calc(v_org, p_store, v_today) k on k.asset_id = a.id
        left join stores ps on ps.id = coalesce(a.place_store_id, case when a.place_id is null then a.store_id end)
        left join places pl on pl.id = a.place_id),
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

-- ============================================================
-- 驗證（單一 SELECT；不 raise —— 硬規則 1.8）。行為另外跑 sql/checks/2026-12-06_驗地點主檔與財產卡.sql
-- ============================================================
select
  (select case when count(*) = 1 then '✅ places 表在、RLS 開著、0 policy' else '🔴 places 表不對' end
     from pg_class c where c.oid = 'public.places'::regclass and c.relrowsecurity
      and not exists (select 1 from pg_policies p where p.schemaname = 'public' and p.tablename = 'places')) as "① 地點表",
  (select case when count(*) = 9 then '✅ 財產多 9 欄（存放地點 2 ＋ 七個欄位）' else '🔴 只有 ' || count(*) || ' 欄' end
     from information_schema.columns where table_schema = 'public' and table_name = 'fin_assets'
      and column_name in ('place_store_id','place_id','supplier','brand_model','serial_no','warranty_until','invoice_no','custodian','tag_no')) as "② 欄位",
  (select case when count(*) = 0 then '✅ 每一項財產都有存放地點（' || (select count(*) from fin_assets where deleted_at is null) || ' 項）'
               else '🔴 有 ' || count(*) || ' 項沒有存放地點' end
     from fin_assets where deleted_at is null and place_store_id is null and place_id is null) as "③ 舊資料補上地點",
  (select case when count(*) = 0 then '✅ 補的地點都等於所屬門市' else '🔴 有 ' || count(*) || ' 項地點跟所屬門市不同' end
     from fin_assets where deleted_at is null and place_store_id is distinct from store_id) as "④ 補得對不對",
  (select case when count(*) = 1 and bool_and(p.pronargs = 22) then '✅ 儲存函式只有一個版本，22 個參數' else '🔴 儲存函式版本數 ' || count(*) end
     from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'admin_fin_asset_save_tx') as "⑤ 儲存函式",
  -- 授權：四支後台函式都要「authenticated 明確有、anon 明確沒有、PUBLIC 沒有」（兩個方向都看，硬規則 2.6b）
  (select string_agg(p.proname || case
            when exists (select 1 from aclexplode(p.proacl) a where a.grantee = 'authenticated'::regrole::oid and a.privilege_type = 'EXECUTE')
             and not exists (select 1 from aclexplode(p.proacl) a where a.grantee = 'anon'::regrole::oid and a.privilege_type = 'EXECUTE')
             and p.proacl is not null
             and not exists (select 1 from aclexplode(p.proacl) a where a.grantee = 0 and a.privilege_type = 'EXECUTE')
            then ' ✅' else ' 🔴' end, '　' order by p.proname)
     from pg_proc p where p.pronamespace = 'public'::regnamespace
      and p.proname in ('admin_places_tx','admin_place_save_tx','admin_place_delete_tx','admin_fin_asset_save_tx','admin_fin_assets_tx')) as "⑥ 授權",
  (select case when pg_get_functiondef(p.oid) ~ '''place_name'', coalesce' and pg_get_functiondef(p.oid) ~ '''tag_no'', a\.tag_no'
               then '✅ 讀取函式會回存放地點與新欄位' else '🔴 讀取函式沒有回新欄位' end
     from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'admin_fin_assets_tx') as "⑦ 讀取函式",
  (select case when count(*) = 2 then '✅ 標籤與地點名稱的唯一索引都在' else '🔴 唯一索引只有 ' || count(*) || ' 個' end
     from pg_indexes where schemaname = 'public' and indexname in ('uq_fin_assets_tag_no', 'uq_places_name')) as "⑧ 唯一索引";
