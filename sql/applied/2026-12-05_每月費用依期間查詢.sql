-- ============================================================================
-- 2026-12-05 每月費用登記：可以看一段期間的費用清單（使用者：「每月登記費用 新增可以選擇時間區間」→ 選「看一段期間的費用清單」）
--
-- 新增 admin_fin_range_tx(門市, 起日, 訖日)：只讀，回那段期間（含頭尾兩天）的費用。
-- 🔴 不能拿 admin_fin_month_tx 一個月一個月叫 —— 它一打開就會把每月固定的費用帶進那個月（會寫入），
--   看十二個月就等於替十二個月補帶固定費用。這一支只讀，權限也只要 finance.read。
-- 預設權限全關（硬規則 2.7）⇒ 下面明確 grant 給 authenticated。
-- ============================================================================

create or replace function public.admin_fin_range_tx(p_store uuid, p_from date, p_to date)
 returns jsonb
 language plpgsql
 stable
 security definer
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
  if not exists (select 1 from stores where id = p_store and org_id = v_org and deleted_at is null) then
    return jsonb_build_object('ok', false, 'reason', 'bad_store', 'message', '找不到這間門市');
  end if;

  return jsonb_build_object(
    'ok', true,
    'from', p_from,
    'to', p_to,
    'expenses', (
      select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'date', e.entry_date, 'code', e.category_code,
                                                   'amount', e.amount, 'note', e.note, 'fixed', e.is_fixed)
                                order by e.entry_date, e.created_at), '[]'::jsonb)
        from fin_entries e
       where e.store_id = p_store and e.org_id = v_org and e.kind = 'expense' and e.deleted_at is null
         and e.entry_date between p_from and p_to)
  );
end $function$;

comment on function public.admin_fin_range_tx(uuid, date, date) is
  '每月費用登記的「一段期間」清單：只讀（不帶入固定費用），finance.read。2026-12-05。';

revoke execute on function public.admin_fin_range_tx(uuid, date, date) from public, anon;
grant execute on function public.admin_fin_range_tx(uuid, date, date) to authenticated;

-- 驗證（單一 SELECT，不用 raise）
select concat_ws(E'\n',
  (select case when count(*) = 1 and bool_and(p.prosecdef) and bool_and(p.provolatile = 's') then '✅' else '🔴' end
          || ' admin_fin_range_tx 只有一個版本、SECURITY DEFINER、只讀（stable）'
     from pg_proc p where p.proname = 'admin_fin_range_tx' and p.pronamespace = 'public'::regnamespace),
  (select case when has_function_privilege('authenticated', 'public.admin_fin_range_tx(uuid,date,date)', 'execute')
                and not has_function_privilege('anon', 'public.admin_fin_range_tx(uuid,date,date)', 'execute')
               then '✅' else '🔴' end || ' 登入的人叫得動、沒登入的叫不動'),
  (select case when pg_get_functiondef('public.admin_fin_range_tx(uuid,date,date)'::regprocedure) ~ '(perform|select|:=)\s+(public\.)?_fin_carry'
               then '🔴' else '✅' end || ' 沒有呼叫帶入固定費用的函式（只讀）'),
  -- 另算：自由店 2024 下半年的費用筆數與金額（直接查表），跟函式的條件寫法一樣，結果要能拿來對前端
  (select '⚪ 對照：自由店 2024-07-01～2024-12-31 費用 ' || count(*) || ' 筆、' || coalesce(sum(amount), 0) || ' 元（畫面選同一段期間應該一樣）'
     from fin_entries where store_id = '22222222-2222-2222-2222-222222222222' and kind = 'expense' and deleted_at is null
      and entry_date between date '2024-07-01' and date '2024-12-31')
) as "驗證";
