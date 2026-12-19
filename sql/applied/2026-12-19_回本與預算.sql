-- ============================================================
-- 回本與預算（2026-12-19，管理後台 ERP 財務 › 回本與預算，pages/Payback.jsx）
--
-- 一、兼職薪資改成固定費用（使用者 12-19：「兼職改固定」）
--     店是 24 小時營業，沒客人班也照排；當成變動費用的話，打平營收會被算成 15.5 萬（實際上那樣會賠約 6 萬）。
--     改了之後打平營收約 23.1 萬。只改分類的設定，費用本身不動。
--
-- 二、admin_fin_payback_tx(p_store)：只讀
--     回 capex（這間店開店投資合計、押金、各大類）與 months（每個月的營收、固定費用、變動費用、折舊與攤提、狀態）
--     · 營收與折舊直接用每月損益那一支 _fin_pnl_core（同一套算法，兩頁的營收一定一樣）
--     · 固定／變動照費用細項的 cost_behavior 加總（管理分類可以改）
--     · 狀態：done ＝ 營收補好了；pre ＝ 第一個有營收的月份之前（開幕前，費用照算）；miss ＝ 開幕後還沒補營收（不算）
--     · 回本、打平的計算在前端（只是加總與除法），哪個月算不算、哪一筆固定或變動都由這裡決定
--     權限同每月損益：can('finance.read')。實際算的在 _fin_payback_core（前端叫不到），驗證段直接叫它。
-- ============================================================

update public.fin_categories set cost_behavior = 'fixed', updated_at = now()
 where code = 'pay_hourly' and cost_behavior is distinct from 'fixed';

create or replace function public._fin_payback_core(p_org uuid, p_store uuid)
returns jsonb
language sql
stable security definer
set search_path to 'public'
as $$
  with core as (
    select (x->>'month')::date as m,
           case when x->'rev_total' = 'null'::jsonb then null else (x->>'rev_total')::bigint end as rev,
           coalesce((x->>'dep')::bigint, 0) as dep
      from jsonb_array_elements(public._fin_pnl_core(p_org, p_store)) x
  ),
  first_rev as (select min(m) as m from core where rev is not null),
  ex as (
    select date_trunc('month', e.entry_date)::date as m,
           sum(e.amount) filter (where c.cost_behavior = 'fixed') as fx,
           sum(e.amount) filter (where c.cost_behavior is distinct from 'fixed') as vr
      from fin_entries e join fin_categories c on c.code = e.category_code
     where e.store_id = p_store and e.deleted_at is null and e.kind = 'expense'
     group by 1
  ),
  cx as (
    select e.amount, g.code as g, g.label as gl, g.sort as gs
      from fin_entries e
      join fin_categories c on c.code = e.category_code
      left join fin_categories g on g.code = c.parent_code
     where e.store_id = p_store and e.deleted_at is null and e.kind = 'capex'
  )
  select jsonb_build_object(
    'capex', jsonb_build_object(
      'total', coalesce((select sum(amount) from cx), 0),
      'deposit', coalesce((select sum(amount) from cx where g = 'cg_deposit'), 0),
      'first', (select min(e.entry_date) from fin_entries e where e.store_id = p_store and e.deleted_at is null and e.kind = 'capex'),
      'groups', coalesce((select jsonb_agg(jsonb_build_object('label', gl, 'n', n, 'amount', a) order by gs)
                            from (select gl, gs, count(*) n, sum(amount) a from cx group by gl, gs) t), '[]'::jsonb)),
    'months', coalesce((select jsonb_agg(jsonb_build_object(
        'month', core.m,
        'state', case when core.rev is not null then 'done'
                      when fr.m is null or core.m < fr.m then 'pre'
                      else 'miss' end,
        'rev', core.rev,
        'fixed', coalesce(ex.fx, 0),
        'variable', coalesce(ex.vr, 0),
        'dep', core.dep) order by core.m)
      from core cross join first_rev fr left join ex on ex.m = core.m), '[]'::jsonb))
$$;

revoke execute on function public._fin_payback_core(uuid, uuid) from public;
revoke execute on function public._fin_payback_core(uuid, uuid) from anon, authenticated;

create or replace function public.admin_fin_payback_tx(p_store uuid)
returns jsonb
language plpgsql
stable security definer
set search_path to 'public'
as $$
declare
  v_org uuid := public.current_org_id();
begin
  if not public.can('finance.read') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以看回本與預算');
  end if;
  if p_store is null or not exists (select 1 from stores where id = p_store and org_id = v_org and deleted_at is null) then
    return jsonb_build_object('ok', false, 'reason', 'bad_store', 'message', '找不到這間門市');
  end if;
  return jsonb_build_object('ok', true) || public._fin_payback_core(v_org, p_store);
end $$;

revoke execute on function public.admin_fin_payback_tx(uuid) from public;
revoke execute on function public.admin_fin_payback_tx(uuid) from anon;
grant execute on function public.admin_fin_payback_tx(uuid) to authenticated;

-- ── 驗證（單一 SELECT，用自由店）──
-- ③ 每個月：固定＋變動 ＝ 每月損益的費用 − 折舊（兩支算法對得上）
-- ⑤ 開店投資合計 ＝ 這間店 kind = capex 的加總（當場算，不寫死）
with s as (select id, org_id from stores where code = 'S01' and deleted_at is null limit 1),
r as (select public._fin_payback_core(s.org_id, s.id) j from s),
p as (select x from s, jsonb_array_elements(public._fin_pnl_core(s.org_id, s.id)) x),
b as (select x from r, jsonb_array_elements(r.j->'months') x)
select
  (select cost_behavior = 'fixed' from fin_categories where code = 'pay_hourly') as "① 兼職薪資是固定",
  (exists (select 1 from pg_proc pr, aclexplode(pr.proacl) a where pr.oid = 'public.admin_fin_payback_tx(uuid)'::regprocedure
            and a.grantee = 'authenticated'::regrole::oid and a.privilege_type = 'EXECUTE')
   and not exists (select 1 from pg_proc pr, aclexplode(pr.proacl) a where pr.oid = 'public.admin_fin_payback_tx(uuid)'::regprocedure
            and a.grantee in (0, 'anon'::regrole::oid))
   and not exists (select 1 from pg_proc pr, aclexplode(pr.proacl) a where pr.oid = 'public._fin_payback_core(uuid,uuid)'::regprocedure
            and a.grantee in (0, 'anon'::regrole::oid, 'authenticated'::regrole::oid))) as "② 只有登入的人叫得到外層，內層前端叫不到",
  (select count(*) = 0 from p join b on b.x->>'month' = p.x->>'month'
    where (b.x->>'fixed')::bigint + (b.x->>'variable')::bigint <> (p.x->>'exp_total')::bigint - (p.x->>'dep')::bigint) as "③ 固定＋變動＝每月損益費用−折舊",
  (select (select count(*) from b) = (select count(*) from p)) as "④ 月份數跟每月損益一樣",
  (select (r.j->'capex'->>'total')::bigint = (select coalesce(sum(e.amount), 0) from fin_entries e, s
             where e.store_id = s.id and e.deleted_at is null and e.kind = 'capex') from r) as "⑤ 開店投資合計對得上",
  (select string_agg(k || ' ' || n, '，' order by k) from (select x->>'state' as k, count(*) n from b group by 1) t) as "⑥ 各狀態幾個月（參考）";
