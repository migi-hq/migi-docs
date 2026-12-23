/* ============================================================
   人事資料卡（人事第 1 批）：把店員建進系統
   2026-12-23 · 使用者：「整合做完整方案與細項，能做的全都做出來」
   方案：docs/07-營運商業/人事系統規劃.md

   ── 為什麼 ──────────────────────────────────────────
   staff 只有姓名、角色、門市，而且系統裡只有 2 位（總部管理員、執行長），店裡的店員一位都不在。
   打卡、排班、獎金、薪資每一批都要先有「這個人」：到職日、時薪、有沒有保險。

   ── 怎麼放 ──────────────────────────────────────────
   staff_hr          一位店員一列的人事資料（勞基法第 7 條的勞工名卡＋緊急聯絡人、銀行帳號、離職日）
   staff_wages       時薪或月薪，每一次調整一列、有生效日
   staff_insurance   勞保、就保、職災、健保、勞退各一列：有沒有保、投保薪資、加保日、退保日
   staff_changes     轉店、換角色的紀錄（觸發器自己寫）
   staff_files       契約、證件的檔案（檔案在不公開的 asset-files，路徑 <機構>/hr/<店員>/<檔名>）
   hr_check_items    到職、離職清單有哪些項目
   staff_checks      某位店員哪幾項做完了
   staff_hr_audit    修改紀錄（觸發器自己寫，前端不能改）
   min_wages         基本工資，每年一列

   🔴 身分證字號、銀行帳號加密存放：鑰匙在 vault（hr_field_key，資料庫自己產生，沒有人看過），
      表裡只有密文與遮住中間的樣子；要看全部走 admin_hr_reveal_tx，每看一次記一次
   🔴 還沒註冊會員的人也能先建檔（staff.member_id 是空的 ⇒ 登不進 POS 與後台），之後再綁
   🔴 離職＝停用不刪除：staff.deleted_at 有值、staff_hr.left_on 記離職日；人事資料卡照樣查得到
   · 權限碼 hr.read／hr.write：can() 沒有特別列的碼一律是總部與執行長，所以店長看不到
   · 九張表 RLS 開、0 policy；函式只給登入的人
   · _asset_file_ok 照 12-22 線上那一版整支重建，只多 hr 那一條
   ============================================================ */

/* ── 加密用的鑰匙：資料庫自己產生一把，放 vault ── */
do $$
begin
  if not exists (select 1 from vault.secrets where name = 'hr_field_key') then
    perform vault.create_secret(encode(extensions.gen_random_bytes(32), 'hex'), 'hr_field_key', '人事資料卡：加密身分證字號與銀行帳號');
  end if;
end $$;

create or replace function public._hr_key()
 returns text language plpgsql stable security definer set search_path to 'public'
as $function$
declare v text;
begin
  select decrypted_secret into v from vault.decrypted_secrets where name = 'hr_field_key';
  -- 鑰匙不見時要大聲失敗：拿空的鑰匙去加密會得到空值，等於安靜地把資料丟掉
  if v is null or length(v) < 32 then
    raise exception '人事資料的加密鑰匙不見了，先不要存，請找 Claude 處理' using errcode = 'P0001';
  end if;
  return v;
end $function$;

create or replace function public._hr_enc(p text)
 returns bytea language sql volatile security definer set search_path to 'public'
as $function$
  select case when nullif(btrim(p), '') is null then null
              else extensions.pgp_sym_encrypt(btrim(p), public._hr_key()) end
$function$;

create or replace function public._hr_dec(p bytea)
 returns text language sql stable security definer set search_path to 'public'
as $function$
  select case when p is null then null else extensions.pgp_sym_decrypt(p, public._hr_key()) end
$function$;

/* 遮住中間：前 a 個字與後 b 個字留著 */
create or replace function public._hr_mask(p text, a int, b int)
 returns text language sql immutable set search_path to 'public'
as $function$
  select case when nullif(btrim(p), '') is null then null
              when char_length(btrim(p)) <= a + b then repeat('*', char_length(btrim(p)))
              else left(btrim(p), a) || repeat('*', char_length(btrim(p)) - a - b) || right(btrim(p), b) end
$function$;

revoke execute on function public._hr_key(), public._hr_enc(text), public._hr_dec(bytea), public._hr_mask(text, int, int) from public, anon, authenticated;


/* ── 表 ── */
create table public.staff_hr (
  staff_id     uuid primary key references public.staff(id),
  org_id       uuid not null references public.orgs(id),
  employment   text check (employment in ('part_time', 'full_time')),
  hired_on     date,
  left_on      date,
  leave_reason text check (leave_reason in ('resign', 'layoff', 'dismiss', 'term_end', 'other')),
  leave_note   text check (char_length(leave_note) <= 200),
  gender       text check (gender in ('M', 'F', 'X')),
  birthday     date,
  id_no_enc    bytea,
  id_no_mask   text,
  domicile     text check (char_length(domicile) <= 100),
  education    text check (education in ('junior', 'senior', 'college', 'bachelor', 'master', 'other')),
  address      text check (char_length(address) <= 120),
  phone        text check (char_length(phone) <= 20),
  email        text check (char_length(email) <= 80),
  emergency_name     text check (char_length(emergency_name) <= 30),
  emergency_relation text check (char_length(emergency_relation) <= 20),
  emergency_phone    text check (char_length(emergency_phone) <= 20),
  bank_name    text check (char_length(bank_name) <= 40),
  bank_branch  text check (char_length(bank_branch) <= 40),
  bank_holder  text check (char_length(bank_holder) <= 30),
  bank_account_enc  bytea,
  bank_account_mask text,
  note         text check (char_length(note) <= 300),
  created_by_staff_id uuid references public.staff(id),
  updated_by_staff_id uuid references public.staff(id),
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now(),
  constraint staff_hr_dates_check check (left_on >= hired_on)
);
comment on table  public.staff_hr is '人事資料卡：一位店員一列（勞基法第 7 條的勞工名卡），保管到離職後五年';
comment on column public.staff_hr.id_no_enc is '身分證字號的密文；鑰匙在 vault 的 hr_field_key。要看走 admin_hr_reveal_tx';
comment on column public.staff_hr.id_no_mask is '遮住中間的樣子（A12****789），畫面平常顯示這個';
comment on column public.staff_hr.left_on is '離職日；有值時 staff.deleted_at 也有值（登不進去）';

create table public.staff_wages (
  id           uuid primary key default gen_random_uuid(),
  org_id       uuid not null references public.orgs(id),
  staff_id     uuid not null references public.staff(id),
  effective_on date not null,
  pay_type     text not null check (pay_type in ('hourly', 'monthly')),
  amount       int  not null check (amount > 0 and amount <= 1000000),
  reason       text check (char_length(reason) <= 100),
  created_by_staff_id uuid references public.staff(id),
  created_at   timestamptz not null default now(),
  deleted_at   timestamptz
);
create unique index uq_staff_wages_day on public.staff_wages (staff_id, effective_on) where deleted_at is null;
comment on table public.staff_wages is '時薪或月薪：每一次調整一列。某一天的薪資＝生效日不晚於那一天的最後一列（_staff_wage_on）';

create table public.staff_insurance (
  staff_id       uuid not null references public.staff(id),
  org_id         uuid not null references public.orgs(id),
  kind           text not null check (kind in ('accident', 'employment', 'labor', 'health', 'pension')),
  status         text not null default 'unknown' check (status in ('unknown', 'insured', 'none', 'elsewhere')),
  insured_amount int check (insured_amount > 0),
  start_on       date,
  end_on         date,
  employer_rate  numeric(4,2) check (employer_rate between 0 and 100),
  self_rate      numeric(4,2) check (self_rate between 0 and 6),
  note           text check (char_length(note) <= 100),
  updated_by_staff_id uuid references public.staff(id),
  updated_at     timestamptz not null default now(),
  primary key (staff_id, kind),
  constraint staff_insurance_dates_check check (end_on >= start_on)
);
comment on table  public.staff_insurance is '投保現況：職災、就保、勞保、健保、勞退各一列。沒有那一列＝還不知道';
comment on column public.staff_insurance.status is 'unknown 還不知道／insured 在店裡保／none 沒有保／elsewhere 在別的地方保（工會、眷屬、另一份工作）';
comment on column public.staff_insurance.employer_rate is '只有勞退用：公司提繳的百分比，法定至少 6';

create table public.staff_changes (
  id            uuid primary key default gen_random_uuid(),
  org_id        uuid not null references public.orgs(id),
  staff_id      uuid not null references public.staff(id),
  effective_on  date not null,
  from_store_id uuid references public.stores(id),
  to_store_id   uuid references public.stores(id),
  from_role     text,
  to_role       text,
  by_staff_id   uuid references public.staff(id),
  created_at    timestamptz not null default now()
);
create index idx_staff_changes on public.staff_changes (staff_id, effective_on desc);
comment on table public.staff_changes is '轉店、換角色的紀錄：staff 的門市或角色一改，觸發器自己寫一列';

create table public.staff_files (
  id          uuid primary key default gen_random_uuid(),
  org_id      uuid not null references public.orgs(id),
  staff_id    uuid not null references public.staff(id),
  kind        text not null check (kind in ('contract', 'consent', 'id_card', 'bankbook', 'health', 'cert', 'other')),
  path        text not null unique,
  name        text not null,
  doc_version text check (char_length(doc_version) <= 30),
  signed_on   date,
  expires_on  date,
  created_by_staff_id uuid references public.staff(id),
  created_at  timestamptz not null default now(),
  deleted_at  timestamptz
);
create index idx_staff_files on public.staff_files (staff_id) where deleted_at is null;
comment on table public.staff_files is '店員的契約與證件；檔案本身在不公開的 asset-files（<機構>/hr/<店員>/<檔名>）';

create table public.hr_check_items (
  id         uuid primary key default gen_random_uuid(),
  org_id     uuid not null references public.orgs(id),
  flow       text not null check (flow in ('onboard', 'offboard')),
  label      text not null check (char_length(label) between 1 and 40),
  hint       text check (char_length(hint) <= 100),
  sort       int  not null default 0,
  is_active  boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
comment on table public.hr_check_items is '到職（onboard）與離職（offboard）清單有哪些項目；用過的項目停用不刪';

create table public.staff_checks (
  staff_id   uuid not null references public.staff(id),
  item_id    uuid not null references public.hr_check_items(id),
  org_id     uuid not null references public.orgs(id),
  done_at    timestamptz not null default now(),
  done_by_staff_id uuid references public.staff(id),
  note       text check (char_length(note) <= 100),
  primary key (staff_id, item_id)
);
comment on table public.staff_checks is '到職、離職清單：有這一列＝這一項做完了；取消打勾就是刪掉這一列（修改紀錄會留）';

create table public.staff_hr_audit (
  id          bigint generated always as identity primary key,
  org_id      uuid not null references public.orgs(id),
  staff_id    uuid not null references public.staff(id),
  at          timestamptz not null default now(),
  by_staff_id uuid references public.staff(id),
  tbl         text not null,
  action      text not null,
  field       text,
  old_value   text,
  new_value   text
);
create index idx_staff_hr_audit on public.staff_hr_audit (staff_id, at desc);
comment on table public.staff_hr_audit is '人事資料的修改紀錄：觸發器自己寫，前端只讀；不刪不改。action＝add／edit／remove／reveal（看了身分證字號或銀行帳號）';

create table public.min_wages (
  effective_on date primary key,
  hourly       int not null check (hourly > 0),
  monthly      int not null check (monthly > 0),
  note         text
);
comment on table public.min_wages is '基本工資（最低工資），每年一列；時薪低於它的人事資料卡會標出來';
insert into public.min_wages (effective_on, hourly, monthly, note) values
  ('2026-01-01', 196, 29500, null),
  ('2027-01-01', 205, 30900, '2026-12-23 依媒體報導（勞動部 2026/10/16 公告），還沒從官方頁面確認');

alter table public.staff_hr        enable row level security;
alter table public.staff_wages     enable row level security;
alter table public.staff_insurance enable row level security;
alter table public.staff_changes   enable row level security;
alter table public.staff_files     enable row level security;
alter table public.hr_check_items  enable row level security;
alter table public.staff_checks    enable row level security;
alter table public.staff_hr_audit  enable row level security;
alter table public.min_wages       enable row level security;
revoke all on public.staff_hr, public.staff_wages, public.staff_insurance, public.staff_changes, public.staff_files,
  public.hr_check_items, public.staff_checks, public.staff_hr_audit, public.min_wages from public, anon, authenticated;

/* 到職、離職清單的預設項目（之後在後台可以改） */
insert into public.hr_check_items (org_id, flow, label, hint, sort)
select o.id, v.flow, v.label, v.hint, v.sort
  from public.orgs o
 cross join (values
   ('onboard', '用自己的 LINE 註冊會員，並綁到這張資料卡', '綁了才能登入 POS', 10),
   ('onboard', '人事資料填齊', '到職日、身分證字號、住址、緊急聯絡人、銀行帳號', 20),
   ('onboard', '簽勞動契約', '簽好拍照上傳到文件', 30),
   ('onboard', '簽個資同意書', null, 40),
   ('onboard', '職災保險加保', '到職當天就要保', 50),
   ('onboard', '就業保險加保', null, 60),
   ('onboard', '勞保、健保加保或確認在別處投保', null, 70),
   ('onboard', '勞退開始提繳', '公司至少提繳 6%', 80),
   ('onboard', '用自己的 LINE 登入 POS 成功', null, 90),
   ('onboard', '交付鑰匙與物品', null, 100),
   ('offboard', '結清薪資與獎金', null, 10),
   ('offboard', '結清沒休完的特休', null, 20),
   ('offboard', '收回鑰匙與物品', null, 30),
   ('offboard', '勞保、就保、職災、健保退保', null, 40),
   ('offboard', '勞退停止提繳', null, 50),
   ('offboard', '移出店裡的 LINE 群組', null, 60),
   ('offboard', '發服務證明', '本人要求時要給', 70)
 ) as v(flow, label, hint, sort)
 where o.deleted_at is null;


/* ── 某一天的薪資 ── */
create or replace function public._staff_wage_on(p_staff uuid, p_day date)
 returns table (pay_type text, amount int, effective_on date)
 language sql stable security definer set search_path to 'public'
as $function$
  select w.pay_type, w.amount, w.effective_on
    from staff_wages w
   where w.staff_id = p_staff and w.deleted_at is null and w.effective_on <= p_day
   order by w.effective_on desc limit 1
$function$;

/* ── 修改紀錄：六張表共用一支觸發器 ── */
create or replace function public._staff_hr_audit()
 returns trigger language plpgsql security definer set search_path to 'public'
as $function$
declare
  v_me   uuid  := (select staff_id from public.current_staff());
  v_o    jsonb := case when tg_op in ('UPDATE', 'DELETE') then to_jsonb(old) end;
  v_n    jsonb := case when tg_op in ('INSERT', 'UPDATE') then to_jsonb(new) end;
  v_row  jsonb := coalesce(v_n, v_o);
  v_sid  uuid  := case when tg_table_name = 'staff' then (v_row->>'id')::uuid else (v_row->>'staff_id')::uuid end;
  v_org  uuid  := (v_row->>'org_id')::uuid;
  -- 不記的欄位：識別碼、時間、密文（遮住的樣子照記）、登入綁定
  v_skip text[] := array['id', 'org_id', 'staff_id', 'created_at', 'updated_at', 'created_by', 'updated_by', 'created_by_staff_id',
                         'updated_by_staff_id', 'done_by_staff_id', 'done_at', 'id_no_enc', 'bank_account_enc', 'auth_uid', 'referral_code', 'path'];
  k text;
begin
  if tg_op = 'INSERT' then
    insert into staff_hr_audit (org_id, staff_id, by_staff_id, tbl, action, new_value)
    values (v_org, v_sid, v_me, tg_table_name, 'add', nullif(jsonb_strip_nulls(v_n - v_skip)::text, '{}'));
  elsif tg_op = 'DELETE' then
    insert into staff_hr_audit (org_id, staff_id, by_staff_id, tbl, action, old_value)
    values (v_org, v_sid, v_me, tg_table_name, 'remove', nullif(jsonb_strip_nulls(v_o - v_skip)::text, '{}'));
  else
    for k in select x from jsonb_object_keys(v_n) as x where x <> all (v_skip) loop
      if (v_o -> k) is distinct from (v_n -> k) then
        insert into staff_hr_audit (org_id, staff_id, by_staff_id, tbl, action, field, old_value, new_value)
        values (v_org, v_sid, v_me, tg_table_name, 'edit', k, v_o ->> k, v_n ->> k);
      end if;
    end loop;
    -- 門市或角色一改，另外記一列異動（日後薪資與獎金要知道哪一天起在哪間店）
    if tg_table_name = 'staff'
       and ((v_o ->> 'role') is distinct from (v_n ->> 'role') or (v_o ->> 'store_id') is distinct from (v_n ->> 'store_id')) then
      insert into staff_changes (org_id, staff_id, effective_on, from_store_id, to_store_id, from_role, to_role, by_staff_id)
      values (v_org, v_sid, (now() at time zone 'Asia/Taipei')::date, (v_o ->> 'store_id')::uuid, (v_n ->> 'store_id')::uuid,
              v_o ->> 'role', v_n ->> 'role', v_me);
    end if;
  end if;
  return null;
end $function$;
revoke execute on function public._staff_hr_audit(), public._staff_wage_on(uuid, date) from public, anon, authenticated;

create trigger trg_staff_audit           after insert or update           on public.staff           for each row execute function public._staff_hr_audit();
create trigger trg_staff_hr_audit        after insert or update or delete on public.staff_hr        for each row execute function public._staff_hr_audit();
create trigger trg_staff_wages_audit     after insert or update or delete on public.staff_wages     for each row execute function public._staff_hr_audit();
create trigger trg_staff_insurance_audit after insert or update or delete on public.staff_insurance for each row execute function public._staff_hr_audit();
create trigger trg_staff_files_audit     after insert or update or delete on public.staff_files     for each row execute function public._staff_hr_audit();
create trigger trg_staff_checks_audit    after insert or update or delete on public.staff_checks    for each row execute function public._staff_hr_audit();


/* ── 清單：所有店員（含已離職），加上時薪、投保、資料缺幾項 ── */
create or replace function public.admin_hr_staff_tx()
 returns jsonb language plpgsql stable security definer set search_path to 'public'
as $function$
declare
  v_org   uuid := public.current_org_id();
  v_today date := (now() at time zone 'Asia/Taipei')::date;
  v_min   record;
  v_next  record;
begin
  if not coalesce(public.can('hr.read'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長看得到人事資料');
  end if;
  select * into v_min  from min_wages where effective_on <= v_today order by effective_on desc limit 1;
  select * into v_next from min_wages where effective_on >  v_today order by effective_on limit 1;

  return jsonb_build_object('ok', true, 'today', v_today,
    'min', case when v_min.effective_on is not null
                then jsonb_build_object('effective_on', v_min.effective_on, 'hourly', v_min.hourly, 'monthly', v_min.monthly) end,
    'next_min', case when v_next.effective_on is not null
                then jsonb_build_object('effective_on', v_next.effective_on, 'hourly', v_next.hourly, 'monthly', v_next.monthly, 'note', v_next.note) end,
    'check_items', (select coalesce(jsonb_agg(jsonb_build_object('id', i.id, 'flow', i.flow, 'label', i.label, 'hint', i.hint, 'sort', i.sort, 'active', i.is_active)
                                              order by i.flow desc, i.sort, i.label), '[]'::jsonb)
                      from hr_check_items i where i.org_id = v_org),
    'rows', coalesce((
      select jsonb_agg(to_jsonb(x) order by x.gone, x.role_sort, x.name)
        from (
          select s.id as staff_id, s.name, s.role, s.store_id, st.name as store_name, s.member_id,
                 m.display_name as nickname, coalesce(h.phone, m.phone) as phone,
                 (m.line_user_id is not null) as has_line,
                 (select u.last_sign_in_at from auth.users u where u.id = s.auth_uid) as last_sign_in_at,
                 s.created_at, (s.deleted_at is not null) as gone,
                 (s.member_id is null and s.auth_uid is not null) as sys,   -- 用 Email 登入的系統帳號，不是一個要建人事資料的人
                 h.employment, h.hired_on, h.left_on, h.leave_reason,
                 w.pay_type, w.amount as wage, w.effective_on as wage_on,
                 coalesce(w.pay_type = 'hourly' and w.amount < v_min.hourly, false) as below_min,
                 coalesce(wn.pay_type = 'hourly' and wn.amount < v_next.hourly, false) as below_next,
                 ins.insured, 5 - ins.known as ins_unknown,
                 (select count(*) from staff_files f where f.staff_id = s.id and f.deleted_at is null) as files,
                 (select count(*) from staff_checks c join hr_check_items i on i.id = c.item_id
                   where c.staff_id = s.id and i.flow = 'onboard' and i.is_active) as onboard_done,
                 (select count(*) from staff_checks c join hr_check_items i on i.id = c.item_id
                   where c.staff_id = s.id and i.flow = 'offboard' and i.is_active) as offboard_done,
                 ( (h.hired_on is null)::int + (h.employment is null)::int + (h.birthday is null)::int + (h.gender is null)::int
                 + (h.id_no_enc is null)::int + (h.address is null)::int + (h.emergency_name is null)::int + (w.amount is null)::int ) as missing,
                 case s.role when 'owner' then 1 when 'hq' then 2 when 'manager' then 3 else 4 end as role_sort
            from staff s
            left join members m  on m.id = s.member_id and m.deleted_at is null
            left join stores  st on st.id = s.store_id
            left join staff_hr h on h.staff_id = s.id
            left join lateral public._staff_wage_on(s.id, v_today) w on true
            left join lateral public._staff_wage_on(s.id, v_next.effective_on) wn on true
            left join lateral (select count(*) filter (where i.status = 'insured') as insured,
                                      count(*) filter (where i.status <> 'unknown') as known
                                 from staff_insurance i where i.staff_id = s.id) ins on true
           where s.org_id = v_org
        ) x), '[]'::jsonb));
end $function$;

/* ── 一張人事資料卡 ── */
create or replace function public.admin_hr_card_tx(p_staff uuid)
 returns jsonb language plpgsql stable security definer set search_path to 'public'
as $function$
declare
  v_org   uuid := public.current_org_id();
  v_today date := (now() at time zone 'Asia/Taipei')::date;
  v_s     jsonb;
begin
  if not coalesce(public.can('hr.read'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長看得到人事資料');
  end if;
  select to_jsonb(x) into v_s from (
    select s.id as staff_id, s.name, s.role, s.store_id, st.name as store_name, s.member_id,
           m.display_name as nickname, m.phone as member_phone, (m.line_user_id is not null) as has_line,
           (select u.last_sign_in_at from auth.users u where u.id = s.auth_uid) as last_sign_in_at,
           s.created_at, (s.deleted_at is not null) as gone, s.deleted_at as gone_at,
           (s.member_id is null and s.auth_uid is not null) as sys, (s.auth_uid is not null) as signed_in,
           h.employment, h.hired_on, h.left_on, h.leave_reason, h.leave_note, h.gender, h.birthday, h.id_no_mask,
           h.domicile, h.education, h.address, h.phone, h.email,
           h.emergency_name, h.emergency_relation, h.emergency_phone,
           h.bank_name, h.bank_branch, h.bank_holder, h.bank_account_mask, h.note
      from staff s
      left join members m  on m.id = s.member_id and m.deleted_at is null
      left join stores  st on st.id = s.store_id
      left join staff_hr h on h.staff_id = s.id
     where s.id = p_staff and s.org_id = v_org) x;
  if v_s is null then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這位店員，請重新整理');
  end if;

  return jsonb_build_object('ok', true, 'today', v_today, 'staff', v_s,
    'wages', (select coalesce(jsonb_agg(jsonb_build_object('id', w.id, 'effective_on', w.effective_on, 'pay_type', w.pay_type, 'amount', w.amount,
                                                           'reason', w.reason, 'by', b.name, 'at', w.created_at) order by w.effective_on desc), '[]'::jsonb)
                from staff_wages w left join staff b on b.id = w.created_by_staff_id
               where w.staff_id = p_staff and w.deleted_at is null),
    'insurance', (select jsonb_agg(jsonb_build_object('kind', k.kind, 'status', coalesce(i.status, 'unknown'), 'insured_amount', i.insured_amount,
                                                      'start_on', i.start_on, 'end_on', i.end_on, 'employer_rate', i.employer_rate,
                                                      'self_rate', i.self_rate, 'note', i.note) order by k.ord)
                    from unnest(array['accident', 'employment', 'labor', 'health', 'pension']) with ordinality as k(kind, ord)
                    left join staff_insurance i on i.staff_id = p_staff and i.kind = k.kind),
    'changes', (select coalesce(jsonb_agg(jsonb_build_object('effective_on', c.effective_on, 'from_store', fs.name, 'to_store', ts.name,
                                                             'from_role', c.from_role, 'to_role', c.to_role, 'by', b.name) order by c.effective_on desc, c.created_at desc), '[]'::jsonb)
                  from staff_changes c
                  left join stores fs on fs.id = c.from_store_id left join stores ts on ts.id = c.to_store_id
                  left join staff b on b.id = c.by_staff_id
                 where c.staff_id = p_staff),
    'files', (select coalesce(jsonb_agg(jsonb_build_object('id', f.id, 'kind', f.kind, 'path', f.path, 'name', f.name, 'doc_version', f.doc_version,
                                                           'signed_on', f.signed_on, 'expires_on', f.expires_on, 'by', b.name, 'at', f.created_at)
                                        order by f.created_at desc), '[]'::jsonb)
                from staff_files f left join staff b on b.id = f.created_by_staff_id
               where f.staff_id = p_staff and f.deleted_at is null),
    'checks', (select coalesce(jsonb_agg(jsonb_build_object('item_id', c.item_id, 'done_at', c.done_at, 'by', b.name, 'note', c.note)), '[]'::jsonb)
                 from staff_checks c left join staff b on b.id = c.done_by_staff_id
                where c.staff_id = p_staff),
    'audit', (select coalesce(jsonb_agg(to_jsonb(a) order by a.at desc, a.id desc), '[]'::jsonb)
                from (select u.id, u.at, b.name as by, u.tbl, u.action, u.field, u.old_value, u.new_value
                        from staff_hr_audit u left join staff b on b.id = u.by_staff_id
                       where u.staff_id = p_staff
                       order by u.at desc, u.id desc limit 200) a));
end $function$;

/* ── 先建檔：還沒註冊會員的人（或已經離職、要補資料的人）── */
create or replace function public.admin_hr_create_tx(p_data jsonb)
 returns jsonb language plpgsql security definer set search_path to 'public'
as $function$
declare
  v_org   uuid := public.current_org_id();
  v_me    uuid := (select staff_id from public.current_staff());
  v_name  text := nullif(btrim(coalesce(p_data->>'name', '')), '');
  v_role  text := coalesce(nullif(p_data->>'role', ''), 'floor');
  v_store uuid := nullif(p_data->>'store_id', '')::uuid;
  v_hired date := nullif(p_data->>'hired_on', '')::date;
  v_emp   text := nullif(p_data->>'employment', '');
  v_id    uuid;
begin
  if not coalesce(public.can('staff.write'), false) or not coalesce(public.can('hr.write'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長可以新增店員');
  end if;
  if v_name is null then return jsonb_build_object('ok', false, 'reason', 'name_required', 'message', '請填真實姓名'); end if;
  if v_role not in ('floor', 'manager') then
    return jsonb_build_object('ok', false, 'reason', 'invalid_role', 'message', '還沒綁 LINE 的人只能先建成店員或店長');
  end if;
  if v_emp is not null and v_emp not in ('part_time', 'full_time') then
    return jsonb_build_object('ok', false, 'reason', 'bad_employment', 'message', '請選正職或兼職'); end if;
  if v_store is not null and not exists (select 1 from stores where id = v_store and org_id = v_org and deleted_at is null and not coalesce(is_virtual, false)) then
    return jsonb_build_object('ok', false, 'reason', 'store_not_found', 'message', '找不到這間門市'); end if;

  insert into staff (org_id, store_id, name, role, created_by, updated_by)
  values (v_org, v_store, left(v_name, 30), v_role, v_me, v_me) returning id into v_id;
  insert into staff_hr (staff_id, org_id, employment, hired_on, created_by_staff_id, updated_by_staff_id)
  values (v_id, v_org, v_emp, v_hired, v_me, v_me);
  return jsonb_build_object('ok', true, 'staff_id', v_id);
end $function$;

/* ── 綁上會員（＝綁上他的 LINE，之後才登得進 POS）── */
create or replace function public.admin_hr_link_member_tx(p_staff uuid, p_member uuid)
 returns jsonb language plpgsql security definer set search_path to 'public'
as $function$
declare
  v_org uuid := public.current_org_id();
  v_me  uuid := (select staff_id from public.current_staff());
  v_s   record;
begin
  if not coalesce(public.can('staff.write'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長可以設定店員');
  end if;
  select s.id, s.member_id, s.store_id, s.auth_uid, s.deleted_at into v_s from staff s where s.id = p_staff and s.org_id = v_org;
  if v_s.id is null then return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這位店員，請重新整理'); end if;
  if v_s.deleted_at is not null then return jsonb_build_object('ok', false, 'reason', 'gone', 'message', '他已經離職，先辦復職再綁'); end if;
  -- 已經登入過的不能換人：換了等於把這個身分過去的操作紀錄交給另一個人
  if v_s.auth_uid is not null then
    return jsonb_build_object('ok', false, 'reason', 'signed_in', 'message', '他已經用這個身分登入過，不能換成另一個會員');
  end if;
  if not exists (select 1 from members m where m.id = p_member and m.org_id = v_org and m.deleted_at is null) then
    return jsonb_build_object('ok', false, 'reason', 'member_not_found', 'message', '找不到這位會員'); end if;
  if exists (select 1 from staff s where s.member_id = p_member and s.id <> p_staff and s.deleted_at is null
                and s.store_id is not distinct from v_s.store_id) then
    return jsonb_build_object('ok', false, 'reason', 'duplicate', 'message', '這位會員在這間門市已經是店員了'); end if;

  update staff set member_id = p_member, updated_at = now(), updated_by = v_me where id = p_staff;
  return jsonb_build_object('ok', true, 'staff_id', p_staff,
    'has_line', (select m.line_user_id is not null from members m where m.id = p_member));
end $function$;

/* ── 存人事資料卡 ──
   p_data 有 id_no／bank_account 這個鍵才動那一格（空字串＝清掉）；沒有這個鍵＝不動。其他欄位整張表單一起存 */
create or replace function public.admin_hr_save_tx(p_staff uuid, p_data jsonb)
 returns jsonb language plpgsql security definer set search_path to 'public'
as $function$
declare
  v_org   uuid := public.current_org_id();
  v_me    uuid := (select staff_id from public.current_staff());
  v_today date := (now() at time zone 'Asia/Taipei')::date;
  v_emp   text := nullif(p_data->>'employment', '');
  v_hired date := nullif(p_data->>'hired_on', '')::date;
  v_gen   text := nullif(p_data->>'gender', '');
  v_birth date := nullif(p_data->>'birthday', '')::date;
  v_edu   text := nullif(p_data->>'education', '');
  v_idno  text := upper(regexp_replace(coalesce(p_data->>'id_no', ''), '\s', '', 'g'));
  v_acct  text := regexp_replace(coalesce(p_data->>'bank_account', ''), '[\s-]', '', 'g');
  v_left  date;
begin
  if not coalesce(public.can('hr.write'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長可以改人事資料');
  end if;
  if not exists (select 1 from staff where id = p_staff and org_id = v_org) then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這位店員，請重新整理'); end if;
  if v_emp is not null and v_emp not in ('part_time', 'full_time') then
    return jsonb_build_object('ok', false, 'reason', 'bad_employment', 'message', '請選正職或兼職'); end if;
  if v_gen is not null and v_gen not in ('M', 'F', 'X') then
    return jsonb_build_object('ok', false, 'reason', 'bad_gender', 'message', '性別請從選項裡選'); end if;
  if v_edu is not null and v_edu not in ('junior', 'senior', 'college', 'bachelor', 'master', 'other') then
    return jsonb_build_object('ok', false, 'reason', 'bad_education', 'message', '學歷請從選項裡選'); end if;
  if v_birth is not null and (v_birth >= v_today or v_birth < date '1900-01-01') then
    return jsonb_build_object('ok', false, 'reason', 'bad_birthday', 'message', '生日不對，請再看一次'); end if;
  if v_birth is not null and v_hired is not null and v_hired < v_birth + interval '15 years' then
    return jsonb_build_object('ok', false, 'reason', 'too_young', 'message', '到職那天還沒滿 15 歲，生日或到職日請再看一次'); end if;
  select left_on into v_left from staff_hr where staff_id = p_staff;
  if v_left is not null and v_hired is not null and v_hired > v_left then
    return jsonb_build_object('ok', false, 'reason', 'bad_dates', 'message', '到職日不能晚於離職日'); end if;
  if p_data ? 'id_no' and v_idno <> '' and v_idno !~ '^[A-Z][A-Z0-9][0-9]{8}$' then
    return jsonb_build_object('ok', false, 'reason', 'bad_id_no', 'message', '身分證字號或居留證號是 1 個英文字母加 9 碼，請再看一次'); end if;
  if p_data ? 'bank_account' and v_acct <> '' and v_acct !~ '^[0-9]{6,20}$' then
    return jsonb_build_object('ok', false, 'reason', 'bad_account', 'message', '銀行帳號只能是 6 到 20 位數字'); end if;

  insert into staff_hr (staff_id, org_id, created_by_staff_id, updated_by_staff_id)
  values (p_staff, v_org, v_me, v_me) on conflict (staff_id) do nothing;

  update staff_hr set
         employment = v_emp, hired_on = v_hired, gender = v_gen, birthday = v_birth, education = v_edu,
         domicile = left(nullif(btrim(p_data->>'domicile'), ''), 100),
         address  = left(nullif(btrim(p_data->>'address'), ''), 120),
         phone    = left(nullif(btrim(p_data->>'phone'), ''), 20),
         email    = left(nullif(btrim(p_data->>'email'), ''), 80),
         emergency_name     = left(nullif(btrim(p_data->>'emergency_name'), ''), 30),
         emergency_relation = left(nullif(btrim(p_data->>'emergency_relation'), ''), 20),
         emergency_phone    = left(nullif(btrim(p_data->>'emergency_phone'), ''), 20),
         bank_name   = left(nullif(btrim(p_data->>'bank_name'), ''), 40),
         bank_branch = left(nullif(btrim(p_data->>'bank_branch'), ''), 40),
         bank_holder = left(nullif(btrim(p_data->>'bank_holder'), ''), 30),
         note        = left(nullif(btrim(p_data->>'note'), ''), 300),
         id_no_enc  = case when p_data ? 'id_no' then public._hr_enc(v_idno) else id_no_enc end,
         id_no_mask = case when p_data ? 'id_no' then public._hr_mask(v_idno, 3, 3) else id_no_mask end,
         bank_account_enc  = case when p_data ? 'bank_account' then public._hr_enc(v_acct) else bank_account_enc end,
         bank_account_mask = case when p_data ? 'bank_account' then public._hr_mask(v_acct, 0, 4) else bank_account_mask end,
         updated_by_staff_id = v_me, updated_at = now()
   where staff_id = p_staff;
  return jsonb_build_object('ok', true, 'staff_id', p_staff);
end $function$;

/* ── 看完整的身分證字號或銀行帳號：每看一次記一次 ── */
create or replace function public.admin_hr_reveal_tx(p_staff uuid, p_field text)
 returns jsonb language plpgsql security definer set search_path to 'public'
as $function$
declare
  v_org uuid := public.current_org_id();
  v_me  uuid := (select staff_id from public.current_staff());
  v_val text;
begin
  if not coalesce(public.can('hr.read'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長看得到');
  end if;
  if p_field is null or p_field not in ('id_no', 'bank_account') then
    return jsonb_build_object('ok', false, 'reason', 'bad_field', 'message', '只能看身分證字號或銀行帳號'); end if;
  select public._hr_dec(case p_field when 'id_no' then h.id_no_enc else h.bank_account_enc end) into v_val
    from staff_hr h where h.staff_id = p_staff and h.org_id = v_org;
  if v_val is null then return jsonb_build_object('ok', false, 'reason', 'empty', 'message', '這一格還沒填'); end if;
  insert into staff_hr_audit (org_id, staff_id, by_staff_id, tbl, action, field) values (v_org, p_staff, v_me, 'staff_hr', 'reveal', p_field);
  return jsonb_build_object('ok', true, 'value', v_val);
end $function$;

/* ── 時薪／月薪：新增或修改一筆 ── */
create or replace function public.admin_hr_wage_save_tx(p_staff uuid, p_data jsonb)
 returns jsonb language plpgsql security definer set search_path to 'public'
as $function$
declare
  v_org  uuid := public.current_org_id();
  v_me   uuid := (select staff_id from public.current_staff());
  v_id   uuid := nullif(p_data->>'id', '')::uuid;
  v_day  date := nullif(p_data->>'effective_on', '')::date;
  v_type text := p_data->>'pay_type';
  v_amt  numeric := nullif(p_data->>'amount', '')::numeric;
  v_min  int;
begin
  if not coalesce(public.can('hr.write'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長可以改薪資');
  end if;
  if not exists (select 1 from staff where id = p_staff and org_id = v_org) then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這位店員，請重新整理'); end if;
  if v_day is null then return jsonb_build_object('ok', false, 'reason', 'no_day', 'message', '請填哪一天開始生效'); end if;
  if v_type is null or v_type not in ('hourly', 'monthly') then
    return jsonb_build_object('ok', false, 'reason', 'bad_type', 'message', '請選時薪或月薪'); end if;
  if v_amt is null or v_amt <= 0 or v_amt <> trunc(v_amt) or v_amt > 1000000 then
    return jsonb_build_object('ok', false, 'reason', 'bad_amount', 'message', '金額要是大於 0 的整數'); end if;
  -- 時薪不能低於那一天的基本工資（月薪不擋：兼職的月薪照工時比例算，可以低於全職的基本工資）
  select hourly into v_min from min_wages where effective_on <= v_day order by effective_on desc limit 1;
  if v_type = 'hourly' and v_min is not null and v_amt < v_min then
    return jsonb_build_object('ok', false, 'reason', 'below_min', 'min', v_min, 'message', '時薪不能低於那一天的基本工資 ' || v_min || ' 元'); end if;
  if exists (select 1 from staff_wages w where w.staff_id = p_staff and w.effective_on = v_day and w.deleted_at is null and w.id is distinct from v_id) then
    return jsonb_build_object('ok', false, 'reason', 'dup_day', 'message', '這一天已經有一筆了，改那一筆就好'); end if;

  if v_id is null then
    insert into staff_wages (org_id, staff_id, effective_on, pay_type, amount, reason, created_by_staff_id)
    values (v_org, p_staff, v_day, v_type, v_amt::int, left(nullif(btrim(p_data->>'reason'), ''), 100), v_me) returning id into v_id;
  else
    update staff_wages set effective_on = v_day, pay_type = v_type, amount = v_amt::int, reason = left(nullif(btrim(p_data->>'reason'), ''), 100)
     where id = v_id and staff_id = p_staff and org_id = v_org and deleted_at is null returning id into v_id;
    if v_id is null then return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這一筆，請重新整理'); end if;
  end if;
  return jsonb_build_object('ok', true, 'id', v_id);
end $function$;

create or replace function public.admin_hr_wage_delete_tx(p_id uuid)
 returns jsonb language plpgsql security definer set search_path to 'public'
as $function$
declare v_id uuid;
begin
  if not coalesce(public.can('hr.write'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長可以改薪資');
  end if;
  update staff_wages set deleted_at = now() where id = p_id and org_id = public.current_org_id() and deleted_at is null returning id into v_id;
  if v_id is null then return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這一筆，可能已經刪掉了'); end if;
  return jsonb_build_object('ok', true, 'id', v_id);
end $function$;

/* ── 基本工資調整：把那一天時薪低於基本工資的在職店員，一次調到基本工資 ── */
create or replace function public.admin_hr_raise_to_min_tx(p_day date)
 returns jsonb language plpgsql security definer set search_path to 'public'
as $function$
declare
  v_org  uuid := public.current_org_id();
  v_me   uuid := (select staff_id from public.current_staff());
  v_min  int;
  v_names text[] := '{}';
  r record;
begin
  if not coalesce(public.can('hr.write'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長可以改薪資');
  end if;
  if p_day is null then return jsonb_build_object('ok', false, 'reason', 'no_day', 'message', '請給生效日'); end if;
  select hourly into v_min from min_wages where effective_on <= p_day order by effective_on desc limit 1;
  if v_min is null then return jsonb_build_object('ok', false, 'reason', 'no_min', 'message', '那一天的基本工資還沒登記'); end if;

  for r in
    select s.id, s.name
      from staff s
      join lateral public._staff_wage_on(s.id, p_day) w on true
     where s.org_id = v_org and s.deleted_at is null and w.pay_type = 'hourly' and w.amount < v_min
     order by s.name
  loop
    update staff_wages set amount = v_min, reason = '基本工資調整'
     where staff_id = r.id and effective_on = p_day and deleted_at is null;
    if not found then
      insert into staff_wages (org_id, staff_id, effective_on, pay_type, amount, reason, created_by_staff_id)
      values (v_org, r.id, p_day, 'hourly', v_min, '基本工資調整', v_me);
    end if;
    v_names := v_names || r.name;
  end loop;
  return jsonb_build_object('ok', true, 'n', coalesce(array_length(v_names, 1), 0), 'names', to_jsonb(v_names), 'hourly', v_min);
end $function$;

/* ── 投保：五種一起存 ── */
create or replace function public.admin_hr_insurance_save_tx(p_staff uuid, p_rows jsonb)
 returns jsonb language plpgsql security definer set search_path to 'public'
as $function$
declare
  v_org uuid := public.current_org_id();
  v_me  uuid := (select staff_id from public.current_staff());
  r jsonb; v_kind text; v_status text; v_amt numeric; v_start date; v_end date; v_er numeric; v_sr numeric;
begin
  if not coalesce(public.can('hr.write'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長可以改投保資料');
  end if;
  if not exists (select 1 from staff where id = p_staff and org_id = v_org) then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這位店員，請重新整理'); end if;
  if p_rows is null or jsonb_typeof(p_rows) <> 'array' then
    return jsonb_build_object('ok', false, 'reason', 'bad_rows', 'message', '資料格式不對，請重新整理再試'); end if;

  -- 先全部檢查過再寫，不會存到一半
  for r in select * from jsonb_array_elements(p_rows) loop
    v_kind := r->>'kind'; v_status := coalesce(nullif(r->>'status', ''), 'unknown');
    v_amt := nullif(r->>'insured_amount', '')::numeric; v_start := nullif(r->>'start_on', '')::date; v_end := nullif(r->>'end_on', '')::date;
    v_er := nullif(r->>'employer_rate', '')::numeric; v_sr := nullif(r->>'self_rate', '')::numeric;
    if v_kind is null or v_kind not in ('accident', 'employment', 'labor', 'health', 'pension') then
      return jsonb_build_object('ok', false, 'reason', 'bad_kind', 'message', '保險種類不對，請重新整理再試'); end if;
    if v_status not in ('unknown', 'insured', 'none', 'elsewhere') then
      return jsonb_build_object('ok', false, 'reason', 'bad_status', 'message', '請從選項裡選有沒有保'); end if;
    if v_amt is not null and (v_amt <= 0 or v_amt <> trunc(v_amt) or v_amt > 1000000) then
      return jsonb_build_object('ok', false, 'reason', 'bad_amount', 'kind', v_kind, 'message', '投保薪資要是大於 0 的整數'); end if;
    if v_end < v_start then
      return jsonb_build_object('ok', false, 'reason', 'bad_dates', 'kind', v_kind, 'message', '退保日不能早於加保日'); end if;
    if v_kind = 'pension' and v_status = 'insured' and coalesce(v_er, 6) < 6 then
      return jsonb_build_object('ok', false, 'reason', 'low_rate', 'message', '勞退公司提繳不能低於 6%'); end if;
    if v_er not between 0 and 100 or v_sr not between 0 and 6 then
      return jsonb_build_object('ok', false, 'reason', 'bad_rate', 'message', '勞退自己提繳是 0 到 6%'); end if;
  end loop;

  for r in select * from jsonb_array_elements(p_rows) loop
    v_kind := r->>'kind'; v_status := coalesce(nullif(r->>'status', ''), 'unknown');
    insert into staff_insurance (staff_id, org_id, kind, status, insured_amount, start_on, end_on, employer_rate, self_rate, note, updated_by_staff_id)
    values (p_staff, v_org, v_kind, v_status,
            case when v_status = 'insured' then nullif(r->>'insured_amount', '')::numeric::int end,
            case when v_status = 'insured' then nullif(r->>'start_on', '')::date end,
            case when v_status = 'insured' then nullif(r->>'end_on', '')::date end,
            case when v_status = 'insured' and v_kind = 'pension' then coalesce(nullif(r->>'employer_rate', '')::numeric, 6) end,
            case when v_status = 'insured' and v_kind = 'pension' then nullif(r->>'self_rate', '')::numeric end,
            left(nullif(btrim(r->>'note'), ''), 100), v_me)
    on conflict (staff_id, kind) do update
       set status = excluded.status, insured_amount = excluded.insured_amount, start_on = excluded.start_on, end_on = excluded.end_on,
           employer_rate = excluded.employer_rate, self_rate = excluded.self_rate, note = excluded.note,
           updated_by_staff_id = v_me, updated_at = now();
  end loop;
  return jsonb_build_object('ok', true, 'staff_id', p_staff);
end $function$;

/* ── 文件 ── */
create or replace function public.admin_hr_file_add_tx(p_staff uuid, p_path text, p_data jsonb)
 returns jsonb language plpgsql security definer set search_path to 'public'
as $function$
declare
  v_org  uuid := public.current_org_id();
  v_kind text := coalesce(nullif(p_data->>'kind', ''), 'other');
  v_sign date := nullif(p_data->>'signed_on', '')::date;
  v_exp  date := nullif(p_data->>'expires_on', '')::date;
  v_id   uuid;
begin
  if not coalesce(public.can('hr.write'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長可以附文件');
  end if;
  if not exists (select 1 from staff where id = p_staff and org_id = v_org) then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這位店員，請重新整理'); end if;
  if v_kind not in ('contract', 'consent', 'id_card', 'bankbook', 'health', 'cert', 'other') then
    return jsonb_build_object('ok', false, 'reason', 'bad_kind', 'message', '請選文件種類'); end if;
  if p_path is null or p_path not like v_org::text || '/hr/' || p_staff::text || '/%' then
    return jsonb_build_object('ok', false, 'reason', 'bad_path', 'message', '檔案位置不對，請重新上傳'); end if;
  insert into staff_files (org_id, staff_id, kind, path, name, doc_version, signed_on, expires_on, created_by_staff_id)
  values (v_org, p_staff, v_kind, p_path, left(coalesce(nullif(btrim(p_data->>'name'), ''), '文件'), 200),
          left(nullif(btrim(p_data->>'doc_version'), ''), 30), v_sign, v_exp, (select staff_id from public.current_staff()))
  returning id into v_id;
  return jsonb_build_object('ok', true, 'id', v_id);
end $function$;

create or replace function public.admin_hr_file_delete_tx(p_file uuid)
 returns jsonb language plpgsql security definer set search_path to 'public'
as $function$
declare v_path text;
begin
  if not coalesce(public.can('hr.write'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長可以刪除文件');
  end if;
  update staff_files set deleted_at = now() where id = p_file and org_id = public.current_org_id() and deleted_at is null returning path into v_path;
  if v_path is null then return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這個檔案，可能已經刪掉了'); end if;
  return jsonb_build_object('ok', true, 'path', v_path);
end $function$;

/* ── 到職、離職清單：打勾或取消 ── */
create or replace function public.admin_hr_check_set_tx(p_staff uuid, p_item uuid, p_done boolean, p_note text default null)
 returns jsonb language plpgsql security definer set search_path to 'public'
as $function$
declare v_org uuid := public.current_org_id(); v_me uuid := (select staff_id from public.current_staff());
begin
  if not coalesce(public.can('hr.write'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長可以勾這張清單');
  end if;
  if not exists (select 1 from staff where id = p_staff and org_id = v_org)
     or not exists (select 1 from hr_check_items where id = p_item and org_id = v_org) then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這一項，請重新整理'); end if;
  if coalesce(p_done, false) then
    insert into staff_checks (staff_id, item_id, org_id, done_by_staff_id, note)
    values (p_staff, p_item, v_org, v_me, left(nullif(btrim(p_note), ''), 100))
    on conflict (staff_id, item_id) do update set note = excluded.note;
  else
    delete from staff_checks where staff_id = p_staff and item_id = p_item;
  end if;
  return jsonb_build_object('ok', true, 'done', coalesce(p_done, false));
end $function$;

/* ── 清單的項目：新增、改名、停用 ── */
create or replace function public.admin_hr_check_item_save_tx(p_id uuid, p_data jsonb)
 returns jsonb language plpgsql security definer set search_path to 'public'
as $function$
declare
  v_org   uuid := public.current_org_id();
  v_label text := btrim(coalesce(p_data->>'label', ''));
  v_flow  text := p_data->>'flow';
  v_id    uuid;
begin
  if not coalesce(public.can('hr.write'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長可以改清單');
  end if;
  if v_label = '' or char_length(v_label) > 40 then
    return jsonb_build_object('ok', false, 'reason', 'bad_label', 'message', '項目名稱要填，最多 40 個字'); end if;
  if p_id is null then
    if v_flow is null or v_flow not in ('onboard', 'offboard') then
      return jsonb_build_object('ok', false, 'reason', 'bad_flow', 'message', '請選到職或離職'); end if;
    insert into hr_check_items (org_id, flow, label, hint, sort, is_active)
    values (v_org, v_flow, v_label, left(nullif(btrim(p_data->>'hint'), ''), 100), coalesce(nullif(p_data->>'sort', '')::int, 999), coalesce((p_data->>'active')::boolean, true))
    returning id into v_id;
  else
    update hr_check_items set label = v_label, hint = left(nullif(btrim(p_data->>'hint'), ''), 100),
           sort = coalesce(nullif(p_data->>'sort', '')::int, sort), is_active = coalesce((p_data->>'active')::boolean, is_active), updated_at = now()
     where id = p_id and org_id = v_org returning id into v_id;
    if v_id is null then return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這一項，請重新整理'); end if;
  end if;
  return jsonb_build_object('ok', true, 'id', v_id);
end $function$;

/* ── 辦離職：記離職日與原因，同時收回登入 ── */
create or replace function public.admin_hr_leave_tx(p_staff uuid, p_data jsonb)
 returns jsonb language plpgsql security definer set search_path to 'public'
as $function$
declare
  v_org    uuid := public.current_org_id();
  v_me     uuid := (select staff_id from public.current_staff());
  v_today  date := (now() at time zone 'Asia/Taipei')::date;
  v_left   date := nullif(p_data->>'left_on', '')::date;
  v_reason text := nullif(p_data->>'reason', '');
  v_hired  date;
  v_gone   timestamptz;
  v_found  boolean;
begin
  if not coalesce(public.can('staff.write'), false) or not coalesce(public.can('hr.write'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長可以辦離職');
  end if;
  select true, s.deleted_at into v_found, v_gone from staff s where s.id = p_staff and s.org_id = v_org;
  if not coalesce(v_found, false) then return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這位店員，請重新整理'); end if;
  if p_staff = v_me then return jsonb_build_object('ok', false, 'reason', 'self', 'message', '不能辦自己的離職，請另一位總部或執行長處理'); end if;
  if v_left is null then return jsonb_build_object('ok', false, 'reason', 'no_day', 'message', '請填離職日（最後上班那一天）'); end if;
  if v_left > v_today then return jsonb_build_object('ok', false, 'reason', 'future', 'message', '離職日還沒到；到了那天再辦，在那之前他還要登入 POS'); end if;
  if v_reason is null or v_reason not in ('resign', 'layoff', 'dismiss', 'term_end', 'other') then
    return jsonb_build_object('ok', false, 'reason', 'bad_reason', 'message', '請選離職原因'); end if;
  select hired_on into v_hired from staff_hr where staff_id = p_staff;
  if v_hired is not null and v_left < v_hired then
    return jsonb_build_object('ok', false, 'reason', 'bad_dates', 'message', '離職日不能早於到職日'); end if;

  insert into staff_hr (staff_id, org_id, created_by_staff_id, updated_by_staff_id)
  values (p_staff, v_org, v_me, v_me) on conflict (staff_id) do nothing;
  update staff_hr set left_on = v_left, leave_reason = v_reason, leave_note = left(nullif(btrim(p_data->>'note'), ''), 200),
         updated_by_staff_id = v_me, updated_at = now()
   where staff_id = p_staff;
  if v_gone is null then
    update staff set deleted_at = now(), updated_at = now(), updated_by = v_me where id = p_staff;
  end if;
  -- 他要是還掛在某間店的當班，一起清掉（不然之後的配桌還會算到他）
  update stores set on_duty_staff_id = null, on_duty_since = null where on_duty_staff_id = p_staff;
  return jsonb_build_object('ok', true, 'staff_id', p_staff, 'left_on', v_left);
end $function$;

/* ── 復職：恢復登入，離職日清掉（上一段的到職與離職日留在修改紀錄）── */
create or replace function public.admin_hr_rejoin_tx(p_staff uuid, p_hired_on date default null)
 returns jsonb language plpgsql security definer set search_path to 'public'
as $function$
declare
  v_org uuid := public.current_org_id();
  v_me  uuid := (select staff_id from public.current_staff());
  v_s   record;
begin
  if not coalesce(public.can('staff.write'), false) or not coalesce(public.can('hr.write'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長可以辦復職');
  end if;
  select s.id, s.member_id, s.store_id, s.deleted_at into v_s from staff s where s.id = p_staff and s.org_id = v_org;
  if v_s.id is null then return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這位店員，請重新整理'); end if;
  if v_s.deleted_at is null then return jsonb_build_object('ok', false, 'reason', 'not_gone', 'message', '他現在就是在職'); end if;
  if v_s.member_id is not null and exists (select 1 from staff s where s.member_id = v_s.member_id and s.id <> p_staff and s.deleted_at is null
                                              and s.store_id is not distinct from v_s.store_id) then
    return jsonb_build_object('ok', false, 'reason', 'duplicate', 'message', '他在這間門市已經有另一個在職的店員身分'); end if;

  update staff set deleted_at = null, updated_at = now(), updated_by = v_me where id = p_staff;
  update staff_hr set left_on = null, leave_reason = null, leave_note = null, hired_on = coalesce(p_hired_on, hired_on),
         updated_by_staff_id = v_me, updated_at = now()
   where staff_id = p_staff;
  return jsonb_build_object('ok', true, 'staff_id', p_staff);
end $function$;

revoke execute on function
  public.admin_hr_staff_tx(), public.admin_hr_card_tx(uuid), public.admin_hr_create_tx(jsonb), public.admin_hr_link_member_tx(uuid, uuid),
  public.admin_hr_save_tx(uuid, jsonb), public.admin_hr_reveal_tx(uuid, text), public.admin_hr_wage_save_tx(uuid, jsonb), public.admin_hr_wage_delete_tx(uuid),
  public.admin_hr_raise_to_min_tx(date), public.admin_hr_insurance_save_tx(uuid, jsonb), public.admin_hr_file_add_tx(uuid, text, jsonb),
  public.admin_hr_file_delete_tx(uuid), public.admin_hr_check_set_tx(uuid, uuid, boolean, text), public.admin_hr_check_item_save_tx(uuid, jsonb),
  public.admin_hr_leave_tx(uuid, jsonb), public.admin_hr_rejoin_tx(uuid, date) from public, anon;
grant execute on function
  public.admin_hr_staff_tx(), public.admin_hr_card_tx(uuid), public.admin_hr_create_tx(jsonb), public.admin_hr_link_member_tx(uuid, uuid),
  public.admin_hr_save_tx(uuid, jsonb), public.admin_hr_reveal_tx(uuid, text), public.admin_hr_wage_save_tx(uuid, jsonb), public.admin_hr_wage_delete_tx(uuid),
  public.admin_hr_raise_to_min_tx(date), public.admin_hr_insurance_save_tx(uuid, jsonb), public.admin_hr_file_add_tx(uuid, text, jsonb),
  public.admin_hr_file_delete_tx(uuid), public.admin_hr_check_set_tx(uuid, uuid, boolean, text), public.admin_hr_check_item_save_tx(uuid, jsonb),
  public.admin_hr_leave_tx(uuid, jsonb), public.admin_hr_rejoin_tx(uuid, date) to authenticated;


/* ── 檔案空間的門：多認人事文件的路徑，前面幾條照 12-22 線上原樣 ── */
create or replace function public._asset_file_ok(p_name text, p_write boolean)
 returns boolean
 language sql
 stable security definer
 set search_path to 'public'
as $function$
  select split_part(p_name, '/', 1) = public.current_org_id()::text
     and (
       ( exists (select 1 from public.fin_assets a
                  where a.id::text = split_part(p_name, '/', 2) and a.org_id = public.current_org_id())
         and (
           -- 總部：照舊
           public.can(case when p_write then 'finance.write' else 'finance.read' end)
           -- 🆕 12-09 店員：回報照片（<機構>/<財產>/report/<檔名>），看得到這項財產就能傳、能看
           or (split_part(p_name, '/', 3) = 'report' and split_part(p_name, '/', 4) <> ''
               and public._asset_scan_ok(split_part(p_name, '/', 2)))
           -- 🆕 12-09 店員：只能看這項財產登記成「照片」的檔（憑證、保固書不給）
           or (not p_write and public._asset_scan_ok(split_part(p_name, '/', 2))
               and exists (select 1 from public.fin_asset_files f
                            where f.path = p_name and f.kind = 'photo' and f.deleted_at is null))))
       -- 🆕 12-20 訂閱扣款的帳單：<機構>/subs/<扣款>/<檔名>，有財務權限才能傳、能看
       or ( split_part(p_name, '/', 2) = 'subs' and split_part(p_name, '/', 4) <> ''
            and exists (select 1 from public.sub_charges c
                         where c.id::text = split_part(p_name, '/', 3) and c.org_id = public.current_org_id())
            and public.can(case when p_write then 'finance.write' else 'finance.read' end))
       -- 🆕 12-22 合約檔案：<機構>/contracts/<合約>/<檔名>，有財務權限才能傳、能看
       --    不看 deleted_at：刪掉合約之後，前端才接著來刪檔案
       or ( split_part(p_name, '/', 2) = 'contracts' and split_part(p_name, '/', 4) <> ''
            and exists (select 1 from public.contracts k
                         where k.id::text = split_part(p_name, '/', 3) and k.org_id = public.current_org_id())
            and public.can(case when p_write then 'finance.write' else 'finance.read' end))
       -- 🆕 12-23 人事文件：<機構>/hr/<店員>/<檔名>，有人事權限才能傳、能看（店長沒有）
       or ( split_part(p_name, '/', 2) = 'hr' and split_part(p_name, '/', 4) <> ''
            and exists (select 1 from public.staff s
                         where s.id::text = split_part(p_name, '/', 3) and s.org_id = public.current_org_id())
            and public.can(case when p_write then 'hr.write' else 'hr.read' end))
     )
$function$;


/* ── 驗證（單一 SELECT）── */
select
  case when (select count(*) from pg_class where relnamespace = 'public'::regnamespace and relrowsecurity
              and relname in ('staff_hr', 'staff_wages', 'staff_insurance', 'staff_changes', 'staff_files', 'hr_check_items', 'staff_checks', 'staff_hr_audit', 'min_wages')) = 9
        and (select count(*) from pg_policies where schemaname = 'public'
              and tablename in ('staff_hr', 'staff_wages', 'staff_insurance', 'staff_changes', 'staff_files', 'hr_check_items', 'staff_checks', 'staff_hr_audit', 'min_wages')) = 0
       then '✅' else '🔴' end || ' ① 九張表都開了 RLS、沒有開任何直接讀寫的門' || E'\n' ||
  case when not exists (select 1 from unnest(array['staff_hr', 'staff_wages', 'staff_insurance', 'staff_changes', 'staff_files', 'hr_check_items', 'staff_checks', 'staff_hr_audit', 'min_wages']) t,
                                 unnest(array['anon', 'authenticated']) r
                         where has_table_privilege(r, 'public.' || t, 'select,insert,update,delete'))
       then '✅' else '🔴' end || ' ② 前端不能直接碰這九張表' || E'\n' ||
  (select case when count(*) = 16 and bool_and(p.prosecdef) and bool_and(has_function_privilege('authenticated', p.oid, 'execute')) and not bool_or(has_function_privilege('anon', p.oid, 'execute'))
               then '✅' else '🔴' end || ' ③ 十六支函式：登入的人叫得動、沒登入叫不動（' || count(*) || ' 支）'
     from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname like 'admin\_hr\_%') || E'\n' ||
  (select case when count(*) = 6 and not bool_or(has_function_privilege('authenticated', p.oid, 'execute')) and not bool_or(has_function_privilege('anon', p.oid, 'execute'))
               then '✅' else '🔴' end || ' ④ 加密、遮罩、修改紀錄那六支前端叫不動（' || count(*) || ' 支）'
     from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('_hr_key', '_hr_enc', '_hr_dec', '_hr_mask', '_staff_hr_audit', '_staff_wage_on')) || E'\n' ||
  case when (select count(*) from vault.secrets where name = 'hr_field_key') = 1
        and public._hr_dec(public._hr_enc(' A123456789 ')) = 'A123456789'
        and public._hr_enc('A123456789') is distinct from public._hr_enc('A123456789')
        and public._hr_enc('  ') is null
        and public._hr_mask('A123456789', 3, 3) = 'A12****789' and public._hr_mask('00123456789012', 0, 4) = '**********9012'
       then '✅' else '🔴' end || ' ⑤ 鑰匙在、加密再解開是原本的字、同一個字每次密文不同、遮罩的樣子對' || E'\n' ||
  case when (select count(*) from pg_trigger where not tgisinternal and tgfoid = 'public._staff_hr_audit'::regproc) = 6
       then '✅' else '🔴' end || ' ⑥ 六張表都掛上修改紀錄' || E'\n' ||
  case when (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname = '_asset_file_ok') = 1
        and has_function_privilege('authenticated', 'public._asset_file_ok(text, boolean)', 'execute')
        and pg_get_functiondef('public._asset_file_ok'::regproc) ~ 'public\.staff s'
        and pg_get_functiondef('public._asset_file_ok'::regproc) ~ 'public\.contracts'
        and pg_get_functiondef('public._asset_file_ok'::regproc) ~ 'public\.sub_charges'
        and pg_get_functiondef('public._asset_file_ok'::regproc) ~ '_asset_scan_ok'
       then '✅' else '🔴' end || ' ⑦ 檔案空間多了人事文件，原本的財產、訂閱、合約都還在' || E'\n' ||
  case when (select count(*) from hr_check_items where flow = 'onboard') = 10 * (select count(*) from orgs where deleted_at is null)
        and (select count(*) from hr_check_items where flow = 'offboard') = 7 * (select count(*) from orgs where deleted_at is null)
        and (select hourly from min_wages where effective_on = '2026-01-01') = 196
        and (select hourly from min_wages where effective_on = '2027-01-01') = 205
       then '✅' else '🔴' end || ' ⑧ 到職 10 項、離職 7 項、基本工資兩年都放好了' || E'\n' ||
  case when (select count(*) from staff_hr) = 0 and (select count(*) from staff_hr_audit) = 0
       then '✅' else '🔴' end || ' ⑨ 還沒有任何人事資料（這一份只建空的表，資料在後台填）'
  as "驗證";
