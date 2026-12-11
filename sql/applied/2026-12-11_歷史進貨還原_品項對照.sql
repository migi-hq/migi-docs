-- ============================================================
-- 2026-12-11 歷史進貨還原（第一步）：品項對照改在管理後台填（使用者：「EXCEL 你改成系統讓我填」）
--
-- 背景：使用者 12-10「假設 2 年前一開始就是走完整進銷存流程，盡可能還原」。
--   每月費用裡 486 筆歷史進貨只有「品名＋總金額」，沒有數量、沒有供應商。要還原成進貨單，得先知道每一樣東西：
--   進庫存還是只記費用、庫存單位、一箱幾個、單價（金額 ÷ 單價 ＝ 數量）、跟誰買的。原本用 Excel 問，改成後台一頁。
-- 這一份只做「填對照」：
--   inv_backfill_items            一間店一樣東西一列（RLS 開、0 policy）
--   _inv_history_parts            🆕 把歷史進貨拆成一樣一樣的那段邏輯抽出來（原本寫在 admin_inv_purchase_history_tx 裡），全系統只有這一份
--   admin_inv_purchase_history_tx 改叫它（回傳不變）
--   admin_inv_backfill_tx         讀：每一樣東西的統計 ＋ 填好的對照 ＋ 每一次的進貨紀錄（給人對照用）
--   admin_inv_backfill_save_tx    存一樣東西的對照
-- 還原本身（把 486 筆變成進貨單、推估用量）是下一份，等對照填完、先給使用者看預覽才跑。
-- 權限：只有老闆與總部（can('finance.write')）。這是補歷史帳，不是店長的日常。
-- 順手修一個小地方：一筆裡有「只有數字」的片段（例：「鑰匙圈、100 個」拆出一段空白品名）原本會讓那一筆被當成「好幾樣合買」，
--   現在空白的片段不算，那一筆算單獨買。
-- ============================================================

create table if not exists public.inv_backfill_items (
  id          uuid primary key default gen_random_uuid(),
  org_id      uuid not null references public.orgs(id),
  store_id    uuid not null references public.stores(id),
  name        text not null check (char_length(btrim(name)) between 1 and 60),       -- 從歷史進貨拆出來的品名
  mode        text check (mode in ('item', 'expense')),                               -- 進庫存｜只記費用
  unit        text check (char_length(btrim(unit)) between 1 and 6),                  -- 庫存單位
  buy_unit    text check (char_length(btrim(buy_unit)) between 1 and 6),              -- 整箱單位
  buy_ratio   numeric(14,3) check (buy_ratio > 0),                                    -- 一箱幾個
  price_per   text not null default 'unit' check (price_per in ('unit', 'buy')),      -- 單價是每個庫存單位，還是每箱
  prices      jsonb not null default '[]'::jsonb,                                     -- [{from: null|'YYYY-MM-DD', price}]，第一筆 from = null 是最早的價錢
  supplier    text check (char_length(supplier) <= 40),
  note        text check (char_length(note) <= 200),
  confirmed   boolean not null default false,                                         -- false ＝ 只是系統先填的建議，使用者還沒確認
  updated_by_staff_id uuid references public.staff(id),
  updated_at  timestamptz not null default now(),
  constraint inv_backfill_items_buy_pair check ((buy_unit is null) = (buy_ratio is null)),
  unique (store_id, name)
);
alter table public.inv_backfill_items enable row level security;
comment on table public.inv_backfill_items is '歷史進貨還原的品項對照：每月費用裡的歷史進貨（只有品名與金額）要還原成進貨單，每一樣東西的單位、單價、供應商';

-- ── 內部：歷史進貨拆成一樣一樣（全系統只有這一份）─────────────────────
-- 來源兩種：fin ＝ 每月費用手動記（含 Excel 匯入）的四個「進貨」細項；receipt ＝ 已入庫進貨單的「進貨」行。
-- 品名：照「、」拆開，拿掉尾巴的數量（「雞蛋 2 盒」→ 雞蛋）；進貨單用品項名稱（費用行用寫的那句）。
-- n_in ＝ 那一筆裡有幾樣東西（1 ＝ 單獨買，金額就是它的；2 以上分不出各多少）。
create or replace function public._inv_history_parts(p_store uuid, p_from date, p_to date)
returns table (src text, k text, d date, code text, amount numeric, names text, n_in bigint, name text)
language sql stable security definer set search_path to 'public' as $$
  with s as (
    select 'fin'::text as src, e.id::text as k, e.entry_date as d, e.category_code as code, e.amount::numeric as amount,
           coalesce(nullif(btrim(e.note), ''), '（沒寫品名）') as names
      from fin_entries e
     where e.store_id = p_store and e.kind = 'expense' and e.deleted_at is null and e.receipt_id is null
       and e.category_code in ('cogs_food', 'cogs_drink', 'cogs_snack', 'cogs_merch')
       and e.entry_date between p_from and p_to
    union all
    select 'receipt', l.id::text, r.received_on, l.category_code, l.amount::numeric,
           coalesce(i.name, nullif(btrim(l.note), ''), '（沒寫品名）')
      from inv_receipt_lines l join inv_receipts r on r.id = l.receipt_id and r.status = 'posted'
      left join inv_items i on i.id = l.item_id
     where r.store_id = p_store and r.received_on between p_from and p_to
       and l.category_code in ('cogs_food', 'cogs_drink', 'cogs_snack', 'cogs_merch')),
  p as (
    select s.src, s.k, s.d, s.code, s.amount, s.names,
           btrim(regexp_replace(btrim(x), '[\s　]*[0-9０-９][0-9０-９,.]*[\s　]*[^\s　0-9０-９、]{0,3}$', '')) as name
      from s, regexp_split_to_table(s.names, '[、,，]') x
     where btrim(x) <> '')
  select p.src, p.k, p.d, p.code, p.amount, p.names, count(*) over (partition by p.k), p.name
    from p where p.name <> '';
$$;
revoke execute on function public._inv_history_parts(uuid, date, date) from public, anon, authenticated;

-- ── 歷史進貨分析：改叫上面那一支（回傳的鍵不變）──────────────────────
create or replace function public.admin_inv_purchase_history_tx(p_store uuid, p_from date, p_to date)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
begin
  if not public._inv_can(p_store) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與這間店的店長可以查看進貨分析');
  end if;
  if p_from is null or p_to is null or p_from > p_to then
    return jsonb_build_object('ok', false, 'reason', 'bad_range', 'message', '期間的起日要在訖日之前');
  end if;
  return (
    with parts as (select * from public._inv_history_parts(p_store, p_from, p_to)),
    src as (select distinct on (k) k, d, code, amount from parts),
    items as (
      select name, mode() within group (order by code) as code, count(*) as times,
             count(*) filter (where n_in = 1) as single_n, coalesce(sum(amount) filter (where n_in = 1), 0) as single_amt,
             min(d) as first_on, max(d) as last_on, count(distinct date_trunc('month', d)) as months_n
        from parts group by name)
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

-- ── 讀：每一樣東西的統計 ＋ 對照 ＋ 每一次的進貨紀錄 ───────────────────
-- 只看還沒還原的（每月費用手動記的那些，src = fin）；還原之後那些筆會掛上進貨單，自然從這裡消失
create or replace function public.admin_inv_backfill_tx(p_store uuid)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare
  v_org   uuid := public.current_org_id();
  v_today date := (now() at time zone 'Asia/Taipei')::date;
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有老闆與總部可以還原歷史進貨');
  end if;
  if not exists (select 1 from stores where id = p_store and org_id = v_org and deleted_at is null) then
    return jsonb_build_object('ok', false, 'reason', 'bad_store', 'message', '找不到這間門市');
  end if;
  return (
    with parts as (select * from public._inv_history_parts(p_store, date '2015-01-01', v_today) where src = 'fin'),
    agg as (
      select name, mode() within group (order by code) as code, count(*) as times,
             count(*) filter (where n_in = 1) as single_n, coalesce(sum(amount) filter (where n_in = 1), 0) as single_amt,
             min(amount) filter (where n_in = 1) as single_min, max(amount) filter (where n_in = 1) as single_max,
             min(d) as first_on, max(d) as last_on
        from parts group by name)
    select jsonb_build_object('ok', true,
      'items', (select coalesce(jsonb_agg(jsonb_build_object(
                  'name', a.name, 'code', a.code, 'category', (select label from fin_categories c where c.code = a.code),
                  'times', a.times, 'single_n', a.single_n, 'single_amt', a.single_amt, 'single_min', a.single_min, 'single_max', a.single_max,
                  'first_on', a.first_on, 'last_on', a.last_on,
                  'gap_days', case when a.times > 1 then round((a.last_on - a.first_on)::numeric / (a.times - 1)) end,
                  'mode', b.mode, 'unit', b.unit, 'buy_unit', b.buy_unit, 'buy_ratio', b.buy_ratio, 'price_per', coalesce(b.price_per, 'unit'),
                  'prices', coalesce(b.prices, '[]'::jsonb), 'supplier', b.supplier, 'note', b.note, 'confirmed', coalesce(b.confirmed, false))
                order by a.single_amt desc, a.times desc, a.name), '[]'::jsonb)
                  from agg a left join inv_backfill_items b on b.store_id = p_store and b.name = a.name),
      'parts', (select coalesce(jsonb_agg(jsonb_build_object('name', name, 'd', d, 'amount', amount, 'n_in', n_in, 'names', names) order by d desc, k), '[]'::jsonb)
                  from parts),
      'entries', (select count(distinct k) from parts),
      'total', (select coalesce(sum(amount), 0) from (select distinct on (k) k, amount from parts) x),
      'suppliers', (select coalesce(jsonb_agg(n order by n), '[]'::jsonb)
                      from (select name as n from inv_suppliers where org_id = v_org and is_active
                            union select supplier from inv_backfill_items where store_id = p_store and supplier is not null) s))
  );
end $$;

-- ── 存一樣東西的對照 ──────────────────────────────────────────
-- p_prices：[{from: null|'YYYY-MM-DD', price}]；第一筆 from 給 null（最早的價錢），之後每一筆是「從哪天起改成多少」
create or replace function public.admin_inv_backfill_save_tx(p_store uuid, p_name text, p_mode text, p_unit text, p_buy_unit text, p_buy_ratio numeric,
                                                             p_price_per text, p_prices jsonb, p_supplier text, p_note text)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare
  v_org    uuid := public.current_org_id();
  v_staff  uuid := (select staff_id from public.current_staff());
  v_today  date := (now() at time zone 'Asia/Taipei')::date;
  v_unit   text := nullif(btrim(coalesce(p_unit, '')), '');
  v_bu     text := nullif(btrim(coalesce(p_buy_unit, '')), '');
  v_sup    text := nullif(left(btrim(coalesce(p_supplier, '')), 40), '');
  v_note   text := nullif(left(btrim(coalesce(p_note, '')), 200), '');
  v_per    text := coalesce(p_price_per, 'unit');
  v_prices jsonb := '[]'::jsonb;
  e        jsonb;
  v_n      int := 0;
  v_from   date;
  v_prev   date;
  v_price  numeric;
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有老闆與總部可以還原歷史進貨');
  end if;
  if not exists (select 1 from stores where id = p_store and org_id = v_org and deleted_at is null) then
    return jsonb_build_object('ok', false, 'reason', 'bad_store', 'message', '找不到這間門市');
  end if;
  if not exists (select 1 from public._inv_history_parts(p_store, date '2015-01-01', v_today) h where h.src = 'fin' and h.name = p_name) then
    return jsonb_build_object('ok', false, 'reason', 'bad_name', 'message', '歷史進貨裡沒有這樣東西');
  end if;
  if p_mode is null or p_mode not in ('item', 'expense') then
    return jsonb_build_object('ok', false, 'reason', 'bad_mode', 'message', '請選進庫存還是只記費用');
  end if;

  if p_mode = 'item' then
    if v_unit is null or char_length(v_unit) > 6 then
      return jsonb_build_object('ok', false, 'reason', 'bad_unit', 'message', '庫存單位要填（例：包、桶、片），最多 6 個字');
    end if;
    if v_bu is not null and (char_length(v_bu) > 6 or p_buy_ratio is null or p_buy_ratio <= 0) then
      return jsonb_build_object('ok', false, 'reason', 'bad_ratio', 'message', '有整箱單位就要填一' || v_bu || '幾' || v_unit);
    end if;
    if v_per not in ('unit', 'buy') or (v_per = 'buy' and v_bu is null) then
      return jsonb_build_object('ok', false, 'reason', 'bad_per', 'message', '單價是每箱的話，要先填整箱單位');
    end if;
    if p_prices is null or jsonb_typeof(p_prices) <> 'array' or jsonb_array_length(p_prices) = 0 then
      return jsonb_build_object('ok', false, 'reason', 'need_price', 'message', '要填單價（用來把金額換回數量）');
    end if;
    if jsonb_array_length(p_prices) > 12 then
      return jsonb_build_object('ok', false, 'reason', 'too_many', 'message', '調價最多記 12 次');
    end if;
    for e in select * from jsonb_array_elements(p_prices) loop
      v_n := v_n + 1;
      v_price := nullif(e->>'price', '')::numeric;
      v_from  := nullif(e->>'from', '')::date;
      if v_price is null or v_price <= 0 then
        return jsonb_build_object('ok', false, 'reason', 'bad_price', 'message', '單價要大於 0');
      end if;
      if v_n = 1 and v_from is not null then
        return jsonb_build_object('ok', false, 'reason', 'bad_first', 'message', '第一個單價是最早的價錢，不用填日期');
      end if;
      if v_n > 1 and (v_from is null or v_from > v_today or (v_prev is not null and v_from <= v_prev)) then
        return jsonb_build_object('ok', false, 'reason', 'bad_from', 'message', '調價的日期要填、要一筆比一筆晚，而且不能是未來');
      end if;
      v_prev := coalesce(v_from, v_prev);
      v_prices := v_prices || jsonb_build_array(jsonb_build_object('from', v_from, 'price', v_price));
    end loop;
  else
    -- 只記費用：單位與單價都用不到，清掉
    v_unit := null; v_bu := null; v_per := 'unit';
  end if;

  insert into inv_backfill_items (org_id, store_id, name, mode, unit, buy_unit, buy_ratio, price_per, prices, supplier, note, confirmed, updated_by_staff_id, updated_at)
  values (v_org, p_store, p_name, p_mode, v_unit, v_bu, case when v_bu is not null then p_buy_ratio end, v_per, v_prices, v_sup, v_note, true, v_staff, now())
  on conflict (store_id, name) do update
     set mode = excluded.mode, unit = excluded.unit, buy_unit = excluded.buy_unit, buy_ratio = excluded.buy_ratio, price_per = excluded.price_per,
         prices = excluded.prices, supplier = excluded.supplier, note = excluded.note, confirmed = true,
         updated_by_staff_id = excluded.updated_by_staff_id, updated_at = now();
  return jsonb_build_object('ok', true);
end $$;

revoke execute on function public.admin_inv_backfill_tx(uuid) from public, anon;
revoke execute on function public.admin_inv_backfill_save_tx(uuid, text, text, text, text, numeric, text, jsonb, text, text) from public, anon;
grant  execute on function public.admin_inv_backfill_tx(uuid) to authenticated;
grant  execute on function public.admin_inv_backfill_save_tx(uuid, text, text, text, text, numeric, text, jsonb, text, text) to authenticated;

-- ── 庫存總覽多回一個數字：這間店還有幾筆沒還原的歷史進貨（只給老闆與總部）──────────
--   這一頁是一次性的（使用者 12-11：「這是臨時的嗎」）⇒ 不放側邊欄，庫存總覽上方有沒還原的才出現入口，還原完自己消失
--   撈線上版換一行（12-11 這支才用同樣的方式改過；找不到那一行就整份失敗，已經改過就跳過）
do $do$
declare
  v_def text := pg_get_functiondef('public.admin_inv_overview_tx'::regproc);
  v_old text := $t$    'can_master', public.can('finance.write'),$t$;
  v_n   int;
begin
  if position('''backfill_n''' in v_def) > 0 then
    return;
  end if;
  v_n := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
  if v_n <> 1 then
    raise exception '改不了 admin_inv_overview_tx：要換的那一行找到 % 處（應該剛好 1 處）', v_n;
  end if;
  execute replace(v_def, v_old, v_old || $t$
    'backfill_n', case when public.can('finance.write') then (
      select count(*) from fin_entries e
       where e.store_id = p_store and e.kind = 'expense' and e.deleted_at is null and e.receipt_id is null
         and e.category_code in ('cogs_food', 'cogs_drink', 'cogs_snack', 'cogs_merch')) end,$t$);
end $do$;

-- ── 自由店：先填好建議（進庫存還是費用、庫存單位），使用者確認才算數 ───────────
insert into public.inv_backfill_items (org_id, store_id, name, mode, unit)
select s.org_id, s.id, v.name, v.mode, v.unit
  from public.stores s,
       (values ('可樂機原料', 'item', '桶'), ('牛肉麵', 'item', '包'), ('水餃', 'item', '包'), ('厚片', 'item', '片'), ('鍋燒意麵', 'item', '包'),
               ('鍋燒意麵配料', 'item', '包'), ('刀削麵', 'item', '包'), ('薯條', 'item', '包'), ('雞塊', 'item', '包'), ('雞米花', 'item', '包'),
               ('起司條', 'item', '包'), ('薯餅', 'item', '包'), ('肉片', 'item', '包'), ('蟹肉棒', 'item', '包'), ('鑰匙圈', 'item', '個'),
               ('零食', 'expense', null), ('餅乾', 'expense', null), ('雞蛋', 'expense', null), ('青江菜', 'expense', null), ('番茄醬', 'expense', null),
               ('醬油', 'expense', null), ('沙茶醬', 'expense', null), ('辣椒醬', 'expense', null), ('鍋燒粉', 'expense', null), ('調味料', 'expense', null),
               ('沙拉油', 'expense', null), ('胡椒粉', 'expense', null), ('醋', 'expense', null), ('吸管', 'expense', null), ('塑膠袋', 'expense', null),
               ('竹籤', 'expense', null)) as v(name, mode, unit)
 where s.id = '22222222-2222-2222-2222-222222222222'
on conflict (store_id, name) do nothing;

-- ============================================================
-- 驗證（單一 SELECT；行為另外跑 sql/checks/2026-12-11_驗歷史進貨還原品項對照.sql）
-- ============================================================
select
  (select case when relrowsecurity and (select count(*) from pg_policies where schemaname = 'public' and tablename = 'inv_backfill_items') = 0
               then '✅' else '🔴' end from pg_class where relnamespace = 'public'::regnamespace and relname = 'inv_backfill_items') as "① 對照表在、RLS 開、0 policy",
  (select case when count(*) = 4 and count(*) filter (where n = 1) = 4 then '✅' else '🔴 ' || coalesce(string_agg(proname || '×' || n, '、'), '一支都沒有') end
     from (select proname, count(*) n from pg_proc where pronamespace = 'public'::regnamespace
            and proname in ('_inv_history_parts', 'admin_inv_purchase_history_tx', 'admin_inv_backfill_tx', 'admin_inv_backfill_save_tx') group by proname) x) as "② 四支各一個版本",
  (select case when bool_and(has_function_privilege('authenticated', p.oid, 'execute')) and not bool_or(has_function_privilege('anon', p.oid, 'execute'))
               then '✅' else '🔴' end from pg_proc p where p.pronamespace = 'public'::regnamespace
      and p.proname in ('admin_inv_purchase_history_tx', 'admin_inv_backfill_tx', 'admin_inv_backfill_save_tx')) as "③ 三支後台叫得到、沒登入的叫不到",
  (select case when not has_function_privilege('authenticated', p.oid, 'execute') then '✅' else '🔴' end
     from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = '_inv_history_parts') as "④ 拆品名那一支前端叫不到",
  -- 用線上真的資料跑一次拆品名（12-11 查：486 筆、786,816 元、31 樣；之後有再手動記進貨的話會變多，所以只報數字）
  (select count(distinct k) || ' 筆、' || to_char(sum(amount) filter (where rn = 1), 'FM999,999,999') || ' 元、' || count(distinct name) || ' 樣'
     from (select h.*, row_number() over (partition by h.k order by h.name) rn
             from public._inv_history_parts('22222222-2222-2222-2222-222222222222', date '2015-01-01', date '2030-01-01') h where h.src = 'fin') x) as "⑤ 自由店還沒還原的歷史進貨",
  (select case when count(*) = 31 and count(*) filter (where confirmed) = 0 then '✅ 31 樣都有建議、都還沒確認'
               else '⚪ ' || count(*) || ' 樣、已確認 ' || count(*) filter (where confirmed) end
     from inv_backfill_items where store_id = '22222222-2222-2222-2222-222222222222') as "⑥ 自由店的建議",
  (select case when d ~ '''backfill_n''' and d ~ '''po_tolerance''' and d ~ '''can_master''' then '✅' else '🔴' end
     from (select pg_get_functiondef('public.admin_inv_overview_tx'::regproc) d) x) as "⑦ 庫存總覽多回沒還原的筆數（原本的鍵都還在）";
