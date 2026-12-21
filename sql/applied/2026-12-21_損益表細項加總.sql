/* ============================================================
   每月損益 › 損益表：全公司也能展開大類看細項（2026-12-21，使用者：「要」）
   ------------------------------------------------------------
   原本損益表展開細項，是讀每月費用登記用的 admin_fin_range_tx（一筆一筆、一定要指定門市）
   ⇒ 選「全公司」時沒有細項可以展開。
   新函式只做損益表要的事：每個細項、每個月加總多少（不回每一筆，資料量小很多）。
   · p_store 給門市 ＝ 那一間；給 null ＝ 全公司 —— 範圍跟 _fin_pnl_core 一模一樣
     （本機構沒刪除的門市，虛擬門市只算總部），細項加起來才會等於大類。
   · 只算費用（kind = 'expense'），跟 _fin_pnl_core 的 exp_g 同一個條件。
   · can('finance.read')；預設權限全關 ⇒ 只 grant 給 authenticated。
   ============================================================ */

create or replace function public.admin_fin_item_totals_tx(p_store uuid, p_from date, p_to date)
 returns jsonb
 language plpgsql
 stable security definer
 set search_path to 'public'
as $function$
declare
  v_org uuid := public.current_org_id();
begin
  if not public.can('finance.read') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以查看營收與費用');
  end if;
  if p_from is null or p_to is null or p_from > p_to then
    return jsonb_build_object('ok', false, 'reason', 'bad_range', 'message', '期間的起日要在訖日之前');
  end if;
  if p_store is not null and not exists (select 1 from stores where id = p_store and org_id = v_org and deleted_at is null) then
    return jsonb_build_object('ok', false, 'reason', 'bad_store', 'message', '找不到這間門市');
  end if;

  return jsonb_build_object(
    'ok', true,
    -- 一列 ＝ 一個細項在一個月的加總
    'rows', coalesce((
      select jsonb_agg(jsonb_build_object('month', m, 'code', code, 'amount', amt) order by m, code)
        from (select date_trunc('month', e.entry_date)::date m, e.category_code code, sum(e.amount) amt
                from fin_entries e
               where e.org_id = v_org and e.kind = 'expense' and e.deleted_at is null
                 and e.entry_date between p_from and p_to
                 and e.store_id in (select s.id from stores s
                                     where s.org_id = v_org and s.deleted_at is null
                                       and (not coalesce(s.is_virtual, false) or s.store_type = '總部')
                                       and (p_store is null or s.id = p_store))
               group by 1, 2) z), '[]'::jsonb));
end $function$;

grant execute on function public.admin_fin_item_totals_tx(uuid, date, date) to authenticated;

/* ── 驗證（單一 SELECT；不用 raise）──
   ① 建好了、只有一個版本 ② 授權：authenticated 有、anon 沒有
   ③ 用同一個條件直接算今年全公司：細項加總 ＝ 依大類加總（兩種加法要一樣） */
select
  case when (select count(*) from pg_proc where proname = 'admin_fin_item_totals_tx' and pronamespace = 'public'::regnamespace) = 1
       then '✅' else '🔴' end || ' ① 函式建好了' || E'\n' ||
  case when has_function_privilege('authenticated', 'public.admin_fin_item_totals_tx(uuid,date,date)', 'execute')
        and not has_function_privilege('anon', 'public.admin_fin_item_totals_tx(uuid,date,date)', 'execute')
       then '✅' else '🔴' end || ' ② 授權：authenticated 有、anon 沒有' || E'\n' ||
  (with st as (select s.id from stores s where s.deleted_at is null and (not coalesce(s.is_virtual, false) or s.store_type = '總部')),
        e as (select e.* from fin_entries e where e.store_id in (select id from st) and e.kind = 'expense' and e.deleted_at is null
               and e.entry_date >= date_trunc('year', now() at time zone 'Asia/Taipei')::date)
   select case when (select sum(amount) from e) = (select sum(e.amount) from e join fin_categories c on c.code = e.category_code where c.parent_code is not null)
               then '✅' else '⚠' end
          || ' ③ 今年全公司費用：細項加總 ' || coalesce((select sum(amount) from e), 0)::bigint
          || '，對得上大類的 ' || coalesce((select sum(e.amount) from e join fin_categories c on c.code = e.category_code where c.parent_code is not null), 0)::bigint) as "驗證";
