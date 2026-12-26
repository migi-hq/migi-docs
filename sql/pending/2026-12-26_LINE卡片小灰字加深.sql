-- LINE 卡片的小灰字加深（2026-12-26 使用者：「一起加深」）
--
-- 原本的淡灰在白底上對比只有 3.64，小字要 4.5 以上才合格；改用會員 App 的次要灰（--gray-2，5.11）。
-- 五張卡片、共 14 處：成桌通知、牌局結束、點數通知、歡迎卡片、每日報表。只換顏色，內容與權限都不變。
-- 做法：讀線上現在的函式，換掉色碼再存回去。任何一張的處數跟查到的不一樣就整份不做。可以重跑。
do $$
declare
  c_old constant text := '#' || '8B8582';
  c_new constant text := '#' || '726D69';
  r record; v_def text; v_n int;
begin
  for r in select * from (values ('_push_flex(uuid)', 3), ('_push_settle_flex(uuid)', 4), ('_push_point_flex(uuid)', 2),
                                 ('line_welcome_flex_tx(text)', 2), ('_push_daily_flex(uuid)', 3)) v(f, n) loop
    v_def := pg_get_functiondef(('public.' || r.f)::regprocedure);
    v_n := (length(v_def) - length(replace(v_def, c_old, ''))) / length(c_old);
    if v_n = 0 and position(c_new in v_def) > 0 then continue; end if;   -- 已經換過
    if v_n <> r.n then raise exception '% 應該有 % 處，實際 % 處，整份不做', r.f, r.n, v_n; end if;
    execute replace(v_def, c_old, c_new);
  end loop;
end $$;

-- ── 驗證（單一 SELECT，只讀）──
with f as (
  select p.oid, p.proname, pg_get_functiondef(p.oid) as d
    from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f'
), c as (
  select *, (length(d) - length(replace(d, '#' || '726D69', ''))) / 7 as n_new, position('#' || '8B8582' in d) > 0 as has_old
    from f where proname in ('_push_flex', '_push_settle_flex', '_push_point_flex', 'line_welcome_flex_tx', '_push_daily_flex')
)
select '① 五張卡片都換成新的灰（共 14 處）' as "項目",
       case when count(*) = 5 and sum(n_new) = 14 then '✅ ' else '🔴 ' end || count(*) || ' 張、' || sum(n_new) || ' 處' as "結果" from c
union all
select '② 沒有卡片還在用舊的淡灰', case when count(*) = 0 then '✅ 0 支' else '🔴 ' || string_agg(proname, '、') end
  from f where position('#' || '8B8582' in d) > 0
union all
select '③ 前端仍然叫不到', case when count(*) = 0 then '✅ 0 支' else '🔴 ' || string_agg(proname, '、') end
  from c where has_function_privilege('anon', oid, 'execute') or has_function_privilege('authenticated', oid, 'execute')
union all
select '④ 推播與歡迎程式仍然叫得到', case when has_function_privilege('service_role', 'public.line_welcome_flex_tx(text)', 'execute') then '✅' else '🔴' end;
