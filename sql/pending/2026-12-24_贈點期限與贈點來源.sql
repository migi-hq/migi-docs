-- 贈點期限（可設可不設）＋ 每一批贈點記下是誰送的（2026-12-24；📄 docs/07-營運商業/點數錢包後台規劃.md 第十節、加盟拆帳規則.md）
--
--   在哪設      儲值方案一格「贈點幾個月後到期」、後台補贈點一格；空著 ＝ 不過期。本金永遠不會過期
--   怎麼算      從給的那天起算 N 個月，到期當天還能用，隔天 00:05 收回沒用完的（排程 bonus-expire）
--   扣點順序    照舊贈點先扣；贈點裡先扣快到期的，不過期的排最後
--   通知        到期前 30 天會員 App 一則；期限本來就很短的（45 天以內）改成前 7 天
--   誰送的      wallet_bonus_lots.bearer_store_id：空的 ＝ 總部出，有值 ＝ 那間店出
--               全公司儲值方案 ＝ 總部；某間店自己的方案 ＝ 那間店；後台補點由補的人選
--
--   wallet_bonus_lots   一批贈點一列（送了幾點、還剩幾點、哪天到期、誰出）
--   wallet_bonus_uses   哪一筆流水用掉哪一批的幾點（正 ＝ 用掉、負 ＝ 還回來）⇒ 之後跟加盟店拆帳直接加總
--
--   🔴 記批次的是 wallet_txns 的觸發器（只看 bonus_amount），不改結帳函式；記不進去不擋結帳，記 app_events 的 wallet_error。
--   🔴 一批剩幾點的加總 ＝ wallet_pools 的贈點；錯誤儀表 ㉑ 會盯。
--   現在所有錢包的贈點都是 0，所以不用補舊的批次。
--   兩支後台函式多了參數（都有預設值），還沒更新的舊頁面照樣能用。

-- ── ① 欄位與表 ───────────────────────────────────────────────
alter table public.topup_plans add column if not exists bonus_months int;
alter table public.topup_plans drop constraint if exists topup_plans_bonus_months_chk;
alter table public.topup_plans add constraint topup_plans_bonus_months_chk check (bonus_months is null or bonus_months between 1 and 60);
comment on column public.topup_plans.bonus_months is '這個方案送的贈點幾個月後到期；null ＝ 不過期。只影響之後的儲值';

alter table public.wallet_adjustments add column if not exists bonus_months int;
alter table public.wallet_adjustments add column if not exists bearer_store_id uuid references public.stores(id) on delete restrict;
alter table public.wallet_adjustments drop constraint if exists wallet_adjustments_bonus_months_chk;
alter table public.wallet_adjustments add constraint wallet_adjustments_bonus_months_chk check (bonus_months is null or bonus_months between 1 and 60);
comment on column public.wallet_adjustments.bonus_months is '補的贈點幾個月後到期；null ＝ 不過期（只有補贈點才有）';
comment on column public.wallet_adjustments.bearer_store_id is '補的贈點算誰的；null ＝ 總部（只有補贈點才有）';

create table if not exists public.wallet_bonus_lots (
  id              uuid primary key default gen_random_uuid(),
  org_id          uuid not null references public.orgs(id) on delete restrict,
  member_id       uuid not null references public.members(id) on delete restrict,
  txn_id          uuid not null unique references public.wallet_txns(id) on delete restrict,
  source          text not null check (source in ('topup', 'adjust', 'other')),
  plan_id         uuid,                                                      -- 儲值方案可以刪，所以不設外鍵
  store_id        uuid references public.stores(id) on delete restrict,      -- 在哪間店儲值拿到的
  bearer_store_id uuid references public.stores(id) on delete restrict,      -- 誰出；null ＝ 總部
  amount          bigint not null check (amount > 0),
  remaining       bigint not null,
  granted_on      date not null,
  expires_on      date,
  notified_at     timestamptz,
  created_at      timestamptz not null default now(),
  constraint wallet_bonus_lots_remaining_chk check (remaining between 0 and amount)
);
comment on table public.wallet_bonus_lots is '贈點一批一列：送了幾點、還剩幾點、哪天到期（最後一天還能用）、誰出（bearer_store_id 空的 ＝ 總部）';
create index if not exists ix_wallet_bonus_lots_member on public.wallet_bonus_lots (member_id) where remaining > 0;
create index if not exists ix_wallet_bonus_lots_expires on public.wallet_bonus_lots (expires_on) where remaining > 0;

create table if not exists public.wallet_bonus_uses (
  id         uuid primary key default gen_random_uuid(),
  org_id     uuid not null references public.orgs(id) on delete restrict,
  lot_id     uuid not null references public.wallet_bonus_lots(id) on delete restrict,
  txn_id     uuid not null references public.wallet_txns(id) on delete restrict,
  points     bigint not null check (points <> 0),
  created_at timestamptz not null default now()
);
comment on table public.wallet_bonus_uses is '哪一筆流水用掉哪一批贈點的幾點：正 ＝ 用掉（消費、到期、扣點、作廢），負 ＝ 還回來。拆帳時從這裡加總';
create index if not exists ix_wallet_bonus_uses_lot on public.wallet_bonus_uses (lot_id);
create index if not exists ix_wallet_bonus_uses_txn on public.wallet_bonus_uses (txn_id);

alter table public.wallet_bonus_lots enable row level security;
alter table public.wallet_bonus_uses enable row level security;
revoke all on public.wallet_bonus_lots, public.wallet_bonus_uses from anon, authenticated;

-- ── ② 儲值落在哪一個方案：全系統只有這一份（算贈點與記期限都用它） ───────────
create or replace function public._topup_plan_pick(p_org_id uuid, p_store_id uuid, p_amount_twd bigint)
returns uuid language sql stable security definer set search_path to 'public' as $function$
  -- 往下取級距：門檻 <= 金額的那些之中取最大的一筆。那間店有自己的方案就整組用它的，否則用全公司的
  select t.id
    from topup_plans t
   where t.org_id = p_org_id
     and t.is_active
     and t.min_amount <= coalesce(p_amount_twd, 0)
     and t.store_id is not distinct from (
       case when exists (select 1 from topup_plans x where x.org_id = p_org_id and x.store_id = p_store_id and x.is_active)
            then p_store_id else null end)
   order by t.min_amount desc
   limit 1;
$function$;

create or replace function public.calc_topup_bonus_tx(p_org_id uuid, p_store_id uuid, p_amount_twd bigint)
returns bigint language sql stable security definer set search_path to 'public' as $function$
  -- 一筆都沒有時回 0（例如儲 100，低於最低門檻）；不要讓它回 null，null 進到金額計算不會報錯
  select coalesce((select bonus_points from topup_plans where id = public._topup_plan_pick(p_org_id, p_store_id, p_amount_twd)), 0);
$function$;

-- ── ③ 流水種類多一種「到期」 ─────────────────────────────────────
create or replace function public._wallet_txn_kind(p_type text, p_counter text, p_ref text default null)
returns text language sql immutable set search_path to 'public' as $function$
  select case
    when p_ref = 'wallet_bonus_lots' then 'expire'
    when p_ref = 'wallet_adjustments' then 'adjust'
    when p_type = 'topup' then 'topup'
    when p_type = 'adjust' and p_counter = 'promo_expense' then 'bonus'
    when p_type in ('spend', 'table_fee', 'fnb', 'merch', 'event_fee') then 'spend'
    when p_type = 'reversal' then 'reversal'
    when p_type = 'refund' then 'refund'
    else 'adjust' end;
$function$;

-- ── ④ 每一筆流水：把贈點的部分記到批次上 ─────────────────────────────
create or replace function public._wallet_bonus_track()
returns trigger language plpgsql security definer set search_path to 'public' as $function$
declare
  v_today  date := (now() at time zone 'Asia/Taipei')::date;
  v_left   bigint := abs(new.bonus_amount);
  v_take   bigint;
  v_pref   uuid;
  v_source text := 'other';
  v_plan   topup_plans%rowtype;
  v_store  uuid;
  v_amt    bigint;
  v_months int;
  v_bearer uuid;
  l        record;
begin
  if new.bonus_amount > 0 then
    -- 把之前扣掉的還回來：原本從哪幾批扣的就還給哪幾批。已經過期的多給 30 天，不然還了隔天就被收回
    if new.reverses_txn_id is not null then
      for l in select u.lot_id, sum(u.points) pts from wallet_bonus_uses u where u.txn_id = new.reverses_txn_id
                group by u.lot_id having sum(u.points) > 0 loop
        exit when v_left = 0;
        v_take := least(v_left, l.pts);
        update wallet_bonus_lots
           set remaining = remaining + v_take,
               notified_at = case when expires_on < v_today then null else notified_at end,
               expires_on = case when expires_on < v_today then v_today + 30 else expires_on end
         where id = l.lot_id;
        insert into wallet_bonus_uses (org_id, lot_id, txn_id, points) values (new.org_id, l.lot_id, new.id, -v_take);
        v_left := v_left - v_take;
      end loop;
    end if;
    if v_left > 0 then
      if new.ref_table = 'topup_orders' then
        v_source := 'topup';
        select store_id, amount_twd into v_store, v_amt from topup_orders where id = new.ref_id;
        select * into v_plan from topup_plans where id = public._topup_plan_pick(new.org_id, v_store, v_amt);
        v_months := v_plan.bonus_months;
        v_bearer := v_plan.store_id;
      elsif new.ref_table = 'wallet_adjustments' then
        v_source := 'adjust';
        select bonus_months, bearer_store_id into v_months, v_bearer from wallet_adjustments where id = new.ref_id;
      end if;
      insert into wallet_bonus_lots (org_id, member_id, txn_id, source, plan_id, store_id, bearer_store_id, amount, remaining, granted_on, expires_on)
      values (new.org_id, new.member_id, new.id, v_source, v_plan.id, coalesce(v_store, new.store_id), v_bearer, v_left, v_left, v_today,
              case when v_months is not null then (v_today + make_interval(months => v_months))::date end);
    end if;
    return null;
  end if;

  -- 扣贈點：到期收回與儲值單作廢先扣指定的那一批，其餘一律快到期的先扣
  v_pref := case when new.ref_table = 'wallet_bonus_lots' then new.ref_id
                 when new.reverses_txn_id is not null then (select id from wallet_bonus_lots where txn_id = new.reverses_txn_id) end;
  for l in select id, remaining from wallet_bonus_lots
            where member_id = new.member_id and remaining > 0
            order by (id = v_pref) desc nulls last, expires_on nulls last, granted_on, created_at, id
            for update loop
    exit when v_left = 0;
    v_take := least(v_left, l.remaining);
    update wallet_bonus_lots set remaining = remaining - v_take where id = l.id;
    insert into wallet_bonus_uses (org_id, lot_id, txn_id, points) values (new.org_id, l.id, new.id, v_take);
    v_left := v_left - v_take;
  end loop;
  if v_left > 0 then raise exception '贈點批次少了 % 點', v_left; end if;
  return null;
exception when others then
  -- 記批次失敗不可以擋住結帳
  begin
    insert into app_events (org_id, store_id, event, props)
    values (new.org_id, new.store_id, 'wallet_error', jsonb_build_object('kind', '贈點批次', 'message', left(sqlerrm, 300), 'txn_id', new.id));
  exception when others then null;
  end;
  return null;
end $function$;

drop trigger if exists trg_wallet_txn_bonus_track on public.wallet_txns;
create trigger trg_wallet_txn_bonus_track after insert on public.wallet_txns
  for each row when (new.bonus_amount <> 0 and new.status = 'completed') execute function public._wallet_bonus_track();

-- ── ⑤ 每天 00:05：收回到期的、提醒快到期的 ──────────────────────────
do $$
declare v_def text;
begin
  select pg_get_constraintdef(oid) into v_def from pg_constraint
   where conrelid = 'public.app_notifications'::regclass and conname = 'app_notifications_type_check';
  if v_def not like '%point_expire%' then
    if v_def not like '%''point_spend''::text%' then raise exception '通知種類的清單跟預期不一樣，先停下來'; end if;
    execute 'alter table public.app_notifications drop constraint app_notifications_type_check';
    execute 'alter table public.app_notifications add constraint app_notifications_type_check '
            || replace(v_def, '''point_spend''::text', '''point_spend''::text, ''point_expire''::text');
  end if;
end $$;

create or replace function public._wallet_bonus_daily()
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare
  v_today date := (now() at time zone 'Asia/Taipei')::date;
  v_bal   bigint;
  v_rem   bigint;
  v_on    date;
  v_got   bigint;
  v_n     int := 0;
  v_pts   bigint := 0;
  v_note  int := 0;
  v_bad   int := 0;
  l       record;
begin
  for l in select id, member_id, org_id from wallet_bonus_lots where remaining > 0 and expires_on < v_today order by expires_on loop
    begin
      select balance into v_bal from wallets where member_id = l.member_id for update;
      select remaining, expires_on into v_rem, v_on from wallet_bonus_lots where id = l.id for update;
      if v_rem > 0 and v_on < v_today then
        insert into wallet_txns (org_id, member_id, type, amount, status, counter_account, idempotency_key, ref_table, ref_id, note)
        values (l.org_id, l.member_id, 'adjust', -v_rem, 'completed', 'promo_expense', 'bonus-expire:' || l.id || ':' || v_on, 'wallet_bonus_lots', l.id, '贈點到期')
        returning -bonus_amount into v_got;
        if v_got is distinct from v_rem or v_bal < v_rem then raise exception '到期 % 點，但錢包的贈點只有 % 點', v_rem, v_got; end if;
        update wallets set balance = balance - v_rem, updated_at = now() where member_id = l.member_id;
        v_n := v_n + 1; v_pts := v_pts + v_rem;
      end if;
    exception when others then
      v_bad := v_bad + 1;
      insert into app_events (org_id, event, props)
      values (l.org_id, 'wallet_error', jsonb_build_object('kind', '贈點到期', 'message', left(sqlerrm, 300), 'lot_id', l.id));
    end;
  end loop;

  -- 提醒：同一位、同一天到期的合成一則
  for l in select member_id, org_id, expires_on, sum(remaining) pts, array_agg(id order by id) ids
             from wallet_bonus_lots
            where remaining > 0 and notified_at is null and expires_on >= v_today
              and expires_on <= v_today + case when expires_on - granted_on <= 45 then 7 else 30 end
            group by member_id, org_id, expires_on loop
    insert into app_notifications (org_id, member_id, type, ref_id, payload)
    values (l.org_id, l.member_id, 'point_expire', l.ids[1], jsonb_build_object('points', l.pts, 'on', l.expires_on,
      'text', to_char(l.pts, 'FM999,999,999') || ' 點贈點快到期了，' || to_char(l.expires_on, 'YYYY/MM/DD') || ' 前記得用掉'));
    update wallet_bonus_lots set notified_at = now() where id = any(l.ids);
    v_note := v_note + 1;
  end loop;
  return jsonb_build_object('expired', v_n, 'points', v_pts, 'notified', v_note, 'errors', v_bad);
end $function$;

select cron.schedule('bonus-expire', '5 16 * * *', 'select public._wallet_bonus_daily()');   -- 台北 00:05

-- ── ⑥ 既有函式：只換有關的那幾句；找不到就整份停下來 ─────────────────────
create or replace function pg_temp.swap(p_def text, p_old text, p_new text) returns text language plpgsql as $f$
begin
  if (length(p_def) - length(replace(p_def, p_old, ''))) / length(p_old) <> 1 then
    raise exception '要換的那一句不是剛好出現一次：%', left(p_old, 80);
  end if;
  return replace(p_def, p_old, p_new);
end $f$;

do $$
declare d text;
begin
  -- 儲值方案：存檔多一格期限
  if to_regprocedure('public.admin_topup_plan_save_tx(uuid,bigint,bigint,boolean,boolean)') is not null then
    d := pg_get_functiondef('public.admin_topup_plan_save_tx(uuid,bigint,bigint,boolean,boolean)'::regprocedure);
    d := pg_temp.swap(d, 'p_active boolean)', 'p_active boolean, p_months integer DEFAULT NULL::integer)');
    d := pg_temp.swap(d, '  if exists (select 1 from topup_plans where org_id = v_org and store_id is null and min_amount = p_amount',
      '  if p_months is not null and (p_months < 1 or p_months > 60) then
    return jsonb_build_object(''ok'', false, ''reason'', ''bad_months'', ''message'', ''幾個月後到期要填 1 到 60，不過期就空著'');
  end if;
  if exists (select 1 from topup_plans where org_id = v_org and store_id is null and min_amount = p_amount');
    d := pg_temp.swap(d, 'insert into topup_plans (org_id, store_id, min_amount, bonus_points,', 'insert into topup_plans (org_id, store_id, min_amount, bonus_points, bonus_months,');
    d := pg_temp.swap(d, 'values (v_org, null, p_amount, p_bonus,', 'values (v_org, null, p_amount, p_bonus, case when p_bonus > 0 then p_months end,');
    d := pg_temp.swap(d, 'set min_amount = p_amount, bonus_points = p_bonus,', 'set min_amount = p_amount, bonus_points = p_bonus, bonus_months = case when p_bonus > 0 then p_months end,');
    d := pg_temp.swap(d, '這一檔了', '這一種了');
    d := pg_temp.swap(d, '找不到這一檔', '找不到這一種');
    drop function public.admin_topup_plan_save_tx(uuid, bigint, bigint, boolean, boolean);
    execute d;
  end if;
  d := pg_get_functiondef('public.admin_topup_plan_delete_tx(uuid)'::regprocedure);
  if d like '%找不到這一檔%' then execute pg_temp.swap(d, '找不到這一檔', '找不到這一種'); end if;

  -- 補點：多期限與「算誰的」
  if to_regprocedure('public.admin_wallet_adjust_tx(uuid,text,text,bigint,text,text)') is not null then
    d := pg_get_functiondef('public.admin_wallet_adjust_tx(uuid,text,text,bigint,text,text)'::regprocedure);
    d := pg_temp.swap(d, 'p_reason text, p_note text)', 'p_reason text, p_note text, p_months integer DEFAULT NULL::integer, p_bearer uuid DEFAULT NULL::uuid)');
    d := pg_temp.swap(d, '  select wallet_adjust_limit into v_limit from orgs where id = v_org;',
      '  -- 期限與算誰的只跟補贈點有關
  if v_pool is distinct from ''bonus'' then p_months := null; p_bearer := null; end if;
  if p_months is not null and (p_months < 1 or p_months > 60) then
    return jsonb_build_object(''ok'', false, ''reason'', ''bad_months'', ''message'', ''幾個月後到期要填 1 到 60，不過期就空著'');
  end if;
  if p_bearer is not null and not exists (select 1 from stores where id = p_bearer and org_id = v_org and deleted_at is null) then
    return jsonb_build_object(''ok'', false, ''reason'', ''bad_bearer'', ''message'', ''找不到這間店'');
  end if;
  select wallet_adjust_limit into v_limit from orgs where id = v_org;');
    d := pg_temp.swap(d, 'reason, note, requested_by_staff_id)', 'reason, note, requested_by_staff_id, bonus_months, bearer_store_id)');
    d := pg_temp.swap(d, 'btrim(p_note), v_staff)', 'btrim(p_note), v_staff, p_months, p_bearer)');
    drop function public.admin_wallet_adjust_tx(uuid, text, text, bigint, text, text);
    execute d;
  end if;

  -- 讀取的幾支：多回期限、到期清單、到期那一種流水
  d := pg_get_functiondef('public.admin_topup_plans_tx()'::regprocedure);
  if d not like '%bonus_months%' then
    execute pg_temp.swap(d, '''active'', p.is_active,', '''active'', p.is_active, ''months'', p.bonus_months,');
  end if;
  d := pg_get_functiondef('public.list_topup_plans_tx(uuid,uuid)'::regprocedure);
  if d not like '%bonus_months%' then
    execute pg_temp.swap(d, '''quick'',  t.is_quick', '''quick'',  t.is_quick, ''months'', t.bonus_months');
  end if;
  d := pg_get_functiondef('public.admin_wallet_adjusts_tx(date,date)'::regprocedure);
  if d not like '%bonus_months%' then
    execute pg_temp.swap(d, '''pool'', a.pool,', '''pool'', a.pool, ''months'', a.bonus_months, ''bearer'', (select s.name from stores s where s.id = a.bearer_store_id),');
  end if;
  d := pg_get_functiondef('public.admin_wallet_tx(uuid)'::regprocedure);
  if d not like '%wallet_bonus_lots%' then
    d := pg_temp.swap(d, 'where a.member_id = p_member and a.status = ''pending''),', 'where a.member_id = p_member and a.status = ''pending''),
    -- 還沒用完、有期限的贈點：同一天到期的合成一批，快到期的在前
    ''expiring'', (select coalesce(jsonb_agg(jsonb_build_object(''points'', e.pts, ''on'', to_char(e.expires_on, ''YYYY-MM-DD'')) order by e.expires_on), ''[]''::jsonb)
                   from (select expires_on, sum(remaining) pts from wallet_bonus_lots
                          where member_id = p_member and remaining > 0 and expires_on is not null group by expires_on) e),');
    d := pg_temp.swap(d, 'when ''refund'' then ''退款''', 'when ''refund'' then ''退款'' when ''expire'' then ''贈點到期''');
    execute d;
  end if;
  d := pg_get_functiondef('public.admin_wallet_recon_tx(date,date,boolean)'::regprocedure);
  if d not like '%''expire''%' then
    d := pg_temp.swap(d, 'filter (where kind = ''adjust''), 0) adjust,', 'filter (where kind = ''adjust''), 0) adjust,
           coalesce(sum(amount) filter (where kind = ''expire''), 0) expire,');
    d := pg_temp.swap(d, '''adjust'', adjust,', '''adjust'', adjust, ''expire'', expire,');
    execute d;
  end if;
  d := pg_get_functiondef('public.get_wallet_tx(uuid,integer)'::regprocedure);
  if d not like '%wallet_bonus_lots%' then
    execute pg_temp.swap(d, 'then ''贈點/調整''', 'then case when wt.ref_table = ''wallet_bonus_lots'' then ''贈點到期'' else ''贈點/調整'' end');
  end if;
end $$;

grant execute on function public.admin_topup_plan_save_tx(uuid, bigint, bigint, boolean, boolean, integer) to authenticated;
grant execute on function public.admin_wallet_adjust_tx(uuid, text, text, bigint, text, text, integer, uuid) to authenticated;

-- ── 行為測試：真的儲值、扣點、到期；做完整段回滾 ─────────────────────────
do $$
declare
  v_own uuid; v_org uuid; v_m uuid; v_s uuid; v_plan uuid; v_spend uuid;
  v_msg text := ''; v_j jsonb; v_b0 bigint; v_b1 bigint; v_n bigint; ok boolean;
  v_today date := (now() at time zone 'Asia/Taipei')::date;
begin
  ok := (public.admin_topup_plan_save_tx(null, 123, 1, true, true, 6) ->> 'reason') = 'forbidden'
    and (public.admin_wallet_adjust_tx(gen_random_uuid(), 'add', 'bonus', 1, 'gift', 'x', 1, null) ->> 'reason') = 'forbidden';
  v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓐ 沒登入的人不能改方案、不能補點' || E'\n';

  select auth_uid, org_id into v_own, v_org from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1;
  select m.id into v_m from members m join wallets w on w.member_id = m.id
   where m.org_id = v_org and m.is_test and m.deleted_at is null and w.balance < 5000
     and not exists (select 1 from wallet_freezes f where f.member_id = m.id and f.unfrozen_at is null) order by w.balance desc limit 1;
  select id into v_s from stores where org_id = v_org and code = 'S01';
  select id into v_plan from topup_plans where org_id = v_org and store_id is null and min_amount = 1000 and is_active;
  if v_own is null or v_m is null or v_s is null or v_plan is null then
    v_msg := v_msg || '⚪ 找不到執行長身分、測試帳號、自由店或儲值 1,000 的方案，後面測不了';
  else
    perform set_config('request.jwt.claims', jsonb_build_object('sub', v_own, 'role', 'authenticated')::text, true);
    begin
      -- ⓑ 方案設 6 個月；61 擋下；清單讀得到
      ok := (public.admin_topup_plan_save_tx(v_plan, 1000, 50, true, true, 61) ->> 'reason') = 'bad_months';
      v_j := public.admin_topup_plan_save_tx(v_plan, 1000, 50, true, true, 6);
      ok := ok and (v_j ->> 'ok')::boolean and (select bonus_months from topup_plans where id = v_plan) = 6;
      v_j := public.admin_topup_plans_tx();
      ok := ok and exists (select 1 from jsonb_array_elements(v_j -> 'plans') p where p ->> 'id' = v_plan::text and (p ->> 'months')::int = 6);
      v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓑ 方案可以設 6 個月，61 擋下，清單讀得到' || E'\n';

      -- ⓒ 儲值 1,000 送 50 ⇒ 一批 50 點、6 個月後到期、總部出
      v_j := public.topup_tx(v_m, v_s, 1000, 1000, 'cash', 'lottest-1');
      ok := (select count(*) = 1 and sum(remaining) = 50 and min(expires_on) = (v_today + interval '6 months')::date
                    and bool_and(bearer_store_id is null and source = 'topup' and store_id = v_s) from wallet_bonus_lots where member_id = v_m);
      v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓒ 儲值送的 50 點記成一批：6 個月後到期、總部出' || E'\n';

      -- ⓓ 補贈點 30（1 個月、自由店出）、20（不過期、總部出）；補本金不記批次
      v_j := public.admin_wallet_adjust_tx(v_m, 'add', 'bonus', 30, 'comp', '測試', 1, v_s);
      v_j := public.admin_wallet_adjust_tx(v_m, 'add', 'bonus', 20, 'gift', '測試');
      v_j := public.admin_wallet_adjust_tx(v_m, 'add', 'principal', 10, 'fix', '測試', 3, v_s);
      ok := (select count(*) = 3 from wallet_bonus_lots where member_id = v_m)
        and exists (select 1 from wallet_bonus_lots where member_id = v_m and amount = 30 and bearer_store_id = v_s and expires_on = (v_today + interval '1 month')::date)
        and exists (select 1 from wallet_bonus_lots where member_id = v_m and amount = 20 and bearer_store_id is null and expires_on is null)
        and exists (select 1 from wallet_adjustments where member_id = v_m and pool = 'principal' and bonus_months is null and bearer_store_id is null and note = '測試');
      v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓓ 補贈點記得期限與誰出；補本金不會有期限' || E'\n';

      -- ⓔ 用掉 60：先扣 1 個月那批 30，再扣 6 個月那批 30，不過期的不動
      insert into wallet_txns (org_id, store_id, member_id, type, amount, status, counter_account, idempotency_key, note)
      values (v_org, v_s, v_m, 'spend', -60, 'completed', 'liability', 'lottest-spend', '測試') returning id into v_spend;
      update wallets set balance = balance - 60 where member_id = v_m;
      ok := (select remaining from wallet_bonus_lots where member_id = v_m and amount = 30) = 0
        and (select remaining from wallet_bonus_lots where member_id = v_m and amount = 50) = 20
        and (select remaining from wallet_bonus_lots where member_id = v_m and amount = 20) = 20
        and (select sum(u.points) from wallet_bonus_uses u join wallet_bonus_lots l on l.id = u.lot_id where u.txn_id = v_spend and l.bearer_store_id = v_s) = 30;
      v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓔ 用 60 點先扣快到期的，而且查得到其中 30 點是自由店出的' || E'\n';

      -- ⓕ 那筆消費沖正：原本從哪批扣就還哪批
      v_j := public.reverse_txn_tx(v_spend, 'lottest-rev', '測試');
      ok := (select bool_and(remaining = amount) from wallet_bonus_lots where member_id = v_m);
      v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓕ 消費沖正後三批都還原' || E'\n';

      -- ⓖ 錢包查詢：到期清單快的在前；批次加總 ＝ 贈點餘額
      v_j := public.admin_wallet_tx(v_m);
      ok := jsonb_array_length(v_j -> 'expiring') = 2 and (v_j -> 'expiring' -> 0 ->> 'points')::int = 30
        and (v_j ->> 'bonus')::bigint = (select sum(remaining) from wallet_bonus_lots where member_id = v_m) and (v_j ->> 'bonus')::bigint = 100;
      v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓖ 錢包查詢列出兩批到期，批次加總跟贈點餘額一樣' || E'\n';

      -- ⓗ 快到期提醒：一則，跑第二次不重複
      update wallet_bonus_lots set expires_on = v_today + 5 where member_id = v_m and amount = 30;
      perform public._wallet_bonus_daily();
      perform public._wallet_bonus_daily();
      select count(*) into v_n from app_notifications where member_id = v_m and type = 'point_expire';
      ok := v_n = 1;
      v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓗ 快到期通知只有一則：' ||
        coalesce((select payload ->> 'text' from app_notifications where member_id = v_m and type = 'point_expire' limit 1), '（沒有）') || E'\n';

      -- ⓘ 到期當天還能用
      update wallet_bonus_lots set expires_on = v_today where member_id = v_m and amount = 50;
      perform public._wallet_bonus_daily();
      ok := (select remaining from wallet_bonus_lots where member_id = v_m and amount = 50) = 50;
      v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓘ 到期當天還沒收回' || E'\n';

      -- ⓙ 隔天收回：餘額少 50、本金不動、流水寫「到期」、跑第二次不再扣
      select balance into v_b0 from wallets where member_id = v_m;
      update wallet_bonus_lots set expires_on = v_today - 1 where member_id = v_m and amount = 50;
      v_j := public._wallet_bonus_daily();
      perform public._wallet_bonus_daily();
      select balance into v_b1 from wallets where member_id = v_m;
      ok := v_b0 - v_b1 = 50 and (v_j ->> 'errors')::int = 0
        and (select count(*) = 1 and sum(amount) = -50 and sum(bonus_amount) = -50 from wallet_txns where member_id = v_m and ref_table = 'wallet_bonus_lots')
        and v_b1 = (select sum(amount) from wallet_txns where member_id = v_m and status = 'completed');
      v_j := public.admin_wallet_tx(v_m);
      ok := ok and exists (select 1 from jsonb_array_elements(v_j -> 'txns') t where t ->> 'kind' = 'expire' and t ->> 'title' = '贈點到期');
      v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓙ 過期隔天收回 50 點，本金不動，不會重複扣' || E'\n';

      -- ⓚ 儲值單作廢：扣的是那張單送的那一批，不是快到期的那批
      v_j := public.topup_tx(v_m, v_s, 1000, 1000, 'cash', 'lottest-2');
      perform public.topup_void_tx((v_j ->> 'topup_id')::uuid, 'lottest-void', null, '測試');
      ok := (select l.remaining from wallet_bonus_lots l join wallet_txns t on t.id = l.txn_id where t.ref_table = 'topup_orders' and t.ref_id = (v_j ->> 'topup_id')::uuid) = 0
        and (select remaining from wallet_bonus_lots where member_id = v_m and amount = 30) = 30;
      v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓚ 儲值單作廢，扣回的是那張單送的那一批' || E'\n';

      -- ⓛ 對帳頁多一欄到期；沒有新的錯誤紀錄
      v_j := public.admin_wallet_recon_tx(v_today, v_today, true);
      ok := (v_j -> 'days' -> 0 ->> 'expire')::bigint = -50
        and not exists (select 1 from app_events where event = 'wallet_error' and created_at >= now());
      v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓛ 對帳看得到到期 50 點，過程沒有留下錯誤' || E'\n';
      raise exception 'migi_rollback';
    exception when others then
      if sqlerrm <> 'migi_rollback' then v_msg := v_msg || '🔴 測到一半出錯：' || sqlerrm; end if;
    end;
    perform set_config('request.jwt.claims', '', true);
  end if;
  perform set_config('migi.bonus_lots', v_msg, true);
end $$;

-- 驗證（單一 SELECT）
select '① 兩支後台函式各只有一個版本，登入的人叫得動、沒登入的叫不動' as 檢查,
       case when (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname in ('admin_topup_plan_save_tx', 'admin_wallet_adjust_tx')) = 2
             and has_function_privilege('authenticated', 'public.admin_topup_plan_save_tx(uuid,bigint,bigint,boolean,boolean,integer)', 'execute')
             and has_function_privilege('authenticated', 'public.admin_wallet_adjust_tx(uuid,text,text,bigint,text,text,integer,uuid)', 'execute')
             and not has_function_privilege('anon', 'public.admin_wallet_adjust_tx(uuid,text,text,bigint,text,text,integer,uuid)', 'execute')
             and not has_function_privilege('anon', 'public.admin_topup_plan_save_tx(uuid,bigint,bigint,boolean,boolean,integer)', 'execute') then '✅' else '🔴' end as 結果
union all
select '② 兩張新表前端讀不到；內部三支函式前端叫不動',
       case when not has_table_privilege('authenticated', 'public.wallet_bonus_lots', 'select') and not has_table_privilege('anon', 'public.wallet_bonus_uses', 'select')
             and (select bool_and(relrowsecurity) from pg_class where oid in ('public.wallet_bonus_lots'::regclass, 'public.wallet_bonus_uses'::regclass))
             and not has_function_privilege('authenticated', 'public._wallet_bonus_daily()', 'execute')
             and not has_function_privilege('authenticated', 'public._wallet_bonus_track()', 'execute')
             and not has_function_privilege('authenticated', 'public._topup_plan_pick(uuid,uuid,bigint)', 'execute') then '✅' else '🔴' end
union all
select '③ 觸發器與每天 00:05 的排程都在',
       case when exists (select 1 from pg_trigger where tgrelid = 'public.wallet_txns'::regclass and tgname = 'trg_wallet_txn_bonus_track' and tgenabled = 'O')
             and exists (select 1 from cron.job where jobname = 'bonus-expire' and active and schedule = '5 16 * * *') then '✅' else '🔴' end
union all
select '④ 測試資料都回滾了：批次 ' || (select count(*) from public.wallet_bonus_lots) || '、設了期限的方案 ' || (select count(*) from public.topup_plans where bonus_months is not null),
       case when (select count(*) from public.wallet_bonus_lots) = 0 and (select count(*) from public.topup_plans where bonus_months is not null) = 0
             and (select coalesce(sum(bonus_amount), 0) from public.wallet_txns where status = 'completed') = 0 then '✅' else '🔴' end
union all
select '⑤ 儲值贈點跟原本一樣（100／1,000／2,500／3,000 → 0／50／150／300）',
       case when (select array_agg(public.calc_topup_bonus_tx('11111111-1111-1111-1111-111111111111'::uuid, null, a) order by a) from unnest(array[100, 1000, 2500, 3000]::bigint[]) a)
                 = array[0, 50, 150, 300]::bigint[] then '✅' else '🔴' end
union all
select '⑥ 行為測試' || E'\n' || coalesce(nullif(current_setting('migi.bonus_lots', true), ''), '🔴 沒有訊息'),
       case when current_setting('migi.bonus_lots', true) like '%ⓛ%' and current_setting('migi.bonus_lots', true) not like '%🔴%'
             and current_setting('migi.bonus_lots', true) not like '%⚪%' then '✅' else '🔴' end;
