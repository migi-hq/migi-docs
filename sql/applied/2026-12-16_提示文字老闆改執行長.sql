-- 職稱「老闆」改成「執行長」（2026-12-16 使用者）
-- 只改 15 支函式回給畫面的提示文字（16 行），判斷、權限、參數都不動；role 的值照舊是 owner
-- 用 create or replace，授權不會掉。跟「退貨給廠商與店間調撥」那一份誰先跑都可以

do $$
declare
  r record;
  v_old text;
  v_new text;
  v_n   int := 0;
begin
  for r in
    select p.oid, p.proname from pg_proc p
     where p.pronamespace = 'public'::regnamespace and p.prokind = 'f' and p.prosrc like '%老闆%'
     order by p.proname
  loop
    v_old := pg_get_functiondef(r.oid);
    -- 一行一行換：只換回傳提示的那幾行，說明用的註解不動
    select string_agg(case when l like '%老闆%' and (l like '%''message''%' or l like '%元，要老闆核准%')
                           then replace(l, '老闆', '執行長') else l end, E'\n' order by i)
      into v_new
      from unnest(string_to_array(v_old, E'\n')) with ordinality t(l, i);
    if v_new is distinct from v_old then
      execute v_new;
      v_n := v_n + 1;
    end if;
  end loop;
  perform set_config('migi.title_n', v_n::text, true);
end $$;

-- 驗證：這次改了幾支、還有沒有漏的、現在有幾支寫執行長、登入的人是不是照樣叫得動
with f as (
  select p.oid, p.proname, l
    from pg_proc p, unnest(string_to_array(pg_get_functiondef(p.oid), E'\n')) l
   where p.pronamespace = 'public'::regnamespace and p.prokind = 'f'
     and (l like '%''message''%' or l like '%元，要%核准%')
), x as (
  select count(distinct oid) filter (where l like '%老闆%')   as miss,
         count(distinct oid) filter (where l like '%執行長%') as done,
         count(distinct oid) filter (where l like '%執行長%' and not has_function_privilege('authenticated', oid, 'execute')) as locked,
         count(distinct oid) filter (where l like '%執行長%' and has_function_privilege('anon', oid, 'execute')) as leaked
    from f
)
select case when miss = 0 and done = 15 and locked = 0 and leaked = 0
            then '✅ 15 支函式的提示都改成執行長，登入的人照樣能用、沒登入的叫不到（這次改了 ' || coalesce(current_setting('migi.title_n', true), '?') || ' 支）'
            else '🔴 還有老闆的 ' || miss || ' 支、改成執行長的 ' || done || ' 支（應該 15）、登入叫不動的 ' || locked || ' 支、沒登入叫得到的 ' || leaked || ' 支'
       end as "驗證"
  from x;
