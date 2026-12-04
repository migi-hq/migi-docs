/* ============================================================
   每月費用登記：固定費用自動帶入、還沒登記的提醒、記住上次的類別
   2026-12-04 · 使用者：「每月費用登記先上線」（卡片式，三個功能都做）
   接在 sql/applied/2026-12-03_營收與費用登記.sql 之後

   ── 三個功能（參考 QuickBooks 的定期交易與 auto-recall）──────────
   ① 固定費用自動帶入
      登記時勾「每月固定」，下個月自動長出同一筆（同類別、同金額、同一天，標「固定」）。
      · 一筆只會往下帶一次：記在新的那筆的 from_entry_id，唯一索引擋重複（刪掉的也算帶過）
        ⇒ 帶過來之後刪掉，不會再長回來；也就是「這個月沒有」直接刪掉那筆就好
      · 帶的時機是打開那個月的時候（admin_fin_month_tx 叫 _fin_carry）；
        中間沒打開過的月份會一路補到那個月（補過去兩年：第一個月登記房租勾固定，之後每個月都有）
      · 這個月還沒到那一天的不帶（不能登記未來的日期）；等那一天之後打開才出現
      · 原本是月底那天的，帶過去也是月底（1/31 → 2/28 → 3/31），不會一路縮成 28 號
      · 備註開頭是「N 月」的會換成新的月份（「11 月房租」→「12 月房租」）
      · 那個月已經有同類別、同備註的一筆就不帶（補帳時先手動打過的那種），不會重複
   ② 還沒登記的提醒
      上個月有（不是固定的）、這個月還沒有對應的那幾筆，畫面列在最上面，只要填金額。
      「對應」：這個月有一筆指著它（從提醒那一列登記的），或同類別、同備註（月份不算）的一筆。
      不需要的按「這個月沒有」，記在 fin_entry_skips，提醒就不再出現。
   ③ 記住上次的類別
      這間店登記過的備註各留最近一筆（類別、金額），畫面打字時帶出來。

   ── 變動 ─────────────────────────────────────────────
   fin_entries         加 is_fixed／from_entry_id／source
   fin_entry_skips     新表（RLS 開、0 條 policy）
   _fin_carry／_fin_pending／_fin_recall   內部用，前端叫不到
   admin_fin_month_tx  多回 pending、recall，費用每筆多回 fixed／from／source；
                       🔴 從 stable 改成 volatile（打開月份時會帶入固定費用，那是寫入）
   admin_fin_save_entry_tx  🔴 改簽名：多 p_fixed、p_from（都有預設值）⇒ 先 DROP 再建、補 grant
                       舊版畫面只送前六個也叫得動，不會在部署之前那段時間壞掉
   admin_fin_skip_tx   新：「這個月沒有」

   權限同 12-03 那份：DEFINER ＋ can('finance.write')，操作者從登入身分取。
   ============================================================ */

-- ── ① 欄位 ───────────────────────────────────────────
alter table public.fin_entries add column if not exists is_fixed boolean not null default false;
alter table public.fin_entries add column if not exists from_entry_id uuid references public.fin_entries(id);
alter table public.fin_entries add column if not exists source text not null default 'manual';

do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'fin_entries_source_check') then
    alter table public.fin_entries add constraint fin_entries_source_check check (source in ('manual', 'carried'));
  end if;
  if not exists (select 1 from pg_constraint where conname = 'fin_entries_fixed_expense_only') then
    alter table public.fin_entries add constraint fin_entries_fixed_expense_only check (not is_fixed or kind = 'expense');
  end if;
end $$;

comment on column public.fin_entries.is_fixed is '每月固定：下個月自動帶入同一筆（只有費用）。帶過去的那筆也是固定，所以會一直往下帶，直到某個月被取消勾選或刪掉。';
comment on column public.fin_entries.from_entry_id is '這一筆是從上個月哪一筆來的：固定費用帶入（source = carried），或從「還沒登記」那一列登記的（source = manual）。';
comment on column public.fin_entries.source is 'manual 人登記的／carried 固定費用自動帶入的。之後進銷存、薪資自動寫進來時再加值。';

-- 一筆固定費用只會往下帶一次（刪掉的也算，所以刪了不會再長回來）
create unique index if not exists uq_fin_carry on public.fin_entries (from_entry_id) where source = 'carried';
create index if not exists ix_fin_entries_from on public.fin_entries (from_entry_id) where from_entry_id is not null;

-- ── ② 「這個月沒有」 ────────────────────────────────
create table if not exists public.fin_entry_skips (
  entry_id   uuid primary key references public.fin_entries(id),
  store_id   uuid not null references public.stores(id),
  skipped_by_staff_id uuid references public.staff(id),
  created_at timestamptz not null default now()
);
comment on table public.fin_entry_skips is '每月費用登記的提醒按了「這個月沒有」：entry_id 是上個月那一筆，它的下一個月就不再提醒。';
alter table public.fin_entry_skips enable row level security;
revoke all on table public.fin_entry_skips from public, anon, authenticated;

-- ── ③ 內部：固定費用帶到 p_upto 那個月為止 ──────────────
create or replace function public._fin_carry(p_store uuid, p_upto date)
returns int
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_today date := (now() at time zone 'Asia/Taipei')::date;
  v_last  date := least(date_trunc('month', p_upto)::date, date_trunc('month', v_today)::date);
  v_m     date;
  v_eom   date;
  v_day   date;
  v_n     int := 0;
  r       record;
begin
  -- 從最早一筆固定費用的下一個月開始，一個月一個月往下帶（前一個月帶出來的，下一圈會再往下帶）
  select date_trunc('month', min(e.entry_date))::date into v_m
    from fin_entries e
   where e.store_id = p_store and e.kind = 'expense' and e.is_fixed and e.deleted_at is null;
  if v_m is null then return 0; end if;
  v_m := (v_m + interval '1 month')::date;

  while v_m <= v_last loop
    v_eom := (v_m + interval '1 month' - interval '1 day')::date;
    for r in
      select e.* from fin_entries e
       where e.store_id = p_store and e.kind = 'expense' and e.is_fixed and e.deleted_at is null
         and e.entry_date >= (v_m - interval '1 month')::date and e.entry_date < v_m
         and not exists (select 1 from fin_entries c where c.from_entry_id = e.id and c.source = 'carried')
         -- 那個月已經有同類別、同備註（月份不算）的一筆就不帶：補帳時可能先手動打過，帶了會重複，而且兩筆會一路往下長
         and not exists (select 1 from fin_entries t
                          where t.store_id = p_store and t.kind = 'expense' and t.deleted_at is null
                            and t.entry_date >= v_m and t.entry_date <= v_eom
                            and t.category_code = e.category_code
                            and regexp_replace(coalesce(t.note, ''), '^\d+ 月', '') = regexp_replace(coalesce(e.note, ''), '^\d+ 月', ''))
       order by e.entry_date, e.created_at
    loop
      -- 月底那天帶到月底；其他照同一天，超過那個月的天數就落在月底
      if r.entry_date = (date_trunc('month', r.entry_date) + interval '1 month' - interval '1 day')::date then
        v_day := v_eom;
      else
        v_day := least(v_m + (extract(day from r.entry_date)::int - 1), v_eom);
      end if;
      continue when v_day > v_today;   -- 還沒到那一天，之後打開再帶

      insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note,
                               is_fixed, from_entry_id, source)
      values (r.org_id, p_store, v_day, 'expense', r.category_code, r.amount,
              regexp_replace(r.note, '^\d+ 月', extract(month from v_m)::int || ' 月'),
              true, r.id, 'carried')
      on conflict (from_entry_id) where source = 'carried' do nothing;
      if found then v_n := v_n + 1; end if;
    end loop;
    v_m := (v_m + interval '1 month')::date;
  end loop;
  return v_n;
end $function$;

-- ── ④ 內部：這個月還沒登記的（上個月有、這個月沒有對應的）──
create or replace function public._fin_pending(p_store uuid, p_month date)
returns jsonb
language sql
stable security definer
set search_path to 'public'
as $function$
  with b as (
    select date_trunc('month', p_month)::date as m0,
           (date_trunc('month', p_month) - interval '1 month')::date as p0,
           extract(month from p_month)::int as mn
  ),
  pm as (   -- 上個月、不是固定的、還在的
    select e.* from fin_entries e, b
     where e.store_id = p_store and e.kind = 'expense' and e.deleted_at is null and not e.is_fixed
       and e.entry_date >= b.p0 and e.entry_date < b.m0
  ),
  cur as (  -- 這個月還在的
    select e.* from fin_entries e, b
     where e.store_id = p_store and e.kind = 'expense' and e.deleted_at is null
       and e.entry_date >= b.m0 and e.entry_date < (b.m0 + interval '1 month')::date
  ),
  cand as ( -- 沒有被指著、也沒按「這個月沒有」的
    select pm.*, regexp_replace(coalesce(pm.note, ''), '^\d+ 月', '') as nn,
           row_number() over (partition by pm.category_code, regexp_replace(coalesce(pm.note, ''), '^\d+ 月', '')
                              order by pm.entry_date, pm.created_at) as rk
      from pm
     where not exists (select 1 from cur where cur.from_entry_id = pm.id)
       and not exists (select 1 from fin_entry_skips s where s.entry_id = pm.id)
  ),
  free as ( -- 這個月自己登記、沒指著上個月任何一筆的：同類別同備註的一筆抵一筆
    select cur.category_code, regexp_replace(coalesce(cur.note, ''), '^\d+ 月', '') as nn, count(*) as n
      from cur
     where cur.from_entry_id is null or cur.from_entry_id not in (select id from pm)
     group by 1, 2
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', c.id, 'date', c.entry_date, 'code', c.category_code, 'amount', c.amount,
           'note', regexp_replace(coalesce(c.note, ''), '^\d+ 月', b.mn || ' 月'))
         order by c.entry_date, c.created_at), '[]'::jsonb)
    from cand c
    cross join b
    left join free f on f.category_code = c.category_code and f.nn = c.nn
   where c.rk > coalesce(f.n, 0)
$function$;

-- ── ⑤ 內部：登記過的備註，各留最近一筆（打字時帶出類別）──
create or replace function public._fin_recall(p_store uuid, p_month date)
returns jsonb
language sql
stable security definer
set search_path to 'public'
as $function$
  select coalesce(jsonb_agg(jsonb_build_object('note', x.note, 'code', x.category_code, 'amount', x.amount)
                            order by x.entry_date desc), '[]'::jsonb)
    from (
      select distinct on (regexp_replace(e.note, '^\d+ 月', ''))
             regexp_replace(e.note, '^\d+ 月', extract(month from p_month)::int || ' 月') as note,
             e.category_code, e.amount, e.entry_date
        from fin_entries e
       where e.store_id = p_store and e.kind = 'expense' and e.deleted_at is null
         and btrim(coalesce(e.note, '')) <> ''
       order by regexp_replace(e.note, '^\d+ 月', ''), e.entry_date desc, e.created_at desc
    ) x
$function$;

revoke execute on function public._fin_carry(uuid, date)   from public, anon, authenticated;
revoke execute on function public._fin_pending(uuid, date) from public, anon, authenticated;
revoke execute on function public._fin_recall(uuid, date)  from public, anon, authenticated;

-- ── ⑥ 讀一個月（多回 pending、recall；打開時先帶入固定費用）──
create or replace function public.admin_fin_month_tx(p_store uuid, p_month date)
returns jsonb
language plpgsql
volatile security definer
set search_path to 'public'
as $function$
declare
  v_org  uuid := public.current_org_id();
  v_from date := date_trunc('month', p_month)::date;
  v_to   date := (date_trunc('month', p_month) + interval '1 month')::date;
  v_carried int := 0;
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

  v_carried := public._fin_carry(p_store, v_from);

  return jsonb_build_object(
    'ok', true,
    'month', v_from,
    'today', (now() at time zone 'Asia/Taipei')::date,
    'carried', v_carried,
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
                                                   'amount', e.amount, 'note', e.note,
                                                   'fixed', e.is_fixed, 'from', e.from_entry_id, 'source', e.source)
                                order by e.entry_date, e.created_at), '[]'::jsonb)
        from fin_entries e
       where e.store_id = p_store and e.kind = 'expense' and e.deleted_at is null
         and e.entry_date >= v_from and e.entry_date < v_to),
    'pending', public._fin_pending(p_store, v_from),
    'recall', public._fin_recall(p_store, v_from),
    'capex', (
      select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'date', e.entry_date, 'code', e.category_code,
                                                   'amount', e.amount, 'note', e.note)
                                order by e.entry_date, e.created_at), '[]'::jsonb)
        from fin_entries e
       where e.store_id = p_store and e.kind = 'capex' and e.deleted_at is null),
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

-- ── ⑦ 新增或修改一筆（多 p_fixed、p_from）──────────────
drop function if exists public.admin_fin_save_entry_tx(uuid, uuid, date, text, bigint, text);

create or replace function public.admin_fin_save_entry_tx(
  p_id uuid, p_store uuid, p_date date, p_code text, p_amount bigint, p_note text,
  p_fixed boolean default false, p_from uuid default null)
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
  -- 類別決定它是費用還是開店投資；營收不走這一支（營收一天一格，走 admin_fin_set_revenue_tx）
  select c.kind into v_kind from fin_categories c
   where c.code = p_code and c.kind in ('expense', 'capex') and c.is_active;
  if v_kind is null then
    return jsonb_build_object('ok', false, 'reason', 'bad_category', 'message', '請選一個費用或開店投資的類別');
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

  -- 修改：來源（從哪一筆來、是不是自動帶入的）不跟著改
  update fin_entries
     set store_id = p_store, entry_date = p_date, kind = v_kind, category_code = p_code,
         amount = p_amount, note = v_note, is_fixed = v_fixed,
         updated_by_staff_id = v_staff, updated_at = now()
   where id = p_id and org_id = v_org and deleted_at is null and kind in ('expense', 'capex')
  returning id into v_id;
  if v_id is null then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這一筆，可能已經被刪除');
  end if;
  return jsonb_build_object('ok', true, 'id', v_id, 'created', false);
end $function$;

-- ── ⑧ 「這個月沒有」 ────────────────────────────────
create or replace function public.admin_fin_skip_tx(p_entry uuid)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_org   uuid := public.current_org_id();
  v_staff uuid := (select staff_id from public.current_staff());
  v_store uuid;
begin
  if not public.can('finance.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以登記營收與費用');
  end if;
  select e.store_id into v_store from fin_entries e
   where e.id = p_entry and e.org_id = v_org and e.kind = 'expense' and e.deleted_at is null;
  if v_store is null then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到上個月的那一筆，請重新整理');
  end if;
  insert into fin_entry_skips (entry_id, store_id, skipped_by_staff_id)
  values (p_entry, v_store, v_staff)
  on conflict (entry_id) do nothing;
  return jsonb_build_object('ok', true);
end $function$;

-- ── ⑨ 授權 ───────────────────────────────────────────
revoke execute on function public.admin_fin_save_entry_tx(uuid, uuid, date, text, bigint, text, boolean, uuid) from public, anon;
revoke execute on function public.admin_fin_skip_tx(uuid) from public, anon;
grant  execute on function public.admin_fin_save_entry_tx(uuid, uuid, date, text, bigint, text, boolean, uuid) to authenticated;
grant  execute on function public.admin_fin_skip_tx(uuid) to authenticated;

-- ── 驗證（單一 SELECT；只讀，不 raise）─────────────────
-- 行為（帶入、提醒、記住上次）另一份：sql/checks/2026-12-04_驗每月費用登記.sql
select 格, 結果 from (
  select 1 as 序, '① fin_entries 多了三欄與兩條檢查' as 格,
         case when (select count(*) from information_schema.columns
                     where table_schema = 'public' and table_name = 'fin_entries'
                       and column_name in ('is_fixed', 'from_entry_id', 'source')) = 3
               and (select count(*) from pg_constraint
                     where conname in ('fin_entries_source_check', 'fin_entries_fixed_expense_only')) = 2
              then '✅' else '🔴 欄位 ' || (select count(*) from information_schema.columns
                     where table_schema = 'public' and table_name = 'fin_entries'
                       and column_name in ('is_fixed', 'from_entry_id', 'source'))::text
                   || '／檢查 ' || (select count(*) from pg_constraint
                     where conname in ('fin_entries_source_check', 'fin_entries_fixed_expense_only'))::text end as 結果
  union all
  select 2, '② 「一筆只帶一次」的唯一索引有效',
         coalesce((select case when x.indisvalid and x.indisunique then '✅' else '🔴 索引無效' end
                     from pg_index x join pg_class i on i.oid = x.indexrelid
                    where i.relname = 'uq_fin_carry'), '🔴 找不到索引')
  union all
  select 3, '③ fin_entry_skips：RLS 開、0 條 policy、前端讀不到',
         case when (select relrowsecurity from pg_class where oid = 'public.fin_entry_skips'::regclass)
               and (select count(*) from pg_policies where schemaname = 'public' and tablename = 'fin_entry_skips') = 0
               and not has_table_privilege('authenticated', 'public.fin_entry_skips', 'SELECT')
               and not has_table_privilege('anon', 'public.fin_entry_skips', 'SELECT')
              then '✅' else '🔴' end
  union all
  -- 期望 7 支 ＝ 12-03 的 4 支 ＋ 這份新增 admin_fin_skip_tx、_fin_carry、_fin_pending、_fin_recall 4 支 − 0；
  --   save 是 DROP 再建，仍是 1 支（不是 2 支 ⇒ 沒有留下舊簽名的多載）
  select 4, '④ 每支函式各一個版本（共 8 支），都是 DEFINER',
         (select case when count(*) = 8 and count(distinct p.proname) = 8 and bool_and(p.prosecdef)
                      then '✅ 8 支' else '🔴 ' || count(*)::text || ' 個版本／' || count(distinct p.proname)::text || ' 個名字' end
            from pg_proc p
           where p.pronamespace = 'public'::regnamespace
             and p.proname in ('admin_fin_month_tx', 'admin_fin_set_revenue_tx', 'admin_fin_save_entry_tx', 'admin_fin_delete_entry_tx',
                               'admin_fin_skip_tx', '_fin_carry', '_fin_pending', '_fin_recall'))
  union all
  select 5, '⑤ 讀一個月改成 volatile（會帶入固定費用）、儲存那支是 8 個參數',
         case when (select provolatile from pg_proc where oid = 'public.admin_fin_month_tx(uuid, date)'::regprocedure) = 'v'
               and (select pronargs from pg_proc where pronamespace = 'public'::regnamespace and proname = 'admin_fin_save_entry_tx') = 8
              then '✅' else '🔴' end
  union all
  select 6, '⑥ 登入的人叫得動前端那 5 支（明確授權 authenticated）',
         (select case when count(*) = 5 then '✅ 5 支' else '🔴 只有 ' || count(*)::text || ' 支' end
            from pg_proc p
           where p.pronamespace = 'public'::regnamespace
             and p.proname in ('admin_fin_month_tx', 'admin_fin_set_revenue_tx', 'admin_fin_save_entry_tx', 'admin_fin_delete_entry_tx', 'admin_fin_skip_tx')
             and exists (select 1 from aclexplode(p.proacl) a
                          where a.grantee = 'authenticated'::regrole::oid and a.privilege_type = 'EXECUTE'))
  union all
  select 7, '⑦ 沒登入的人叫不動任何一支（anon 與 PUBLIC 都沒有）',
         (select case when count(*) = 0 then '✅ 0 支' else '🔴 ' || count(*)::text || ' 支還開著' end
            from pg_proc p
           where p.pronamespace = 'public'::regnamespace
             and p.proname in ('admin_fin_month_tx', 'admin_fin_set_revenue_tx', 'admin_fin_save_entry_tx', 'admin_fin_delete_entry_tx',
                               'admin_fin_skip_tx', '_fin_carry', '_fin_pending', '_fin_recall')
             and (p.proacl is null
                  or exists (select 1 from aclexplode(p.proacl) a
                              where a.grantee in (0, 'anon'::regrole::oid) and a.privilege_type = 'EXECUTE')))
  union all
  select 8, '⑧ 三支內部函式登入的人也叫不到',
         (select case when count(*) = 0 then '✅' else '🔴 ' || count(*)::text || ' 支開給了 authenticated' end
            from pg_proc p
           where p.pronamespace = 'public'::regnamespace
             and p.proname in ('_fin_carry', '_fin_pending', '_fin_recall')
             and exists (select 1 from aclexplode(p.proacl) a
                          where a.grantee = 'authenticated'::regrole::oid and a.privilege_type = 'EXECUTE'))
) t order by 序;
