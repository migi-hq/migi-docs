/* ============================================================
   排班（人事第 3 批）：管理後台「人事 › 排班與打卡」＋ 店員用手機看自己的班
   2026-12-24 · 使用者看過甲乙兩種預覽，選「整合版」（docs/_資產/排班兩種預覽.html）

   班表沿用 staff_shifts（2024/08 起的歷史班表同一張，店員業績也讀它）
     · 改了就存，店員先看不到；按「發布」才把那個月抄一份到 staff_shifts_pub，店員看的是那一份
     · 還沒發布幾班 ＝ 兩張比對出來的（新排、改過、拿掉），不另外記狀態
     · 既有的班（到 2026/12/31）店員都拿到 Excel 班表了，當作已發布
   店員是誰：staff_name 是班表上的名字，staff_match_names 對到人事資料。
     · 有人事資料、還沒有班表名字的新店員，第一次排班時用真實姓名建立對照（業績、我的班自動接得上）
   誰能改：can('hr.write') ＝ 總部與執行長。店長先不能改（使用者還沒決定）
   國定假日：只列當天，不列補假（補假是公務機關的，店裡照排班走；當天上班薪水加倍）
   ============================================================ */

alter table public.staff_shifts add column if not exists updated_by_staff_id uuid references public.staff(id);
alter table public.staff_shifts add column if not exists updated_at timestamptz;
create index if not exists ix_staff_shifts_day on public.staff_shifts (store_id, work_on);

/* 店員看得到的那一份 */
create table if not exists public.staff_shifts_pub (
  id         uuid primary key,                    -- 同 staff_shifts.id（那一班拿掉了，這裡留到下次發布）
  org_id     uuid not null references public.orgs(id),
  store_id   uuid not null references public.stores(id),
  work_on    date not null,
  start_at   time not null,
  end_at     time not null,
  staff_name text not null,
  pub_at     timestamptz not null default now(),
  pub_by     uuid references public.staff(id)
);
create index if not exists ix_staff_shifts_pub_day on public.staff_shifts_pub (store_id, work_on);
comment on table public.staff_shifts_pub is '已發布的班表：店員手機看的是這一份。按「發布」時從 staff_shifts 抄過來';

/* 某人某天不能上班 */
create table if not exists public.staff_day_off (
  org_id     uuid not null references public.orgs(id),
  store_id   uuid not null references public.stores(id),
  staff_name text not null,
  day        date not null,
  created_by_staff_id uuid references public.staff(id),
  created_at timestamptz not null default now(),
  primary key (store_id, staff_name, day)
);
/* 每天幾點到幾點要有人（沒設＝11:00 到隔天 05:00） */
create table if not exists public.staff_roster_need (
  store_id   uuid primary key references public.stores(id),
  org_id     uuid not null references public.orgs(id),
  from_min   int not null check (from_min between 0 and 1439),
  to_min     int not null check (to_min between 0 and 1439),
  updated_by_staff_id uuid references public.staff(id),
  updated_at timestamptz not null default now()
);
/* 改班紀錄：誰在什麼時候排了、改了、拿掉、發布（只增不改） */
create table if not exists public.staff_shift_log (
  id         bigint generated always as identity primary key,
  org_id     uuid not null references public.orgs(id),
  store_id   uuid not null references public.stores(id),
  shift_id   uuid,
  action     text not null check (action in ('add', 'edit', 'del', 'publish')),
  before     jsonb,
  after      jsonb,
  by_staff_id uuid references public.staff(id),
  at         timestamptz not null default now()
);
create table if not exists public.tw_holidays (day date primary key, name text not null);
comment on table public.tw_holidays is '國定假日當天（不含補假）。每年要補下一年：人事行政總處公告的辦公日曆表';
insert into public.tw_holidays (day, name) values
  ('2026-01-01', '開國紀念日'), ('2026-02-15', '小年夜'), ('2026-02-16', '除夕'), ('2026-02-17', '春節'), ('2026-02-18', '春節'), ('2026-02-19', '春節'),
  ('2026-02-28', '和平紀念日'), ('2026-04-04', '兒童節'), ('2026-04-05', '清明節'), ('2026-05-01', '勞動節'), ('2026-06-19', '端午節'), ('2026-09-25', '中秋節'),
  ('2026-09-28', '教師節'), ('2026-10-10', '國慶日'), ('2026-10-25', '臺灣光復節'), ('2026-12-25', '行憲紀念日'),
  ('2027-01-01', '開國紀念日'), ('2027-02-04', '小年夜'), ('2027-02-05', '除夕'), ('2027-02-06', '春節'), ('2027-02-07', '春節'), ('2027-02-08', '春節'),
  ('2027-02-28', '和平紀念日'), ('2027-04-04', '兒童節'), ('2027-04-05', '清明節'), ('2027-05-01', '勞動節'), ('2027-06-09', '端午節'), ('2027-09-15', '中秋節'),
  ('2027-09-28', '教師節'), ('2027-10-10', '國慶日'), ('2027-10-25', '臺灣光復節'), ('2027-12-25', '行憲紀念日')
on conflict (day) do nothing;

alter table public.staff_shifts_pub  enable row level security;
alter table public.staff_day_off     enable row level security;
alter table public.staff_roster_need enable row level security;
alter table public.staff_shift_log   enable row level security;
alter table public.tw_holidays       enable row level security;
revoke all on public.staff_shifts_pub, public.staff_day_off, public.staff_roster_need, public.staff_shift_log, public.tw_holidays from public, anon, authenticated;

/* 既有的班當作已發布（重跑不會重複） */
insert into public.staff_shifts_pub (id, org_id, store_id, work_on, start_at, end_at, staff_name)
select id, org_id, store_id, work_on, start_at, end_at, staff_name from public.staff_shifts where src = 'excel'
on conflict (id) do nothing;

create or replace function public._min_of(t time) returns int language sql immutable set search_path to 'public'
as $$ select extract(hour from t)::int * 60 + extract(minute from t)::int $$;

/* 還沒發布幾班：新排、改過、拿掉，都算一班 */
create or replace function public._roster_drafts(p_store uuid, p_from date, p_to date) returns setof uuid
 language sql stable security definer set search_path to 'public'
as $$
  select coalesce(s.id, p.id)
    from (select * from staff_shifts     where store_id = p_store and work_on between p_from and p_to) s
    full join (select * from staff_shifts_pub where store_id = p_store and work_on between p_from and p_to) p on p.id = s.id
   where s.id is null or p.id is null
      or (s.work_on, s.start_at, s.end_at, s.staff_name) is distinct from (p.work_on, p.start_at, p.end_at, p.staff_name)
$$;

/* 這間店排得到的人：key ＝ 班表上的名字（沒有就用真實姓名），一個人只回一個；aka ＝ 他全部的寫法 */
create or replace function public._roster_people(p_org uuid, p_store uuid, p_from date, p_to date)
 returns table (key text, name text, staff_id uuid, gone boolean, aka text[])
 language sql stable security definer set search_path to 'public'
as $$
  with t as (select (now() at time zone 'Asia/Taipei')::date as today),
  used as (   -- 班表上出現過的名字，最後一次是什麼時候（排班或配桌都算）
    select nm, max(d) as last_on, bool_or(inwin) as inwin from (
      select sh.staff_name as nm, sh.work_on as d, sh.work_on between p_from and p_to as inwin from staff_shifts sh where sh.org_id = p_org and sh.store_id = p_store
      union all select l.staff_name, l.play_on, false from staff_match_log l where l.org_id = p_org and l.store_id = p_store) z group by nm),
  linked as (   -- 對到人事資料的
    select s.id, s.name, s.deleted_at is not null or (h.left_on is not null and h.left_on < t.today) as gone,
           coalesce((array_agg(m.staff_name order by u.last_on desc nulls last, m.staff_name) filter (where m.staff_name is not null))[1], s.name) as key,
           coalesce(array_agg(m.staff_name) filter (where m.staff_name is not null), array[s.name]) as aka,
           bool_or(coalesce(u.inwin, false)) as inwin, max(u.last_on) as last_on, s.store_id, s.role
      from staff s cross join t
      left join staff_hr h on h.staff_id = s.id
      left join staff_match_names m on m.staff_id = s.id and m.org_id = p_org
      left join used u on u.nm = m.staff_name
     where s.org_id = p_org and s.role <> 'hq'
     group by s.id, s.name, s.deleted_at, h.left_on, t.today, s.store_id, s.role)
  select l.key, l.name, l.id, l.gone, l.aka from linked l cross join t
   where l.inwin or (not l.gone and ((l.role <> 'owner' and l.store_id = p_store) or l.last_on >= t.today - 60))
  union all
  select u.nm, u.nm, null::uuid, u.last_on < t.today - 60, array[u.nm] from used u cross join t
   where (u.inwin or u.last_on >= t.today - 60)
     and not exists (select 1 from staff_match_names m where m.org_id = p_org and m.staff_name = u.nm)
$$;

/* 讀一個月：班從上個月 1 號給到下個月 7 號（帶入上個月、跨月的工時提醒要用） */
create or replace function public.admin_roster_tx(p_store uuid, p_month text) returns jsonb
 language plpgsql stable security definer set search_path to 'public'
as $function$
declare v_org uuid := public.current_org_id(); v_m date; v_from date; v_to date; v_end date; v_today date := (now() at time zone 'Asia/Taipei')::date;
begin
  if not coalesce(public.can('hr.read'), false) then return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部看得到班表'); end if;
  if p_month !~ '^20\d\d-(0[1-9]|1[0-2])$' then return jsonb_build_object('ok', false, 'reason', 'bad_month', 'message', '月份不對'); end if;
  if not exists (select 1 from stores where id = p_store and org_id = v_org) then return jsonb_build_object('ok', false, 'reason', 'no_store', 'message', '找不到這間門市'); end if;
  v_m := (p_month || '-01')::date; v_end := (v_m + interval '1 month - 1 day')::date;
  v_from := (v_m - interval '1 month')::date; v_to := v_end + 7;
  return (
    with pp as (select * from public._roster_people(v_org, p_store, v_from, v_to)),
    nm as (select unnest(aka) as nm, key from pp)
    select jsonb_build_object('ok', true, 'month', p_month,
      'people', coalesce((select jsonb_agg(jsonb_build_object('key', key, 'name', name, 'staff_id', staff_id, 'gone', gone) order by gone, name) from pp), '[]'::jsonb),
      'shifts', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'who', coalesce(nm.key, s.staff_name), 'd', s.work_on, 'a', public._min_of(s.start_at), 'b', public._min_of(s.end_at)) order by s.work_on, s.start_at)
                            from staff_shifts s left join nm on nm.nm = s.staff_name where s.store_id = p_store and s.work_on between v_from and v_to), '[]'::jsonb),
      'drafts', coalesce((select jsonb_agg(x) from public._roster_drafts(p_store, v_m, v_end) x), '[]'::jsonb),
      'times',  coalesce((select jsonb_agg(jsonb_build_array(a, b, n)) from (select public._min_of(start_at) a, public._min_of(end_at) b, count(*) n from staff_shifts
                            where store_id = p_store and work_on > least(v_m, v_today) - 90 group by 1, 2 having count(*) > 1 order by 3 desc limit 8) z), '[]'::jsonb),
      'off',    coalesce((select jsonb_agg(jsonb_build_object('who', coalesce(nm.key, o.staff_name), 'd', o.day)) from staff_day_off o left join nm on nm.nm = o.staff_name
                            where o.store_id = p_store and o.day between v_m and v_end), '[]'::jsonb),
      'holidays', coalesce((select jsonb_agg(jsonb_build_array(day, name) order by day) from tw_holidays where day between v_m and v_end), '[]'::jsonb),
      'no_holidays', not exists (select 1 from tw_holidays where extract(year from day) = extract(year from v_m)),
      'need',   coalesce((select jsonb_build_array(from_min, to_min) from staff_roster_need where store_id = p_store), '[660, 300]'::jsonb),
      'today',  v_today,
      'published_at', (select max(pub_at) from staff_shifts_pub where store_id = p_store and work_on between v_m and v_end and pub_by is not null)));
end $function$;

/* 名字 → 真的存進班表的寫法；有人事資料但還沒有班表名字的，這時候建立對照。認不出來回 null */
create or replace function public._roster_name(p_org uuid, p_store uuid, p_who text, p_by uuid) returns text
 language plpgsql security definer set search_path to 'public'
as $function$
declare v_id uuid;
begin
  if exists (select 1 from staff_match_names where org_id = p_org and staff_name = p_who)
     or exists (select 1 from staff_shifts where org_id = p_org and staff_name = p_who) then return p_who; end if;
  select s.id into v_id from staff s where s.org_id = p_org and s.name = p_who and s.deleted_at is null and s.role <> 'hq'
     and not exists (select 1 from staff_match_names m where m.org_id = p_org and m.staff_id = s.id) order by (s.store_id = p_store) desc nulls last limit 1;
  if v_id is null then return null; end if;
  insert into staff_match_names (org_id, staff_name, staff_id, updated_by_staff_id) values (p_org, p_who, v_id, p_by);
  return p_who;
end $function$;

/* 一次存好幾筆：{ who, d, a, b } 新排（可帶 id ＝ 復原剛剛拿掉的）、{ id, … } 改、{ id, del: true } 拿掉。全部成功才算 */
create or replace function public.admin_roster_save_tx(p_store uuid, p_ops jsonb) returns jsonb
 language plpgsql security definer set search_path to 'public'
as $function$
declare v_org uuid := public.current_org_id(); v_by uuid; o jsonb; old staff_shifts; nw staff_shifts; v_nm text; v_ids jsonb := '[]'::jsonb; v_a int; v_b int; v_d date;
begin
  if not coalesce(public.can('hr.write'), false) then return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部和執行長可以排班'); end if;
  if not exists (select 1 from stores where id = p_store and org_id = v_org) then return jsonb_build_object('ok', false, 'reason', 'no_store', 'message', '找不到這間門市'); end if;
  if jsonb_typeof(p_ops) is distinct from 'array' or jsonb_array_length(p_ops) not between 1 and 400 then return jsonb_build_object('ok', false, 'reason', 'bad_ops', 'message', '沒有要存的班'); end if;
  select staff_id into v_by from public.current_staff();
  begin
    for o in select * from jsonb_array_elements(p_ops) loop
      old := null;
      if o ? 'id' then select * into old from staff_shifts where id = (o->>'id')::uuid and store_id = p_store and org_id = v_org for update; end if;
      if coalesce((o->>'del')::boolean, false) then
        if old.id is null then continue; end if;      -- 別人已經拿掉了
        delete from staff_shifts where id = old.id;
        insert into staff_shift_log (org_id, store_id, shift_id, action, before, by_staff_id) values (v_org, p_store, old.id, 'del', to_jsonb(old), v_by);
        v_ids := v_ids || to_jsonb(old.id); continue;
      end if;
      v_d := coalesce((o->>'d')::date, old.work_on); v_a := coalesce((o->>'a')::int, public._min_of(old.start_at)); v_b := coalesce((o->>'b')::int, public._min_of(old.end_at));
      v_nm := case when o ? 'who' then public._roster_name(v_org, p_store, btrim(o->>'who'), v_by) else old.staff_name end;
      if v_nm is null then raise exception using errcode = 'MG001', message = 'bad_who'; end if;
      if v_d is null or v_a is null or v_b is null or v_a not between 0 and 1439 or v_b not between 0 and 1439 or v_a = v_b then raise exception using errcode = 'MG001', message = 'bad_time'; end if;
      if v_d > (now() at time zone 'Asia/Taipei')::date + 400 then raise exception using errcode = 'MG001', message = 'too_far'; end if;
      if old.id is null then
        insert into staff_shifts (id, org_id, store_id, work_on, start_at, end_at, staff_name, staff_id, src, updated_by_staff_id, updated_at)
        values (coalesce((o->>'id')::uuid, gen_random_uuid()), v_org, p_store, v_d, make_time(v_a / 60, v_a % 60, 0), make_time(v_b / 60, v_b % 60, 0), v_nm,
                (select staff_id from staff_match_names where org_id = v_org and staff_name = v_nm), 'roster', v_by, now()) returning * into nw;
      else
        -- 同一個人的另一種寫法不算換人，原本的字留著
        if exists (select 1 from staff_match_names x join staff_match_names y on y.staff_id = x.staff_id and y.org_id = x.org_id where x.org_id = v_org and x.staff_name = v_nm and y.staff_name = old.staff_name) then v_nm := old.staff_name; end if;
        update staff_shifts set work_on = v_d, start_at = make_time(v_a / 60, v_a % 60, 0), end_at = make_time(v_b / 60, v_b % 60, 0), staff_name = v_nm,
               staff_id = (select staff_id from staff_match_names where org_id = v_org and staff_name = v_nm), updated_by_staff_id = v_by, updated_at = now()
         where id = old.id returning * into nw;
      end if;
      insert into staff_shift_log (org_id, store_id, shift_id, action, before, after, by_staff_id)
      values (v_org, p_store, nw.id, case when old.id is null then 'add' else 'edit' end, case when old.id is null then null else to_jsonb(old) end, to_jsonb(nw), v_by);
      v_ids := v_ids || to_jsonb(nw.id);
    end loop;
  exception
    when unique_violation then return jsonb_build_object('ok', false, 'reason', 'dup', 'message', '這個人那天同一個時間已經有班了');
    when sqlstate 'MG001' then return jsonb_build_object('ok', false, 'reason', sqlerrm, 'message',
      case sqlerrm when 'bad_who' then '找不到這位店員，請先到「店員管理」建立人事資料' when 'too_far' then '最多排到一年後' else '上班時間不對' end);
  end;
  return jsonb_build_object('ok', true, 'ids', v_ids);
end $function$;

create or replace function public.admin_roster_off_tx(p_store uuid, p_who text, p_day date, p_on boolean) returns jsonb
 language plpgsql security definer set search_path to 'public'
as $function$
declare v_org uuid := public.current_org_id(); v_by uuid; v_nm text;
begin
  if not coalesce(public.can('hr.write'), false) then return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部和執行長可以排班'); end if;
  if not exists (select 1 from stores where id = p_store and org_id = v_org) or p_day is null then return jsonb_build_object('ok', false, 'reason', 'bad', 'message', '找不到這間門市或日期'); end if;
  select staff_id into v_by from public.current_staff();
  v_nm := public._roster_name(v_org, p_store, btrim(p_who), v_by);
  if v_nm is null then return jsonb_build_object('ok', false, 'reason', 'bad_who', 'message', '找不到這位店員，請先到「店員管理」建立人事資料'); end if;
  if p_on then
    insert into staff_day_off (org_id, store_id, staff_name, day, created_by_staff_id) values (v_org, p_store, v_nm, p_day, v_by) on conflict do nothing;
  else   -- 他可能有好幾種寫法，一起拿掉
    delete from staff_day_off f where f.store_id = p_store and f.day = p_day and (f.staff_name = v_nm or exists (
      select 1 from staff_match_names x join staff_match_names y on y.staff_id = x.staff_id and y.org_id = x.org_id where x.org_id = v_org and x.staff_name = v_nm and y.staff_name = f.staff_name));
  end if;
  return jsonb_build_object('ok', true);
end $function$;

/* 發布：把那個月現在的樣子抄給店員看 */
create or replace function public.admin_roster_publish_tx(p_store uuid, p_month text) returns jsonb
 language plpgsql security definer set search_path to 'public'
as $function$
declare v_org uuid := public.current_org_id(); v_by uuid; v_m date; v_end date; v_n int;
begin
  if not coalesce(public.can('hr.write'), false) then return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部和執行長可以發布班表'); end if;
  if p_month !~ '^20\d\d-(0[1-9]|1[0-2])$' or not exists (select 1 from stores where id = p_store and org_id = v_org) then return jsonb_build_object('ok', false, 'reason', 'bad', 'message', '月份或門市不對'); end if;
  v_m := (p_month || '-01')::date; v_end := (v_m + interval '1 month - 1 day')::date;
  select staff_id into v_by from public.current_staff();
  select count(*) into v_n from public._roster_drafts(p_store, v_m, v_end);
  if v_n = 0 then return jsonb_build_object('ok', true, 'n', 0); end if;
  delete from staff_shifts_pub p where p.store_id = p_store and p.work_on between v_m and v_end
     and not exists (select 1 from staff_shifts s where s.id = p.id and s.work_on between v_m and v_end);
  insert into staff_shifts_pub (id, org_id, store_id, work_on, start_at, end_at, staff_name, pub_by)
  select id, org_id, store_id, work_on, start_at, end_at, staff_name, v_by from staff_shifts where store_id = p_store and work_on between v_m and v_end
  on conflict (id) do update set store_id = excluded.store_id, work_on = excluded.work_on, start_at = excluded.start_at, end_at = excluded.end_at, staff_name = excluded.staff_name, pub_at = now(), pub_by = v_by
   where (staff_shifts_pub.work_on, staff_shifts_pub.start_at, staff_shifts_pub.end_at, staff_shifts_pub.staff_name) is distinct from (excluded.work_on, excluded.start_at, excluded.end_at, excluded.staff_name);
  insert into staff_shift_log (org_id, store_id, action, after, by_staff_id) values (v_org, p_store, 'publish', jsonb_build_object('month', p_month, 'n', v_n), v_by);
  return jsonb_build_object('ok', true, 'n', v_n);
end $function$;

create or replace function public.admin_roster_need_tx(p_store uuid, p_from int, p_to int) returns jsonb
 language plpgsql security definer set search_path to 'public'
as $function$
declare v_org uuid := public.current_org_id(); v_by uuid;
begin
  if not coalesce(public.can('hr.write'), false) then return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部和執行長可以改'); end if;
  if not exists (select 1 from stores where id = p_store and org_id = v_org) then return jsonb_build_object('ok', false, 'reason', 'no_store', 'message', '找不到這間門市'); end if;
  if p_from is null or p_to is null or p_from not between 0 and 1439 or p_to not between 0 and 1439 then return jsonb_build_object('ok', false, 'reason', 'bad_time', 'message', '時間不對'); end if;
  select staff_id into v_by from public.current_staff();
  insert into staff_roster_need (store_id, org_id, from_min, to_min, updated_by_staff_id) values (p_store, v_org, p_from, p_to, v_by)
  on conflict (store_id) do update set from_min = excluded.from_min, to_min = excluded.to_min, updated_by_staff_id = v_by, updated_at = now();
  return jsonb_build_object('ok', true);
end $function$;

/* 店員看自己的班：只有自己的、只有已發布的；從這個月 1 號起 */
create or replace function public.staff_my_shifts_tx() returns jsonb
 language plpgsql stable security definer set search_path to 'public'
as $function$
declare v_org uuid := public.current_org_id(); me record; v_names text[]; v_today date := (now() at time zone 'Asia/Taipei')::date; v_from date;
begin
  select * into me from public.current_staff();
  if not found then return jsonb_build_object('ok', false, 'reason', 'not_staff', 'message', '這一頁只有 MIGI 店員看得到'); end if;
  v_from := date_trunc('month', v_today)::date;
  select array_agg(staff_name) into v_names from staff_match_names where org_id = v_org and staff_id = me.staff_id;
  return jsonb_build_object('ok', true, 'name', me.name, 'today', v_today, 'linked', v_names is not null,
    'shifts', coalesce((select jsonb_agg(jsonb_build_object('d', p.work_on, 'a', public._min_of(p.start_at), 'b', public._min_of(p.end_at), 'store', st.name) order by p.work_on, p.start_at)
                          from staff_shifts_pub p join stores st on st.id = p.store_id where p.org_id = v_org and p.staff_name = any (v_names) and p.work_on >= v_from), '[]'::jsonb),
    'holidays', coalesce((select jsonb_agg(jsonb_build_array(day, name) order by day) from tw_holidays where day between v_from and v_from + 92), '[]'::jsonb));
end $function$;

grant execute on function public.admin_roster_tx(uuid, text), public.admin_roster_save_tx(uuid, jsonb), public.admin_roster_off_tx(uuid, text, date, boolean),
  public.admin_roster_publish_tx(uuid, text), public.admin_roster_need_tx(uuid, int, int), public.staff_my_shifts_tx() to authenticated;
revoke execute on function public._min_of(time), public._roster_drafts(uuid, date, date), public._roster_people(uuid, uuid, date, date), public._roster_name(uuid, uuid, text, uuid) from public, anon, authenticated;

/* ── 驗證 ── */
select '① 五張新表都有開保護、前端讀不到' as 項目,
       case when (select count(*) from pg_class where relname in ('staff_shifts_pub', 'staff_day_off', 'staff_roster_need', 'staff_shift_log', 'tw_holidays') and relrowsecurity) = 5
             and not has_table_privilege('authenticated', 'public.staff_shifts_pub', 'select') then '✅' else '🔴' end as 結果
union all
select '② 六支給登入的人叫、沒登入的叫不動',
       case when count(*) = 6 and bool_and(has_function_privilege('authenticated', p.oid, 'execute')) and not bool_or(has_function_privilege('anon', p.oid, 'execute')) then '✅' else '🔴 ' || count(*) end
  from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('admin_roster_tx', 'admin_roster_save_tx', 'admin_roster_off_tx', 'admin_roster_publish_tx', 'admin_roster_need_tx', 'staff_my_shifts_tx')
union all
select '③ 內部四支前端叫不動', case when count(*) = 4 and not bool_or(has_function_privilege('authenticated', p.oid, 'execute')) then '✅' else '🔴 ' || count(*) end
  from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('_min_of', '_roster_drafts', '_roster_people', '_roster_name')
union all
select '④ 歷史的班都當作已發布，沒有多出「還沒發布」的', case when (select count(*) from staff_shifts) = (select count(*) from staff_shifts_pub)
             and not exists (select 1 from public._roster_drafts('22222222-2222-2222-2222-222222222222', '2024-01-01', '2027-12-31')) then '✅ ' else '🔴 ' end || (select count(*) from staff_shifts_pub) || ' 班'
union all
select '⑤ 2026、2027 國定假日各 16 天', case when (select count(*) from tw_holidays where day < '2027-01-01') = 16 and (select count(*) from tw_holidays where day >= '2027-01-01') = 16 then '✅' else '🔴' end
union all
select '⑥ 自由店現在排得到的人', '✅ ' || coalesce((select string_agg(key || case when gone then '（離職）' else '' end, '、' order by gone, key) from public._roster_people('11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222', '2026-12-01', '2027-02-07')), '🔴 沒有人');
