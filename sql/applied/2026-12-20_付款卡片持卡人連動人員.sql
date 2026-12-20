-- 2026-12-20 付款卡片的持卡人改成選人員（使用者：「持卡人讓他連動人員」）
--
-- 原本 pay_cards.holder 是自己打的字（現在唯一一張寫「執行長 黃偉晉」）。
-- 改成 holder_staff_id → staff，選單跟訂閱的「管理者」同一份人員清單；人員改名，卡片上跟著變。
-- 舊的文字欄刪掉（一件事只留一個答案）：讀它的只有 admin_pay_card_save_tx、admin_subs_tx，這份兩支都改。
-- 簽名都沒變 ⇒ create or replace，不用補 grant。

alter table public.pay_cards add column if not exists holder_staff_id uuid references public.staff(id);
comment on column public.pay_cards.holder_staff_id is '持卡人（2026-12-20 起從人員選；原本是自己打字的 holder，已刪）';

-- 舊文字對到人員：文字裡有某位人員的名字就是他（只認得出一位時才對上）
update public.pay_cards c set holder_staff_id = t.id
  from public.staff t
 where c.holder_staff_id is null and c.holder is not null
   and t.org_id = c.org_id and t.deleted_at is null and position(t.name in c.holder) > 0
   and (select count(*) from public.staff u where u.org_id = c.org_id and u.deleted_at is null and position(u.name in c.holder) > 0) = 1;

-- 存卡片：持卡人收 holder_id（要是同一個機構的人員）
create or replace function public.admin_pay_card_save_tx(p_id uuid, p_data jsonb)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare
  v_org uuid := public.current_org_id();
  v_staff uuid := (select staff_id from public.current_staff());
  v_name text := btrim(coalesce(p_data->>'name', ''));
  v_last text := nullif(btrim(p_data->>'last4'), '');
  v_exp text := nullif(p_data->>'exp', '');
  v_holder uuid := nullif(p_data->>'holder_id', '')::uuid;
  v_id uuid;
begin
  if not coalesce(public.can('finance.write'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長可以改付款卡片');
  end if;
  if v_name = '' then return jsonb_build_object('ok', false, 'reason', 'no_name', 'message', '卡片名稱要填'); end if;
  if v_name ~ '[0-9]{8,}' then return jsonb_build_object('ok', false, 'reason', 'full_no', 'message', '不要填完整卡號，只填末四碼'); end if;
  if v_last !~ '^[0-9]{4}$' then return jsonb_build_object('ok', false, 'reason', 'bad_last4', 'message', '末四碼是 4 個數字'); end if;
  if v_exp !~ '^20[0-9]{2}-(0[1-9]|1[0-2])$' then return jsonb_build_object('ok', false, 'reason', 'bad_exp', 'message', '到期年月不對'); end if;
  if v_holder is not null and not exists (select 1 from staff where id = v_holder and org_id = v_org and deleted_at is null) then
    return jsonb_build_object('ok', false, 'reason', 'bad_holder', 'message', '找不到這位人員，請重新整理'); end if;
  if exists (select 1 from pay_cards where org_id = v_org and id is distinct from p_id and name = v_name and last4 is not distinct from v_last) then
    return jsonb_build_object('ok', false, 'reason', 'dup', 'message', '已經有這張卡片'); end if;
  if p_id is null then
    insert into pay_cards (org_id, name, last4, exp, holder_staff_id, created_by_staff_id, updated_by_staff_id)
    values (v_org, left(v_name, 30), v_last, v_exp, v_holder, v_staff, v_staff) returning id into v_id;
  else
    update pay_cards set name = left(v_name, 30), last4 = v_last, exp = v_exp, holder_staff_id = v_holder,
           is_active = coalesce((p_data->>'active')::boolean, is_active), updated_by_staff_id = v_staff, updated_at = now()
     where id = p_id and org_id = v_org returning id into v_id;
    if v_id is null then return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這張卡片'); end if;
  end if;
  return jsonb_build_object('ok', true, 'id', v_id);
end $function$;

-- 訂閱頁：卡片回 holder_id（取代 holder），其餘照線上版（含 12-20 扣款的 card_id）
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
    'cards', (select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'last4', c.last4, 'exp', c.exp, 'holder_id', c.holder_staff_id, 'active', c.is_active) order by c.created_at), '[]'::jsonb)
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

-- 舊欄位：對不到人員的就不刪（留著給人看）；全部對上才刪
do $$ begin
  if not exists (select 1 from public.pay_cards where holder is not null and holder_staff_id is null) then
    alter table public.pay_cards drop column holder;
  end if;
end $$;

-- 驗證（單一 SELECT；期望全是 true）
select
  exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'pay_cards' and column_name = 'holder_staff_id') as "① 卡片有持卡人欄",
  not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'pay_cards' and column_name = 'holder') as "② 舊的文字欄刪掉了",
  (select count(*) from public.pay_cards where holder_staff_id is not null) = 1 as "③ 國泰 CUBE 卡對到人員",
  pg_get_functiondef('public.admin_pay_card_save_tx(uuid,jsonb)'::regprocedure) like '%holder_staff_id = v_holder%' as "④ 存卡片收持卡人",
  pg_get_functiondef('public.admin_subs_tx()'::regprocedure) like '%''holder_id'', c.holder_staff_id%'
    and pg_get_functiondef('public.admin_subs_tx()'::regprocedure) like '%''card_id'', h.card_id%' as "⑤ 訂閱頁回持卡人，扣款的卡片還在";
