-- ============================================================
-- 2026-12-09 同一張發票對多筆付款（財產卡「文件」分頁）
-- 使用者：「這些如果是發票同一張呢」→ 看過預覽 https://claude.ai/artifact/Sqw9LJ6S47fGdc17pZrXHa →「都推」
-- 同日再精簡（使用者：「應該建一個主項目，其他子項目，發票只要傳一次，要刪就全部刪」）：
--   一個檔案（一個 path）＝ 一張發票，是主項目；它掛到哪幾筆付款，fin_asset_files 就有幾列（path 相同）＝ 子項目。
--   上傳一次，上傳當下勾它還涵蓋哪幾筆付款；要刪就整張刪，所有付款一起變回「還沒上傳」。
--   ⇒ 不再有「只從這一筆拿掉」，刪除函式不用改簽名。
--
--   ① admin_fin_asset_file_share_tx(p_id, p_entries)：把剛上傳的發票也掛到同一項財產的其他付款
--   ② admin_fin_asset_file_delete_tx(p_id)：同一個 path 的列全部拿掉，回傳 path（前端刪儲存空間的檔）
--        簽名沒變 ⇒ create or replace，grant 保留
--   ③ admin_fin_asset_file_restore_tx(p_id)：「復原」（後台確認動作統一第 1 級，照片用）
--        https://claude.ai/artifact/Q9zBixRNp7CZL5wTNAUbGK
-- 只限同一項財產自己的付款（第一版；跨財產共用再加）。
-- ============================================================

create or replace function public.admin_fin_asset_file_share_tx(p_id uuid, p_entries uuid[])
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_org uuid := public.current_org_id();
  f     fin_asset_files%rowtype;
  v_n   int := 0;
  e     uuid;
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以上傳');
  end if;
  select * into f from fin_asset_files where id = p_id and org_id = v_org and deleted_at is null;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這個檔案，可能已經刪掉了');
  end if;
  if f.kind <> 'doc' then
    return jsonb_build_object('ok', false, 'reason', 'bad_kind', 'message', '只有憑證可以共用');
  end if;
  foreach e in array coalesce(p_entries, '{}'::uuid[]) loop
    -- 只收同一項財產、還在的付款；已經掛著同一個檔案的跳過
    continue when e is null or e = f.entry_id;
    continue when not exists (select 1 from fin_entries where id = e and asset_id = f.asset_id and deleted_at is null);
    continue when exists (select 1 from fin_asset_files where entry_id = e and path = f.path and deleted_at is null);
    insert into fin_asset_files (org_id, asset_id, entry_id, kind, path, name, mime, size, created_by_staff_id)
    values (f.org_id, f.asset_id, e, f.kind, f.path, f.name, f.mime, f.size, (select staff_id from public.current_staff()));
    v_n := v_n + 1;
  end loop;
  return jsonb_build_object('ok', true, 'added', v_n);
end $$;

revoke execute on function public.admin_fin_asset_file_share_tx(uuid, uuid[]) from public, anon;
grant  execute on function public.admin_fin_asset_file_share_tx(uuid, uuid[]) to authenticated;

-- ② 刪除：整張刪（同一個 path 的每一列）。簽名跟線上一樣，create or replace 不會丟 grant
create or replace function public.admin_fin_asset_file_delete_tx(p_id uuid)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_org  uuid := public.current_org_id();
  v_path text;
  v_n    int;
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以刪除');
  end if;
  select path into v_path from fin_asset_files where id = p_id and org_id = v_org and deleted_at is null;
  if v_path is null then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這個檔案，可能已經刪掉了');
  end if;
  update fin_asset_files set deleted_at = now() where org_id = v_org and path = v_path and deleted_at is null;
  get diagnostics v_n = row_count;
  return jsonb_build_object('ok', true, 'path', v_path, 'removed', v_n);
end $$;

-- ③ 復原：10 分鐘內拿掉的，連同同一次拿掉的（同一個 path、同一個時間）一起放回
create or replace function public.admin_fin_asset_file_restore_tx(p_id uuid)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  v_org uuid := public.current_org_id();
  f     fin_asset_files%rowtype;
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以復原');
  end if;
  select * into f from fin_asset_files where id = p_id and org_id = v_org;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這個檔案');
  end if;
  if f.deleted_at is null then
    return jsonb_build_object('ok', true, 'already', true);
  end if;
  if f.deleted_at < now() - interval '10 minutes' then
    return jsonb_build_object('ok', false, 'reason', 'too_late', 'message', '拿掉超過 10 分鐘了，請重新上傳');
  end if;
  if not exists (select 1 from fin_assets where id = f.asset_id and deleted_at is null) then
    return jsonb_build_object('ok', false, 'reason', 'gone', 'message', '這項財產已經不在了，請重新上傳');
  end if;
  update fin_asset_files x set deleted_at = null
   where x.org_id = v_org and x.path = f.path and x.deleted_at = f.deleted_at
     and (x.entry_id is null or exists (select 1 from fin_entries e where e.id = x.entry_id and e.deleted_at is null));
  return jsonb_build_object('ok', true);
end $$;

revoke execute on function public.admin_fin_asset_file_restore_tx(uuid) from public, anon;
grant  execute on function public.admin_fin_asset_file_restore_tx(uuid) to authenticated;

-- ── 驗證（單一 SELECT；不 raise，硬規則 1.8）────────────────
select
  (select case when count(*) = 1 then '✅' else '🔴 ' || count(*) end from pg_proc
    where pronamespace = 'public'::regnamespace and proname = 'admin_fin_asset_file_share_tx')        as "① 共用函式 1 個版本",
  (select case when count(*) = 1 then '✅' else '🔴 ' || count(*) end from pg_proc
    where pronamespace = 'public'::regnamespace and proname = 'admin_fin_asset_file_restore_tx')      as "② 復原函式 1 個版本",
  (select case when count(*) = 1 and bool_and(pg_get_function_identity_arguments(oid) = 'p_id uuid')
                then '✅' else '🔴 ' || string_agg(pg_get_function_identity_arguments(oid), ' | ') end
     from pg_proc where pronamespace = 'public'::regnamespace and proname = 'admin_fin_asset_file_delete_tx') as "③ 刪除函式簽名沒變",
  (select case when bool_and(prosecdef) then '✅' else '🔴 不是 DEFINER' end from pg_proc
    where pronamespace = 'public'::regnamespace and proname in ('admin_fin_asset_file_share_tx', 'admin_fin_asset_file_delete_tx', 'admin_fin_asset_file_restore_tx')) as "④ DEFINER",
  (select case when count(*) = 3 and bool_and(has_function_privilege('authenticated', oid, 'execute')) then '✅' else '🔴 後台叫不動' end from pg_proc
    where pronamespace = 'public'::regnamespace and proname in ('admin_fin_asset_file_share_tx', 'admin_fin_asset_file_delete_tx', 'admin_fin_asset_file_restore_tx')) as "⑤ authenticated 叫得動",
  (select case when bool_or(has_function_privilege('anon', oid, 'execute')) then '🔴 anon 叫得動' else '✅' end from pg_proc
    where pronamespace = 'public'::regnamespace and proname in ('admin_fin_asset_file_share_tx', 'admin_fin_asset_file_delete_tx', 'admin_fin_asset_file_restore_tx')) as "⑥ anon 叫不動",
  (select case when pg_get_functiondef(oid) ~ 'path = v_path and deleted_at is null' then '✅' else '🔴' end from pg_proc
    where pronamespace = 'public'::regnamespace and proname = 'admin_fin_asset_file_delete_tx') as "⑦ 刪除是整張刪";
