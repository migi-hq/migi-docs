/* ============================================================
   掃財產標籤：店員看單純的財產卡、回報問題；總部在後台處理
   2026-12-09 使用者：「掃碼應該是要很單純的財產卡：1. 員工才能掃 2. 不能看其他東西」

   拍板（同日）：
   · 所有店員都能掃（用自己的 LINE 登入）；店員只看得到自己門市的財產，總部與老闆全部
   · 不放任何金額（取得成本、折舊、帳面價值、維修費都不回）
   · 店員只能做一件事：回報問題（一句話必填 200 字內 ＋ 最多 3 張照片）
   · 總部在後台財產卡「維修與保固」處理：不用處理（要寫原因）／登記維修（存好那一筆回報自動變已處理）
   · 財產清冊那一列與首頁「要處理的事」標待處理幾筆

   這一份做的事：
   ① 新表 fin_asset_reports（RLS 開、0 policy，只走下面的函式）
   ② _asset_scan_ok(財產 id)：這位店員看不看得到這項財產（總部、老闆全部；其他人看所屬門市或存放門市是自己店的）
   ③ staff_scan_asset_tx(財產編號)：掃碼頁讀的，不回金額
   ④ staff_report_asset_tx(財產 id, 一句話, 照片路徑)：回報
   ⑤ _asset_file_ok 加兩種：店員傳回報照片（路徑第三段是 report）、店員看那項財產的照片與回報照片
   ⑥ admin_fin_asset_card_tx 多回 reports；admin_fin_asset_reports_tx(門市) 回每項財產待處理幾筆（清冊用，不動那支長函式）
   ⑦ admin_fin_asset_report_dismiss_tx(回報 id, 原因)：不用處理
   ⑧ admin_fin_asset_repair_tx 多一個 p_report（簽名變了 ⇒ DROP 重建、補 grant）：登記維修時順便把那筆回報結掉
   ⑨ admin_home_tx 的 todo 多 asset_reports

   🔴 新建的東西預設全關（硬規則 2.7）⇒ 每一支要給前端叫的都在下面明確 grant authenticated；anon 一支都不給
   🔴 身分一律 current_staff()，不收「你是誰」的參數
   ============================================================ */

-- ① 回報 ------------------------------------------------------------
create table if not exists public.fin_asset_reports (
  id                    uuid primary key default gen_random_uuid(),
  org_id                uuid not null references public.orgs(id),
  asset_id              uuid not null references public.fin_assets(id),
  content               text not null check (char_length(btrim(content)) between 1 and 200),
  photos                text[] not null default '{}' check (cardinality(photos) <= 3),
  status                text not null default 'open' check (status in ('open', 'dismissed', 'repaired')),
  reported_by_staff_id  uuid references public.staff(id),
  created_at            timestamptz not null default now(),
  resolved_at           timestamptz,
  resolved_by_staff_id  uuid references public.staff(id),
  resolve_note          text check (char_length(resolve_note) <= 200),
  repair_event_id       uuid references public.fin_asset_events(id),
  constraint fin_asset_reports_shape check (
    (status = 'open' and resolved_at is null)
    or (status = 'dismissed' and resolved_at is not null and resolve_note is not null)
    or (status = 'repaired' and resolved_at is not null))
);
comment on table public.fin_asset_reports is
  '店員掃財產標籤回報的問題（2026-12-09）。總部在後台財產卡處理：不用處理（要寫原因）或登記維修（repair_event_id 指向那一筆維修）。0 policy，只走函式。';
create index if not exists fin_asset_reports_open on public.fin_asset_reports (asset_id) where status = 'open';
alter table public.fin_asset_reports enable row level security;

-- ② 看不看得到這項財產 ------------------------------------------------
create or replace function public._asset_scan_ok(p_asset text)
returns boolean language sql stable security definer set search_path to 'public' as $$
  /* p_asset 收 text：Storage 的路徑片段直接丟進來，不先轉 uuid（轉型失敗會讓整個查詢報錯）
     總部與老闆（can('store.all')）全部；其他店員：他有一列 staff 掛在這項財產的所屬門市或存放門市 */
  select exists (
    select 1 from public.fin_assets a
     where a.id::text = p_asset and a.org_id = public.current_org_id() and a.deleted_at is null
       and exists (select 1 from public.current_staff())
       and (public.can('store.all')
            or exists (select 1 from public.staff s, public.current_staff() cs
                        where s.deleted_at is null and s.org_id = a.org_id
                          and (s.id = cs.staff_id or (cs.member_id is not null and s.member_id = cs.member_id))
                          and s.store_id is not null
                          and s.store_id in (a.store_id, a.place_store_id))))
$$;
revoke execute on function public._asset_scan_ok(text) from public, anon;
grant  execute on function public._asset_scan_ok(text) to authenticated;   -- Storage policy 用查詢者身分執行，要留著

-- ③ 掃碼頁 ------------------------------------------------------------
create or replace function public.staff_scan_asset_tx(p_code text)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare
  v_org uuid := public.current_org_id();
  a     fin_assets%rowtype;
begin
  if not exists (select 1 from public.current_staff()) then
    return jsonb_build_object('ok', false, 'reason', 'not_staff', 'message', '這張標籤只有 MIGI 店員看得到');
  end if;
  select * into a from fin_assets
   where org_id = v_org and deleted_at is null and upper(code) = upper(btrim(coalesce(p_code, '')));
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這個財產編號，可能已經刪除');
  end if;
  if not public._asset_scan_ok(a.id::text) then
    return jsonb_build_object('ok', false, 'reason', 'other_store', 'message', '這不是你門市的財產',
                              'store_name', (select name from stores where id = a.store_id));
  end if;
  -- 🔴 不回任何金額：取得成本、折舊、帳面價值、付款、維修費、發票號碼都不在這裡
  return jsonb_build_object('ok', true,
    'org', v_org,                                   -- 上傳回報照片的路徑第一段
    'can_admin', public.can('finance.read'),        -- 總部與老闆：畫「在後台打開完整財產卡」
    'today', (now() at time zone 'Asia/Taipei')::date,
    'asset', jsonb_build_object(
      'id', a.id, 'code', a.code, 'name', a.name, 'spec', a.spec, 'status', a.status,
      'category', case when a.treatment = 'expensed' then '低價值資產' else a.account end,
      'store_name', (select name from stores where id = a.store_id),
      'place_name', coalesce((select name from places where id = a.place_id),
                             (select name from stores where id = coalesce(a.place_store_id, case when a.place_id is null then a.store_id end))),
      'location', a.location, 'custodian', a.custodian, 'qty', a.qty, 'unit', a.unit,
      'brand_model', a.brand_model, 'serial_no', a.serial_no, 'warranty_until', a.warranty_until, 'supplier', a.supplier,
      'photo', (select f.path from fin_asset_files f where f.asset_id = a.id and f.kind = 'photo' and f.deleted_at is null
                 order by f.created_at desc limit 1)),
    'repairs', (select coalesce(jsonb_agg(jsonb_build_object('date', v.event_date, 'content', v.content, 'vendor', v.vendor)
                                          order by v.event_date desc, v.created_at desc), '[]'::jsonb)
                  from fin_asset_events v where v.asset_id = a.id and v.kind = 'repair' and v.deleted_at is null),
    'open_reports', (select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'content', r.content, 'at', r.created_at,
                                                                  'by_name', s.name, 'photos', cardinality(r.photos))
                                               order by r.created_at desc), '[]'::jsonb)
                       from fin_asset_reports r left join staff s on s.id = r.reported_by_staff_id
                      where r.asset_id = a.id and r.status = 'open'));
end $$;
revoke execute on function public.staff_scan_asset_tx(text) from public, anon;
grant  execute on function public.staff_scan_asset_tx(text) to authenticated;

-- ④ 回報 ------------------------------------------------------------
create or replace function public.staff_report_asset_tx(p_asset uuid, p_content text, p_photos text[] default '{}')
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare
  v_org   uuid := public.current_org_id();
  v_staff uuid := (select staff_id from public.current_staff());
  v_con   text := btrim(coalesce(p_content, ''));
  v_ph    text[] := coalesce(p_photos, '{}');
  v_p     text;
  v_id    uuid;
begin
  if v_staff is null then
    return jsonb_build_object('ok', false, 'reason', 'not_staff', 'message', '只有 MIGI 店員可以回報');
  end if;
  if not public._asset_scan_ok(p_asset::text) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '這不是你門市的財產');
  end if;
  if v_con = '' then
    return jsonb_build_object('ok', false, 'reason', 'no_content', 'message', '請寫一句話說明哪裡有問題');
  end if;
  if char_length(v_con) > 200 then
    return jsonb_build_object('ok', false, 'reason', 'too_long', 'message', '說明 200 字以內');
  end if;
  if cardinality(v_ph) > 3 then
    return jsonb_build_object('ok', false, 'reason', 'too_many_photos', 'message', '照片最多 3 張');
  end if;
  foreach v_p in array v_ph loop
    if v_p not like v_org::text || '/' || p_asset::text || '/report/%'
       or not exists (select 1 from storage.objects o where o.bucket_id = 'asset-files' and o.name = v_p) then
      return jsonb_build_object('ok', false, 'reason', 'bad_photo', 'message', '照片沒有傳成功，請重新選一次');
    end if;
  end loop;
  if (select count(*) from fin_asset_reports where asset_id = p_asset and status = 'open') >= 10 then
    return jsonb_build_object('ok', false, 'reason', 'too_many', 'message', '這項財產已經有 10 筆回報還沒處理，請直接找店長');
  end if;
  insert into fin_asset_reports (org_id, asset_id, content, photos, reported_by_staff_id)
  values (v_org, p_asset, v_con, v_ph, v_staff) returning id into v_id;
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;
revoke execute on function public.staff_report_asset_tx(uuid, text, text[]) from public, anon;
grant  execute on function public.staff_report_asset_tx(uuid, text, text[]) to authenticated;

-- ⑤ Storage：店員傳回報照片、看照片 ------------------------------------------
create or replace function public._asset_file_ok(p_name text, p_write boolean)
returns boolean language sql stable security definer set search_path to 'public' as $$
  select split_part(p_name, '/', 1) = public.current_org_id()::text
     and exists (select 1 from public.fin_assets a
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
                        where f.path = p_name and f.kind = 'photo' and f.deleted_at is null)))
$$;

-- ⑥ 後台：財產卡多回 reports；清冊每項待處理幾筆 ---------------------------------
create or replace function public.admin_fin_asset_card_tx(p_id uuid)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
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
               where u.asset_id = p_id),
    -- 🆕 12-09 店員掃標籤回報的問題：待處理的在前面
    'reports', (select coalesce(jsonb_agg(jsonb_build_object(
                  'id', r.id, 'content', r.content, 'photos', to_jsonb(r.photos), 'status', r.status,
                  'at', r.created_at, 'by_name', rs.name,
                  'resolved_at', r.resolved_at, 'resolved_by', vs.name, 'resolve_note', r.resolve_note,
                  'repair_event_id', r.repair_event_id)
                  order by (r.status = 'open') desc, r.created_at desc), '[]'::jsonb)
                  from fin_asset_reports r
                  left join staff rs on rs.id = r.reported_by_staff_id
                  left join staff vs on vs.id = r.resolved_by_staff_id
                 where r.asset_id = p_id));
end $$;

create or replace function public.admin_fin_asset_reports_tx(p_store uuid)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
begin
  if not public.can('finance.read') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以看');
  end if;
  return jsonb_build_object('ok', true,
    'open', (select coalesce(jsonb_object_agg(x.asset_id, x.n), '{}'::jsonb)
               from (select r.asset_id, count(*) as n
                       from fin_asset_reports r join fin_assets a on a.id = r.asset_id
                      where r.org_id = public.current_org_id() and r.status = 'open'
                        and a.store_id = p_store and a.deleted_at is null
                      group by r.asset_id) x));
end $$;
revoke execute on function public.admin_fin_asset_reports_tx(uuid) from public, anon;
grant  execute on function public.admin_fin_asset_reports_tx(uuid) to authenticated;

-- ⑦ 不用處理 ----------------------------------------------------------
create or replace function public.admin_fin_asset_report_dismiss_tx(p_id uuid, p_note text)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare
  v_note text := nullif(btrim(coalesce(p_note, '')), '');
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以處理回報');
  end if;
  if v_note is null then
    return jsonb_build_object('ok', false, 'reason', 'no_note', 'message', '請寫為什麼不用處理');
  end if;
  if char_length(v_note) > 200 then
    return jsonb_build_object('ok', false, 'reason', 'too_long', 'message', '原因 200 字以內');
  end if;
  update fin_asset_reports
     set status = 'dismissed', resolve_note = v_note, resolved_at = now(),
         resolved_by_staff_id = (select staff_id from public.current_staff())
   where id = p_id and org_id = public.current_org_id() and status = 'open';
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'not_open', 'message', '這筆回報已經處理過了，重新整理看看');
  end if;
  return jsonb_build_object('ok', true);
end $$;
revoke execute on function public.admin_fin_asset_report_dismiss_tx(uuid, text) from public, anon;
grant  execute on function public.admin_fin_asset_report_dismiss_tx(uuid, text) to authenticated;

-- ⑧ 登記維修多一個 p_report（簽名變了 ⇒ 先 DROP，最後補 grant，硬規則 2）--------------
drop function if exists public.admin_fin_asset_repair_tx(uuid, date, text, text, bigint, boolean);
create function public.admin_fin_asset_repair_tx(p_id uuid, p_date date, p_vendor text, p_content text, p_amount bigint,
                                                 p_to_expense boolean, p_report uuid default null)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare
  v_org   uuid := public.current_org_id();
  v_staff uuid := (select staff_id from public.current_staff());
  v_today date := (now() at time zone 'Asia/Taipei')::date;
  v_ven   text := nullif(btrim(coalesce(p_vendor, '')), '');
  v_con   text := nullif(btrim(coalesce(p_content, '')), '');
  a       fin_assets%rowtype;
  v_entry uuid;
  v_event uuid;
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
  -- 🆕 12-09 從店員回報按「登記維修」：那筆回報要是這項財產的、而且還沒處理（先檢查，不寫任何東西）
  if p_report is not null and not exists (select 1 from fin_asset_reports
                                          where id = p_report and asset_id = a.id and status = 'open') then
    return jsonb_build_object('ok', false, 'reason', 'report_not_open', 'message', '這筆回報已經處理過了，重新整理看看');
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
  values (v_org, a.id, 'repair', p_date, v_ven, v_con, p_amount, v_entry, v_staff)
  returning id into v_event;

  if p_report is not null then
    update fin_asset_reports
       set status = 'repaired', repair_event_id = v_event, resolved_at = now(), resolved_by_staff_id = v_staff
     where id = p_report and status = 'open';
  end if;
  return jsonb_build_object('ok', true, 'entry_id', v_entry, 'event_id', v_event);
end $$;
revoke execute on function public.admin_fin_asset_repair_tx(uuid, date, text, text, bigint, boolean, uuid) from public, anon;
grant  execute on function public.admin_fin_asset_repair_tx(uuid, date, text, text, bigint, boolean, uuid) to authenticated;

-- 維修紀錄被刪掉時，掛在它上面的回報回到「待處理」（不然回報會指向一筆不存在的維修）
create or replace function public._asset_report_reopen()
returns trigger language plpgsql security definer set search_path to 'public' as $$
begin
  if new.deleted_at is not null and old.deleted_at is null then
    update fin_asset_reports set status = 'open', repair_event_id = null, resolved_at = null,
                                 resolved_by_staff_id = null, resolve_note = null
     where repair_event_id = new.id and status = 'repaired';
  end if;
  return new;
end $$;
revoke execute on function public._asset_report_reopen() from public, anon, authenticated;
drop trigger if exists trg_asset_event_reopen_report on public.fin_asset_events;
create trigger trg_asset_event_reopen_report after update of deleted_at on public.fin_asset_events
  for each row execute function public._asset_report_reopen();

-- ⑨ 首頁「要處理的事」多一項 ---------------------------------------------
create or replace function public.admin_home_tx(p_store uuid DEFAULT NULL::uuid, p_cmp text DEFAULT 'week'::text)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $function$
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
                           and a.store_id = any(v_stores))),
    'live', jsonb_build_object(
      'open_tables', (select count(distinct ts.table_id) from table_sessions ts
                       where ts.store_id = any(v_stores) and ts.status = 'open' and ts.deleted_at is null),
      'tables', (select count(*) from tables t
                  where t.store_id = any(v_stores) and t.is_active and t.deleted_at is null),
      'waiting', (select count(*) from match_queue_players p
                    join match_queues q on q.id = p.queue_id join members m on m.id = p.member_id
                   where q.store_id = any(v_stores) and q.status = 'waiting' and p.left_at is null and not m.is_test)));
end $function$;

-- ── 驗證段（單一 SELECT，不 raise；跑完另外查一次線上）────────────────────
select
  case when exists (select 1 from pg_class where oid = 'public.fin_asset_reports'::regclass and relrowsecurity)
        and not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'fin_asset_reports')
       then '✅' else '🔴' end || ' ① 回報表：RLS 開、0 policy' as "①",
  (select case when count(*) = 6 then '✅' else '🔴' end || ' ② 前端要叫的 6 支：authenticated 叫得動 ' || count(*) || '/6'
     from unnest(array['public._asset_scan_ok(text)', 'public.staff_scan_asset_tx(text)',
                       'public.staff_report_asset_tx(uuid,text,text[])', 'public.admin_fin_asset_reports_tx(uuid)',
                       'public.admin_fin_asset_report_dismiss_tx(uuid,text)',
                       'public.admin_fin_asset_repair_tx(uuid,date,text,text,bigint,boolean,uuid)']) f
    where has_function_privilege('authenticated', f::regprocedure, 'execute')) as "②",
  (select case when count(*) = 0 then '✅' else '🔴' end || ' ③ anon 或 PUBLIC 叫得動的新函式：' || count(*) || ' 支'
     from pg_proc p
    where p.pronamespace = 'public'::regnamespace
      and p.proname in ('_asset_scan_ok', 'staff_scan_asset_tx', 'staff_report_asset_tx', 'admin_fin_asset_reports_tx',
                        'admin_fin_asset_report_dismiss_tx', 'admin_fin_asset_repair_tx', '_asset_report_reopen')
      and (p.proacl is null or exists (select 1 from aclexplode(p.proacl) a
                                        where a.grantee in (0, 'anon'::regrole::oid) and a.privilege_type = 'EXECUTE'))) as "③",
  (select case when count(*) = 1 then '✅' else '🔴' end || ' ④ 登記維修只剩 1 個版本（' || count(*) || '），有 p_report'
     from pg_proc where pronamespace = 'public'::regnamespace and proname = 'admin_fin_asset_repair_tx'
      and pg_get_function_identity_arguments(oid) like '%p_report uuid') as "④",
  case when pg_get_functiondef('public._asset_file_ok(text,boolean)'::regprocedure) like '%_asset_scan_ok%'
        and pg_get_functiondef('public.admin_fin_asset_card_tx(uuid)'::regprocedure) like '%fin_asset_reports%'
        and pg_get_functiondef('public.admin_home_tx(uuid,text)'::regprocedure) like '%asset_reports%'
       then '✅' else '🔴' end || ' ⑤ 檔案權限、財產卡、首頁都換成新版' as "⑤",
  (select case when count(*) = 1 then '✅' else '🔴' end || ' ⑥ 刪維修紀錄會把回報放回待處理（觸發器 ' || count(*) || '）'
     from pg_trigger where tgname = 'trg_asset_event_reopen_report' and not tgisinternal) as "⑥",
  /* 掃碼頁不可以回任何金額：函式本體不碰付款表，也不引用 cost／amount（逐字掃程式碼，不是註解）*/
  (select case when n = 0 then '✅' else '🔴' end || ' ⑦ 掃碼頁的程式碼沒碰金額（命中 ' || n || ' 行）'
     from (select count(*) as n
             from regexp_split_to_table(pg_get_functiondef('public.staff_scan_asset_tx(text)'::regprocedure), E'\n') l
            where l !~ '^\s*--' and l ~ '(fin_entries|_fin_asset_calc|''amount''|''cost''|invoice_no)') z) as "⑦";
