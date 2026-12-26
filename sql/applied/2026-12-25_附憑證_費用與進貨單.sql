/* ============================================================
   附憑證：費用明細與進貨單可以附照片或 PDF（2026-12-25 使用者：「做預覽」→「推 然後 sql 給我」）

   做什麼
     · 新表 fin_vouchers：一個檔案一列。手動登記的費用掛在那一筆費用；進貨單來的掛在進貨單，
       它帶進費用明細的那幾筆都看到同一份
     · 種類（統一發票／收據／沒有憑證）沿用 fin_entries.voucher，沒有另開欄位
     · 要不要憑證、還缺不缺，只有 _vc_entry／_vc_receipt 兩支在算，畫面只畫

   規則
     · 不用憑證的：薪資（正職、兼職、獎金）、訂閱與合約自動記的（檔案附在那兩頁）、退貨、調撥
     · 今天（跑這份 SQL 的那一天）起的費用才會標「缺憑證」；之前的舊帳不追，但可以補附
     · 月結廠商的進貨單：登記帳單之後才算缺；同一張帳單裡任何一張附了，整張帳單都算有
     · 供應商設定成「沒有憑證」的（市場攤販）不用每次寫原因
     · 店長：自己店的進貨單可以附、可以改種類；發票打得開，收據打不開（個人收據上有身分證字號），
       只能刪自己附的。費用明細只有總部與執行長
     · 已經月結的月份：可以補附，不能刪

   改到的既有函式（從線上版一處一處換，換不到就整份停住、什麼都不改）：
     admin_fin_month_tx、admin_fin_range_tx、admin_inv_overview_tx、admin_inv_receipts_tx、admin_inv_receipt_tx、
     admin_inv_po_tx、_fin_close_detail（月結檢查多一項）、_fin_export_core（憑證檔 zip 加進來）、_asset_file_ok（整支重寫）
   ============================================================ */

-- ── 1. 資料 ─────────────────────────────────────────────────
create table if not exists public.fin_vouchers (
  id                  uuid primary key default gen_random_uuid(),
  org_id              uuid not null references public.orgs(id),
  store_id            uuid not null references public.stores(id),
  entry_id            uuid references public.fin_entries(id) on delete cascade,
  receipt_id          uuid references public.inv_receipts(id) on delete cascade,
  path                text not null unique,
  name                text not null check (char_length(name) between 1 and 120),
  created_by_staff_id uuid references public.staff(id),
  created_at          timestamptz not null default now(),
  deleted_at          timestamptz,
  deleted_by_staff_id uuid references public.staff(id),
  constraint fin_vouchers_one_target check ((entry_id is null) <> (receipt_id is null))
);
comment on table public.fin_vouchers is '費用與進貨單的憑證檔（照片或 PDF），檔案在不公開的 bucket asset-files，路徑 <機構>/voucher/<門市>/<亂數>。只從函式讀寫（0 policy）';
create index if not exists ix_fin_vouchers_entry   on public.fin_vouchers (entry_id)   where deleted_at is null;
create index if not exists ix_fin_vouchers_receipt on public.fin_vouchers (receipt_id) where deleted_at is null;
alter table public.fin_vouchers enable row level security;

alter table public.fin_categories add column if not exists no_voucher boolean not null default false;
comment on column public.fin_categories.no_voucher is '這個細項不用附憑證（薪資看薪資表）';
update public.fin_categories set no_voucher = true where code in ('pay_salary', 'pay_hourly', 'pay_bonus') and not no_voucher;

alter table public.orgs add column if not exists fin_voucher_from date;
comment on column public.orgs.fin_voucher_from is '這一天起的費用與進貨單沒有憑證才標「缺憑證」；之前的舊帳不追';
update public.orgs set fin_voucher_from = (now() at time zone 'Asia/Taipei')::date where fin_voucher_from is null;

-- ── 2. 共用的判斷（前端叫不到） ─────────────────────────────
/* 上傳路徑用的機構、買東西要報的統編（統編是 8 碼數字才回，還沒填就不顯示） */
create or replace function public._vc_head(p_store uuid) returns jsonb
language sql stable security definer set search_path to 'public' as $f$
  select jsonb_build_object('org', s.org_id,
           'buyer', (select jsonb_build_object('name', l.name, 'tax_id', l.tax_id) from legal_entities l
                      where l.id = s.entity_id and l.tax_id ~ '^[0-9]{8}$'))
    from stores s where s.id = p_store
$f$;

/* 進貨單的憑證。p_open ＝ 看得到全部檔案（總部）；false 時收據只給檔名、不給路徑 */
create or replace function public._vc_receipt(p_receipt uuid, p_open boolean) returns jsonb
language sql stable security definer set search_path to 'public' as $f$
  with r as (
    select x.*, s.voucher as sup_vc, o.fin_voucher_from as vc_from
      from inv_receipts x join orgs o on o.id = x.org_id left join inv_suppliers s on s.id = x.supplier_id
     where x.id = p_receipt),
  e as (
    select y.voucher, y.voucher_note from fin_entries y
     where y.receipt_id = p_receipt and y.source = 'receipt' order by (y.deleted_at is not null), y.created_at limit 1),
  k as (
    select coalesce((select e.voucher from e), case when r.invoice_no is not null then 'invoice' end, r.sup_vc, 'invoice') as kind,
           coalesce((select e.voucher_note from e), case when r.sup_vc = 'none' then '供應商設定為沒有憑證' end) as note
      from r),
  f as (
    select v.* from fin_vouchers v, r
     where v.deleted_at is null
       and (v.receipt_id = r.id or (r.bill_id is not null and v.receipt_id in (select b.id from inv_receipts b where b.bill_id = r.bill_id))))
  select jsonb_build_object(
    'kind', k.kind,
    'note', case when k.kind = 'none' then k.note end,
    'files', (select coalesce(jsonb_agg(jsonb_build_object('id', f.id, 'name', f.name,
                       'path', case when p_open or k.kind = 'invoice' then f.path end,
                       'by', (select st.name from staff st where st.id = f.created_by_staff_id),
                       'on', to_char(f.created_at at time zone 'Asia/Taipei', 'MM/DD')) order by f.created_at), '[]'::jsonb) from f),
    'miss', r.status = 'posted' and not r.is_history and r.vc_from is not null and r.received_on >= r.vc_from
            and (not r.pay_later or r.bill_id is not null)
            and case when k.kind = 'none' then k.note is null else not exists (select 1 from f) end)
    from r, k
$f$;

/* 一筆費用的憑證；不用憑證的回 null。進貨單來的回那張進貨單的 */
create or replace function public._vc_entry(p_entry uuid) returns jsonb
language sql stable security definer set search_path to 'public' as $f$
  select case
    when e.receipt_id is not null then public._vc_receipt(e.receipt_id, true)
    else (
      select jsonb_build_object(
        'kind', k.kind,
        'note', case when k.kind = 'none' then k.note end,
        'files', (select coalesce(jsonb_agg(jsonb_build_object('id', f.id, 'name', f.name, 'path', f.path,
                           'by', (select st.name from staff st where st.id = f.created_by_staff_id),
                           'on', to_char(f.created_at at time zone 'Asia/Taipei', 'MM/DD')) order by f.created_at), '[]'::jsonb)
                    from fin_vouchers f where f.entry_id = e.id and f.deleted_at is null),
        'miss', o.fin_voucher_from is not null and e.entry_date >= o.fin_voucher_from
                and case when k.kind = 'none' then k.note is null
                         else not exists (select 1 from fin_vouchers f where f.entry_id = e.id and f.deleted_at is null) end)
        from (select coalesce(e.voucher, s.voucher, 'invoice') as kind,
                     coalesce(e.voucher_note, case when s.voucher = 'none' then '付款對象設定為沒有憑證' end) as note
                from (select 1) one left join inv_suppliers s on s.id = e.supplier_id) k)
    end
    from fin_entries e
    join orgs o on o.id = e.org_id
    join fin_categories c on c.code = e.category_code
   where e.id = p_entry and e.kind = 'expense' and e.deleted_at is null
     and e.source in ('manual', 'import', 'carried', 'receipt') and not c.no_voucher
$f$;

revoke execute on function public._vc_head(uuid), public._vc_receipt(uuid, boolean), public._vc_entry(uuid) from public;
revoke execute on function public._vc_head(uuid), public._vc_receipt(uuid, boolean), public._vc_entry(uuid) from anon, authenticated;

-- ── 3. 附上、刪除、改種類 ────────────────────────────────────
create or replace function public.admin_fin_voucher_add_tx(p_entry uuid, p_receipt uuid, p_path text, p_name text) returns jsonb
language plpgsql security definer set search_path to 'public' as $f$
declare
  v_org   uuid := public.current_org_id();
  v_staff uuid := (select staff_id from public.current_staff());
  v_store uuid;
begin
  if (p_entry is null) = (p_receipt is null) then
    return jsonb_build_object('ok', false, 'reason', 'bad_target', 'message', '沒有指定要附在哪一筆');
  end if;
  if p_entry is not null then
    if not public.can('finance.write') then
      return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長可以附費用的憑證');
    end if;
    select e.store_id into v_store from fin_entries e
     where e.id = p_entry and e.org_id = v_org and e.kind = 'expense' and e.receipt_id is null and e.deleted_at is null for update;
  else
    select r.store_id into v_store from inv_receipts r
     where r.id = p_receipt and r.org_id = v_org and r.status = 'posted' for update;
  end if;
  if v_store is null then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這一筆，可能已經刪除或作廢');
  end if;
  if not public._inv_can(v_store) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與這間店的店長可以附憑證');
  end if;
  if p_path is null or p_path not like v_org::text || '/voucher/' || v_store::text || '/%'
     or not exists (select 1 from storage.objects o where o.bucket_id = 'asset-files' and o.name = p_path) then
    return jsonb_build_object('ok', false, 'reason', 'bad_path', 'message', '檔案沒有上傳成功，請再試一次');
  end if;
  if (select count(*) from fin_vouchers f where f.deleted_at is null and (f.entry_id = p_entry or f.receipt_id = p_receipt)) >= 10 then
    return jsonb_build_object('ok', false, 'reason', 'too_many', 'message', '一筆最多附 10 個檔案');
  end if;
  insert into fin_vouchers (org_id, store_id, entry_id, receipt_id, path, name, created_by_staff_id)
  values (v_org, v_store, p_entry, p_receipt, p_path, left(coalesce(nullif(btrim(p_name), ''), '憑證'), 120), v_staff);
  return jsonb_build_object('ok', true);
exception when unique_violation then
  return jsonb_build_object('ok', false, 'reason', 'dup', 'message', '這個檔案已經附過了');
end $f$;

create or replace function public.admin_fin_voucher_delete_tx(p_file uuid) returns jsonb
language plpgsql security definer set search_path to 'public' as $f$
declare
  v_staff uuid := (select staff_id from public.current_staff());
  f       fin_vouchers%rowtype;
  v_on    date;
begin
  select * into f from fin_vouchers where id = p_file and org_id = public.current_org_id() and deleted_at is null for update;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這個檔案，可能已經刪掉了');
  end if;
  if not public.can('finance.write') then
    if f.receipt_id is null or not public._inv_can(f.store_id) then
      return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與這間店的店長可以刪除憑證');
    end if;
    if f.created_by_staff_id is distinct from v_staff then
      return jsonb_build_object('ok', false, 'reason', 'not_yours', 'message', '只能刪自己附的檔案，其他的請總部處理');
    end if;
  end if;
  select coalesce((select e.entry_date from fin_entries e where e.id = f.entry_id),
                  (select r.received_on from inv_receipts r where r.id = f.receipt_id)) into v_on;
  if exists (select 1 from fin_close_state s where s.store_id = f.store_id and date_trunc('month', v_on)::date <= s.closed_month) then
    return jsonb_build_object('ok', false, 'reason', 'closed', 'message', '這個月已經結算，憑證只能補附、不能刪除');
  end if;
  update fin_vouchers set deleted_at = now(), deleted_by_staff_id = v_staff where id = p_file;
  return jsonb_build_object('ok', true, 'path', f.path);
end $f$;

create or replace function public.admin_fin_voucher_kind_tx(p_entry uuid, p_receipt uuid, p_kind text, p_note text) returns jsonb
language plpgsql security definer set search_path to 'public' as $f$
declare
  v_org   uuid := public.current_org_id();
  v_staff uuid := (select staff_id from public.current_staff());
  v_note  text := nullif(btrim(coalesce(p_note, '')), '');
  r       inv_receipts%rowtype;
begin
  if (p_entry is null) = (p_receipt is null) then
    return jsonb_build_object('ok', false, 'reason', 'bad_target', 'message', '沒有指定要改哪一筆');
  end if;
  if p_kind is null or p_kind not in ('invoice', 'receipt', 'none') then
    return jsonb_build_object('ok', false, 'reason', 'bad_voucher', 'message', '不認得的憑證種類');
  end if;
  if char_length(v_note) > 100 then
    return jsonb_build_object('ok', false, 'reason', 'too_long', 'message', '原因最多 100 個字');
  end if;
  if p_entry is not null then
    if not public.can('finance.write') then
      return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長可以改費用的憑證');
    end if;
    update fin_entries set voucher = p_kind, voucher_note = case when p_kind = 'none' then v_note end,
                           updated_by_staff_id = v_staff, updated_at = now()
     where id = p_entry and org_id = v_org and kind = 'expense' and receipt_id is null and deleted_at is null;
    if not found then
      return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這筆費用，可能已經刪除');
    end if;
    return jsonb_build_object('ok', true);
  end if;
  select * into r from inv_receipts where id = p_receipt and org_id = v_org and status = 'posted' for update;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這張進貨單，可能已經作廢');
  end if;
  if not public._inv_can(r.store_id) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與這間店的店長可以改憑證');
  end if;
  if p_kind <> 'invoice' and r.invoice_no is not null then
    return jsonb_build_object('ok', false, 'reason', 'has_no', 'message', '這張已經填了發票號碼，要改成收據或沒有憑證，請先把號碼清掉');
  end if;
  update fin_entries set voucher = p_kind, voucher_note = case when p_kind = 'none' then v_note end,
                         updated_by_staff_id = v_staff, updated_at = now()
   where receipt_id = p_receipt and source = 'receipt' and deleted_at is null;
  return jsonb_build_object('ok', true);
end $f$;

revoke execute on function public.admin_fin_voucher_add_tx(uuid, uuid, text, text), public.admin_fin_voucher_delete_tx(uuid),
                           public.admin_fin_voucher_kind_tx(uuid, uuid, text, text) from public;
revoke execute on function public.admin_fin_voucher_add_tx(uuid, uuid, text, text), public.admin_fin_voucher_delete_tx(uuid),
                           public.admin_fin_voucher_kind_tx(uuid, uuid, text, text) from anon;
grant execute on function public.admin_fin_voucher_add_tx(uuid, uuid, text, text), public.admin_fin_voucher_delete_tx(uuid),
                          public.admin_fin_voucher_kind_tx(uuid, uuid, text, text) to authenticated;

-- ── 4. 檔案權限（整支重寫，只多最後一段 voucher） ──────────────
create or replace function public._asset_file_ok(p_name text, p_write boolean)
 returns boolean language sql stable security definer set search_path to 'public'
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
       -- 🆕 12-25 稅務繳款書：<機構>/tax/<門市>/<檔名>，有財務權限才能傳、能看
       or ( split_part(p_name, '/', 2) = 'tax' and split_part(p_name, '/', 4) <> ''
            and exists (select 1 from public.stores s
                         where s.id::text = split_part(p_name, '/', 3) and s.org_id = public.current_org_id())
            and public.can(case when p_write then 'finance.write' else 'finance.read' end))
       -- 🆕 12-23 人事文件：<機構>/hr/<店員>/<檔名>，有人事權限才能傳、能看（店長沒有）
       or ( split_part(p_name, '/', 2) = 'hr' and split_part(p_name, '/', 4) <> ''
            and exists (select 1 from public.staff s
                         where s.id::text = split_part(p_name, '/', 3) and s.org_id = public.current_org_id())
            and public.can(case when p_write then 'hr.write' else 'hr.read' end))
       -- 🆕 12-25 費用與進貨單的憑證：<機構>/voucher/<門市>/<檔名>
       --    傳與刪：總部或這間店的店長，而且這個檔案不是正在用的憑證（要先在系統裡刪掉，才刪得掉檔案）
       --    看：總部全部；店長只有自己店進貨單的「統一發票」（收據上可能有個人的身分證字號），
       --        以及沒有登記或已經刪掉的檔案（刪檔案時要看得到才刪得掉）
       or ( split_part(p_name, '/', 2) = 'voucher' and split_part(p_name, '/', 4) <> ''
            and exists (select 1 from public.stores s
                         where s.id::text = split_part(p_name, '/', 3) and s.org_id = public.current_org_id()
                           and public._inv_can(s.id))
            and ( not exists (select 1 from public.fin_vouchers v where v.path = p_name and v.deleted_at is null)
                  or (not p_write and public.can('finance.read'))
                  or (not p_write and exists (select 1 from public.fin_vouchers v
                                               where v.path = p_name and v.deleted_at is null and v.receipt_id is not null
                                                 and public._vc_receipt(v.receipt_id, false) ->> 'kind' = 'invoice'))))
     )
$function$;

-- ── 5. 既有的讀取函式多回憑證 ────────────────────────────────
do $do$
declare
  j record; v_def text; v_new text; v_n int;
begin
  for j in
    select * from (values
      ('admin_fin_month_tx', $a$'carried', v_carried,$a$,
         $b$'carried', v_carried,
    'voucher', public._vc_head(p_store),$b$),
      ('admin_fin_month_tx', $a$'active', c.is_active, 'description', c.description)$a$,
         $b$'active', c.is_active, 'description', c.description, 'no_voucher', c.no_voucher)$b$),
      ('admin_fin_month_tx', $a$jsonb_build_object('name', x.name) order by x.n desc$a$,
         $b$jsonb_build_object('name', x.name, 'voucher', x.voucher) order by x.n desc$b$),
      ('admin_fin_month_tx', $a$from (select s.name, (select count(*)$a$,
         $b$from (select s.name, s.voucher, (select count(*)$b$),
      ('admin_fin_range_tx', $a$'repair', case when r.asset_id is not null then$a$,
         $b$'vc', public._vc_entry(e.id),
                                                   'repair', case when r.asset_id is not null then$b$),
      ('admin_inv_overview_tx', $a$'can_master', public.can('finance.write'),$a$,
         $b$'can_master', public.can('finance.write'),
    'voucher', public._vc_head(p_store),$b$),
      ('admin_inv_receipts_tx', $a$'returned', (select coalesce(sum(y.total), 0)$a$,
         $b$'vc_miss', coalesce((public._vc_receipt(r.id, false) ->> 'miss')::boolean, false),
             'returned', (select coalesce(sum(y.total), 0)$b$),
      ('admin_inv_receipt_tx', $a$'lines', (select coalesce(jsonb_agg(jsonb_build_object('id', l.id, 'other', l.other,$a$,
         $b$'voucher', public._vc_head(r.store_id) || public._vc_receipt(r.id, public.can('finance.read')),
    'lines', (select coalesce(jsonb_agg(jsonb_build_object('id', l.id, 'other', l.other,$b$),
      ('admin_inv_po_tx', $a$'est_total', o.est_total, 'raise_note', o.raise_note,$a$,
         $b$'voucher_on', public._vc_head(o.store_id), 'supplier_voucher', (select voucher from inv_suppliers where id = o.supplier_id),
                             'est_total', o.est_total, 'raise_note', o.raise_note,$b$),
      ('_fin_close_detail', $a$if exists (select 1 from inv_receipts r where r.store_id = p_store and r.pay_later) then$a$,
         $b$select count(distinct coalesce(e.receipt_id, e.id)) into v_n from fin_entries e
   where e.store_id = p_store and e.kind = 'expense' and e.deleted_at is null and e.entry_date >= m0 and e.entry_date < m1
     and coalesce((public._vc_entry(e.id) ->> 'miss')::boolean, false);
  v_checks := v_checks || jsonb_build_object('key', 'vc', 'label', '費用缺憑證', 'ok', '費用都有憑證',
    'n', v_n, 'unit', '筆', 'bad', v_n > 0, 'go', jsonb_build_object('nav', 'finance'));

  if exists (select 1 from inv_receipts r where r.store_id = p_store and r.pay_later) then$b$),
      ('_fin_export_core', $a$'invoice_no', r.invoice_no, 'asset', a.code)$a$,
         $b$'invoice_no', r.invoice_no, 'asset', a.code,
                   'files', coalesce(jsonb_array_length(public._vc_entry(e.id) -> 'files'), 0)
                            + (select count(*) from fin_asset_files af where af.entry_id = e.id and af.deleted_at is null)
                            + (select count(*) from sub_charges sc where sc.entry_id = e.id and sc.deleted_at is null and sc.file_path is not null))$b$),
      ('_fin_export_core', $a$and e.entry_date >= b.f and e.entry_date < b.t) z)$a$,
         $b$and e.entry_date >= b.f and e.entry_date < b.t
                union all
                select v.path, e.entry_date, v.name,
                       jsonb_build_object('path', v.path, 'name', v.name, 'date', e.entry_date, 'folder', '費用憑證',
                                          'label', coalesce(sp.name || ' ', '') || coalesce(e.note, '') || ' ' || e.amount || '元')
                  from fin_vouchers v join fin_entries e on e.id = v.entry_id left join inv_suppliers sp on sp.id = e.supplier_id
                 where v.deleted_at is null and e.store_id = p_store and e.deleted_at is null
                   and e.entry_date >= b.f and e.entry_date < b.t
                union all
                select v.path, r.received_on, v.name,
                       jsonb_build_object('path', v.path, 'name', v.name, 'date', r.received_on, 'folder', '進貨憑證',
                                          'label', coalesce(sp.name || ' ', '') || r.doc_no || ' ' || r.total || '元')
                  from fin_vouchers v join inv_receipts r on r.id = v.receipt_id left join inv_suppliers sp on sp.id = r.supplier_id
                 where v.deleted_at is null and r.store_id = p_store and r.status = 'posted'
                   and r.received_on >= b.f and r.received_on < b.t) z)$b$)
    ) t(fn, a, b)
  loop
    select count(*), max(pg_get_functiondef(p.oid)) into v_n, v_def
      from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f' and p.proname = j.fn;
    if v_n <> 1 then raise exception '停住：% 有 % 個版本', j.fn, v_n; end if;
    if position(j.b in v_def) > 0 then continue; end if;   -- 重跑：已經換過
    v_n := (length(v_def) - length(replace(v_def, j.a, ''))) / length(j.a);
    if v_n <> 1 then raise exception '停住：% 要換的那一段找到 % 處（應該 1 處）：%', j.fn, v_n, left(j.a, 60); end if;
    v_new := replace(v_def, j.a, j.b);
    execute v_new;
  end loop;
end $do$;

-- ── 6. 驗證（跑完把這張表貼給我） ─────────────────────────────
select * from (
  select '① 表、欄位、起算日' as 項目,
         case when to_regclass('public.fin_vouchers') is not null
               and (select relrowsecurity from pg_class where oid = 'public.fin_vouchers'::regclass)
               and not has_table_privilege('authenticated', 'public.fin_vouchers', 'select')
               and (select count(*) from fin_categories where no_voucher) = 3
               and not exists (select 1 from orgs where fin_voucher_from is null)
              then '✅ ' || (select min(fin_voucher_from)::text from orgs) || ' 起才標缺憑證' else '🔴 有一項不對' end as 結果
  union all
  select '② 三支新函式：登入的人叫得動、沒登入的叫不動',
         case when bool_and(has_function_privilege('authenticated', p.oid, 'execute') and not has_function_privilege('anon', p.oid, 'execute')) and count(*) = 3
              then '✅ 3 支' else '🔴 授權不對' end
    from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('admin_fin_voucher_add_tx', 'admin_fin_voucher_delete_tx', 'admin_fin_voucher_kind_tx')
  union all
  select '③ 內部判斷前端叫不到',
         case when count(*) = 3 and not bool_or(has_function_privilege('authenticated', p.oid, 'execute') or has_function_privilege('anon', p.oid, 'execute'))
              then '✅ 3 支' else '🔴 授權不對' end
    from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('_vc_head', '_vc_receipt', '_vc_entry')
  union all
  select '④ 八支既有函式都接上、授權沒掉',
         case when count(*) = 8 and count(*) filter (where p.proname like 'admin%' and has_function_privilege('authenticated', p.oid, 'execute')) = 6
              then '✅ 8 支' else '🔴 只有 ' || count(*) || ' 支' end
    from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f'
     and p.proname in ('admin_fin_month_tx', 'admin_fin_range_tx', 'admin_inv_overview_tx', 'admin_inv_receipts_tx', 'admin_inv_receipt_tx', 'admin_inv_po_tx', '_fin_close_detail', '_fin_export_core')
     and pg_get_functiondef(p.oid) ~ '(_vc_(head|entry|receipt)\(|join inv_receipts r on r.id = v.receipt_id)'
  union all
  select '⑤ 舊帳不會被標缺憑證',
         case when count(*) filter (where (vc ->> 'miss')::boolean) = 0 and count(vc) > 0
              then '✅ 看了 ' || count(vc) || ' 筆舊費用，標缺的 0 筆' else '🔴 標缺 ' || count(*) filter (where (vc ->> 'miss')::boolean) || ' 筆／有憑證資料 ' || count(vc) || ' 筆' end
    from (select public._vc_entry(e.id) vc from fin_entries e
           where e.kind = 'expense' and e.deleted_at is null and e.entry_date < (select min(fin_voucher_from) from orgs)
           order by e.entry_date desc limit 300) z
  union all
  select '⑥ 薪資不用憑證、電費要',
         case when (select public._vc_entry(e.id) from fin_entries e where e.category_code = 'pay_hourly' and e.deleted_at is null limit 1) is null
               and (select public._vc_entry(e.id) from fin_entries e where e.category_code = 'ops_power' and e.deleted_at is null limit 1) is not null
              then '✅' else '🔴' end
  union all
  select '⑦ 月結檢查與匯出跑得動',
         case when (select public._fin_close_detail(s.org_id, s.id, '2026-11-01', public._fin_pnl_core(s.org_id, s.id)) -> 'checks' @> '[{"key":"vc"}]'::jsonb
                      from stores s where s.name = 'MAYU 高雄自由店')
               and (select jsonb_typeof(public._fin_export_core(s.org_id, s.id, '2026-11-01', '2026-11-30') -> 'files')
                      from stores s where s.name = 'MAYU 高雄自由店') = 'array'
              then '✅' else '🔴' end
) t;
