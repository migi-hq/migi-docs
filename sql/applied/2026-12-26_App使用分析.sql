/* 2026-12-26 後台「CRM › App 使用分析」（使用者看過預覽說「照這個做」）

   回答四件事：多少會員打開 App、看了哪些頁、從打開到報名剩多少人、LINE 圖文選單六格各被點幾次。
   · 只讀 app_events，沒有改任何表、沒有改任何既有函式
   · 不含測試帳號（app_events.is_test）；一天是營業日，早上 6 點換日，跟其他報表一樣
   · 圖文選單：網址帶 from=menu，會員 App 記 menu_open（props.item 是哪一格）；沒有會員編號的是還沒註冊的人
   · 「當天有報名」＝ 點了之後、同一個營業日內成功加入牌局；點之前就報名的不算
   · 走勢固定看到結束日為止：30 天、12 週、12 個月（跟上面選的開始日無關）
   最後一段 SELECT 是驗證，6 格都要是 ✅ */

create or replace function public._app_usage_core(p_org uuid, p_from date, p_to date)
returns jsonb
language sql
stable security definer
set search_path to 'public'
as $function$
  with e as materialized (
    select x.member_id as m, x.event, x.props, x.created_at as t,
           (x.created_at at time zone 'Asia/Taipei' - interval '6 hours')::date as d
      from app_events x
     where x.org_id = p_org and not x.is_test
       and x.event in ('app_open', 'page_view', 'join_attempt', 'match_join', 'notif_open', 'menu_open')
       and x.created_at >= (least(p_from, (date_trunc('month', p_to::timestamp) - interval '11 months')::date) + time '06:00') at time zone 'Asia/Taipei'
       and x.created_at <  (p_to + 1 + time '06:00') at time zone 'Asia/Taipei'
  ),
  r as (select * from e where d between p_from and p_to),
  o as (select distinct m, d from e where event = 'app_open' and m is not null)
  select jsonb_build_object(
    'ok', true, 'from', p_from, 'to', p_to,
    'members_total', (select count(*) from members where org_id = p_org and not is_test and deleted_at is null),
    'opens',         (select count(*) from r where event = 'app_open' and m is not null),
    'openers',       (select count(distinct m) from r where event = 'app_open'),
    'match_viewers', (select count(distinct m) from r where event = 'page_view' and props ->> 'page' = 'match'),
    'tried',         (select count(distinct m) from r where event = 'join_attempt'),
    'joined',        (select count(distinct m) from r where event = 'match_join'),
    'notif',         (select count(distinct m) from r where event = 'notif_open'),
    'pages', coalesce((
      select jsonb_agg(jsonb_build_object('page', p, 'members', c, 'views', n) order by c desc, n desc)
        from (select props ->> 'page' as p, count(distinct m) as c, count(*) as n
                from r where event = 'page_view' and m is not null and props ->> 'page' is not null group by 1) q), '[]'::jsonb),
    'day', (
      select jsonb_agg(jsonb_build_object('k', g::date, 'n', (select count(*) from o where o.d = g::date)) order by g)
        from generate_series(p_to::timestamp - interval '29 days', p_to::timestamp, interval '1 day') g),
    'week', (
      select jsonb_agg(jsonb_build_object('k', g::date, 'n', (select count(distinct m) from o where o.d >= g::date and o.d < g::date + 7)) order by g)
        from generate_series(date_trunc('week', p_to::timestamp) - interval '11 weeks', date_trunc('week', p_to::timestamp), interval '1 week') g),
    'month', (
      select jsonb_agg(jsonb_build_object('k', to_char(g, 'YYYY-MM'), 'n', (select count(distinct m) from o where date_trunc('month', o.d::timestamp) = g)) order by g)
        from generate_series(date_trunc('month', p_to::timestamp) - interval '11 months', date_trunc('month', p_to::timestamp), interval '1 month') g),
    'menu', (
      select jsonb_agg(jsonb_build_object(
               'item', i.item,
               'clicks',  (select count(*) from r where event = 'menu_open' and props ->> 'item' = i.item),
               'members', (select count(distinct m) from r where event = 'menu_open' and props ->> 'item' = i.item),
               'guests',  (select count(*) from r where event = 'menu_open' and props ->> 'item' = i.item and m is null),
               'joined',  (select count(distinct c.m) from r c
                            where c.event = 'menu_open' and c.props ->> 'item' = i.item
                              and exists (select 1 from r j where j.event = 'match_join' and j.m = c.m and j.d = c.d and j.t >= c.t))
             ) order by i.o)
        from (values (1, 'match'), (2, 'scoreboard'), (3, 'stats'), (4, 'points'), (5, 'me'), (6, 'friendly')) i(o, item))
  )
$function$;

create or replace function public.admin_app_usage_tx(p_from date, p_to date)
returns jsonb
language plpgsql
stable security definer
set search_path to 'public'
as $function$
begin
  if not public.can('ops.read') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部看得到報表');
  end if;
  if p_from is null or p_to is null or p_from > p_to then
    return jsonb_build_object('ok', false, 'reason', 'bad_range', 'message', '請選期間（開始日期不能晚於結束日期）');
  end if;
  return public._app_usage_core(public.current_org_id(), p_from, p_to);
end $function$;

revoke execute on function public._app_usage_core(uuid, date, date) from public, anon, authenticated;
revoke execute on function public.admin_app_usage_tx(date, date) from public, anon;
grant  execute on function public.admin_app_usage_tx(date, date) to authenticated;

-- 驗證：6 格都要 ✅
with c as (
  select public._app_usage_core((select id from orgs order by created_at limit 1), date '2026-11-26', date '2026-12-25') as j
), raw as (
  select count(*) filter (where event = 'app_open' and member_id is not null) as opens,
         count(distinct member_id) filter (where event = 'app_open') as openers,
         count(distinct member_id) filter (where event = 'match_join') as joined
    from app_events
   where org_id = (select id from orgs order by created_at limit 1) and not is_test
     and created_at >= timestamptz '2026-11-26 06:00+08' and created_at < timestamptz '2026-12-26 06:00+08'
)
select '① 打開次數與會員數跟原始資料一樣' as "檢查",
       case when (j ->> 'opens')::int = raw.opens and (j ->> 'openers')::int = raw.openers and raw.openers > 0 then '✅ ' else '🔴 ' end
         || (j ->> 'openers') || ' 位、' || (j ->> 'opens') || ' 次（原始 ' || raw.openers || ' 位、' || raw.opens || ' 次）' as "結果" from c, raw
union all
select '② 報名成功的會員跟原始資料一樣',
       case when (j ->> 'joined')::int = raw.joined then '✅ ' else '🔴 ' end || (j ->> 'joined') || ' 位（原始 ' || raw.joined || '）' from c, raw
union all
select '③ 走勢是 30 天、12 週、12 個月',
       case when jsonb_array_length(j -> 'day') = 30 and jsonb_array_length(j -> 'week') = 12 and jsonb_array_length(j -> 'month') = 12 then '✅ ' else '🔴 ' end
         || jsonb_array_length(j -> 'day') || '／' || jsonb_array_length(j -> 'week') || '／' || jsonb_array_length(j -> 'month') from c
union all
select '④ 圖文選單六格都在', case when jsonb_array_length(j -> 'menu') = 6 then '✅ 6 格' else '🔴 ' || jsonb_array_length(j -> 'menu') end from c
union all
select '⑤ 不是總部的人看不到（這裡沒有登入身分，應該被擋）',
       case when public.admin_app_usage_tx(date '2026-12-01', date '2026-12-25') ->> 'reason' = 'forbidden' then '✅ 有擋' else '🔴 沒擋' end
union all
select '⑥ 後台叫得動；沒登入的、以及內部那一支叫不動',
       case when has_function_privilege('authenticated', 'public.admin_app_usage_tx(date,date)', 'execute')
             and not has_function_privilege('anon', 'public.admin_app_usage_tx(date,date)', 'execute')
             and not has_function_privilege('authenticated', 'public._app_usage_core(uuid,date,date)', 'execute') then '✅' else '🔴 授權不對' end;
