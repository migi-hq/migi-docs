-- 2026-12-20 訂閱頁的人員清單多回職稱（使用者：「管理者跟卡片 都要加上頭銜」）
-- 「管理者」「持卡人」下拉顯示成「執行長 黃偉晉」；職稱的中文只在前端 lib/staff.js 的 ROLE_LABEL 一份，這裡只回 role。
-- 只改 admin_subs_tx 的 staff 那一行（多 'role'），其餘照線上版。簽名沒變 ⇒ create or replace。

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
    'staff', (select coalesce(jsonb_agg(jsonb_build_object('id', t.id, 'name', t.name, 'role', t.role) order by t.name), '[]'::jsonb)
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
  pg_get_functiondef('public.admin_subs_tx()'::regprocedure) like '%''role'', t.role%' as "① 人員回職稱",
  pg_get_functiondef('public.admin_subs_tx()'::regprocedure) like '%''holder_id'', c.holder_staff_id%'
    and pg_get_functiondef('public.admin_subs_tx()'::regprocedure) like '%''card_id'', h.card_id%' as "② 持卡人與扣款的卡片還在";
