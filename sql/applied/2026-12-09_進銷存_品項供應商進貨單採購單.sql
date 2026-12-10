-- ============================================================
-- 2026-12-09 進銷存第一段：庫存品項、供應商、進貨單（入庫連動每月費用）、庫存總覽、採購單（店長叫貨）
-- 🆕 同日使用者：「店長會叫貨」→ 三個決定（docs/07-營運商業/進銷存系統設計.md 8.7）：
--   超過門檻才要老闆核准（orgs.inv_po_approval_limit 預設 5,000）／店長收貨入庫／店長用管理後台、只看得到自己的店
--   ⇒ can('admin.access') 多給店長；門市範圍的函式改問 _inv_can(門市)：總部、老闆任何一間，店長只有自己那間
--   ⇒ 品項與供應商的主檔照舊只有總部與老闆能改
--   採購單 inv_pos ＋ inv_po_lines：不進帳、不加庫存；進貨單多 po_id、行多 po_line_id，收貨時加「已收到」、作廢時扣回
-- 使用者：「開始做進銷存，我要連動到每月費用」→ 選「進貨單自動記一筆費用」
--   設計：docs/07-營運商業/進銷存系統設計.md 第八節（資料模型照 8.2）
--   🔴 跟 8.3 不同的地方（使用者 12-09 選的）：進貨單按「入庫」＝庫存加上去，同時在每月費用記一筆進貨（買了就算費用，跟現在記帳習慣一樣）
--      ⇒ 不用「進銷存啟用日」與「期初庫存轉回」；庫存管數量、平均成本、盤點、損耗
--   記在哪個月：收貨日（世界級系統都是收貨那天進帳；開採購單不進帳、付款日不影響是哪個月）
--
-- 新表（RLS 開、0 policy，前端一律走下面的 admin_inv_* 函式）：
--   inv_suppliers       供應商
--   inv_items           庫存品項（全公司一份）：單位、整箱換算、用掉算哪一個費用細項、盤點週期、存放位置
--   inv_store_items     門市 × 品項：安全庫存、平均成本（加權平均，入庫時更新）；寫流水時鎖這一列
--   inv_moves           異動流水，只增不改（觸發器擋 UPDATE／DELETE）；數量從這裡加總，不存欄位
--   inv_receipts ＋ inv_receipt_lines   進貨單；每一行是「庫存品項」或「費用」（紙杯、清潔用品…不進庫存）
-- 每月費用：
--   fin_entries 加 receipt_id、source 多 'receipt'；入庫時照費用細項分組，一個細項記一筆（日期＝收貨日）
--   那幾筆在每月費用鎖住：金額、細項、門市、日期只能回進貨單改（作廢重開）；備註可以改（同維修費）
--   作廢進貨單：庫存扣回、每月費用那幾筆一起刪
-- 單號：next_doc_no 多 'receipt' → PR-S01-YYMMDD-0001
-- 改既有函式（簽名都沒變，create or replace，grant 保留）：
--   next_doc_no、admin_fin_save_entry_tx、admin_fin_delete_entry_tx、admin_fin_range_tx（都是先撈線上版再加一段）
-- ============================================================

-- ── 表 ─────────────────────────────────────────────────────
create table if not exists public.inv_suppliers (
  id          uuid primary key default gen_random_uuid(),
  org_id      uuid not null references public.orgs(id),
  name        text not null check (char_length(btrim(name)) between 1 and 60),
  phone       text check (char_length(phone) <= 30),
  contact     text check (char_length(contact) <= 30),
  note        text check (char_length(note) <= 200),
  is_active   boolean not null default true,
  created_by_staff_id uuid references public.staff(id),
  updated_by_staff_id uuid references public.staff(id),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create unique index if not exists uq_inv_suppliers_name on public.inv_suppliers (org_id, lower(btrim(name)));

create table if not exists public.inv_items (
  id            uuid primary key default gen_random_uuid(),
  org_id        uuid not null references public.orgs(id),
  name          text not null check (char_length(btrim(name)) between 1 and 40),
  kind          text not null check (kind in ('food', 'drink', 'snack', 'merch')),
  unit          text not null check (char_length(btrim(unit)) between 1 and 6),
  buy_unit      text check (char_length(btrim(buy_unit)) between 1 and 6),
  buy_ratio     numeric(12,3) check (buy_ratio > 0),
  cost_category text not null references public.fin_categories(code),
  count_cycle   text not null default 'weekly' check (count_cycle in ('weekly', 'monthly')),
  location      text check (char_length(location) <= 30),
  note          text check (char_length(note) <= 200),
  is_active     boolean not null default true,
  sort          integer not null default 0,
  created_by_staff_id uuid references public.staff(id),
  updated_by_staff_id uuid references public.staff(id),
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  constraint inv_items_buy_pair check ((buy_unit is null) = (buy_ratio is null))
);
create unique index if not exists uq_inv_items_name on public.inv_items (org_id, lower(btrim(name)));

create table if not exists public.inv_store_items (
  org_id      uuid not null references public.orgs(id),
  store_id    uuid not null references public.stores(id),
  item_id     uuid not null references public.inv_items(id),
  safety_qty  numeric(14,3) check (safety_qty >= 0),
  avg_cost    numeric(14,4) not null default 0 check (avg_cost >= 0),
  updated_at  timestamptz not null default now(),
  primary key (store_id, item_id)
);

create table if not exists public.inv_moves (
  id            bigserial primary key,
  org_id        uuid not null references public.orgs(id),
  store_id      uuid not null references public.stores(id),
  item_id       uuid not null references public.inv_items(id),
  moved_at      timestamptz not null default now(),
  type          text not null check (type in ('opening', 'receive', 'receive_void', 'return_supplier', 'sale', 'sale_void',
                                              'waste', 'count_adjust', 'transfer_out', 'transfer_in')),
  qty           numeric(14,3) not null check (qty <> 0),
  unit_cost     numeric(14,4) not null default 0 check (unit_cost >= 0),
  balance_after numeric(14,3) not null,
  ref_table     text,
  ref_id        uuid,
  reason        text check (char_length(reason) <= 100),
  staff_id      uuid references public.staff(id),
  created_at    timestamptz not null default now()
);
create index if not exists ix_inv_moves_store_item on public.inv_moves (store_id, item_id, id desc);
create index if not exists ix_inv_moves_ref on public.inv_moves (ref_table, ref_id);

create or replace function public._inv_moves_no_mutate()
returns trigger language plpgsql as $$
begin
  raise exception '庫存異動流水只能新增，不能修改或刪除（要更正請再寫一筆反向的異動）';
end $$;
drop trigger if exists trg_inv_moves_no_mutate on public.inv_moves;
create trigger trg_inv_moves_no_mutate before update or delete on public.inv_moves
  for each row execute function public._inv_moves_no_mutate();

create table if not exists public.inv_receipts (
  id           uuid primary key default gen_random_uuid(),
  org_id       uuid not null references public.orgs(id),
  store_id     uuid not null references public.stores(id),
  doc_no       text not null unique,
  supplier_id  uuid references public.inv_suppliers(id),
  received_on  date not null,
  invoice_no   text check (char_length(invoice_no) <= 30),
  note         text check (char_length(note) <= 200),
  total        bigint not null check (total >= 0),
  status       text not null default 'posted' check (status in ('posted', 'void')),
  void_reason  text check (char_length(void_reason) <= 200),
  voided_at    timestamptz,
  voided_by_staff_id  uuid references public.staff(id),
  created_by_staff_id uuid references public.staff(id),
  created_at   timestamptz not null default now(),
  constraint inv_receipts_void_reason check (status <> 'void' or void_reason is not null)
);
create index if not exists ix_inv_receipts_store_date on public.inv_receipts (store_id, received_on desc);

create table if not exists public.inv_receipt_lines (
  id            uuid primary key default gen_random_uuid(),
  org_id        uuid not null references public.orgs(id),
  receipt_id    uuid not null references public.inv_receipts(id),
  line_no       integer not null,
  kind          text not null check (kind in ('item', 'expense')),
  item_id       uuid references public.inv_items(id),
  qty           numeric(14,3),
  buy_qty       numeric(14,3) check (buy_qty > 0),
  amount        bigint not null check (amount > 0),
  category_code text not null references public.fin_categories(code),
  note          text check (char_length(note) <= 100),
  fin_entry_id  uuid,
  constraint inv_receipt_lines_item check ((kind = 'item') = (item_id is not null)),
  constraint inv_receipt_lines_qty  check (kind <> 'item' or qty > 0),
  unique (receipt_id, line_no)
);

-- 採購單（12-09 使用者：「店長會叫貨」）：本身不進帳、不加庫存；收貨時開進貨單指著它
--   status：pending 等老闆核准（超過門檻）→ sent 已叫貨 → partial 部分到貨 → received 到齊
--           closed 沒送齊、不等了（結案）；cancelled 一樣都還沒到就取消
create table if not exists public.inv_pos (
  id           uuid primary key default gen_random_uuid(),
  org_id       uuid not null references public.orgs(id),
  store_id     uuid not null references public.stores(id),
  doc_no       text not null unique,
  supplier_id  uuid not null references public.inv_suppliers(id),
  ordered_on   date not null,
  expected_on  date,
  note         text check (char_length(note) <= 200),
  total        bigint not null check (total >= 0),             -- 預估金額（實際以收貨時的發票為準）
  status       text not null check (status in ('pending', 'sent', 'partial', 'received', 'closed', 'cancelled')),
  created_by_staff_id  uuid references public.staff(id),
  approved_by_staff_id uuid references public.staff(id),
  approved_at  timestamptz,
  ended_by_staff_id    uuid references public.staff(id),       -- 結案或取消的人
  ended_at     timestamptz,
  end_reason   text check (char_length(end_reason) <= 200),
  created_at   timestamptz not null default now()
);
create index if not exists ix_inv_pos_store on public.inv_pos (store_id, ordered_on desc);

create table if not exists public.inv_po_lines (
  id            uuid primary key default gen_random_uuid(),
  org_id        uuid not null references public.orgs(id),
  po_id         uuid not null references public.inv_pos(id),
  line_no       integer not null,
  kind          text not null check (kind in ('item', 'expense')),
  item_id       uuid references public.inv_items(id),
  qty           numeric(14,3) not null check (qty > 0),          -- 品項：庫存單位；費用：1
  buy_qty       numeric(14,3) check (buy_qty > 0),
  amount        bigint not null check (amount >= 0),             -- 預估金額，可以不知道（0）
  category_code text not null references public.fin_categories(code),
  note          text check (char_length(note) <= 100),
  received_qty  numeric(14,3) not null default 0,                 -- 已收到多少（進貨單入庫時加、作廢時扣）
  constraint inv_po_lines_item check ((kind = 'item') = (item_id is not null)),
  unique (po_id, line_no)
);

alter table public.inv_receipts      add column if not exists po_id uuid references public.inv_pos(id);
alter table public.inv_receipt_lines add column if not exists po_line_id uuid references public.inv_po_lines(id);
-- 店長開的採購單超過這個金額要老闆核准（老闆、總部自己開的不用）；後台「設定」可以改
alter table public.orgs add column if not exists inv_po_approval_limit bigint not null default 5000 check (inv_po_approval_limit >= 0);

alter table public.inv_pos           enable row level security;
alter table public.inv_po_lines      enable row level security;
alter table public.inv_suppliers     enable row level security;
alter table public.inv_items         enable row level security;
alter table public.inv_store_items   enable row level security;
alter table public.inv_moves         enable row level security;
alter table public.inv_receipts      enable row level security;
alter table public.inv_receipt_lines enable row level security;

-- ── 每月費用接進貨單 ─────────────────────────────────────────
alter table public.fin_entries add column if not exists receipt_id uuid references public.inv_receipts(id);
alter table public.fin_entries drop constraint if exists fin_entries_source_check;
alter table public.fin_entries add constraint fin_entries_source_check
  check (source = any (array['manual'::text, 'carried'::text, 'import'::text, 'receipt'::text]));
alter table public.fin_entries drop constraint if exists fin_entries_receipt_source;
alter table public.fin_entries add constraint fin_entries_receipt_source check ((receipt_id is null) = (source <> 'receipt'));
create index if not exists ix_fin_entries_receipt on public.fin_entries (receipt_id) where receipt_id is not null;
alter table public.inv_receipt_lines drop constraint if exists inv_receipt_lines_fin_entry_id_fkey;
alter table public.inv_receipt_lines add constraint inv_receipt_lines_fin_entry_id_fkey foreign key (fin_entry_id) references public.fin_entries(id);

-- ── 單號：多一種 receipt → PR（線上版只加一行）─────────────────
create or replace function public.next_doc_no(p_org_id uuid, p_store_id uuid, p_doc_type text)
 returns text
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare
  v_prefix   text;
  v_store    text;
  v_date     date := (now() at time zone 'Asia/Taipei')::date;
  v_seq      integer;
begin
  v_prefix := case p_doc_type
                when 'order'   then 'MG'   -- 消費（實現收入）
                when 'topup'   then 'TP'   -- 儲值（預收款）
                when 'coupon'  then 'CP'   -- 券
                when 'shift'   then 'SH'   -- 交班
                when 'txn'     then 'TX'   -- ★ 交易（一次收款事件，可含多張單據）
                when 'receipt' then 'PR'   -- 進貨單（2026-12-09 進銷存）
                when 'po'      then 'PO'   -- 採購單（2026-12-09 店長叫貨）
                else 'XX'
              end;

  select code into v_store from stores where id = p_store_id;
  if v_store is null then
    raise exception 'store % 沒有店碼', p_store_id;
  end if;

  insert into doc_counters (org_id, store_id, doc_type, doc_date, last_no)
       values (p_org_id, p_store_id, p_doc_type, v_date, 1)
  on conflict (org_id, store_id, doc_type, doc_date)
    do update set last_no = doc_counters.last_no + 1
  returning last_no into v_seq;

  return v_prefix || '-' || v_store || '-'
         || to_char(v_date, 'YYMMDD') || '-'
         || lpad(v_seq::text, 4, '0');
end $function$;

-- ── 權限：店長可以進管理後台（只看得到進銷存那幾頁，前端照 role 藏其他頁；後端每一支照舊自己擋）──
--   線上版只多一個分支：admin.access 給店長。admin.access 只有管理後台的登入閘門在問（12-09 掃過全庫：沒有任何函式用它）
create or replace function public.can(p_perm text)
 returns boolean
 language sql
 stable security definer
 set search_path to 'public'
as $function$
  /* 🎯 判斷點一律呼叫 can('動詞.名詞')，不要在 policy 裡比對 role 字串（CLAUDE.md 待辦 29 ①）。
     「權限怎麼決定」與「誰有權限」分家：日後換成查 role_permissions 表時，所有呼叫點一行都不用改。
     ⚠ 權限碼用動詞不用頁面名；控制在 10–15 個以內。
     · member.lookup：前場每天在做的事（櫃檯查客人）⇒ 只要是店員（2026-09-09）
     · admin.access：能不能進管理後台 ⇒ 總部、老闆、店長（2026-12-09 店長叫貨；店長只看得到進銷存那幾頁，
       那些函式用 _inv_can 限在他自己的店；其他頁的函式照舊只有總部與老闆過得了）
     · 其他：總部與老闆 */
  select case
    when p_perm = 'member.lookup'
      then exists (select 1 from public.current_staff())
    when p_perm = 'admin.access'
      then exists (select 1 from public.current_staff() cs where cs.role in ('hq', 'owner', 'manager'))
    else exists (
      select 1 from public.current_staff() cs
       where cs.role in ('hq', 'owner')
    )
  end;
$function$;

-- ── 內部：這個人能不能動這間店的進銷存（12-09 使用者：「店長會叫貨」）──────────
--   總部、老闆（can finance.write）任何一間店；店長（role = manager）只有自己那間店
--   品項與供應商的主檔不走這一支，維持只有總部與老闆能改
create or replace function public._inv_can(p_store uuid)
returns boolean language sql stable security definer set search_path to 'public' as $$
  select public.can('finance.write')
      or exists (select 1 from public.current_staff() cs where cs.role = 'manager' and cs.store_id = p_store);
$$;
revoke execute on function public._inv_can(uuid) from public, anon, authenticated;

-- ── 內部：某店某品項現在的數量（從流水加總）─────────────────────
create or replace function public._inv_qty(p_store uuid, p_item uuid)
returns numeric language sql stable security definer set search_path to 'public' as $$
  select coalesce(sum(qty), 0) from inv_moves where store_id = p_store and item_id = p_item;
$$;
revoke execute on function public._inv_qty(uuid, uuid) from public, anon, authenticated;

-- 寫一筆流水並更新平均成本（入庫時用進價加權；扣回時把那一批的金額拿掉）。呼叫前不用自己鎖，這裡鎖 inv_store_items 那一列
create or replace function public._inv_move(p_org uuid, p_store uuid, p_item uuid, p_type text, p_qty numeric, p_amount numeric,
                                            p_ref_table text, p_ref_id uuid, p_reason text, p_staff uuid, p_at timestamptz)
returns void language plpgsql security definer set search_path to 'public' as $$
declare
  v_avg  numeric;
  v_prev numeric;
  v_new  numeric;
  v_cost numeric;
begin
  insert into inv_store_items (org_id, store_id, item_id) values (p_org, p_store, p_item) on conflict do nothing;
  select avg_cost into v_avg from inv_store_items where store_id = p_store and item_id = p_item for update;
  v_prev := public._inv_qty(p_store, p_item);
  v_new  := v_prev + p_qty;
  v_cost := case when p_amount is not null and p_qty <> 0 then abs(p_amount / p_qty) else v_avg end;
  insert into inv_moves (org_id, store_id, item_id, moved_at, type, qty, unit_cost, balance_after, ref_table, ref_id, reason, staff_id)
  values (p_org, p_store, p_item, coalesce(p_at, now()), p_type, p_qty, round(v_cost, 4), v_new, p_ref_table, p_ref_id, p_reason, p_staff);
  if p_type = 'receive' then
    -- 加權平均：原本有貨 ⇒（原數量 × 原成本 ＋ 這批金額）÷ 合計；原本沒有（或是負的）⇒ 這批的進價
    v_avg := case when v_prev > 0 then (v_prev * v_avg + p_amount) / v_new else v_cost end;
  elsif p_type = 'receive_void' then
    -- 作廢進貨：把那一批的金額拿掉；剩下沒有貨就維持原本的成本
    v_avg := case when v_new > 0 then greatest((v_prev * v_avg - p_amount) / v_new, 0) else v_avg end;
  end if;
  update inv_store_items set avg_cost = round(v_avg, 4), updated_at = now() where store_id = p_store and item_id = p_item;
end $$;
revoke execute on function public._inv_move(uuid, uuid, uuid, text, numeric, numeric, text, uuid, text, uuid, timestamptz) from public, anon, authenticated;

-- ── 庫存總覽＋品項＋供應商（一次讀）──────────────────────────
create or replace function public.admin_inv_overview_tx(p_store uuid)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare
  v_org uuid := public.current_org_id();
begin
  if not public._inv_can(p_store) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與這間店的店長可以查看進銷存');
  end if;
  if not exists (select 1 from stores where id = p_store and org_id = v_org and deleted_at is null) then
    return jsonb_build_object('ok', false, 'reason', 'bad_store', 'message', '找不到這間門市');
  end if;
  return jsonb_build_object(
    'ok', true,
    'po_limit', (select inv_po_approval_limit from orgs where id = v_org),
    'can_master', public.can('finance.write'),
    'items', (
      select coalesce(jsonb_agg(jsonb_build_object(
               'id', i.id, 'name', i.name, 'kind', i.kind, 'unit', i.unit, 'buy_unit', i.buy_unit, 'buy_ratio', i.buy_ratio,
               'cost_category', i.cost_category, 'count_cycle', i.count_cycle, 'location', i.location, 'note', i.note,
               'active', i.is_active, 'sort', i.sort,
               'qty', coalesce(m.qty, 0), 'avg_cost', coalesce(s.avg_cost, 0),
               'value', round(coalesce(m.qty, 0) * coalesce(s.avg_cost, 0)),
               'safety_qty', s.safety_qty, 'last_move_at', m.last_at, 'last_receive_on', rc.last_on)
             order by i.is_active desc, i.sort, i.name), '[]'::jsonb)
        from inv_items i
        left join inv_store_items s on s.item_id = i.id and s.store_id = p_store
        left join lateral (select sum(x.qty) qty, max(x.moved_at) last_at from inv_moves x where x.store_id = p_store and x.item_id = i.id) m on true
        left join lateral (select max(r.received_on) last_on from inv_receipt_lines l join inv_receipts r on r.id = l.receipt_id
                            where l.item_id = i.id and r.store_id = p_store and r.status = 'posted') rc on true
       where i.org_id = v_org),
    'suppliers', (
      select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name, 'phone', p.phone, 'contact', p.contact,
                                                   'note', p.note, 'active', p.is_active,
                                                   'last_on', (select max(r.received_on) from inv_receipts r
                                                                where r.supplier_id = p.id and r.store_id = p_store and r.status = 'posted'))
                                order by p.is_active desc, p.name), '[]'::jsonb)
        from inv_suppliers p where p.org_id = v_org),
    'categories', (
      select coalesce(jsonb_agg(jsonb_build_object('code', c.code, 'label', c.label, 'parent', c.parent_code,
                                                   'group', g.label, 'active', c.is_active)
                                order by g.sort, c.sort), '[]'::jsonb)
        from fin_categories c left join fin_categories g on g.code = c.parent_code
       where c.kind = 'expense' and not c.is_group)
  );
end $$;

-- ── 品項 ───────────────────────────────────────────────────
create or replace function public.admin_inv_item_save_tx(p_id uuid, p_name text, p_kind text, p_unit text, p_buy_unit text, p_buy_ratio numeric,
                                                         p_cost_category text, p_count_cycle text, p_location text, p_note text, p_active boolean)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare
  v_org   uuid := public.current_org_id();
  v_staff uuid := (select staff_id from public.current_staff());
  v_name  text := btrim(coalesce(p_name, ''));
  v_bu    text := nullif(btrim(coalesce(p_buy_unit, '')), '');
  v_id    uuid;
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以設定庫存品項');
  end if;
  if v_name = '' or char_length(v_name) > 40 then
    return jsonb_build_object('ok', false, 'reason', 'bad_name', 'message', '名稱要 1～40 個字');
  end if;
  if p_kind is null or p_kind not in ('food', 'drink', 'snack', 'merch') then
    return jsonb_build_object('ok', false, 'reason', 'bad_kind', 'message', '請選種類（食材、飲料原料、零食、周邊）');
  end if;
  if char_length(btrim(coalesce(p_unit, ''))) not between 1 and 6 then
    return jsonb_build_object('ok', false, 'reason', 'bad_unit', 'message', '請填庫存單位（例：包、瓶、顆）');
  end if;
  if (v_bu is null) <> (p_buy_ratio is null) or (p_buy_ratio is not null and p_buy_ratio <= 0) then
    return jsonb_build_object('ok', false, 'reason', 'bad_buy', 'message', '整箱單位與「一箱幾個」要一起填，或都不填');
  end if;
  if not exists (select 1 from fin_categories c where c.code = p_cost_category and c.kind = 'expense' and not c.is_group
                  and (c.is_active or exists (select 1 from inv_items x where x.id = p_id and x.cost_category = p_cost_category))) then
    return jsonb_build_object('ok', false, 'reason', 'bad_category', 'message', '請選進貨時記哪一個費用細項（例：進貨－餐點）');
  end if;
  if exists (select 1 from inv_items x where x.org_id = v_org and lower(btrim(x.name)) = lower(v_name) and x.id is distinct from p_id) then
    return jsonb_build_object('ok', false, 'reason', 'dup_name', 'message', '已經有一個叫「' || v_name || '」的品項');
  end if;
  if p_id is null then
    insert into inv_items (org_id, name, kind, unit, buy_unit, buy_ratio, cost_category, count_cycle, location, note, is_active,
                           created_by_staff_id, updated_by_staff_id)
    values (v_org, v_name, p_kind, btrim(p_unit), v_bu, p_buy_ratio, p_cost_category,
            coalesce(p_count_cycle, case when p_kind = 'snack' then 'monthly' else 'weekly' end),
            nullif(left(btrim(coalesce(p_location, '')), 30), ''), nullif(left(btrim(coalesce(p_note, '')), 200), ''),
            coalesce(p_active, true), v_staff, v_staff)
    returning id into v_id;
    return jsonb_build_object('ok', true, 'id', v_id, 'created', true);
  end if;
  update inv_items
     set name = v_name, kind = p_kind, unit = btrim(p_unit), buy_unit = v_bu, buy_ratio = p_buy_ratio,
         cost_category = p_cost_category, count_cycle = coalesce(p_count_cycle, count_cycle),
         location = nullif(left(btrim(coalesce(p_location, '')), 30), ''), note = nullif(left(btrim(coalesce(p_note, '')), 200), ''),
         is_active = coalesce(p_active, is_active), updated_by_staff_id = v_staff, updated_at = now()
   where id = p_id and org_id = v_org
  returning id into v_id;
  if v_id is null then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這個品項');
  end if;
  return jsonb_build_object('ok', true, 'id', v_id, 'created', false);
end $$;

-- 安全庫存（每間店各自設；null ＝ 不提醒）
create or replace function public.admin_inv_safety_tx(p_store uuid, p_item uuid, p_qty numeric)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare
  v_org uuid := public.current_org_id();
begin
  if not public._inv_can(p_store) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與這間店的店長可以設定安全庫存');
  end if;
  if not exists (select 1 from stores where id = p_store and org_id = v_org and deleted_at is null)
     or not exists (select 1 from inv_items where id = p_item and org_id = v_org) then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這間門市或這個品項');
  end if;
  if p_qty is not null and p_qty < 0 then
    return jsonb_build_object('ok', false, 'reason', 'bad_qty', 'message', '安全庫存不能是負的');
  end if;
  insert into inv_store_items (org_id, store_id, item_id, safety_qty) values (v_org, p_store, p_item, p_qty)
  on conflict (store_id, item_id) do update set safety_qty = excluded.safety_qty, updated_at = now();
  return jsonb_build_object('ok', true);
end $$;

-- ── 供應商 ──────────────────────────────────────────────────
create or replace function public.admin_inv_supplier_save_tx(p_id uuid, p_name text, p_phone text, p_contact text, p_note text, p_active boolean)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare
  v_org   uuid := public.current_org_id();
  v_staff uuid := (select staff_id from public.current_staff());
  v_name  text := btrim(coalesce(p_name, ''));
  v_id    uuid;
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以設定供應商');
  end if;
  if v_name = '' or char_length(v_name) > 60 then
    return jsonb_build_object('ok', false, 'reason', 'bad_name', 'message', '名稱要 1～60 個字');
  end if;
  if exists (select 1 from inv_suppliers x where x.org_id = v_org and lower(btrim(x.name)) = lower(v_name) and x.id is distinct from p_id) then
    return jsonb_build_object('ok', false, 'reason', 'dup_name', 'message', '已經有一個叫「' || v_name || '」的供應商');
  end if;
  if p_id is null then
    insert into inv_suppliers (org_id, name, phone, contact, note, is_active, created_by_staff_id, updated_by_staff_id)
    values (v_org, v_name, nullif(left(btrim(coalesce(p_phone, '')), 30), ''), nullif(left(btrim(coalesce(p_contact, '')), 30), ''),
            nullif(left(btrim(coalesce(p_note, '')), 200), ''), coalesce(p_active, true), v_staff, v_staff)
    returning id into v_id;
    return jsonb_build_object('ok', true, 'id', v_id, 'created', true);
  end if;
  update inv_suppliers
     set name = v_name, phone = nullif(left(btrim(coalesce(p_phone, '')), 30), ''), contact = nullif(left(btrim(coalesce(p_contact, '')), 30), ''),
         note = nullif(left(btrim(coalesce(p_note, '')), 200), ''), is_active = coalesce(p_active, is_active),
         updated_by_staff_id = v_staff, updated_at = now()
   where id = p_id and org_id = v_org
  returning id into v_id;
  if v_id is null then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這個供應商');
  end if;
  return jsonb_build_object('ok', true, 'id', v_id, 'created', false);
end $$;

-- ── 進貨單：清單、明細、上次跟這家買了什麼 ──────────────────────
create or replace function public.admin_inv_receipts_tx(p_store uuid, p_from date, p_to date)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare
  v_org uuid := public.current_org_id();
begin
  if not public._inv_can(p_store) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與這間店的店長可以查看進貨單');
  end if;
  if p_from is null or p_to is null or p_from > p_to then
    return jsonb_build_object('ok', false, 'reason', 'bad_range', 'message', '期間的起日要在訖日之前');
  end if;
  return jsonb_build_object('ok', true, 'receipts', (
    select coalesce(jsonb_agg(jsonb_build_object(
             'id', r.id, 'doc_no', r.doc_no, 'date', r.received_on, 'supplier_id', r.supplier_id, 'supplier', p.name,
             'invoice_no', r.invoice_no, 'note', r.note, 'total', r.total, 'status', r.status, 'void_reason', r.void_reason,
             'by_name', s.name, 'created_at', r.created_at, 'po_id', r.po_id,
             'po_no', (select doc_no from inv_pos where id = r.po_id),
             'summary', (select string_agg(coalesce(i.name, l.note, '費用'), '、' order by l.line_no)
                           from inv_receipt_lines l left join inv_items i on i.id = l.item_id where l.receipt_id = r.id),
             'lines', (select count(*) from inv_receipt_lines l where l.receipt_id = r.id))
           order by r.received_on desc, r.created_at desc), '[]'::jsonb)
      from inv_receipts r
      left join inv_suppliers p on p.id = r.supplier_id
      left join staff s on s.id = r.created_by_staff_id
     where r.org_id = v_org and r.store_id = p_store and r.received_on between p_from and p_to));
end $$;

create or replace function public.admin_inv_receipt_tx(p_id uuid)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare
  v_org uuid := public.current_org_id();
  r     inv_receipts%rowtype;
begin
  select * into r from inv_receipts where id = p_id and org_id = v_org;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這張進貨單');
  end if;
  if not public._inv_can(r.store_id) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與這間店的店長可以查看進貨單');
  end if;
  return jsonb_build_object('ok', true,
    'receipt', jsonb_build_object('id', r.id, 'doc_no', r.doc_no, 'date', r.received_on, 'store_id', r.store_id,
                                  'supplier_id', r.supplier_id, 'supplier', (select name from inv_suppliers where id = r.supplier_id),
                                  'invoice_no', r.invoice_no, 'note', r.note, 'total', r.total, 'status', r.status,
                                  'po_id', r.po_id, 'po_no', (select doc_no from inv_pos where id = r.po_id),
                                  'void_reason', r.void_reason, 'voided_at', r.voided_at,
                                  'by_name', (select name from staff where id = r.created_by_staff_id),
                                  'voided_by', (select name from staff where id = r.voided_by_staff_id), 'created_at', r.created_at),
    'lines', (select coalesce(jsonb_agg(jsonb_build_object('line_no', l.line_no, 'kind', l.kind, 'item_id', l.item_id,
                                                          'item', i.name, 'unit', i.unit, 'qty', l.qty, 'buy_qty', l.buy_qty,
                                                          'buy_unit', i.buy_unit, 'amount', l.amount, 'category_code', l.category_code,
                                                          'category', c.label, 'note', l.note) order by l.line_no), '[]'::jsonb)
                from inv_receipt_lines l left join inv_items i on i.id = l.item_id join fin_categories c on c.code = l.category_code
               where l.receipt_id = r.id),
    'entries', (select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'date', e.entry_date, 'code', e.category_code,
                                                            'amount', e.amount, 'note', e.note, 'deleted', e.deleted_at is not null)
                                          order by e.category_code), '[]'::jsonb)
                  from fin_entries e where e.receipt_id = r.id));
end $$;

-- 上次跟這家買了什麼（選了供應商就帶出來，只改數量與金額）：每個品項／費用細項取最近一次
create or replace function public.admin_inv_recall_tx(p_store uuid, p_supplier uuid)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare
  v_org uuid := public.current_org_id();
begin
  if not public._inv_can(p_store) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與這間店的店長可以查看進貨單');
  end if;
  return jsonb_build_object('ok', true, 'lines', (
    select coalesce(jsonb_agg(jsonb_build_object('kind', x.kind, 'item_id', x.item_id, 'category_code', x.category_code,
                                                 'qty', x.qty, 'buy_qty', x.buy_qty, 'amount', x.amount, 'note', x.note, 'date', x.received_on)
                              order by x.received_on desc, x.line_no), '[]'::jsonb)
      from (select distinct on (l.kind, coalesce(l.item_id::text, l.category_code || '|' || coalesce(l.note, '')))
                   l.kind, l.item_id, l.category_code, l.qty, l.buy_qty, l.amount, l.note, l.line_no, r.received_on
              from inv_receipt_lines l join inv_receipts r on r.id = l.receipt_id
              left join inv_items i on i.id = l.item_id
             where r.org_id = v_org and r.store_id = p_store and r.supplier_id = p_supplier and r.status = 'posted'
               and (l.item_id is null or i.is_active)
             order by l.kind, coalesce(l.item_id::text, l.category_code || '|' || coalesce(l.note, '')), r.received_on desc, r.created_at desc
             limit 60) x));
end $$;

-- ── 採購單 ──────────────────────────────────────────────────
-- 內部：照「每一行收到多少」重算狀態（等核准、結案、取消的不動）
create or replace function public._inv_po_refresh(p_po uuid)
returns void language plpgsql security definer set search_path to 'public' as $$
declare
  v_any boolean;
  v_all boolean;
begin
  select bool_or(received_qty > 0), bool_and(received_qty >= qty) into v_any, v_all from inv_po_lines where po_id = p_po;
  update inv_pos set status = case when v_all then 'received' when v_any then 'partial' else 'sent' end
   where id = p_po and status in ('sent', 'partial', 'received');
end $$;
revoke execute on function public._inv_po_refresh(uuid) from public, anon, authenticated;

create or replace function public.admin_inv_pos_tx(p_store uuid, p_from date, p_to date)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare
  v_org uuid := public.current_org_id();
begin
  if not public._inv_can(p_store) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與這間店的店長可以查看採購單');
  end if;
  if p_from is null or p_to is null or p_from > p_to then
    return jsonb_build_object('ok', false, 'reason', 'bad_range', 'message', '期間的起日要在訖日之前');
  end if;
  -- 還沒結束的（等核准、已叫貨、部分到貨）不管日期都列；結束的照期間
  return jsonb_build_object('ok', true, 'pos', (
    select coalesce(jsonb_agg(jsonb_build_object(
             'id', o.id, 'doc_no', o.doc_no, 'ordered_on', o.ordered_on, 'expected_on', o.expected_on,
             'supplier_id', o.supplier_id, 'supplier', p.name, 'total', o.total, 'status', o.status, 'note', o.note,
             'by_name', s.name, 'approved_by', a.name,
             'summary', (select string_agg(coalesce(i.name, l.note, '費用'), '、' order by l.line_no)
                           from inv_po_lines l left join inv_items i on i.id = l.item_id where l.po_id = o.id))
           order by case o.status when 'pending' then 0 when 'sent' then 1 when 'partial' then 2 else 3 end,
                    o.ordered_on desc, o.created_at desc), '[]'::jsonb)
      from inv_pos o
      join inv_suppliers p on p.id = o.supplier_id
      left join staff s on s.id = o.created_by_staff_id
      left join staff a on a.id = o.approved_by_staff_id
     where o.org_id = v_org and o.store_id = p_store
       and (o.status in ('pending', 'sent', 'partial') or o.ordered_on between p_from and p_to)));
end $$;

create or replace function public.admin_inv_po_tx(p_id uuid)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare
  v_org uuid := public.current_org_id();
  o     inv_pos%rowtype;
begin
  select * into o from inv_pos where id = p_id and org_id = v_org;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這張採購單');
  end if;
  if not public._inv_can(o.store_id) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與這間店的店長可以查看採購單');
  end if;
  return jsonb_build_object('ok', true,
    'can_approve', public.can('finance.write'),
    'po', jsonb_build_object('id', o.id, 'doc_no', o.doc_no, 'store_id', o.store_id, 'supplier_id', o.supplier_id,
                             'supplier', (select name from inv_suppliers where id = o.supplier_id),
                             'supplier_phone', (select phone from inv_suppliers where id = o.supplier_id),
                             'ordered_on', o.ordered_on, 'expected_on', o.expected_on, 'note', o.note, 'total', o.total,
                             'status', o.status, 'by_name', (select name from staff where id = o.created_by_staff_id),
                             'approved_by', (select name from staff where id = o.approved_by_staff_id), 'approved_at', o.approved_at,
                             'ended_by', (select name from staff where id = o.ended_by_staff_id), 'ended_at', o.ended_at,
                             'end_reason', o.end_reason, 'created_at', o.created_at),
    'lines', (select coalesce(jsonb_agg(jsonb_build_object('id', l.id, 'line_no', l.line_no, 'kind', l.kind, 'item_id', l.item_id,
                                                          'item', i.name, 'unit', i.unit, 'buy_unit', i.buy_unit, 'buy_ratio', i.buy_ratio,
                                                          'qty', l.qty, 'buy_qty', l.buy_qty, 'amount', l.amount,
                                                          'category_code', l.category_code, 'category', c.label, 'note', l.note,
                                                          'received_qty', l.received_qty) order by l.line_no), '[]'::jsonb)
                from inv_po_lines l left join inv_items i on i.id = l.item_id join fin_categories c on c.code = l.category_code
               where l.po_id = o.id),
    'receipts', (select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'doc_no', r.doc_no, 'date', r.received_on,
                                                             'total', r.total, 'status', r.status) order by r.received_on, r.created_at), '[]'::jsonb)
                   from inv_receipts r where r.po_id = o.id));
end $$;

-- 開採購單：p_lines 同進貨單（品項：qty | buy_qty；費用：category_code ＋ note），amount 是預估金額（不知道可以 0）
--   店長開、預估合計超過門檻 ⇒ 等老闆核准；老闆、總部開的直接「已叫貨」
create or replace function public.admin_inv_po_save_tx(p_store uuid, p_supplier uuid, p_ordered date, p_expected date, p_note text, p_lines jsonb)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare
  v_org    uuid := public.current_org_id();
  v_staff  uuid := (select staff_id from public.current_staff());
  v_today  date := (now() at time zone 'Asia/Taipei')::date;
  v_limit  bigint := (select inv_po_approval_limit from orgs where id = public.current_org_id());
  v_id     uuid;
  v_no     text;
  v_total  bigint := 0;
  v_n      int := 0;
  l        jsonb;
  it       inv_items%rowtype;
  v_kind   text;
  v_qty    numeric;
  v_buy    numeric;
  v_amtn   numeric;
  v_status text;
  v_est    numeric := 0;   -- 比門檻用的估計：沒填金額的品項用這間店的平均成本 × 數量估（不然空著就永遠不用核准）
begin
  if not public._inv_can(p_store) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與這間店的店長可以開採購單');
  end if;
  if not exists (select 1 from stores where id = p_store and org_id = v_org and deleted_at is null) then
    return jsonb_build_object('ok', false, 'reason', 'bad_store', 'message', '找不到這間門市');
  end if;
  if not exists (select 1 from inv_suppliers where id = p_supplier and org_id = v_org and is_active) then
    return jsonb_build_object('ok', false, 'reason', 'bad_supplier', 'message', '請選供應商');
  end if;
  if p_ordered is null or p_ordered > v_today or p_ordered < v_today - 60 then
    return jsonb_build_object('ok', false, 'reason', 'bad_date', 'message', '叫貨日不對');
  end if;
  if p_expected is not null and p_expected < p_ordered then
    return jsonb_build_object('ok', false, 'reason', 'bad_expected', 'message', '預計到貨日不能比叫貨日早');
  end if;
  if p_lines is null or jsonb_typeof(p_lines) <> 'array' or jsonb_array_length(p_lines) = 0 then
    return jsonb_build_object('ok', false, 'reason', 'no_lines', 'message', '至少要有一行');
  end if;
  if jsonb_array_length(p_lines) > 60 then
    return jsonb_build_object('ok', false, 'reason', 'too_many', 'message', '一張採購單最多 60 行');
  end if;
  for l in select * from jsonb_array_elements(p_lines) loop
    v_n := v_n + 1;
    v_kind := l->>'kind';
    v_amtn := coalesce(nullif(l->>'amount', '')::numeric, 0);
    if v_amtn < 0 or v_amtn <> round(v_amtn) then
      return jsonb_build_object('ok', false, 'reason', 'bad_amount', 'message', '第 ' || v_n || ' 行：預估金額要是整數（不知道可以空著）');
    end if;
    if v_kind = 'item' then
      select * into it from inv_items where id = nullif(l->>'item_id', '')::uuid and org_id = v_org and is_active;
      if not found then
        return jsonb_build_object('ok', false, 'reason', 'bad_item', 'message', '第 ' || v_n || ' 行：找不到這個品項（或已停用）');
      end if;
      v_buy := nullif(l->>'buy_qty', '')::numeric;
      v_qty := case when v_buy is not null and it.buy_ratio is not null then v_buy * it.buy_ratio else nullif(l->>'qty', '')::numeric end;
      if v_qty is null or v_qty <= 0 then
        return jsonb_build_object('ok', false, 'reason', 'bad_qty', 'message', '第 ' || v_n || ' 行：「' || it.name || '」的數量要大於 0');
      end if;
    elsif v_kind = 'expense' then
      if not exists (select 1 from fin_categories c where c.code = l->>'category_code' and c.kind = 'expense' and not c.is_group and c.is_active) then
        return jsonb_build_object('ok', false, 'reason', 'bad_category', 'message', '第 ' || v_n || ' 行：請選費用細項');
      end if;
      if char_length(btrim(coalesce(l->>'note', ''))) = 0 then
        return jsonb_build_object('ok', false, 'reason', 'bad_note', 'message', '第 ' || v_n || ' 行：寫一下要叫什麼（例：雞蛋 2 盒）');
      end if;
    else
      return jsonb_build_object('ok', false, 'reason', 'bad_kind', 'message', '第 ' || v_n || ' 行：不認得的種類');
    end if;
    v_total := v_total + v_amtn;
    v_est := v_est + case when v_amtn > 0 or v_kind <> 'item' then v_amtn
                          else coalesce((select avg_cost from inv_store_items where store_id = p_store and item_id = it.id), 0) * v_qty end;
  end loop;

  v_status := case when not public.can('finance.write') and v_est > v_limit then 'pending' else 'sent' end;
  v_no := public.next_doc_no(v_org, p_store, 'po');
  insert into inv_pos (org_id, store_id, doc_no, supplier_id, ordered_on, expected_on, note, total, status, created_by_staff_id,
                       approved_by_staff_id, approved_at)
  values (v_org, p_store, v_no, p_supplier, p_ordered, p_expected, nullif(left(btrim(coalesce(p_note, '')), 200), ''), v_total, v_status, v_staff,
          case when v_status = 'sent' and public.can('finance.write') then v_staff end, case when v_status = 'sent' and public.can('finance.write') then now() end)
  returning id into v_id;

  v_n := 0;
  for l in select * from jsonb_array_elements(p_lines) loop
    v_n := v_n + 1;
    v_kind := l->>'kind';
    if v_kind = 'item' then
      select * into it from inv_items where id = (l->>'item_id')::uuid;
      v_buy := case when it.buy_ratio is not null then nullif(l->>'buy_qty', '')::numeric end;
      v_qty := case when v_buy is not null then v_buy * it.buy_ratio else (l->>'qty')::numeric end;
      insert into inv_po_lines (org_id, po_id, line_no, kind, item_id, qty, buy_qty, amount, category_code, note)
      values (v_org, v_id, v_n, 'item', it.id, v_qty, v_buy, coalesce(nullif(l->>'amount', '')::numeric, 0), it.cost_category,
              nullif(left(btrim(coalesce(l->>'note', '')), 100), ''));
    else
      insert into inv_po_lines (org_id, po_id, line_no, kind, qty, amount, category_code, note)
      values (v_org, v_id, v_n, 'expense', 1, coalesce(nullif(l->>'amount', '')::numeric, 0), l->>'category_code',
              nullif(left(btrim(coalesce(l->>'note', '')), 100), ''));
    end if;
  end loop;
  return jsonb_build_object('ok', true, 'id', v_id, 'doc_no', v_no, 'status', v_status, 'total', v_total, 'estimate', round(v_est), 'limit', v_limit);
end $$;

-- 核准（只有老闆、總部）：等核准 → 已叫貨
create or replace function public.admin_inv_po_approve_tx(p_id uuid)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare
  v_org   uuid := public.current_org_id();
  v_staff uuid := (select staff_id from public.current_staff());
  v_no    text;
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有老闆與總部可以核准採購單');
  end if;
  update inv_pos set status = 'sent', approved_by_staff_id = v_staff, approved_at = now()
   where id = p_id and org_id = v_org and status = 'pending'
  returning doc_no into v_no;
  if v_no is null then
    return jsonb_build_object('ok', false, 'reason', 'not_pending', 'message', '這張採購單不是等核准的狀態，請重新整理');
  end if;
  return jsonb_build_object('ok', true, 'doc_no', v_no);
end $$;

-- 結束採購單：一樣都還沒收到 ⇒ 取消；收到一部分 ⇒ 結案（剩下的不等了）。原因必填
create or replace function public.admin_inv_po_end_tx(p_id uuid, p_reason text)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare
  v_org   uuid := public.current_org_id();
  v_staff uuid := (select staff_id from public.current_staff());
  o       inv_pos%rowtype;
  v_to    text;
begin
  if char_length(btrim(coalesce(p_reason, ''))) = 0 then
    return jsonb_build_object('ok', false, 'reason', 'need_reason', 'message', '請寫原因（例：廠商缺貨、不需要了）');
  end if;
  select * into o from inv_pos where id = p_id and org_id = v_org for update;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這張採購單');
  end if;
  if not public._inv_can(o.store_id) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與這間店的店長可以結束採購單');
  end if;
  if o.status not in ('pending', 'sent', 'partial') then
    return jsonb_build_object('ok', false, 'reason', 'already', 'message', '這張採購單已經結束了');
  end if;
  v_to := case when exists (select 1 from inv_po_lines where po_id = p_id and received_qty > 0) then 'closed' else 'cancelled' end;
  update inv_pos set status = v_to, ended_by_staff_id = v_staff, ended_at = now(), end_reason = left(btrim(p_reason), 200)
   where id = p_id;
  return jsonb_build_object('ok', true, 'status', v_to);
end $$;

-- 核准門檻（店長開的採購單超過多少要老闆核准）
create or replace function public.admin_inv_set_po_limit_tx(p_amount bigint)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有老闆與總部可以改核准門檻');
  end if;
  if p_amount is null or p_amount < 0 then
    return jsonb_build_object('ok', false, 'reason', 'bad_amount', 'message', '門檻要是 0 以上的整數（0 ＝ 店長開的每一張都要核准）');
  end if;
  update orgs set inv_po_approval_limit = p_amount where id = public.current_org_id();
  return jsonb_build_object('ok', true, 'limit', p_amount);
end $$;

-- ── 入庫：庫存加上去 ＋ 每月費用記一筆（照費用細項分組）──────────────
-- p_lines：[{kind:'item', item_id, qty | buy_qty, amount, note?, po_line_id?} | {kind:'expense', category_code, amount, note, po_line_id?}]
--   amount 是這一行的總價（含稅、含運費），整數元；品項的單價 ＝ amount ÷ 數量（庫存單位）
-- p_po：從哪張採購單收的（可以不給）。給了就要同一間店、同一家供應商、已叫貨（不是等核准）；行上的 po_line_id 要屬於它
create or replace function public.admin_inv_receipt_post_tx(p_store uuid, p_supplier uuid, p_date date, p_invoice_no text, p_note text, p_lines jsonb,
                                                            p_po uuid default null)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare
  v_po     inv_pos%rowtype;
  v_pl     inv_po_lines%rowtype;
  v_org    uuid := public.current_org_id();
  v_staff  uuid := (select staff_id from public.current_staff());
  v_today  date := (now() at time zone 'Asia/Taipei')::date;
  v_sup    text;
  v_id     uuid;
  v_no     text;
  v_total  bigint := 0;
  v_n      int := 0;
  l        jsonb;
  it       inv_items%rowtype;
  v_kind   text;
  v_qty    numeric;
  v_buy    numeric;
  v_amt    bigint;
  v_amtn   numeric;   -- 檢查用：先用小數讀，才看得出「不是整數」（直接讀進 bigint 會被四捨五入）
  v_cat    text;
  v_lnote  text;
  g        record;
  v_entry  uuid;
  v_entries int := 0;
begin
  if not public._inv_can(p_store) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與這間店的店長可以登記進貨');
  end if;
  if not exists (select 1 from stores where id = p_store and org_id = v_org and deleted_at is null) then
    return jsonb_build_object('ok', false, 'reason', 'bad_store', 'message', '找不到這間門市');
  end if;
  if p_date is null or p_date > v_today or p_date < date '2015-01-01' then
    return jsonb_build_object('ok', false, 'reason', 'bad_date', 'message', '收貨日不對：不能是未來的日期');
  end if;
  if p_supplier is not null then
    select name into v_sup from inv_suppliers where id = p_supplier and org_id = v_org;
    if v_sup is null then
      return jsonb_build_object('ok', false, 'reason', 'bad_supplier', 'message', '找不到這個供應商');
    end if;
  end if;
  if p_po is not null then
    select * into v_po from inv_pos where id = p_po and org_id = v_org for update;
    if not found or v_po.store_id <> p_store or v_po.supplier_id is distinct from p_supplier then
      return jsonb_build_object('ok', false, 'reason', 'bad_po', 'message', '這張採購單不是這間店、這家供應商的');
    end if;
    if v_po.status = 'pending' then
      return jsonb_build_object('ok', false, 'reason', 'po_pending', 'message', '採購單 ' || v_po.doc_no || ' 還在等老闆核准，核准後才能收貨');
    end if;
    if v_po.status not in ('sent', 'partial') then
      return jsonb_build_object('ok', false, 'reason', 'po_closed', 'message', '採購單 ' || v_po.doc_no || ' 已經結束了，不能再收貨');
    end if;
  end if;
  if p_lines is null or jsonb_typeof(p_lines) <> 'array' or jsonb_array_length(p_lines) = 0 then
    return jsonb_build_object('ok', false, 'reason', 'no_lines', 'message', '至少要有一行');
  end if;
  if jsonb_array_length(p_lines) > 60 then
    return jsonb_build_object('ok', false, 'reason', 'too_many', 'message', '一張進貨單最多 60 行');
  end if;

  -- 先全部檢查一遍，有一行不對就整張不入（不留半張）
  for l in select * from jsonb_array_elements(p_lines) loop
    v_n := v_n + 1;
    v_kind := l->>'kind';
    v_amtn := nullif(l->>'amount', '')::numeric;
    if v_amtn is null or v_amtn <= 0 or v_amtn <> round(v_amtn) then
      return jsonb_build_object('ok', false, 'reason', 'bad_amount', 'message', '第 ' || v_n || ' 行：金額要是大於 0 的整數');
    end if;
    v_amt := v_amtn;
    if v_kind = 'item' then
      select * into it from inv_items where id = nullif(l->>'item_id', '')::uuid and org_id = v_org and is_active;
      if not found then
        return jsonb_build_object('ok', false, 'reason', 'bad_item', 'message', '第 ' || v_n || ' 行：找不到這個品項（或已停用）');
      end if;
      v_buy := nullif(l->>'buy_qty', '')::numeric;
      v_qty := case when v_buy is not null and it.buy_ratio is not null then v_buy * it.buy_ratio else nullif(l->>'qty', '')::numeric end;
      if v_qty is null or v_qty <= 0 then
        return jsonb_build_object('ok', false, 'reason', 'bad_qty', 'message', '第 ' || v_n || ' 行：「' || it.name || '」的數量要大於 0');
      end if;
    elsif v_kind = 'expense' then
      if not exists (select 1 from fin_categories c where c.code = l->>'category_code' and c.kind = 'expense' and not c.is_group and c.is_active) then
        return jsonb_build_object('ok', false, 'reason', 'bad_category', 'message', '第 ' || v_n || ' 行：請選費用細項');
      end if;
      if char_length(btrim(coalesce(l->>'note', ''))) = 0 then
        return jsonb_build_object('ok', false, 'reason', 'bad_note', 'message', '第 ' || v_n || ' 行：費用要寫買了什麼（例：紙杯 1,000 個）');
      end if;
    else
      return jsonb_build_object('ok', false, 'reason', 'bad_kind', 'message', '第 ' || v_n || ' 行：不認得的種類');
    end if;
    -- 對應到採購單的哪一行：要屬於這張採購單、種類一樣、品項一樣
    if nullif(l->>'po_line_id', '') is not null then
      select * into v_pl from inv_po_lines where id = (l->>'po_line_id')::uuid;
      if not found or p_po is null or v_pl.po_id <> p_po or v_pl.kind <> v_kind
         or (v_kind = 'item' and v_pl.item_id <> it.id) then
        return jsonb_build_object('ok', false, 'reason', 'bad_po_line', 'message', '第 ' || v_n || ' 行：跟採購單對不起來，請重新從採購單收貨');
      end if;
    end if;
    v_total := v_total + v_amt;
  end loop;

  v_no := public.next_doc_no(v_org, p_store, 'receipt');
  insert into inv_receipts (org_id, store_id, doc_no, supplier_id, received_on, invoice_no, note, total, po_id, created_by_staff_id)
  values (v_org, p_store, v_no, p_supplier, p_date, nullif(left(btrim(coalesce(p_invoice_no, '')), 30), ''),
          nullif(left(btrim(coalesce(p_note, '')), 200), ''), v_total, p_po, v_staff)
  returning id into v_id;

  v_n := 0;
  for l in select * from jsonb_array_elements(p_lines) loop
    v_n := v_n + 1;
    v_kind := l->>'kind';
    v_amt := (l->>'amount')::numeric;
    v_lnote := nullif(left(btrim(coalesce(l->>'note', '')), 100), '');
    if v_kind = 'item' then
      select * into it from inv_items where id = (l->>'item_id')::uuid;
      v_buy := case when it.buy_ratio is not null then nullif(l->>'buy_qty', '')::numeric end;
      v_qty := case when v_buy is not null then v_buy * it.buy_ratio else (l->>'qty')::numeric end;
      insert into inv_receipt_lines (org_id, receipt_id, line_no, kind, item_id, qty, buy_qty, amount, category_code, note, po_line_id)
      values (v_org, v_id, v_n, 'item', it.id, v_qty, v_buy, v_amt, it.cost_category, v_lnote, nullif(l->>'po_line_id', '')::uuid);
      perform public._inv_move(v_org, p_store, it.id, 'receive', v_qty, v_amt, 'inv_receipts', v_id, null, v_staff,
                               (p_date::timestamp + time '12:00') at time zone 'Asia/Taipei');
    else
      insert into inv_receipt_lines (org_id, receipt_id, line_no, kind, qty, amount, category_code, note, po_line_id)
      values (v_org, v_id, v_n, 'expense', null, v_amt, l->>'category_code', v_lnote, nullif(l->>'po_line_id', '')::uuid);
    end if;
    -- 採購單那一行收到多少：品項加數量，費用行記成收到 1
    if nullif(l->>'po_line_id', '') is not null then
      update inv_po_lines set received_qty = received_qty + case when v_kind = 'item' then v_qty else 1 end
       where id = (l->>'po_line_id')::uuid;
    end if;
  end loop;
  if p_po is not null then
    perform public._inv_po_refresh(p_po);
  end if;

  -- 每月費用：一個費用細項記一筆，日期＝收貨日；名稱「供應商：品項、品項」
  for g in
    select l.category_code, sum(l.amount) amt,
           string_agg(coalesce(i.name, l.note), '、' order by l.line_no) names
      from inv_receipt_lines l left join inv_items i on i.id = l.item_id
     where l.receipt_id = v_id group by l.category_code
  loop
    insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note, source, receipt_id,
                             voucher, created_by_staff_id, updated_by_staff_id)
    values (v_org, p_store, p_date, 'expense', g.category_code, g.amt,
            left(coalesce(v_sup || '：', '') || g.names, 200), 'receipt', v_id,
            case when nullif(btrim(coalesce(p_invoice_no, '')), '') is not null then 'invoice' end, v_staff, v_staff)
    returning id into v_entry;
    update inv_receipt_lines set fin_entry_id = v_entry where receipt_id = v_id and category_code = g.category_code;
    v_entries := v_entries + 1;
  end loop;

  return jsonb_build_object('ok', true, 'id', v_id, 'doc_no', v_no, 'total', v_total, 'entries', v_entries);
end $$;

-- ── 作廢進貨單：庫存扣回、每月費用那幾筆一起刪 ─────────────────────
create or replace function public.admin_inv_receipt_void_tx(p_id uuid, p_reason text)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare
  v_org   uuid := public.current_org_id();
  v_staff uuid := (select staff_id from public.current_staff());
  r       inv_receipts%rowtype;
  l       inv_receipt_lines%rowtype;
begin
  if char_length(btrim(coalesce(p_reason, ''))) = 0 then
    return jsonb_build_object('ok', false, 'reason', 'need_reason', 'message', '請寫作廢的原因（例：數量打錯，重開一張）');
  end if;
  select * into r from inv_receipts where id = p_id and org_id = v_org for update;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這張進貨單');
  end if;
  if not public._inv_can(r.store_id) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與這間店的店長可以作廢進貨單');
  end if;
  if r.status = 'void' then
    return jsonb_build_object('ok', false, 'reason', 'already', 'message', '這張已經作廢了');
  end if;
  for l in select * from inv_receipt_lines where receipt_id = p_id and kind = 'item' order by line_no loop
    perform public._inv_move(v_org, r.store_id, l.item_id, 'receive_void', -l.qty, l.amount, 'inv_receipts', p_id,
                             left(btrim(p_reason), 100), v_staff, now());
  end loop;
  -- 從採購單收的：那幾行的「已收到」扣回去，採購單狀態重算
  update inv_po_lines pl set received_qty = greatest(pl.received_qty - x.q, 0)
    from (select po_line_id, sum(case when kind = 'item' then qty else 1 end) q
            from inv_receipt_lines where receipt_id = p_id and po_line_id is not null group by po_line_id) x
   where pl.id = x.po_line_id;
  update fin_entries set deleted_at = now(), updated_by_staff_id = v_staff, updated_at = now()
   where receipt_id = p_id and deleted_at is null;
  update inv_receipts set status = 'void', void_reason = left(btrim(p_reason), 200), voided_at = now(), voided_by_staff_id = v_staff
   where id = p_id;
  if r.po_id is not null then
    perform public._inv_po_refresh(r.po_id);
  end if;
  return jsonb_build_object('ok', true);
end $$;

-- ── 每月費用的三支：認得進貨單（線上版各加一段，其餘一字不改）─────────────
create or replace function public.admin_fin_save_entry_tx(p_id uuid, p_store uuid, p_date date, p_code text, p_amount bigint, p_note text, p_fixed boolean DEFAULT false, p_from uuid DEFAULT NULL::uuid)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare
  v_org   uuid := public.current_org_id();
  v_staff uuid := (select staff_id from public.current_staff());
  v_today date := (now() at time zone 'Asia/Taipei')::date;
  v_kind  text;
  v_note  text := nullif(left(btrim(coalesce(p_note, '')), 200), '');
  v_fixed boolean;
  v_id    uuid;
  v_old   fin_entries%rowtype;
  v_asset text;
  v_rno   text;
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以登記營收與費用');
  end if;
  if not exists (select 1 from stores where id = p_store and org_id = v_org and deleted_at is null) then
    return jsonb_build_object('ok', false, 'reason', 'bad_store', 'message', '找不到這間門市');
  end if;
  if p_date is null or p_date > v_today or p_date < date '2015-01-01' then
    return jsonb_build_object('ok', false, 'reason', 'bad_date', 'message', '日期不對：不能登記未來的日期');
  end if;
  -- 類別決定它是費用還是開店投資；只能選細項（大類只用來分組）；營收不走這一支
  -- 停用的細項：只有「改一筆本來就是這個細項的」可以
  select c.kind into v_kind from fin_categories c
   where c.code = p_code and c.kind in ('expense', 'capex') and not c.is_group
     and (c.is_active
          or (p_id is not null and exists (select 1 from fin_entries x
                                            where x.id = p_id and x.category_code = p_code and x.deleted_at is null)));
  if v_kind is null then
    return jsonb_build_object('ok', false, 'reason', 'bad_category', 'message', '請選一個細項（例如租金、電費）');
  end if;
  if p_amount is null or p_amount <= 0 then
    return jsonb_build_object('ok', false, 'reason', 'bad_amount', 'message', '金額要大於 0');
  end if;
  v_fixed := coalesce(p_fixed, false) and v_kind = 'expense';   -- 開店投資沒有每月固定

  if p_id is null then
    -- 從「還沒登記」那一列登記：p_from 要是同一間店、上個月的一筆費用，而且這個月還沒登記過
    if p_from is not null then
      if not exists (select 1 from fin_entries f
                      where f.id = p_from and f.org_id = v_org and f.store_id = p_store and f.kind = 'expense'
                        and f.deleted_at is null
                        and f.entry_date >= (date_trunc('month', p_date) - interval '1 month')::date
                        and f.entry_date < date_trunc('month', p_date)::date) then
        return jsonb_build_object('ok', false, 'reason', 'bad_from', 'message', '找不到上個月的那一筆，請重新整理');
      end if;
      if exists (select 1 from fin_entries c where c.from_entry_id = p_from and c.deleted_at is null) then
        return jsonb_build_object('ok', false, 'reason', 'already', 'message', '這一筆這個月已經登記過了，請重新整理');
      end if;
    end if;

    insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note,
                             is_fixed, from_entry_id, source, created_by_staff_id, updated_by_staff_id)
    values (v_org, p_store, p_date, v_kind, p_code, p_amount, v_note,
            v_fixed, p_from, 'manual', v_staff, v_staff)
    returning id into v_id;
    return jsonb_build_object('ok', true, 'id', v_id, 'created', true);
  end if;

  -- 從資產清冊「登記維修」順便記的修繕費：金額、細項、門市只能回資產清冊改（日期與備註可以）
  select * into v_old from fin_entries where id = p_id and org_id = v_org and deleted_at is null;
  select a.code || ' ' || a.name into v_asset
    from fin_asset_events v join fin_assets a on a.id = v.asset_id and a.deleted_at is null
   where v.entry_id = p_id and v.kind = 'repair' and v.deleted_at is null
   limit 1;
  if v_asset is not null and (v_old.amount <> p_amount or v_old.category_code <> p_code or v_old.store_id <> p_store) then
    return jsonb_build_object('ok', false, 'reason', 'from_repair',
      'message', '這筆修繕費是從財產「' || v_asset || '」的維修紀錄登記的，金額與細項請到資產清冊改');
  end if;

  -- 2026-12-09 進貨單入庫時自動記的：金額、細項、門市、日期只能回進貨單改（作廢重開）；備註可以改
  if v_old.receipt_id is not null then
    select doc_no into v_rno from inv_receipts where id = v_old.receipt_id;
    if v_old.amount <> p_amount or v_old.category_code <> p_code or v_old.store_id <> p_store or v_old.entry_date <> p_date then
      return jsonb_build_object('ok', false, 'reason', 'from_receipt',
        'message', '這筆是進貨單 ' || coalesce(v_rno, '') || ' 入庫時記的，金額、細項與日期請到「採購與進貨」作廢重開');
    end if;
  end if;

  -- 修改：來源（從哪一筆來、是不是自動帶入的）不跟著改
  update fin_entries
     set store_id = p_store, entry_date = p_date, kind = v_kind, category_code = p_code,
         amount = p_amount, note = v_note,
         is_fixed = case when v_asset is not null or v_old.receipt_id is not null then false else v_fixed end,
         updated_by_staff_id = v_staff, updated_at = now()
   where id = p_id and org_id = v_org and deleted_at is null and kind in ('expense', 'capex')
  returning id into v_id;
  if v_id is null then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這一筆，可能已經被刪除');
  end if;
  return jsonb_build_object('ok', true, 'id', v_id, 'created', false);
end $function$;

create or replace function public.admin_fin_delete_entry_tx(p_id uuid)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare
  v_org   uuid := public.current_org_id();
  v_staff uuid := (select staff_id from public.current_staff());
  v_id    uuid;
  v_asset text;
  v_rno   text;
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以登記營收與費用');
  end if;
  select a.code || ' ' || a.name into v_asset
    from fin_entries e join fin_assets a on a.id = e.asset_id and a.deleted_at is null
   where e.id = p_id and e.org_id = v_org;
  if v_asset is not null then
    return jsonb_build_object('ok', false, 'reason', 'in_asset',
                              'message', '這筆付款屬於財產「' || v_asset || '」，請先到資產清冊把它移出再刪');
  end if;
  select a.code || ' ' || a.name into v_asset
    from fin_asset_events v join fin_assets a on a.id = v.asset_id and a.deleted_at is null
   where v.entry_id = p_id and v.kind = 'repair' and v.deleted_at is null and v.org_id = v_org
   limit 1;
  if v_asset is not null then
    return jsonb_build_object('ok', false, 'reason', 'from_repair',
      'message', '這筆修繕費是從財產「' || v_asset || '」的維修紀錄登記的，請到資產清冊刪那筆維修紀錄（修繕費會一起刪）');
  end if;
  -- 2026-12-09 進貨單入庫時記的：要到「採購與進貨」作廢那張進貨單（庫存一起扣回）
  select r.doc_no into v_rno from fin_entries e join inv_receipts r on r.id = e.receipt_id
   where e.id = p_id and e.org_id = v_org and r.status = 'posted';
  if v_rno is not null then
    return jsonb_build_object('ok', false, 'reason', 'from_receipt',
      'message', '這筆是進貨單 ' || v_rno || ' 入庫時記的，請到「採購與進貨」作廢那張進貨單（庫存會一起扣回）');
  end if;
  update fin_entries
     set deleted_at = now(), updated_by_staff_id = v_staff, updated_at = now()
   where id = p_id and org_id = v_org and deleted_at is null and kind in ('expense', 'capex')
  returning id into v_id;
  if v_id is null then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這一筆，可能已經被刪除');
  end if;
  return jsonb_build_object('ok', true);
end $function$;

create or replace function public.admin_fin_range_tx(p_store uuid, p_from date, p_to date)
 returns jsonb
 language plpgsql
 stable security definer
 set search_path to 'public'
as $function$
declare
  v_org uuid := public.current_org_id();
begin
  if not public.can('finance.read') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以查看營收與費用');
  end if;
  if p_from is null or p_to is null or p_from > p_to then
    return jsonb_build_object('ok', false, 'reason', 'bad_range', 'message', '期間的起日要在訖日之前');
  end if;
  if not exists (select 1 from stores where id = p_store and org_id = v_org and deleted_at is null) then
    return jsonb_build_object('ok', false, 'reason', 'bad_store', 'message', '找不到這間門市');
  end if;

  return jsonb_build_object(
    'ok', true,
    'from', p_from,
    'to', p_to,
    'expenses', (
      select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'date', e.entry_date, 'code', e.category_code,
                                                   'amount', e.amount, 'note', e.note, 'fixed', e.is_fixed, 'source', e.source,
                                                   'repair', case when r.asset_id is not null then
                                                     jsonb_build_object('asset_id', r.asset_id, 'asset_code', r.code, 'asset_name', r.name) end,
                                                   -- 2026-12-09 進貨單入庫時記的
                                                   'receipt', case when e.receipt_id is not null then
                                                     jsonb_build_object('id', rc.id, 'doc_no', rc.doc_no, 'supplier', sp.name) end)
                                order by e.entry_date, e.created_at), '[]'::jsonb)
        from fin_entries e
        left join lateral (
          select v.asset_id, a.code, a.name
            from fin_asset_events v join fin_assets a on a.id = v.asset_id and a.deleted_at is null
           where v.entry_id = e.id and v.kind = 'repair' and v.deleted_at is null
           limit 1) r on true
        left join inv_receipts rc on rc.id = e.receipt_id
        left join inv_suppliers sp on sp.id = rc.supplier_id
       where e.store_id = p_store and e.org_id = v_org and e.kind = 'expense' and e.deleted_at is null
         and e.entry_date between p_from and p_to)
  );
end $function$;

-- ── 授權：後台（登入的總部、老闆、店長）叫得到；內部函式誰都叫不到 ─────────────────
revoke execute on function public.admin_inv_overview_tx(uuid) from public, anon;
revoke execute on function public.admin_inv_item_save_tx(uuid, text, text, text, text, numeric, text, text, text, text, boolean) from public, anon;
revoke execute on function public.admin_inv_safety_tx(uuid, uuid, numeric) from public, anon;
revoke execute on function public.admin_inv_supplier_save_tx(uuid, text, text, text, text, boolean) from public, anon;
revoke execute on function public.admin_inv_receipts_tx(uuid, date, date) from public, anon;
revoke execute on function public.admin_inv_receipt_tx(uuid) from public, anon;
revoke execute on function public.admin_inv_recall_tx(uuid, uuid) from public, anon;
revoke execute on function public.admin_inv_receipt_post_tx(uuid, uuid, date, text, text, jsonb, uuid) from public, anon;
revoke execute on function public.admin_inv_receipt_void_tx(uuid, text) from public, anon;
revoke execute on function public.admin_inv_pos_tx(uuid, date, date) from public, anon;
revoke execute on function public.admin_inv_po_tx(uuid) from public, anon;
revoke execute on function public.admin_inv_po_save_tx(uuid, uuid, date, date, text, jsonb) from public, anon;
revoke execute on function public.admin_inv_po_approve_tx(uuid) from public, anon;
revoke execute on function public.admin_inv_po_end_tx(uuid, text) from public, anon;
revoke execute on function public.admin_inv_set_po_limit_tx(bigint) from public, anon;
grant execute on function public.admin_inv_overview_tx(uuid) to authenticated;
grant execute on function public.admin_inv_item_save_tx(uuid, text, text, text, text, numeric, text, text, text, text, boolean) to authenticated;
grant execute on function public.admin_inv_safety_tx(uuid, uuid, numeric) to authenticated;
grant execute on function public.admin_inv_supplier_save_tx(uuid, text, text, text, text, boolean) to authenticated;
grant execute on function public.admin_inv_receipts_tx(uuid, date, date) to authenticated;
grant execute on function public.admin_inv_receipt_tx(uuid) to authenticated;
grant execute on function public.admin_inv_recall_tx(uuid, uuid) to authenticated;
grant execute on function public.admin_inv_receipt_post_tx(uuid, uuid, date, text, text, jsonb, uuid) to authenticated;
grant execute on function public.admin_inv_receipt_void_tx(uuid, text) to authenticated;
grant execute on function public.admin_inv_pos_tx(uuid, date, date) to authenticated;
grant execute on function public.admin_inv_po_tx(uuid) to authenticated;
grant execute on function public.admin_inv_po_save_tx(uuid, uuid, date, date, text, jsonb) to authenticated;
grant execute on function public.admin_inv_po_approve_tx(uuid) to authenticated;
grant execute on function public.admin_inv_po_end_tx(uuid, text) to authenticated;
grant execute on function public.admin_inv_set_po_limit_tx(bigint) to authenticated;
revoke execute on function public._inv_moves_no_mutate() from public, anon, authenticated;

-- ── 驗證（單一 SELECT；不 raise，硬規則 1.8）────────────────
select
  (select case when count(*) = 8 then '✅' else '🔴 ' || count(*) || '/8' end from pg_class
    where relnamespace = 'public'::regnamespace and relkind = 'r' and relrowsecurity
      and relname in ('inv_suppliers', 'inv_items', 'inv_store_items', 'inv_moves', 'inv_receipts', 'inv_receipt_lines', 'inv_pos', 'inv_po_lines')) as "① 八張表都在、RLS 開",
  (select case when count(*) = 0 then '✅' else '🔴 有 ' || count(*) || ' 條' end from pg_policies
    where schemaname = 'public' and tablename like 'inv\_%') as "② 0 policy",
  (select case when count(*) = 1 then '✅' else '🔴' end from pg_trigger where tgname = 'trg_inv_moves_no_mutate' and not tgisinternal) as "③ 流水不能改",
  (select case when pg_get_constraintdef(oid) ~ 'receipt' then '✅' else '🔴' end from pg_constraint
    where conrelid = 'public.fin_entries'::regclass and conname = 'fin_entries_source_check') as "④ 每月費用來源多進貨單",
  -- 9 支第一段 ＋ 6 支採購單 ＝ 15
  (select case when count(*) = 15 and bool_and(prosecdef) and bool_and(has_function_privilege('authenticated', oid, 'execute'))
                    and not bool_or(has_function_privilege('anon', oid, 'execute'))
               then '✅' else '🔴 ' || count(*) || '/15' end
     from pg_proc where pronamespace = 'public'::regnamespace and proname like 'admin\_inv\_%') as "⑤ 15 支函式後台叫得到、anon 叫不到",
  (select case when count(*) = 4 and not bool_or(has_function_privilege('authenticated', oid, 'execute')) then '✅' else '🔴' end
     from pg_proc where pronamespace = 'public'::regnamespace and proname in ('_inv_qty', '_inv_move', '_inv_can', '_inv_po_refresh')) as "⑥ 4 支內部函式前端叫不到",
  (select case when bool_and(pg_get_functiondef(oid) ~ 'receipt') and count(*) = 3 then '✅' else '🔴' end
     from pg_proc where pronamespace = 'public'::regnamespace
      and proname in ('admin_fin_save_entry_tx', 'admin_fin_delete_entry_tx', 'admin_fin_range_tx')) as "⑦ 每月費用三支認得進貨單",
  (select case when count(*) = 3 and bool_and(has_function_privilege('authenticated', oid, 'execute')) then '✅' else '🔴' end
     from pg_proc where pronamespace = 'public'::regnamespace
      and proname in ('admin_fin_save_entry_tx', 'admin_fin_delete_entry_tx', 'admin_fin_range_tx')) as "⑧ 那三支後台還叫得到",
  (select case when pg_get_functiondef(oid) ~ '''PR''' and pg_get_functiondef(oid) ~ '''PO''' then '✅' else '🔴' end
     from pg_proc where pronamespace = 'public'::regnamespace and proname = 'next_doc_no') as "⑨ 單號多 PR、PO",
  (select case when count(*) = 1 and pg_get_function_identity_arguments(min(oid)) like '%p_po uuid' then '✅' else '🔴 ' || count(*) end
     from pg_proc where pronamespace = 'public'::regnamespace and proname = 'admin_inv_receipt_post_tx') as "⑩ 入庫只有一個版本（多 p_po）",
  (select case when pg_get_functiondef('public.can(text)'::regprocedure) ~ 'manager'
                and has_function_privilege('authenticated', 'public.can(text)'::regprocedure, 'execute') then '✅' else '🔴' end) as "⑪ 店長進得了後台、can 還叫得到",
  (select case when inv_po_approval_limit = 5000 then '✅' else '⚪ ' || inv_po_approval_limit end from orgs order by created_at limit 1) as "⑫ 核准門檻預設 5,000";
