-- ============================================================
-- 外幣訂閱：估計的台幣跟著最近一次實際扣款（2026-12-19 使用者：「有兩邊可以填金額，很不直覺」）
--
-- 以前：訂閱上面有「大約台幣」、下面扣款紀錄有「填實際金額」，兩邊都要填
-- 現在：台幣只在扣款紀錄填。填的是那個訂閱最近的一筆 ⇒ 訂閱的估計台幣（twd）自動改成這個數，
--       下次扣款日先記的就是它（例：11 月填 468 ⇒ 12/31 先記 468）
--   · 只對外幣訂閱（台幣訂閱的 twd 就是方案價格本身，不能被某一個月的實際金額改掉）
--   · 改的是比較早的月份就不動估計值（那不是現在的價格）
-- 前端（pages/Subs.jsx）同批：「大約台幣」只在還沒有任何實際扣款時才讓人填；之後改成一行字
-- ============================================================

create or replace function public.admin_sub_charge_amount_tx(p_id uuid, p_amount bigint)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $$
declare v_org uuid := public.current_org_id(); v_staff uuid := (select staff_id from public.current_staff()); v_entry uuid; v_sub uuid; v_on date;
begin
  if not coalesce(public.can('finance.write'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長可以改扣款金額');
  end if;
  if p_amount is null or p_amount <= 0 then return jsonb_build_object('ok', false, 'reason', 'bad_amount', 'message', '金額要大於 0'); end if;
  update sub_charges set amount = p_amount, estimated = false, updated_by_staff_id = v_staff, updated_at = now()
   where id = p_id and org_id = v_org and deleted_at is null returning entry_id, sub_id, charge_on into v_entry, v_sub, v_on;
  if not found then return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這一筆扣款，請重新整理'); end if;
  update fin_entries set amount = p_amount, updated_by_staff_id = v_staff, updated_at = now() where id = v_entry and deleted_at is null;
  -- 外幣訂閱：這是最近的一筆 ⇒ 估計台幣改成這次實際扣的（12-19）
  update subscriptions s set twd = p_amount, updated_by_staff_id = v_staff, updated_at = now()
   where s.id = v_sub and s.currency <> 'TWD'
     and not exists (select 1 from sub_charges c where c.sub_id = v_sub and c.deleted_at is null and c.charge_on > v_on);
  return jsonb_build_object('ok', true);
end $$;

-- 已經填過的先對齊一次：外幣訂閱最近一筆扣款是實際金額 ⇒ 估計值改成它（Google Workspace 11 月 468）
update subscriptions s set twd = c.amount, updated_at = now()
  from (select distinct on (sub_id) sub_id, amount, estimated from sub_charges where deleted_at is null order by sub_id, charge_on desc) c
 where c.sub_id = s.id and s.currency <> 'TWD' and not c.estimated and s.twd <> c.amount;

-- ── 驗證（單一 SELECT）──
select
  (select string_agg(name || ' ' || twd, '、') from subscriptions where currency <> 'TWD') as "④ 外幣訂閱現在的估計台幣（參考）",
  (select pg_get_functiondef('public.admin_sub_charge_amount_tx(uuid,bigint)'::regprocedure) like '%c.charge_on > v_on%') as "① 填最近一筆會改估計值",
  (select pg_get_functiondef('public.admin_sub_charge_amount_tx(uuid,bigint)'::regprocedure) like '%s.currency <> ''TWD''%') as "② 只改外幣訂閱",
  (exists (select 1 from pg_proc pr, aclexplode(pr.proacl) a where pr.oid = 'public.admin_sub_charge_amount_tx(uuid,bigint)'::regprocedure
            and a.grantee = 'authenticated'::regrole::oid and a.privilege_type = 'EXECUTE')) as "③ 前端照樣叫得到";
