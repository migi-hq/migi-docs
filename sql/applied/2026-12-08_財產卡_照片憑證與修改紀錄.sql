-- ════════════════════════════════════════════════════════════════
-- 2026-12-08 財產卡：照片與憑證、修改紀錄（使用者：「1~6 都做」→「開始做線上」）
-- 預覽 https://claude.ai/artifact/Knx4qnJ3XuJeW34s5Ap2W6
--
-- 六樣裡要後端的只有兩樣，其餘四樣前端算（累計維修費＝履歷的維修加總、增添＝啟用後才付的付款、
-- 保固提醒＝warranty_until、QR 標籤＝財產編號做成網址）：
--
-- ② 照片與憑證
--    fin_asset_files        一個檔案一列：照片（photo）或憑證（doc，可指定是哪一筆付款的發票）
--    Storage asset-files    🔴 不公開（發票、保固書是敏感資料）—— 看的時候前端拿有時效的簽名網址
--                           路徑：<機構 id>/<財產 id>/<uuid>.<副檔名>；權限由 _asset_file_ok() 判斷（同門市照片的做法）
--    admin_fin_asset_file_add_tx／_delete_tx   傳完檔再登記；刪除是軟刪，回傳路徑給前端順手刪檔
--
-- ⑤ 修改紀錄
--    fin_asset_audit        誰在什麼時候改了財產卡的哪一格（舊值 → 新值）、掛上或拿掉哪一筆付款
--    觸發器                 fin_assets 新增、修改；fin_entries 的 asset_id 變動 —— 系統自己記，前端不用寫
--                           ⚠ 是誰：current_staff()；在 SQL Editor、排程裡改的記成 null（畫面寫「系統」）
--    回填                   每一項現有財產補一列「建立」（時間＝created_at）
--
-- admin_fin_asset_card_tx(id)   打開財產卡時讀：檔案清單＋修改紀錄
--
-- 權限：讀 can('finance.read')、寫 can('finance.write')（同 admin_fin_assets_tx／_save_tx）
-- 預設權限全關（硬規則 2.7）⇒ 三支 RPC 與 _asset_file_ok 明確 grant 給 authenticated
-- ════════════════════════════════════════════════════════════════

-- ── ② 照片與憑證 ─────────────────────────────────────────────
create table if not exists public.fin_asset_files (
  id                  uuid primary key default gen_random_uuid(),
  org_id              uuid not null references public.orgs(id),
  asset_id            uuid not null references public.fin_assets(id),
  entry_id            uuid references public.fin_entries(id),          -- 憑證是哪一筆付款的（可空：保固書、說明書）
  kind                text not null check (kind in ('photo', 'doc')),
  path                text not null unique,
  name                text not null check (char_length(name) between 1 and 120),
  mime                text not null,
  size                bigint not null check (size > 0),
  created_by_staff_id uuid references public.staff(id),
  created_at          timestamptz not null default now(),
  deleted_at          timestamptz
);
create index if not exists ix_fin_asset_files_asset on public.fin_asset_files (asset_id) where deleted_at is null;
alter table public.fin_asset_files enable row level security;   -- 0 policy：只有 DEFINER 函式進得去
comment on table public.fin_asset_files is '財產卡的照片與憑證（2026-12-08）。檔案在 Storage 的 asset-files（不公開），這裡記登記資料；刪除是軟刪';

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('asset-files', 'asset-files', false, 10485760, array['image/jpeg', 'image/png', 'image/webp', 'application/pdf'])
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

-- 路徑第一段是機構、第二段是那一項財產；讀要 finance.read、寫要 finance.write
create or replace function public._asset_file_ok(p_name text, p_write boolean)
returns boolean language sql stable security definer set search_path = public as $$
  select public.can(case when p_write then 'finance.write' else 'finance.read' end)
     and split_part(p_name, '/', 1) = public.current_org_id()::text
     and exists (select 1 from public.fin_assets a
                  where a.id::text = split_part(p_name, '/', 2) and a.org_id = public.current_org_id())
$$;
revoke execute on function public._asset_file_ok(text, boolean) from public, anon;
grant  execute on function public._asset_file_ok(text, boolean) to authenticated;

drop policy if exists asset_files_select on storage.objects;
drop policy if exists asset_files_insert on storage.objects;
drop policy if exists asset_files_delete on storage.objects;
create policy asset_files_select on storage.objects for select to authenticated
  using (bucket_id = 'asset-files' and public._asset_file_ok(name, false));
create policy asset_files_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'asset-files' and public._asset_file_ok(name, true));
create policy asset_files_delete on storage.objects for delete to authenticated
  using (bucket_id = 'asset-files' and public._asset_file_ok(name, true));

create or replace function public.admin_fin_asset_file_add_tx(
  p_asset uuid, p_entry uuid, p_kind text, p_path text, p_name text, p_mime text, p_size bigint)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_org uuid := public.current_org_id();
  v_id  uuid;
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以上傳');
  end if;
  if not exists (select 1 from fin_assets where id = p_asset and org_id = v_org and deleted_at is null) then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這項財產，可能已經被刪除');
  end if;
  if p_kind is null or p_kind not in ('photo', 'doc') then
    return jsonb_build_object('ok', false, 'reason', 'bad_kind', 'message', '不認得的檔案種類');
  end if;
  if p_path is null or p_path not like v_org::text || '/' || p_asset::text || '/%' then
    return jsonb_build_object('ok', false, 'reason', 'bad_path', 'message', '檔案路徑不對，請重新上傳');
  end if;
  if p_entry is not null and not exists (select 1 from fin_entries where id = p_entry and asset_id = p_asset and deleted_at is null) then
    return jsonb_build_object('ok', false, 'reason', 'bad_entry', 'message', '這筆付款不屬於這項財產');
  end if;
  insert into fin_asset_files (org_id, asset_id, entry_id, kind, path, name, mime, size, created_by_staff_id)
  values (v_org, p_asset, p_entry, p_kind, p_path, left(btrim(coalesce(nullif(p_name, ''), '檔案')), 120),
          coalesce(nullif(p_mime, ''), 'application/octet-stream'), greatest(coalesce(p_size, 1), 1),
          (select staff_id from public.current_staff()))
  returning id into v_id;
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;

create or replace function public.admin_fin_asset_file_delete_tx(p_id uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_path text;
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以刪除');
  end if;
  update fin_asset_files set deleted_at = now()
   where id = p_id and org_id = public.current_org_id() and deleted_at is null
  returning path into v_path;
  if v_path is null then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這個檔案，可能已經刪掉了');
  end if;
  return jsonb_build_object('ok', true, 'path', v_path);
end $$;

-- ── 憑證種類：記在付款上（使用者：「有些店家沒有發票，只有收據，或是連收據都沒有」）──
-- 同一筆付款可能有發票、只有收據、或什麼都沒有 ⇒ 是付款的屬性，不是檔案的屬性；每月費用日後也用同一欄
--   invoice 統一發票／receipt 收據／none 沒有憑證（一定要寫原因，實務上補一張經手人簽名的支出證明單）／null 還沒標
alter table public.fin_entries add column if not exists voucher text check (voucher in ('invoice', 'receipt', 'none'));
alter table public.fin_entries add column if not exists voucher_note text check (char_length(voucher_note) <= 100);
comment on column public.fin_entries.voucher is '憑證種類（2026-12-08）：invoice 統一發票／receipt 收據／none 沒有憑證（voucher_note 寫原因）／null 還沒標';

create or replace function public.admin_fin_entry_voucher_tx(p_entry uuid, p_voucher text, p_note text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_note text := nullif(btrim(coalesce(p_note, '')), '');
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以改');
  end if;
  if p_voucher is not null and p_voucher not in ('invoice', 'receipt', 'none') then
    return jsonb_build_object('ok', false, 'reason', 'bad_voucher', 'message', '不認得的憑證種類');
  end if;
  if p_voucher = 'none' and v_note is null then
    return jsonb_build_object('ok', false, 'reason', 'need_note', 'message', '沒有憑證要寫原因（例：蝦皮個人賣家、現場現金）');
  end if;
  if char_length(coalesce(v_note, '')) > 100 then
    return jsonb_build_object('ok', false, 'reason', 'too_long', 'message', '原因最多 100 個字');
  end if;
  update fin_entries set voucher = p_voucher, voucher_note = case when p_voucher = 'none' then v_note end, updated_at = now()
   where id = p_entry and org_id = public.current_org_id() and deleted_at is null;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這筆付款，可能已經被刪除');
  end if;
  return jsonb_build_object('ok', true);
end $$;
grant  execute on function public.admin_fin_entry_voucher_tx(uuid, text, text) to authenticated;
revoke execute on function public.admin_fin_entry_voucher_tx(uuid, text, text) from public, anon;

-- ── ⑤ 修改紀錄 ───────────────────────────────────────────────
create table if not exists public.fin_asset_audit (
  id         bigserial primary key,
  org_id     uuid not null,
  asset_id   uuid not null references public.fin_assets(id),
  at         timestamptz not null default now(),
  staff_id   uuid references public.staff(id),
  action     text not null check (action in ('create', 'update', 'link', 'unlink', 'delete')),
  field      text,          -- update：哪一欄（前端翻成中文）
  old_value  text,
  new_value  text
);
create index if not exists ix_fin_asset_audit_asset on public.fin_asset_audit (asset_id, at desc);
alter table public.fin_asset_audit enable row level security;   -- 0 policy
comment on table public.fin_asset_audit is '財產卡的修改紀錄（2026-12-08）：觸發器自己寫，前端只讀；不刪不改';

create or replace function public._fin_asset_audit_row()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_staff uuid := (select staff_id from public.current_staff());
  v_o jsonb; v_n jsonb; f text;
  -- 記哪些欄位（updated_at、updated_by 這類自己會變的不記）
  v_fields text[] := array['name','spec','qty','unit','account','treatment','acquired_on','in_service_on','useful_years',
                           'status','disposed_on','disposal_note','location','place_store_id','place_id','note',
                           'supplier','brand_model','serial_no','warranty_until','invoice_no','custodian','tag_no'];
begin
  if tg_op = 'INSERT' then
    insert into fin_asset_audit (org_id, asset_id, staff_id, action) values (new.org_id, new.id, v_staff, 'create');
    return new;
  end if;
  if new.deleted_at is not null and old.deleted_at is null then
    insert into fin_asset_audit (org_id, asset_id, staff_id, action) values (new.org_id, new.id, v_staff, 'delete');
    return new;
  end if;
  v_o := to_jsonb(old); v_n := to_jsonb(new);
  foreach f in array v_fields loop
    if v_o -> f is distinct from v_n -> f then
      insert into fin_asset_audit (org_id, asset_id, staff_id, action, field, old_value, new_value)
      values (new.org_id, new.id, v_staff, 'update', f, v_o ->> f, v_n ->> f);
    end if;
  end loop;
  return new;
end $$;

drop trigger if exists trg_fin_assets_audit on public.fin_assets;
create trigger trg_fin_assets_audit after insert or update on public.fin_assets
  for each row execute function public._fin_asset_audit_row();

-- 付款掛上／拿掉財產：記在財產那一邊（金額與名稱寫進值，日後付款改名也看得出當時是哪一筆）
create or replace function public._fin_entry_asset_audit()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_staff uuid := (select staff_id from public.current_staff());
  v_txt text := to_char(new.entry_date, 'YYYY/MM/DD') || ' ' || coalesce(new.note, '') || ' ' || new.amount;
begin
  if old.asset_id is not null and old.asset_id is distinct from new.asset_id then
    insert into fin_asset_audit (org_id, asset_id, staff_id, action, old_value) values (new.org_id, old.asset_id, v_staff, 'unlink', v_txt);
  end if;
  if new.asset_id is not null and old.asset_id is distinct from new.asset_id then
    insert into fin_asset_audit (org_id, asset_id, staff_id, action, new_value) values (new.org_id, new.asset_id, v_staff, 'link', v_txt);
  end if;
  return new;
end $$;

drop trigger if exists trg_fin_entries_asset_audit on public.fin_entries;
create trigger trg_fin_entries_asset_audit after update of asset_id on public.fin_entries
  for each row execute function public._fin_entry_asset_audit();

revoke execute on function public._fin_asset_audit_row() from public, anon, authenticated;
revoke execute on function public._fin_entry_asset_audit() from public, anon, authenticated;

-- 回填：每一項現有財產補一列「建立」（重跑不會重複）
insert into public.fin_asset_audit (org_id, asset_id, at, staff_id, action)
select a.org_id, a.id, a.created_at, a.created_by_staff_id, 'create'
  from public.fin_assets a
 where not exists (select 1 from public.fin_asset_audit x where x.asset_id = a.id and x.action = 'create');

-- ── 打開財產卡時讀：檔案＋修改紀錄 ───────────────────────────
create or replace function public.admin_fin_asset_card_tx(p_id uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  v_org uuid := public.current_org_id();
begin
  if not public.can('finance.read') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以看財產卡');
  end if;
  if not exists (select 1 from fin_assets where id = p_id and org_id = v_org) then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這項財產');
  end if;
  return jsonb_build_object('ok', true,
    'org', v_org,   -- 上傳路徑的第一段（Storage 權限照它判斷）
    'vouchers', (select coalesce(jsonb_agg(jsonb_build_object('entry_id', e.id, 'voucher', e.voucher, 'note', e.voucher_note)), '[]'::jsonb)
                   from fin_entries e where e.asset_id = p_id and e.deleted_at is null),
    'files', (select coalesce(jsonb_agg(jsonb_build_object(
                'id', f.id, 'kind', f.kind, 'entry_id', f.entry_id, 'path', f.path, 'name', f.name, 'mime', f.mime,
                'size', f.size, 'at', f.created_at, 'by_name', s.name) order by f.created_at desc), '[]'::jsonb)
                from fin_asset_files f left join staff s on s.id = f.created_by_staff_id
               where f.asset_id = p_id and f.deleted_at is null),
    'audit', (select coalesce(jsonb_agg(jsonb_build_object(
                'at', u.at, 'action', u.action, 'field', u.field, 'old', u.old_value, 'new', u.new_value, 'by_name', s.name)
                order by u.at desc, u.id desc), '[]'::jsonb)
                from fin_asset_audit u left join staff s on s.id = u.staff_id
               where u.asset_id = p_id));
end $$;

grant execute on function public.admin_fin_asset_card_tx(uuid) to authenticated;
grant execute on function public.admin_fin_asset_file_add_tx(uuid, uuid, text, text, text, text, bigint) to authenticated;
grant execute on function public.admin_fin_asset_file_delete_tx(uuid) to authenticated;
revoke execute on function public.admin_fin_asset_card_tx(uuid) from public, anon;
revoke execute on function public.admin_fin_asset_file_add_tx(uuid, uuid, text, text, text, text, bigint) from public, anon;
revoke execute on function public.admin_fin_asset_file_delete_tx(uuid) from public, anon;

-- ── 驗證（單一 SELECT；硬規則 1.8：不 raise）──────────────────
select
  case when to_regclass('public.fin_asset_files') is not null and to_regclass('public.fin_asset_audit') is not null
       then '✅ 兩張表都在' else '🔴 表沒建起來' end as "① 表",
  (select case when b.public = false and b.file_size_limit = 10485760 then '✅ asset-files 不公開、上限 10 MB' else '🔴 檔案空間設定不對' end
     from storage.buckets b where b.id = 'asset-files') as "② 檔案空間",
  (select case when count(*) = 3 then '✅ 檔案空間 3 條權限（讀、傳、刪）' else '🔴 權限 ' || count(*) || ' 條' end
     from pg_policies where schemaname = 'storage' and tablename = 'objects' and policyname like 'asset_files_%') as "③ 檔案權限",
  (select case when count(*) = 2 then '✅ 兩個觸發器都在' else '🔴 觸發器 ' || count(*) || ' 個' end
     from pg_trigger where tgname in ('trg_fin_assets_audit', 'trg_fin_entries_asset_audit') and not tgisinternal) as "④ 觸發器",
  (select case when (select count(*) from fin_assets) = (select count(distinct asset_id) from fin_asset_audit where action = 'create')
               then '✅ 每一項財產都有「建立」紀錄（' || (select count(*) from fin_assets) || ' 項）'
               else '🔴 回填不完整' end) as "⑤ 回填",
  (select string_agg(p.proname || case when has_function_privilege('authenticated', p.oid, 'execute')
                                          and not has_function_privilege('anon', p.oid, 'execute') then ' ✅' else ' 🔴' end, '、' order by p.proname)
     from pg_proc p where p.pronamespace = 'public'::regnamespace
      and p.proname in ('admin_fin_asset_card_tx', 'admin_fin_asset_file_add_tx', 'admin_fin_asset_file_delete_tx', '_asset_file_ok',
                        'admin_fin_entry_voucher_tx')) as "⑥ 授權（登入的叫得動、anon 叫不動）",
  (select case when count(*) = 2 then '✅ 付款多了憑證種類與原因兩欄' else '🔴 憑證欄位 ' || count(*) || ' 欄' end
     from information_schema.columns where table_schema = 'public' and table_name = 'fin_entries'
      and column_name in ('voucher', 'voucher_note')) as "⑦ 憑證種類";
