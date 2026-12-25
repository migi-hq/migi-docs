/* ============================================================
   換班、接空班、不能上的日子、總部固定上班時間（人事第 2 批）
   2026-12-26 · 在 Supabase Dashboard 的 SQL Editor 執行 · 可以重跑
   📄 docs/07-營運商業/人事系統規劃.md「換班、接空班、不能上的日子」

   使用者拍板：
   · 換班＝員工自己找人（代班可以一次問好幾個，先答應的算；互換一次一個人）→ 店長核准才算
   · 接空班＝先按的先排上，不用再核准；會超時或休息不夠的才等店長核准
   · 不能上的日子＝每月 20 號前填、25 號前公布班表（每間店自己可以改）；整天或只有幾個小時
   · 總部的人時間固定，設定一次；國定假日自己空出來

   規則：
   · 能不能上只有後端一份 _shift_check：說過不能上、自己有班 ⇒ 不能；工時或休息不夠 ⇒ 可以但要核准
     （工時的句子跟前端 lib/roster.js 的 issuesOf 逐字相同，兩邊一起改）
   · 換班只看「已經公布」的班；店長改到一半還沒公布的班不能換（_shift_same 會擋）
   · 核准的那一刻，草稿與公布的兩張表一起改，班表不會多出「還沒發布」
   · 不能上的日子填到那個月的班表公布為止；公布之後要改用換班
   ============================================================ */

/* ── ① 欄位與表 ─────────────────────────────────────── */
alter table public.staff_day_off add column if not exists from_min int, add column if not exists to_min int;
alter table public.staff_day_off drop constraint if exists staff_day_off_part;
alter table public.staff_day_off add constraint staff_day_off_part check (
  (from_min is null and to_min is null) or (from_min is not null and to_min is not null and from_min between 0 and 1439 and to_min between 0 and 1439 and from_min <> to_min));
comment on column public.staff_day_off.from_min is '只有幾個小時不能上：幾分開始（空的＝整天）；比 to_min 大＝到隔天';

alter table public.staff_roster_need add column if not exists off_due_day int not null default 20, add column if not exists pub_day int not null default 25;
alter table public.staff_roster_need drop constraint if exists staff_roster_need_days;
alter table public.staff_roster_need add constraint staff_roster_need_days check (off_due_day between 1 and 28 and pub_day between 1 and 28 and pub_day >= off_due_day);
comment on column public.staff_roster_need.off_due_day is '每月幾號前要填好下個月不能上的日子';
comment on column public.staff_roster_need.pub_day is '每月幾號前公布下個月的班表';

create table if not exists public.staff_off_fills (
  staff_id uuid not null references public.staff(id), month date not null, org_id uuid not null references public.orgs(id),
  at timestamptz not null default now(), primary key (staff_id, month));
comment on table public.staff_off_fills is '誰填好了哪個月「不能上的日子」（都可以上也算填好）';

create table if not exists public.staff_roster_seen (
  store_id uuid not null references public.stores(id), staff_id uuid not null references public.staff(id), month date not null,
  org_id uuid not null references public.orgs(id), at timestamptz not null default now(), primary key (store_id, staff_id, month));
comment on table public.staff_roster_seen is '誰最後一次打開哪個月的班表（班表公布後幾個人看過）';

create table if not exists public.staff_shift_open (
  id uuid primary key default gen_random_uuid(), org_id uuid not null references public.orgs(id), store_id uuid not null references public.stores(id),
  work_on date not null, start_at time not null, end_at time not null, base int not null default 0,
  status text not null default 'open' check (status in ('open', 'mgr', 'done', 'closed')), deny_ids uuid[] not null default '{}',
  taken_by uuid references public.staff(id), shift_id uuid, opened_by uuid references public.staff(id), created_at timestamptz not null default now(), updated_at timestamptz not null default now());
create index if not exists ix_staff_shift_open on public.staff_shift_open (store_id, status, work_on);
comment on table public.staff_shift_open is '開放給大家接的空班。base ＝ 開放那一刻同時段已經有幾個人；之後變多＝店長自己排了人，就不能再接';

create table if not exists public.staff_shift_asks (
  id uuid primary key default gen_random_uuid(), org_id uuid not null references public.orgs(id), store_id uuid not null references public.stores(id),
  kind text not null check (kind in ('cover', 'trade', 'open')), from_id uuid references public.staff(id), shift_id uuid, open_id uuid references public.staff_shift_open(id),
  work_on date not null, start_at time not null, end_at time not null,
  to_ids uuid[] not null default '{}', no_ids uuid[] not null default '{}', by_id uuid references public.staff(id),
  back_id uuid, back_on date, back_start time, back_end time, why text, warn text,
  status text not null default 'ask' check (status in ('ask', 'mgr', 'done', 'deny', 'none', 'cancel', 'old')),
  answered_by uuid references public.staff(id), created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  check ((kind = 'open') = (open_id is not null)), check (kind = 'open' or (from_id is not null and shift_id is not null)), check ((kind = 'trade') = (back_id is not null)));
create index if not exists ix_staff_shift_asks on public.staff_shift_asks (store_id, status);
create unique index if not exists uq_staff_shift_asks_live on public.staff_shift_asks (shift_id) where status in ('ask', 'mgr') and shift_id is not null;
comment on table public.staff_shift_asks is '換班與接空班的申請。ask 等同事回覆｜mgr 等店長核准｜done 換好了｜deny 店長不核准｜none 大家都沒空｜cancel 自己不換了｜old 那一班後來改過，不算數';

create table if not exists public.staff_fixed_hours (
  staff_id uuid not null references public.staff(id), from_day date not null, org_id uuid not null references public.orgs(id), store_id uuid not null references public.stores(id),
  days int[] not null default '{}' check (days <@ array[0, 1, 2, 3, 4, 5, 6]), start_min int not null check (start_min between 0 and 1439), end_min int not null check (end_min between 0 and 1439),
  rest_min int not null default 60 check (rest_min between 0 and 180), updated_by_staff_id uuid references public.staff(id), updated_at timestamptz not null default now(),
  primary key (staff_id, from_day), check (start_min <> end_min));
comment on table public.staff_fixed_hours is '總部的人固定上班時間。改了留舊的那一列，從 from_day 起照新的算（出勤紀錄才不會回頭被改掉）；days 0＝星期日';

alter table public.staff_off_fills   enable row level security;
alter table public.staff_roster_seen enable row level security;
alter table public.staff_shift_open  enable row level security;
alter table public.staff_shift_asks  enable row level security;
alter table public.staff_fixed_hours enable row level security;
revoke all on public.staff_off_fills, public.staff_roster_seen, public.staff_shift_open, public.staff_shift_asks, public.staff_fixed_hours from anon, authenticated;

/* ── ② 共用的小零件（前端叫不到）───────────────────────── */
create or replace function public._sh_abs(p_d date, p_m int) returns int language sql immutable set search_path to 'public' as $f$ select (p_d - date '2020-01-01') * 1440 + p_m $f$;
create or replace function public._sh_len(p_a int, p_b int) returns int language sql immutable set search_path to 'public' as $f$ select case when p_b > p_a then p_b - p_a else p_b - p_a + 1440 end $f$;
create or replace function public._sh_time(p_m int) returns time language sql immutable set search_path to 'public' as $f$ select make_time(p_m / 60, p_m % 60, 0) $f$;
create or replace function public._sh_hrs(p_m int) returns text language sql immutable set search_path to 'public' as $f$ select regexp_replace(round(p_m / 60.0, 1)::text, '\.0$', '') $f$;
create or replace function public._sh_begin(p_d date, p_t time) returns timestamptz language sql stable set search_path to 'public' as $f$ select (p_d + p_t) at time zone 'Asia/Taipei' $f$;

create or replace function public._staff_names(p_org uuid, p_staff uuid) returns text[] language sql stable security definer set search_path to 'public' as $f$
  select coalesce(array_agg(staff_name), '{}') from staff_match_names where org_id = p_org and staff_id = p_staff $f$;

/* 這個人在班表上寫哪個名字：最近用過的那一種；從來沒排過的新人用真實姓名並記下來。對不起來回 null */
create or replace function public._staff_key(p_org uuid, p_store uuid, p_staff uuid, p_by uuid) returns text language plpgsql security definer set search_path to 'public' as $f$
declare v text; v_nm text;
begin
  select m.staff_name into v from staff_match_names m where m.org_id = p_org and m.staff_id = p_staff
   order by (select max(s.work_on) from staff_shifts s where s.org_id = p_org and s.staff_name = m.staff_name) desc nulls last, m.staff_name limit 1;
  if v is not null then return v; end if;
  select name into v_nm from staff where id = p_staff and org_id = p_org and deleted_at is null;
  if v_nm is null or exists (select 1 from staff_shifts where org_id = p_org and staff_name = v_nm) or exists (select 1 from staff_match_names where org_id = p_org and staff_name = v_nm) then return null; end if;
  insert into staff_match_names (org_id, staff_name, staff_id, updated_by_staff_id) values (p_org, v_nm, p_staff, p_by);
  return v_nm;
end $f$;

create or replace function public._staff_home(p_org uuid, p_staff uuid, p_home uuid) returns uuid language sql stable security definer set search_path to 'public' as $f$
  select coalesce((select p.store_id from staff_shifts_pub p where p.org_id = p_org and p.staff_name = any (public._staff_names(p_org, p_staff))
                    and p.work_on between (now() at time zone 'Asia/Taipei')::date - 60 and (now() at time zone 'Asia/Taipei')::date + 60
                   order by abs(p.work_on - (now() at time zone 'Asia/Taipei')::date) limit 1), p_home) $f$;

create or replace function public._month_pub(p_store uuid, p_m date) returns boolean language sql stable security definer set search_path to 'public' as $f$
  select exists (select 1 from staff_shifts_pub where store_id = p_store and work_on >= p_m and work_on < (p_m + interval '1 month')::date) $f$;

/* 一個人的班：排班那張為準，加上已經公布、但店長還沒公布就先拿掉的 */
create or replace function public._staff_shifts_all(p_org uuid, p_staff uuid, p_from date, p_to date)
returns table(id uuid, store_id uuid, d date, a int, b int, s int, e int) language sql stable security definer set search_path to 'public' as $f$
  with nm as (select public._staff_names(p_org, p_staff) as xs),
  z as (select s.id, s.store_id, s.work_on, s.start_at, s.end_at from staff_shifts s, nm where s.org_id = p_org and s.staff_name = any (nm.xs) and s.work_on between p_from and p_to
        union all
        select p.id, p.store_id, p.work_on, p.start_at, p.end_at from staff_shifts_pub p, nm where p.org_id = p_org and p.staff_name = any (nm.xs) and p.work_on between p_from and p_to
           and not exists (select 1 from staff_shifts x where x.id = p.id))
  select z.id, z.store_id, z.work_on, public._min_of(z.start_at), public._min_of(z.end_at), public._sh_abs(z.work_on, public._min_of(z.start_at)),
         public._sh_abs(z.work_on, public._min_of(z.start_at)) + public._sh_len(public._min_of(z.start_at), public._min_of(z.end_at)) from z $f$;

/* 工時與休息的提醒（句子同 lib/roster.js 的 issuesOf）。p_add ＝ 把這一班也算進去；p_drop ＝ 當作已經換掉的班 */
create or replace function public._shift_issues(p_org uuid, p_staff uuid, p_on date, p_a int, p_b int, p_drop uuid[], p_add boolean)
returns table(d date, t text, o int) language sql stable security definer set search_path to 'public' as $f$
  with xs as (
    select x.d, x.s, x.e, x.a from public._staff_shifts_all(p_org, p_staff, p_on - 20, p_on + 14) x where not (x.id = any (p_drop))
    union all select p_on, public._sh_abs(p_on, p_a), public._sh_abs(p_on, p_a) + public._sh_len(p_a, p_b), p_a where p_add),
  rk as (select x.*, lag(x.d) over w as pd, lag(x.e) over w as pe, lag(x.a) over w as pa from xs x window w as (order by x.s)),
  dy as (select x.d, sum(x.e - x.s)::int as m from xs x group by x.d),
  rr as (select g.d, row_number() over (partition by g.g order by g.d) as n from (select y.d, y.d - (row_number() over (order by y.d))::int as g from dy y) g),
  wk as (select count(*) as n, sum(y.m)::int as m, max(y.d) as last from dy y group by y.d - (extract(isodow from y.d)::int - 1))
  select z.d, z.t, z.o from (
    select rk.d, '離上一班只隔 ' || public._sh_hrs(rk.s - rk.pe) || ' 小時，換班次要休息 11 小時' as t, 1 as o from rk where rk.s >= rk.pe and rk.d <> rk.pd and rk.a <> rk.pa and rk.s - rk.pe < 660
    union all select dy.d, '一天 ' || public._sh_hrs(dy.m) || ' 小時，最多 12 小時', 2 from dy where dy.m > 720
    union all select rr.d, '連續上班第 ' || rr.n || ' 天，每 7 天要休 1 天', 3 from rr where rr.n >= 7
    union all select wk.last, '這一週上 6 天，有一天要算休息日加班', 4 from wk where wk.n = 6
    union all select wk.last, '這一週 ' || public._sh_hrs(wk.m) || ' 小時，超過 40 小時的算加班', 5 from wk where wk.m > 2400) z
   where z.d between p_on - 8 and p_on + 8 $f$;

/* 這個人能不能上這一班：{no: 為什麼不行} ｜ {warn: 可以但工時要注意} ｜ {} */
create or replace function public._shift_check(p_org uuid, p_staff uuid, p_on date, p_a int, p_b int, p_drop uuid[] default '{}')
returns jsonb language plpgsql stable security definer set search_path to 'public' as $f$
declare v_s int := public._sh_abs(p_on, p_a); v_e int := public._sh_abs(p_on, p_a) + public._sh_len(p_a, p_b); v text;
begin
  if exists (select 1 from staff_day_off f where f.org_id = p_org and f.staff_name = any (public._staff_names(p_org, p_staff)) and f.day between p_on - 1 and p_on + 1
              and case when f.from_min is null then f.day = p_on else public._sh_abs(f.day, f.from_min) < v_e and public._sh_abs(f.day, f.from_min) + public._sh_len(f.from_min, f.to_min) > v_s end)
    then return jsonb_build_object('no', '當天登記不能上班'); end if;
  if exists (select 1 from public._staff_shifts_all(p_org, p_staff, p_on - 1, p_on + 1) x where not (x.id = any (p_drop)) and x.s < v_e and x.e > v_s)
    then return jsonb_build_object('no', '該時段已有班'); end if;
  select n.t into v from public._shift_issues(p_org, p_staff, p_on, p_a, p_b, p_drop, true) n
   where not exists (select 1 from public._shift_issues(p_org, p_staff, p_on, p_a, p_b, p_drop, false) o where o.d = n.d and o.t = n.t) order by n.d, n.o limit 1;
  return case when v is null then '{}'::jsonb else jsonb_build_object('warn', v) end;
end $f$;

/* 換班兩邊一起看：side ＝ to 是對方的問題、from 是發問的人自己的問題（互換時） */
create or replace function public._swap_check(p_org uuid, p_from uuid, p_shift uuid, p_on date, p_a int, p_b int, p_to uuid, p_back uuid, p_bon date, p_ba int, p_bb int)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $f$
declare a jsonb; b jsonb; v_drop uuid[] := case when p_back is null then '{}'::uuid[] else array[p_shift, p_back] end;
begin
  a := public._shift_check(p_org, p_to, p_on, p_a, p_b, v_drop);
  if a ? 'no' or p_back is null then return a || jsonb_build_object('side', 'to'); end if;
  b := public._shift_check(p_org, p_from, p_bon, p_ba, p_bb, v_drop);
  if b ? 'no' or not a ? 'warn' then return b || jsonb_build_object('side', 'from'); end if;
  return a || jsonb_build_object('side', 'to');
end $f$;

/* 那一班還是原來那一班嗎：公布的、排班的都一樣，而且還是他的，也還沒開始 */
create or replace function public._shift_same(p_org uuid, p_id uuid, p_on date, p_s time, p_e time, p_staff uuid) returns boolean language sql stable security definer set search_path to 'public' as $f$
  select public._sh_begin(p_on, p_s) > now()
     and exists (select 1 from staff_shifts_pub p where p.id = p_id and p.org_id = p_org and p.work_on = p_on and p.start_at = p_s and p.end_at = p_e and p.staff_name = any (public._staff_names(p_org, p_staff)))
     and exists (select 1 from staff_shifts s where s.id = p_id and s.work_on = p_on and s.start_at = p_s and s.end_at = p_e and s.staff_name = any (public._staff_names(p_org, p_staff))) $f$;

/* 這一段現在有幾個人（店長後來自己排了人就會變多） */
create or replace function public._shift_heads(p_store uuid, p_on date, p_s time, p_e time) returns int language sql stable security definer set search_path to 'public' as $f$
  select count(*)::int from staff_shifts x where x.store_id = p_store and x.work_on between p_on - 1 and p_on + 1
     and public._sh_abs(x.work_on, public._min_of(x.start_at)) < public._sh_abs(p_on, public._min_of(p_s)) + public._sh_len(public._min_of(p_s), public._min_of(p_e))
     and public._sh_abs(x.work_on, public._min_of(x.start_at)) + public._sh_len(public._min_of(x.start_at), public._min_of(x.end_at)) > public._sh_abs(p_on, public._min_of(p_s)) $f$;

create or replace function public._open_live(o public.staff_shift_open) returns boolean language sql stable security definer set search_path to 'public' as $f$
  select public._sh_begin(o.work_on, o.start_at) > now() and public._shift_heads(o.store_id, o.work_on, o.start_at, o.end_at) <= o.base $f$;

create or replace function public._ask_live(q public.staff_shift_asks) returns boolean language sql stable security definer set search_path to 'public' as $f$
  select case when q.kind = 'open' then coalesce((select o.status = 'mgr' and public._open_live(o) from staff_shift_open o where o.id = q.open_id), false)
              else public._shift_same(q.org_id, q.shift_id, q.work_on, q.start_at, q.end_at, q.from_id)
                   and (q.back_id is null or public._shift_same(q.org_id, q.back_id, q.back_on, q.back_start, q.back_end, coalesce(q.by_id, q.to_ids[1]))) end $f$;

create or replace function public._ask_json(q public.staff_shift_asks) returns jsonb language sql stable security definer set search_path to 'public' as $f$
  select jsonb_build_object('id', q.id, 'kind', q.kind, 'st', q.status, 'shift', q.shift_id, 'd', q.work_on, 'a', public._min_of(q.start_at), 'b', public._min_of(q.end_at),
    'from', (select name from staff where id = q.from_id), 'by', (select name from staff where id = q.by_id),
    'to', coalesce((select jsonb_agg(s.name order by array_position(q.to_ids, s.id)) from staff s where s.id = any (q.to_ids)), '[]'::jsonb),
    'no', coalesce((select jsonb_agg(s.name) from staff s where s.id = any (q.no_ids)), '[]'::jsonb),
    'back', case when q.back_id is not null then jsonb_build_object('d', q.back_on, 'a', public._min_of(q.back_start), 'b', public._min_of(q.back_end)) end,
    'why', q.why, 'warn', q.warn, 'at', public._clock_str(q.updated_at)) $f$;

/* 把一班換給另一個人：排班的、公布的一起改，留下紀錄 */
create or replace function public._shift_give(p_org uuid, p_id uuid, p_staff uuid, p_by uuid) returns void language plpgsql security definer set search_path to 'public' as $f$
declare old staff_shifts; nw staff_shifts; v_nm text;
begin
  select * into old from staff_shifts where id = p_id for update;
  v_nm := public._staff_key(p_org, old.store_id, p_staff, p_by);
  if v_nm is null then raise exception '這個人還沒跟班表對起來'; end if;
  update staff_shifts set staff_name = v_nm, staff_id = p_staff, updated_by_staff_id = p_by, updated_at = now() where id = p_id returning * into nw;
  update staff_shifts_pub set staff_name = v_nm where id = p_id;
  insert into staff_shift_log (org_id, store_id, shift_id, action, before, after, by_staff_id) values (p_org, old.store_id, p_id, 'edit', to_jsonb(old), to_jsonb(nw), p_by);
end $f$;
create or replace function public._open_give(p_open uuid, p_staff uuid, p_by uuid) returns uuid language plpgsql security definer set search_path to 'public' as $f$
declare o staff_shift_open; nw staff_shifts; v_nm text;
begin
  select * into o from staff_shift_open where id = p_open for update;
  v_nm := public._staff_key(o.org_id, o.store_id, p_staff, p_by);
  if v_nm is null then raise exception '這個人還沒跟班表對起來'; end if;
  insert into staff_shifts (org_id, store_id, work_on, start_at, end_at, staff_name, staff_id, src, updated_by_staff_id, updated_at)
  values (o.org_id, o.store_id, o.work_on, o.start_at, o.end_at, v_nm, p_staff, 'open', p_by, now()) returning * into nw;
  insert into staff_shifts_pub (id, org_id, store_id, work_on, start_at, end_at, staff_name, pub_by) values (nw.id, o.org_id, o.store_id, o.work_on, o.start_at, o.end_at, v_nm, p_by);
  insert into staff_shift_log (org_id, store_id, shift_id, action, after, by_staff_id) values (o.org_id, o.store_id, nw.id, 'add', to_jsonb(nw), p_by);
  update staff_shift_open set status = 'done', taken_by = p_staff, shift_id = nw.id, updated_at = now() where id = o.id;
  return nw.id;
end $f$;

/* 總部的人：固定時間攤成一天一班；國定假日空出來 */
create or replace function public._fixed_shifts(p_org uuid, p_from date, p_to date) returns table(staff_id uuid, store_id uuid, d date, a int, b int) language sql stable security definer set search_path to 'public' as $f$
  select x.staff_id, h.store_id, g.d, h.start_min, h.end_min
    from (select distinct f.staff_id from staff_fixed_hours f join staff s on s.id = f.staff_id left join staff_hr r on r.staff_id = s.id where f.org_id = p_org and s.deleted_at is null and (r.left_on is null or r.left_on >= p_from)) x
    cross join lateral (select z::date as d from generate_series(p_from, p_to, interval '1 day') z) g
    cross join lateral (select f.* from staff_fixed_hours f where f.staff_id = x.staff_id and f.from_day <= g.d order by f.from_day desc limit 1) h
   where extract(dow from g.d)::int = any (h.days) and not exists (select 1 from tw_holidays t where t.day = g.d) $f$;

/* 打卡看的班：公布的班 ＋ 總部固定時間 */
create or replace function public._clock_shifts(p_org uuid, p_staff uuid, p_from date, p_to date)
returns table(store_id uuid, d date, a integer, b integer, s timestamptz, e timestamptz) language sql stable security definer set search_path to 'public' as $f$
  select p.store_id, p.work_on, public._min_of(p.start_at), public._min_of(p.end_at), (p.work_on + p.start_at) at time zone 'Asia/Taipei',
         (p.work_on + case when p.end_at <= p.start_at then 1 else 0 end + p.end_at) at time zone 'Asia/Taipei'
    from staff_shifts_pub p
   where p.org_id = p_org and p.work_on between p_from and p_to
     and p.staff_name in (select m.staff_name from staff_match_names m where m.org_id = p_org and m.staff_id = p_staff)
  union all
  select f.store_id, f.d, f.a, f.b, public._sh_begin(f.d, public._sh_time(f.a)), public._sh_begin(f.d, public._sh_time(f.a)) + make_interval(mins => public._sh_len(f.a, f.b))
    from public._fixed_shifts(p_org, p_from, p_to) f where f.staff_id = p_staff $f$;

/* ── ③ 員工手機 ─────────────────────────────────────── */
/* 我的班：多回 id（換班用）與總部固定時間；打開就記「看過班表」 */
create or replace function public.staff_my_shifts_tx() returns jsonb language plpgsql volatile security definer set search_path to 'public' as $f$
declare v_org uuid := public.current_org_id(); me record; v_names text[]; v_today date := (now() at time zone 'Asia/Taipei')::date; v_from date; v_fix boolean;
begin
  select * into me from public.current_staff();
  if not found then return jsonb_build_object('ok', false, 'reason', 'not_staff', 'message', '這一頁只有 MIGI 員工看得到'); end if;
  v_from := date_trunc('month', v_today)::date; v_names := public._staff_names(v_org, me.staff_id);
  v_fix := exists (select 1 from staff_fixed_hours where staff_id = me.staff_id);
  insert into staff_roster_seen (store_id, staff_id, month, org_id)
  select distinct p.store_id, me.staff_id, date_trunc('month', p.work_on)::date, v_org from staff_shifts_pub p where p.org_id = v_org and p.staff_name = any (v_names) and p.work_on >= v_from
  on conflict (store_id, staff_id, month) do update set at = now();
  return jsonb_build_object('ok', true, 'name', me.name, 'today', v_today, 'linked', cardinality(v_names) > 0 or v_fix, 'fixed', v_fix,
    'shifts', coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'd', x.d, 'a', x.a, 'b', x.b, 'store', st.name) order by x.d, x.a) from (
        select p.id, p.store_id, p.work_on as d, public._min_of(p.start_at) as a, public._min_of(p.end_at) as b from staff_shifts_pub p where p.org_id = v_org and p.staff_name = any (v_names) and p.work_on >= v_from
        union all select null, f.store_id, f.d, f.a, f.b from public._fixed_shifts(v_org, v_from, v_today + 31) f where f.staff_id = me.staff_id) x join stores st on st.id = x.store_id), '[]'::jsonb),
    'holidays', coalesce((select jsonb_agg(jsonb_build_array(day, name) order by day) from tw_holidays where day between v_from and v_from + 92), '[]'::jsonb));
end $f$;

/* 換班那一頁要的全部：等我回覆的、缺人的班、我問出去的、最近的結果、不能上的日子、（店長）等我核准的 */
create or replace function public.staff_swap_tx() returns jsonb language plpgsql stable security definer set search_path to 'public' as $f$
declare v_org uuid := public.current_org_id(); me record; v_today date := (now() at time zone 'Asia/Taipei')::date; v_store uuid; v_m date; v_names text[]; v_set staff_roster_need; v_boss boolean;
begin
  select * into me from public.current_staff();
  if not found then return jsonb_build_object('ok', false, 'reason', 'not_staff', 'message', '這一頁只有 MIGI 員工看得到'); end if;
  v_store := public._staff_home(v_org, me.staff_id, me.store_id); v_names := public._staff_names(v_org, me.staff_id);
  v_m := (date_trunc('month', v_today) + interval '1 month')::date; v_boss := coalesce(public.can('hr.write'), false);
  select * into v_set from staff_roster_need where store_id = v_store;
  return jsonb_build_object('ok', true, 'today', v_today, 'boss', v_boss or me.role = 'manager',
    'inbox', coalesce((select jsonb_agg(public._ask_json(q) order by q.work_on, q.start_at) from staff_shift_asks q
                        where q.org_id = v_org and q.status = 'ask' and me.staff_id = any (q.to_ids) and not (me.staff_id = any (q.no_ids)) and public._ask_live(q)), '[]'::jsonb),
    'open', coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'd', o.work_on, 'a', public._min_of(o.start_at), 'b', public._min_of(o.end_at), 'warn', c.c->>'warn') order by o.work_on, o.start_at)
                        from staff_shift_open o cross join lateral (select public._shift_check(v_org, me.staff_id, o.work_on, public._min_of(o.start_at), public._min_of(o.end_at)) as c) c
                       where o.store_id = v_store and o.status = 'open' and not (me.staff_id = any (o.deny_ids)) and public._open_live(o) and not c.c ? 'no'
                         and not exists (select 1 from staff_fixed_hours h where h.staff_id = me.staff_id)), '[]'::jsonb),
    'sent', coalesce((select jsonb_agg(public._ask_json(q) || jsonb_build_object('by_me', q.by_id = me.staff_id) order by q.work_on, q.start_at) from staff_shift_asks q
                        where q.org_id = v_org and q.status in ('ask', 'mgr') and (q.from_id = me.staff_id or (q.by_id = me.staff_id and q.status = 'mgr')) and public._ask_live(q)), '[]'::jsonb),
    'news', coalesce((select jsonb_agg(public._ask_json(q) || jsonb_build_object('by_me', q.by_id = me.staff_id) order by q.updated_at desc) from staff_shift_asks q
                        where q.org_id = v_org and q.updated_at > now() - interval '4 days' and public._sh_begin(q.work_on, q.start_at) > now()
                          and ((q.status in ('done', 'deny') and me.staff_id in (q.from_id, q.by_id)) or (q.status = 'none' and q.from_id = me.staff_id))
                          and not exists (select 1 from staff_shift_asks z where z.shift_id = q.shift_id and z.created_at > q.created_at)), '[]'::jsonb),
    'off', case when v_store is null or exists (select 1 from stores st where st.id = v_store and st.store_type = '總部') or public._month_pub(v_store, v_m) then null else
      jsonb_build_object('month', to_char(v_m, 'YYYY-MM'), 'due', (v_m - interval '1 month')::date + coalesce(v_set.off_due_day, 20) - 1, 'pub', (v_m - interval '1 month')::date + coalesce(v_set.pub_day, 25) - 1,
        'done', exists (select 1 from staff_off_fills f where f.staff_id = me.staff_id and f.month = v_m),
        'days', coalesce((select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('d', f.day, 'a', f.from_min, 'b', f.to_min)) order by f.day)
                            from staff_day_off f where f.org_id = v_org and f.staff_name = any (v_names) and f.day >= v_m and f.day < (v_m + interval '1 month')::date), '[]'::jsonb)) end,
    'todo', case when v_boss or me.role = 'manager' then coalesce((select jsonb_agg(public._ask_json(q) || jsonb_build_object('store', q.store_id, 'self', me.role = 'manager' and me.staff_id in (q.from_id, q.by_id)) order by q.work_on, q.start_at)
                        from staff_shift_asks q where q.org_id = v_org and q.status = 'mgr' and (v_boss or q.store_id = me.store_id) and public._ask_live(q)), '[]'::jsonb) else '[]'::jsonb end);
end $f$;

/* 要換這一班：誰可以上、跟誰可以互換（往後三週的班） */
create or replace function public.staff_swap_options_tx(p_shift uuid) returns jsonb language plpgsql stable security definer set search_path to 'public' as $f$
declare v_org uuid := public.current_org_id(); me record; p staff_shifts_pub; v_a int; v_b int; v_today date := (now() at time zone 'Asia/Taipei')::date;
begin
  select * into me from public.current_staff();
  if not found then return jsonb_build_object('ok', false, 'reason', 'not_staff', 'message', '只有 MIGI 員工可以換班'); end if;
  select * into p from staff_shifts_pub where id = p_shift and org_id = v_org;
  if p.id is null or not public._shift_same(v_org, p.id, p.work_on, p.start_at, p.end_at, me.staff_id) then return jsonb_build_object('ok', false, 'reason', 'changed', 'message', '這一班已經改過或開始了，請重新整理'); end if;
  v_a := public._min_of(p.start_at); v_b := public._min_of(p.end_at);
  return jsonb_build_object('ok', true, 'people', coalesce((
    select jsonb_agg(jsonb_build_object('id', r.staff_id, 'name', r.name, 'no', c.c->>'no', 'warn', c.c->>'warn', 'trades', t.t) order by (c.c ? 'no'), (c.c ? 'warn'), r.name)
      from public._roster_people(v_org, p.store_id, v_today - 30, v_today + 30) r
      cross join lateral (select public._shift_check(v_org, r.staff_id, p.work_on, v_a, v_b) as c) c
      cross join lateral (select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'd', x.d, 'a', x.a, 'b', x.b, 'warn', case when k.k->>'side' = 'from' and k.k ? 'warn' then '你' || (k.k->>'warn') else k.k->>'warn' end) order by x.d, x.a), '[]'::jsonb) as t
          from (select h.id, h.work_on as d, public._min_of(h.start_at) as a, public._min_of(h.end_at) as b from staff_shifts_pub h
                 where h.store_id = p.store_id and h.staff_name = any (public._staff_names(v_org, r.staff_id)) and h.work_on between v_today and v_today + 21
                   and public._shift_same(v_org, h.id, h.work_on, h.start_at, h.end_at, r.staff_id) and (h.work_on, h.start_at) is distinct from (p.work_on, p.start_at)) x
          cross join lateral (select public._swap_check(v_org, me.staff_id, p.id, p.work_on, v_a, v_b, r.staff_id, x.id, x.d, x.a, x.b) as k) k where not k.k ? 'no') t
     where r.staff_id is not null and not r.gone and r.staff_id <> me.staff_id), '[]'::jsonb));
end $f$;

/* 問人 */
create or replace function public.staff_swap_ask_tx(p_shift uuid, p_kind text, p_to uuid[], p_back uuid default null, p_why text default '') returns jsonb language plpgsql security definer set search_path to 'public' as $f$
declare v_org uuid := public.current_org_id(); me record; p staff_shifts_pub; k staff_shifts_pub; q staff_shift_asks; v uuid; c jsonb; v_id uuid; v_to uuid[];
begin
  select * into me from public.current_staff();
  if not found then return jsonb_build_object('ok', false, 'reason', 'not_staff', 'message', '只有 MIGI 員工可以換班'); end if;
  select * into p from staff_shifts_pub where id = p_shift and org_id = v_org;
  if p.id is null then return jsonb_build_object('ok', false, 'reason', 'changed', 'message', '找不到這一班，請重新整理'); end if;
  perform pg_advisory_xact_lock(hashtext('swap' || p.store_id::text));
  if not public._shift_same(v_org, p.id, p.work_on, p.start_at, p.end_at, me.staff_id) then return jsonb_build_object('ok', false, 'reason', 'changed', 'message', '這一班已經改過或開始了，請重新整理'); end if;
  select array_agg(distinct x) into v_to from unnest(p_to) x where x is not null;
  if p_kind is null or p_kind not in ('cover', 'trade') or coalesce(cardinality(v_to), 0) not between 1 and 10 or (p_kind = 'trade' and (cardinality(v_to) <> 1 or p_back is null)) then
    return jsonb_build_object('ok', false, 'reason', 'bad', 'message', '選一下要問誰'); end if;
  if p_kind = 'trade' then
    select * into k from staff_shifts_pub where id = p_back and org_id = v_org and store_id = p.store_id;
    if k.id is null or not public._shift_same(v_org, k.id, k.work_on, k.start_at, k.end_at, v_to[1]) then return jsonb_build_object('ok', false, 'reason', 'changed', 'message', '對方那一班已經改過了，請重新選'); end if;
  end if;
  foreach v in array v_to loop
    if v = me.staff_id or not exists (select 1 from public._roster_people(v_org, p.store_id, p.work_on - 30, p.work_on + 30) r where r.staff_id = v and not r.gone) then return jsonb_build_object('ok', false, 'reason', 'bad_who', 'message', '選的人不在這間店'); end if;
    c := public._swap_check(v_org, me.staff_id, p.id, p.work_on, public._min_of(p.start_at), public._min_of(p.end_at), v, k.id, k.work_on, public._min_of(k.start_at), public._min_of(k.end_at));
    if c ? 'no' then return jsonb_build_object('ok', false, 'reason', 'cannot', 'message', case when c->>'side' = 'from' then '你' else (select name from staff where id = v) end || (c->>'no')); end if;
  end loop;
  select * into q from staff_shift_asks where shift_id = p.id and status in ('ask', 'mgr') for update;
  if q.id is not null then
    if public._ask_live(q) then return jsonb_build_object('ok', false, 'reason', 'dup', 'message', '這一班已經在問人了'); end if;
    update staff_shift_asks set status = 'old', updated_at = now() where id = q.id;
  end if;
  insert into staff_shift_asks (org_id, store_id, kind, from_id, shift_id, work_on, start_at, end_at, to_ids, back_id, back_on, back_start, back_end, why)
  values (v_org, p.store_id, p_kind, me.staff_id, p.id, p.work_on, p.start_at, p.end_at, v_to, k.id, k.work_on, k.start_at, k.end_at, nullif(left(btrim(coalesce(p_why, '')), 60), '')) returning id into v_id;
  return jsonb_build_object('ok', true, 'id', v_id);
end $f$;

/* 同事回覆：可以 ⇒ 等店長核准（先答應的算）；不行 ⇒ 全部人都不行才結束 */
create or replace function public.staff_swap_answer_tx(p_ask uuid, p_yes boolean) returns jsonb language plpgsql security definer set search_path to 'public' as $f$
declare v_org uuid := public.current_org_id(); me record; q staff_shift_asks; c jsonb;
begin
  select * into me from public.current_staff();
  if not found then return jsonb_build_object('ok', false, 'reason', 'not_staff', 'message', '只有 MIGI 員工可以回覆'); end if;
  select * into q from staff_shift_asks where id = p_ask and org_id = v_org;
  if q.id is null or not (me.staff_id = any (q.to_ids)) then return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這個換班'); end if;
  perform pg_advisory_xact_lock(hashtext('swap' || q.store_id::text));
  select * into q from staff_shift_asks where id = p_ask for update;
  if q.status = 'cancel' then return jsonb_build_object('ok', false, 'reason', 'gone', 'message', (select name from staff where id = q.from_id) || '已取消換班'); end if;
  if q.status <> 'ask' or me.staff_id = any (q.no_ids) then return jsonb_build_object('ok', false, 'reason', 'gone', 'message', case when q.by_id is not null and q.by_id <> me.staff_id then '已有其他人答應' else '這件事已經處理過了' end); end if;
  if not public._ask_live(q) then
    update staff_shift_asks set status = 'old', updated_at = now() where id = q.id;
    return jsonb_build_object('ok', false, 'reason', 'changed', 'message', '這一班已異動，換班申請已失效');
  end if;
  if not coalesce(p_yes, false) then
    update staff_shift_asks set no_ids = no_ids || me.staff_id, status = case when to_ids <@ (no_ids || me.staff_id) then 'none' else 'ask' end, updated_at = now() where id = q.id;
    return jsonb_build_object('ok', true, 'st', 'no');
  end if;
  c := public._swap_check(v_org, q.from_id, q.shift_id, q.work_on, public._min_of(q.start_at), public._min_of(q.end_at), me.staff_id, q.back_id, q.back_on, public._min_of(q.back_start), public._min_of(q.back_end));
  if c ? 'no' then return jsonb_build_object('ok', false, 'reason', 'cannot', 'message', case when c->>'side' = 'to' then '你' else (select name from staff where id = q.from_id) end || (c->>'no')); end if;
  update staff_shift_asks set status = 'mgr', by_id = me.staff_id, updated_at = now(),
         warn = case when c ? 'warn' then case when c->>'side' = 'to' then me.name else (select name from staff where id = q.from_id) end || '：' || (c->>'warn') end where id = q.id;
  return jsonb_build_object('ok', true, 'st', 'mgr');
end $f$;

create or replace function public.staff_swap_cancel_tx(p_ask uuid) returns jsonb language plpgsql security definer set search_path to 'public' as $f$
declare me record; q staff_shift_asks;
begin
  select * into me from public.current_staff();
  if not found then return jsonb_build_object('ok', false, 'reason', 'not_staff', 'message', '只有 MIGI 員工可以取消'); end if;
  select * into q from staff_shift_asks where id = p_ask and org_id = public.current_org_id();
  if q.id is null then return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這個換班'); end if;
  perform pg_advisory_xact_lock(hashtext('swap' || q.store_id::text));
  select * into q from staff_shift_asks where id = p_ask for update;
  if me.staff_id is distinct from q.from_id and not (me.staff_id = q.by_id and q.kind = 'open') then return jsonb_build_object('ok', false, 'reason', 'not_yours', 'message', '只有發問的人可以取消'); end if;
  if q.status not in ('ask', 'mgr') then return jsonb_build_object('ok', false, 'reason', 'gone', 'message', '這件事已經處理過了'); end if;
  update staff_shift_asks set status = 'cancel', updated_at = now() where id = q.id;
  if q.kind = 'open' then update staff_shift_open set status = 'open', updated_at = now() where id = q.open_id and status = 'mgr'; end if;
  return jsonb_build_object('ok', true);
end $f$;

/* 我可以上：先按的先排上；工時要注意的才等店長核准 */
create or replace function public.staff_shift_take_tx(p_open uuid) returns jsonb language plpgsql security definer set search_path to 'public' as $f$
declare v_org uuid := public.current_org_id(); me record; o staff_shift_open; c jsonb;
begin
  select * into me from public.current_staff();
  if not found then return jsonb_build_object('ok', false, 'reason', 'not_staff', 'message', '只有 MIGI 員工可以接班'); end if;
  select * into o from staff_shift_open where id = p_open and org_id = v_org;
  if o.id is null then return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這一班'); end if;
  perform pg_advisory_xact_lock(hashtext('swap' || o.store_id::text));
  select * into o from staff_shift_open where id = p_open for update;
  if o.taken_by = me.staff_id then return jsonb_build_object('ok', false, 'reason', 'mine', 'message', '你已接下這一班'); end if;
  if o.status in ('done', 'mgr') then return jsonb_build_object('ok', false, 'reason', 'late', 'message', '這一班已有人接'); end if;
  if o.status = 'closed' or not public._open_live(o) then return jsonb_build_object('ok', false, 'reason', 'gone', 'message', '這一班已停止開放'); end if;
  if me.staff_id = any (o.deny_ids) or exists (select 1 from staff_fixed_hours where staff_id = me.staff_id)
     or not exists (select 1 from public._roster_people(v_org, o.store_id, o.work_on - 30, o.work_on + 30) r where r.staff_id = me.staff_id and not r.gone)
     then return jsonb_build_object('ok', false, 'reason', 'cannot', 'message', '你不能接這一班，請跟店長說'); end if;
  if public._staff_key(v_org, o.store_id, me.staff_id, me.staff_id) is null then return jsonb_build_object('ok', false, 'reason', 'not_linked', 'message', '還沒有把你跟班表對起來，請跟店長說一聲'); end if;
  c := public._shift_check(v_org, me.staff_id, o.work_on, public._min_of(o.start_at), public._min_of(o.end_at));
  if c ? 'no' then return jsonb_build_object('ok', false, 'reason', 'cannot', 'message', '你' || (c->>'no') || '，無法接這一班'); end if;
  if c ? 'warn' then
    update staff_shift_open set status = 'mgr', updated_at = now() where id = o.id;
    insert into staff_shift_asks (org_id, store_id, kind, open_id, work_on, start_at, end_at, by_id, warn, status) values (v_org, o.store_id, 'open', o.id, o.work_on, o.start_at, o.end_at, me.staff_id, me.name || '：' || (c->>'warn'), 'mgr');
    return jsonb_build_object('ok', true, 'st', 'mgr');
  end if;
  perform public._open_give(o.id, me.staff_id, me.staff_id);
  return jsonb_build_object('ok', true, 'st', 'done');
end $f$;

/* 下個月不能上的日子：整份送出；空的＝每天都可以上 */
create or replace function public.staff_off_save_tx(p_month text, p_days jsonb) returns jsonb language plpgsql security definer set search_path to 'public' as $f$
declare v_org uuid := public.current_org_id(); me record; v_m date; v_store uuid; v_nm text; x jsonb; v_d date; v_a int; v_b int;
begin
  select * into me from public.current_staff();
  if not found then return jsonb_build_object('ok', false, 'reason', 'not_staff', 'message', '只有 MIGI 員工可以填'); end if;
  if coalesce(p_month, '') !~ '^20\d\d-(0[1-9]|1[0-2])$' or jsonb_typeof(p_days) is distinct from 'array' or jsonb_array_length(p_days) > 31 then return jsonb_build_object('ok', false, 'reason', 'bad', 'message', '月份或日期不對'); end if;
  v_m := (p_month || '-01')::date;
  if v_m <> (date_trunc('month', now() at time zone 'Asia/Taipei') + interval '1 month')::date then return jsonb_build_object('ok', false, 'reason', 'bad_month', 'message', '只能填下個月，請重新整理'); end if;
  v_store := public._staff_home(v_org, me.staff_id, me.store_id);
  if v_store is null then return jsonb_build_object('ok', false, 'reason', 'no_store', 'message', '不知道你是哪一間店，請跟店長說'); end if;
  if public._month_pub(v_store, v_m) then return jsonb_build_object('ok', false, 'reason', 'published', 'message', '班表已經公布了，要改請用換班'); end if;
  v_nm := public._staff_key(v_org, v_store, me.staff_id, me.staff_id);
  if v_nm is null then return jsonb_build_object('ok', false, 'reason', 'not_linked', 'message', '還沒有把你跟班表對起來，請跟店長說一聲'); end if;
  begin
    delete from staff_day_off where org_id = v_org and staff_name = any (public._staff_names(v_org, me.staff_id)) and day >= v_m and day < (v_m + interval '1 month')::date;
    for x in select * from jsonb_array_elements(p_days) loop
      v_d := (x->>'d')::date; v_a := (x->>'a')::int; v_b := (x->>'b')::int;
      if v_d is null or date_trunc('month', v_d)::date <> v_m then raise exception using errcode = 'MG001'; end if;
      insert into staff_day_off (org_id, store_id, staff_name, day, from_min, to_min, created_by_staff_id) values (v_org, v_store, v_nm, v_d, v_a, v_b, me.staff_id);
    end loop;
  exception when others then return jsonb_build_object('ok', false, 'reason', 'bad', 'message', '有一天的時間不對，請再看一次');
  end;
  insert into staff_off_fills (staff_id, month, org_id) values (me.staff_id, v_m, v_org) on conflict (staff_id, month) do update set at = now();
  return jsonb_build_object('ok', true, 'n', jsonb_array_length(p_days));
end $f$;

/* ── ④ 後台 ─────────────────────────────────────────── */
/* 核准或不核准：總部、執行長、這間店的店長；店長自己的要別人核准 */
create or replace function public.admin_swap_judge_tx(p_ask uuid, p_ok boolean) returns jsonb language plpgsql security definer set search_path to 'public' as $f$
declare v_org uuid := public.current_org_id(); me record; q staff_shift_asks; c jsonb;
begin
  select * into q from staff_shift_asks where id = p_ask and org_id = v_org;
  if q.id is null then return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這個換班'); end if;
  if not coalesce(public.can('hr.write') or public._roster_mgr(q.store_id), false) then return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部、執行長和這間店的店長可以核准'); end if;
  select * into me from public.current_staff();
  if me.role = 'manager' and me.staff_id in (q.from_id, q.by_id) then return jsonb_build_object('ok', false, 'reason', 'self', 'message', '自己的換班要請總部或執行長核准'); end if;
  perform pg_advisory_xact_lock(hashtext('swap' || q.store_id::text));
  select * into q from staff_shift_asks where id = p_ask for update;
  if q.status <> 'mgr' then return jsonb_build_object('ok', false, 'reason', 'gone', 'message', '這件事已經處理過了'); end if;
  if not public._ask_live(q) then
    update staff_shift_asks set status = 'old', updated_at = now(), answered_by = me.staff_id where id = q.id;
    if q.kind = 'open' then update staff_shift_open set status = 'closed', updated_at = now() where id = q.open_id and status = 'mgr'; end if;
    return jsonb_build_object('ok', false, 'reason', 'changed', 'message', '這一班已異動或已開始，申請已失效');
  end if;
  if not coalesce(p_ok, false) then
    update staff_shift_asks set status = 'deny', answered_by = me.staff_id, updated_at = now() where id = q.id;
    if q.kind = 'open' then update staff_shift_open set status = 'open', deny_ids = deny_ids || q.by_id, updated_at = now() where id = q.open_id; end if;
    return jsonb_build_object('ok', true);
  end if;
  if q.kind = 'open' then c := public._shift_check(v_org, q.by_id, q.work_on, public._min_of(q.start_at), public._min_of(q.end_at)) || jsonb_build_object('side', 'to');
  else c := public._swap_check(v_org, q.from_id, q.shift_id, q.work_on, public._min_of(q.start_at), public._min_of(q.end_at), q.by_id, q.back_id, q.back_on, public._min_of(q.back_start), public._min_of(q.back_end)); end if;
  if c ? 'no' then return jsonb_build_object('ok', false, 'reason', 'cannot', 'message', (select name from staff where id = case when c->>'side' = 'from' then q.from_id else q.by_id end) || (c->>'no')); end if;
  if q.kind = 'open' then perform public._open_give(q.open_id, q.by_id, me.staff_id);
  else
    perform public._shift_give(v_org, q.shift_id, q.by_id, me.staff_id);
    if q.back_id is not null then perform public._shift_give(v_org, q.back_id, q.from_id, me.staff_id); end if;
  end if;
  update staff_shift_asks set status = 'done', answered_by = me.staff_id, updated_at = now() where id = q.id;
  return jsonb_build_object('ok', true);
end $f$;

create or replace function public.admin_shift_open_tx(p_store uuid, p_day date, p_a int, p_b int) returns jsonb language plpgsql security definer set search_path to 'public' as $f$
declare v_org uuid := public.current_org_id(); v_by uuid; v_id uuid; v_s time; v_e time;
begin
  if not coalesce(public.can('hr.write') or public._roster_mgr(p_store), false) then return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部、執行長和這間店的店長可以開放'); end if;
  if p_day is null or p_a is null or p_b is null or p_a not between 0 and 1439 or p_b not between 0 and 1439 or p_a = p_b or not exists (select 1 from stores where id = p_store and org_id = v_org) then return jsonb_build_object('ok', false, 'reason', 'bad', 'message', '時間不對'); end if;
  v_s := public._sh_time(p_a); v_e := public._sh_time(p_b);
  if public._sh_begin(p_day, v_s) <= now() then return jsonb_build_object('ok', false, 'reason', 'past', 'message', '這個時間已經過了'); end if;
  if public._sh_len(p_a, p_b) > 720 then return jsonb_build_object('ok', false, 'reason', 'long', 'message', '一個人最多上 12 小時，請分成兩班再開放'); end if;
  if not public._month_pub(p_store, date_trunc('month', p_day)::date) then return jsonb_build_object('ok', false, 'reason', 'not_pub', 'message', '先發布這個月的班表，再開放給大家接'); end if;
  perform pg_advisory_xact_lock(hashtext('swap' || p_store::text));
  if exists (select 1 from staff_shift_open o where o.store_id = p_store and o.status in ('open', 'mgr') and o.work_on = p_day and o.start_at = v_s and public._open_live(o)) then return jsonb_build_object('ok', false, 'reason', 'dup', 'message', '這一段已經在找人了'); end if;
  select staff_id into v_by from public.current_staff();
  insert into staff_shift_open (org_id, store_id, work_on, start_at, end_at, base, opened_by) values (v_org, p_store, p_day, v_s, v_e, public._shift_heads(p_store, p_day, v_s, v_e), v_by) returning id into v_id;
  return jsonb_build_object('ok', true, 'id', v_id);
end $f$;

create or replace function public.admin_shift_close_tx(p_open uuid) returns jsonb language plpgsql security definer set search_path to 'public' as $f$
declare o staff_shift_open;
begin
  select * into o from staff_shift_open where id = p_open and org_id = public.current_org_id();
  if o.id is null then return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這一班'); end if;
  if not coalesce(public.can('hr.write') or public._roster_mgr(o.store_id), false) then return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部、執行長和這間店的店長可以改'); end if;
  perform pg_advisory_xact_lock(hashtext('swap' || o.store_id::text));
  update staff_shift_open set status = 'closed', updated_at = now() where id = o.id and status in ('open', 'mgr');
  if not found then return jsonb_build_object('ok', false, 'reason', 'gone', 'message', '已經有人接了，請重新整理'); end if;
  update staff_shift_asks set status = 'old', updated_at = now() where open_id = o.id and status = 'mgr';
  return jsonb_build_object('ok', true);
end $f$;

create or replace function public.admin_roster_dates_tx(p_store uuid, p_due int, p_pub int) returns jsonb language plpgsql security definer set search_path to 'public' as $f$
declare v_org uuid := public.current_org_id(); v_by uuid;
begin
  if not coalesce(public.can('hr.write') or public._roster_mgr(p_store), false) then return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部、執行長和這間店的店長可以改'); end if;
  if not exists (select 1 from stores where id = p_store and org_id = v_org) then return jsonb_build_object('ok', false, 'reason', 'no_store', 'message', '找不到這間門市'); end if;
  if p_due is null or p_pub is null or p_due not between 1 and 28 or p_pub not between 1 and 28 or p_pub < p_due then return jsonb_build_object('ok', false, 'reason', 'bad', 'message', '公布班表要在填好之後'); end if;
  select staff_id into v_by from public.current_staff();
  insert into staff_roster_need (store_id, org_id, from_min, to_min, off_due_day, pub_day, updated_by_staff_id) values (p_store, v_org, 660, 300, p_due, p_pub, v_by)
  on conflict (store_id) do update set off_due_day = excluded.off_due_day, pub_day = excluded.pub_day, updated_by_staff_id = v_by, updated_at = now();
  return jsonb_build_object('ok', true);
end $f$;

/* 店長替人標整天不能上：原本只有幾個小時的會變成整天 */
create or replace function public.admin_roster_off_tx(p_store uuid, p_who text, p_day date, p_on boolean) returns jsonb language plpgsql security definer set search_path to 'public' as $f$
declare v_org uuid := public.current_org_id(); v_by uuid; v_nm text;
begin
  if not coalesce(public.can('hr.write') or public._roster_mgr(p_store), false) then return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部、執行長和這間店的店長可以排班'); end if;
  if not exists (select 1 from stores where id = p_store and org_id = v_org) or p_day is null then return jsonb_build_object('ok', false, 'reason', 'bad', 'message', '找不到這間門市或日期'); end if;
  select staff_id into v_by from public.current_staff();
  v_nm := public._roster_name(v_org, p_store, btrim(p_who), v_by);
  if v_nm is null then return jsonb_build_object('ok', false, 'reason', 'bad_who', 'message', '找不到這位員工，請先到「員工管理」建立人事資料'); end if;
  if p_on then
    insert into staff_day_off (org_id, store_id, staff_name, day, created_by_staff_id) values (v_org, p_store, v_nm, p_day, v_by)
    on conflict (store_id, staff_name, day) do update set from_min = null, to_min = null, created_by_staff_id = v_by;
  else   -- 他可能有好幾種寫法、也可能填在別間店，一起拿掉
    delete from staff_day_off f where f.org_id = v_org and f.day = p_day and (f.staff_name = v_nm or exists (
      select 1 from staff_match_names x join staff_match_names y on y.staff_id = x.staff_id and y.org_id = x.org_id where x.org_id = v_org and x.staff_name = v_nm and y.staff_name = f.staff_name));
  end if;
  return jsonb_build_object('ok', true);
end $f$;

/* 班表：多回 等你核准的、正在找人的、不能上的填了沒、幾個人看過、薪水大約（只有看得到薪資的人才有） */
create or replace function public.admin_roster_tx(p_store uuid, p_month text) returns jsonb language plpgsql stable security definer set search_path to 'public' as $f$
declare v_org uuid := public.current_org_id(); v_m date; v_from date; v_to date; v_end date; v_today date := (now() at time zone 'Asia/Taipei')::date; v_set staff_roster_need; v_pub timestamptz; v_live boolean; me record;
begin
  if not coalesce(public.can('hr.read') or public._roster_mgr(p_store), false) then return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部、執行長和這間店的店長看得到班表'); end if;
  if p_month !~ '^20\d\d-(0[1-9]|1[0-2])$' then return jsonb_build_object('ok', false, 'reason', 'bad_month', 'message', '月份不對'); end if;
  if not exists (select 1 from stores where id = p_store and org_id = v_org) then return jsonb_build_object('ok', false, 'reason', 'no_store', 'message', '找不到這間門市'); end if;
  v_m := (p_month || '-01')::date; v_end := (v_m + interval '1 month - 1 day')::date;
  v_from := (v_m - interval '1 month')::date; v_to := v_end + 7; v_live := public._month_pub(p_store, v_m);
  select * into v_set from staff_roster_need where store_id = p_store;
  select * into me from public.current_staff();
  select max(at) into v_pub from staff_shift_log where store_id = p_store and action = 'publish' and after->>'month' = p_month;
  return (
    with pp as (select * from public._roster_people(v_org, p_store, v_from, v_to)),
    nm as (select unnest(aka) as nm, key from pp),
    ms as (select coalesce(nm.key, s.staff_name) as key, s.work_on, public._sh_len(public._min_of(s.start_at), public._min_of(s.end_at)) as m from staff_shifts s left join nm on nm.nm = s.staff_name where s.store_id = p_store and s.work_on between v_m and v_end),
    wg as (select ms.key, ms.m, w.pay_type, w.amount, row_number() over (partition by ms.key order by ms.work_on) as k from ms left join pp on pp.key = ms.key left join lateral public._staff_wage_on(pp.staff_id, ms.work_on) w on true),
    crew as (select distinct pp.key, pp.name, pp.staff_id from pp join ms on ms.key = pp.key where pp.staff_id is not null)
    select jsonb_build_object('ok', true, 'month', p_month,
      'people', coalesce((select jsonb_agg(jsonb_build_object('key', key, 'name', name, 'staff_id', staff_id, 'gone', gone) order by gone, name) from pp), '[]'::jsonb),
      'shifts', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'who', coalesce(nm.key, s.staff_name), 'd', s.work_on, 'a', public._min_of(s.start_at), 'b', public._min_of(s.end_at)) order by s.work_on, s.start_at)
                            from staff_shifts s left join nm on nm.nm = s.staff_name where s.store_id = p_store and s.work_on between v_from and v_to), '[]'::jsonb),
      'drafts', coalesce((select jsonb_agg(x) from public._roster_drafts(p_store, v_m, v_end) x), '[]'::jsonb),
      'times',  coalesce((select jsonb_agg(jsonb_build_array(a, b, n)) from (select public._min_of(start_at) a, public._min_of(end_at) b, count(*) n from staff_shifts
                            where store_id = p_store and work_on > least(v_m, v_today) - 90 group by 1, 2 having count(*) > 1 order by 3 desc limit 8) z), '[]'::jsonb),
      'off',    coalesce((select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('who', nm.key, 'd', o.day, 'a', o.from_min, 'b', o.to_min))) from staff_day_off o join nm on nm.nm = o.staff_name
                            where o.org_id = v_org and o.day between v_m - 1 and v_end + 1), '[]'::jsonb),
      'holidays', coalesce((select jsonb_agg(jsonb_build_array(day, name) order by day) from tw_holidays where day between v_m and v_end), '[]'::jsonb),
      'no_holidays', not exists (select 1 from tw_holidays where extract(year from day) = extract(year from v_m)),
      'need',   coalesce((select jsonb_build_array(from_min, to_min) from staff_roster_need where store_id = p_store), '[660, 300]'::jsonb),
      'today',  v_today, 'live', v_live,
      'published_at', (select max(pub_at) from staff_shifts_pub where store_id = p_store and work_on between v_m and v_end and pub_by is not null),
      'dates',  jsonb_build_array(coalesce(v_set.off_due_day, 20), coalesce(v_set.pub_day, 25)),
      'asks',   coalesce((select jsonb_agg(public._ask_json(q) || jsonb_build_object('self', me.role = 'manager' and me.staff_id in (q.from_id, q.by_id)) order by q.work_on, q.start_at)
                            from staff_shift_asks q where q.store_id = p_store and q.status = 'mgr' and public._ask_live(q)), '[]'::jsonb),
      'open',   coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'd', o.work_on, 'a', public._min_of(o.start_at), 'b', public._min_of(o.end_at), 'st', o.status) order by o.work_on, o.start_at)
                            from staff_shift_open o where o.store_id = p_store and o.status in ('open', 'mgr') and o.work_on between v_m and v_end and public._open_live(o)), '[]'::jsonb),
      'fill',   case when v_live or v_m <> (date_trunc('month', v_today) + interval '1 month')::date then null else
                  (select jsonb_build_object('due', (v_m - interval '1 month')::date + coalesce(v_set.off_due_day, 20) - 1,
                     'done', coalesce(jsonb_agg(pp.name order by pp.name) filter (where f.staff_id is not null), '[]'::jsonb), 'wait', coalesce(jsonb_agg(pp.name order by pp.name) filter (where f.staff_id is null), '[]'::jsonb))
                     from pp join staff s on s.id = pp.staff_id and s.role <> 'owner' left join staff_off_fills f on f.staff_id = pp.staff_id and f.month = v_m where not pp.gone having count(*) > 0) end,
      'seen',   case when v_pub is null then null else
                  (select jsonb_build_object('n', count(*) filter (where z.at >= v_pub), 'of', count(*), 'wait', coalesce(jsonb_agg(c.name order by c.name) filter (where z.at is null or z.at < v_pub), '[]'::jsonb))
                     from crew c left join staff_roster_seen z on z.staff_id = c.staff_id and z.store_id = p_store and z.month = v_m having count(*) > 0) end,
      'cost',   case when coalesce(public.can('hr.read'), false) then
                  (select jsonb_build_object('sum', round(coalesce(sum(case when wg.pay_type = 'hourly' then wg.m * wg.amount / 60.0 when wg.pay_type = 'monthly' and wg.k = 1 then wg.amount end), 0)), 'miss', count(distinct wg.key) filter (where wg.amount is null))
                     from wg having count(wg.amount) > 0) end));
end $f$;

/* 總部的人：固定上班時間 */
create or replace function public.admin_fixed_tx(p_store uuid, p_month text) returns jsonb language plpgsql stable security definer set search_path to 'public' as $f$
declare v_org uuid := public.current_org_id(); v_m date;
begin
  if not coalesce(public.can('hr.read'), false) then return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長看得到'); end if;
  if coalesce(p_month, '') !~ '^20\d\d-(0[1-9]|1[0-2])$' then return jsonb_build_object('ok', false, 'reason', 'bad_month', 'message', '月份不對'); end if;
  v_m := (p_month || '-01')::date;
  return jsonb_build_object('ok', true, 'today', (now() at time zone 'Asia/Taipei')::date,
    'holidays', coalesce((select jsonb_agg(jsonb_build_array(day, name) order by day) from tw_holidays where day >= v_m and day < (v_m + interval '1 month')::date), '[]'::jsonb),
    'rows', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'days', h.days, 'a', h.start_min, 'b', h.end_min, 'r', h.rest_min, 'from', h.from_day) order by s.name)
                        from staff s left join staff_hr r on r.staff_id = s.id left join lateral (select f.* from staff_fixed_hours f where f.staff_id = s.id order by f.from_day desc limit 1) h on true
                       where s.org_id = v_org and s.store_id = p_store and s.deleted_at is null and (r.left_on is null or r.left_on >= (now() at time zone 'Asia/Taipei')::date)), '[]'::jsonb));
end $f$;

create or replace function public.admin_fixed_save_tx(p_staff uuid, p_days int[], p_a int, p_b int, p_rest int) returns jsonb language plpgsql security definer set search_path to 'public' as $f$
declare v_org uuid := public.current_org_id(); v_by uuid; v_store uuid; v_today date := (now() at time zone 'Asia/Taipei')::date; v_from date; old staff_fixed_hours; nw staff_fixed_hours;
begin
  if not coalesce(public.can('hr.write'), false) then return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長可以改'); end if;
  select s.store_id into v_store from staff s join stores st on st.id = s.store_id where s.id = p_staff and s.org_id = v_org and s.deleted_at is null and st.store_type = '總部';
  if v_store is null then return jsonb_build_object('ok', false, 'reason', 'not_hq', 'message', '固定時間只給總部的人用，門市的人請排班'); end if;
  if p_days is null or cardinality(p_days) = 0 or not (p_days <@ array[0, 1, 2, 3, 4, 5, 6]) or p_a is null or p_b is null or p_a not between 0 and 1439 or p_b not between 0 and 1439 or p_a = p_b or coalesce(p_rest, -1) not between 0 and 180
     or public._sh_len(p_a, p_b) - p_rest not between 30 and 720 then return jsonb_build_object('ok', false, 'reason', 'bad', 'message', '星期或時間不對'); end if;
  select staff_id into v_by from public.current_staff();
  select * into old from staff_fixed_hours where staff_id = p_staff order by from_day desc limit 1 for update;
  v_from := case when old.staff_id is null then v_today else greatest(old.from_day, v_today + 1) end;      -- 第一次設定今天就算；之後改的從明天開始，已經過去的不動
  insert into staff_fixed_hours (staff_id, from_day, org_id, store_id, days, start_min, end_min, rest_min, updated_by_staff_id) values (p_staff, v_from, v_org, v_store, (select array_agg(distinct x order by x) from unnest(p_days) x), p_a, p_b, p_rest, v_by)
  on conflict (staff_id, from_day) do update set days = excluded.days, start_min = excluded.start_min, end_min = excluded.end_min, rest_min = excluded.rest_min, store_id = excluded.store_id, updated_by_staff_id = v_by, updated_at = now() returning * into nw;
  insert into staff_shift_log (org_id, store_id, action, before, after, by_staff_id) values (v_org, v_store, 'edit', case when old.staff_id is null then null else to_jsonb(old) end, to_jsonb(nw), v_by);
  return jsonb_build_object('ok', true, 'from', v_from);
end $f$;

/* ── ⑤ 既有函式各改一句（找不到要改的那句就整份不算）────────── */
do $$
declare d text; r record; v_old text; v_new text;
begin
  -- 出勤頁：總部的固定時間也要能比遲到早退
  select pg_get_functiondef('public.admin_clock_tx(uuid,text)'::regprocedure) into d;
  if d !~ '_fixed_shifts' then
    v_old := 'where p.store_id = p_store and p.work_on between v_from and v_to), ''[]''::jsonb),';
    v_new := 'where p.store_id = p_store and p.work_on between v_from and v_to), ''[]''::jsonb) || coalesce((select jsonb_agg(jsonb_build_object(''who'', pp.key, ''d'', f.d, ''a'', f.a, ''b'', f.b)) from public._fixed_shifts(v_org, v_from, v_to) f join pp on pp.staff_id = f.staff_id where f.store_id = p_store), ''[]''::jsonb),';
    if position(v_old in d) = 0 then raise exception '🔴 admin_clock_tx 沒找到要改的那一句，整份不算'; end if;
    execute replace(d, v_old, v_new);
  end if;
  -- 新增員工：可以選「MIGI 總部」
  select pg_get_functiondef('public.admin_hr_create_tx(jsonb)'::regprocedure) into d;
  if d !~ '總部'' or not' then
    v_old := 'and not coalesce(is_virtual, false))';
    if position(v_old in d) = 0 then raise exception '🔴 admin_hr_create_tx 沒找到要改的那一句，整份不算'; end if;
    execute replace(d, v_old, 'and (store_type = ''總部'' or not coalesce(is_virtual, false)))');
  end if;
  -- 頁名改「員工管理」：提示裡的頁名一起改
  for r in select p.oid from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f' and pg_get_functiondef(p.oid) like '%店員管理%' loop
    execute replace(pg_get_functiondef(r.oid), '店員管理', '員工管理');
  end loop;
end $$;

/* ── ⑥ 授權：只有這幾支給登入的人，其他前端叫不到 ─────────── */
grant execute on function public.staff_my_shifts_tx(), public.staff_swap_tx(), public.staff_swap_options_tx(uuid), public.staff_swap_ask_tx(uuid, text, uuid[], uuid, text), public.staff_swap_answer_tx(uuid, boolean),
  public.staff_swap_cancel_tx(uuid), public.staff_shift_take_tx(uuid), public.staff_off_save_tx(text, jsonb), public.admin_swap_judge_tx(uuid, boolean), public.admin_shift_open_tx(uuid, date, int, int), public.admin_shift_close_tx(uuid),
  public.admin_roster_dates_tx(uuid, int, int), public.admin_roster_off_tx(uuid, text, date, boolean), public.admin_roster_tx(uuid, text), public.admin_fixed_tx(uuid, text), public.admin_fixed_save_tx(uuid, int[], int, int, int) to authenticated;

/* ── 驗證 ───────────────────────────────────────────── */
with f(nm) as (values ('staff_my_shifts_tx'), ('staff_swap_tx'), ('staff_swap_options_tx'), ('staff_swap_ask_tx'), ('staff_swap_answer_tx'), ('staff_swap_cancel_tx'), ('staff_shift_take_tx'), ('staff_off_save_tx'),
  ('admin_swap_judge_tx'), ('admin_shift_open_tx'), ('admin_shift_close_tx'), ('admin_roster_dates_tx'), ('admin_roster_off_tx'), ('admin_roster_tx'), ('admin_fixed_tx'), ('admin_fixed_save_tx')),
g(nm) as (values ('_staff_names'), ('_staff_key'), ('_staff_home'), ('_month_pub'), ('_staff_shifts_all'), ('_shift_issues'), ('_shift_check'), ('_swap_check'), ('_shift_same'), ('_shift_heads'), ('_open_live'), ('_ask_live'), ('_ask_json'), ('_shift_give'), ('_open_give'), ('_fixed_shifts'), ('_clock_shifts')),
p as (select p.oid, p.proname::text as nm, p.prosecdef from pg_proc p where p.pronamespace = 'public'::regnamespace)
select '① 給員工與後台用的 16 支都在，各一個版本，登入的人叫得動、沒登入叫不動' as 項目,
       case when (select count(*) from p join f using (nm) where prosecdef and has_function_privilege('authenticated', oid, 'execute') and not has_function_privilege('anon', oid, 'execute')) = 16
             and (select count(*) from p join f using (nm)) = 16 then '✅' else '🔴 ' || (select string_agg(f.nm, '、') from f where (select count(*) from p where p.nm = f.nm and has_function_privilege('authenticated', oid, 'execute') and not has_function_privilege('anon', oid, 'execute')) <> 1) end as 結果
union all select '② 內部用的 17 支前端叫不到', case when (select count(*) from p join g using (nm) where not has_function_privilege('authenticated', oid, 'execute') and not has_function_privilege('anon', oid, 'execute')) = 17 then '✅' else '🔴 ' || (select string_agg(g.nm, '、') from g left join p using (nm) where p.oid is null or has_function_privilege('authenticated', p.oid, 'execute')) end
union all select '③ 五張新表都鎖著（前端直接讀不到）', case when (select count(*) from pg_class c where c.relnamespace = 'public'::regnamespace and c.relname in ('staff_off_fills', 'staff_roster_seen', 'staff_shift_open', 'staff_shift_asks', 'staff_fixed_hours') and c.relrowsecurity
        and not has_table_privilege('authenticated', c.oid, 'select') and not has_table_privilege('anon', c.oid, 'select')) = 5 then '✅' else '🔴' end
union all select '④ 出勤與新增員工兩支改到了，提示裡沒有「店員管理」', case when pg_get_functiondef('public.admin_clock_tx(uuid,text)'::regprocedure) ~ '_fixed_shifts' and pg_get_functiondef('public.admin_hr_create_tx(jsonb)'::regprocedure) ~ 'store_type = ''總部'''
        and not exists (select 1 from pg_proc q where q.pronamespace = 'public'::regnamespace and q.prokind = 'f' and pg_get_functiondef(q.oid) like '%店員管理%') then '✅' else '🔴' end;
