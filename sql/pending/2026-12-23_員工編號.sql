/* 2026-12-23 · 使用者：「需要會員跟員工編號嗎」→ 員工要、會員不用 →「做」
   員工編號 M001、M002…：照建檔順序自動給，不放門市與年份（轉店、跨年就不對了），給了不會變、離職也不給別人用。
     · 掛在 staff 的觸發器上 ⇒ grant_staff_tx、admin_hr_create_tx 與以後任何新增店員的地方都不用自己給
     · 同一位會員以前建過（離職再回來、在別間店也有一筆）⇒ 沿用同一個編號
     · 用 Email 登入的系統帳號（沒有會員、有登入帳號）不是人 ⇒ 不給
   可以重跑 */
alter table public.staff add column if not exists staff_no text;
alter table public.orgs  add column if not exists staff_no_last int not null default 0;
comment on column public.staff.staff_no      is '員工編號（M001…），觸發器自動給、給了不能改；同一位會員的每一筆共用一個';
comment on column public.orgs.staff_no_last  is '員工編號給到幾號';

create or replace function public._staff_set_no()
 returns trigger language plpgsql security definer set search_path to 'public'
as $function$
declare v_old text; v_n int;
begin
  if new.member_id is not null and (tg_op = 'INSERT' or old.member_id is null) then
    select s.staff_no into v_old from staff s
     where s.org_id = new.org_id and s.member_id = new.member_id and s.id <> new.id and s.staff_no is not null
     order by s.created_at limit 1;
  end if;
  if v_old is not null then
    new.staff_no := v_old;                                   -- 以前就有編號的人
  elsif tg_op = 'UPDATE' and old.staff_no is not null then
    new.staff_no := old.staff_no;                            -- 給了就不變
  elsif new.member_id is null and new.auth_uid is not null then
    new.staff_no := null;                                    -- 系統帳號
  else
    update orgs set staff_no_last = staff_no_last + 1 where id = new.org_id returning staff_no_last into v_n;
    new.staff_no := 'M' || lpad(v_n::text, greatest(3, length(v_n::text)), '0');
  end if;
  return new;
end $function$;
revoke execute on function public._staff_set_no() from public, anon, authenticated;
drop trigger if exists trg_staff_set_no on public.staff;
create trigger trg_staff_set_no before insert or update of staff_no, member_id, auth_uid on public.staff
  for each row execute function public._staff_set_no();

/* 現有的人照建檔順序給 */
do $$
declare r record;
begin
  for r in select id from staff where staff_no is null and not (member_id is null and auth_uid is not null) order by created_at, id loop
    update staff set staff_no = null where id = r.id;        -- 觸發器會填
  end loop;
end $$;

/* 店員清單多回員工編號（人事資料卡的表頭也讀這一列） */
do $$
declare v text := pg_get_functiondef('public.admin_hr_staff_tx()'::regprocedure);
begin
  if position('s.staff_no' in v) = 0 then
    v := replace(v, 'select s.id as staff_id, s.name,', 'select s.id as staff_id, s.staff_no, s.name,');
    if position('s.staff_no' in v) = 0 then raise exception '店員清單的函式跟預期不一樣，沒有改'; end if;
    execute v;
  end if;
end $$;

/* 行為：在小交易裡試，試完退掉，不留資料 */
do $$
declare v_org uuid; v_store uuid := '22222222-2222-2222-2222-222222222222'; v_last int; v_mem uuid; a text; b text; c text; d text; e text; v_id uuid; v_id2 uuid; v_msg text;
begin
  select org_id into v_org from stores where id = v_store;
  select staff_no_last into v_last from orgs where id = v_org;
  select m.id into v_mem from members m where m.org_id = v_org and m.is_test and m.deleted_at is null and not exists (select 1 from staff s where s.member_id = m.id) limit 1;
  begin
    insert into staff (org_id, store_id, name, role) values (v_org, v_store, '測試甲', 'floor') returning id, staff_no into v_id, a;
    insert into staff (org_id, store_id, name, role, member_id) values (v_org, v_store, '測試乙', 'floor', v_mem) returning id, staff_no into v_id2, b;
    update staff set staff_no = 'M999', name = '改名' where id = v_id returning staff_no into c;
    update staff set deleted_at = now() where id = v_id2;
    insert into staff (org_id, store_id, name, role, member_id) values (v_org, v_store, '測試乙回來', 'floor', v_mem) returning staff_no into d;
    insert into staff (org_id, name, role, auth_uid) values (v_org, '系統帳號', 'hq', gen_random_uuid()) returning staff_no into e;
    raise exception 'undo';
  exception when others then
    if sqlerrm = 'undo' then
      v_msg := case when a = 'M' || lpad((v_last + 1)::text, 3, '0') and b = 'M' || lpad((v_last + 2)::text, 3, '0') then '✅' else '🔴' end || ' ③ 新增兩位：' || a || '、' || b
        || E'\n' || case when c = a then '✅' else '🔴' end || ' ④ 想改成 M999：還是 ' || c
        || E'\n' || case when d = b then '✅' else '🔴' end || ' ⑤ 離職再回來：沿用 ' || d
        || E'\n' || case when e is null then '✅' else '🔴' end || ' ⑥ 系統帳號不給編號';
    else v_msg := '🔴 試的時候出錯：' || sqlerrm; end if;
  end;
  perform set_config('migi.no', coalesce(v_msg, '🔴 沒有訊息'), true);
end $$;

select concat_ws(E'\n',
  (select '✅ ① 目前：' || string_agg(name || ' ' || coalesce(staff_no, '（沒有編號）'), '、' order by created_at) from staff where deleted_at is null),
  case when position('s.staff_no' in pg_get_functiondef('public.admin_hr_staff_tx()'::regprocedure)) > 0 and has_function_privilege('authenticated', 'public.admin_hr_staff_tx()', 'execute')
        and not has_function_privilege('anon', 'public.admin_hr_staff_tx()', 'execute') then '✅' else '🔴' end || ' ② 店員清單會回員工編號，權限沒變',
  current_setting('migi.no', true),
  (select case when count(*) = 0 then '✅' else '🔴' end || ' ⑦ 測試的店員沒有留下來' from staff where name like '測試甲' or name like '測試乙%' or name in ('改名', '系統帳號'))
) as "驗證";
