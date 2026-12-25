-- 點數錢包：儲值退款（2026-12-26；📄 docs/07-營運商業/點數錢包後台規劃.md 第十二節）
--
-- 使用者 2026-12-26 拍板四題：不收手續費／一次退完／預設不用第二個人同意（門檻先不設，後台可以打開）／只有總部能退
--
--   退給客人 ＝ 他付的錢 − 他用掉的
--     例：儲值 3,000 送 300，用掉 500 ⇒ 退 2,500（錢包剩 2,800，其中送的那 300 已經先用掉了）
--   儲值過好幾次：只算還沒用完的那幾次（剩下的本金從最近一次儲值往回算）；以前已經用完的不管。
--   過期收回的贈點、客訴補償的贈點都不算「用掉」。
--
-- 新表  wallet_refunds（單號 WR-年月日-流水；0 policy，前端只能走函式）
--   狀態  pending 等核准 → approved 等退錢（匯款、刷退還沒完成）→ paid 已退；rejected、cancelled
--   現金而且不用核准 ⇒ 當場就是 paid
-- 新欄  orgs.wallet_refund_limit：退款超過多少要另一位核准；null ＝ 都不用（預設）。跟補扣點的門檻分開
-- 新函式（全部只有總部）
--   admin_wallet_refund_quote_tx   試算
--   admin_wallet_refunds_tx        清單（還沒辦完的不管期間都回）
--   admin_wallet_refund_tx         辦退款；畫面上的金額跟當下算的不一樣就擋下
--   admin_wallet_refund_decide_tx  核准、不核准（自己辦的不能自己核准）
--   admin_wallet_refund_cancel_tx  撤回還沒核准的
--   admin_wallet_refund_paid_tx    匯款、刷退完成，按「已經退錢」
-- 改到
--   _wallet_txn_block_frozen       退款在等核准時，這位客人的點數先鎖住（不能用、不能儲值、不能補扣點），金額才不會變
--   _wallet_spend_notify           退款也留一則 App 通知（不傳 LINE）
--   admin_wallet_tx、admin_wallets_tx、admin_wallet_save_limits_tx  多帶退款的欄位，其他照舊

-- ── 1. 表 ────────────────────────────────────────────────
create sequence if not exists public.wallet_refund_no_seq;

create table if not exists public.wallet_refunds (
  id                    uuid primary key default gen_random_uuid(),
  org_id                uuid not null references public.orgs(id) on delete restrict,
  refund_no             text not null unique,
  member_id             uuid not null references public.members(id) on delete restrict,
  paid_in               bigint not null,
  used                  bigint not null,
  amount                bigint not null check (amount > 0),
  principal             bigint not null check (principal >= 0),
  used_bonus            bigint not null check (used_bonus >= 0),
  bonus                 bigint not null check (bonus >= 0),
  method                text not null check (method in ('cash', 'transfer', 'card')),
  note                  text not null check (btrim(note) <> ''),
  status                text not null default 'pending' check (status in ('pending', 'approved', 'paid', 'rejected', 'cancelled')),
  requested_by_staff_id uuid not null references public.staff(id) on delete restrict,
  requested_at          timestamptz not null default now(),
  decided_by_staff_id   uuid references public.staff(id) on delete restrict,
  decided_at            timestamptz,
  decide_note           text,
  txn_id                uuid references public.wallet_txns(id) on delete restrict,
  paid_by_staff_id      uuid references public.staff(id) on delete restrict,
  paid_at               timestamptz,
  constraint wallet_refunds_math_chk check (amount = paid_in - used and amount = principal - used_bonus),
  constraint wallet_refunds_done_chk check ((status in ('approved', 'paid')) = (txn_id is not null)),
  constraint wallet_refunds_paid_chk check ((status = 'paid') = (paid_at is not null))
);
alter table public.wallet_refunds enable row level security;
revoke all on public.wallet_refunds from anon, authenticated;
create unique index if not exists uq_wallet_refunds_pending on public.wallet_refunds (member_id) where status = 'pending';
create index if not exists idx_wallet_refunds_org_at on public.wallet_refunds (org_id, requested_at desc);
comment on table  public.wallet_refunds is '儲值退款：把客人沒用完的儲值退還給他，一次退完。辦好之後不能改、不能刪';
comment on column public.wallet_refunds.paid_in is '還沒用完的那幾次儲值，客人一共付了多少錢';
comment on column public.wallet_refunds.used is '這幾次儲值裡客人用掉多少（含送的）';
comment on column public.wallet_refunds.amount is '退給客人多少錢 ＝ paid_in − used';
comment on column public.wallet_refunds.principal is '退款當下錢包裡還沒用的本金';
comment on column public.wallet_refunds.used_bonus is '這幾次儲值送的贈點，消費時用掉幾點';
comment on column public.wallet_refunds.bonus is '退款時一起收回的贈點';

alter table public.orgs add column if not exists wallet_refund_limit bigint;
alter table public.orgs drop constraint if exists orgs_wallet_refund_limit_chk;
alter table public.orgs add constraint orgs_wallet_refund_limit_chk check (wallet_refund_limit is null or wallet_refund_limit >= 0);
comment on column public.orgs.wallet_refund_limit is '退款超過多少元要另一位核准；null ＝ 都不用核准';

-- ── 2. 怎麼算（全系統只有這一份） ─────────────────────────
create or replace function public._wallet_refund_calc(p_member uuid)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $function$
declare
  v_total bigint;
  v_bonus bigint;
  v_prin  bigint;
  v_left  bigint;
  v_paid  bigint := 0;
  v_ub    bigint := 0;
  v_u     bigint;
  v_since timestamptz;
  x       record;
begin
  select coalesce(sum(amount), 0), coalesce(sum(bonus_amount), 0) into v_total, v_bonus
    from wallet_txns where member_id = p_member and status = 'completed';
  v_prin := greatest(v_total - v_bonus, 0);
  v_left := v_prin;
  -- 上次退款已經把錢包清空，那之前的儲值不再算
  select max(created_at) into v_since from wallet_txns where member_id = p_member and status = 'completed' and type = 'refund';

  -- 本金的來源（儲值、後台補的本金）從最近的往回算，算到剩下的本金分完為止
  for x in
    select t.id, t.ref_table, t.ref_id, t.amount - t.bonus_amount as pts
      from wallet_txns t
      left join topup_orders o on t.ref_table = 'topup_orders' and o.id = t.ref_id
     where t.member_id = p_member and t.status = 'completed'
       and (t.type = 'topup' or (t.ref_table = 'wallet_adjustments' and t.amount > 0))
       and t.amount - t.bonus_amount > 0
       and (v_since is null or t.created_at > v_since)
       and not exists (select 1 from wallet_txns r where r.reverses_txn_id = t.id and r.status = 'completed')
     order by t.created_at desc, o.topup_no desc nulls last, t.id desc
  loop
    exit when v_left <= 0;
    v_paid := v_paid + x.pts;
    v_left := v_left - x.pts;
    if x.ref_table = 'topup_orders' then
      -- 這一次儲值送的贈點，消費時用掉幾點（消費被取消還回來的會抵掉）
      select coalesce(sum(u.points), 0) into v_u
        from wallet_bonus_lots l
        join wallet_txns b on b.id = l.txn_id and b.ref_table = 'topup_orders' and b.ref_id = x.ref_id
        join wallet_bonus_uses u on u.lot_id = l.id
        join wallet_txns ut on ut.id = u.txn_id
        left join wallet_txns oo on oo.id = ut.reverses_txn_id
       where l.source = 'topup'
         and public._wallet_txn_kind(coalesce(oo.type, ut.type)::text, coalesce(oo.counter_account, ut.counter_account), coalesce(oo.ref_table, ut.ref_table)) = 'spend';
      v_ub := v_ub + greatest(v_u, 0);
    end if;
  end loop;
  if v_left > 0 then v_paid := v_paid + v_left; end if;   -- 找不到來源的本金：照退，當成他付的

  return jsonb_build_object('paid_in', v_paid, 'used', v_paid - (v_prin - v_ub), 'refund', greatest(v_prin - v_ub, 0),
    'principal', v_prin, 'used_bonus', v_ub, 'bonus', v_bonus, 'balance', v_total);
end $function$;

-- 現在能不能辦；可以就回 null，不行就回要給人看的那句話
create or replace function public._wallet_refund_block(p_member uuid, p_except uuid default null)
returns text language sql stable security definer set search_path to 'public' as $function$
  select case
    when exists (select 1 from wallet_freezes where member_id = p_member and unfrozen_at is null) then '這位客人的錢包凍結中，要退款先解凍'
    when exists (select 1 from wallet_refunds where member_id = p_member and status = 'pending' and id is distinct from p_except) then '這位客人已經有一張退款在等核准'
    when exists (select 1 from wallet_adjustments where member_id = p_member and status = 'pending') then '這位客人有一張補點或扣點還在等核准，先處理完再退款'
  end;
$function$;

-- 收回點數（錢包歸零）。呼叫的人要先鎖住錢包
create or replace function public._wallet_refund_post(p_id uuid, p_staff uuid)
returns uuid language plpgsql security definer set search_path to 'public' as $function$
declare
  v_r   wallet_refunds%rowtype;
  v_bal bigint;
  v_txn uuid;
begin
  select * into v_r from wallet_refunds where id = p_id;
  v_bal := v_r.principal + v_r.bonus;
  insert into wallet_txns (org_id, member_id, type, amount, status, counter_account, idempotency_key, ref_table, ref_id, staff_id, note)
  values (v_r.org_id, v_r.member_id, 'refund', -v_bal, 'completed', 'liability', 'wallet-refund:' || v_r.id, 'wallet_refunds', v_r.id, p_staff,
          '退 ' || to_char(v_r.amount, 'FM999,999,999') || ' 元（' || case v_r.method when 'cash' then '現金' when 'transfer' then '匯款' else '刷退' end || '）')
  returning id into v_txn;
  update wallets set balance = balance - v_bal, updated_at = now() where member_id = v_r.member_id;
  if (select balance from wallets where member_id = v_r.member_id) <> 0 then
    raise exception '退款之後錢包沒有歸零，請先到每日對帳看這位客人的餘額';
  end if;
  return v_txn;
end $function$;

-- ── 3. 後台用的六支 ───────────────────────────────────────
create or replace function public.admin_wallet_refund_quote_tx(p_member uuid)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $function$
declare
  v_msg text;
begin
  if not public.can('wallet.read') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以辦退款');
  end if;
  if not exists (select 1 from members where id = p_member and org_id = public.current_org_id() and deleted_at is null) then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這位會員');
  end if;
  v_msg := public._wallet_refund_block(p_member);
  if v_msg is not null then return jsonb_build_object('ok', false, 'reason', 'blocked', 'message', v_msg); end if;
  return jsonb_build_object('ok', true) || public._wallet_refund_calc(p_member);
end $function$;

create or replace function public.admin_wallet_refund_tx(p_member uuid, p_method text, p_note text, p_amount bigint)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare
  v_org    uuid := public.current_org_id();
  v_staff  uuid;
  v_limit  bigint;
  v_bal    bigint;
  v_msg    text;
  v_c      jsonb;
  v_amt    bigint;
  v_id     uuid := gen_random_uuid();
  v_no     text;
  v_status text;
  v_txn    uuid;
begin
  if not public.can('wallet.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以辦退款');
  end if;
  select staff_id into v_staff from public.current_staff();
  if v_staff is null then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '認不出你是哪一位，請重新登入');
  end if;
  if not exists (select 1 from members where id = p_member and org_id = v_org and deleted_at is null) then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這位會員');
  end if;
  if coalesce(p_method, '') not in ('cash', 'transfer', 'card') then
    return jsonb_build_object('ok', false, 'reason', 'bad_method', 'message', '要選怎麼退：現金、匯款或刷退');
  end if;
  if btrim(coalesce(p_note, '')) = '' then
    return jsonb_build_object('ok', false, 'reason', 'no_note', 'message', '請寫說明');
  end if;

  select balance into v_bal from wallets where member_id = p_member for update;
  v_msg := public._wallet_refund_block(p_member);
  if v_msg is not null then return jsonb_build_object('ok', false, 'reason', 'blocked', 'message', v_msg); end if;
  v_c := public._wallet_refund_calc(p_member);
  v_amt := (v_c ->> 'refund')::bigint;
  if v_amt <= 0 then
    return jsonb_build_object('ok', false, 'reason', 'nothing', 'message', '沒有可以退的錢');
  end if;
  if coalesce(v_bal, 0) <> (v_c ->> 'balance')::bigint then
    return jsonb_build_object('ok', false, 'reason', 'mismatch', 'message', '這位客人的餘額跟流水對不上，先到每日對帳修好再退款');
  end if;
  if p_amount is distinct from v_amt then
    return jsonb_build_object('ok', false, 'reason', 'changed', 'message', '可以退的金額剛剛變成 ' || to_char(v_amt, 'FM999,999,999') || ' 元，請關掉重新打開再辦');
  end if;

  select wallet_refund_limit into v_limit from orgs where id = v_org;
  v_no := 'WR-' || to_char(now() at time zone 'Asia/Taipei', 'YYMMDD') || '-' || lpad(nextval('public.wallet_refund_no_seq')::text, 4, '0');
  insert into wallet_refunds (id, org_id, refund_no, member_id, paid_in, used, amount, principal, used_bonus, bonus, method, note, requested_by_staff_id)
  values (v_id, v_org, v_no, p_member, (v_c ->> 'paid_in')::bigint, (v_c ->> 'used')::bigint, v_amt, (v_c ->> 'principal')::bigint,
          (v_c ->> 'used_bonus')::bigint, (v_c ->> 'bonus')::bigint, p_method, btrim(p_note), v_staff);
  if v_limit is not null and v_amt > v_limit then
    return jsonb_build_object('ok', true, 'id', v_id, 'no', v_no, 'status', 'pending');
  end if;

  v_txn := public._wallet_refund_post(v_id, v_staff);
  v_status := case p_method when 'cash' then 'paid' else 'approved' end;
  update wallet_refunds set status = v_status, txn_id = v_txn,
         paid_at = case when v_status = 'paid' then now() end, paid_by_staff_id = case when v_status = 'paid' then v_staff end
   where id = v_id;
  return jsonb_build_object('ok', true, 'id', v_id, 'no', v_no, 'status', v_status);
end $function$;

create or replace function public.admin_wallet_refund_decide_tx(p_id uuid, p_approve boolean, p_note text)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare
  v_org   uuid := public.current_org_id();
  v_staff uuid;
  v_r     wallet_refunds%rowtype;
  v_bal   bigint;
  v_c     jsonb;
  v_msg   text;
  v_txn   uuid;
begin
  if not public.can('wallet.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以核准退款');
  end if;
  select staff_id into v_staff from public.current_staff();
  if v_staff is null then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '認不出你是哪一位，請重新登入');
  end if;
  select * into v_r from wallet_refunds where id = p_id and org_id = v_org for update;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這張退款');
  end if;
  if v_r.status <> 'pending' then
    return jsonb_build_object('ok', false, 'reason', 'done', 'message', '這張退款已經處理過了');
  end if;
  if v_r.requested_by_staff_id = v_staff then
    return jsonb_build_object('ok', false, 'reason', 'self', 'message', '自己辦的退款要另一位核准');
  end if;

  if not coalesce(p_approve, false) then
    if btrim(coalesce(p_note, '')) = '' then
      return jsonb_build_object('ok', false, 'reason', 'no_reason', 'message', '不核准要寫原因');
    end if;
    update wallet_refunds set status = 'rejected', decided_by_staff_id = v_staff, decided_at = now(), decide_note = btrim(p_note) where id = p_id;
    return jsonb_build_object('ok', true, 'status', 'rejected');
  end if;

  select balance into v_bal from wallets where member_id = v_r.member_id for update;
  v_msg := public._wallet_refund_block(v_r.member_id, p_id);
  if v_msg is not null then return jsonb_build_object('ok', false, 'reason', 'blocked', 'message', v_msg); end if;
  v_c := public._wallet_refund_calc(v_r.member_id);
  if (v_c ->> 'refund')::bigint <> v_r.amount or coalesce(v_bal, 0) <> (v_c ->> 'balance')::bigint then
    return jsonb_build_object('ok', false, 'reason', 'changed', 'message', '可以退的金額變了，請不核准這張，重新辦一次');
  end if;
  -- 等核准的時候贈點可能到期收回了：退的錢不變，收回幾點照現在的
  update wallet_refunds set bonus = (v_c ->> 'bonus')::bigint where id = p_id;
  v_txn := public._wallet_refund_post(p_id, v_staff);
  update wallet_refunds set status = 'approved', txn_id = v_txn, decided_by_staff_id = v_staff, decided_at = now(),
         decide_note = nullif(btrim(coalesce(p_note, '')), '') where id = p_id;
  return jsonb_build_object('ok', true, 'status', 'approved');
end $function$;

create or replace function public.admin_wallet_refund_cancel_tx(p_id uuid)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare
  v_staff uuid;
  v_r     wallet_refunds%rowtype;
begin
  if not public.can('wallet.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以撤回退款');
  end if;
  select staff_id into v_staff from public.current_staff();
  select * into v_r from wallet_refunds where id = p_id and org_id = public.current_org_id() for update;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這張退款');
  end if;
  if v_r.status <> 'pending' then
    return jsonb_build_object('ok', false, 'reason', 'done', 'message', '這張退款已經處理過了');
  end if;
  if v_staff is null or v_r.requested_by_staff_id <> v_staff then
    return jsonb_build_object('ok', false, 'reason', 'not_mine', 'message', '只有辦理的人可以撤回');
  end if;
  update wallet_refunds set status = 'cancelled', decided_at = now() where id = p_id;
  return jsonb_build_object('ok', true, 'status', 'cancelled');
end $function$;

create or replace function public.admin_wallet_refund_paid_tx(p_id uuid)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare
  v_staff uuid;
  v_r     wallet_refunds%rowtype;
begin
  if not public.can('wallet.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以辦退款');
  end if;
  select staff_id into v_staff from public.current_staff();
  if v_staff is null then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '認不出你是哪一位，請重新登入');
  end if;
  select * into v_r from wallet_refunds where id = p_id and org_id = public.current_org_id() for update;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這張退款');
  end if;
  if v_r.status <> 'approved' then
    return jsonb_build_object('ok', false, 'reason', 'done', 'message', case v_r.status when 'pending' then '這張退款還沒核准' else '這張退款已經處理過了' end);
  end if;
  update wallet_refunds set status = 'paid', paid_at = now(), paid_by_staff_id = v_staff where id = p_id;
  return jsonb_build_object('ok', true, 'status', 'paid');
end $function$;

create or replace function public.admin_wallet_refunds_tx(p_from date, p_to date)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $function$
declare
  v_org   uuid := public.current_org_id();
  v_staff uuid;
  v_rows  jsonb;
begin
  if not public.can('wallet.read') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以查看退款');
  end if;
  if p_from is null or p_to is null or p_from > p_to then
    return jsonb_build_object('ok', false, 'reason', 'bad_range', 'message', '日期範圍不對');
  end if;
  select staff_id into v_staff from public.current_staff();
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', r.id, 'no', r.refund_no, 'member_id', r.member_id, 'name', m.display_name, 'phone', m.phone, 'is_test', m.is_test,
           'paid_in', r.paid_in, 'used', r.used, 'amount', r.amount, 'principal', r.principal, 'used_bonus', r.used_bonus, 'bonus', r.bonus,
           'method', r.method, 'note', r.note, 'status', r.status,
           'at', to_char(r.requested_at at time zone 'Asia/Taipei', 'YYYY-MM-DD HH24:MI'),
           'by', (select s.name from staff s where s.id = r.requested_by_staff_id),
           'decided_by', (select s.name from staff s where s.id = r.decided_by_staff_id),
           'decided_at', to_char(r.decided_at at time zone 'Asia/Taipei', 'YYYY-MM-DD HH24:MI'),
           'decide_note', r.decide_note,
           'paid_at', to_char(r.paid_at at time zone 'Asia/Taipei', 'YYYY-MM-DD HH24:MI'),
           'paid_by', (select s.name from staff s where s.id = r.paid_by_staff_id),
           'mine', (v_staff is not null and r.requested_by_staff_id = v_staff),
           'can_decide', (r.status = 'pending' and v_staff is not null and r.requested_by_staff_id <> v_staff and public.can('wallet.write')))
         order by r.requested_at desc), '[]'::jsonb)
    into v_rows
    from wallet_refunds r join members m on m.id = r.member_id
   where r.org_id = v_org
     and (r.status in ('pending', 'approved') or (r.requested_at at time zone 'Asia/Taipei')::date between p_from and p_to);
  return jsonb_build_object('ok', true, 'rows', v_rows);
end $function$;

-- ── 4. 改既有的：鎖點數、通知 ─────────────────────────────
create or replace function public._wallet_txn_block_frozen()
returns trigger language plpgsql security definer set search_path to 'public' as $function$
begin
  if new.amount < 0 and new.type in ('spend', 'table_fee', 'fnb', 'merch', 'event_fee')
     and exists (select 1 from wallet_freezes f where f.member_id = new.member_id and f.unfrozen_at is null) then
    raise exception '這位客人的錢包已凍結，不能用點數，請改收現金或刷卡';
  end if;
  -- 退款在等核准：點數先不能動。退款本身與贈點到期收回照常
  if coalesce(new.ref_table, '') not in ('wallet_refunds', 'wallet_bonus_lots')
     and exists (select 1 from wallet_refunds r where r.member_id = new.member_id and r.status = 'pending') then
    raise exception '這位客人正在辦退款，點數先不能動；要用請先請總部撤回退款';
  end if;
  return new;
end $function$;

create or replace function public._wallet_spend_notify()
returns trigger language plpgsql security definer set search_path to 'public' as $function$
declare
  v_kind  text := public._wallet_txn_kind(new.type::text, new.counter_account, new.ref_table);
  v_store text;
  v_why   text;
  v_left  bigint;
begin
  if new.ref_table = 'wallet_refunds' then
    -- 退款（2026-12-26）：只留 App 通知。payload 不放 points ⇒ 不會到「600 點以上傳 LINE」那一條
    insert into app_notifications (org_id, member_id, type, ref_id, payload)
    values (new.org_id, new.member_id, 'point_spend', new.id, jsonb_build_object('balance', 0, 'text', new.note || '，錢包點數已全部收回'));
    return null;
  end if;
  if v_kind <> 'spend' and coalesce(new.ref_table, '') <> 'wallet_adjustments' then return null; end if;
  -- 剩多少用流水加總：這一刻 wallets.balance 還沒扣（結帳是先寫流水再改餘額）
  select coalesce(sum(amount), 0) into v_left from wallet_txns where member_id = new.member_id and status = 'completed';
  if v_kind = 'spend' then
    select name into v_store from stores where id = new.store_id;
  else
    v_why := split_part(coalesce(new.note, ''), '：', 1);   -- 只給原因，不把後台寫的說明給客人看
  end if;
  insert into app_notifications (org_id, member_id, type, ref_id, payload)
  values (new.org_id, new.member_id, 'point_spend', new.id, jsonb_build_object(
    'points', -new.amount, 'balance', v_left,
    'text', case when v_kind = 'spend' then '用了 ' else '總部扣了 ' end || to_char(-new.amount, 'FM999,999,999') || ' 點'
      || case when v_store is not null then ' · ' || v_store when v_why not in ('', '其他') then '（' || v_why || '）' else '' end
      || '，剩 ' || to_char(v_left, 'FM999,999,990') || ' 點'));
  return null;
exception when others then
  begin
    insert into app_events (org_id, store_id, event, props)
    values (new.org_id, new.store_id, 'wallet_error', jsonb_build_object('kind', '扣點通知', 'message', left(sqlerrm, 300), 'txn_id', new.id));
  exception when others then null;
  end;
  return null;
end $function$;

-- ── 5. 三支既有函式多帶退款欄位（只補字，其他一個字都不動；換不到就整份退回） ──
do $$
declare
  p record;
  v_def text;
  v_new text;
begin
  for p in select * from (values
    ('admin_wallet_tx(uuid)',
     $p$'pending', (select count(*) from wallet_adjustments a where a.member_id = p_member and a.status = 'pending'),$p$,
     $p$'pending', (select count(*) from wallet_adjustments a where a.member_id = p_member and a.status = 'pending'),
    'refund', (select jsonb_build_object('id', rf.id, 'status', rf.status, 'amount', rf.amount) from wallet_refunds rf
                where rf.member_id = p_member and rf.status in ('pending', 'approved') order by rf.requested_at desc limit 1),$p$),
    ('admin_wallet_tx(uuid)', $p$coalesce(tp.topup_no, od.order_no, wa.adj_no)$p$, $p$coalesce(tp.topup_no, od.order_no, wa.adj_no, wr.refund_no)$p$),
    ('admin_wallet_tx(uuid)',
     $p$left join wallet_adjustments wa on x.ref_table = 'wallet_adjustments' and wa.id = x.ref_id$p$,
     $p$left join wallet_adjustments wa on x.ref_table = 'wallet_adjustments' and wa.id = x.ref_id
        left join wallet_refunds wr on x.ref_table = 'wallet_refunds' and wr.id = x.ref_id$p$),
    ('admin_wallets_tx()',
     $p$'limit', (select wallet_adjust_limit from orgs where id = v_org),$p$,
     $p$'limit', (select wallet_adjust_limit from orgs where id = v_org),
    'refund_limit', (select wallet_refund_limit from orgs where id = v_org),$p$),
    ('admin_wallets_tx()',
     $p$jsonb_build_object('pending', (select count(*) from wallet_adjustments where org_id = v_org and status = 'pending'))$p$,
     $p$jsonb_build_object('pending', (select count(*) from wallet_adjustments where org_id = v_org and status = 'pending'),
                            'pending_refund', (select count(*) from wallet_refunds where org_id = v_org and status = 'pending'))$p$),
    ('admin_wallet_save_limits_tx(jsonb)', $p$array['adjust', 'line', 'topup_max', 'balance_max']$p$, $p$array['adjust', 'refund', 'line', 'topup_max', 'balance_max']$p$),
    ('admin_wallet_save_limits_tx(jsonb)', $p$update orgs set$p$,
     $p$update orgs set
    wallet_refund_limit  = case when p_data ? 'refund'      then (p_data ->> 'refund')::bigint      else wallet_refund_limit end,$p$)
  ) t(f, a, b) loop
    v_def := pg_get_functiondef(('public.' || p.f)::regprocedure);
    if position(p.b in v_def) > 0 then continue; end if;   -- 已經換過（重跑）
    v_new := replace(v_def, p.a, p.b);
    if v_new = v_def then raise exception '% 裡找不到要換的那一段，整份退回', p.f; end if;
    execute v_new;
  end loop;
end $$;

-- ── 6. 權限 ───────────────────────────────────────────────
revoke execute on function public._wallet_refund_calc(uuid) from public, anon, authenticated;
revoke execute on function public._wallet_refund_block(uuid, uuid) from public, anon, authenticated;
revoke execute on function public._wallet_refund_post(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.admin_wallet_refund_quote_tx(uuid) from public, anon;
revoke execute on function public.admin_wallet_refund_tx(uuid, text, text, bigint) from public, anon;
revoke execute on function public.admin_wallet_refund_decide_tx(uuid, boolean, text) from public, anon;
revoke execute on function public.admin_wallet_refund_cancel_tx(uuid) from public, anon;
revoke execute on function public.admin_wallet_refund_paid_tx(uuid) from public, anon;
revoke execute on function public.admin_wallet_refunds_tx(date, date) from public, anon;
grant execute on function public.admin_wallet_refund_quote_tx(uuid) to authenticated;
grant execute on function public.admin_wallet_refund_tx(uuid, text, text, bigint) to authenticated;
grant execute on function public.admin_wallet_refund_decide_tx(uuid, boolean, text) to authenticated;
grant execute on function public.admin_wallet_refund_cancel_tx(uuid) to authenticated;
grant execute on function public.admin_wallet_refund_paid_tx(uuid) to authenticated;
grant execute on function public.admin_wallet_refunds_tx(date, date) to authenticated;

-- ── 7. 行為測試：用測試帳號，每一段做完都退回，不會留下任何東西 ──
do $$
declare
  v_msg text := '';
  v_own uuid; v_hq uuid; v_org uuid; v_m uuid; v_s uuid;
  v_c_own text; v_c_hq text;
  v_j jsonb; v_q jsonb; v_id uuid; v_err text; ok boolean; v_n int;
begin
  select auth_uid, org_id into v_own, v_org from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1;
  select auth_uid into v_hq from staff where role = 'hq' and org_id = v_org and auth_uid is not null and deleted_at is null limit 1;
  select m.id into v_m from members m join wallets w on w.member_id = m.id
   where m.org_id = v_org and m.is_test and not m.is_bot and m.deleted_at is null and w.balance = 0
     and not exists (select 1 from wallet_freezes f where f.member_id = m.id and f.unfrozen_at is null) order by m.created_at limit 1;
  select id into v_s from stores where org_id = v_org and code = 'S01';
  if v_own is null or v_hq is null or v_m is null or v_s is null then
    v_msg := '⚪ 找不到執行長、總部、餘額 0 的測試帳號或自由店，測不了';
  else
    v_c_own := jsonb_build_object('sub', v_own, 'role', 'authenticated')::text;
    v_c_hq  := jsonb_build_object('sub', v_hq, 'role', 'authenticated')::text;
    perform set_config('request.jwt.claims', v_c_own, true);

    -- ⓐ 儲 3,000 送 300、用掉 500 ⇒ 退 2,500，現金當場辦完
    begin
      update orgs set wallet_refund_limit = null, wallet_topup_max = null, wallet_balance_max = null where id = v_org;
      perform public.topup_tx(v_m, v_s, 3000, 3000, 'cash', 'rftest-1');
      insert into wallet_txns (org_id, store_id, member_id, type, amount, counter_account, ref_table) values (v_org, v_s, v_m, 'spend', -500, 'liability', 'orders');
      update wallets set balance = balance - 500 where member_id = v_m;
      v_q := public.admin_wallet_refund_quote_tx(v_m);
      ok := (v_q ->> 'paid_in')::int = 3000 and (v_q ->> 'used')::int = 500 and (v_q ->> 'refund')::int = 2500 and (v_q ->> 'bonus')::int = 0;
      v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓐ 付 3,000、用 500 ⇒ 退 ' || coalesce(v_q ->> 'refund', v_q ->> 'message') || E'\n';
      v_j := public.admin_wallet_refund_tx(v_m, 'cash', '行為測試', 2499);
      ok := (v_j ->> 'reason') = 'changed';
      v_j := public.admin_wallet_refund_tx(v_m, 'cash', ' ', 2500);
      ok := ok and (v_j ->> 'reason') = 'no_note';
      v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓑ 金額跟畫面不一樣、沒寫說明都擋下' || E'\n';
      v_j := public.admin_wallet_refund_tx(v_m, 'cash', '行為測試', 2500);
      ok := (v_j ->> 'status') = 'paid' and (select balance from wallets where member_id = v_m) = 0;
      v_q := public.wallet_pools(v_m);
      ok := ok and (v_q ->> 'balance')::int = 0 and (v_q ->> 'bonus')::int = 0
               and (select coalesce(sum(remaining), 0) from wallet_bonus_lots where member_id = v_m) = 0;
      v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓒ 現金退款當場完成，錢包歸零、流水與贈點批次都對得上' || E'\n';
      v_q := public.admin_wallet_tx(v_m);
      select x into v_q from jsonb_array_elements(v_q -> 'txns') x where x ->> 'kind' = 'refund' limit 1;
      select count(*) into v_n from app_notifications n where n.member_id = v_m and n.ref_id = (v_q ->> 'id')::uuid;
      ok := (v_q ->> 'ref_no') = (v_j ->> 'no') and (v_q ->> 'amount')::int = -2800 and v_n = 1
        and not exists (select 1 from notification_deliveries d join app_notifications n on n.id = d.notification_id where n.ref_id = (v_q ->> 'id')::uuid);
      v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓓ 流水有退款單號 ' || coalesce(v_q ->> 'ref_no', '（沒有）') || '，App 通知一則、沒有傳 LINE' || E'\n';
      raise exception 'migi_rollback';
    exception when others then if sqlerrm <> 'migi_rollback' then v_msg := v_msg || '🔴 ⓐ～ⓓ 測到一半出錯：' || sqlerrm || E'\n'; end if;
    end;

    -- ⓔ 還有贈點沒用完：贈點一起收回；匯款要再按一次「已經退錢」
    begin
      update orgs set wallet_refund_limit = null, wallet_topup_max = null, wallet_balance_max = null where id = v_org;
      perform public.topup_tx(v_m, v_s, 3000, 3000, 'cash', 'rftest-1');
      insert into wallet_txns (org_id, store_id, member_id, type, amount, counter_account, ref_table) values (v_org, v_s, v_m, 'spend', -200, 'liability', 'orders');
      update wallets set balance = balance - 200 where member_id = v_m;
      v_q := public.admin_wallet_refund_quote_tx(v_m);
      v_j := public.admin_wallet_refund_tx(v_m, 'transfer', '行為測試', 2800);
      v_id := (v_j ->> 'id')::uuid;
      ok := (v_q ->> 'used')::int = 200 and (v_q ->> 'bonus')::int = 100 and (v_j ->> 'status') = 'approved' and (select balance from wallets where member_id = v_m) = 0;
      v_j := public.admin_wallet_refund_paid_tx(v_id);
      ok := ok and (v_j ->> 'status') = 'paid';
      v_j := public.admin_wallet_refund_paid_tx(v_id);
      ok := ok and (v_j ->> 'reason') = 'done';
      v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓔ 用 200 ⇒ 退 2,800、收回贈點 100；匯款按一次完成，再按擋下' || E'\n';
      raise exception 'migi_rollback';
    exception when others then if sqlerrm <> 'migi_rollback' then v_msg := v_msg || '🔴 ⓔ 測到一半出錯：' || sqlerrm || E'\n'; end if;
    end;

    -- ⓕ 儲值兩次，第一次的本金已經用完：只算第二次（第一次送的 50 不扣）
    begin
      update orgs set wallet_refund_limit = null, wallet_topup_max = null, wallet_balance_max = null where id = v_org;
      perform public.topup_tx(v_m, v_s, 1000, 1000, 'cash', 'rftest-1');
      perform public.topup_tx(v_m, v_s, 3000, 3000, 'cash', 'rftest-2');
      insert into wallet_txns (org_id, store_id, member_id, type, amount, counter_account, ref_table)
      select v_org, v_s, v_m, 'spend', -a, 'liability', 'orders' from unnest(array[500, 500, 400]) a;
      update wallets set balance = balance - 1400 where member_id = v_m;
      v_q := public.admin_wallet_refund_quote_tx(v_m);
      ok := (v_q ->> 'paid_in')::int = 3000 and (v_q ->> 'used')::int = 350 and (v_q ->> 'refund')::int = 2650;
      v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓕ 儲兩次、第一次已用完 ⇒ 只算第二次，付 ' || (v_q ->> 'paid_in') || ' 用 ' || (v_q ->> 'used') || ' 退 ' || (v_q ->> 'refund') || E'\n';
      raise exception 'migi_rollback';
    exception when others then if sqlerrm <> 'migi_rollback' then v_msg := v_msg || '🔴 ⓕ 測到一半出錯：' || sqlerrm || E'\n'; end if;
    end;

    -- ⓖ 贈點過期收回的不算用掉；客訴補的贈點用掉也不扣
    begin
      update orgs set wallet_refund_limit = null, wallet_adjust_limit = null, wallet_topup_max = null, wallet_balance_max = null where id = v_org;
      perform public.topup_tx(v_m, v_s, 3000, 3000, 'cash', 'rftest-1');
      update wallet_bonus_lots set expires_on = (now() at time zone 'Asia/Taipei')::date - 1 where member_id = v_m and remaining > 0;
      perform public._wallet_bonus_daily();
      perform public.admin_wallet_adjust_tx(v_m, 'add', 'bonus', 100, 'comp', '行為測試');
      insert into wallet_txns (org_id, store_id, member_id, type, amount, counter_account, ref_table) values (v_org, v_s, v_m, 'spend', -100, 'liability', 'orders');
      update wallets set balance = balance - 100 where member_id = v_m;
      v_q := public.admin_wallet_refund_quote_tx(v_m);
      ok := (v_q ->> 'refund')::int = 3000 and (v_q ->> 'used')::int = 0;
      v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓖ 過期的 300 與用掉的客訴補償 100 都不扣 ⇒ 退 ' || (v_q ->> 'refund') || E'\n';
      raise exception 'migi_rollback';
    exception when others then if sqlerrm <> 'migi_rollback' then v_msg := v_msg || '🔴 ⓖ 測到一半出錯：' || sqlerrm || E'\n'; end if;
    end;

    -- ⓗ 打開核准門檻：等核准時點數鎖住、自己不能核准自己的、不核准要寫原因、不核准之後可以再用、另一位核准才歸零
    begin
      perform public.admin_wallet_save_limits_tx('{"refund":1000}'::jsonb);
      update orgs set wallet_topup_max = null, wallet_balance_max = null where id = v_org;
      perform public.topup_tx(v_m, v_s, 3000, 3000, 'cash', 'rftest-1');
      v_j := public.admin_wallet_refund_tx(v_m, 'cash', '行為測試', 3000);
      v_id := (v_j ->> 'id')::uuid;
      ok := (v_j ->> 'status') = 'pending' and (select balance from wallets where member_id = v_m) = 3300;
      v_err := '（沒有擋）';
      begin
        insert into wallet_txns (org_id, store_id, member_id, type, amount, counter_account, ref_table) values (v_org, v_s, v_m, 'spend', -100, 'liability', 'orders');
      exception when others then v_err := sqlerrm;
      end;
      ok := ok and v_err like '這位客人正在辦退款%';
      v_err := '（沒有擋）';
      begin perform public.topup_tx(v_m, v_s, 500, 500, 'cash', 'rftest-2'); exception when others then v_err := sqlerrm; end;
      ok := ok and v_err like '這位客人正在辦退款%';
      v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓗ 超過門檻要等核准，這時不能用點數、不能儲值' || E'\n';
      v_j := public.admin_wallet_refund_decide_tx(v_id, true, null);
      ok := (v_j ->> 'reason') = 'self';
      perform set_config('request.jwt.claims', v_c_hq, true);
      v_j := public.admin_wallet_refund_decide_tx(v_id, false, '');
      ok := ok and (v_j ->> 'reason') = 'no_reason';
      v_j := public.admin_wallet_refund_decide_tx(v_id, false, '行為測試');
      ok := ok and (v_j ->> 'status') = 'rejected';
      insert into wallet_txns (org_id, store_id, member_id, type, amount, counter_account, ref_table) values (v_org, v_s, v_m, 'spend', -100, 'liability', 'orders');
      update wallets set balance = balance - 100 where member_id = v_m;
      perform set_config('request.jwt.claims', v_c_own, true);
      v_j := public.admin_wallet_refund_tx(v_m, 'cash', '行為測試', 2900);
      v_id := (v_j ->> 'id')::uuid;
      perform set_config('request.jwt.claims', v_c_hq, true);
      v_j := public.admin_wallet_refund_decide_tx(v_id, true, null);
      ok := ok and (v_j ->> 'status') = 'approved' and (select balance from wallets where member_id = v_m) = 0;
      v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓘ 自己不能核准自己的；不核准要寫原因、之後點數可以再用；另一位核准才歸零' || E'\n';
      raise exception 'migi_rollback';
    exception when others then if sqlerrm <> 'migi_rollback' then v_msg := v_msg || '🔴 ⓗⓘ 測到一半出錯：' || sqlerrm || E'\n'; end if;
    end;

    -- ⓙ 凍結中不能退；沒有餘額不能退；不是總部的人不能退
    perform set_config('request.jwt.claims', v_c_own, true);
    begin
      v_j := public.admin_wallet_refund_tx(v_m, 'cash', '行為測試', 0);
      ok := (v_j ->> 'reason') = 'nothing';
      insert into wallet_freezes (org_id, member_id, reason) values (v_org, v_m, '行為測試');
      v_j := public.admin_wallet_refund_quote_tx(v_m);
      ok := ok and (v_j ->> 'reason') = 'blocked';
      perform set_config('request.jwt.claims', jsonb_build_object('sub', gen_random_uuid(), 'role', 'authenticated')::text, true);
      v_j := public.admin_wallet_refund_tx(v_m, 'cash', '行為測試', 100);
      ok := ok and (v_j ->> 'reason') = 'forbidden';
      v_j := public.admin_wallet_refunds_tx(current_date, current_date);
      ok := ok and (v_j ->> 'reason') = 'forbidden';
      v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓙ 沒餘額、凍結中、不是總部的人都擋下' || E'\n';
      raise exception 'migi_rollback';
    exception when others then if sqlerrm <> 'migi_rollback' then v_msg := v_msg || '🔴 ⓙ 測到一半出錯：' || sqlerrm || E'\n'; end if;
    end;
    perform set_config('request.jwt.claims', '', true);
  end if;
  perform set_config('migi.wallet_refund', v_msg, true);
end $$;

-- 驗證（單一 SELECT）
select '① 六支後台函式：登入的人叫得動、沒登入的叫不動；三支內部的前端叫不動' as 檢查,
       case when (select bool_and(has_function_privilege('authenticated', oid, 'execute') and not has_function_privilege('anon', oid, 'execute')) and count(*) = 6
                    from pg_proc where pronamespace = 'public'::regnamespace and proname like 'admin\_wallet\_refund%')
             and (select bool_and(not has_function_privilege('authenticated', oid, 'execute') and not has_function_privilege('anon', oid, 'execute')) and count(*) = 3
                    from pg_proc where pronamespace = 'public'::regnamespace and proname like '\_wallet\_refund\_%') then '✅' else '🔴' end as 結果
union all
select '② 退款表前端碰不到（RLS 開、沒有 policy、沒有授權）',
       case when (select relrowsecurity from pg_class where oid = 'public.wallet_refunds'::regclass)
             and not exists (select 1 from pg_policies where tablename = 'wallet_refunds')
             and not has_table_privilege('authenticated', 'public.wallet_refunds', 'select') then '✅' else '🔴' end
union all
select '③ 三支既有函式都帶上退款欄位，後台照樣叫得動',
       case when pg_get_functiondef('public.admin_wallet_tx(uuid)'::regprocedure) like '%wr.refund_no%'
             and pg_get_functiondef('public.admin_wallets_tx()'::regprocedure) like '%pending_refund%'
             and pg_get_functiondef('public.admin_wallet_save_limits_tx(jsonb)'::regprocedure) like '%wallet_refund_limit%'
             and has_function_privilege('authenticated', 'public.admin_wallet_tx(uuid)', 'execute')
             and has_function_privilege('authenticated', 'public.admin_wallets_tx()', 'execute')
             and has_function_privilege('authenticated', 'public.admin_wallet_save_limits_tx(jsonb)', 'execute') then '✅' else '🔴' end
union all
select '④ 退款核准門檻：' || coalesce((select max(wallet_refund_limit)::text from orgs), '不設（都不用第二個人同意）'),
       case when not exists (select 1 from orgs where wallet_refund_limit is not null) then '✅' else '🔴' end
union all
select '⑤ 測試沒有留下東西：退款單 ' || (select count(*) from wallet_refunds) || ' 張、補扣點門檻還是 ' || coalesce((select max(wallet_adjust_limit)::text from orgs), '不設'),
       case when not exists (select 1 from wallet_refunds) and not exists (select 1 from topup_orders where idempotency_key like 'rftest-%') then '✅' else '🔴' end
union all
select '⑥ 行為測試' || E'\n' || coalesce(nullif(current_setting('migi.wallet_refund', true), ''), '🔴 沒有測試訊息'), '看左邊每一格';
