/* 店員業績改讀人事資料的姓名與在職離職（2026-12-24 使用者：「現在的店員都是稱號，應該是抓人事資料」）
   在此之前 admin_match_rank_tx 只回「第幾個名字對到哪位店員」，已離職的人查不到姓名，畫面一律印班表上的稱號。
   → 多回 people：[第幾個名字, 店員 id, 人事資料上的姓名, 離職了沒]。離職的也回（他以前的業績還在）。
   links、staff 兩個鍵照舊回，還沒更新的畫面不會壞；簽名沒變，不用 DROP、不丟授權。
   班表與配桌紀錄本身不改：那是當時寫的字，換名字只改人事資料那一份。 */
create or replace function public.admin_match_rank_tx(p_store uuid default null::uuid)
 returns jsonb
 language plpgsql
 stable security definer
 set search_path to 'public'
as $function$
declare v_org uuid := public.current_org_id(); v jsonb;
begin
  if not coalesce(public.can('ops.read'), false) then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部看得到報表');
  end if;
  v := public._match_pack(v_org, p_store);
  return v || jsonb_build_object(
    'links', coalesce((select jsonb_agg(jsonb_build_array(x.i - 1, m.staff_id))
                         from jsonb_array_elements_text(v -> 'names') with ordinality x(nm, i)
                         join staff_match_names m on m.org_id = v_org and m.staff_name = x.nm), '[]'::jsonb),
    'people', coalesce((select jsonb_agg(jsonb_build_array(x.i - 1, s.id, s.name, s.deleted_at is not null or (h.left_on is not null and h.left_on < (now() at time zone 'Asia/Taipei')::date)) order by x.i)
                          from jsonb_array_elements_text(v -> 'names') with ordinality x(nm, i)
                          join staff_match_names m on m.org_id = v_org and m.staff_name = x.nm
                          join staff s on s.id = m.staff_id and s.org_id = v_org
                          left join staff_hr h on h.staff_id = s.id), '[]'::jsonb),
    'staff', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'name', name) order by name)
                         from staff where org_id = v_org and deleted_at is null and role <> 'hq'), '[]'::jsonb));
end $function$;

/* 驗證（期望值都是跑之前查過線上的） */
select '① 只有一個版本' as 項目, case when count(*) = 1 then '✅' else '🔴 ' || count(*) end as 結果
  from pg_proc where pronamespace = 'public'::regnamespace and proname = 'admin_match_rank_tx'
union all
select '② 有回 people', case when pg_get_functiondef('public.admin_match_rank_tx(uuid)'::regprocedure) like '%''people''%' then '✅' else '🔴' end
union all
select '③ 登入的人叫得動、沒登入的叫不動',
       case when has_function_privilege('authenticated', 'public.admin_match_rank_tx(uuid)', 'execute')
             and not has_function_privilege('anon', 'public.admin_match_rank_tx(uuid)', 'execute') then '✅' else '🔴' end;
