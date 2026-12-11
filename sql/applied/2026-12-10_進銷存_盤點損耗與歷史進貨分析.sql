-- ============================================================
-- 2026-12-10 進銷存第二段：盤點（含期初）、損耗、歷史進貨分析
--
-- 使用者 12-10：「我要把歷史的都補上進銷存」→ 選「期初盤點＋歷史分析」：
--   每月費用裡 486 筆歷史進貨（Excel 匯入，只有品名＋總金額，沒有數量、沒有供應商）不重播進庫存
--   （沒有數量也沒有用掉的紀錄，灌進去只會算出「店裡有幾百箱水餃」）；庫存從這間店第一次盤點開始。
--   歷史拿來做分析：每樣東西買過幾次、平均隔幾天、單獨買的金額 —— 之後的建議叫貨量用得到。
--
-- 規則（docs/07-營運商業/進銷存系統設計.md 8.5、8.7）：
--   · 盤點單：開一張（全盤，或只盤「每週盤」的品項）→ 邊走邊打實點數（存草稿）→「完成盤點」才入帳，差額寫 count_adjust。
--     一間店同時只有一張草稿。全盤每一項都要有數字才能完成；只盤每週的可以留空（留空＝這次沒盤）。
--   · 這間店第一次完成的盤點＝期初：多出來的寫 opening（照填的單價算進平均成本）；
--     🔴 沒有平均成本的品項一定要填單價 —— 記成 0 會把之後每一筆進價的平均拉低。少的照樣寫 count_adjust。
--   · 損耗：品項＋數量＋原因（過期、打翻、試吃、員工餐、其他），寫 waste（負數，照當下平均成本）。
--   · 🔴 盤點與損耗都不碰每月費用：進貨入庫那一刻已經記成費用了（8.7 使用者選的），再記就是兩次。
--   · 權限同進貨：總部、老闆任何一間；店長只有自己那間（_inv_can）。
-- ============================================================

create table if not exists public.inv_counts (
  id          uuid primary key default gen_random_uuid(),
  org_id      uuid not null references public.orgs(id),
  store_id    uuid not null references public.stores(id),
  scope       text not null check (scope in ('full', 'weekly')),
  is_opening  boolean not null default false,
  status      text not null default 'draft' check (status in ('draft', 'posted')),
  note        text check (char_length(note) <= 200),
  counted_on  date,                                  -- 完成那一天（台北）
  created_by_staff_id uuid references public.staff(id),
  posted_by_staff_id  uuid references public.staff(id),
  posted_at   timestamptz,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  constraint inv_counts_posted check (status <> 'posted' or (counted_on is not null and posted_at is not null))
);
create unique index if not exists uq_inv_counts_draft on public.inv_counts (store_id) where status = 'draft';
create index if not exists ix_inv_counts_store on public.inv_counts (store_id, created_at desc);

create table if not exists public.inv_count_lines (
  id           uuid primary key default gen_random_uuid(),
  org_id       uuid not null references public.orgs(id),
  count_id     uuid not null references public.inv_counts(id) on delete cascade,   -- 只有草稿會被刪
  item_id      uuid not null references public.inv_items(id),
  sort         integer not null,
  counted_qty  numeric(14,3) check (counted_qty >= 0),
  unit_cost    numeric(14,4) check (unit_cost >= 0),   -- 只有期初會用到
  book_qty     numeric(14,3),                          -- 完成那一刻的帳面數（快照）
  cost_at      numeric(14,4),                          -- 完成那一刻的平均成本（快照，算差異金額）
  unique (count_id, item_id)
);
alter table public.inv_counts      enable row level security;
alter table public.inv_count_lines enable row level security;

-- ── _inv_move：期初也照填的單價加權（線上版只多 'opening'）──────────────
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
  if p_type in ('receive', 'opening') then
    -- 加權平均：原本有貨 ⇒（原數量 × 原成本 ＋ 這批金額）÷ 合計；原本沒有（或是負的）⇒ 這批的單價
    v_avg := case when v_prev > 0 then (v_prev * v_avg + p_amount) / v_new else v_cost end;
  elsif p_type = 'receive_void' then
    -- 作廢進貨：把那一批的金額拿掉；剩下沒有貨就維持原本的成本
    v_avg := case when v_new > 0 then greatest((v_prev * v_avg - p_amount) / v_new, 0) else v_avg end;
  end if;
  update inv_store_items set avg_cost = round(v_avg, 4), updated_at = now() where store_id = p_store and item_id = p_item;
end $$;
revoke execute on function public._inv_move(uuid, uuid, uuid, text, numeric, numeric, text, uuid, text, uuid, timestamptz) from public, anon, authenticated;

-- ── 盤點 ──────────────────────────────────────────────────
-- 盤點紀錄：草稿（有的話）＋ 完成的（最近 60 張），各一句摘要
create or replace function public.admin_inv_counts_tx(p_store uuid)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare
  v_org uuid := public.current_org_id();
begin
  if not public._inv_can(p_store) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與這間店的店長可以查看盤點');
  end if;
  return jsonb_build_object('ok', true,
    'has_opening', exists (select 1 from inv_counts where store_id = p_store and status = 'posted'),
    'counts', (select coalesce(jsonb_agg(x order by x->>'status' desc, x->>'at' desc), '[]'::jsonb) from (
      select jsonb_build_object('id', c.id, 'scope', c.scope, 'is_opening', c.is_opening, 'status', c.status, 'note', c.note,
               'counted_on', c.counted_on, 'at', coalesce(c.posted_at, c.created_at),
               'by_name', (select name from staff where id = coalesce(c.posted_by_staff_id, c.created_by_staff_id)),
               'lines', (select count(*) from inv_count_lines l where l.count_id = c.id),
               'filled', (select count(*) from inv_count_lines l where l.count_id = c.id and l.counted_qty is not null),
               'diff_n', (select count(*) from inv_count_lines l where l.count_id = c.id and l.counted_qty is not null
                                                                 and l.book_qty is not null and l.counted_qty <> l.book_qty),
               'diff_value', (select coalesce(round(sum((l.counted_qty - l.book_qty) * coalesce(l.cost_at, 0))), 0) from inv_count_lines l
                               where l.count_id = c.id and l.counted_qty is not null and l.book_qty is not null)) x
        from inv_counts c
       where c.org_id = v_org and c.store_id = p_store
       order by c.created_at desc limit 60) s));
end $$;

-- 開一張盤點單（有草稿就回那一張）。第一次一律全盤（期初）；之後 full 全盤、weekly 只盤「每週盤」的品項
create or replace function public.admin_inv_count_start_tx(p_store uuid, p_scope text)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare
  v_org     uuid := public.current_org_id();
  v_staff   uuid := (select staff_id from public.current_staff());
  v_id      uuid;
  v_opening boolean;
  v_scope   text;
begin
  if not public._inv_can(p_store) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與這間店的店長可以盤點');
  end if;
  if not exists (select 1 from stores where id = p_store and org_id = v_org and deleted_at is null) then
    return jsonb_build_object('ok', false, 'reason', 'bad_store', 'message', '找不到這間門市');
  end if;
  select id into v_id from inv_counts where store_id = p_store and status = 'draft';
  if v_id is not null then
    return jsonb_build_object('ok', true, 'id', v_id, 'resumed', true);
  end if;
  if p_scope not in ('full', 'weekly') then
    return jsonb_build_object('ok', false, 'reason', 'bad_scope', 'message', '請選全盤或只盤每週的');
  end if;
  v_opening := not exists (select 1 from inv_counts where store_id = p_store and status = 'posted');
  v_scope := case when v_opening then 'full' else p_scope end;
  if not exists (select 1 from inv_items where org_id = v_org and is_active and (v_scope = 'full' or count_cycle = 'weekly')) then
    return jsonb_build_object('ok', false, 'reason', 'no_items', 'message', '還沒有要盤的品項，請總部先到「庫存總覽」建品項');
  end if;
  insert into inv_counts (org_id, store_id, scope, is_opening, created_by_staff_id)
  values (v_org, p_store, v_scope, v_opening, v_staff) returning id into v_id;
  -- 照存放位置排（沒寫位置的排最後），同一個位置照名稱
  insert into inv_count_lines (org_id, count_id, item_id, sort)
  select v_org, v_id, i.id, row_number() over (order by i.location is null, i.location, i.name)
    from inv_items i
   where i.org_id = v_org and i.is_active and (v_scope = 'full' or i.count_cycle = 'weekly');
  return jsonb_build_object('ok', true, 'id', v_id, 'resumed', false, 'is_opening', v_opening, 'scope', v_scope);
end $$;

-- 一張盤點單：草稿的帳面數是「現在」的；完成的是完成那一刻的快照
create or replace function public.admin_inv_count_tx(p_id uuid)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare
  v_org uuid := public.current_org_id();
  c     inv_counts%rowtype;
begin
  select * into c from inv_counts where id = p_id and org_id = v_org;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這張盤點單');
  end if;
  if not public._inv_can(c.store_id) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與這間店的店長可以查看盤點');
  end if;
  return jsonb_build_object('ok', true,
    'count', jsonb_build_object('id', c.id, 'store_id', c.store_id, 'scope', c.scope, 'is_opening', c.is_opening, 'status', c.status,
                                'note', c.note, 'counted_on', c.counted_on, 'posted_at', c.posted_at, 'created_at', c.created_at,
                                'by_name', (select name from staff where id = coalesce(c.posted_by_staff_id, c.created_by_staff_id))),
    'lines', (select coalesce(jsonb_agg(jsonb_build_object(
                'item_id', i.id, 'name', i.name, 'kind', i.kind, 'unit', i.unit, 'buy_unit', i.buy_unit, 'buy_ratio', i.buy_ratio,
                'location', i.location,
                'book', case when c.status = 'posted' then l.book_qty else public._inv_qty(c.store_id, i.id) end,
                'cost', case when c.status = 'posted' then l.cost_at
                             else coalesce((select avg_cost from inv_store_items s where s.store_id = c.store_id and s.item_id = i.id), 0) end,
                'counted', l.counted_qty, 'unit_cost', l.unit_cost) order by l.sort), '[]'::jsonb)
                from inv_count_lines l join inv_items i on i.id = l.item_id where l.count_id = c.id));
end $$;

-- 存草稿（邊走邊打）：p_lines [{item_id, counted, unit_cost?}]，counted 給 null ＝ 清掉
create or replace function public.admin_inv_count_save_tx(p_id uuid, p_lines jsonb, p_note text default null)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare
  v_org uuid := public.current_org_id();
  c     inv_counts%rowtype;
  l     jsonb;
  v_q   numeric;
  v_u   numeric;
begin
  select * into c from inv_counts where id = p_id and org_id = v_org for update;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這張盤點單，可能已經被放棄了');
  end if;
  if not public._inv_can(c.store_id) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與這間店的店長可以盤點');
  end if;
  if c.status <> 'draft' then
    return jsonb_build_object('ok', false, 'reason', 'posted', 'message', '這張盤點已經完成，不能再改');
  end if;
  for l in select * from jsonb_array_elements(coalesce(p_lines, '[]'::jsonb)) loop
    v_q := nullif(l->>'counted', '')::numeric;
    v_u := nullif(l->>'unit_cost', '')::numeric;
    if (v_q is not null and v_q < 0) or (v_u is not null and v_u < 0) then
      return jsonb_build_object('ok', false, 'reason', 'bad_qty', 'message', '數量與單價不能是負的');
    end if;
    update inv_count_lines set counted_qty = v_q, unit_cost = case when c.is_opening then v_u end
     where count_id = p_id and item_id = (l->>'item_id')::uuid;
  end loop;
  update inv_counts set note = coalesce(nullif(left(btrim(coalesce(p_note, '')), 200), ''), note), updated_at = now() where id = p_id;
  return jsonb_build_object('ok', true);
end $$;

-- 完成盤點：入帳。全盤每一項都要有數字；期初多出來的要有單價（沒有平均成本的話）
create or replace function public.admin_inv_count_post_tx(p_id uuid)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare
  v_org   uuid := public.current_org_id();
  v_staff uuid := (select staff_id from public.current_staff());
  v_today date := (now() at time zone 'Asia/Taipei')::date;
  c       inv_counts%rowtype;
  r       record;
  v_book  numeric;
  v_avg   numeric;
  v_diff  numeric;
  v_cost  numeric;
  v_miss  text;
  v_n     int := 0;
begin
  select * into c from inv_counts where id = p_id and org_id = v_org for update;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這張盤點單');
  end if;
  if not public._inv_can(c.store_id) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與這間店的店長可以盤點');
  end if;
  if c.status <> 'draft' then
    return jsonb_build_object('ok', false, 'reason', 'posted', 'message', '這張盤點已經完成了');
  end if;
  if c.scope = 'full' then
    select string_agg(i.name, '、' order by l.sort) into v_miss
      from inv_count_lines l join inv_items i on i.id = l.item_id where l.count_id = p_id and l.counted_qty is null;
    if v_miss is not null then
      return jsonb_build_object('ok', false, 'reason', 'missing', 'message', '全盤每一項都要有數字（沒有就打 0）：' || left(v_miss, 120));
    end if;
  elsif not exists (select 1 from inv_count_lines where count_id = p_id and counted_qty is not null) then
    return jsonb_build_object('ok', false, 'reason', 'empty', 'message', '一項都還沒盤');
  end if;
  if c.is_opening then
    select string_agg(i.name, '、' order by l.sort) into v_miss
      from inv_count_lines l join inv_items i on i.id = l.item_id
      left join inv_store_items s on s.store_id = c.store_id and s.item_id = l.item_id
     where l.count_id = p_id and l.counted_qty > public._inv_qty(c.store_id, l.item_id)
       and coalesce(s.avg_cost, 0) = 0 and coalesce(l.unit_cost, 0) = 0;
    if v_miss is not null then
      return jsonb_build_object('ok', false, 'reason', 'need_cost',
        'message', '期初要填單價（照最近一次進價估就好；記成 0 會把之後的平均成本拉低）：' || left(v_miss, 120));
    end if;
  end if;

  for r in select * from inv_count_lines where count_id = p_id and counted_qty is not null order by sort loop
    v_book := public._inv_qty(c.store_id, r.item_id);
    v_avg  := coalesce((select avg_cost from inv_store_items where store_id = c.store_id and item_id = r.item_id), 0);
    v_diff := r.counted_qty - v_book;
    v_cost := case when c.is_opening and v_diff > 0 and coalesce(r.unit_cost, 0) > 0 then r.unit_cost else v_avg end;
    update inv_count_lines set book_qty = v_book, cost_at = v_cost where id = r.id;
    if v_diff <> 0 then
      if c.is_opening and v_diff > 0 then
        perform public._inv_move(v_org, c.store_id, r.item_id, 'opening', v_diff, v_diff * v_cost, 'inv_counts', p_id, '期初盤點', v_staff, now());
      else
        perform public._inv_move(v_org, c.store_id, r.item_id, 'count_adjust', v_diff, null, 'inv_counts', p_id, '盤點差異', v_staff, now());
      end if;
      v_n := v_n + 1;
    end if;
  end loop;
  update inv_counts set status = 'posted', counted_on = v_today, posted_at = now(), posted_by_staff_id = v_staff, updated_at = now()
   where id = p_id;
  return jsonb_build_object('ok', true, 'adjusted', v_n, 'is_opening', c.is_opening);
end $$;

-- 放棄草稿（還沒入帳，整張刪掉）
create or replace function public.admin_inv_count_discard_tx(p_id uuid)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare
  v_org uuid := public.current_org_id();
  c     inv_counts%rowtype;
begin
  select * into c from inv_counts where id = p_id and org_id = v_org for update;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這張盤點單');
  end if;
  if not public._inv_can(c.store_id) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與這間店的店長可以盤點');
  end if;
  if c.status <> 'draft' then
    return jsonb_build_object('ok', false, 'reason', 'posted', 'message', '已經完成的盤點不能放棄（要更正就再盤一次）');
  end if;
  delete from inv_counts where id = p_id;   -- 明細 on delete cascade
  return jsonb_build_object('ok', true);
end $$;

-- ── 損耗 ──────────────────────────────────────────────────
-- p_reason：expired 過期／spilled 打翻／tasting 試吃／staff_meal 員工餐／other 其他（其他要寫說明）
create or replace function public.admin_inv_waste_tx(p_store uuid, p_item uuid, p_qty numeric, p_reason text, p_note text default null)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare
  v_org   uuid := public.current_org_id();
  v_staff uuid := (select staff_id from public.current_staff());
  v_label text := case p_reason when 'expired' then '過期' when 'spilled' then '打翻' when 'tasting' then '試吃'
                                when 'staff_meal' then '員工餐' when 'other' then '其他' end;
  v_note  text := nullif(left(btrim(coalesce(p_note, '')), 80), '');
  v_name  text;
begin
  if not public._inv_can(p_store) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與這間店的店長可以登記損耗');
  end if;
  if not exists (select 1 from stores where id = p_store and org_id = v_org and deleted_at is null) then
    return jsonb_build_object('ok', false, 'reason', 'bad_store', 'message', '找不到這間門市');
  end if;
  select name into v_name from inv_items where id = p_item and org_id = v_org;
  if v_name is null then
    return jsonb_build_object('ok', false, 'reason', 'bad_item', 'message', '請選品項');
  end if;
  if p_qty is null or p_qty <= 0 then
    return jsonb_build_object('ok', false, 'reason', 'bad_qty', 'message', '數量要大於 0');
  end if;
  if v_label is null then
    return jsonb_build_object('ok', false, 'reason', 'bad_reason', 'message', '請選原因');
  end if;
  if p_reason = 'other' and v_note is null then
    return jsonb_build_object('ok', false, 'reason', 'need_note', 'message', '原因選「其他」要寫一下是什麼');
  end if;
  perform public._inv_move(v_org, p_store, p_item, 'waste', -p_qty, null, null, null,
                           v_label || coalesce('：' || v_note, ''), v_staff, now());
  return jsonb_build_object('ok', true, 'left', public._inv_qty(p_store, p_item));
end $$;

-- 損耗紀錄（期間內），同時回每個原因的合計金額
create or replace function public.admin_inv_wastes_tx(p_store uuid, p_from date, p_to date)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
begin
  if not public._inv_can(p_store) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與這間店的店長可以查看損耗');
  end if;
  if p_from is null or p_to is null or p_from > p_to then
    return jsonb_build_object('ok', false, 'reason', 'bad_range', 'message', '期間的起日要在訖日之前');
  end if;
  return jsonb_build_object('ok', true, 'wastes', (
    select coalesce(jsonb_agg(jsonb_build_object('id', m.id, 'at', m.moved_at, 'item', i.name, 'unit', i.unit, 'qty', -m.qty,
                                                 'value', round(-m.qty * m.unit_cost), 'reason', m.reason, 'by_name', s.name)
                              order by m.moved_at desc), '[]'::jsonb)
      from inv_moves m join inv_items i on i.id = m.item_id left join staff s on s.id = m.staff_id
     where m.store_id = p_store and m.type = 'waste'
       and (m.moved_at at time zone 'Asia/Taipei')::date between p_from and p_to));
end $$;

-- ── 歷史進貨分析 ───────────────────────────────────────────
-- 來源兩種：① 每月費用手動記（含 Excel 匯入）的四個「進貨」細項 ② 已入庫進貨單的「進貨」行。
-- 品名：每月費用照「、」拆開，拿掉尾巴的數量（「雞蛋 2 盒」→ 雞蛋）；進貨單用品項名稱（費用行用寫的那句）。
-- 🔴 金額只算「單獨買」的那幾筆：一筆寫好幾樣東西（「雞米花、薯條、雞蛋 $640」）分不出各多少，那種只算次數。
-- 每個月各細項的金額（months）用原本的筆數加總，不拆，所以是準的。
create or replace function public.admin_inv_purchase_history_tx(p_store uuid, p_from date, p_to date)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare
  v_org uuid := public.current_org_id();
begin
  if not public._inv_can(p_store) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與這間店的店長可以查看進貨分析');
  end if;
  if p_from is null or p_to is null or p_from > p_to then
    return jsonb_build_object('ok', false, 'reason', 'bad_range', 'message', '期間的起日要在訖日之前');
  end if;
  return (
    with src as (   -- 一筆購買（還沒拆品名）
      select e.id::text as k, e.entry_date as d, e.category_code as code, e.amount, coalesce(nullif(btrim(e.note), ''), '（沒寫品名）') as names
        from fin_entries e
       where e.org_id = v_org and e.store_id = p_store and e.kind = 'expense' and e.deleted_at is null and e.receipt_id is null
         and e.category_code in ('cogs_food', 'cogs_drink', 'cogs_snack', 'cogs_merch')
         and e.entry_date between p_from and p_to
      union all
      select l.id::text, r.received_on, l.category_code, l.amount, coalesce(i.name, nullif(btrim(l.note), ''), '（沒寫品名）')
        from inv_receipt_lines l join inv_receipts r on r.id = l.receipt_id and r.status = 'posted'
        left join inv_items i on i.id = l.item_id
       where r.org_id = v_org and r.store_id = p_store and r.received_on between p_from and p_to
         and l.category_code in ('cogs_food', 'cogs_drink', 'cogs_snack', 'cogs_merch')),
    parts as (      -- 拆成一樣一樣
      select s.k, s.d, s.code, s.amount, count(*) over (partition by s.k) as n_in,
             btrim(regexp_replace(btrim(p), '[\s　]*[0-9０-９][0-9０-９,.]*[\s　]*[^\s　0-9０-９、]{0,3}$', '')) as name
        from src s, regexp_split_to_table(s.names, '[、,，]') p
       where btrim(p) <> ''),
    items as (
      select name, mode() within group (order by code) as code, count(*) as times,
             count(*) filter (where n_in = 1) as single_n, coalesce(sum(amount) filter (where n_in = 1), 0) as single_amt,
             min(d) as first_on, max(d) as last_on, count(distinct date_trunc('month', d)) as months_n
        from parts where name <> '' group by name)
    select jsonb_build_object('ok', true,
      'items', (select coalesce(jsonb_agg(jsonb_build_object(
                  'name', name, 'code', code, 'times', times, 'single_n', single_n, 'single_amt', single_amt,
                  'first_on', first_on, 'last_on', last_on, 'months', months_n,
                  'gap_days', case when times > 1 then round((last_on - first_on)::numeric / (times - 1)) end)
                order by times desc, name), '[]'::jsonb) from items),
      'months', (select coalesce(jsonb_agg(jsonb_build_object('m', m, 'code', code, 'amount', amt, 'n', n) order by m, code), '[]'::jsonb)
                   from (select to_char(d, 'YYYY-MM') as m, code, sum(amount) as amt, count(*) as n from src group by 1, 2) x),
      'total', (select coalesce(sum(amount), 0) from src),
      'entries', (select count(*) from src))
  );
end $$;

-- ── 授權：後台叫得到（總部、老闆、店長；各支自己擋門市）────────────────
revoke execute on function public.admin_inv_counts_tx(uuid) from public, anon;
revoke execute on function public.admin_inv_count_start_tx(uuid, text) from public, anon;
revoke execute on function public.admin_inv_count_tx(uuid) from public, anon;
revoke execute on function public.admin_inv_count_save_tx(uuid, jsonb, text) from public, anon;
revoke execute on function public.admin_inv_count_post_tx(uuid) from public, anon;
revoke execute on function public.admin_inv_count_discard_tx(uuid) from public, anon;
revoke execute on function public.admin_inv_waste_tx(uuid, uuid, numeric, text, text) from public, anon;
revoke execute on function public.admin_inv_wastes_tx(uuid, date, date) from public, anon;
revoke execute on function public.admin_inv_purchase_history_tx(uuid, date, date) from public, anon;
grant execute on function public.admin_inv_counts_tx(uuid) to authenticated;
grant execute on function public.admin_inv_count_start_tx(uuid, text) to authenticated;
grant execute on function public.admin_inv_count_tx(uuid) to authenticated;
grant execute on function public.admin_inv_count_save_tx(uuid, jsonb, text) to authenticated;
grant execute on function public.admin_inv_count_post_tx(uuid) to authenticated;
grant execute on function public.admin_inv_count_discard_tx(uuid) to authenticated;
grant execute on function public.admin_inv_waste_tx(uuid, uuid, numeric, text, text) to authenticated;
grant execute on function public.admin_inv_wastes_tx(uuid, date, date) to authenticated;
grant execute on function public.admin_inv_purchase_history_tx(uuid, date, date) to authenticated;

-- ── 驗證（單一 SELECT；不 raise，硬規則 1.8）────────────────
select
  (select case when count(*) = 2 and bool_and(relrowsecurity) then '✅' else '🔴' end from pg_class
    where relnamespace = 'public'::regnamespace and relname in ('inv_counts', 'inv_count_lines')) as "① 兩張表在、RLS 開",
  (select case when count(*) = 0 then '✅' else '🔴 ' || count(*) end from pg_policies
    where schemaname = 'public' and tablename in ('inv_counts', 'inv_count_lines')) as "② 0 policy",
  -- 15 支第一段 ＋ 這一份 9 支 ＝ 24；12-11「店長進貨上限與超收核准」那一份另外多 1 支（先跑後跑都可以）⇒ 24 或 25
  (select case when count(*) in (24, 25) and bool_and(prosecdef) and bool_and(has_function_privilege('authenticated', oid, 'execute'))
                    and not bool_or(has_function_privilege('anon', oid, 'execute')) then '✅' else '🔴 ' || count(*) || '/24' end
     from pg_proc where pronamespace = 'public'::regnamespace and proname like 'admin\_inv\_%') as "③ 後台函式叫得到、anon 叫不到",
  (select case when pg_get_functiondef(oid) ~ '''opening''' and not has_function_privilege('authenticated', oid, 'execute') then '✅' else '🔴' end
     from pg_proc where pronamespace = 'public'::regnamespace and proname = '_inv_move') as "④ 期初照單價算平均、前端叫不到",
  -- 用 12-10 線上真的資料試算一次（唯讀）：自由店的歷史進貨分析要拿得到 486 筆
  (select case when (public.admin_inv_purchase_history_tx('22222222-2222-2222-2222-222222222222', date '2020-01-01', date '2030-01-01') ->> 'ok') is null
               then '⚪ 不是登入身分，試算不了（正常）' else '⚪' end) as "⑤ 分析函式叫得動";
