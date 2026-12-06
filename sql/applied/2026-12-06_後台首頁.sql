/* ============================================================
   後台首頁（2026-12-06，使用者從三版預覽選 B）
   📄 預覽：https://claude.ai/artifact/93bZZp84F28t8vSAkPfsp4

   首頁只看「今天」，跟比較日「同一個時間點」比（今天到 15:20 ⇒ 比較日也只算到 15:20）。
   比較日三選一（照 Toast）：昨天／上週同一天（預設）／去年同一天（52 週前，同一個星期幾）。

   兩支：
     _home_window(org, store, 起, 訖)  一段時間的四個數字（前端叫不到）
     admin_home_tx(store, cmp)          首頁要的全部：今天、比較日、每小時營收累計、要處理的事、現在店裡

   定義都跟報表（_ops_report_core）同一個：
     · 營收  ＝ 已付款訂單 payable，排除測試會員；上線日（orgs.live_from）之前的不算，沒設 ⇒ 回 null（畫面寫「上線日之後才算」）
     · 來客  ＝ 入座過或有付款訂單的人（別人代付的也算來客），一人算一次
     · 新客  ＝ 第一次來店（全機構）落在這段時間裡
     · 桌時使用率 ＝ 佔桌分鐘 ÷（可用桌數 × 營業中的分鐘），只算這段時間裡的部分
     · 一天從台北 06:00 開始（_biz_date）
   ⚠ 「去年同一天」那時候店還沒用 MIGI ⇒ has_data = false，畫面寫「目前沒資料」

   要處理的事（只回數量，畫面只列有東西的）：
     · reviews   同桌評價被檢舉、還沒處理（全機構，評價頁本來就不分店）
     · queues    配桌湊滿超過 10 分鐘還沒帶到桌
     · unclosed  打完（有名次）超過 30 分鐘還沒收桌
     · devices   平板超過 10 分鐘沒回報，加上牌局中斷線的客人手機（同後台智慧計分板頁的「離線」判斷）
   ============================================================ */

create or replace function public._home_window(p_org uuid, p_store uuid, p_s timestamptz, p_e timestamptz)
returns jsonb
language plpgsql stable security definer
set search_path to 'public'
as $$
declare
  v_live timestamptz := (select g.live_from from orgs g where g.id = p_org);
  v_stores uuid[];
  v_rev bigint; v_used numeric; v_cap numeric;
begin
  select array_agg(s.id) into v_stores
    from stores s
   where s.org_id = p_org and s.deleted_at is null and not coalesce(s.is_virtual, false)
     and (p_store is null or s.id = p_store);

  -- 營收：上線日之前不算；這段時間整段在上線日之前（或還沒設上線日）⇒ null，不是 0
  if v_live is not null and v_live < p_e then
    select coalesce(sum(o.payable), 0) into v_rev
      from orders o join members m on m.id = o.member_id
     where o.store_id = any(v_stores) and o.status = 'paid' and o.deleted_at is null and not m.is_test
       and o.paid_at >= greatest(p_s, v_live) and o.paid_at < p_e;
  end if;

  -- 佔桌分鐘：場次佔桌的起訖，跟這段時間取交集（同報表：要有至少一位不是測試的玩家）
  select coalesce(sum(greatest(0, extract(epoch from (
           least(coalesce(ts.ended_at, now()), p_e) - greatest(coalesce(ts.activated_at, ts.started_at), p_s))) / 60.0)), 0)
    into v_used
    from table_sessions ts
   where ts.store_id = any(v_stores) and ts.deleted_at is null and ts.status in ('open', 'completed')
     and coalesce(ts.activated_at, ts.started_at) < p_e and coalesce(ts.ended_at, now()) > p_s
     and exists (select 1 from session_players sp join members m on m.id = sp.member_id
                  where sp.session_id = ts.id and not m.is_test);

  -- 可用分鐘：每間店（可用桌數 × 這段時間裡營業中的分鐘）。營業 23 小時以上 ＝ 整天
  select coalesce(sum(
           (select count(*) from tables t where t.store_id = s.id and t.is_active and t.deleted_at is null)
           * greatest(0, extract(epoch from (least(w.c, p_e) - greatest(w.o, p_s))) / 60.0)), 0)
    into v_cap
    from stores s
    cross join lateral (
      select case when s.open_time is null or s.close_time is null
                    or (s.close_time - s.open_time) >= interval '23 hours'
                  then p_s else w0.o end as o,
             case when s.open_time is null or s.close_time is null
                    or (s.close_time - s.open_time) >= interval '23 hours'
                  then p_e else w0.c end as c
        from (select o1 as o,
                     o1 + case when s.close_time > s.open_time then s.close_time - s.open_time
                               else interval '24 hours' + (s.close_time - s.open_time) end as c
                from (select ((public._biz_date(p_s) + case when s.open_time < time '06:00' then 1 else 0 end)
                              + s.open_time) at time zone 'Asia/Taipei' as o1) x) w0
    ) w
   where s.id = any(v_stores);

  return jsonb_build_object(
    'rev', v_rev,
    'util', case when v_cap > 0 then round(v_used / v_cap, 4) end,
    'guests', (
      select count(distinct v.member_id) from (
        select sp.member_id from session_players sp
          join table_sessions ts on ts.id = sp.session_id join members m on m.id = sp.member_id
         where ts.store_id = any(v_stores) and ts.deleted_at is null and ts.status in ('open', 'completed')
           and not m.is_test and ts.started_at >= p_s and ts.started_at < p_e
        union all
        select o.member_id from orders o join members m on m.id = o.member_id
         where o.store_id = any(v_stores) and o.status = 'paid' and o.deleted_at is null
           and not m.is_test and o.paid_at >= p_s and o.paid_at < p_e) v),
    'new', (
      select count(distinct v.member_id) from (
        select sp.member_id from session_players sp
          join table_sessions ts on ts.id = sp.session_id join members m on m.id = sp.member_id
         where ts.store_id = any(v_stores) and ts.deleted_at is null and ts.status in ('open', 'completed')
           and not m.is_test and ts.started_at >= p_s and ts.started_at < p_e
        union all
        select o.member_id from orders o join members m on m.id = o.member_id
         where o.store_id = any(v_stores) and o.status = 'paid' and o.deleted_at is null
           and not m.is_test and o.paid_at >= p_s and o.paid_at < p_e) v
       where not exists (   -- 這段時間之前在任何一間店（全機構）來過 ⇒ 不是新客
               select 1 from session_players sp2 join table_sessions ts2 on ts2.id = sp2.session_id
                 join stores so on so.id = ts2.store_id
                where sp2.member_id = v.member_id and so.org_id = p_org and not coalesce(so.is_virtual, false)
                  and ts2.deleted_at is null and ts2.status in ('open', 'completed') and ts2.started_at < p_s)
         and not exists (
               select 1 from orders o2
                where o2.member_id = v.member_id and o2.org_id = p_org and o2.status = 'paid'
                  and o2.deleted_at is null and o2.paid_at < p_s)));
end $$;

revoke execute on function public._home_window(uuid, uuid, timestamptz, timestamptz) from public, anon, authenticated;

create or replace function public.admin_home_tx(p_store uuid default null, p_cmp text default 'week')
returns jsonb
language plpgsql stable security definer
set search_path to 'public'
as $$
declare
  v_org    uuid := public.current_org_id();
  v_live   timestamptz;
  v_d      date := public._biz_date(now());
  v_start  timestamptz := (public._biz_date(now()) + time '06:00') at time zone 'Asia/Taipei';
  v_off    interval := now() - ((public._biz_date(now()) + time '06:00') at time zone 'Asia/Taipei');
  v_cmp    text := case when p_cmp in ('yday', 'week', 'year') then p_cmp else 'week' end;
  v_cd     date;
  v_cstart timestamptz;
  v_has    boolean;
  v_stores uuid[];
begin
  if not public.can('ops.read') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部看得到首頁的數字');
  end if;
  v_live := (select g.live_from from orgs g where g.id = v_org);
  v_cd := v_d - case v_cmp when 'yday' then 1 when 'year' then 364 else 7 end;
  v_cstart := (v_cd + time '06:00') at time zone 'Asia/Taipei';

  select array_agg(s.id) into v_stores
    from stores s
   where s.org_id = v_org and s.deleted_at is null and not coalesce(s.is_virtual, false)
     and (p_store is null or s.id = p_store);

  -- 比較日有沒有資料：這幾間店在那一天結束之前就開始用 MIGI 開桌了
  v_has := exists (select 1 from table_sessions ts
                    where ts.store_id = any(v_stores) and ts.deleted_at is null
                      and ts.started_at < v_cstart + interval '1 day');

  return jsonb_build_object(
    'ok', true,
    'day', v_d,
    'now', now(),
    'rev_live', v_live is not null and v_live <= now(),
    'cmp', jsonb_build_object('key', v_cmp, 'day', v_cd, 'has_data', v_has),
    'today', public._home_window(v_org, p_store, v_start, now()),
    'base', case when v_has then public._home_window(v_org, p_store, v_cstart, v_cstart + v_off) end,
    -- 每小時營收累計：今天到現在、比較日一整天；營收還沒開始算（上線日）就不給
    'chart', case when v_live is not null and v_live <= now() then jsonb_build_object(
        'hours', round(extract(epoch from v_off) / 3600.0, 2),
        'today', (select jsonb_agg(coalesce((select sum(o.payable) from orders o join members m on m.id = o.member_id
                                              where o.store_id = any(v_stores) and o.status = 'paid' and o.deleted_at is null
                                                and not m.is_test and o.paid_at >= greatest(v_start, v_live)
                                                and o.paid_at < least(v_start + make_interval(hours => h), now())), 0) order by h)
                    from generate_series(0, ceil(extract(epoch from v_off) / 3600.0)::int) h),
        'base', case when v_has then (
                  select jsonb_agg(coalesce((select sum(o.payable) from orders o join members m on m.id = o.member_id
                                              where o.store_id = any(v_stores) and o.status = 'paid' and o.deleted_at is null
                                                and not m.is_test and o.paid_at >= greatest(v_cstart, v_live)
                                                and o.paid_at < v_cstart + make_interval(hours => h)), 0) order by h)
                    from generate_series(0, 24) h) end) end,
    'todo', jsonb_build_object(
      'reviews', (select count(*) from member_reviews r
                   where r.org_id = v_org and r.reported_at is not null and r.removed_at is null),
      'queues', (select jsonb_build_object('n', count(*),
                          'oldest_min', round(extract(epoch from (now() - min(q.matched_at))) / 60.0))
                   from match_queues q
                  where q.store_id = any(v_stores) and q.status = 'matched'
                    and q.matched_at < now() - interval '10 minutes'),
      'unclosed', (select jsonb_build_object('n', count(*),
                            'oldest_min', round(extract(epoch from (now() - min(x.last_hand))) / 60.0))
                     from (select (select max(h.confirmed_at) from hands h
                                    where h.session_id = ts.id and h.status = 'confirmed') as last_hand
                             from table_sessions ts
                            where ts.store_id = any(v_stores) and ts.status = 'open' and ts.deleted_at is null
                              and public._session_scored(ts.id)) x
                    where x.last_hand < now() - interval '30 minutes'),
      'devices', (select count(*) from table_devices dv
                   where dv.is_active and dv.revoked_at is null
                     and (dv.last_seen_at is null or dv.last_seen_at < now() - interval '10 minutes')
                     and ((dv.kind = 'tablet' and dv.store_id = any(v_stores))
                          or (dv.kind = 'phone' and exists (
                                select 1 from session_players sp join table_sessions ts on ts.id = sp.session_id
                                 where sp.device_id = dv.id and sp.left_at is null and ts.status = 'open'
                                   and ts.store_id = any(v_stores)))))),
    'live', jsonb_build_object(
      'open_tables', (select count(distinct ts.table_id) from table_sessions ts
                       where ts.store_id = any(v_stores) and ts.status = 'open' and ts.deleted_at is null),
      'tables', (select count(*) from tables t
                  where t.store_id = any(v_stores) and t.is_active and t.deleted_at is null),
      'waiting', (select count(*) from match_queue_players p
                    join match_queues q on q.id = p.queue_id join members m on m.id = p.member_id
                   where q.store_id = any(v_stores) and q.status = 'waiting' and p.left_at is null and not m.is_test)));
end $$;

revoke execute on function public.admin_home_tx(uuid, text) from public, anon;
grant execute on function public.admin_home_tx(uuid, text) to authenticated;

/* ── 驗證（單一 SELECT）────────────────────────────── */
select concat_ws(E'\n',
  case when (select count(*) from pg_proc where proname = 'admin_home_tx' and pronamespace = 'public'::regnamespace) = 1
       then '✅ ① admin_home_tx 一個版本' else '🔴 ① admin_home_tx 版本數不是 1' end,
  case when has_function_privilege('authenticated', 'public.admin_home_tx(uuid,text)', 'execute')
        and not has_function_privilege('anon', 'public.admin_home_tx(uuid,text)', 'execute')
       then '✅ ② 登入的人叫得動、anon 叫不動' else '🔴 ② admin_home_tx 授權不對' end,
  case when not has_function_privilege('authenticated', 'public._home_window(uuid,uuid,timestamptz,timestamptz)', 'execute')
        and not has_function_privilege('anon', 'public._home_window(uuid,uuid,timestamptz,timestamptz)', 'execute')
       then '✅ ③ _home_window 前端叫不到' else '🔴 ③ _home_window 前端叫得到' end,
  -- ④ 正對照：拿有資料的一天（最近 30 天裡開桌最多的那一天）整天算一次，來客要大於 0
  --   🔴 第一次跑挑到好友練習賽的虛擬門市（11/13 四場）⇒ 0 —— 首頁本來就不算它，錯的是取樣。只挑真的門市
  (select case when (w ->> 'guests')::int > 0 then '✅ ④ ' || code || ' ' || d || ' 算得出來客：' || (w ->> 'guests') || ' 人，使用率 ' || coalesce(w ->> 'util', '—')
               else '🔴 ④ ' || code || ' ' || d || ' 來客是 0：' || w::text end
     from (select s.code, b.d, public._home_window(s.org_id, s.id, (b.d + time '06:00') at time zone 'Asia/Taipei',
                                      (b.d + 1 + time '06:00') at time zone 'Asia/Taipei') w
             from (select ts.store_id, public._biz_date(ts.started_at) d, count(*) n
                     from table_sessions ts join stores so on so.id = ts.store_id
                    where ts.started_at > now() - interval '30 days' and ts.deleted_at is null
                      and not coalesce(so.is_virtual, false)
                    group by 1, 2 order by n desc limit 1) b
             join stores s on s.id = b.store_id) z),
  -- ⑤ 叫主函式：SQL Editor 的身分不是總部 ⇒ 應該回 forbidden（擋牆有在）
  case when public.admin_home_tx(null, 'week') ->> 'reason' = 'forbidden'
       then '✅ ⑤ 沒有總部權限的身分被擋下' else '🔴 ⑤ 沒有權限也拿得到：' || left(public.admin_home_tx(null, 'week')::text, 80) end
) as "驗證";
