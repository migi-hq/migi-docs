-- ============================================================
-- 2026-12-25 稅務行事曆：哪天之前要繳什麼、要報什麼（使用者：「照妳建議」「自由店不填，但這個機制要預留」）
--
-- 做什麼
--   ① 每間店一份報稅設定 tax_settings（沒有設定＝全部不用）：
--        營業稅    不用 ｜ bill 國稅局每三個月寄繳款書（不開發票的行號） ｜ self 自己兩個月報一次（開發票）
--        員工薪資  要不要申報扣繳憑單
--        所得稅    要不要排公司的 5 月結算申報、9 月暫繳
--      自由店照使用者說的：三個都不用，所以不建設定
--   ② 房東是個人的租約（合約勾「要代扣」）自動排，不用設定：
--        代扣所得稅 次月 10 日｜補充保費 次月底｜扣繳憑單、補充保費明細 隔年 1 月底
--   ③ 項目是算出來的、不存（_tax_items 是唯一一份規則）；存的只有「哪天繳了多少」與附檔
--   ④ 遇到星期六、日或國定假日順延（_workday，讀 tw_holidays；春節的彈性放假算不準時只會比真的期限早，不會晚）
--   ⑤ 首頁「要處理的事」：過期或 7 天內的；現金預估：標記已繳的代扣不再列
--
-- 依據：所得稅法第 92 條（每月 10 日前繳上個月扣的稅、1 月底前報憑單）、第 67／71 條；營業稅法第 35 條（兩個月一期、次期 15 日內）；
--       健保署補充保費文件（次月底前）；小規模營業稅每三個月一期的 2、5 月 10 日前查得到財政部工作項目表，8、11 月照同一個規律
-- 從 2027/01/01 起的期限才排（使用者：之前的代扣都繳了）
-- ============================================================

create table if not exists public.tax_settings (
  store_id    uuid primary key references public.stores(id),
  org_id      uuid not null references public.orgs(id),
  vat         text not null default 'none' check (vat in ('none', 'bill', 'self')),
  vat_from    date,          -- 從哪天起的期限才排（打開那天），才不會一打開就冒出一堆過期的
  wages_from  date,          -- 空的＝不用申報
  income_from date,          -- 空的＝不用申報
  updated_by_staff_id uuid references public.staff(id),
  updated_at  timestamptz not null default now()
);
create table if not exists public.tax_records (
  id          uuid primary key default gen_random_uuid(),
  org_id      uuid not null references public.orgs(id),
  store_id    uuid not null references public.stores(id),
  key         text not null check (char_length(key) <= 80),
  done_on     date not null,
  amount      bigint check (amount >= 0),
  created_by_staff_id uuid references public.staff(id),
  created_at  timestamptz not null default now(),
  unique (store_id, key)
);
create table if not exists public.tax_files (
  id          uuid primary key default gen_random_uuid(),
  org_id      uuid not null references public.orgs(id),
  store_id    uuid not null references public.stores(id),
  key         text not null check (char_length(key) <= 80),
  path        text not null,
  name        text not null,
  created_by_staff_id uuid references public.staff(id),
  created_at  timestamptz not null default now(),
  deleted_at  timestamptz
);
create index if not exists ix_tax_files_store_key on public.tax_files (store_id, key) where deleted_at is null;
alter table public.tax_settings enable row level security;
alter table public.tax_records  enable row level security;
alter table public.tax_files    enable row level security;
revoke all on public.tax_settings, public.tax_records, public.tax_files from public, anon, authenticated;
comment on table public.tax_settings is '每間店的報稅設定；沒有這一列＝全部不用。房東代扣看合約，不看這裡';
comment on table public.tax_records  is '稅務行事曆標記已繳、已辦好的紀錄；項目本身由 _tax_items 算，不存';

-- ── 順延到下一個上班日 ──
create or replace function public._workday(p_day date) returns date
language plpgsql stable security definer set search_path to 'public' as $function$
declare v date := p_day; i int := 0;
begin
  while i < 15 and (extract(isodow from v) in (6, 7)
        or exists (select 1 from tw_holidays h where h.day = v)
        -- 補假：國定假日在星期日 ⇒ 星期一補；在星期六 ⇒ 前一天星期五補
        or (extract(isodow from v) = 1 and exists (select 1 from tw_holidays h where h.day = v - 1))
        or (extract(isodow from v) = 5 and exists (select 1 from tw_holidays h where h.day = v + 1))) loop
    v := v + 1; i := i + 1;
  end loop;
  return v;
end $function$;

-- ── 這間店要排的項目（唯一一份規則） ──
create or replace function public._tax_items(p_store uuid, p_upto date)
returns table (key text, kind text, raw date, due date, pay_to text, title text, is_file boolean, amount bigint, detail jsonb)
language sql stable security definer set search_path to 'public' as $function$
  with st as (
    select s.id, s.org_id, coalesce(t.vat, 'none') as vat, t.vat_from, t.wages_from, t.income_from
      from stores s left join tax_settings t on t.store_id = s.id where s.id = p_store and s.deleted_at is null),
  -- 房東代扣：已經記帳的照那一筆，還沒到的照合約；「這個月沒付」的不排
  rent as (
    select c.id as cid, c.name as cname, coalesce(sp.name, c.party) as who, gs::date as m, coalesce(e.amount, c.amount) as amt
      from st
      join contracts c on c.org_id = st.org_id and coalesce(c.store_id, public._hq_store(c.org_id)) = st.id
      left join inv_suppliers sp on sp.id = c.supplier_id
      cross join generate_series(timestamp '2026-01-01', date_trunc('month', p_upto::timestamp), interval '1 month') gs
      left join lateral (select x.amount, x.deleted_at from fin_entries x
                          where x.contract_id = c.id and x.contract_month = gs::date
                          order by x.deleted_at desc nulls first limit 1) e on true
     where c.withhold and c.deleted_at is null and c.per = 'month' and c.amount > 0
       and ((e.amount is not null and e.deleted_at is null)
            or (e.amount is null and c.auto and c.is_active and c.pay_day is not null
                and gs::date >= date_trunc('month', c.auto_from)::date
                and (c.start_on is null or public._month_day(gs::date, c.pay_day) >= c.start_on)
                and (c.end_on is null or public._month_day(gs::date, c.pay_day) <= c.end_on)))),
  rs as (select r.*, s.tax, s.nhi, extract(year from r.m)::int as y from rent r cross join lateral public._rent_split(r.amt) s),
  yr as (select rs.y, sum(rs.amt)::bigint as amt, sum(rs.tax)::bigint as tax, sum(rs.nhi)::bigint as nhi, count(*)::int as n,
                (array_agg(rs.cid))[1] as cid, (array_agg(rs.cname))[1] as cname from rs group by rs.y),
  ys as (select y from generate_series(2026, extract(year from p_upto)::int) y),
  x as (
    select 'tax:' || rs.cid || ':' || to_char(rs.m, 'YYYY-MM') as k, 'tax' as kd,
           public._month_day((rs.m + interval '1 month')::date, 10) as rw, '國稅局' as pt,
           extract(month from rs.m)::int || ' 月代扣房東所得稅' as tt, false as f, rs.tax as a,
           jsonb_build_object('rent', rs.amt, 'who', rs.who, 'contract', rs.cid, 'contract_name', rs.cname) as dt, null::date as fr
      from rs where rs.tax > 0
    union all
    select 'nhi:' || rs.cid || ':' || to_char(rs.m, 'YYYY-MM'), 'nhi', public._month_day((rs.m + interval '1 month')::date, 31), '健保署',
           extract(month from rs.m)::int || ' 月房東補充保費', false, rs.nhi,
           jsonb_build_object('rent', rs.amt, 'who', rs.who, 'contract', rs.cid, 'contract_name', rs.cname), null
      from rs where rs.nhi > 0
    union all
    -- 扣繳憑單：代扣過房東的稅、或這間店設定要報員工薪資
    select 'form:' || ys.y, 'form', make_date(ys.y + 1, 1, 31), '國稅局', ys.y || ' 年扣繳憑單申報', true, null,
           jsonb_build_object('rent', yr.amt, 'tax', yr.tax, 'n', yr.n, 'contract', yr.cid, 'contract_name', yr.cname,
             'wages', case when st.wages_from is not null then (select coalesce(sum(e.amount), 0) from fin_entries e
                        where e.store_id = st.id and e.kind = 'expense' and e.deleted_at is null
                          and e.category_code in ('pay_salary', 'pay_hourly', 'pay_bonus')
                          and e.entry_date >= make_date(ys.y, 1, 1) and e.entry_date < make_date(ys.y + 1, 1, 1)) end),
           case when coalesce(yr.tax, 0) > 0 then null else st.wages_from end
      from st cross join ys left join yr on yr.y = ys.y
     where coalesce(yr.tax, 0) > 0 or st.wages_from is not null
    union all
    select 'nform:' || yr.y, 'nform', make_date(yr.y + 1, 1, 31), '健保署', yr.y || ' 年補充保費明細申報', true, null,
           jsonb_build_object('rent', yr.amt, 'nhi', yr.nhi, 'n', yr.n, 'contract', yr.cid, 'contract_name', yr.cname), null
      from yr where yr.nhi > 0
    union all
    -- 不開發票：國稅局每三個月寄繳款書（1–3 月 ⇒ 5/10、4–6 ⇒ 8/10、7–9 ⇒ 11/10、10–12 ⇒ 隔年 2/10）
    select 'vatq:' || to_char(q, 'YYYY-MM'), 'vat_bill', (q + interval '4 months')::date + 9, '國稅局',
           to_char(q, 'YYYY') || ' 年 ' || extract(month from q)::int || '–' || (extract(month from q)::int + 2) || ' 月營業稅', false, null, '{}'::jsonb, st.vat_from
      from st cross join generate_series(timestamp '2026-10-01', date_trunc('month', p_upto::timestamp), interval '3 months') q where st.vat = 'bill'
    union all
    -- 開發票：兩個月一期，下一個單月 15 日前
    select 'vat:' || to_char(q, 'YYYY-MM'), 'vat_self', (q + interval '2 months')::date + 14, '國稅局',
           to_char(q, 'YYYY') || ' 年 ' || extract(month from q)::int || '–' || (extract(month from q)::int + 1) || ' 月營業稅', false, null, '{}'::jsonb, st.vat_from
      from st cross join generate_series(timestamp '2026-11-01', date_trunc('month', p_upto::timestamp), interval '2 months') q where st.vat = 'self'
    union all
    select 'cit:' || ys.y, 'cit', make_date(ys.y + 1, 5, 31), '國稅局', ys.y || ' 年所得稅結算申報', false, null, '{}'::jsonb, st.income_from
      from st cross join ys where st.income_from is not null
    union all
    select 'citp:' || ys.y, 'citp', make_date(ys.y, 9, 30), '國稅局', ys.y || ' 年所得稅暫繳', false, null, '{}'::jsonb, st.income_from
      from st cross join ys where st.income_from is not null)
  select x.k, x.kd, x.rw, public._workday(x.rw), x.pt, x.tt, x.f, x.a, x.dt
    from x where x.rw >= greatest(date '2027-01-01', coalesce(x.fr, date '2027-01-01')) and x.rw <= p_upto
$function$;

-- ── 這一頁要的全部 ──
create or replace function public.admin_tax_tx(p_store uuid) returns jsonb
language plpgsql stable security definer set search_path to 'public' as $function$
declare
  v_org   uuid := public.current_org_id();
  v_today date := (now() at time zone 'Asia/Taipei')::date;
  t tax_settings%rowtype;
begin
  if not coalesce(public.can('finance.read'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長可以看稅務行事曆');
  end if;
  if not exists (select 1 from stores where id = p_store and org_id = v_org and deleted_at is null) then
    return jsonb_build_object('ok', false, 'reason', 'bad_store', 'message', '找不到這間門市');
  end if;
  select * into t from tax_settings where store_id = p_store;
  return jsonb_build_object('ok', true, 'org', v_org, 'today', v_today,
    'settings', jsonb_build_object('vat', coalesce(t.vat, 'none'), 'wages', t.wages_from is not null, 'income', t.income_from is not null),
    'items', (select coalesce(jsonb_agg(jsonb_build_object(
                'key', i.key, 'kind', i.kind, 'raw', i.raw, 'due', i.due, 'to', i.pay_to, 'title', i.title, 'file', i.is_file, 'amount', i.amount, 'detail', i.detail,
                'done', r.done_on, 'paid', r.amount, 'by', s.name,
                'files', (select coalesce(jsonb_agg(jsonb_build_object('id', f.id, 'path', f.path, 'name', f.name) order by f.created_at), '[]'::jsonb)
                            from tax_files f where f.store_id = p_store and f.key = i.key and f.deleted_at is null))
                order by i.due, i.kind, i.key), '[]'::jsonb)
                from public._tax_items(p_store, v_today + 150) i
                left join tax_records r on r.store_id = p_store and r.key = i.key
                left join staff s on s.id = r.created_by_staff_id));
end $function$;

-- ── 標記已繳／已辦好；p_on 空的＝改回還沒 ──
create or replace function public.admin_tax_done_tx(p_store uuid, p_key text, p_on date, p_amount bigint default null) returns jsonb
language plpgsql security definer set search_path to 'public' as $function$
declare
  v_org uuid := public.current_org_id();
  v_today date := (now() at time zone 'Asia/Taipei')::date;
  v_file boolean;
begin
  if not coalesce(public.can('finance.write'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長可以標記');
  end if;
  if not exists (select 1 from stores where id = p_store and org_id = v_org and deleted_at is null) then
    return jsonb_build_object('ok', false, 'reason', 'bad_store', 'message', '找不到這間門市');
  end if;
  if p_on is null then
    delete from tax_records where store_id = p_store and org_id = v_org and key = p_key;
    return jsonb_build_object('ok', true);
  end if;
  select i.is_file into v_file from public._tax_items(p_store, v_today + 150) i where i.key = p_key;
  if v_file is null then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這一項，請重新整理');
  end if;
  if p_on > v_today or p_on < date '2026-01-01' then
    return jsonb_build_object('ok', false, 'reason', 'bad_date', 'message', '日期不對：不能填未來的日期');
  end if;
  if not v_file and (p_amount is null or p_amount < 0) then
    return jsonb_build_object('ok', false, 'reason', 'bad_amount', 'message', '請填實際繳的金額');
  end if;
  insert into tax_records (org_id, store_id, key, done_on, amount, created_by_staff_id)
  values (v_org, p_store, p_key, p_on, case when v_file then null else p_amount end, (select staff_id from public.current_staff()))
  on conflict (store_id, key) do update
    set done_on = excluded.done_on, amount = excluded.amount, created_by_staff_id = excluded.created_by_staff_id, created_at = now();
  return jsonb_build_object('ok', true);
end $function$;

-- ── 報稅設定 ──
create or replace function public.admin_tax_settings_tx(p_store uuid, p_vat text, p_wages boolean, p_income boolean) returns jsonb
language plpgsql security definer set search_path to 'public' as $function$
declare
  v_org uuid := public.current_org_id();
  v_today date := (now() at time zone 'Asia/Taipei')::date;
  t tax_settings%rowtype;
begin
  if not coalesce(public.can('finance.write'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長可以改報稅設定');
  end if;
  if not exists (select 1 from stores where id = p_store and org_id = v_org and deleted_at is null) then
    return jsonb_build_object('ok', false, 'reason', 'bad_store', 'message', '找不到這間門市');
  end if;
  if p_vat is null or p_vat not in ('none', 'bill', 'self') then
    return jsonb_build_object('ok', false, 'reason', 'bad_vat', 'message', '請選營業稅怎麼報');
  end if;
  select * into t from tax_settings where store_id = p_store;
  insert into tax_settings (store_id, org_id, vat, vat_from, wages_from, income_from, updated_by_staff_id)
  values (p_store, v_org, p_vat,
          case when p_vat = 'none' then null when p_vat = coalesce(t.vat, 'none') then t.vat_from else v_today end,
          case when p_wages then coalesce(t.wages_from, v_today) end,
          case when p_income then coalesce(t.income_from, v_today) end,
          (select staff_id from public.current_staff()))
  on conflict (store_id) do update
    set vat = excluded.vat, vat_from = excluded.vat_from, wages_from = excluded.wages_from, income_from = excluded.income_from,
        updated_by_staff_id = excluded.updated_by_staff_id, updated_at = now();
  return jsonb_build_object('ok', true);
end $function$;

-- ── 附檔：<機構>/tax/<門市>/<檔名> ──
create or replace function public.admin_tax_file_add_tx(p_store uuid, p_key text, p_path text, p_name text) returns jsonb
language plpgsql security definer set search_path to 'public' as $function$
declare v_org uuid := public.current_org_id(); v_id uuid;
begin
  if not coalesce(public.can('finance.write'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長可以附檔案');
  end if;
  if not exists (select 1 from stores where id = p_store and org_id = v_org and deleted_at is null)
     or not exists (select 1 from public._tax_items(p_store, (now() at time zone 'Asia/Taipei')::date + 150) i where i.key = p_key) then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這一項，請重新整理');
  end if;
  if p_path is null or p_path not like v_org::text || '/tax/' || p_store::text || '/%' then
    return jsonb_build_object('ok', false, 'reason', 'bad_path', 'message', '檔案位置不對，請重新上傳');
  end if;
  insert into tax_files (org_id, store_id, key, path, name, created_by_staff_id)
  values (v_org, p_store, p_key, p_path, left(coalesce(nullif(btrim(p_name), ''), '繳款書'), 200), (select staff_id from public.current_staff()))
  returning id into v_id;
  return jsonb_build_object('ok', true, 'id', v_id);
end $function$;
create or replace function public.admin_tax_file_delete_tx(p_file uuid) returns jsonb
language plpgsql security definer set search_path to 'public' as $function$
declare v_path text;
begin
  if not coalesce(public.can('finance.write'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長可以刪除檔案');
  end if;
  update tax_files set deleted_at = now() where id = p_file and org_id = public.current_org_id() and deleted_at is null returning path into v_path;
  if v_path is null then return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這個檔案，可能已經刪掉了'); end if;
  return jsonb_build_object('ok', true, 'path', v_path);
end $function$;

revoke execute on function public._workday(date), public._tax_items(uuid, date) from public, anon, authenticated;
revoke execute on function public.admin_tax_tx(uuid), public.admin_tax_done_tx(uuid, text, date, bigint), public.admin_tax_settings_tx(uuid, text, boolean, boolean),
  public.admin_tax_file_add_tx(uuid, text, text, text), public.admin_tax_file_delete_tx(uuid) from public, anon;
grant execute on function public.admin_tax_tx(uuid), public.admin_tax_done_tx(uuid, text, date, bigint), public.admin_tax_settings_tx(uuid, text, boolean, boolean),
  public.admin_tax_file_add_tx(uuid, text, text, text), public.admin_tax_file_delete_tx(uuid) to authenticated;

-- ── 三支既有函式各加一小段：照線上現在那一版改，找不到要接的地方就整份不做 ──
do $do$
declare d text; n text;
begin
  -- 附檔權限
  d := pg_get_functiondef('public._asset_file_ok(text, boolean)'::regprocedure);
  if d !~ '''tax''' then
    n := replace(d, '       -- 🆕 12-23 人事文件', $x$       -- 🆕 12-25 稅務繳款書：<機構>/tax/<門市>/<檔名>，有財務權限才能傳、能看
       or ( split_part(p_name, '/', 2) = 'tax' and split_part(p_name, '/', 4) <> ''
            and exists (select 1 from public.stores s
                         where s.id::text = split_part(p_name, '/', 3) and s.org_id = public.current_org_id())
            and public.can(case when p_write then 'finance.write' else 'finance.read' end))
       -- 🆕 12-23 人事文件$x$);
    if n = d then raise exception '_asset_file_ok 找不到要接的地方，整份不做'; end if;
    execute n;
  end if;

  -- 首頁：過期或 7 天內的（總部選「全部」時連總部的一起算）
  d := pg_get_functiondef('public.admin_home_tx(uuid, text)'::regprocedure);
  if d !~ '_tax_items' then
    n := replace(d, '      ''reviews'', (select count(*) from member_reviews r', $x$      -- 🆕 2026-12-25 稅務行事曆：過期或 7 天內要繳、要報，還沒標記的
      'tax', (select jsonb_build_object('n', count(*), 'late', count(*) filter (where i.due < (now() at time zone 'Asia/Taipei')::date),
                       'first', (array_agg(i.title order by i.due, i.key))[1], 'first_on', min(i.due),
                       'store', (array_agg(s.id order by i.due, i.key))[1])
                from stores s cross join lateral public._tax_items(s.id, (now() at time zone 'Asia/Taipei')::date + 7) i
               where s.org_id = v_org and s.deleted_at is null and (s.id = any(v_stores) or (p_store is null and s.store_type = '總部'))
                 and i.due <= (now() at time zone 'Asia/Taipei')::date + 7
                 and not exists (select 1 from tax_records r where r.store_id = s.id and r.key = i.key)),
      'reviews', (select count(*) from member_reviews r$x$);
    if n = d then raise exception 'admin_home_tx 找不到要接的地方，整份不做'; end if;
    execute n;
  end if;

  -- 現金預估：標記已繳的代扣不再列
  d := pg_get_functiondef('public._cash_events(uuid, date)'::regprocedure);
  if d !~ 'tax_records' then
    n := replace(d, 'select c.name as nm, c.kind as kd, gs::date as m,',
                    'select c.id as cid, coalesce(c.store_id, public._hq_store(c.org_id)) as sid, c.name as nm, c.kind as kd, gs::date as m,');
    if n = d then raise exception '_cash_events 找不到要接的地方（一），整份不做'; end if;
    d := n;
    n := replace(d, 'where ok.wh and x.a > 0 and x.d between v_today and p_upto;',
                    'where ok.wh and x.a > 0 and x.d between v_today and p_upto
       and not exists (select 1 from tax_records tr where tr.store_id = ok.sid
                         and tr.key = case x.n when ''代扣所得稅'' then ''tax:'' else ''nhi:'' end || ok.cid || '':'' || to_char(ok.m, ''YYYY-MM''));');
    if n = d then raise exception '_cash_events 找不到要接的地方（二），整份不做'; end if;
    execute n;
  end if;
end $do$;

-- ── 驗證 ──
with a as (select * from public._tax_items('22222222-2222-2222-2222-222222222222', date '2027-05-31'))
select '① 自由店 5 月底以前的項目' as "項目",
       case when count(*) filter (where kind = 'tax') = 5 and count(*) filter (where kind = 'nhi') = 5
             and count(*) filter (where kind = 'form') = 1 and count(*) filter (where kind = 'nform') = 1 and count(*) = 12
            then '✅ ' else '🔴 ' end || count(*) || ' 項（代扣 5 ＋ 補充保費 5 ＋ 每年申報 2 ＝ 12）' as "結果" from a
union all
select '② 金額', case when bool_and(amount = 3982) filter (where kind = 'tax') and bool_and(amount = 840) filter (where kind = 'nhi') then '✅ 所得稅 3,982、補充保費 840' else '🔴 金額不對' end from a
union all
select '③ 第一筆與順延', (select case when raw = date '2027-01-10' and due = date '2027-01-11' then '✅ ' else '🔴 ' end || title || '：' || raw || ' → ' || due from a order by due, key limit 1)
union all
select '④ 2/28 遇假日順延', (select case when due = date '2027-03-02' then '✅ ' else '🔴 ' end || due from a where raw = date '2027-02-28')
union all
select '⑤ 每年申報的數字', (select case when (detail->>'rent')::bigint = 477864 and (detail->>'tax')::bigint = 47784 and (detail->>'n')::int = 12 and detail->>'wages' is null
                                        then '✅ 房租 477,864、代扣 47,784、不含員工薪資' else '🔴 ' || detail::text end from a where kind = 'form')
union all
select '⑥ 前端叫得動的 5 支、內部的 2 支叫不動',
       case when (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname like 'admin\_tax\_%' and has_function_privilege('authenticated', p.oid, 'execute') and not has_function_privilege('anon', p.oid, 'execute')) = 5
             and not has_function_privilege('authenticated', 'public._tax_items(uuid, date)', 'execute') and not has_function_privilege('authenticated', 'public._workday(date)', 'execute')
            then '✅' else '🔴 授權不對' end
union all
select '⑦ 首頁、現金預估、附檔權限接上了',
       case when pg_get_functiondef('public.admin_home_tx(uuid, text)'::regprocedure) ~ '_tax_items' and pg_get_functiondef('public._cash_events(uuid, date)'::regprocedure) ~ 'tax_records'
             and pg_get_functiondef('public._asset_file_ok(text, boolean)'::regprocedure) ~ '''tax''' then '✅' else '🔴' end
union all
select '⑧ 現金預估跑得動', (select case when count(*) filter (where name like '代扣所得稅%') >= 1 then '✅ ' else '🔴 ' end || count(*) || ' 筆' from public._cash_events('11111111-1111-1111-1111-111111111111', ((now() at time zone 'Asia/Taipei')::date + 60)));
