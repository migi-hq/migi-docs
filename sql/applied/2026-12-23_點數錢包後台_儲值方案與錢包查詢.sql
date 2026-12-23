-- 點數錢包後台第 1 批：儲值方案、錢包查詢（2026-12-23；📄 docs/07-營運商業/點數錢包後台規劃.md）
--   管理後台兩頁要用的八支函式。原本改儲值方案、查一位客人的錢包、作廢儲值單都只能寫 SQL。
--
--   admin_topup_plans_tx()                      儲值方案清單＋近 30 天各檔幾筆、本月儲值與送出的贈點
--   admin_topup_plan_save_tx(id, 金額, 贈點, 快捷, 上架)   新增或修改一檔（全公司共用的那一組）
--   admin_topup_plan_delete_tx(id)              刪掉一檔。以前的儲值單各自記了送幾點，不受影響
--   admin_wallets_tx()                          錢包清單：一位會員一列（本金、贈點、餘額、最後變動、對不對得上）
--   admin_wallet_tx(會員)                        一位會員的錢包：兩格餘額、累計、每一筆流水（含當時的結餘、單號、門市、誰經手）
--   admin_topups_tx(起, 訖)                      儲值紀錄：一段期間的儲值單（含作廢的）
--   admin_topup_void_tx(儲值單, 原因)            作廢儲值單：原因必填；點數已經用掉的擋下來。實際動作仍是原本的 topup_void_tx
--   _wallet_txn_kind(種類, 對方科目)             流水在畫面上算哪一種（儲值、贈點、消費、沖正、退款、調整），只有這一份
--
--   權限：讀 can('wallet.read')、寫 can('wallet.write')，目前都是總部與執行長。
--   🔴 兩格餘額、每一筆的贈點部分都讀流水上已經記好的（bonus_amount，贈點先扣），這裡不重算規則。
--   🔴 流水只增不改：這一批沒有任何一支會改或刪流水；作廢是另外開兩筆反向的（原本的 topup_void_tx）。
--   沒有改任何既有函式；儲值方案多兩個稽核欄位（誰、什麼時候改的）。

alter table public.topup_plans add column if not exists updated_at timestamptz;
alter table public.topup_plans add column if not exists updated_by_staff_id uuid references public.staff(id) on delete set null;
comment on column public.topup_plans.updated_by_staff_id is '最後一次在後台改這一檔的人（稽核用；2026-12-23 之前改的沒有記）';

create or replace function public._wallet_txn_kind(p_type text, p_counter text)
returns text language sql immutable set search_path to 'public' as $function$
  select case
    when p_type = 'topup' then 'topup'
    when p_type = 'adjust' and p_counter = 'promo_expense' then 'bonus'
    when p_type in ('spend', 'table_fee', 'fnb', 'merch', 'event_fee') then 'spend'
    when p_type = 'reversal' then 'reversal'
    when p_type = 'refund' then 'refund'
    else 'adjust' end;
$function$;

-- ── 儲值方案 ─────────────────────────────────────────────────────────────
create or replace function public.admin_topup_plans_tx()
returns jsonb language plpgsql stable security definer set search_path to 'public' as $function$
declare
  v_org   uuid := public.current_org_id();
  v_today date := (now() at time zone 'Asia/Taipei')::date;
begin
  if not public.can('wallet.read') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以查看儲值方案');
  end if;
  return jsonb_build_object(
    'ok', true,
    'plans', (
      -- 近 30 天每一張儲值單落在哪一檔：金額以下最大的那一檔（跟 calc_topup_bonus_tx 同一個找法）
      with hit as (
        select (select p.id from topup_plans p
                 where p.org_id = v_org and p.store_id is null and p.is_active and p.min_amount <= o.amount_twd
                 order by p.min_amount desc limit 1) plan_id, o.bonus_points
          from topup_orders o join members m on m.id = o.member_id
         where o.org_id = v_org and o.status = 'paid' and not m.is_test and o.created_at >= now() - interval '30 days')
      select coalesce(jsonb_agg(jsonb_build_object(
               'id', p.id, 'amount', p.min_amount, 'bonus', p.bonus_points, 'quick', p.is_quick, 'active', p.is_active,
               'n30', (select count(*) from hit h where h.plan_id = p.id),
               'bonus30', (select coalesce(sum(h.bonus_points), 0) from hit h where h.plan_id = p.id))
             order by p.min_amount), '[]'::jsonb)
        from topup_plans p where p.org_id = v_org and p.store_id is null),
    'month', (
      select jsonb_build_object('n', count(*), 'amount', coalesce(sum(o.amount_twd), 0), 'bonus', coalesce(sum(o.bonus_points), 0))
        from topup_orders o join members m on m.id = o.member_id
       where o.org_id = v_org and o.status = 'paid' and not m.is_test
         and (o.created_at at time zone 'Asia/Taipei')::date >= date_trunc('month', v_today)::date));
end $function$;

create or replace function public.admin_topup_plan_save_tx(p_id uuid, p_amount bigint, p_bonus bigint, p_quick boolean, p_active boolean)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare
  v_org   uuid := public.current_org_id();
  v_staff uuid := (select staff_id from public.current_staff());
  v_id    uuid;
begin
  if not public.can('wallet.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以修改儲值方案');
  end if;
  if p_amount is null or p_amount <= 0 then
    return jsonb_build_object('ok', false, 'reason', 'bad_amount', 'message', '儲值金額要大於 0');
  end if;
  if p_bonus is null or p_bonus < 0 then
    return jsonb_build_object('ok', false, 'reason', 'bad_bonus', 'message', '贈點要填 0 以上的數字');
  end if;
  if p_bonus > p_amount then
    return jsonb_build_object('ok', false, 'reason', 'bonus_too_big', 'message', '贈點不能比儲值金額多，請確認有沒有打錯');
  end if;
  if exists (select 1 from topup_plans where org_id = v_org and store_id is null and min_amount = p_amount and id is distinct from p_id) then
    return jsonb_build_object('ok', false, 'reason', 'dup', 'message', '已經有「儲值 $' || to_char(p_amount, 'FM999,999,999') || '」這一檔了');
  end if;

  if p_id is null then
    insert into topup_plans (org_id, store_id, min_amount, bonus_points, is_quick, is_active, sort_order, updated_at, updated_by_staff_id)
    values (v_org, null, p_amount, p_bonus, coalesce(p_quick, true), coalesce(p_active, true), 0, now(), v_staff)
    returning id into v_id;
  else
    update topup_plans
       set min_amount = p_amount, bonus_points = p_bonus, is_quick = coalesce(p_quick, is_quick), is_active = coalesce(p_active, is_active),
           updated_at = now(), updated_by_staff_id = v_staff
     where id = p_id and org_id = v_org and store_id is null
    returning id into v_id;
    if v_id is null then
      return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這一檔，可能已經被刪除');
    end if;
  end if;
  -- 快捷金額的順序照金額由小到大
  update topup_plans p set sort_order = x.rn
    from (select id, row_number() over (order by min_amount) rn from topup_plans where org_id = v_org and store_id is null) x
   where p.id = x.id and p.sort_order is distinct from x.rn;
  return jsonb_build_object('ok', true, 'id', v_id, 'created', p_id is null);
end $function$;

create or replace function public.admin_topup_plan_delete_tx(p_id uuid)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare
  v_org uuid := public.current_org_id();
  v_n   int;
begin
  if not public.can('wallet.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以修改儲值方案');
  end if;
  delete from topup_plans where id = p_id and org_id = v_org and store_id is null;
  get diagnostics v_n = row_count;
  if v_n = 0 then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這一檔，可能已經被刪除');
  end if;
  return jsonb_build_object('ok', true);
end $function$;

-- ── 錢包清單 ─────────────────────────────────────────────────────────────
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
           t.last_at, (w.balance <> coalesce(t.total, 0)) mismatch
      from wallets w join members m on m.id = w.member_id
      left join t on t.member_id = w.member_id
     where w.org_id = v_org and m.deleted_at is null)
  select coalesce(jsonb_agg(jsonb_build_object(
           'member_id', member_id, 'name', name, 'phone', phone, 'is_test', is_test,
           'balance', balance, 'bonus', bonus, 'principal', principal, 'mismatch', mismatch,
           'last_at', to_char(last_at at time zone 'Asia/Taipei', 'YYYY-MM-DD HH24:MI'))), '[]'::jsonb),
         jsonb_build_object(
           'principal', coalesce(sum(principal) filter (where not is_test), 0),
           'bonus', coalesce(sum(bonus) filter (where not is_test), 0),
           'mismatch', count(*) filter (where mismatch and not is_test))
    into v_rows, v_sum from r;

  return jsonb_build_object('ok', true, 'today', v_today, 'rows', v_rows,
    'sum', v_sum
      || (select jsonb_build_object('month_topup', coalesce(sum(o.amount_twd), 0), 'month_topup_n', count(*))
            from topup_orders o join members m on m.id = o.member_id
           where o.org_id = v_org and o.status = 'paid' and not m.is_test
             and (o.created_at at time zone 'Asia/Taipei')::date >= v_m0)
      || (select jsonb_build_object('month_spend', coalesce(-sum(x.amount), 0), 'month_spend_bonus', coalesce(-sum(x.bonus_amount), 0))
            from wallet_txns x join members m on m.id = x.member_id
           where x.org_id = v_org and x.status = 'completed' and not m.is_test
             and public._wallet_txn_kind(x.type::text, x.counter_account) = 'spend'
             and (x.created_at at time zone 'Asia/Taipei')::date >= v_m0));
end $function$;

-- ── 一位會員的錢包 ───────────────────────────────────────────────────────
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
    'total_topup', (select coalesce(sum(amount_twd), 0) from topup_orders where member_id = p_member and status = 'paid'),
    'topup_n', (select count(*) from topup_orders where member_id = p_member and status = 'paid'),
    'total_bonus', (select coalesce(sum(bonus_points), 0) from topup_orders where member_id = p_member and status = 'paid'),
    'total_spend', (select coalesce(-sum(amount), 0) from wallet_txns
                     where member_id = p_member and status = 'completed' and public._wallet_txn_kind(type::text, counter_account) = 'spend'),
    'total_spend_bonus', (select coalesce(-sum(bonus_amount), 0) from wallet_txns
                           where member_id = p_member and status = 'completed' and public._wallet_txn_kind(type::text, counter_account) = 'spend'),
    'txns', (
      -- 結餘：照時間一筆一筆加。同一次結帳的幾筆時間一樣 ⇒ 先儲值、再贈點、最後才扣點
      with x as (
        select t.*, public._wallet_txn_kind(t.type::text, t.counter_account) kind,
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
               'ref_no', coalesce(tp.topup_no, od.order_no),
               'store', (select s.name from stores s where s.id = x.store_id),
               'staff', (select s.name from staff s where s.id = x.staff_id),
               'note', case when x.kind in ('adjust', 'refund') then x.note
                            when x.kind = 'reversal' then nullif(regexp_replace(coalesce(x.note, ''), '（(本金|贈點)）$', ''), '儲值沖正') end,
               'reversed', exists (select 1 from wallet_txns r where r.reverses_txn_id = x.id and r.status = 'completed'))
             order by x.rn), '[]'::jsonb)
        from x
        left join topup_orders tp on x.ref_table = 'topup_orders' and tp.id = x.ref_id
        left join orders od on x.ref_table = 'orders' and od.id = x.ref_id
       where x.rn <= 3000));
end $function$;

-- ── 儲值紀錄 ─────────────────────────────────────────────────────────────
create or replace function public.admin_topups_tx(p_from date, p_to date)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $function$
declare
  v_org uuid := public.current_org_id();
begin
  if not public.can('wallet.read') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以查看儲值紀錄');
  end if;
  if p_from is null or p_to is null or p_from > p_to then
    return jsonb_build_object('ok', false, 'reason', 'bad_range', 'message', '期間的起日要在訖日之前');
  end if;
  return jsonb_build_object('ok', true, 'from', p_from, 'to', p_to, 'rows', (
    select coalesce(jsonb_agg(z.j order by z.created_at desc), '[]'::jsonb) from (
      select o.created_at, jsonb_build_object(
               'id', o.id, 'no', o.topup_no, 'at', to_char(o.created_at at time zone 'Asia/Taipei', 'YYYY-MM-DD HH24:MI'),
               'member_id', o.member_id, 'name', m.display_name, 'phone', m.phone, 'is_test', m.is_test,
               'store', (select s.name from stores s where s.id = o.store_id),
               'staff', (select s.name from staff s where s.id = o.staff_id),
               'method', o.pay_method, 'amount', o.amount_twd, 'points', o.points, 'bonus', o.bonus_points, 'status', o.status,
               'cash_received', o.cash_received, 'change_given', o.change_given,
               'order_no', (select d.order_no from orders d where o.txn_no is not null and d.txn_no = o.txn_no limit 1),
               'void_at', to_char(o.voided_at at time zone 'Asia/Taipei', 'YYYY-MM-DD HH24:MI'),
               'void_by', case when o.status = 'void' then coalesce((select s.name from staff s where s.id = o.voided_by_staff_id), '系統') end,
               'void_reason', (select nullif(regexp_replace(coalesce(r.note, ''), '（(本金|贈點)）$', ''), '儲值沖正')
                                 from wallet_txns r where r.ref_table = 'topup_orders' and r.ref_id = o.id
                                  and r.type = 'reversal' and r.counter_account = 'liability' limit 1)) j
        from topup_orders o join members m on m.id = o.member_id
       where o.org_id = v_org and o.status in ('paid', 'void', 'refunded')
         and (o.created_at at time zone 'Asia/Taipei')::date between p_from and p_to
       order by o.created_at desc limit 5000) z));
end $function$;

-- ── 作廢儲值單 ───────────────────────────────────────────────────────────
create or replace function public.admin_topup_void_tx(p_id uuid, p_reason text)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare
  v_org    uuid := public.current_org_id();
  v_reason text := nullif(left(btrim(coalesce(p_reason, '')), 200), '');
  v_o      topup_orders%rowtype;
  v_bal    bigint;
  v_r      jsonb;
begin
  if not public.can('wallet.write') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以作廢儲值單');
  end if;
  if v_reason is null then
    return jsonb_build_object('ok', false, 'reason', 'no_reason', 'message', '請寫為什麼要作廢');
  end if;
  select * into v_o from topup_orders where id = p_id and org_id = v_org;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這張儲值單');
  end if;
  if v_o.status = 'void' then
    return jsonb_build_object('ok', false, 'reason', 'already', 'message', '這張儲值單已經作廢過了');
  end if;
  if v_o.status <> 'paid' then
    return jsonb_build_object('ok', false, 'reason', 'bad_status', 'message', '這張儲值單現在不能作廢');
  end if;
  select balance into v_bal from wallets where member_id = v_o.member_id;
  if coalesce(v_bal, 0) < v_o.points + v_o.bonus_points then
    return jsonb_build_object('ok', false, 'reason', 'spent',
      'message', '這張單入帳的 ' || to_char(v_o.points + v_o.bonus_points, 'FM999,999,999') || ' 點已經用掉一部分（錢包只剩 '
                 || to_char(coalesce(v_bal, 0), 'FM999,999,999') || ' 點），不能直接作廢');
  end if;
  -- 實際動作是原本那一支：另外開兩筆反向的流水（本金、贈點）、扣回餘額、儲值單標成作廢；誰作廢的由它從登入身分取
  begin
    v_r := public.topup_void_tx(p_id, 'admin-void:' || p_id::text, null, v_reason);
  exception when others then
    return jsonb_build_object('ok', false, 'reason', 'failed', 'message', '作廢沒有成功：' || sqlerrm);
  end;
  return jsonb_build_object('ok', true, 'new_balance', (v_r ->> 'new_balance')::bigint);
end $function$;

-- 預設權限是全關（硬規則 2.7）：要給後台叫的明確開給登入的人；內部用的那一支不開
grant execute on function public.admin_topup_plans_tx() to authenticated;
grant execute on function public.admin_topup_plan_save_tx(uuid, bigint, bigint, boolean, boolean) to authenticated;
grant execute on function public.admin_topup_plan_delete_tx(uuid) to authenticated;
grant execute on function public.admin_wallets_tx() to authenticated;
grant execute on function public.admin_wallet_tx(uuid) to authenticated;
grant execute on function public.admin_topups_tx(date, date) to authenticated;
grant execute on function public.admin_topup_void_tx(uuid, text) to authenticated;

-- ── 行為測試：用執行長的身分實際叫一次；會寫入的那幾格做完就回滾，線上資料一筆都不留 ──
do $$
declare
  v_uid   uuid;
  v_org   uuid;
  v_msg   text := '';
  v_j     jsonb;
  v_n     bigint;
  v_m     uuid;
  v_t1    uuid;
  v_t2    uuid;
  v_b0    bigint;
  v_w     text := '';
  ok      boolean;
begin
  -- ⓐ 沒登入的人：每一支讀取都擋
  ok := (public.admin_wallets_tx() ->> 'reason') = 'forbidden' and (public.admin_topup_plans_tx() ->> 'reason') = 'forbidden'
        and (public.admin_topups_tx(current_date - 30, current_date) ->> 'reason') = 'forbidden';
  v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓐ 沒登入的人三支讀取都擋' || E'\n';

  select auth_uid, org_id into v_uid, v_org from staff where role = 'owner' and auth_uid is not null and deleted_at is null limit 1;
  if v_uid is null then
    v_msg := v_msg || '⚪ 找不到執行長的登入身分，後面幾格測不了';
  else
    perform set_config('request.jwt.claims', jsonb_build_object('sub', v_uid, 'role', 'authenticated')::text, true);

    -- ⓑ 儲值方案：讀得到，檔數跟主檔一樣
    v_j := public.admin_topup_plans_tx();
    select count(*) into v_n from topup_plans where org_id = v_org and store_id is null;
    ok := (v_j ->> 'ok')::boolean and jsonb_array_length(v_j -> 'plans') = v_n;
    v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓑ 儲值方案讀得到 ' || v_n || ' 檔' || E'\n';

    -- ⓒ 錢包清單：一位會員一列；每一位的本金＋贈點＝餘額
    v_j := public.admin_wallets_tx();
    select count(*) into v_n from wallets w join members m on m.id = w.member_id where w.org_id = v_org and m.deleted_at is null;
    ok := (v_j ->> 'ok')::boolean and jsonb_array_length(v_j -> 'rows') = v_n
          and not exists (select 1 from jsonb_array_elements(v_j -> 'rows') r
                           where (r ->> 'principal')::bigint + (r ->> 'bonus')::bigint <> (r ->> 'balance')::bigint);
    v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓒ 錢包清單 ' || v_n || ' 位，本金＋贈點都等於餘額' || E'\n';

    -- ⓓ 一位會員的流水：最新那一筆的結餘＝流水加總；筆數對得上
    select member_id into v_m from wallet_txns where org_id = v_org and status = 'completed' group by member_id order by count(*) desc limit 1;
    if v_m is null then
      v_msg := v_msg || '⚪ ⓓ 還沒有任何流水，這一格測不了' || E'\n';
    else
      v_j := public.admin_wallet_tx(v_m);
      select count(*), sum(amount) into v_n, v_b0 from wallet_txns where member_id = v_m and status = 'completed';
      ok := (v_j ->> 'ok')::boolean and jsonb_array_length(v_j -> 'txns') = least(v_n, 3000)
            and (v_j -> 'txns' -> 0 ->> 'balance_after')::bigint = v_b0
            and not exists (select 1 from jsonb_array_elements(v_j -> 'txns') t where coalesce(t ->> 'title', '') = '');
      v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓓ 一位會員 ' || v_n || ' 筆流水，最新一筆的結餘 '
               || coalesce(v_j -> 'txns' -> 0 ->> 'balance_after', '?') || ' ＝ 流水加總 ' || v_b0 || '，每一筆都有說明' || E'\n';
    end if;

    -- ⓔ 儲值紀錄：筆數跟儲值單一樣
    v_j := public.admin_topups_tx(date '2020-01-01', (now() at time zone 'Asia/Taipei')::date);
    select count(*) into v_n from topup_orders where org_id = v_org and status in ('paid', 'void', 'refunded');
    ok := (v_j ->> 'ok')::boolean and jsonb_array_length(v_j -> 'rows') = v_n;
    v_msg := v_msg || case when ok then '✅' else '🔴' end || ' ⓔ 儲值紀錄 ' || v_n || ' 張' || E'\n';

    -- ⓕⓖ 會寫入的：做完整段回滾
    begin
      -- ⓕ 新增一檔 → 贈點照新的算；同金額再加一次擋；贈點比金額多擋；刪掉之後算回原本的
      v_n := public.calc_topup_bonus_tx(v_org, null, 987654);
      v_j := public.admin_topup_plan_save_tx(null, 987654, 4321, false, true);
      ok := (v_j ->> 'ok')::boolean and public.calc_topup_bonus_tx(v_org, null, 987654) = 4321
            and (public.admin_topup_plan_save_tx(null, 987654, 1, false, true) ->> 'reason') = 'dup'
            and (public.admin_topup_plan_save_tx(null, 100, 101, false, true) ->> 'reason') = 'bonus_too_big'
            and (select updated_by_staff_id is not null from topup_plans where id = (v_j ->> 'id')::uuid)
            and (public.admin_topup_plan_delete_tx((v_j ->> 'id')::uuid) ->> 'ok')::boolean
            and public.calc_topup_bonus_tx(v_org, null, 987654) = v_n;
      v_w := v_w || case when ok then '✅' else '🔴' end || ' ⓕ 新增、重複擋下、贈點太多擋下、記下是誰改的、刪除後算回原本的' || E'\n';

      -- ⓖ 作廢：沒寫原因擋；作廢成功後餘額少掉入帳的點數；剩下的點數不夠就擋
      select o.id, o.member_id into v_t1, v_m from topup_orders o join wallets w on w.member_id = o.member_id
       where o.org_id = v_org and o.status = 'paid' and w.balance >= o.points + o.bonus_points order by o.points limit 1;
      if v_t1 is null then
        v_w := v_w || '⚪ ⓖ 找不到可以作廢的儲值單，這一格測不了' || E'\n';
      else
        select balance into v_b0 from wallets where member_id = v_m;
        select points + bonus_points into v_n from topup_orders where id = v_t1;
        ok := (public.admin_topup_void_tx(v_t1, '  ') ->> 'reason') = 'no_reason';
        v_j := public.admin_topup_void_tx(v_t1, '行為測試');
        ok := ok and (v_j ->> 'ok')::boolean and (select balance from wallets where member_id = v_m) = v_b0 - v_n
              and (select status = 'void' and voided_by_staff_id is not null from topup_orders where id = v_t1)
              and (public.admin_topup_void_tx(v_t1, '再一次') ->> 'reason') = 'already'
              and (public.admin_topups_tx(date '2020-01-01', (now() at time zone 'Asia/Taipei')::date) -> 'rows') @> jsonb_build_array(jsonb_build_object('id', v_t1, 'status', 'void', 'void_reason', '行為測試'));
        -- 把餘額扣到不夠，再作廢另一張
        select o.id into v_t2 from topup_orders o where o.org_id = v_org and o.status = 'paid' and o.member_id = v_m limit 1;
        if v_t2 is not null then
          update wallets set balance = 0 where member_id = v_m;
          ok := ok and (public.admin_topup_void_tx(v_t2, '行為測試') ->> 'reason') = 'spent'
                and (select status = 'paid' from topup_orders where id = v_t2);
        end if;
        v_w := v_w || case when ok then '✅' else '🔴' end || ' ⓖ 作廢：沒寫原因擋下、作廢後餘額少 ' || v_n || ' 點並記下是誰、重複作廢擋下'
               || case when v_t2 is not null then '、點數用掉了擋下' else '（⚪ 點數用掉那一種沒有樣本）' end || E'\n';
      end if;
      raise exception 'migi_rollback';
    exception when others then
      if sqlerrm <> 'migi_rollback' then v_w := v_w || '🔴 ⓕⓖ 測到一半出錯：' || sqlerrm || E'\n'; end if;
    end;
    v_msg := v_msg || v_w;
    perform set_config('request.jwt.claims', '', true);
  end if;
  perform set_config('migi.wallet_admin', v_msg, true);
end $$;

-- 驗證（單一 SELECT）
select '① 七支後台函式都在，登入的人叫得動、沒登入的叫不動' as 檢查,
       case when count(*) = 7 and bool_and(has_function_privilege('authenticated', p.oid, 'execute') and not has_function_privilege('anon', p.oid, 'execute')
                                           and p.prosecdef and pg_get_functiondef(p.oid) like '%public.can(%') then '✅' else '🔴 ' || count(*) end as 結果
  from pg_proc p where p.pronamespace = 'public'::regnamespace
   and p.proname in ('admin_topup_plans_tx', 'admin_topup_plan_save_tx', 'admin_topup_plan_delete_tx', 'admin_wallets_tx', 'admin_wallet_tx', 'admin_topups_tx', 'admin_topup_void_tx')
union all
select '② 每一支只有一個版本', case when count(*) = count(distinct p.proname) then '✅' else '🔴' end
  from pg_proc p where p.pronamespace = 'public'::regnamespace and (p.proname like 'admin\_topup%' escape '\' or p.proname in ('admin_wallets_tx', 'admin_wallet_tx', '_wallet_txn_kind'))
union all
select '③ 儲值方案多了兩個稽核欄位', case when count(*) = 2 then '✅' else '🔴' end
  from information_schema.columns where table_schema = 'public' and table_name = 'topup_plans' and column_name in ('updated_at', 'updated_by_staff_id')
union all
select '④ 測試沒有留下東西：沒有測試用的那一檔、儲值單與流水筆數照舊（' || (select count(*) from topup_orders) || ' 張、' || (select count(*) from wallet_txns) || ' 筆）',
       case when not exists (select 1 from topup_plans where min_amount = 987654) then '✅' else '🔴' end
union all
select '⑤ 行為測試' || E'\n' || coalesce(nullif(current_setting('migi.wallet_admin', true), ''), '🔴 沒有測試訊息'), '看左邊每一格';
