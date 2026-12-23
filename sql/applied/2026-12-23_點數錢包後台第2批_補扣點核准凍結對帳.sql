-- 點數錢包後台第 2 批：補扣點與核准、凍結錢包、每日對帳、兩個門檻（2026-12-23；📄 docs/07-營運商業/點數錢包後台規劃.md）
--
--   補扣點   一張調整單（wallet_adjustments）。門檻以下寫了原因就直接入帳；超過門檻先等另一位核准才入帳。
--            🔴 提出的人不能核准自己的（後端擋）。入帳＝另外開一筆流水（type adjust），流水照舊只增不改。
--            補點要選補到本金還是贈點；扣點照系統原本的規則「贈點先扣」（_wallet_bonus_part，這裡不重寫）。
--   凍結     wallet_freezes 記每一次凍結與解凍。凍結期間結帳不能用點數（wallet_txns 上的觸發器擋「消費」那幾種），
--            儲值、補扣點、作廢儲值單照常；點數一點都不會少。
--            🔴 擋在觸發器，不改任何結帳函式：桌邊、加購、快速結帳、之後新增的結帳路徑都一樣擋。
--   每日對帳 一天一列：儲值、贈點、用點數、作廢、退款、人工調整、當天結餘；現在每一位的餘額跟流水對不對得上；
--            對不上的可以照流水重算（原本的 fix_wallet_balance_tx），誰按的記在 app_events。
--   門檻     orgs.wallet_adjust_limit   補扣點超過幾點要另一位核准（預設 1,000）
--            orgs.wallet_confirm_limit  一次用點數超過幾點要客人自己確認（預設 600；確認流程是第 3 批，這一批先把數字放進後台）
--            🔴 兩個都可以是 null ＝ 不設門檻（2026-12-23 使用者：「這兩種門檻也要能設定取消門檻」）。
--
--   新的後台函式九支（讀 can('wallet.read')、寫 can('wallet.write')，目前都是總部與執行長）：
--     admin_wallet_adjust_tx(會員, 補或扣, 補到哪一格, 點數, 原因, 說明)   提出一張調整單；門檻以下當場入帳
--     admin_wallet_adjust_decide_tx(調整單, 核准?, 說明)                 另一位核准（入帳）或退回（要寫原因）
--     admin_wallet_adjust_cancel_tx(調整單)                              提出的人自己撤回還沒核准的
--     admin_wallet_adjusts_tx(起, 訖)                                    調整單清單（期間內的＋所有還在等核准的）
--     admin_wallet_set_limits_tx(補扣點門檻, 客人確認門檻)                null ＝ 不設門檻
--     admin_wallet_freeze_tx(會員, 原因)／admin_wallet_unfreeze_tx(會員, 說明)
--     admin_wallet_recon_tx(起, 訖, 看測試帳號?)                          每日對帳
--     admin_wallet_fix_tx(會員)                                          把一位的餘額照流水重算
--   改兩支（簽名沒變，CREATE OR REPLACE，授權照舊）：
--     admin_wallets_tx()   每一位多「有沒有凍結」，另外回等核准幾張與兩個門檻
--     admin_wallet_tx(會員) 多凍結資訊、等核准幾張；人工補的贈點在流水上算「調整」不算「儲值送」，單號是調整單號
--   _wallet_txn_kind 多第三個參數（流水指向哪一種單）⇒ 改簽名，先 DROP 再建；它只給後台函式內部用，沒有對外授權。

-- ── 兩個門檻 ─────────────────────────────────────────────────────────────
alter table public.orgs add column if not exists wallet_adjust_limit bigint default 1000;
alter table public.orgs add column if not exists wallet_confirm_limit bigint default 600;
alter table public.orgs drop constraint if exists orgs_wallet_adjust_limit_chk;
alter table public.orgs add constraint orgs_wallet_adjust_limit_chk check (wallet_adjust_limit is null or wallet_adjust_limit >= 0);
alter table public.orgs drop constraint if exists orgs_wallet_confirm_limit_chk;
alter table public.orgs add constraint orgs_wallet_confirm_limit_chk check (wallet_confirm_limit is null or wallet_confirm_limit >= 0);
comment on column public.orgs.wallet_adjust_limit is '後台人工補點、扣點超過幾點要另一位核准才入帳；null ＝ 不設門檻（都不用核准）';
comment on column public.orgs.wallet_confirm_limit is '結帳一次用點數超過幾點要客人自己確認；null ＝ 不設門檻。確認流程還沒做（點數錢包第 3 批），做的時候讀這一欄';

-- ── 調整單 ───────────────────────────────────────────────────────────────
create sequence if not exists public.wallet_adjust_no_seq;
create table if not exists public.wallet_adjustments (
  id                     uuid primary key default gen_random_uuid(),
  org_id                 uuid not null references public.orgs(id) on delete restrict,
  adj_no                 text not null unique,
  member_id              uuid not null references public.members(id) on delete restrict,
  dir                    text not null check (dir in ('add', 'deduct')),
  pool                   text check (pool in ('principal', 'bonus')),
  amount                 bigint not null check (amount > 0),
  reason                 text not null check (reason in ('fix', 'comp', 'gift', 'penalty', 'other')),
  note                   text not null check (btrim(note) <> ''),
  status                 text not null default 'pending' check (status in ('pending', 'posted', 'rejected', 'cancelled')),
  requested_by_staff_id  uuid not null references public.staff(id) on delete restrict,
  requested_at           timestamptz not null default now(),
  decided_by_staff_id    uuid references public.staff(id) on delete restrict,
  decided_at             timestamptz,
  decide_note            text,
  txn_id                 uuid references public.wallet_txns(id) on delete restrict,
  bonus_part             bigint,
  constraint wallet_adjustments_pool_chk check ((dir = 'add') = (pool is not null))
);
comment on table public.wallet_adjustments is '後台人工補點、扣點的調整單。入帳時另外開一筆流水（txn_id）；超過門檻要另一位核准';
comment on column public.wallet_adjustments.pool is '補點補到哪一格：principal 本金／bonus 贈點；扣點是 null（扣點一律贈點先扣）';
comment on column public.wallet_adjustments.decided_by_staff_id is '核准或退回的人；門檻以下直接入帳的是 null（不用核准）';
comment on column public.wallet_adjustments.bonus_part is '入帳之後，這一筆動到贈點幾點（正數）；其餘是本金';
create index if not exists ix_wallet_adjustments_org_at on public.wallet_adjustments (org_id, requested_at desc);
create index if not exists ix_wallet_adjustments_member on public.wallet_adjustments (member_id);
alter table public.wallet_adjustments enable row level security;

-- ── 凍結紀錄 ─────────────────────────────────────────────────────────────
create table if not exists public.wallet_freezes (
  id                    uuid primary key default gen_random_uuid(),
  org_id                uuid not null references public.orgs(id) on delete restrict,
  member_id             uuid not null references public.members(id) on delete restrict,
  reason                text not null check (btrim(reason) <> ''),
  frozen_by_staff_id    uuid references public.staff(id) on delete restrict,
  frozen_at             timestamptz not null default now(),
  unfreeze_note         text,
  unfrozen_by_staff_id  uuid references public.staff(id) on delete restrict,
  unfrozen_at           timestamptz
);
comment on table public.wallet_freezes is '錢包凍結紀錄：unfrozen_at 是 null 的那一列＝現在凍結中。凍結期間結帳不能用點數';
create unique index if not exists uq_wallet_freezes_active on public.wallet_freezes (member_id) where unfrozen_at is null;
alter table public.wallet_freezes enable row level security;

-- 凍結期間不能用點數結帳：擋在流水上，所有結帳路徑都一樣
create or replace function public._wallet_txn_block_frozen()
returns trigger language plpgsql security definer set search_path to 'public' as $function$
begin
  if new.amount < 0 and new.type in ('spend', 'table_fee', 'fnb', 'merch', 'event_fee')
     and exists (select 1 from wallet_freezes f where f.member_id = new.member_id and f.unfrozen_at is null) then
    raise exception '這位客人的錢包已凍結，不能用點數，請改收現金或刷卡';
  end if;
  return new;
end $function$;
drop trigger if exists trg_wallet_txn_block_frozen on public.wallet_txns;
create trigger trg_wallet_txn_block_frozen before insert on public.wallet_txns
  for each row execute function public._wallet_txn_block_frozen();

-- ── 流水在畫面上算哪一種：多看「這一筆指向哪一種單」（人工補的贈點算調整，不算儲值送） ──
drop function if exists public._wallet_txn_kind(text, text);
create or replace function public._wallet_txn_kind(p_type text, p_counter text, p_ref text default null)
returns text language sql immutable set search_path to 'public' as $function$
  select case
    when p_ref = 'wallet_adjustments' then 'adjust'
    when p_type = 'topup' then 'topup'
    when p_type = 'adjust' and p_counter = 'promo_expense' then 'bonus'
    when p_type in ('spend', 'table_fee', 'fnb', 'merch', 'event_fee') then 'spend'
    when p_type = 'reversal' then 'reversal'
    when p_type = 'refund' then 'refund'
    else 'adjust' end;
$function$;

-- ── 調整單入帳（內部用）：開一筆流水、改餘額、把調整單標成已入帳 ──────────
create or replace function public._wallet_adjust_post(p_id uuid, p_staff uuid)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare
  v_a     wallet_adjustments%rowtype;
  v_bal   bigint;
  v_amt   bigint;
  v_txn   uuid;
  v_bonus bigint;
begin
  select * into v_a from wallet_adjustments where id = p_id for update;
  insert into wallets (member_id, org_id) values (v_a.member_id, v_a.org_id) on conflict (member_id) do nothing;
  select balance into v_bal from wallets where member_id = v_a.member_id for update;
  if v_a.dir = 'deduct' and v_bal < v_a.amount then
    return jsonb_build_object('ok', false, 'reason', 'short',
      'message', '錢包只剩 ' || to_char(v_bal, 'FM999,999,999') || ' 點，不夠扣 ' || to_char(v_a.amount, 'FM999,999,999') || ' 點');
  end if;
  v_amt := case v_a.dir when 'add' then v_a.amount else -v_a.amount end;

  insert into wallet_txns (org_id, member_id, type, amount, status, counter_account, idempotency_key, ref_table, ref_id, staff_id, note)
  values (v_a.org_id, v_a.member_id, 'adjust', v_amt, 'completed',
          case when v_a.dir = 'add' and v_a.pool = 'bonus' then 'promo_expense' else 'liability' end,
          'wallet-adjust:' || v_a.id, 'wallet_adjustments', v_a.id, p_staff,
          case v_a.reason when 'fix' then '操作錯誤更正' when 'comp' then '客訴補償' when 'gift' then '活動贈送' when 'penalty' then '違規處分' else '其他' end
            || '：' || v_a.note)
  returning id, bonus_amount into v_txn, v_bonus;

  update wallets set balance = balance + v_amt, updated_at = now() where member_id = v_a.member_id;
  update wallet_adjustments set status = 'posted', txn_id = v_txn, bonus_part = abs(coalesce(v_bonus, 0)) where id = p_id;
  return jsonb_build_object('ok', true, 'new_balance', v_bal + v_amt);
end $function$;

-- ── 提出一張調整單 ───────────────────────────────────────────────────────
create or replace function public.admin_wallet_adjust_tx(p_member uuid, p_dir text, p_pool text, p_amount bigint, p_reason text, p_note text)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare
  v_org   uuid := public.current_org_id();
  v_staff uuid;
  v_limit bigint;
  v_pool  text;
  v_bal   bigint;
  v_id    uuid;
  v_no    text;
  v_r     jsonb;
begin
  if not public.can('wallet.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以補點或扣點');
  end if;
  select staff_id into v_staff from public.current_staff();
  if v_staff is null then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '認不出你是哪一位，請重新登入');
  end if;
  if not exists (select 1 from members where id = p_member and org_id = v_org and deleted_at is null) then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這位會員');
  end if;
  if coalesce(p_dir, '') not in ('add', 'deduct') then
    return jsonb_build_object('ok', false, 'reason', 'bad_dir', 'message', '要選補點還是扣點');
  end if;
  if p_amount is null or p_amount <= 0 then
    return jsonb_build_object('ok', false, 'reason', 'bad_amount', 'message', '點數要大於 0');
  end if;
  if p_amount > 1000000 then
    return jsonb_build_object('ok', false, 'reason', 'bad_amount', 'message', '一次最多 1,000,000 點');
  end if;
  if (p_dir = 'add' and coalesce(p_reason, '') not in ('fix', 'comp', 'gift', 'other'))
     or (p_dir = 'deduct' and coalesce(p_reason, '') not in ('fix', 'penalty', 'other')) then
    return jsonb_build_object('ok', false, 'reason', 'bad_reason', 'message', '請選一個原因');
  end if;
  if btrim(coalesce(p_note, '')) = '' then
    return jsonb_build_object('ok', false, 'reason', 'no_note', 'message', '請寫說明');
  end if;
  if p_dir = 'add' then
    v_pool := coalesce(nullif(p_pool, ''), 'bonus');
    if v_pool not in ('principal', 'bonus') then
      return jsonb_build_object('ok', false, 'reason', 'bad_pool', 'message', '補點要選補到本金還是贈點');
    end if;
  else
    select coalesce(balance, 0) into v_bal from wallets where member_id = p_member;
    if coalesce(v_bal, 0) < p_amount then
      return jsonb_build_object('ok', false, 'reason', 'short',
        'message', '錢包只剩 ' || to_char(coalesce(v_bal, 0), 'FM999,999,999') || ' 點，不夠扣 ' || to_char(p_amount, 'FM999,999,999') || ' 點');
    end if;
  end if;

  select wallet_adjust_limit into v_limit from orgs where id = v_org;
  v_no := 'WA-' || to_char(now() at time zone 'Asia/Taipei', 'YYMMDD') || '-' || lpad(nextval('public.wallet_adjust_no_seq')::text, 4, '0');
  insert into wallet_adjustments (org_id, adj_no, member_id, dir, pool, amount, reason, note, requested_by_staff_id)
  values (v_org, v_no, p_member, p_dir, v_pool, p_amount, p_reason, btrim(p_note), v_staff)
  returning id into v_id;

  -- 沒設門檻，或沒超過門檻：當場入帳，不用核准
  if v_limit is null or p_amount <= v_limit then
    v_r := public._wallet_adjust_post(v_id, v_staff);
    if not (v_r ->> 'ok')::boolean then
      delete from wallet_adjustments where id = v_id;
      return v_r;
    end if;
    return jsonb_build_object('ok', true, 'id', v_id, 'no', v_no, 'status', 'posted', 'new_balance', v_r -> 'new_balance');
  end if;
  return jsonb_build_object('ok', true, 'id', v_id, 'no', v_no, 'status', 'pending');
end $function$;

-- ── 另一位核准或退回 ─────────────────────────────────────────────────────
create or replace function public.admin_wallet_adjust_decide_tx(p_id uuid, p_approve boolean, p_note text)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare
  v_org   uuid := public.current_org_id();
  v_staff uuid;
  v_a     wallet_adjustments%rowtype;
  v_r     jsonb;
begin
  if not public.can('wallet.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以核准補扣點');
  end if;
  select staff_id into v_staff from public.current_staff();
  if v_staff is null then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '認不出你是哪一位，請重新登入');
  end if;
  select * into v_a from wallet_adjustments where id = p_id and org_id = v_org for update;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這張調整單');
  end if;
  if v_a.status <> 'pending' then
    return jsonb_build_object('ok', false, 'reason', 'done', 'message', '這張調整單已經處理過了');
  end if;
  if v_a.requested_by_staff_id = v_staff then
    return jsonb_build_object('ok', false, 'reason', 'self', 'message', '自己提出的調整單要另一位核准');
  end if;

  if coalesce(p_approve, false) then
    v_r := public._wallet_adjust_post(p_id, v_staff);
    if not (v_r ->> 'ok')::boolean then return v_r; end if;
    update wallet_adjustments set decided_by_staff_id = v_staff, decided_at = now(), decide_note = nullif(btrim(coalesce(p_note, '')), '') where id = p_id;
    return jsonb_build_object('ok', true, 'status', 'posted', 'new_balance', v_r -> 'new_balance');
  end if;

  if btrim(coalesce(p_note, '')) = '' then
    return jsonb_build_object('ok', false, 'reason', 'no_reason', 'message', '退回要寫原因');
  end if;
  update wallet_adjustments set status = 'rejected', decided_by_staff_id = v_staff, decided_at = now(), decide_note = btrim(p_note) where id = p_id;
  return jsonb_build_object('ok', true, 'status', 'rejected');
end $function$;

-- ── 提出的人自己撤回 ─────────────────────────────────────────────────────
create or replace function public.admin_wallet_adjust_cancel_tx(p_id uuid)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare
  v_org   uuid := public.current_org_id();
  v_staff uuid;
  v_a     wallet_adjustments%rowtype;
begin
  if not public.can('wallet.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以撤回調整單');
  end if;
  select staff_id into v_staff from public.current_staff();
  select * into v_a from wallet_adjustments where id = p_id and org_id = v_org for update;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這張調整單');
  end if;
  if v_a.status <> 'pending' then
    return jsonb_build_object('ok', false, 'reason', 'done', 'message', '這張調整單已經處理過了');
  end if;
  if v_staff is null or v_a.requested_by_staff_id <> v_staff then
    return jsonb_build_object('ok', false, 'reason', 'not_mine', 'message', '只有提出的人可以撤回');
  end if;
  update wallet_adjustments set status = 'cancelled', decided_at = now() where id = p_id;
  return jsonb_build_object('ok', true, 'status', 'cancelled');
end $function$;

-- ── 調整單清單：期間內的，加上所有還在等核准的 ───────────────────────────
create or replace function public.admin_wallet_adjusts_tx(p_from date, p_to date)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $function$
declare
  v_org   uuid := public.current_org_id();
  v_staff uuid;
  v_rows  jsonb;
begin
  if not public.can('wallet.read') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以查看調整單');
  end if;
  if p_from is null or p_to is null or p_from > p_to then
    return jsonb_build_object('ok', false, 'reason', 'bad_range', 'message', '日期範圍不對');
  end if;
  select staff_id into v_staff from public.current_staff();

  select coalesce(jsonb_agg(jsonb_build_object(
           'id', a.id, 'no', a.adj_no, 'member_id', a.member_id, 'name', m.display_name, 'phone', m.phone, 'is_test', m.is_test,
           'dir', a.dir, 'pool', a.pool, 'amount', a.amount, 'reason', a.reason, 'note', a.note, 'status', a.status,
           'at', to_char(a.requested_at at time zone 'Asia/Taipei', 'YYYY-MM-DD HH24:MI'),
           'by', (select s.name from staff s where s.id = a.requested_by_staff_id),
           'decided_by', (select s.name from staff s where s.id = a.decided_by_staff_id),
           'decided_at', to_char(a.decided_at at time zone 'Asia/Taipei', 'YYYY-MM-DD HH24:MI'),
           'decide_note', a.decide_note,
           'bonus_part', a.bonus_part,
           'principal_part', case when a.bonus_part is null then null else a.amount - a.bonus_part end,
           'mine', (v_staff is not null and a.requested_by_staff_id = v_staff),
           'can_decide', (a.status = 'pending' and v_staff is not null and a.requested_by_staff_id <> v_staff and public.can('wallet.write')))
         order by a.requested_at desc), '[]'::jsonb)
    into v_rows
    from wallet_adjustments a join members m on m.id = a.member_id
   where a.org_id = v_org
     and (a.status = 'pending' or (a.requested_at at time zone 'Asia/Taipei')::date between p_from and p_to);
  return jsonb_build_object('ok', true, 'rows', v_rows);
end $function$;

-- ── 兩個門檻（null ＝ 不設門檻） ─────────────────────────────────────────
create or replace function public.admin_wallet_set_limits_tx(p_adjust bigint, p_confirm bigint)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
begin
  if not public.can('wallet.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以改門檻');
  end if;
  if (p_adjust is not null and (p_adjust < 0 or p_adjust > 10000000)) or (p_confirm is not null and (p_confirm < 0 or p_confirm > 10000000)) then
    return jsonb_build_object('ok', false, 'reason', 'bad_amount', 'message', '門檻要是 0 以上的整數');
  end if;
  update orgs set wallet_adjust_limit = p_adjust, wallet_confirm_limit = p_confirm where id = public.current_org_id();
  return jsonb_build_object('ok', true);
end $function$;

-- ── 凍結、解凍 ───────────────────────────────────────────────────────────
create or replace function public.admin_wallet_freeze_tx(p_member uuid, p_reason text)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare
  v_org   uuid := public.current_org_id();
  v_staff uuid;
begin
  if not public.can('wallet.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以凍結錢包');
  end if;
  select staff_id into v_staff from public.current_staff();
  if not exists (select 1 from members where id = p_member and org_id = v_org and deleted_at is null) then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這位會員');
  end if;
  if btrim(coalesce(p_reason, '')) = '' then
    return jsonb_build_object('ok', false, 'reason', 'no_reason', 'message', '凍結要寫原因');
  end if;
  if exists (select 1 from wallet_freezes where member_id = p_member and unfrozen_at is null) then
    return jsonb_build_object('ok', false, 'reason', 'already', 'message', '這位客人的錢包已經凍結了');
  end if;
  insert into wallet_freezes (org_id, member_id, reason, frozen_by_staff_id) values (v_org, p_member, btrim(p_reason), v_staff);
  return jsonb_build_object('ok', true);
end $function$;

create or replace function public.admin_wallet_unfreeze_tx(p_member uuid, p_note text)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare
  v_org   uuid := public.current_org_id();
  v_staff uuid;
  v_n     int;
begin
  if not public.can('wallet.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以解凍錢包');
  end if;
  select staff_id into v_staff from public.current_staff();
  if btrim(coalesce(p_note, '')) = '' then
    return jsonb_build_object('ok', false, 'reason', 'no_reason', 'message', '解凍要寫說明');
  end if;
  update wallet_freezes set unfrozen_at = now(), unfrozen_by_staff_id = v_staff, unfreeze_note = btrim(p_note)
   where member_id = p_member and org_id = v_org and unfrozen_at is null;
  get diagnostics v_n = row_count;
  if v_n = 0 then
    return jsonb_build_object('ok', false, 'reason', 'not_frozen', 'message', '這位客人的錢包沒有凍結');
  end if;
  return jsonb_build_object('ok', true);
end $function$;

-- ── 每日對帳 ─────────────────────────────────────────────────────────────
create or replace function public.admin_wallet_recon_tx(p_from date, p_to date, p_test boolean default false)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $function$
declare
  v_org   uuid := public.current_org_id();
  v_test  boolean := coalesce(p_test, false);
  v_now   jsonb;
  v_days  jsonb;
  v_open  bigint;
begin
  if not public.can('wallet.read') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以查看對帳');
  end if;
  if p_from is null or p_to is null or p_from > p_to then
    return jsonb_build_object('ok', false, 'reason', 'bad_range', 'message', '日期範圍不對');
  end if;

  -- 現在：每一位的餘額跟他的流水加總
  with t as (
    select member_id, sum(amount) total, sum(bonus_amount) bonus
      from wallet_txns where org_id = v_org and status = 'completed' group by member_id),
  r as (
    select m.id, m.display_name name, m.phone, w.balance, coalesce(t.total, 0) total, coalesce(t.bonus, 0) bonus
      from wallets w join members m on m.id = w.member_id
      left join t on t.member_id = w.member_id
     where w.org_id = v_org and m.is_test = v_test)
  select jsonb_build_object(
           'wallets', count(*), 'has', count(*) filter (where balance > 0),
           'balance', coalesce(sum(balance), 0), 'txn_sum', coalesce(sum(total), 0),
           'bonus', coalesce(sum(bonus), 0), 'principal', coalesce(sum(total) - sum(bonus), 0),
           'mismatches', coalesce(jsonb_agg(jsonb_build_object(
               'member_id', id, 'name', name, 'phone', phone, 'balance', balance, 'txn_sum', total, 'diff', balance - total)
             order by abs(balance - total) desc) filter (where balance <> total), '[]'::jsonb))
    into v_now from r;

  select coalesce(sum(t.amount), 0) into v_open
    from wallet_txns t join members m on m.id = t.member_id
   where t.org_id = v_org and t.status = 'completed' and m.is_test = v_test
     and (t.created_at at time zone 'Asia/Taipei')::date < p_from;

  -- 一天一列（台北日期）；結餘是從第一筆流水一路加到那一天
  with x as (
    select (t.created_at at time zone 'Asia/Taipei')::date d,
           public._wallet_txn_kind(t.type::text, t.counter_account, t.ref_table) kind, t.amount, t.bonus_amount
      from wallet_txns t join members m on m.id = t.member_id
     where t.org_id = v_org and t.status = 'completed' and m.is_test = v_test
       and (t.created_at at time zone 'Asia/Taipei')::date <= p_to),
  dd as (
    select d, count(*) n,
           coalesce(sum(amount) filter (where kind = 'topup'), 0) topup,
           coalesce(sum(amount) filter (where kind = 'bonus'), 0) bonus,
           coalesce(sum(amount) filter (where kind = 'spend'), 0) spend,
           coalesce(sum(amount) filter (where kind = 'reversal'), 0) reversal,
           coalesce(sum(amount) filter (where kind = 'refund'), 0) refund,
           coalesce(sum(amount) filter (where kind = 'adjust'), 0) adjust,
           sum(amount) net, sum(bonus_amount) net_bonus
      from x group by d),
  cc as (
    select dd.*, sum(net) over (order by d) closing, sum(net_bonus) over (order by d) closing_bonus from dd)
  select coalesce(jsonb_agg(jsonb_build_object(
           'd', to_char(d, 'YYYY-MM-DD'), 'n', n, 'topup', topup, 'bonus', bonus, 'spend', spend, 'reversal', reversal,
           'refund', refund, 'adjust', adjust, 'net', net, 'closing', closing, 'closing_bonus', closing_bonus)
         order by d desc), '[]'::jsonb)
    into v_days from cc where d >= p_from;

  return jsonb_build_object('ok', true, 'today', (now() at time zone 'Asia/Taipei')::date, 'test', v_test,
    'now', v_now, 'opening', v_open, 'days', v_days,
    'audit', (select jsonb_build_object('n', count(*), 'last', to_char(max(created_at) at time zone 'Asia/Taipei', 'YYYY-MM-DD HH24:MI'))
                from app_events where org_id = v_org and event = 'wallet_mismatch' and created_at > now() - interval '90 days'));
end $function$;

-- ── 把一位的餘額照流水重算 ───────────────────────────────────────────────
create or replace function public.admin_wallet_fix_tx(p_member uuid)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare
  v_org   uuid := public.current_org_id();
  v_staff uuid;
  v_r     jsonb;
begin
  if not public.can('wallet.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以重算餘額');
  end if;
  select staff_id into v_staff from public.current_staff();
  v_r := public.fix_wallet_balance_tx(v_org, p_member);
  if not coalesce((v_r ->> 'ok')::boolean, false) then
    return jsonb_build_object('ok', false, 'reason', 'fix_failed', 'message', coalesce(v_r ->> 'reason', '重算失敗'));
  end if;
  if coalesce((v_r ->> 'changed')::boolean, false) then
    insert into app_events (org_id, member_id, event, props, created_at)
    values (v_org, null, 'admin_wallet_fix',
            jsonb_build_object('member', p_member, 'staff', v_staff, 'old', v_r -> 'old_balance', 'new', v_r -> 'new_balance'), now());
  end if;
  return jsonb_build_object('ok', true, 'changed', coalesce((v_r ->> 'changed')::boolean, false),
    'old_balance', v_r -> 'old_balance', 'new_balance', coalesce(v_r -> 'new_balance', v_r -> 'balance'));
end $function$;

-- ── 錢包清單：多凍結、等核准幾張、兩個門檻 ───────────────────────────────
create or replace function public.admin_wallets_tx()
returns jsonb language plpgsql stable security definer set search_path to 'public' as $function$
declare
  v_org   uuid := public.current_org_id();
  v_today date := (now() at time zone 'Asia/Taipei')::date;
  v_m0    date := date_trunc('month', (now() at time zone 'Asia/Taipei')::date)::date;
  v_rows  jsonb;
  v_sum   jsonb;
begin
  if not public.can('wallet.read') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以查看會員的錢包');
  end if;

  with t as (
    select member_id, sum(amount) total, sum(bonus_amount) bonus, max(created_at) last_at
      from wallet_txns where org_id = v_org and status = 'completed' group by member_id),
  r as (
    select m.id member_id, m.display_name name, m.phone, m.is_test, w.balance,
           coalesce(t.bonus, 0) bonus, w.balance - coalesce(t.bonus, 0) principal,
           t.last_at, (w.balance <> coalesce(t.total, 0)) mismatch,
           exists (select 1 from wallet_freezes f where f.member_id = m.id and f.unfrozen_at is null) frozen
      from wallets w join members m on m.id = w.member_id
      left join t on t.member_id = w.member_id
     where w.org_id = v_org and m.deleted_at is null)
  select coalesce(jsonb_agg(jsonb_build_object(
           'member_id', member_id, 'name', name, 'phone', phone, 'is_test', is_test,
           'balance', balance, 'bonus', bonus, 'principal', principal, 'mismatch', mismatch, 'frozen', frozen,
           'last_at', to_char(last_at at time zone 'Asia/Taipei', 'YYYY-MM-DD HH24:MI'))), '[]'::jsonb),
         jsonb_build_object(
           'principal', coalesce(sum(principal) filter (where not is_test), 0),
           'bonus', coalesce(sum(bonus) filter (where not is_test), 0),
           'mismatch', count(*) filter (where mismatch and not is_test))
    into v_rows, v_sum from r;

  return jsonb_build_object('ok', true, 'today', v_today, 'rows', v_rows,
    'limit', (select wallet_adjust_limit from orgs where id = v_org),
    'confirm_limit', (select wallet_confirm_limit from orgs where id = v_org),
    'sum', v_sum
      || jsonb_build_object('pending', (select count(*) from wallet_adjustments where org_id = v_org and status = 'pending'))
      || (select jsonb_build_object('month_topup', coalesce(sum(o.amount_twd), 0), 'month_topup_n', count(*))
            from topup_orders o join members m on m.id = o.member_id
           where o.org_id = v_org and o.status = 'paid' and not m.is_test
             and (o.created_at at time zone 'Asia/Taipei')::date >= v_m0)
      || (select jsonb_build_object('month_spend', coalesce(-sum(x.amount), 0), 'month_spend_bonus', coalesce(-sum(x.bonus_amount), 0))
            from wallet_txns x join members m on m.id = x.member_id
           where x.org_id = v_org and x.status = 'completed' and not m.is_test
             and public._wallet_txn_kind(x.type::text, x.counter_account, x.ref_table) = 'spend'
             and (x.created_at at time zone 'Asia/Taipei')::date >= v_m0));
end $function$;

-- ── 一位會員的錢包：多凍結、等核准幾張；調整單的流水帶單號 ───────────────
create or replace function public.admin_wallet_tx(p_member uuid)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $function$
declare
  v_org uuid := public.current_org_id();
  v_m   members%rowtype;
  v_bal bigint;
  v_p   jsonb;
begin
  if not public.can('wallet.read') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以查看會員的錢包');
  end if;
  select * into v_m from members where id = p_member and org_id = v_org and deleted_at is null;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這位會員');
  end if;
  select balance into v_bal from wallets where member_id = p_member;
  v_p := public.wallet_pools(p_member);

  return jsonb_build_object(
    'ok', true, 'member_id', v_m.id, 'name', v_m.display_name, 'phone', v_m.phone, 'is_test', v_m.is_test,
    'tier', (select label from member_tiers where code = v_m.tier::text),
    'joined_at', to_char(v_m.created_at at time zone 'Asia/Taipei', 'YYYY-MM-DD'),
    'balance', coalesce(v_bal, 0),
    'bonus', coalesce((v_p ->> 'bonus')::bigint, 0),
    'principal', coalesce(v_bal, 0) - coalesce((v_p ->> 'bonus')::bigint, 0),
    'frozen', (select jsonb_build_object('at', to_char(f.frozen_at at time zone 'Asia/Taipei', 'YYYY-MM-DD HH24:MI'), 'reason', f.reason,
                                         'by', (select s.name from staff s where s.id = f.frozen_by_staff_id))
                 from wallet_freezes f where f.member_id = p_member and f.unfrozen_at is null),
    'pending', (select count(*) from wallet_adjustments a where a.member_id = p_member and a.status = 'pending'),
    'total_topup', (select coalesce(sum(amount_twd), 0) from topup_orders where member_id = p_member and status = 'paid'),
    'topup_n', (select count(*) from topup_orders where member_id = p_member and status = 'paid'),
    'total_bonus', (select coalesce(sum(bonus_points), 0) from topup_orders where member_id = p_member and status = 'paid'),
    'total_spend', (select coalesce(-sum(amount), 0) from wallet_txns
                     where member_id = p_member and status = 'completed' and public._wallet_txn_kind(type::text, counter_account, ref_table) = 'spend'),
    'total_spend_bonus', (select coalesce(-sum(bonus_amount), 0) from wallet_txns
                           where member_id = p_member and status = 'completed' and public._wallet_txn_kind(type::text, counter_account, ref_table) = 'spend'),
    'txns', (
      -- 結餘：照時間一筆一筆加。同一次結帳的幾筆時間一樣 ⇒ 先儲值、再贈點、最後才扣點
      with x as (
        select t.*, public._wallet_txn_kind(t.type::text, t.counter_account, t.ref_table) kind,
               sum(t.amount) over (order by t.created_at,
                 case when t.type = 'topup' then 0 when t.type = 'adjust' and t.counter_account = 'promo_expense' then 1 else 2 end, t.id) bal,
               row_number() over (order by t.created_at desc,
                 case when t.type = 'topup' then 0 when t.type = 'adjust' and t.counter_account = 'promo_expense' then 1 else 2 end desc, t.id desc) rn
          from wallet_txns t where t.member_id = p_member and t.status = 'completed')
      select coalesce(jsonb_agg(jsonb_build_object(
               'id', x.id, 'at', to_char(x.created_at at time zone 'Asia/Taipei', 'YYYY-MM-DD HH24:MI'), 'kind', x.kind,
               'amount', x.amount, 'bonus_amount', x.bonus_amount, 'balance_after', x.bal,
               'title', case x.kind
                 when 'topup' then '儲值 ' || to_char(x.amount, 'FM999,999,999')
                   || coalesce('（' || case tp.pay_method when 'cash' then '現金' when 'credit_card' then '刷卡' when 'line_pay' then 'LINE Pay'
                                                         when 'jko' then '街口' else '其他' end || '）', '')
                 when 'bonus' then '儲值送 ' || to_char(x.amount, 'FM999,999,999') || ' 點'
                 when 'spend' then coalesce((select (array_agg(i.name order by i.created_at, i.id))[1]
                                                    || case when count(*) > 1 then ' 等 ' || count(*) || ' 項' else '' end
                                               from order_items i where i.order_id = od.id), '消費')
                 when 'reversal' then '儲值單作廢'
                 when 'refund' then '退款'
                 else case when x.amount >= 0 then '補點' else '扣點' end end,
               'ref_no', coalesce(tp.topup_no, od.order_no, wa.adj_no),
               'store', (select s.name from stores s where s.id = x.store_id),
               'staff', (select s.name from staff s where s.id = x.staff_id),
               'note', case when x.kind in ('adjust', 'refund') then x.note
                            when x.kind = 'reversal' then nullif(regexp_replace(coalesce(x.note, ''), '（(本金|贈點)）$', ''), '儲值沖正') end,
               'reversed', exists (select 1 from wallet_txns r where r.reverses_txn_id = x.id and r.status = 'completed'))
             order by x.rn), '[]'::jsonb)
        from x
        left join topup_orders tp on x.ref_table = 'topup_orders' and tp.id = x.ref_id
        left join orders od on x.ref_table = 'orders' and od.id = x.ref_id
        left join wallet_adjustments wa on x.ref_table = 'wallet_adjustments' and wa.id = x.ref_id
       where x.rn <= 3000));
end $function$;

-- 預設權限是全關（硬規則 2.7）：要給後台叫的明確開給登入的人；底線開頭的內部函式不開
grant execute on function public.admin_wallet_adjust_tx(uuid, text, text, bigint, text, text) to authenticated;
grant execute on function public.admin_wallet_adjust_decide_tx(uuid, boolean, text) to authenticated;
grant execute on function public.admin_wallet_adjust_cancel_tx(uuid) to authenticated;
grant execute on function public.admin_wallet_adjusts_tx(date, date) to authenticated;
grant execute on function public.admin_wallet_set_limits_tx(bigint, bigint) to authenticated;
grant execute on function public.admin_wallet_freeze_tx(uuid, text) to authenticated;
grant execute on function public.admin_wallet_unfreeze_tx(uuid, text) to authenticated;
grant execute on function public.admin_wallet_recon_tx(date, date, boolean) to authenticated;
grant execute on function public.admin_wallet_fix_tx(uuid) to authenticated;

-- ── 行為測試：用執行長與總部管理員兩個身分實際叫一次；會寫入的做完整段回滾，線上資料一筆都不留 ──
do $$
declare
  v_own   uuid;   -- 執行長的登入身分
  v_hq    uuid;   -- 總部管理員的登入身分（當「另一位」）
  v_org   uuid;
  v_m     uuid;
  v_msg   text := '';
  v_w     text := '';
  v_j     jsonb;
  v_id    uuid;
  v_b0    bigint;
  v_b1    bigint;
  v_p0    jsonb;
  v_p1    jsonb;
  v_n     bigint;
  ok      boolean;
  blocked boolean;
begin
  -- ⓐ 沒登入的人：讀取都擋
  ok := (public.admin_wallet_adjusts_tx(current_date - 30, current_date) ->> 'reason') = 'forbidden'
        and (public.admin_wallet_recon_tx(current_date - 30, current_date) ->> 'reason') = 'forbidden';
  v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓐ 沒登入的人看不到調整單與對帳' || E'\n';

  select auth_uid, org_id into v_own, v_org from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1;
  select auth_uid into v_hq from staff where role = 'hq' and auth_uid is not null and deleted_at is null and org_id = v_org limit 1;
  select m.id into v_m from members m join wallets w on w.member_id = m.id
   where m.org_id = v_org and m.is_test and m.deleted_at is null order by w.balance desc limit 1;

  if v_own is null or v_m is null then
    v_msg := v_msg || '⚪ 找不到執行長的登入身分或測試帳號，後面幾格測不了';
  else
    perform set_config('request.jwt.claims', jsonb_build_object('sub', v_own, 'role', 'authenticated')::text, true);
    begin
      -- ⓑ 門檻：可以改、可以取消（null）、負的擋下
      v_j := public.admin_wallet_set_limits_tx(null, null);
      ok := (v_j ->> 'ok')::boolean;
      ok := ok and (select wallet_adjust_limit is null and wallet_confirm_limit is null from orgs where id = v_org);
      v_j := public.admin_wallet_set_limits_tx(-1, 600);
      ok := ok and (v_j ->> 'reason') = 'bad_amount';
      v_j := public.admin_wallet_set_limits_tx(1000, 600);
      ok := ok and (v_j ->> 'ok')::boolean;
      ok := ok and (select wallet_adjust_limit = 1000 and wallet_confirm_limit = 600 from orgs where id = v_org);
      v_j := public.admin_wallets_tx();
      ok := ok and (v_j ->> 'limit')::bigint = 1000 and (v_j ->> 'confirm_limit')::bigint = 600;
      v_w := v_w || case when ok then '✅' else '🔴' end || ' ⓑ 兩個門檻：可以取消、可以改回 1,000 與 600、負的擋下，錢包清單讀得到' || E'\n';

      -- ⓒ 門檻以下補贈點 50：當場入帳，餘額與贈點各多 50
      select balance into v_b0 from wallets where member_id = v_m;
      v_p0 := public.wallet_pools(v_m);
      v_j := public.admin_wallet_adjust_tx(v_m, 'add', 'bonus', 50, 'comp', '行為測試');
      select balance into v_b1 from wallets where member_id = v_m;
      v_p1 := public.wallet_pools(v_m);
      ok := (v_j ->> 'ok')::boolean and (v_j ->> 'status') = 'posted' and v_b1 = v_b0 + 50
            and (v_p1 ->> 'bonus')::bigint = (v_p0 ->> 'bonus')::bigint + 50 and (v_p1 ->> 'principal')::bigint = (v_p0 ->> 'principal')::bigint;
      v_w := v_w || case when ok then '✅' else '🔴' end || ' ⓒ 補贈點 50：當場入帳，餘額與贈點各多 50、本金沒動' || E'\n';

      -- ⓓ 補本金 60：本金多 60、贈點沒動；沒寫說明、沒選原因、0 點都擋
      v_j := public.admin_wallet_adjust_tx(v_m, 'add', 'principal', 60, 'fix', '行為測試');
      v_p0 := public.wallet_pools(v_m);
      ok := (v_j ->> 'status') = 'posted' and (v_p0 ->> 'principal')::bigint = (v_p1 ->> 'principal')::bigint + 60 and (v_p0 ->> 'bonus')::bigint = (v_p1 ->> 'bonus')::bigint;
      ok := ok and (public.admin_wallet_adjust_tx(v_m, 'add', 'bonus', 10, 'comp', '  ') ->> 'reason') = 'no_note'
            and (public.admin_wallet_adjust_tx(v_m, 'add', 'bonus', 10, 'penalty', '行為測試') ->> 'reason') = 'bad_reason'
            and (public.admin_wallet_adjust_tx(v_m, 'add', 'bonus', 0, 'comp', '行為測試') ->> 'reason') = 'bad_amount';
      v_w := v_w || case when ok then '✅' else '🔴' end || ' ⓓ 補本金 60：本金多 60、贈點沒動；沒寫說明、原因不對、0 點都擋下' || E'\n';

      -- ⓔ 扣點：扣超過餘額擋下；扣 80 ⇒ 贈點先扣
      select balance into v_b0 from wallets where member_id = v_m;
      v_j := public.admin_wallet_adjust_tx(v_m, 'deduct', null, v_b0 + 1, 'fix', '行為測試');
      ok := (v_j ->> 'reason') = 'short';
      v_p0 := public.wallet_pools(v_m);
      v_j := public.admin_wallet_adjust_tx(v_m, 'deduct', null, 80, 'fix', '行為測試');
      v_p1 := public.wallet_pools(v_m);
      select bonus_part into v_n from wallet_adjustments where id = (v_j ->> 'id')::uuid;
      ok := ok and (v_j ->> 'status') = 'posted' and (v_p1 ->> 'balance')::bigint = (v_p0 ->> 'balance')::bigint - 80
            and v_n = least(80, (v_p0 ->> 'bonus')::bigint) and (v_p1 ->> 'bonus')::bigint = (v_p0 ->> 'bonus')::bigint - v_n;
      v_w := v_w || case when ok then '✅' else '🔴' end || ' ⓔ 扣點：超過餘額擋下；扣 80 其中贈點 ' || coalesce(v_n::text, '?') || '（贈點先扣）' || E'\n';

      -- ⓕ 超過門檻補 5,000：先等核准、餘額不動；自己核准擋下；另一位核准才入帳
      select balance into v_b0 from wallets where member_id = v_m;
      v_j := public.admin_wallet_adjust_tx(v_m, 'add', 'bonus', 5000, 'gift', '行為測試');
      v_id := (v_j ->> 'id')::uuid;
      select balance into v_b1 from wallets where member_id = v_m;
      ok := (v_j ->> 'status') = 'pending' and v_b1 = v_b0;
      v_j := public.admin_wallet_adjust_decide_tx(v_id, true, null);
      ok := ok and (v_j ->> 'reason') = 'self';
      v_j := public.admin_wallets_tx();
      ok := ok and (v_j -> 'sum' ->> 'pending')::int = 1;
      if v_hq is null then
        v_w := v_w || case when ok then '✅' else '🔴' end || ' ⓕ 超過門檻先等核准、自己核准擋下（⚪ 找不到總部管理員的登入身分，另一位核准那一半測不了）' || E'\n';
      else
        perform set_config('request.jwt.claims', jsonb_build_object('sub', v_hq, 'role', 'authenticated')::text, true);
        v_j := public.admin_wallet_adjusts_tx(current_date - 1, current_date + 1);
        ok := ok and exists (select 1 from jsonb_array_elements(v_j -> 'rows') r where (r ->> 'id')::uuid = v_id and (r ->> 'can_decide')::boolean and not (r ->> 'mine')::boolean);
        v_j := public.admin_wallet_adjust_cancel_tx(v_id);
        ok := ok and (v_j ->> 'reason') = 'not_mine';
        v_j := public.admin_wallet_adjust_decide_tx(v_id, true, null);
        select balance into v_b1 from wallets where member_id = v_m;
        ok := ok and (v_j ->> 'status') = 'posted' and v_b1 = v_b0 + 5000
              and (select status = 'posted' and decided_by_staff_id is not null and decided_by_staff_id <> requested_by_staff_id and txn_id is not null
                     from wallet_adjustments where id = v_id);
        v_j := public.admin_wallet_adjust_decide_tx(v_id, true, null);
        ok := ok and (v_j ->> 'reason') = 'done';
        v_w := v_w || case when ok then '✅' else '🔴' end || ' ⓕ 補 5,000：先等核准、餘額不動；自己核准擋下、別人不能替他撤回；另一位核准後多 5,000 並記下是誰；重複核准擋下' || E'\n';

        -- ⓖ 退回要寫原因；退回之後不入帳。提出的人可以撤回
        v_j := public.admin_wallet_adjust_tx(v_m, 'add', 'bonus', 3000, 'gift', '行為測試');   -- 這一張是總部管理員提出的
        v_id := (v_j ->> 'id')::uuid;
        perform set_config('request.jwt.claims', jsonb_build_object('sub', v_own, 'role', 'authenticated')::text, true);
        select balance into v_b0 from wallets where member_id = v_m;
        v_j := public.admin_wallet_adjust_decide_tx(v_id, false, ' ');
        ok := (v_j ->> 'reason') = 'no_reason';
        v_j := public.admin_wallet_adjust_decide_tx(v_id, false, '金額不對');
        select balance into v_b1 from wallets where member_id = v_m;
        ok := ok and (v_j ->> 'status') = 'rejected' and v_b1 = v_b0
              and (select status = 'rejected' and decide_note = '金額不對' and txn_id is null from wallet_adjustments where id = v_id);
        v_j := public.admin_wallet_adjust_tx(v_m, 'add', 'bonus', 3000, 'gift', '行為測試');
        v_id := (v_j ->> 'id')::uuid;
        v_j := public.admin_wallet_adjust_cancel_tx(v_id);
        ok := ok and (v_j ->> 'status') = 'cancelled' and (select status = 'cancelled' from wallet_adjustments where id = v_id);
        v_w := v_w || case when ok then '✅' else '🔴' end || ' ⓖ 退回沒寫原因擋下；退回後餘額不動；提出的人可以撤回' || E'\n';
      end if;
      perform set_config('request.jwt.claims', jsonb_build_object('sub', v_own, 'role', 'authenticated')::text, true);

      -- ⓗ 取消門檻之後，5,000 也當場入帳
      v_j := public.admin_wallet_set_limits_tx(null, 600);
      v_j := public.admin_wallet_adjust_tx(v_m, 'add', 'bonus', 5000, 'gift', '行為測試');
      ok := (v_j ->> 'status') = 'posted';
      v_j := public.admin_wallet_set_limits_tx(0, 600);
      v_j := public.admin_wallet_adjust_tx(v_m, 'add', 'bonus', 1, 'gift', '行為測試');
      ok := ok and (v_j ->> 'status') = 'pending';
      v_w := v_w || case when ok then '✅' else '🔴' end || ' ⓗ 不設門檻時 5,000 點當場入帳；門檻設 0 時 1 點也要核准' || E'\n';

      -- ⓘ 凍結：沒寫原因擋；凍結後不能用點數（消費的流水寫不進去），補點照常；解凍後又可以
      v_j := public.admin_wallet_freeze_tx(v_m, ' ');
      ok := (v_j ->> 'reason') = 'no_reason';
      v_j := public.admin_wallet_freeze_tx(v_m, '行為測試');
      ok := ok and (v_j ->> 'ok')::boolean;
      v_j := public.admin_wallet_freeze_tx(v_m, '再一次');
      ok := ok and (v_j ->> 'reason') = 'already';
      v_j := public.admin_wallet_tx(v_m);
      ok := ok and (v_j -> 'frozen' ->> 'reason') = '行為測試';
      blocked := false;
      begin
        insert into wallet_txns (org_id, member_id, type, amount, status, counter_account, note) values (v_org, v_m, 'spend', -1, 'completed', 'liability', '行為測試');
      exception when others then
        blocked := sqlerrm like '%已凍結%';
      end;
      ok := ok and blocked;
      v_j := public.admin_wallet_set_limits_tx(1000, 600);
      v_j := public.admin_wallet_adjust_tx(v_m, 'add', 'bonus', 5, 'comp', '行為測試');
      ok := ok and (v_j ->> 'status') = 'posted';
      v_j := public.admin_wallet_unfreeze_tx(v_m, ' ');
      ok := ok and (v_j ->> 'reason') = 'no_reason';
      v_j := public.admin_wallet_unfreeze_tx(v_m, '行為測試');
      ok := ok and (v_j ->> 'ok')::boolean;
      blocked := false;
      begin
        insert into wallet_txns (org_id, member_id, type, amount, status, counter_account, note) values (v_org, v_m, 'spend', -1, 'completed', 'liability', '行為測試');
      exception when others then
        blocked := true;
      end;
      ok := ok and not blocked;
      v_j := public.admin_wallet_unfreeze_tx(v_m, '再一次');
      ok := ok and (v_j ->> 'reason') = 'not_frozen';
      v_w := v_w || case when ok then '✅' else '🔴' end || ' ⓘ 凍結：沒寫原因擋下；凍結後消費扣點被擋、補點照常；解凍後又可以用點數' || E'\n';

      -- ⓙ 流水上：調整單的那幾筆算「調整」、有調整單號
      v_j := public.admin_wallet_tx(v_m);
      ok := exists (select 1 from jsonb_array_elements(v_j -> 'txns') t where t ->> 'kind' = 'adjust' and t ->> 'ref_no' like 'WA-%' and t ->> 'title' = '補點' and t ->> 'note' like '客訴補償：%')
            and exists (select 1 from jsonb_array_elements(v_j -> 'txns') t where t ->> 'kind' = 'adjust' and t ->> 'title' = '扣點');
      v_w := v_w || case when ok then '✅' else '🔴' end || ' ⓙ 流水上補點、扣點都算「調整」，帶調整單號與原因' || E'\n';

      -- ⓚ 對帳：把餘額弄歪 7 點 ⇒ 抓得到；重算之後對得上並記下是誰按的
      perform public.fix_wallet_balance_tx(v_org, v_m);   -- 上一格直接寫了一筆消費流水沒改餘額，先對齊再弄歪
      update wallets set balance = balance + 7 where member_id = v_m;
      v_j := public.admin_wallet_recon_tx(date '2020-01-01', (now() at time zone 'Asia/Taipei')::date, true);
      ok := (v_j ->> 'ok')::boolean
            and exists (select 1 from jsonb_array_elements(v_j -> 'now' -> 'mismatches') r where (r ->> 'member_id')::uuid = v_m and (r ->> 'diff')::bigint = 7)
            and (v_j -> 'days' -> 0 ->> 'closing')::bigint = (v_j -> 'now' ->> 'txn_sum')::bigint
            and (v_j -> 'days' -> 0 ->> 'adjust')::bigint <> 0;
      v_j := public.admin_wallet_fix_tx(v_m);
      ok := ok and (v_j ->> 'changed')::boolean;
      v_j := public.admin_wallet_recon_tx(date '2020-01-01', (now() at time zone 'Asia/Taipei')::date, true);
      ok := ok and not exists (select 1 from jsonb_array_elements(v_j -> 'now' -> 'mismatches') r where (r ->> 'member_id')::uuid = v_m)
            and exists (select 1 from app_events where event = 'admin_wallet_fix' and props ->> 'member' = v_m::text and props ->> 'staff' is not null);
      v_w := v_w || case when ok then '✅' else '🔴' end || ' ⓚ 對帳：餘額歪 7 點抓得到；最新一天的結餘＝流水加總；重算後對得上並記下是誰' || E'\n';

      raise exception 'migi_rollback';
    exception when others then
      if sqlerrm <> 'migi_rollback' then v_w := v_w || '🔴 測到一半出錯：' || sqlerrm || E'\n'; end if;
    end;
    v_msg := v_msg || v_w;
    perform set_config('request.jwt.claims', '', true);
  end if;
  perform set_config('migi.wallet_admin2', v_msg, true);
end $$;

-- 驗證（單一 SELECT）
select '① 九支新的後台函式都在，登入的人叫得動、沒登入的叫不動' as 檢查,
       case when count(*) = 9 and bool_and(has_function_privilege('authenticated', p.oid, 'execute') and not has_function_privilege('anon', p.oid, 'execute')
                                           and p.prosecdef and pg_get_functiondef(p.oid) like '%public.can(%') then '✅' else '🔴 ' || count(*) end as 結果
  from pg_proc p where p.pronamespace = 'public'::regnamespace
   and p.proname in ('admin_wallet_adjust_tx', 'admin_wallet_adjust_decide_tx', 'admin_wallet_adjust_cancel_tx', 'admin_wallet_adjusts_tx', 'admin_wallet_set_limits_tx',
                     'admin_wallet_freeze_tx', 'admin_wallet_unfreeze_tx', 'admin_wallet_recon_tx', 'admin_wallet_fix_tx')
union all
select '② 每一支只有一個版本；內部用的三支前端叫不動',
       case when count(*) = count(distinct p.proname)
             and not bool_or(p.proname like '\_%' escape '\' and (has_function_privilege('authenticated', p.oid, 'execute') or has_function_privilege('anon', p.oid, 'execute')))
            then '✅' else '🔴' end
  from pg_proc p where p.pronamespace = 'public'::regnamespace
   and (p.proname like 'admin\_wallet%' escape '\' or p.proname in ('_wallet_txn_kind', '_wallet_adjust_post', '_wallet_txn_block_frozen'))
union all
select '③ 兩張新的表開了 RLS、沒有 policy（前端直接讀不到）',
       case when count(*) = 2 and bool_and(c.relrowsecurity) and not exists (select 1 from pg_policies where schemaname = 'public' and tablename in ('wallet_adjustments', 'wallet_freezes'))
            then '✅' else '🔴' end
  from pg_class c where c.relnamespace = 'public'::regnamespace and c.relname in ('wallet_adjustments', 'wallet_freezes')
union all
select '④ 兩個門檻：補扣點 ' || coalesce(wallet_adjust_limit::text, '不設') || '、客人確認 ' || coalesce(wallet_confirm_limit::text, '不設'),
       case when wallet_adjust_limit = 1000 and wallet_confirm_limit = 600 then '✅' else '🔴' end
  from orgs
union all
select '⑤ 流水上有擋凍結的觸發器',
       case when exists (select 1 from pg_trigger where tgrelid = 'public.wallet_txns'::regclass and tgname = 'trg_wallet_txn_block_frozen' and not tgisinternal) then '✅' else '🔴' end
union all
select '⑥ 測試沒有留下東西：調整單 ' || (select count(*) from wallet_adjustments) || ' 張、凍結 ' || (select count(*) from wallet_freezes)
       || ' 筆、流水 ' || (select count(*) from wallet_txns) || ' 筆',
       case when not exists (select 1 from wallet_adjustments) and not exists (select 1 from wallet_freezes)
             and not exists (select 1 from wallet_txns where note like '%行為測試%') then '✅' else '🔴' end
union all
select '⑦ 行為測試' || E'\n' || coalesce(nullif(current_setting('migi.wallet_admin2', true), ''), '🔴 沒有測試訊息'), '看左邊每一格';
