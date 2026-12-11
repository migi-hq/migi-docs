-- ============================================================
-- 2026-12-11 店長盤點時看不到帳面數（盲盤）
--
-- 為什麼：店長自己叫貨、自己收貨、自己盤點（做不到職責分離），補的方式是「盤點差異」。
--   盤的人先看到帳面數，就可以照抄，差異永遠是 0 —— 那這個檢查就沒有用了。
--   世界級的做法（SAP、Oracle、Restaurant365 的盤點單）都是盤的時候不給帳面數，完成之後才看得到差異。
-- 怎麼做：admin_inv_count_tx 對「還沒完成的盤點單」只把帳面數給老闆與總部（can('finance.write')）；
--   店長拿到的是 null，前端沒拿到就不畫「帳面」「差異」兩欄。完成之後照舊每個人都看得到快照。
--   平均成本照舊回（期初要靠它判斷哪些品項要填單價；成本不是要防的東西）。
-- 簽名不變 ⇒ CREATE OR REPLACE，授權不動。線上版 12-11 才上線（sql/applied/2026-12-10_進銷存_盤點損耗與歷史進貨分析.sql），只改 'book' 那一行。
-- ============================================================

create or replace function public.admin_inv_count_tx(p_id uuid)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare
  v_org uuid := public.current_org_id();
  c     inv_counts%rowtype;
  v_see boolean;
begin
  select * into c from inv_counts where id = p_id and org_id = v_org;
  if not found then
    return jsonb_build_object('ok', false, 'reason', 'not_found', 'message', '找不到這張盤點單');
  end if;
  if not public._inv_can(c.store_id) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與這間店的店長可以查看盤點');
  end if;
  -- 還沒完成的盤點單：帳面數只給老闆與總部（店長盤的時候不先看，完成之後才看得到差異）
  v_see := public.can('finance.write');
  return jsonb_build_object('ok', true,
    'count', jsonb_build_object('id', c.id, 'store_id', c.store_id, 'scope', c.scope, 'is_opening', c.is_opening, 'status', c.status,
                                'note', c.note, 'counted_on', c.counted_on, 'posted_at', c.posted_at, 'created_at', c.created_at,
                                'by_name', (select name from staff where id = coalesce(c.posted_by_staff_id, c.created_by_staff_id))),
    'lines', (select coalesce(jsonb_agg(jsonb_build_object(
                'item_id', i.id, 'name', i.name, 'kind', i.kind, 'unit', i.unit, 'buy_unit', i.buy_unit, 'buy_ratio', i.buy_ratio,
                'location', i.location,
                'book', case when c.status = 'posted' then l.book_qty when v_see then public._inv_qty(c.store_id, i.id) end,
                'cost', case when c.status = 'posted' then l.cost_at
                             else coalesce((select avg_cost from inv_store_items s where s.store_id = c.store_id and s.item_id = i.id), 0) end,
                'counted', l.counted_qty, 'unit_cost', l.unit_cost) order by l.sort), '[]'::jsonb)
                from inv_count_lines l join inv_items i on i.id = l.item_id where l.count_id = c.id));
end $$;

-- ── 驗證（單一 SELECT；行為另外跑 sql/checks/2026-12-11_驗店長盤點看不到帳面數.sql）──────────
select
  (select case when count(*) = 1 then '✅' else '🔴 ' || count(*) end from pg_proc
    where pronamespace = 'public'::regnamespace and proname = 'admin_inv_count_tx') as "① 只有一個版本",
  (select case when pg_get_functiondef(oid) ~ 'when v_see then public\._inv_qty' then '✅' else '🔴' end from pg_proc
    where pronamespace = 'public'::regnamespace and proname = 'admin_inv_count_tx') as "② 帳面數只給看得到的人",
  (select case when has_function_privilege('authenticated', oid, 'execute') and not has_function_privilege('anon', oid, 'execute') then '✅' else '🔴' end
     from pg_proc where pronamespace = 'public'::regnamespace and proname = 'admin_inv_count_tx') as "③ 後台叫得到、沒登入的叫不到";
