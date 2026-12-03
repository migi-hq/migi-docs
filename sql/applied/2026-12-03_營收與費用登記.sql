/* ============================================================
   營收與費用登記（管理後台「營收與費用」頁的後端）
   2026-12-03 · 使用者：「我現在要補過去兩年的營收與成本」「一間店 有每天」「我要手動輸入」

   ── 這一份做什麼 ─────────────────────────────────────
   兩張表 ＋ 四支函式，讓總部在管理後台手動登記：
     · 每日營收   一天一格，分 檯費／餐飲／周邊／其他
     · 費用       一筆一列（日期、類別、金額、備註）
     · 開店投資   一筆一列（裝修、設備、押金、開辦費）

   ── 三個決定 ─────────────────────────────────────────
   ① 🔴 **過去的營收不補成訂單。** 訂單會連動會員累積消費、等級、發票、來店紀錄，
      補進去等於偽造交易。這裡只存「哪一天、哪一類、多少錢」，跟 orders 完全分開。
   ② **營收類別的代碼跟商品的營收類別同一組**（venue_fee／fnb／retail／other）——
      之後做每月損益時，上線前讀這裡、上線後讀訂單，才接得成同一條線。
   ③ **「沒填」與「0」是兩件事**：沒有那一列＝還沒補；有一列且金額 0＝那天確實沒有收入（公休）。
      所以清空一格是把那一列標成刪除，不是存成 0。

   ── 權限 ─────────────────────────────────────────────
   四支都是 DEFINER ＋ can('finance.write')（總部與老闆）；操作者一律從登入身分取，前端不送。
   兩張表開 RLS、0 條 policy —— 前端直接查表查不到，只能走這四支。
   ⚠ 2026-09-29 起新建的東西預設全關，所以下面明確 grant 給 authenticated（後台登入的人）。

   ── 還沒做（刻意）───────────────────────────────────
   · 每月損益、回本進度：等數字補進來再做（讀這兩張表 ＋ 上線後的訂單）
   · 切換日：上線後哪一天起營收改讀訂單，做損益那一批定；在那之前這一頁不會跟訂單重複計算，
     因為沒有任何報表同時讀兩邊
   · 月結鎖定

   可以重複執行（create … if not exists／create or replace／on conflict do nothing）。
   ============================================================ */

-- ── ① 類別主檔 ───────────────────────────────────────
create table if not exists public.fin_categories (
  code      text primary key,
  kind      text not null check (kind in ('revenue', 'expense', 'capex')),
  label     text not null,
  sort      int  not null,
  is_active boolean not null default true
);
comment on table  public.fin_categories is '營收與費用登記的類別主檔。kind：revenue 營收／expense 費用／capex 開店投資。全系統一份，沒有 org_id（同 product_taxonomy）。';
comment on column public.fin_categories.code is '代碼。營收那四個刻意跟 products.revenue_type 同一組值，之後損益才接得上訂單。存進流水之後不要改。';

insert into public.fin_categories (code, kind, label, sort) values
  ('venue_fee',     'revenue', '檯費',           10),
  ('fnb',           'revenue', '餐飲',           20),
  ('retail',        'revenue', '周邊',           30),
  ('other',         'revenue', '其他',           40),
  ('cogs',          'expense', '進貨成本',       110),
  ('payroll',       'expense', '人事',           120),
  ('rent',          'expense', '租金',           130),
  ('utilities',     'expense', '水電瓦斯網路',   140),
  ('marketing',     'expense', '行銷',           150),
  ('maintenance',   'expense', '設備維修與耗材', 160),
  ('fees',          'expense', '系統與手續費',   170),
  ('admin',         'expense', '管理雜支',       180),
  ('cap_fitout',    'capex',   '裝修',           210),
  ('cap_equipment', 'capex',   '設備',           220),
  ('cap_deposit',   'capex',   '押金',           230),
  ('cap_opening',   'capex',   '開辦費',         240)
on conflict (code) do nothing;

-- ── ② 登記流水 ───────────────────────────────────────
create table if not exists public.fin_entries (
  id            uuid primary key default gen_random_uuid(),
  org_id        uuid not null references public.orgs(id),
  store_id      uuid not null references public.stores(id),
  entry_date    date not null,
  kind          text not null check (kind in ('revenue', 'expense', 'capex')),
  category_code text not null references public.fin_categories(code),
  amount        bigint not null check (amount >= 0),
  note          text,
  created_by_staff_id uuid references public.staff(id),
  updated_by_staff_id uuid references public.staff(id),
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  deleted_at    timestamptz
);
comment on table  public.fin_entries is '管理後台手動登記的營收、費用、開店投資（管理用，不是正式帳）。跟 orders 完全分開：過去的營收不補成訂單。';
comment on column public.fin_entries.kind is '由類別主檔帶入，不是前端送的。revenue：一天一類最多一列（見唯一索引）；expense、capex：一筆一列。';
comment on column public.fin_entries.amount is '新台幣整數。營收可以是 0（那天確實沒有收入）；沒有那一列才是「還沒補」。';
comment on column public.fin_entries.deleted_at is '清空一格或刪除一筆時寫入。不真的刪，留著看誰改過。';

-- 每日營收：同一間店、同一天、同一類只有一列（清空過的不算）
create unique index if not exists uq_fin_revenue_day
  on public.fin_entries (store_id, entry_date, category_code)
  where kind = 'revenue' and deleted_at is null;
create index if not exists ix_fin_entries_store_date
  on public.fin_entries (store_id, entry_date)
  where deleted_at is null;

alter table public.fin_categories enable row level security;
alter table public.fin_entries    enable row level security;
revoke all on table public.fin_categories from public, anon, authenticated;
revoke all on table public.fin_entries    from public, anon, authenticated;

-- ── ③ 讀一個月 ───────────────────────────────────────
create or replace function public.admin_fin_month_tx(p_store uuid, p_month date)
returns jsonb
language plpgsql
stable security definer
set search_path to 'public'
as $function$
declare
  v_org  uuid := public.current_org_id();
  v_from date := date_trunc('month', p_month)::date;
  v_to   date := (date_trunc('month', p_month) + interval '1 month')::date;
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以登記營收與費用');
  end if;
  if p_month is null then
    return jsonb_build_object('ok', false, 'reason', 'bad_month', 'message', '沒有指定月份');
  end if;
  if not exists (select 1 from stores where id = p_store and org_id = v_org and deleted_at is null) then
    return jsonb_build_object('ok', false, 'reason', 'bad_store', 'message', '找不到這間門市');
  end if;

  return jsonb_build_object(
    'ok', true,
    'month', v_from,
    'today', (now() at time zone 'Asia/Taipei')::date,
    'categories', (
      select coalesce(jsonb_agg(jsonb_build_object('code', c.code, 'kind', c.kind, 'label', c.label) order by c.sort), '[]'::jsonb)
        from fin_categories c where c.is_active),
    'revenue', (
      select coalesce(jsonb_agg(jsonb_build_object('date', e.entry_date, 'code', e.category_code, 'amount', e.amount)), '[]'::jsonb)
        from fin_entries e
       where e.store_id = p_store and e.kind = 'revenue' and e.deleted_at is null
         and e.entry_date >= v_from and e.entry_date < v_to),
    'expenses', (
      select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'date', e.entry_date, 'code', e.category_code,
                                                   'amount', e.amount, 'note', e.note)
                                order by e.entry_date, e.created_at), '[]'::jsonb)
        from fin_entries e
       where e.store_id = p_store and e.kind = 'expense' and e.deleted_at is null
         and e.entry_date >= v_from and e.entry_date < v_to),
    -- 開店投資不分月份，整間店一次給
    'capex', (
      select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'date', e.entry_date, 'code', e.category_code,
                                                   'amount', e.amount, 'note', e.note)
                                order by e.entry_date, e.created_at), '[]'::jsonb)
        from fin_entries e
       where e.store_id = p_store and e.kind = 'capex' and e.deleted_at is null),
    -- 每個月補到哪了（畫面上的月份列用它標示）
    'months', (
      select coalesce(jsonb_agg(jsonb_build_object('month', s.m, 'revenue', s.rev, 'revenue_days', s.days, 'expense', s.exp)
                                order by s.m), '[]'::jsonb)
        from (select date_trunc('month', e.entry_date)::date as m,
                     coalesce(sum(e.amount) filter (where e.kind = 'revenue'), 0) as rev,
                     count(distinct e.entry_date) filter (where e.kind = 'revenue') as days,
                     coalesce(sum(e.amount) filter (where e.kind = 'expense'), 0) as exp
                from fin_entries e
               where e.store_id = p_store and e.deleted_at is null and e.kind in ('revenue', 'expense')
               group by 1) s)
  );
end $function$;

-- ── ④ 寫每日營收的一格（金額給 null ＝ 清空那一格）─────
create or replace function public.admin_fin_set_revenue_tx(p_store uuid, p_date date, p_code text, p_amount bigint)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_org   uuid := public.current_org_id();
  v_staff uuid := (select staff_id from public.current_staff());
  v_today date := (now() at time zone 'Asia/Taipei')::date;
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
  if not exists (select 1 from fin_categories where code = p_code and kind = 'revenue' and is_active) then
    return jsonb_build_object('ok', false, 'reason', 'bad_category', 'message', '沒有這個營收類別');
  end if;

  if p_amount is null then
    update fin_entries
       set deleted_at = now(), updated_by_staff_id = v_staff, updated_at = now()
     where store_id = p_store and entry_date = p_date and category_code = p_code
       and kind = 'revenue' and deleted_at is null;
    return jsonb_build_object('ok', true, 'cleared', true);
  end if;
  if p_amount < 0 then
    return jsonb_build_object('ok', false, 'reason', 'bad_amount', 'message', '金額不能是負的');
  end if;

  insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, created_by_staff_id, updated_by_staff_id)
  values (v_org, p_store, p_date, 'revenue', p_code, p_amount, v_staff, v_staff)
  on conflict (store_id, entry_date, category_code) where kind = 'revenue' and deleted_at is null
  do update set amount = excluded.amount, updated_by_staff_id = excluded.updated_by_staff_id, updated_at = now();

  return jsonb_build_object('ok', true, 'amount', p_amount);
end $function$;

-- ── ⑤ 新增或修改一筆費用／開店投資（p_id 給 null ＝ 新增）─
create or replace function public.admin_fin_save_entry_tx(
  p_id uuid, p_store uuid, p_date date, p_code text, p_amount bigint, p_note text)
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
  v_id    uuid;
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
  -- 類別決定它是費用還是開店投資；營收不走這一支（營收一天一格，走上面那支）
  select c.kind into v_kind from fin_categories c
   where c.code = p_code and c.kind in ('expense', 'capex') and c.is_active;
  if v_kind is null then
    return jsonb_build_object('ok', false, 'reason', 'bad_category', 'message', '請選一個費用或開店投資的類別');
  end if;
  if p_amount is null or p_amount <= 0 then
    return jsonb_build_object('ok', false, 'reason', 'bad_amount', 'message', '金額要大於 0');
  end if;

  if p_id is null then
    insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note, created_by_staff_id, updated_by_staff_id)
    values (v_org, p_store, p_date, v_kind, p_code, p_amount, v_note, v_staff, v_staff)
    returning id into v_id;
    return jsonb_build_object('ok', true, 'id', v_id, 'created', true);
  end if;

  update fin_entries
     set store_id = p_store, entry_date = p_date, kind = v_kind, category_code = p_code,
         amount = p_amount, note = v_note, updated_by_staff_id = v_staff, updated_at = now()
   where id = p_id and org_id = v_org and deleted_at is null and kind in ('expense', 'capex')
  returning id into v_id;
  if v_id is null then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這一筆，可能已經被刪除');
  end if;
  return jsonb_build_object('ok', true, 'id', v_id, 'created', false);
end $function$;

-- ── ⑥ 刪除一筆費用／開店投資 ─────────────────────────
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
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以登記營收與費用');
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

-- ── ⑦ 授權：只給登入的人（函式裡再用 can() 限總部）───
revoke execute on function public.admin_fin_month_tx(uuid, date)                              from public, anon;
revoke execute on function public.admin_fin_set_revenue_tx(uuid, date, text, bigint)          from public, anon;
revoke execute on function public.admin_fin_save_entry_tx(uuid, uuid, date, text, bigint, text) from public, anon;
revoke execute on function public.admin_fin_delete_entry_tx(uuid)                             from public, anon;
grant  execute on function public.admin_fin_month_tx(uuid, date)                              to authenticated;
grant  execute on function public.admin_fin_set_revenue_tx(uuid, date, text, bigint)          to authenticated;
grant  execute on function public.admin_fin_save_entry_tx(uuid, uuid, date, text, bigint, text) to authenticated;
grant  execute on function public.admin_fin_delete_entry_tx(uuid)                             to authenticated;

-- ── 驗證（單一 SELECT；只讀，不 raise）─────────────────
-- 期望：類別 16 ＝ 營收 4 ＋ 費用 8 ＋ 開店投資 4（就是上面 insert 的那 16 列）
select 格, 結果 from (
  select 1 as 序, '① 兩張表都在、RLS 開著、0 條 policy' as 格,
         case when (select count(*) from pg_class c where c.relnamespace = 'public'::regnamespace
                     and c.relname in ('fin_categories', 'fin_entries') and c.relrowsecurity) = 2
               and (select count(*) from pg_policies where schemaname = 'public'
                     and tablename in ('fin_categories', 'fin_entries')) = 0
              then '✅' else '🔴 表 ' || (select count(*) from pg_class c where c.relnamespace = 'public'::regnamespace
                     and c.relname in ('fin_categories', 'fin_entries') and c.relrowsecurity)::text
                   || '／policy ' || (select count(*) from pg_policies where schemaname = 'public'
                     and tablename in ('fin_categories', 'fin_entries'))::text end as 結果
  union all
  select 2, '② 類別 16 筆（營收 4／費用 8／開店投資 4）',
         (select case when count(*) = 16 and count(*) filter (where kind = 'revenue') = 4
                       and count(*) filter (where kind = 'expense') = 8 and count(*) filter (where kind = 'capex') = 4
                      then '✅ ' else '🔴 ' end
                 || count(*) filter (where kind = 'revenue') || '／' || count(*) filter (where kind = 'expense')
                 || '／' || count(*) filter (where kind = 'capex')
            from fin_categories)
  union all
  select 3, '③ 營收類別代碼跟商品的營收類別同一組',
         (select case when count(*) = 4 then '✅ 四個都對得上' else '🔴 只對上 ' || count(*)::text end
            from fin_categories c
           where c.kind = 'revenue' and c.code in ('venue_fee', 'fnb', 'retail', 'other'))
  union all
  select 4, '④ 四支函式各一個版本、都是 DEFINER',
         (select case when count(*) = 4 and bool_and(p.prosecdef) then '✅' else '🔴 ' || count(*)::text || ' 支' end
            from pg_proc p
           where p.pronamespace = 'public'::regnamespace
             and p.proname in ('admin_fin_month_tx', 'admin_fin_set_revenue_tx', 'admin_fin_save_entry_tx', 'admin_fin_delete_entry_tx'))
  union all
  select 5, '⑤ 登入的人叫得動（明確授權 authenticated）',
         (select case when count(*) = 4 then '✅ 4 支' else '🔴 只有 ' || count(*)::text || ' 支' end
            from pg_proc p
           where p.pronamespace = 'public'::regnamespace
             and p.proname in ('admin_fin_month_tx', 'admin_fin_set_revenue_tx', 'admin_fin_save_entry_tx', 'admin_fin_delete_entry_tx')
             and exists (select 1 from aclexplode(p.proacl) a
                          where a.grantee = 'authenticated'::regrole::oid and a.privilege_type = 'EXECUTE'))
  union all
  select 6, '⑥ 沒登入的人叫不動（anon 與 PUBLIC 都沒有）',
         (select case when count(*) = 0 then '✅ 0 支' else '🔴 ' || count(*)::text || ' 支還開著' end
            from pg_proc p
           where p.pronamespace = 'public'::regnamespace
             and p.proname in ('admin_fin_month_tx', 'admin_fin_set_revenue_tx', 'admin_fin_save_entry_tx', 'admin_fin_delete_entry_tx')
             and (p.proacl is null
                  or exists (select 1 from aclexplode(p.proacl) a
                              where a.grantee in (0, 'anon'::regrole::oid) and a.privilege_type = 'EXECUTE')))
  union all
  select 7, '⑦ 前端直接查表查不到（anon、authenticated 對兩張表都沒有讀取權）',
         case when not has_table_privilege('anon', 'public.fin_entries', 'SELECT')
               and not has_table_privilege('authenticated', 'public.fin_entries', 'SELECT')
               and not has_table_privilege('anon', 'public.fin_categories', 'SELECT')
               and not has_table_privilege('authenticated', 'public.fin_categories', 'SELECT')
              then '✅' else '🔴 還有人讀得到' end
  union all
  select 8, '⑧ 每日營收的唯一索引有效',
         coalesce((select case when x.indisvalid and x.indisunique then '✅' else '🔴 索引無效' end
                     from pg_index x join pg_class i on i.oid = x.indexrelid
                    where i.relname = 'uq_fin_revenue_day'), '🔴 找不到索引')
) t order by 序;
