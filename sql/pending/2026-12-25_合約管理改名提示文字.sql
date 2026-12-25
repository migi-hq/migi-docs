-- 2026-12-25「合約與到期」改名「合約管理」（使用者）：費用明細擋下修改、刪除時的那句提示跟著改
-- 只換兩支函式裡的那幾個字：照線上現在那一版換，簽名與授權不變；可以重複跑
do $do$
declare r record; d text;
begin
  for r in select p.oid, p.proname from pg_proc p
            where p.pronamespace = 'public'::regnamespace and p.prokind = 'f'
              and p.proname in ('admin_fin_save_entry_tx', 'admin_fin_delete_entry_tx') loop
    d := pg_get_functiondef(r.oid);
    if strpos(d, '合約與到期') > 0 then execute replace(d, '合約與到期', '合約管理'); end if;
  end loop;
end $do$;

select '① 提示文字換好' as "項目",
       case when count(*) = 2 and bool_and(strpos(pg_get_functiondef(oid), '合約與到期') = 0 and strpos(pg_get_functiondef(oid), '「合約管理」') > 0)
            then '✅ 兩支都換好' else '🔴 沒換到' end as "結果"
  from pg_proc where pronamespace = 'public'::regnamespace and proname in ('admin_fin_save_entry_tx', 'admin_fin_delete_entry_tx')
union all
select '② 前端照樣叫得動、沒登入的叫不動',
       case when bool_and(has_function_privilege('authenticated', oid, 'execute') and not has_function_privilege('anon', oid, 'execute')) then '✅' else '🔴' end
  from pg_proc where pronamespace = 'public'::regnamespace and proname in ('admin_fin_save_entry_tx', 'admin_fin_delete_entry_tx');
