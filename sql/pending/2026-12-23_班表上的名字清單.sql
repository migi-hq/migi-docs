/* 2026-12-23 · 使用者：「是哪位店員，這邊設定很怪，應該是在店員管理那邊控制」
   人事資料卡「個人資料 › 工作」多一格「班表上的名字」，選單要知道班表與配桌紀錄上有哪些名字、哪些已經有人用。
   設定還是用原本的 admin_match_link_tx。只加一支讀的函式，可以重跑 */
create or replace function public.admin_match_names_tx()
 returns jsonb language plpgsql stable security definer set search_path to 'public'
as $function$
declare v_org uuid := public.current_org_id();
begin
  if not coalesce(public.can('hr.read'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部與執行長看得到');
  end if;
  return jsonb_build_object('ok', true, 'names', coalesce((
    select jsonb_agg(jsonb_build_object('name', x.nm, 'last', x.last, 'staff_id', m.staff_id) order by x.last desc, x.nm)
      from (select nm, max(d) as last
              from (select staff_name as nm, play_on as d from staff_match_log where org_id = v_org
                    union all
                    select staff_name, work_on from staff_shifts where org_id = v_org) a
             group by nm) x
      left join staff_match_names m on m.org_id = v_org and m.staff_name = x.nm), '[]'::jsonb));
end $function$;
revoke execute on function public.admin_match_names_tx() from public, anon;
grant  execute on function public.admin_match_names_tx() to authenticated;

select concat_ws(E'\n',
  (select case when count(*) = 1 and bool_and(p.prosecdef) and bool_and(has_function_privilege('authenticated', p.oid, 'execute')) and not bool_or(has_function_privilege('anon', p.oid, 'execute')) then '✅' else '🔴' end
          || ' ① 登入的人叫得動、沒登入叫不動' from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'admin_match_names_tx'),
  case when public.admin_match_names_tx() ->> 'reason' = 'forbidden' then '✅' else '🔴' end || ' ② 沒有店員身分的人叫，擋下來',
  (select '✅ ③ 選單會有 ' || count(*) || ' 個名字' from (select staff_name from staff_match_log union select staff_name from staff_shifts) n)
) as "驗證";
