/* ============================================================
   財產處分（報廢或出售）與撤銷處分 —— 取代「直接改狀態」
   2026-12-09 使用者問「使用中、報廢、移轉、登記維修、出售要整合嗎？世界級怎麼做」→ 照建議改（「好」）

   世界級（SAP 固定資產、Oracle、NetSuite、Asset Panda）的做法：
     狀態只顯示，是「動作」的結果；動作只有 移轉／登記維修／處分。
   · 處分：選報廢或出售；日期必填；出售要填賣價。處分那一刻把帳面價值記下來 ⇒ 處分損益 ＝ 賣價 − 帳面價值
   · 撤銷處分：處分錯了才用，原因必填，記進修改紀錄；狀態回到使用中、恢復提折舊
   · 不再有「把狀態直接改回使用中」這條路 ⇒ 舊的 admin_fin_asset_status_tx 刪掉（前端同批改成叫新的兩支）

   🔴 這三筆已經處分的不動（LV-019、LV-028、LV-030）：它們沒有賣價、沒有帳面價值快照，畫面照舊只顯示日期與原因。
      LV-028 的處分日期是空的（12-06 那時允許「不確定就留空」）；從今天起處分一律要填日期。
   ⚠ 處分損益今天只顯示在財產卡上，還沒進每月損益（那是營業外收支，等做每月損益的「營業外」那一段再接）
   ============================================================ */

-- ① 賣價與帳面價值快照 ----------------------------------------------------
alter table public.fin_assets add column if not exists disposal_amount bigint check (disposal_amount >= 0);
alter table public.fin_assets add column if not exists disposal_book bigint check (disposal_book >= 0);
comment on column public.fin_assets.disposal_amount is '出售的賣價（含稅實收）。報廢是 null。2026-12-09';
comment on column public.fin_assets.disposal_book is '處分那一刻的帳面價值（處分損益 ＝ 賣價 − 這個）。2026-12-09 之前處分的是 null';

alter table public.fin_assets drop constraint if exists fin_assets_in_use_no_disposal;
alter table public.fin_assets add constraint fin_assets_in_use_no_disposal check (
  status <> 'in_use' or (disposed_on is null and disposal_note is null and disposal_amount is null and disposal_book is null));
alter table public.fin_assets drop constraint if exists fin_assets_sale_amount;
alter table public.fin_assets add constraint fin_assets_sale_amount check (status = 'sold' or disposal_amount is null);

-- ② 修改紀錄：多記賣價，多一種「撤銷處分」 -------------------------------------
alter table public.fin_asset_audit drop constraint if exists fin_asset_audit_action_check;
alter table public.fin_asset_audit add constraint fin_asset_audit_action_check
  check (action in ('create', 'update', 'link', 'unlink', 'delete', 'reinstate'));

create or replace function public._fin_asset_audit_row()
returns trigger language plpgsql security definer set search_path to 'public' as $function$
declare
  v_staff uuid := (select staff_id from public.current_staff());
  v_o jsonb; v_n jsonb; f text;
  -- 記哪些欄位（updated_at、updated_by 這類自己會變的不記）；12-09 加 disposal_amount
  v_fields text[] := array['name','spec','qty','unit','account','treatment','acquired_on','in_service_on','useful_years',
                           'status','disposed_on','disposal_note','disposal_amount','location','place_store_id','place_id','note',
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
end $function$;

-- ③ 處分 ------------------------------------------------------------
create or replace function public.admin_fin_asset_dispose_tx(p_id uuid, p_kind text, p_date date, p_amount bigint, p_note text)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare
  v_org   uuid := public.current_org_id();
  v_staff uuid := (select staff_id from public.current_staff());
  v_today date := (now() at time zone 'Asia/Taipei')::date;
  v_note  text := nullif(btrim(coalesce(p_note, '')), '');
  a       fin_assets%rowtype;
  v_book  bigint;
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以處分財產');
  end if;
  select * into a from fin_assets where id = p_id and org_id = v_org and deleted_at is null for update;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這項財產，可能已經被刪除');
  end if;
  if a.status <> 'in_use' then
    return jsonb_build_object('ok', false, 'reason', 'already', 'message', '這項財產已經處分過了');
  end if;
  if p_kind is null or p_kind not in ('disposed', 'sold') then
    return jsonb_build_object('ok', false, 'reason', 'bad_kind', 'message', '請選報廢或出售');
  end if;
  if p_date is null or p_date > v_today or p_date < a.acquired_on then
    return jsonb_build_object('ok', false, 'reason', 'bad_date', 'message', '日期要填，不能是未來，也不能早於取得日期');
  end if;
  if p_kind = 'sold' and (p_amount is null or p_amount <= 0) then
    return jsonb_build_object('ok', false, 'reason', 'no_amount', 'message', '出售要填賣了多少錢');
  end if;
  if p_kind = 'disposed' and p_amount is not null then
    return jsonb_build_object('ok', false, 'reason', 'bad_amount', 'message', '報廢不填金額；有賣錢請選出售');
  end if;
  if char_length(coalesce(v_note, '')) > 200 then
    return jsonb_build_object('ok', false, 'reason', 'too_long', 'message', '說明 200 字以內');
  end if;

  update fin_assets
     set status = p_kind, disposed_on = p_date, disposal_note = v_note,
         disposal_amount = case when p_kind = 'sold' then p_amount end,
         updated_by_staff_id = v_staff, updated_at = now()
   where id = a.id;
  -- 處分那一刻的帳面價值：狀態改好之後算（折舊提到處分那個月為止）
  select k.book into v_book from public._fin_asset_calc(v_org, a.store_id, p_date) k where k.asset_id = a.id;
  update fin_assets set disposal_book = greatest(coalesce(v_book, 0), 0) where id = a.id;

  return jsonb_build_object('ok', true, 'book', greatest(coalesce(v_book, 0), 0),
                            'gain', case when p_kind = 'sold' then p_amount - greatest(coalesce(v_book, 0), 0) end);
end $$;
revoke execute on function public.admin_fin_asset_dispose_tx(uuid, text, date, bigint, text) from public, anon;
grant  execute on function public.admin_fin_asset_dispose_tx(uuid, text, date, bigint, text) to authenticated;

-- ④ 撤銷處分 ----------------------------------------------------------
create or replace function public.admin_fin_asset_reinstate_tx(p_id uuid, p_reason text)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare
  v_org    uuid := public.current_org_id();
  v_staff  uuid := (select staff_id from public.current_staff());
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
  a        fin_assets%rowtype;
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以撤銷處分');
  end if;
  select * into a from fin_assets where id = p_id and org_id = v_org and deleted_at is null for update;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這項財產，可能已經被刪除');
  end if;
  if a.status = 'in_use' then
    return jsonb_build_object('ok', false, 'reason', 'not_disposed', 'message', '這項財產還在使用中，沒有處分可以撤銷');
  end if;
  if v_reason is null then
    return jsonb_build_object('ok', false, 'reason', 'no_reason', 'message', '請寫為什麼要撤銷');
  end if;
  if char_length(v_reason) > 200 then
    return jsonb_build_object('ok', false, 'reason', 'too_long', 'message', '原因 200 字以內');
  end if;
  -- 先記原因，再改回使用中（觸發器會另外記下每一欄的前後值）
  insert into fin_asset_audit (org_id, asset_id, staff_id, action, field, old_value, new_value)
  values (v_org, a.id, v_staff, 'reinstate', 'reason', a.status, v_reason);
  update fin_assets
     set status = 'in_use', disposed_on = null, disposal_note = null, disposal_amount = null, disposal_book = null,
         updated_by_staff_id = v_staff, updated_at = now()
   where id = a.id;
  return jsonb_build_object('ok', true);
end $$;
revoke execute on function public.admin_fin_asset_reinstate_tx(uuid, text) from public, anon;
grant  execute on function public.admin_fin_asset_reinstate_tx(uuid, text) to authenticated;

-- ⑤ 財產卡多回處分的賣價與帳面價值 ---------------------------------------------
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
    -- 🆕 12-09 處分：賣價與處分當下的帳面價值（12-09 之前處分的兩個都是 null）
    'disposal', (select jsonb_build_object('amount', a.disposal_amount, 'book', a.disposal_book,
                                           'gain', case when a.status = 'sold' and a.disposal_book is not null
                                                        then a.disposal_amount - a.disposal_book end)
                   from fin_assets a where a.id = p_id),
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
    -- 12-09 店員掃標籤回報的問題：待處理的在前面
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

-- ⑥ 舊的「直接改狀態」收掉（前端同批改叫上面兩支）--------------------------------
drop function if exists public.admin_fin_asset_status_tx(uuid, text, date, text);

-- ── 驗證段（單一 SELECT，不 raise；跑完另外查一次線上）────────────────────
select
  (select case when count(*) = 2 then '✅' else '🔴' end || ' ① 新欄位 ' || count(*) || '/2（賣價、帳面價值快照）'
     from information_schema.columns
    where table_schema = 'public' and table_name = 'fin_assets' and column_name in ('disposal_amount', 'disposal_book')) as "①",
  (select case when count(*) = 2 then '✅' else '🔴' end || ' ② 處分、撤銷處分：authenticated 叫得動 ' || count(*) || '/2'
     from unnest(array['public.admin_fin_asset_dispose_tx(uuid,text,date,bigint,text)',
                       'public.admin_fin_asset_reinstate_tx(uuid,text)']) f
    where has_function_privilege('authenticated', f::regprocedure, 'execute')) as "②",
  (select case when count(*) = 0 then '✅' else '🔴' end || ' ③ anon 或 PUBLIC 叫得動：' || count(*) || ' 支'
     from pg_proc p where p.pronamespace = 'public'::regnamespace
      and p.proname in ('admin_fin_asset_dispose_tx', 'admin_fin_asset_reinstate_tx')
      and (p.proacl is null or exists (select 1 from aclexplode(p.proacl) a
                                        where a.grantee in (0, 'anon'::regrole::oid) and a.privilege_type = 'EXECUTE'))) as "③",
  (select case when count(*) = 0 then '✅' else '🔴' end || ' ④ 舊的直接改狀態收掉了（剩 ' || count(*) || ' 支）'
     from pg_proc where pronamespace = 'public'::regnamespace and proname = 'admin_fin_asset_status_tx') as "④",
  (select case when count(*) = 3 then '✅' else '🔴' end || ' ⑤ 已經處分的 3 項沒被動到（' || count(*) || '）'
     from fin_assets where status <> 'in_use' and disposal_amount is null and disposal_book is null and deleted_at is null) as "⑤",
  case when pg_get_functiondef('public.admin_fin_asset_card_tx(uuid)'::regprocedure) like '%disposal_book%'
        and pg_get_functiondef('public.admin_fin_asset_card_tx(uuid)'::regprocedure) like '%fin_asset_reports%'
        and pg_get_functiondef('public._fin_asset_audit_row()'::regprocedure) like '%disposal_amount%'
       then '✅' else '🔴' end || ' ⑥ 財產卡回處分資料（回報那段還在）、修改紀錄會記賣價' as "⑥";
