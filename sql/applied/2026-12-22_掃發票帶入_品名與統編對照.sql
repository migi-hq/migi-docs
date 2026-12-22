-- ============================================================
-- 2026-12-22 掃發票帶入進貨單：發票品名對照 ＋ 賣方統編對照
-- 使用者看過預覽（https://claude.ai/artifact/2hKAqAarf8ivgkogQjSk4i）、真發票也讀得到之後做。
--
-- 做法照 MarginEdge／Restaurant365：品項用我們自己的名稱，廠商發票上的名稱只當對照。
--   inv_vendor_names   「哪一家、發票上寫什麼」→ 哪個進貨品項，per ＝ 發票上 1 個等於幾個（品項的單位）
--   inv_vendor_bans    發票上的賣方統編 → 哪一家供應商（13 家只有 2 家填了統編；連鎖店每間分店統編也可能不同）
--
-- 兩支函式，入庫函式本身不動：
--   admin_inv_scan_lookup_tx  掃完先查：認供應商、讀這家的品名對照、這張發票有沒有登記過
--   admin_inv_scan_learn_tx   入庫成功之後記住：照那張進貨單每一行「實際存進去的品項」寫對照
--                             ⇒ 發票上第一次出現、入庫時才自動建出來的非庫存品項也記得住
-- 權限跟進貨單一樣（_inv_can：總部、執行長、這間店的店長）。兩張表 0 policy，只能經過函式。
-- ============================================================

create table if not exists public.inv_vendor_names (
  id                  uuid primary key default gen_random_uuid(),
  org_id              uuid not null references public.orgs(id),
  supplier_id         uuid not null references public.inv_suppliers(id),
  src_text            text not null check (char_length(src_text) between 1 and 200),
  item_id             uuid not null references public.inv_items(id),
  per                 numeric not null default 1 check (per > 0),
  created_by_staff_id uuid references public.staff(id),
  updated_by_staff_id uuid references public.staff(id),
  created_at          timestamptz not null default now(),
  updated_at          timestamptz not null default now(),
  constraint uq_inv_vendor_names unique (supplier_id, src_text)
);
comment on table public.inv_vendor_names is '發票品名對照：哪一家供應商的發票上寫什麼，對到哪個進貨品項；per ＝ 發票上 1 個等於幾個品項單位（掃發票帶入，2026-12-22）';
alter table public.inv_vendor_names enable row level security;

create table if not exists public.inv_vendor_bans (
  id                  uuid primary key default gen_random_uuid(),
  org_id              uuid not null references public.orgs(id),
  ban                 text not null check (ban ~ '^\d{8}$'),
  supplier_id         uuid not null references public.inv_suppliers(id),
  updated_by_staff_id uuid references public.staff(id),
  created_at          timestamptz not null default now(),
  updated_at          timestamptz not null default now(),
  constraint uq_inv_vendor_bans unique (org_id, ban)
);
comment on table public.inv_vendor_bans is '發票上的賣方統編對到哪一家供應商（掃發票帶入時學起來；供應商頁的統一編號欄位照舊也認）';
alter table public.inv_vendor_bans enable row level security;

-- 發票品名的寫法統一：去頭尾空白、連續空白算一個
create or replace function public._inv_vendor_text(p text)
returns text language sql immutable set search_path to 'public'
as $$ select left(regexp_replace(btrim(coalesce(p, '')), '\s+', ' ', 'g'), 200) $$;

/* ── 掃完先查 ── */
create or replace function public.admin_inv_scan_lookup_tx(p_store uuid, p_ban text, p_invoice_no text, p_supplier uuid default null)
returns jsonb
language plpgsql stable security definer set search_path to 'public'
as $$
declare
  v_org uuid := public.current_org_id();
  v_ban text := nullif(btrim(coalesce(p_ban, '')), '');
  v_sup uuid;
  v_how text;
begin
  if not public._inv_can(p_store) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與這間店的店長可以登記進貨');
  end if;
  if p_supplier is not null then
    select id into v_sup from inv_suppliers where id = p_supplier and org_id = v_org;
    v_how := 'picked';
  elsif v_ban ~ '^\d{8}$' then
    select b.supplier_id into v_sup from inv_vendor_bans b join inv_suppliers s on s.id = b.supplier_id
     where b.org_id = v_org and b.ban = v_ban and s.is_active;
    v_how := 'learned';
    if v_sup is null then
      select id into v_sup from inv_suppliers where org_id = v_org and is_active and tax_id = v_ban order by created_at limit 1;
      v_how := 'tax_id';
    end if;
  end if;
  if v_sup is null then v_how := null; end if;
  return jsonb_build_object('ok', true, 'supplier_id', v_sup, 'how', v_how,
    'names', (select coalesce(jsonb_agg(jsonb_build_object('text', n.src_text, 'item_id', n.item_id, 'per', n.per)), '[]'::jsonb)
                from inv_vendor_names n join inv_items i on i.id = n.item_id and i.is_active
               where n.org_id = v_org and n.supplier_id = v_sup),
    'dup', (select jsonb_build_object('doc_no', r.doc_no, 'received_on', r.received_on, 'store', s.name)
              from inv_receipts r join stores s on s.id = r.store_id
             where r.org_id = v_org and r.status = 'posted' and nullif(btrim(coalesce(p_invoice_no, '')), '') is not null
               and upper(btrim(r.invoice_no)) = upper(btrim(p_invoice_no))
             order by r.received_on desc limit 1));
end $$;

/* ── 入庫成功之後記住 ──
   p_names：[{ line_no, text, per }] —— line_no 是送進入庫函式時的第幾行（從 1 起算），
   品項一律讀那張進貨單那一行實際存的 item_id，不收前端說的品項 */
create or replace function public.admin_inv_scan_learn_tx(p_receipt uuid, p_ban text, p_names jsonb)
returns jsonb
language plpgsql security definer set search_path to 'public'
as $$
declare
  v_org   uuid := public.current_org_id();
  v_staff uuid := (select staff_id from public.current_staff());
  r       inv_receipts%rowtype;
  x       jsonb;
  v_ban   text := nullif(btrim(coalesce(p_ban, '')), '');
  v_text  text;
  v_per   numeric;
  v_item  uuid;
  v_n     int := 0;
begin
  select * into r from inv_receipts where id = p_receipt and org_id = v_org;
  if not found or r.status <> 'posted' then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這張進貨單');
  end if;
  if not public._inv_can(r.store_id) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與這間店的店長可以登記進貨');
  end if;
  if r.supplier_id is null then
    return jsonb_build_object('ok', true, 'saved', 0);   -- 沒選供應商就沒有東西可以記
  end if;
  if v_ban ~ '^\d{8}$' then
    insert into inv_vendor_bans (org_id, ban, supplier_id, updated_by_staff_id)
    values (v_org, v_ban, r.supplier_id, v_staff)
    on conflict (org_id, ban) do update set supplier_id = excluded.supplier_id, updated_at = now(), updated_by_staff_id = excluded.updated_by_staff_id;
  end if;
  for x in select * from jsonb_array_elements(case when jsonb_typeof(p_names) = 'array' then p_names else '[]'::jsonb end) loop
    v_text := public._inv_vendor_text(x->>'text');
    v_per  := case when (x->>'per') ~ '^\d+(\.\d+)?$' then (x->>'per')::numeric end;
    v_item := null;
    if (x->>'line_no') ~ '^\d+$' then
      select l.item_id into v_item from inv_receipt_lines l where l.receipt_id = r.id and l.line_no = (x->>'line_no')::int;
    end if;
    continue when v_text = '' or v_item is null or v_per is null or v_per <= 0;
    insert into inv_vendor_names (org_id, supplier_id, src_text, item_id, per, created_by_staff_id, updated_by_staff_id)
    values (v_org, r.supplier_id, v_text, v_item, round(v_per, 4), v_staff, v_staff)
    on conflict (supplier_id, src_text) do update
      set item_id = excluded.item_id, per = excluded.per, updated_at = now(), updated_by_staff_id = excluded.updated_by_staff_id;
    v_n := v_n + 1;
  end loop;
  return jsonb_build_object('ok', true, 'saved', v_n);
end $$;

revoke execute on function public._inv_vendor_text(text) from public, anon, authenticated;
revoke execute on function public.admin_inv_scan_lookup_tx(uuid, text, text, uuid) from public, anon;
revoke execute on function public.admin_inv_scan_learn_tx(uuid, text, jsonb) from public, anon;
grant  execute on function public.admin_inv_scan_lookup_tx(uuid, text, text, uuid) to authenticated;
grant  execute on function public.admin_inv_scan_learn_tx(uuid, text, jsonb) to authenticated;

/* ── 驗證（單一 SELECT）── */
select
  case when (select count(*) from pg_class where relname in ('inv_vendor_names', 'inv_vendor_bans') and relnamespace = 'public'::regnamespace and relrowsecurity) = 2
        and (select count(*) from pg_policies where schemaname = 'public' and tablename in ('inv_vendor_names', 'inv_vendor_bans')) = 0
       then '✅' else '🔴' end || ' ① 兩張對照表都開了 RLS、沒有開任何直接讀寫的門' || E'\n' ||
  case when not exists (select 1 from unnest(array['inv_vendor_names', 'inv_vendor_bans']) t, unnest(array['anon', 'authenticated']) rr
                         where has_table_privilege(rr, 'public.' || t, 'select,insert,update,delete'))
       then '✅' else '🔴' end || ' ② 前端不能直接碰這兩張表' || E'\n' ||
  (select case when count(*) = 2 and bool_and(p.prosecdef) and bool_and(has_function_privilege('authenticated', p.oid, 'execute'))
                    and not bool_or(has_function_privilege('anon', p.oid, 'execute'))
               then '✅' else '🔴' end || ' ③ 兩支函式：登入的人叫得動、沒登入叫不動（' || count(*) || ' 支）'
     from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('admin_inv_scan_lookup_tx', 'admin_inv_scan_learn_tx')) || E'\n' ||
  case when public._inv_vendor_text('  牛頭牌沙茶醬-2號(737g)12   ') = '牛頭牌沙茶醬-2號(737g)12'
        and public._inv_vendor_text('瑞-元寶彎湯匙/PS    24F') = '瑞-元寶彎湯匙/PS 24F'
        and not has_function_privilege('authenticated', 'public._inv_vendor_text(text)', 'execute')
       then '✅' else '🔴' end || ' ④ 發票品名的寫法統一（去頭尾空白、連續空白算一個），前端叫不到' || E'\n' ||
  (select case when count(*) = 2 then '✅' else '🔴' end || ' ⑤ 兩個「不能重複」的規則在（同一家同一個品名、同一個統編各只有一筆）'
     from pg_constraint where conname in ('uq_inv_vendor_names', 'uq_inv_vendor_bans'))
  as "驗證";
