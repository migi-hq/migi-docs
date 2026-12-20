-- 2026-12-20 訂閱扣款各記一張卡（使用者：「我有換過卡」「預覽」→「推」）
--
-- 起因：卡片只記在訂閱上一個地方 ⇒ 換卡之後改訂閱的卡，以前的扣款也像是新卡付的，
--       拿信用卡帳單對帳會對不上（Claude 8 月刷 9097、9 月起刷 3779）。
-- 做法（同 QuickBooks、Expensify：每一筆支出記自己的付款帳戶）：
--   ① sub_charges 加 card_id；已經有的扣款先照訂閱目前的卡帶入（51 筆裡 41 筆有卡，其餘維持空的）
--   ② 排程自動記扣款（_sub_post）時帶入訂閱「目前用的卡」⇒ 換卡只影響之後的扣款
--   ③ admin_sub_charge_amount_tx 多兩個參數：p_card_id ＋ p_set_card
--      p_set_card = false（舊版前端沒送）⇒ 卡片不動；true ⇒ 改成 p_card_id（null ＝ 清掉）
--      卡片要是同一個機構的（別的機構的卡回 bad_card）
--   ④ admin_subs_tx 的扣款多回 card_id
-- 改簽名 ⇒ 先 DROP，結尾補 grant（硬規則 2）

alter table public.sub_charges add column if not exists card_id uuid references public.pay_cards(id);
comment on column public.sub_charges.card_id is '這一筆用哪張卡付的（2026-12-20）。排程記扣款時帶入訂閱當時的 card_id，之後可以單筆改；換卡只影響之後的扣款';

update public.sub_charges c set card_id = s.card_id
  from public.subscriptions s
 where s.id = c.sub_id and c.card_id is null and s.card_id is not null;

-- ② 排程記扣款時帶入卡片
create or replace function public._sub_post(p_today date default null::date)
 returns integer
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare
  v_today date := coalesce(p_today, (now() at time zone 'Asia/Taipei')::date);
  s subscriptions%rowtype; v_next date; v_entry uuid; v_charge uuid; v_n int := 0;
begin
  for s in select * from subscriptions where is_active and next_on <= v_today order by next_on for update loop
    while s.next_on <= v_today loop
      insert into sub_charges (org_id, sub_id, charge_on, amount, estimated, card_id)
      values (s.org_id, s.id, s.next_on, s.twd, s.currency <> 'TWD', s.card_id)
      on conflict (sub_id, charge_on) do nothing returning id into v_charge;
      if v_charge is not null then
        if coalesce(s.store_id, public._hq_store(s.org_id)) is not null then
          insert into fin_entries (org_id, store_id, entry_date, kind, category_code, amount, note, source)
          values (s.org_id, coalesce(s.store_id, public._hq_store(s.org_id)), s.next_on, 'expense', s.category_code, s.twd, s.name, 'sub') returning id into v_entry;
          update sub_charges set entry_id = v_entry where id = v_charge;
        end if;
        v_n := v_n + 1;
      end if;
      v_next := public._sub_next(s.next_on, s.cycle, s.anchor_day);
      -- 最晚取消日跟著往後推，離扣款日的天數不變
      if s.cancel_by is not null then s.cancel_by := v_next - (s.next_on - s.cancel_by); end if;
      s.next_on := v_next;
    end loop;
    update subscriptions set next_on = s.next_on, cancel_by = s.cancel_by where id = s.id;
  end loop;
  return v_n;
end $function$;

-- ③ 改金額時順便改卡
drop function if exists public.admin_sub_charge_amount_tx(uuid, bigint);
create or replace function public.admin_sub_charge_amount_tx(p_id uuid, p_amount bigint, p_card_id uuid default null, p_set_card boolean default false)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare v_org uuid := public.current_org_id(); v_staff uuid := (select staff_id from public.current_staff()); v_entry uuid; v_sub uuid; v_on date;
begin
  if not coalesce(public.can('finance.write'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長可以改扣款金額');
  end if;
  if p_amount is null or p_amount <= 0 then return jsonb_build_object('ok', false, 'reason', 'bad_amount', 'message', '金額要大於 0'); end if;
  if p_set_card and p_card_id is not null and not exists (select 1 from pay_cards where id = p_card_id and org_id = v_org) then
    return jsonb_build_object('ok', false, 'reason', 'bad_card', 'message', '找不到這張卡片，請重新整理');
  end if;
  update sub_charges set amount = p_amount, estimated = false,
         card_id = case when p_set_card then p_card_id else card_id end,
         updated_by_staff_id = v_staff, updated_at = now()
   where id = p_id and org_id = v_org and deleted_at is null returning entry_id, sub_id, charge_on into v_entry, v_sub, v_on;
  if not found then return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這一筆扣款，請重新整理'); end if;
  update fin_entries set amount = p_amount, updated_by_staff_id = v_staff, updated_at = now() where id = v_entry and deleted_at is null;
  -- 外幣訂閱：這是最近的一筆 ⇒ 估計台幣改成這次實際扣的（12-19）
  update subscriptions s set twd = p_amount, updated_by_staff_id = v_staff, updated_at = now()
   where s.id = v_sub and s.currency <> 'TWD'
     and not exists (select 1 from sub_charges c where c.sub_id = v_sub and c.deleted_at is null and c.charge_on > v_on);
  return jsonb_build_object('ok', true);
end $function$;

revoke execute on function public.admin_sub_charge_amount_tx(uuid, bigint, uuid, boolean) from public, anon;
grant execute on function public.admin_sub_charge_amount_tx(uuid, bigint, uuid, boolean) to authenticated, service_role;

-- ④ 扣款多回 card_id
create or replace function public.admin_subs_tx()
 returns jsonb
 language plpgsql
 stable security definer
 set search_path to 'public'
as $function$
declare
  v_org uuid := public.current_org_id();
  v_today date := (now() at time zone 'Asia/Taipei')::date;
begin
  if not coalesce(public.can('finance.write'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長可以看訂閱與月費');
  end if;
  return jsonb_build_object('ok', true, 'org', v_org, 'today', v_today,
    'cards', (select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'last4', c.last4, 'exp', c.exp, 'holder', c.holder, 'active', c.is_active) order by c.created_at), '[]'::jsonb)
                from pay_cards c where c.org_id = v_org),
    'stores', (select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name) order by s.code), '[]'::jsonb)
                 from stores s where s.org_id = v_org and s.deleted_at is null and not coalesce(s.is_virtual, false)),
    'staff', (select coalesce(jsonb_agg(jsonb_build_object('id', t.id, 'name', t.name) order by t.name), '[]'::jsonb)
                from staff t where t.org_id = v_org and t.deleted_at is null and t.member_id is not null),
    'categories', (select coalesce(jsonb_agg(jsonb_build_object('code', k.code, 'label', k.label) order by k.sort), '[]'::jsonb)
                     from fin_categories k where k.kind = 'expense' and not k.is_group and k.code not like 'cogs%'
                      and (k.is_active or exists (select 1 from subscriptions x where x.org_id = v_org and x.category_code = k.code))),
    'subs', (select coalesce(jsonb_agg(jsonb_build_object(
               'id', b.id, 'name', b.name, 'purpose', b.purpose, 'owner_id', b.owner_staff_id, 'store_id', b.store_id, 'cycle', b.cycle, 'currency', b.currency,
               'amount', b.amount, 'twd', b.twd, 'next_on', b.next_on, 'cancel_by', b.cancel_by, 'day', b.anchor_day, 'cancel_days', b.next_on - b.cancel_by, 'card_id', b.card_id, 'account', b.account, 'url', b.url,
               'category_code', b.category_code, 'note', b.note, 'active', b.is_active, 'ended_on', b.ended_on,
               'notice', case when b.is_active then public._sub_notice(b.cycle, b.next_on, b.cancel_by, v_today) end,
               'charges', (select coalesce(jsonb_agg(jsonb_build_object('id', h.id, 'date', h.charge_on, 'amount', h.amt, 'estimated', h.estimated, 'card_id', h.card_id, 'file', case when h.file_path is not null then jsonb_build_object('path', h.file_path, 'name', h.file_name) end) order by h.charge_on desc), '[]'::jsonb)
                             from (select c.id, c.charge_on, coalesce(e.amount, c.amount) as amt, c.estimated, c.card_id, c.file_path, c.file_name
                                     from sub_charges c left join fin_entries e on e.id = c.entry_id
                                    where c.sub_id = b.id and c.deleted_at is null and (c.entry_id is null or e.deleted_at is null)
                                    order by c.charge_on desc limit 12) h)
             ) order by b.next_on), '[]'::jsonb)
               from subscriptions b where b.org_id = v_org));
end $function$;

-- 驗證（單一 SELECT；期望全是 true）
select
  exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'sub_charges' and column_name = 'card_id') as "① 扣款有卡片欄",
  (select count(*) from sub_charges c join subscriptions s on s.id = c.sub_id where c.deleted_at is null and c.card_id is distinct from s.card_id) = 0 as "② 現有扣款都照訂閱目前的卡帶入",
  pg_get_functiondef('public._sub_post(date)'::regprocedure) ~ 's\.card_id\)' as "③ 排程記扣款時帶卡片",
  (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname = 'admin_sub_charge_amount_tx') = 1 as "④ 改金額函式只有一個版本",
  has_function_privilege('authenticated', 'public.admin_sub_charge_amount_tx(uuid,bigint,uuid,boolean)', 'execute')
    and not has_function_privilege('anon', 'public.admin_sub_charge_amount_tx(uuid,bigint,uuid,boolean)', 'execute') as "⑤ 登入的人叫得動、anon 叫不動",
  pg_get_functiondef('public.admin_subs_tx()'::regprocedure) like '%''card_id'', h.card_id%' as "⑥ 訂閱頁的扣款回 card_id";
