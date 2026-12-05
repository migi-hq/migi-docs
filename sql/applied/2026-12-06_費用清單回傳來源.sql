/* ============================================================
   費用清單回傳每一筆的來源（2026-12-06 使用者：「加」來源篩選）
   在 Supabase Dashboard 的 SQL Editor 整份貼上執行一次。

   費用清單是一本總帳：大部分從別的地方連動進來，手動補登只是其中一種。
   每一筆的來源是系統記的（fin_entries.source：manual 手動／carried 每月固定自動帶入／import 匯入），
   從資產清冊維修順便記的另外由 repair 看出來（它的 source 是 manual，連著一筆維修履歷）。
   畫面上「來源」篩選：手動登記／每月固定帶入／匯入／資產維修。日後進貨、薪資接進來時，各多一種來源。

   只動 admin_fin_range_tx：每筆多回 'source'。簽名沒變 ⇒ create or replace，不會丟授權。
   ============================================================ */

create or replace function public.admin_fin_range_tx(p_store uuid, p_from date, p_to date)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  v_org uuid := public.current_org_id();
begin
  if not public.can('finance.read') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以查看營收與費用');
  end if;
  if p_from is null or p_to is null or p_from > p_to then
    return jsonb_build_object('ok', false, 'reason', 'bad_range', 'message', '期間的起日要在訖日之前');
  end if;
  if not exists (select 1 from stores where id = p_store and org_id = v_org and deleted_at is null) then
    return jsonb_build_object('ok', false, 'reason', 'bad_store', 'message', '找不到這間門市');
  end if;

  return jsonb_build_object(
    'ok', true,
    'from', p_from,
    'to', p_to,
    'expenses', (
      select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'date', e.entry_date, 'code', e.category_code,
                                                   'amount', e.amount, 'note', e.note, 'fixed', e.is_fixed, 'source', e.source,
                                                   'repair', case when r.asset_id is not null then
                                                     jsonb_build_object('asset_id', r.asset_id, 'asset_code', r.code, 'asset_name', r.name) end)
                                order by e.entry_date, e.created_at), '[]'::jsonb)
        from fin_entries e
        left join lateral (
          select v.asset_id, a.code, a.name
            from fin_asset_events v join fin_assets a on a.id = v.asset_id and a.deleted_at is null
           where v.entry_id = e.id and v.kind = 'repair' and v.deleted_at is null
           limit 1) r on true
       where e.store_id = p_store and e.org_id = v_org and e.kind = 'expense' and e.deleted_at is null
         and e.entry_date between p_from and p_to)
  );
end $$;

-- ============================================================
-- 驗證（單一 SELECT，不 raise —— 硬規則 1.8）
-- 第 ③ 格是正對照：自由店全期間的費用裡，三種 source 各有幾筆（匯入的應該有一千多筆）
-- ============================================================
select string_agg(格, E'\n' order by 序) as "驗證" from (
  select 1 as 序, case when pg_get_functiondef('public.admin_fin_range_tx'::regproc) ~ '''source'', e\.source'
                       and pg_get_functiondef('public.admin_fin_range_tx'::regproc) ~ '''repair'','
                  then '✅ ① 期間清單多回 source，repair 還在' else '🔴 ① 沒改到或 repair 被弄掉了' end as 格
  union all
  select 2, case when (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname = 'admin_fin_range_tx') = 1
                  and has_function_privilege('authenticated', 'public.admin_fin_range_tx(uuid, date, date)', 'EXECUTE')
            then '✅ ② 一個版本，後台照樣叫得動' else '🔴 ② 版本數或授權不對' end
  union all
  select 3, '⚪ ③ 費用的來源分佈：' || (select string_agg(source || ' ' || n, '　' order by source)
                                        from (select source, count(*) n from fin_entries
                                               where kind = 'expense' and deleted_at is null group by source) s)
) x;
