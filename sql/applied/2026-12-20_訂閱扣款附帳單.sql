-- ============================================================
-- 訂閱扣款附帳單（2026-12-20 使用者看過預覽說「推」）
--
-- 每一筆扣款可以附一個檔（帳單或發票的 PDF、照片），在「填實際金額」的視窗裡附，扣款紀錄那一列畫迴紋針＋檔名
-- · 檔案放財產卡同一個不公開的 bucket asset-files，路徑 <機構>/subs/<扣款 id>/<亂數>.<副檔名>
-- · 權限：有財務權限的人才能傳（finance.write）、才能看（finance.read）—— 加在 _asset_file_ok，財產那幾條原封不動
-- · 一筆扣款只附一個檔：換檔或拿掉時，後端回舊路徑，前端把舊檔從空間刪掉
-- ============================================================

alter table public.sub_charges add column if not exists file_path text;
alter table public.sub_charges add column if not exists file_name text;
alter table public.sub_charges drop constraint if exists sub_charges_file_name_len;
alter table public.sub_charges add constraint sub_charges_file_name_len check (char_length(file_name) <= 200);

-- 1. 檔案空間的權限：多一種「訂閱扣款的帳單」
create or replace function public._asset_file_ok(p_name text, p_write boolean)
returns boolean
language sql
stable security definer
set search_path to 'public'
as $$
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
     )
$$;

-- 2. 附檔、換檔、拿掉：p_path 給 null ＝ 拿掉。回 old_path（前端把舊檔刪掉）
create or replace function public.admin_sub_charge_file_tx(p_id uuid, p_path text, p_name text)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $$
declare v_org uuid := public.current_org_id(); v_staff uuid := (select staff_id from public.current_staff()); v_old text;
begin
  if not coalesce(public.can('finance.write'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長可以附帳單');
  end if;
  if p_path is not null and p_path not like v_org::text || '/subs/' || p_id::text || '/%' then
    return jsonb_build_object('ok', false, 'reason', 'bad_path', 'message', '檔案位置不對，請重新上傳');
  end if;
  select file_path into v_old from sub_charges where id = p_id and org_id = v_org and deleted_at is null for update;
  if not found then return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這一筆扣款，請重新整理'); end if;
  update sub_charges
     set file_path = p_path,
         file_name = case when p_path is null then null else left(coalesce(nullif(trim(p_name), ''), '帳單'), 200) end,
         updated_by_staff_id = v_staff, updated_at = now()
   where id = p_id;
  return jsonb_build_object('ok', true, 'old_path', case when v_old is distinct from p_path then v_old end);
end $$;
revoke execute on function public.admin_sub_charge_file_tx(uuid, text, text) from public;
revoke execute on function public.admin_sub_charge_file_tx(uuid, text, text) from anon;
grant execute on function public.admin_sub_charge_file_tx(uuid, text, text) to authenticated;

-- 3. 訂閱頁多回 org（組檔案路徑用）與每一筆扣款的 file
do $$
declare v_def text; v_n int;
  a_old text := '''estimated'', h.estimated)';
  a_new text := '''estimated'', h.estimated, ''file'', case when h.file_path is not null then jsonb_build_object(''path'', h.file_path, ''name'', h.file_name) end)';
  b_old text := 'select c.id, c.charge_on, coalesce(e.amount, c.amount) as amt, c.estimated';
  b_new text := 'select c.id, c.charge_on, coalesce(e.amount, c.amount) as amt, c.estimated, c.file_path, c.file_name';
  c_old text := '''ok'', true, ''today'', v_today,';
  c_new text := '''ok'', true, ''org'', v_org, ''today'', v_today,';
begin
  v_def := pg_get_functiondef('public.admin_subs_tx()'::regprocedure);
  v_n := (length(v_def) - length(replace(v_def, a_old, ''))) / length(a_old);
  if v_n <> 1 then raise exception 'admin_subs_tx 的 estimated 那一段預期 1 處，找到 % 處', v_n; end if;
  v_n := (length(v_def) - length(replace(v_def, b_old, ''))) / length(b_old);
  if v_n <> 1 then raise exception 'admin_subs_tx 的扣款查詢預期 1 處，找到 % 處', v_n; end if;
  v_n := (length(v_def) - length(replace(v_def, c_old, ''))) / length(c_old);
  if v_n <> 1 then raise exception 'admin_subs_tx 的開頭預期 1 處，找到 % 處', v_n; end if;
  execute replace(replace(replace(v_def, a_old, a_new), b_old, b_new), c_old, c_new);
end $$;

-- ── 驗證（單一 SELECT）──
select
  (select count(*) = 2 from information_schema.columns where table_schema = 'public' and table_name = 'sub_charges' and column_name in ('file_path', 'file_name')) as "① 扣款多兩欄",
  (select pg_get_functiondef('public._asset_file_ok(text,boolean)'::regprocedure) like '%''subs''%'
      and pg_get_functiondef('public._asset_file_ok(text,boolean)'::regprocedure) like '%_asset_scan_ok%') as "② 檔案權限多一種、財產那幾條還在",
  (exists (select 1 from pg_proc pr, aclexplode(pr.proacl) a where pr.oid = 'public.admin_sub_charge_file_tx(uuid,text,text)'::regprocedure
            and a.grantee = 'authenticated'::regrole::oid and a.privilege_type = 'EXECUTE')
   and not exists (select 1 from pg_proc pr, aclexplode(pr.proacl) a where pr.oid = 'public.admin_sub_charge_file_tx(uuid,text,text)'::regprocedure
            and a.grantee in (0, 'anon'::regrole::oid))) as "③ 附檔函式只有登入的人叫得到",
  (select pg_get_functiondef('public.admin_subs_tx()'::regprocedure) like '%''file'', case when h.file_path%'
      and pg_get_functiondef('public.admin_subs_tx()'::regprocedure) like '%''org'', v_org%') as "④ 訂閱頁回傳 org 與 file";
