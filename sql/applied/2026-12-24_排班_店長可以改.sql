-- ============================================================
-- 2026-12-24 排班：店長也可以改（使用者：「店長可以改」）
-- 店長只能看、排、發布**自己那間店**的班表；人事資料卡（薪資、證件）照樣只有總部與執行長
-- 判斷只有一份 _roster_mgr(門市)；五支排班函式原本問 can('hr.…')，改成「can 或 這間店的店長」
-- 函式簽名沒變，授權不受影響；可以重複跑
-- ============================================================
create or replace function public._roster_mgr(p_store uuid) returns boolean
 language sql stable security definer set search_path to 'public'
as $$ select exists (select 1 from public.current_staff() cs where cs.role = 'manager' and cs.store_id = p_store) $$;
revoke execute on function public._roster_mgr(uuid) from public, anon, authenticated;

do $mig$
declare r record; d text; n int := 0;
begin
  for r in select p.oid, p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f'
             and p.proname in ('admin_roster_tx', 'admin_roster_save_tx', 'admin_roster_off_tx', 'admin_roster_publish_tx', 'admin_roster_need_tx') loop
    d := pg_get_functiondef(r.oid); n := n + 1;
    if d ~ '_roster_mgr' then continue; end if;      -- 已經改過
    d := regexp_replace(d, 'public\.can\(''hr\.(read|write)''\), false\)', 'public.can(''hr.\1'') or public._roster_mgr(p_store), false)');
    d := replace(replace(d, '只有總部和執行長可以', '只有總部、執行長和這間店的店長可以'), '只有總部看得到班表', '只有總部、執行長和這間店的店長看得到班表');
    if d !~ '_roster_mgr\(p_store\), false\)' or d !~ '這間店的店長' then raise exception '🔴 % 沒有改到，整份不算', r.proname; end if;
    execute d;
  end loop;
  if n <> 5 then raise exception '🔴 應該有 5 支，找到 % 支', n; end if;
end $mig$;

/* ── 驗證 ── */
select '① 五支都認得店長，各只有一個版本' as 項目,
       case when count(*) = 5 and bool_and(pg_get_functiondef(p.oid) ~ 'can\(''hr\.(read|write)''\) or public\._roster_mgr\(p_store\)') then '✅' else '🔴 ' || count(*) end as 結果
  from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f' and p.proname in ('admin_roster_tx', 'admin_roster_save_tx', 'admin_roster_off_tx', 'admin_roster_publish_tx', 'admin_roster_need_tx')
union all
select '② 登入的人叫得動、沒登入的叫不動',
       case when bool_and(has_function_privilege('authenticated', p.oid, 'execute')) and not bool_or(has_function_privilege('anon', p.oid, 'execute')) then '✅' else '🔴' end
  from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('admin_roster_tx', 'admin_roster_save_tx', 'admin_roster_off_tx', 'admin_roster_publish_tx', 'admin_roster_need_tx')
union all
select '③ 判斷店長那一支前端叫不動', case when has_function_privilege('authenticated', 'public._roster_mgr(uuid)', 'execute') then '🔴' else '✅' end;
