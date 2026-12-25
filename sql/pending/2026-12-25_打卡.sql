/* ============================================================
   打卡與出勤（人事第 1 批）：店員手機打卡（hq.migi.tw/?me）＋ 後台「人事 › 排班與打卡 › 出勤」
   2026-12-25 · 使用者：「限制連到店裡的 WiFi 才能打卡」

   怎麼知道人在店裡：手機連著店裡的 WiFi，對外的網路位址就是店裡那一條。後台按一下「把現在這條設成店裡的」就好。
     · 位址只讀 cf-connecting-ip：Cloudflare 自己填的，前端偽造會被它擋掉（12-25 實測回 403）
       ⚠ 不要改讀 x-forwarded-for 之類的，那些可以偽造
     · 位址換掉時（網路公司會換）：24 小時內兩位店員在自己的上班時間、從同一條新的網路打不了卡 ⇒ 後台提醒，按一下換成新的
   時間用資料庫的，不收手機的。打卡只增不刪；改時間一定要寫原因，改之前的留在 staff_clock_log（勞基法第 30 條：記到分鐘、留五年）
   遲到、早退、沒打卡不存欄位，前端拿打卡跟「已發布的班表」比（migi-admin/src/lib/clock.js）
   忘了打下班：下班時間過了 4 小時、或打上班過了 16 小時，就當作忘了；照樣能打下一班的卡，忘的那一筆由本人申請補打
   誰能看、能改：總部、執行長、那間店的店長（_roster_mgr，同排班）。店長不能改也不能核准自己的
   ============================================================ */

create table if not exists public.staff_clock (
  id         uuid primary key default gen_random_uuid(),
  org_id     uuid not null references public.orgs(id),
  store_id   uuid not null references public.stores(id),
  staff_id   uuid not null references public.staff(id),
  in_at      timestamptz not null,
  out_at     timestamptz,
  in_src     text not null default 'wifi' check (in_src in ('wifi', 'fix', 'admin')),
  out_src    text check (out_src in ('wifi', 'fix', 'admin')),
  in_ip      text,
  out_ip     text,
  note       text,
  created_at timestamptz not null default now(),
  check (out_at is null or out_at > in_at)
);
create index if not exists ix_staff_clock_store on public.staff_clock (store_id, in_at);
create index if not exists ix_staff_clock_staff on public.staff_clock (staff_id, in_at desc);
comment on table public.staff_clock is '店員打卡：一次上班一列。src wifi 店裡網路打的／fix 本人申請、核准的／admin 後台填的。不能刪';

/* 改過什麼（只增不改）：clock_id 空的是改設定 */
create table if not exists public.staff_clock_log (
  id          bigint generated always as identity primary key,
  org_id      uuid not null references public.orgs(id),
  store_id    uuid not null references public.stores(id),
  clock_id    uuid references public.staff_clock(id),
  what        text not null,
  why         text,
  before      jsonb,
  after       jsonb,
  by_staff_id uuid references public.staff(id),
  at          timestamptz not null default now()
);
create index if not exists ix_staff_clock_log on public.staff_clock_log (clock_id);

/* 店員申請補打：wait 等核准／ok 核准／no 退回／old 本人又送了一次，這筆不算 */
create table if not exists public.staff_clock_reqs (
  id          uuid primary key default gen_random_uuid(),
  org_id      uuid not null references public.orgs(id),
  store_id    uuid not null references public.stores(id),
  staff_id    uuid not null references public.staff(id),
  clock_id    uuid references public.staff_clock(id),
  in_at       timestamptz not null,
  out_at      timestamptz not null,
  why         text not null,
  status      text not null default 'wait' check (status in ('wait', 'ok', 'no', 'old')),
  note        text,
  created_at  timestamptz not null default now(),
  answered_by uuid references public.staff(id),
  answered_at timestamptz,
  check (out_at > in_at)
);
create index if not exists ix_staff_clock_reqs on public.staff_clock_reqs (store_id, status);

/* 那一班真的沒來（不是忘了打卡） */
create table if not exists public.staff_clock_absent (
  store_id    uuid not null references public.stores(id),
  staff_id    uuid not null references public.staff(id),
  day         date not null,
  start_min   int not null check (start_min between 0 and 1439),
  org_id      uuid not null references public.orgs(id),
  by_staff_id uuid references public.staff(id),
  at          timestamptz not null default now(),
  primary key (store_id, staff_id, day, start_min)
);

create table if not exists public.staff_clock_sets (
  store_id   uuid primary key references public.stores(id),
  org_id     uuid not null references public.orgs(id),
  nets       text[] not null default '{}',             -- 店裡的網路位址
  wifi       text,                                     -- WiFi 名稱，只是告訴店員要連哪一個
  early_min  int not null default 15 check (early_min between 0 and 120),   -- 0 ＝ 不限制
  late_min   int not null default 5 check (late_min between 1 and 60),
  from_day   date,                                     -- 從哪一天起比對班表（第一次設好網路的隔天）
  updated_by_staff_id uuid references public.staff(id),
  updated_at timestamptz not null default now()
);

/* 上班時間打不了卡的紀錄：只用來發現「店裡的網路換了」，留 30 天 */
create table if not exists public.staff_clock_tries (
  id       bigint generated always as identity primary key,
  org_id   uuid not null references public.orgs(id),
  store_id uuid not null references public.stores(id),
  staff_id uuid not null references public.staff(id),
  ip       text not null,
  at       timestamptz not null default now()
);
create index if not exists ix_staff_clock_tries on public.staff_clock_tries (store_id, at);

alter table public.staff_clock        enable row level security;
alter table public.staff_clock_log    enable row level security;
alter table public.staff_clock_reqs   enable row level security;
alter table public.staff_clock_absent enable row level security;
alter table public.staff_clock_sets   enable row level security;
alter table public.staff_clock_tries  enable row level security;
revoke all on public.staff_clock, public.staff_clock_log, public.staff_clock_reqs, public.staff_clock_absent, public.staff_clock_sets, public.staff_clock_tries from public, anon, authenticated;

create or replace function public._clock_keep() returns trigger language plpgsql set search_path to 'public'
as $$ begin raise exception '打卡紀錄不能刪除，也不能改掉修改紀錄（要留五年）'; end $$;
drop trigger if exists trg_staff_clock_keep on public.staff_clock;
create trigger trg_staff_clock_keep before delete on public.staff_clock for each row execute function public._clock_keep();
drop trigger if exists trg_staff_clock_log_keep on public.staff_clock_log;
create trigger trg_staff_clock_log_keep before update or delete on public.staff_clock_log for each row execute function public._clock_keep();

/* ── 小工具 ── */
create or replace function public._client_ip() returns text language plpgsql stable set search_path to 'public'
as $$
begin
  return host((nullif(btrim(nullif(current_setting('request.headers', true), '')::json->>'cf-connecting-ip'), ''))::inet);
exception when others then return null;      -- 讀不到就是不能打卡，不要猜
end $$;
comment on function public._client_ip() is '這次連線的對外網路位址。只讀 cf-connecting-ip（Cloudflare 填的，偽造不了）；讀不到回 null';

create or replace function public._clock_str(p timestamptz) returns text language sql stable set search_path to 'public'
as $$ select to_char(p at time zone 'Asia/Taipei', 'YYYY-MM-DD HH24:MI') $$;
create or replace function public._clock_ts(p text) returns timestamptz language plpgsql stable set search_path to 'public'
as $$ begin if p !~ '^\d{4}-\d\d-\d\d \d\d:\d\d$' then return null; end if; return p::timestamp at time zone 'Asia/Taipei'; exception when others then return null; end $$;

/* 某人已發布的班，換成真的時間（跨午夜的下班在隔天） */
create or replace function public._clock_shifts(p_org uuid, p_staff uuid, p_from date, p_to date) returns table (store_id uuid, d date, a int, b int, s timestamptz, e timestamptz)
 language sql stable security definer set search_path to 'public'
as $$
  select p.store_id, p.work_on, public._min_of(p.start_at), public._min_of(p.end_at), (p.work_on + p.start_at) at time zone 'Asia/Taipei',
         (p.work_on + case when p.end_at <= p.start_at then 1 else 0 end + p.end_at) at time zone 'Asia/Taipei'
    from staff_shifts_pub p
   where p.org_id = p_org and p.work_on between p_from and p_to
     and p.staff_name in (select m.staff_name from staff_match_names m where m.org_id = p_org and m.staff_id = p_staff)
$$;

/* 還沒打下班、而且還不算忘了的那一筆（同 clock.js 的 myNow：下班過了 4 小時或打上班過了 16 小時就是忘了） */
create or replace function public._clock_open(p_org uuid, p_staff uuid) returns uuid
 language plpgsql stable security definer set search_path to 'public'
as $$
declare r record; v_e timestamptz; v_n timestamptz; v_d date;
begin
  select id, in_at into r from staff_clock where staff_id = p_staff and out_at is null order by in_at desc limit 1;
  if r.id is null or r.in_at < now() - interval '16 hours' then return null; end if;
  v_d := (r.in_at at time zone 'Asia/Taipei')::date;
  select x.e into v_e from public._clock_shifts(p_org, p_staff, v_d - 1, v_d + 2) x where x.e > r.in_at and x.s <= r.in_at + interval '60 minutes' order by x.s limit 1;
  while v_e is not null loop      -- 接著上的班算一段
    select max(x.e) into v_n from public._clock_shifts(p_org, p_staff, v_d - 1, v_d + 2) x where x.s <= v_e and x.e > v_e;
    exit when v_n is null; v_e := v_n;
  end loop;
  if v_e is not null and now() > v_e + interval '4 hours' then return null; end if;
  return r.id;
end $$;

/* 這條網路是哪一間店的 */
create or replace function public._clock_here(p_org uuid) returns uuid language sql stable security definer set search_path to 'public'
as $$ select store_id from staff_clock_sets where org_id = p_org and public._client_ip() = any (nets) order by updated_at desc limit 1 $$;

/* 補打與後台改時間共用的檢查：回一句話＝不行，null＝可以 */
create or replace function public._clock_bad(p_staff uuid, p_id uuid, p_in timestamptz, p_out timestamptz) returns text
 language plpgsql stable security definer set search_path to 'public'
as $$
begin
  if p_in is null then return '上班時間不對'; end if;
  if p_in > now() or p_out > now() then return '時間不能比現在晚'; end if;
  if p_out <= p_in then return '下班要比上班晚'; end if;
  if p_out - p_in > interval '16 hours' then return '一次超過 16 小時，看一下是不是填錯'; end if;
  if p_out is null and p_in < now() - interval '16 hours' then return '要填下班時間'; end if;
  if exists (select 1 from staff_clock c where c.staff_id = p_staff and c.id is distinct from p_id
              and c.in_at < coalesce(p_out, now()) and coalesce(c.out_at, c.in_at + interval '1 minute') > p_in) then return '跟另一筆打卡的時間重疊了'; end if;
  return null;
end $$;

/* 這間店的人：排班看得到的，加上那段時間在這裡打過卡的（別間店來支援） */
create or replace function public._clock_people(p_org uuid, p_store uuid, p_from date, p_to date) returns table (key text, name text, staff_id uuid, gone boolean)
 language sql stable security definer set search_path to 'public'
as $$
  with p as (select r.key, r.name, r.staff_id, r.gone from public._roster_people(p_org, p_store, p_from, p_to) r)
  select * from p
  union all
  select distinct coalesce((select min(m.staff_name) from staff_match_names m where m.org_id = p_org and m.staff_id = s.id), s.name), s.name, s.id, s.deleted_at is not null
    from staff_clock c join staff s on s.id = c.staff_id
   where c.store_id = p_store and c.in_at >= (p_from::timestamp at time zone 'Asia/Taipei') and c.in_at < ((p_to + 1)::timestamp at time zone 'Asia/Taipei')
     and not exists (select 1 from p where p.staff_id = s.id)
$$;

/* ── 後台 ── */
create or replace function public.admin_clock_tx(p_store uuid, p_month text) returns jsonb
 language plpgsql stable security definer set search_path to 'public'
as $function$
declare v_org uuid := public.current_org_id(); v_m date; v_from date; v_to date; st staff_clock_sets; v_ip text := public._client_ip(); v_hint jsonb;
begin
  if not coalesce(public.can('hr.read') or public._roster_mgr(p_store), false) then return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部、執行長和這間店的店長看得到出勤'); end if;
  if p_month !~ '^20\d\d-(0[1-9]|1[0-2])$' then return jsonb_build_object('ok', false, 'reason', 'bad_month', 'message', '月份不對'); end if;
  if not exists (select 1 from stores where id = p_store and org_id = v_org) then return jsonb_build_object('ok', false, 'reason', 'no_store', 'message', '找不到這間門市'); end if;
  v_m := (p_month || '-01')::date; v_from := v_m - 1; v_to := (v_m + interval '1 month')::date;
  select * into st from staff_clock_sets where store_id = p_store;
  /* 店裡的網路好像換了：24 小時內兩位以上從同一條新的打不了，之後也沒有人從舊的打成功 */
  select jsonb_build_object('names', jsonb_agg(distinct p.key)) into v_hint
    from (select t.ip, max(t.at) as last from staff_clock_tries t where t.store_id = p_store and t.at > now() - interval '24 hours' and not (t.ip = any (coalesce(st.nets, '{}')))
           group by t.ip having count(distinct t.staff_id) > 1 order by max(t.at) desc limit 1) z
    join staff_clock_tries t on t.store_id = p_store and t.ip = z.ip and t.at > now() - interval '24 hours'
    join public._clock_people(v_org, p_store, v_from, v_to) p on p.staff_id = t.staff_id
   where not exists (select 1 from staff_clock c where c.store_id = p_store and ((c.in_src = 'wifi' and c.in_at > z.last) or (c.out_src = 'wifi' and c.out_at > z.last)));
  if v_hint->'names' = 'null'::jsonb then v_hint := null; end if;
  return (
    with pp as (select * from public._clock_people(v_org, p_store, v_from, v_to)),
    nm as (select r.key, unnest(r.aka) as nm from public._roster_people(v_org, p_store, v_from, v_to) r),
    rec as (select c.* from staff_clock c where c.store_id = p_store and c.in_at >= (v_from::timestamp at time zone 'Asia/Taipei') and c.in_at < ((v_to + 1)::timestamp at time zone 'Asia/Taipei'))
    select jsonb_build_object('ok', true, 'month', p_month, 'now', public._clock_str(now()),
      'people', coalesce((select jsonb_agg(jsonb_build_object('key', key, 'name', name, 'staff_id', staff_id, 'gone', gone) order by gone, name) from pp), '[]'::jsonb),
      'shifts', coalesce((select jsonb_agg(jsonb_build_object('who', coalesce(nm.key, p.staff_name), 'd', p.work_on, 'a', public._min_of(p.start_at), 'b', public._min_of(p.end_at)) order by p.work_on, p.start_at)
                            from staff_shifts_pub p left join nm on nm.nm = p.staff_name where p.store_id = p_store and p.work_on between v_from and v_to), '[]'::jsonb),
      'recs', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'who', pp.key, 'in', public._clock_str(c.in_at), 'out', public._clock_str(c.out_at), 'in_src', c.in_src, 'out_src', c.out_src, 'note', c.note,
                            'log', coalesce((select jsonb_agg(jsonb_build_object('at', public._clock_str(l.at), 'by', coalesce(s.name, ''), 'what', l.what, 'why', l.why) order by l.id desc) from staff_clock_log l left join staff s on s.id = l.by_staff_id where l.clock_id = c.id), '[]'::jsonb)) order by c.in_at desc)
                          from rec c join pp on pp.staff_id = c.staff_id), '[]'::jsonb),
      'reqs', coalesce((select jsonb_agg(jsonb_build_object('id', q.id, 'who', pp.key, 'rec', q.clock_id, 'in', public._clock_str(q.in_at), 'out', public._clock_str(q.out_at), 'why', q.why, 'at', public._clock_str(q.created_at)) order by q.created_at)
                          from staff_clock_reqs q join pp on pp.staff_id = q.staff_id
                         where q.store_id = p_store and q.status = 'wait' and q.in_at >= (v_m::timestamp at time zone 'Asia/Taipei') and q.in_at < (v_to::timestamp at time zone 'Asia/Taipei')), '[]'::jsonb),
      'absent', coalesce((select jsonb_agg(jsonb_build_object('who', pp.key, 'd', x.day, 'a', x.start_min)) from staff_clock_absent x join pp on pp.staff_id = x.staff_id where x.store_id = p_store and x.day between v_from and v_to), '[]'::jsonb),
      'set', jsonb_build_object('nets', coalesce(cardinality(st.nets), 0) > 0, 'here', coalesce(v_ip = any (st.nets), false), 'wifi', st.wifi, 'early', coalesce(st.early_min, 15), 'late', coalesce(st.late_min, 5), 'from', st.from_day),
      'hint', v_hint));
end $function$;

/* 補一筆（p_id 空、給 p_who）或改時間。原因必填 */
create or replace function public.admin_clock_save_tx(p_store uuid, p_id uuid, p_who text, p_in text, p_out text, p_why text) returns jsonb
 language plpgsql security definer set search_path to 'public'
as $function$
declare v_org uuid := public.current_org_id(); me record; old staff_clock; nw staff_clock; v_staff uuid; v_in timestamptz := public._clock_ts(p_in); v_out timestamptz := public._clock_ts(p_out); v_bad text; v_why text := left(btrim(coalesce(p_why, '')), 60); v_today date := (now() at time zone 'Asia/Taipei')::date;
begin
  if not coalesce(public.can('hr.write') or public._roster_mgr(p_store), false) then return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部、執行長和這間店的店長可以改打卡'); end if;
  if not exists (select 1 from stores where id = p_store and org_id = v_org) then return jsonb_build_object('ok', false, 'reason', 'no_store', 'message', '找不到這間門市'); end if;
  if v_why = '' then return jsonb_build_object('ok', false, 'reason', 'need_why', 'message', '寫一下原因，之後查得到為什麼改'); end if;
  if coalesce(p_out, '') <> '' and v_out is null then return jsonb_build_object('ok', false, 'reason', 'bad_time', 'message', '下班時間不對'); end if;
  select * into me from public.current_staff();
  if p_id is not null then
    select * into old from staff_clock where id = p_id and store_id = p_store and org_id = v_org for update;
    if old.id is null then return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這一筆，請重新整理'); end if;
    if exists (select 1 from staff_clock_reqs where clock_id = p_id and status = 'wait') then return jsonb_build_object('ok', false, 'reason', 'has_req', 'message', '他申請了補打，先核准或退回'); end if;
    v_staff := old.staff_id;
    if public._clock_str(old.in_at) = p_in then v_in := old.in_at; end if;          -- 沒改的那一邊保留原本的秒數與打卡方式
    if public._clock_str(old.out_at) = p_out then v_out := old.out_at; end if;
  else
    select p.staff_id into v_staff from public._clock_people(v_org, p_store, coalesce((v_in at time zone 'Asia/Taipei')::date, v_today) - 40, v_today + 1) p where p.key = p_who and p.staff_id is not null limit 1;
    if v_staff is null then return jsonb_build_object('ok', false, 'reason', 'bad_who', 'message', '找不到這位店員，請先到「店員管理」建立人事資料'); end if;
  end if;
  if me.role = 'manager' and v_staff = me.staff_id then return jsonb_build_object('ok', false, 'reason', 'self', 'message', '自己的打卡要請總部或執行長改'); end if;
  perform 1 from staff where id = v_staff for update;
  v_bad := public._clock_bad(v_staff, p_id, v_in, v_out);
  if v_bad is not null then return jsonb_build_object('ok', false, 'reason', 'bad_time', 'message', v_bad); end if;
  if old.id is null then
    insert into staff_clock (org_id, store_id, staff_id, in_at, out_at, in_src, out_src) values (v_org, p_store, v_staff, v_in, v_out, 'admin', case when v_out is null then null else 'admin' end) returning * into nw;
  else
    if (old.in_at, old.out_at) is not distinct from (v_in, v_out) then return jsonb_build_object('ok', true, 'id', old.id); end if;
    update staff_clock set in_at = v_in, out_at = v_out, in_src = case when v_in = old.in_at then in_src else 'admin' end,
           out_src = case when v_out is null then null when v_out is not distinct from old.out_at then out_src else 'admin' end where id = old.id returning * into nw;
  end if;
  insert into staff_clock_log (org_id, store_id, clock_id, what, why, before, after, by_staff_id)
  values (v_org, p_store, nw.id, case when old.id is null then '補這一筆' else '原本 ' || to_char(old.in_at at time zone 'Asia/Taipei', 'HH24:MI') || '–' || coalesce(to_char(old.out_at at time zone 'Asia/Taipei', 'HH24:MI'), '沒打下班') end,
          v_why, case when old.id is null then null else to_jsonb(old) end, to_jsonb(nw), me.staff_id);
  return jsonb_build_object('ok', true, 'id', nw.id);
end $function$;

create or replace function public.admin_clock_answer_tx(p_store uuid, p_req uuid, p_ok boolean, p_note text default '') returns jsonb
 language plpgsql security definer set search_path to 'public'
as $function$
declare v_org uuid := public.current_org_id(); me record; q staff_clock_reqs; old staff_clock; nw staff_clock; v_bad text; v_note text := nullif(left(btrim(coalesce(p_note, '')), 60), '');
begin
  if not coalesce(public.can('hr.write') or public._roster_mgr(p_store), false) then return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部、執行長和這間店的店長可以核准'); end if;
  select * into me from public.current_staff();
  select * into q from staff_clock_reqs where id = p_req and store_id = p_store and org_id = v_org for update;
  if q.id is null or q.status <> 'wait' then return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '這個申請已經處理過了，請重新整理'); end if;
  if me.role = 'manager' and q.staff_id = me.staff_id then return jsonb_build_object('ok', false, 'reason', 'self', 'message', '自己的申請要請總部或執行長核准'); end if;
  if not coalesce(p_ok, false) then
    update staff_clock_reqs set status = 'no', note = v_note, answered_by = me.staff_id, answered_at = now() where id = q.id;
    return jsonb_build_object('ok', true);
  end if;
  perform 1 from staff where id = q.staff_id for update;
  v_bad := public._clock_bad(q.staff_id, q.clock_id, q.in_at, q.out_at);
  if v_bad is not null then return jsonb_build_object('ok', false, 'reason', 'bad_time', 'message', v_bad); end if;
  if q.clock_id is not null then
    select * into old from staff_clock where id = q.clock_id for update;
    if old.out_at is not null then return jsonb_build_object('ok', false, 'reason', 'done', 'message', '這一筆已經有下班時間了，請退回'); end if;
    update staff_clock set out_at = q.out_at, out_src = 'fix' where id = old.id returning * into nw;
  else
    insert into staff_clock (org_id, store_id, staff_id, in_at, out_at, in_src, out_src) values (v_org, p_store, q.staff_id, q.in_at, q.out_at, 'fix', 'fix') returning * into nw;
  end if;
  update staff_clock_reqs set status = 'ok', clock_id = nw.id, note = v_note, answered_by = me.staff_id, answered_at = now() where id = q.id;
  insert into staff_clock_log (org_id, store_id, clock_id, what, why, before, after, by_staff_id)
  values (v_org, p_store, nw.id, '核准補打' || case when old.id is null then '' else '下班' end, q.why, case when old.id is null then null else to_jsonb(old) end, to_jsonb(nw), me.staff_id);
  return jsonb_build_object('ok', true, 'id', nw.id);
end $function$;

create or replace function public.admin_clock_absent_tx(p_store uuid, p_who text, p_day date, p_start int, p_on boolean) returns jsonb
 language plpgsql security definer set search_path to 'public'
as $function$
declare v_org uuid := public.current_org_id(); me record; v_staff uuid;
begin
  if not coalesce(public.can('hr.write') or public._roster_mgr(p_store), false) then return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部、執行長和這間店的店長可以改'); end if;
  if p_day is null or p_start is null or p_start not between 0 and 1439 or not exists (select 1 from stores where id = p_store and org_id = v_org) then return jsonb_build_object('ok', false, 'reason', 'bad', 'message', '找不到這一班'); end if;
  select * into me from public.current_staff();
  select p.staff_id into v_staff from public._clock_people(v_org, p_store, p_day - 1, p_day + 1) p where p.key = p_who and p.staff_id is not null limit 1;
  if v_staff is null then return jsonb_build_object('ok', false, 'reason', 'bad_who', 'message', '找不到這位店員'); end if;
  if me.role = 'manager' and v_staff = me.staff_id then return jsonb_build_object('ok', false, 'reason', 'self', 'message', '自己的班要請總部或執行長改'); end if;
  if p_on then insert into staff_clock_absent (store_id, staff_id, day, start_min, org_id, by_staff_id) values (p_store, v_staff, p_day, p_start, v_org, me.staff_id) on conflict do nothing;
  else delete from staff_clock_absent where store_id = p_store and staff_id = v_staff and day = p_day and start_min = p_start; end if;
  return jsonb_build_object('ok', true);
end $function$;

/* 設定。p_net ＝ 把我現在這條網路設成店裡的；p_hint ＝ 換成店員們打不了卡的那一條新的 */
create or replace function public.admin_clock_set_tx(p_store uuid, p_early int, p_late int, p_wifi text, p_net boolean default false, p_hint boolean default false) returns jsonb
 language plpgsql security definer set search_path to 'public'
as $function$
declare v_org uuid := public.current_org_id(); me record; old staff_clock_sets; nw staff_clock_sets; v_ip text; v_nets text[];
begin
  if not coalesce(public.can('hr.write') or public._roster_mgr(p_store), false) then return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部、執行長和這間店的店長可以改'); end if;
  if not exists (select 1 from stores where id = p_store and org_id = v_org) then return jsonb_build_object('ok', false, 'reason', 'no_store', 'message', '找不到這間門市'); end if;
  if p_early is null or p_late is null or p_early not between 0 and 120 or p_late not between 1 and 60 then return jsonb_build_object('ok', false, 'reason', 'bad', 'message', '分鐘數不對'); end if;
  select * into me from public.current_staff();
  select * into old from staff_clock_sets where store_id = p_store for update;
  v_nets := coalesce(old.nets, '{}');
  if coalesce(p_hint, false) then
    select t.ip into v_ip from staff_clock_tries t where t.store_id = p_store and t.at > now() - interval '24 hours' and not (t.ip = any (v_nets)) group by t.ip having count(distinct t.staff_id) > 1 order by max(t.at) desc limit 1;
    if v_ip is null then return jsonb_build_object('ok', false, 'reason', 'no_hint', 'message', '找不到那一條新的網路，請在店裡用「把現在這條設成店裡的」'); end if;
    v_nets := array[v_ip];
  elsif coalesce(p_net, false) then
    v_ip := public._client_ip();
    if v_ip is null then return jsonb_build_object('ok', false, 'reason', 'no_ip', 'message', '讀不到你現在的網路，請重新整理再試一次'); end if;
    v_nets := array[v_ip];
  end if;
  insert into staff_clock_sets (store_id, org_id, nets, wifi, early_min, late_min, from_day, updated_by_staff_id)
  values (p_store, v_org, v_nets, nullif(left(btrim(coalesce(p_wifi, '')), 40), ''), p_early, p_late, case when cardinality(v_nets) > 0 then (now() at time zone 'Asia/Taipei')::date + 1 end, me.staff_id)
  on conflict (store_id) do update set nets = excluded.nets, wifi = excluded.wifi, early_min = excluded.early_min, late_min = excluded.late_min,
     from_day = coalesce(staff_clock_sets.from_day, excluded.from_day), updated_by_staff_id = excluded.updated_by_staff_id, updated_at = now()
  returning * into nw;
  insert into staff_clock_log (org_id, store_id, what, before, after, by_staff_id) values (v_org, p_store, '改打卡設定', case when old.store_id is null then null else to_jsonb(old) end, to_jsonb(nw), me.staff_id);
  return jsonb_build_object('ok', true);
end $function$;

/* ── 店員手機（只看得到、動得到自己的） ── */
create or replace function public._clock_try(p_org uuid, p_staff uuid, p_store uuid) returns void
 language plpgsql security definer set search_path to 'public'
as $$
declare v_ip text := public._client_ip(); v_t date := (now() at time zone 'Asia/Taipei')::date;
begin      -- 只記「自己的上班時間前後」，在家看班表不算
  if v_ip is null or not exists (select 1 from public._clock_shifts(p_org, p_staff, v_t - 1, v_t + 1) x where x.store_id = p_store and now() between x.s - interval '30 minutes' and x.e + interval '60 minutes') then return; end if;
  if not exists (select 1 from staff_clock_sets where store_id = p_store and cardinality(nets) > 0) then return; end if;
  if exists (select 1 from staff_clock_tries where staff_id = p_staff and ip = v_ip and at > now() - interval '5 minutes') then return; end if;
  delete from staff_clock_tries where store_id = p_store and at < now() - interval '30 days';
  insert into staff_clock_tries (org_id, store_id, staff_id, ip) values (p_org, p_store, p_staff, v_ip);
end $$;

/* 這位店員現在算哪一間店：在店裡就是那間 → 最近一班的店 → 所屬門市 → 只有一間設過就是它 */
create or replace function public._clock_store(p_org uuid, p_staff uuid, p_home uuid) returns uuid
 language sql stable security definer set search_path to 'public'
as $$
  select coalesce(public._clock_here(p_org),
    (select x.store_id from public._clock_shifts(p_org, p_staff, (now() at time zone 'Asia/Taipei')::date - 1, (now() at time zone 'Asia/Taipei')::date + 7) x where x.e > now() - interval '2 hours' order by x.s limit 1),
    p_home, (select store_id from staff_clock_sets where org_id = p_org order by updated_at desc limit 1))
$$;

create or replace function public.staff_clock_tx() returns jsonb
 language plpgsql security definer set search_path to 'public'
as $function$
declare v_org uuid := public.current_org_id(); me record; v_here uuid; v_store uuid; st staff_clock_sets; v_t date := (now() at time zone 'Asia/Taipei')::date; v_from date;
begin
  select * into me from public.current_staff();
  if not found then return jsonb_build_object('ok', false, 'reason', 'not_staff', 'message', '這一頁只有 MIGI 店員看得到'); end if;
  v_here := public._clock_here(v_org); v_store := public._clock_store(v_org, me.staff_id, me.store_id);
  if v_here is null and v_store is not null then perform public._clock_try(v_org, me.staff_id, v_store); end if;
  select * into st from staff_clock_sets where store_id = v_store;
  v_from := least(date_trunc('month', v_t)::date, v_t - 7) - 1;
  return jsonb_build_object('ok', true, 'now', public._clock_str(now()), 'here', v_here is not null,
    'store', (select name from stores where id = v_store),
    'set', jsonb_build_object('nets', coalesce(cardinality(st.nets), 0) > 0, 'wifi', st.wifi, 'early', coalesce(st.early_min, 15), 'late', coalesce(st.late_min, 5), 'from', greatest(st.from_day, v_from + 1)),
    'shifts', coalesce((select jsonb_agg(jsonb_build_object('d', x.d, 'a', x.a, 'b', x.b) order by x.s) from public._clock_shifts(v_org, me.staff_id, v_from, v_t + 2) x
                          where not exists (select 1 from staff_clock_absent n where n.staff_id = me.staff_id and n.day = x.d and n.start_min = x.a)), '[]'::jsonb),
    'recs', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'in', public._clock_str(c.in_at), 'out', public._clock_str(c.out_at), 'note', c.note) order by c.in_at desc)
                        from staff_clock c where c.staff_id = me.staff_id and c.in_at >= (v_from::timestamp at time zone 'Asia/Taipei')), '[]'::jsonb),
    'reqs', coalesce((select jsonb_agg(jsonb_build_object('id', q.id, 'rec', q.clock_id, 'in', public._clock_str(q.in_at), 'out', public._clock_str(q.out_at), 'st', q.status, 'note', q.note) order by q.created_at)
                        from staff_clock_reqs q where q.staff_id = me.staff_id and q.in_at >= (v_from::timestamp at time zone 'Asia/Taipei') and q.status in ('wait', 'no')), '[]'::jsonb));
end $function$;

create or replace function public.staff_clock_punch_tx(p_kind text, p_cover boolean default false) returns jsonb
 language plpgsql security definer set search_path to 'public'
as $function$
declare v_org uuid := public.current_org_id(); me record; v_ip text := public._client_ip(); v_here uuid; v_store uuid; st staff_clock_sets; v_open uuid; r staff_clock; v_s timestamptz; v_t date := (now() at time zone 'Asia/Taipei')::date;
begin
  select * into me from public.current_staff();
  if not found then return jsonb_build_object('ok', false, 'reason', 'not_staff', 'message', '只有 MIGI 店員可以打卡'); end if;
  if p_kind is null or p_kind not in ('in', 'out') then return jsonb_build_object('ok', false, 'reason', 'bad', 'message', '請重新整理再試一次'); end if;
  v_here := public._clock_here(v_org);
  if v_here is null then
    v_store := public._clock_store(v_org, me.staff_id, me.store_id);
    if v_store is not null then perform public._clock_try(v_org, me.staff_id, v_store); end if;
    select * into st from staff_clock_sets where store_id = v_store;
    return jsonb_build_object('ok', false, 'reason', 'not_here', 'message', case when v_ip is null then '讀不到你現在的網路，請重新整理再試一次'
      when coalesce(cardinality(st.nets), 0) = 0 then '店裡還沒設定好打卡，請跟店長說' else '要連店裡的 WiFi 才能打卡' || coalesce('，請連「' || st.wifi || '」', '') end);
  end if;
  perform 1 from staff where id = me.staff_id for update;      -- 連點兩下只算一次
  v_open := public._clock_open(v_org, me.staff_id);
  if p_kind = 'out' then
    if v_open is null then return jsonb_build_object('ok', false, 'reason', 'no_open', 'message', '你還沒打上班'); end if;
    update staff_clock set out_at = now(), out_src = 'wifi', out_ip = v_ip where id = v_open and in_at < now() returning * into r;
    if r.id is null then return jsonb_build_object('ok', false, 'reason', 'too_fast', 'message', '剛剛才打上班，等一下再打'); end if;
    return jsonb_build_object('ok', true, 'id', r.id, 'at', public._clock_str(r.out_at));
  end if;
  if v_open is not null then return jsonb_build_object('ok', false, 'reason', 'already', 'message', '你已經打過上班了'); end if;
  if not coalesce(p_cover, false) then
    select * into st from staff_clock_sets where store_id = v_here;
    select min(x.s) into v_s from public._clock_shifts(v_org, me.staff_id, v_t - 1, v_t + 1) x where x.e > now() and x.s <= now() + interval '16 hours';
    if st.early_min > 0 and v_s > now() + make_interval(mins => st.early_min) then
      return jsonb_build_object('ok', false, 'reason', 'too_early', 'message', to_char((v_s - make_interval(mins => st.early_min)) at time zone 'Asia/Taipei', 'FMHH24:MI') || ' 開始才能打上班');
    end if;
  end if;
  insert into staff_clock (org_id, store_id, staff_id, in_at, in_src, in_ip) values (v_org, v_here, me.staff_id, now(), 'wifi', v_ip) returning * into r;
  return jsonb_build_object('ok', true, 'id', r.id, 'at', public._clock_str(r.in_at));
end $function$;

create or replace function public.staff_clock_note_tx(p_id uuid, p_note text) returns jsonb
 language plpgsql security definer set search_path to 'public'
as $function$
declare me record; v_note text := left(btrim(coalesce(p_note, '')), 60);
begin
  select * into me from public.current_staff();
  if not found then return jsonb_build_object('ok', false, 'reason', 'not_staff', 'message', '只有 MIGI 店員可以寫'); end if;
  if v_note = '' then return jsonb_build_object('ok', true); end if;
  update staff_clock set note = left(case when coalesce(note, '') in ('', v_note) then v_note else note || '；' || v_note end, 130)
   where id = p_id and staff_id = me.staff_id and coalesce(out_at, in_at) > now() - interval '1 day';
  if not found then return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這一筆，請重新整理'); end if;
  return jsonb_build_object('ok', true);
end $function$;

/* 申請補打：p_id ＝ 只缺下班的那一筆；空 ＝ 整筆都沒打 */
create or replace function public.staff_clock_fix_tx(p_id uuid, p_in text, p_out text, p_why text) returns jsonb
 language plpgsql security definer set search_path to 'public'
as $function$
declare v_org uuid := public.current_org_id(); me record; c staff_clock; v_in timestamptz := public._clock_ts(p_in); v_out timestamptz := public._clock_ts(p_out); v_store uuid; v_bad text; v_why text := left(btrim(coalesce(p_why, '')), 60); v_id uuid;
begin
  select * into me from public.current_staff();
  if not found then return jsonb_build_object('ok', false, 'reason', 'not_staff', 'message', '只有 MIGI 店員可以申請'); end if;
  if v_why = '' then return jsonb_build_object('ok', false, 'reason', 'need_why', 'message', '寫一下原因'); end if;
  if v_out is null then return jsonb_build_object('ok', false, 'reason', 'bad_time', 'message', '要填下班時間'); end if;
  perform 1 from staff where id = me.staff_id for update;
  if p_id is not null then
    select * into c from staff_clock where id = p_id and staff_id = me.staff_id;
    if c.id is null then return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這一筆，請重新整理'); end if;
    if c.out_at is not null then return jsonb_build_object('ok', false, 'reason', 'done', 'message', '這一筆已經有下班時間了，要改請跟店長說'); end if;
    v_in := c.in_at; v_store := c.store_id;
  end if;
  if v_in < now() - interval '40 days' then return jsonb_build_object('ok', false, 'reason', 'too_old', 'message', '超過 40 天了，請直接跟店長說'); end if;
  v_bad := public._clock_bad(me.staff_id, p_id, v_in, v_out);
  if v_bad is not null then return jsonb_build_object('ok', false, 'reason', 'bad_time', 'message', v_bad); end if;
  v_store := coalesce(v_store, (select x.store_id from public._clock_shifts(v_org, me.staff_id, (v_in at time zone 'Asia/Taipei')::date - 1, (v_in at time zone 'Asia/Taipei')::date + 1) x where x.s < v_out and x.e > v_in order by x.s limit 1), public._clock_store(v_org, me.staff_id, me.store_id));
  if v_store is null then return jsonb_build_object('ok', false, 'reason', 'no_store', 'message', '不知道你是哪一間店，請跟店長說'); end if;
  update staff_clock_reqs set status = 'old' where staff_id = me.staff_id and status in ('wait', 'no') and (clock_id = p_id or (in_at < v_out and out_at > v_in));
  insert into staff_clock_reqs (org_id, store_id, staff_id, clock_id, in_at, out_at, why) values (v_org, v_store, me.staff_id, p_id, v_in, v_out, v_why) returning id into v_id;
  return jsonb_build_object('ok', true, 'id', v_id);
end $function$;

revoke execute on function public.admin_clock_tx(uuid, text), public.admin_clock_save_tx(uuid, uuid, text, text, text, text), public.admin_clock_answer_tx(uuid, uuid, boolean, text),
  public.admin_clock_absent_tx(uuid, text, date, int, boolean), public.admin_clock_set_tx(uuid, int, int, text, boolean, boolean),
  public.staff_clock_tx(), public.staff_clock_punch_tx(text, boolean), public.staff_clock_note_tx(uuid, text), public.staff_clock_fix_tx(uuid, text, text, text) from public, anon;
grant execute on function public.admin_clock_tx(uuid, text), public.admin_clock_save_tx(uuid, uuid, text, text, text, text), public.admin_clock_answer_tx(uuid, uuid, boolean, text),
  public.admin_clock_absent_tx(uuid, text, date, int, boolean), public.admin_clock_set_tx(uuid, int, int, text, boolean, boolean),
  public.staff_clock_tx(), public.staff_clock_punch_tx(text, boolean), public.staff_clock_note_tx(uuid, text), public.staff_clock_fix_tx(uuid, text, text, text) to authenticated;
revoke execute on function public._client_ip(), public._clock_str(timestamptz), public._clock_ts(text), public._clock_shifts(uuid, uuid, date, date), public._clock_open(uuid, uuid), public._clock_here(uuid),
  public._clock_bad(uuid, uuid, timestamptz, timestamptz), public._clock_people(uuid, uuid, date, date), public._clock_try(uuid, uuid, uuid), public._clock_store(uuid, uuid, uuid), public._clock_keep() from public, anon, authenticated;

/* ── 驗證 ── */
select '① 六張新表都有開保護、前端讀不到' as 項目,
       case when count(*) = 6 and bool_and(relrowsecurity) and not bool_or(has_table_privilege('authenticated', oid, 'select')) and not bool_or(has_table_privilege('anon', oid, 'select')) then '✅' else '🔴 ' || count(*) end as 結果
  from pg_class where relnamespace = 'public'::regnamespace and relname in ('staff_clock', 'staff_clock_log', 'staff_clock_reqs', 'staff_clock_absent', 'staff_clock_sets', 'staff_clock_tries')
union all
select '② 九支給登入的人叫、沒登入的叫不動', case when count(*) = 9 and bool_and(has_function_privilege('authenticated', p.oid, 'execute')) and not bool_or(has_function_privilege('anon', p.oid, 'execute')) then '✅' else '🔴 ' || count(*) end
  from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('admin_clock_tx', 'admin_clock_save_tx', 'admin_clock_answer_tx', 'admin_clock_absent_tx', 'admin_clock_set_tx', 'staff_clock_tx', 'staff_clock_punch_tx', 'staff_clock_note_tx', 'staff_clock_fix_tx')
union all
select '③ 內部十一支前端叫不動', case when count(*) = 11 and not bool_or(has_function_privilege('authenticated', p.oid, 'execute')) then '✅' else '🔴 ' || count(*) end
  from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('_client_ip', '_clock_str', '_clock_ts', '_clock_shifts', '_clock_open', '_clock_here', '_clock_bad', '_clock_people', '_clock_try', '_clock_store', '_clock_keep')
union all
select '④ 打卡不能刪、修改紀錄不能改', case when (select count(*) from pg_trigger where tgname in ('trg_staff_clock_keep', 'trg_staff_clock_log_keep') and not tgisinternal) = 2 then '✅' else '🔴' end;
