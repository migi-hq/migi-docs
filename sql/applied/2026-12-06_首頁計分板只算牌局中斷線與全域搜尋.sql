/* 首頁「要處理的事」的計分板：只算牌局中斷線的（2026-12-06）
   第一版（2026-12-06_後台首頁.sql）把「超過 10 分鐘沒回報的平板」全部算進去 ——
   自由店四台平板 10/13～11/05 之後就沒開了（店裡改用手機計分），首頁會永遠掛著「計分板離線 4」。
   改成：有人坐在一場還開著的牌局、記分的那台（平板或客人手機）超過 10 分鐘沒回報。
   只改 'devices' 那一段，其餘跟第一版逐字相同；簽名不變（create or replace，授權留著）。 */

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
      /* 牌局中斷線的計分板（平板與客人手機一樣）：有人坐在一場還開著的牌局、記分的那台超過 10 分鐘沒回報。
         🔴 12-06 第一版連「沒在用的平板」也算 ⇒ 自由店四台平板 10～11 月就沒開了，首頁會永遠掛著「4 台」而沒有人處理。
            長期沒開的平板照舊在智慧計分板頁看 */
      'devices', (select count(*) from table_devices dv
                   where dv.is_active and dv.revoked_at is null
                     and (dv.last_seen_at is null or dv.last_seen_at < now() - interval '10 minutes')
                     and exists (select 1 from session_players sp join table_sessions ts on ts.id = sp.session_id
                                  where sp.device_id = dv.id and sp.left_at is null and ts.status = 'open'
                                    and ts.deleted_at is null and ts.store_id = any(v_stores)))),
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

/* ============================================================
   首頁的全域搜尋（2026-12-06，使用者：「首頁沒看到搜尋」「跟其他搜尋框統一 UI」）
   一個框搜三種：會員（暱稱、手機至少 4 碼）、財產（編號、名稱、序號、財產標籤、廠牌型號）、單號（訂單號、交易號，至少 4 個字）。
   每種最多 8 筆；看不到的種類（沒有那個權限）回空陣列，不擋整個搜尋。
   ⚠ 比對方式照 admin_find_members_tx（會員頁那一支）：門號只比數字、暱稱部分比對、% 與 _ 當一般字元；隱藏的會員用真名（保險箱）
   ============================================================ */
create or replace function public.admin_search_tx(p_q text)
returns jsonb
language plpgsql stable security definer
set search_path to 'public'
as $$
declare
  v_org  uuid := public.current_org_id();
  v_q    text := btrim(coalesce(p_q, ''));
  v_p    text := regexp_replace(coalesce(p_q, ''), '\D', '', 'g');
  v_like text;
begin
  if not public.can('ops.read') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部可以搜尋');
  end if;
  if char_length(v_q) < 2 then
    return jsonb_build_object('ok', true, 'members', '[]'::jsonb, 'assets', '[]'::jsonb, 'orders', '[]'::jsonb);
  end if;
  v_like := '%' || replace(replace(replace(v_q, '\', '\\'), '%', '\%'), '_', '\_') || '%';

  return jsonb_build_object('ok', true,
    'members', case when public.can('member.read') then coalesce((
      select jsonb_agg(jsonb_build_object('id', x.id, 'name', x.name, 'phone', x.phone, 'hidden', x.hidden_at is not null)
                       order by x.created_at)
        from (select m.id, coalesce(h.display_name, m.display_name) as name, m.phone, m.hidden_at, m.created_at
                from members m left join member_hidden h on h.member_id = m.id
               where m.org_id = v_org and m.deleted_at is null and not m.is_bot
                 and ((length(v_p) >= 4 and m.phone like '%' || v_p || '%')
                      or coalesce(h.display_name, m.display_name) ilike v_like)
               order by m.created_at limit 8) x), '[]'::jsonb) else '[]'::jsonb end,
    'assets', case when public.can('finance.read') then coalesce((
      select jsonb_agg(jsonb_build_object('id', x.id, 'code', x.code, 'name', x.name, 'status', x.status,
                                          'store_id', x.store_id, 'store_code', x.store_code) order by x.code)
        from (select a.id, a.code, a.name, a.status, a.store_id, s.code as store_code
                from fin_assets a join stores s on s.id = a.store_id
               where a.org_id = v_org and a.deleted_at is null
                 and (a.code ilike v_like or a.name ilike v_like or a.serial_no ilike v_like
                      or a.tag_no ilike v_like or a.brand_model ilike v_like)
               order by a.code limit 8) x), '[]'::jsonb) else '[]'::jsonb end,
    'orders', case when public.can('finance.read') and char_length(v_q) >= 4 then coalesce((
      select jsonb_agg(jsonb_build_object('id', x.id, 'order_no', x.order_no, 'status', x.status, 'payable', x.payable,
                                          'paid_at', x.paid_at, 'day', public._biz_date(coalesce(x.paid_at, x.created_at)),
                                          'store_id', x.store_id, 'store_code', x.store_code,
                                          'member', x.member_name, 'phone', x.phone, 'session_id', x.session_id)
                       order by x.created_at desc)
        from (select o.id, o.order_no, o.status, o.payable, o.paid_at, o.created_at, o.store_id, s.code as store_code,
                     coalesce(h.display_name, m.display_name) as member_name, m.phone, o.session_id
                from orders o
                left join stores s on s.id = o.store_id
                left join members m on m.id = o.member_id
                left join member_hidden h on h.member_id = m.id
               where o.org_id = v_org and o.deleted_at is null
                 and (o.order_no ilike v_like or o.txn_no ilike v_like)
               order by o.created_at desc limit 8) x), '[]'::jsonb) else '[]'::jsonb end);
end $$;

revoke execute on function public.admin_search_tx(text) from public, anon;
grant execute on function public.admin_search_tx(text) to authenticated;

/* ── 驗證（單一 SELECT）────────────────────────────── */
select concat_ws(E'\n',
  case when (select count(*) from pg_proc where proname = 'admin_home_tx' and pronamespace = 'public'::regnamespace) = 1
       then '✅ ① admin_home_tx 一個版本' else '🔴 ① admin_home_tx 版本數不是 1' end,
  case when has_function_privilege('authenticated', 'public.admin_home_tx(uuid,text)', 'execute')
        and not has_function_privilege('anon', 'public.admin_home_tx(uuid,text)', 'execute')
       then '✅ ② 授權沒變：登入的人叫得動、anon 叫不動' else '🔴 ② 授權變了' end,
  case when pg_get_functiondef('public.admin_home_tx(uuid,text)'::regprocedure) ~ 'sp\.device_id = dv\.id and sp\.left_at is null and ts\.status = ''open'''
        and pg_get_functiondef('public.admin_home_tx(uuid,text)'::regprocedure) !~ 'dv\.kind = ''tablet'' and dv\.store_id'
       then '✅ ③ 計分板只算坐在開著的牌局裡的那台' else '🔴 ③ 計分板條件沒換到' end,
  -- ④ 對照：自由店現在「沒在用卻離線」的平板有幾台（第一版會算進去、這一版不算）
  '⚪ ④ 自由店沒在牌局裡、超過 10 分鐘沒回報的平板：' ||
    (select count(*) from table_devices dv
      where dv.is_active and dv.revoked_at is null and dv.kind = 'tablet'
        and dv.store_id = '22222222-2222-2222-2222-222222222222'
        and (dv.last_seen_at is null or dv.last_seen_at < now() - interval '10 minutes')
        and not exists (select 1 from session_players sp where sp.device_id = dv.id and sp.left_at is null)) || ' 台（首頁不再算它們）',
  case when (select count(*) from pg_proc where proname = 'admin_search_tx' and pronamespace = 'public'::regnamespace) = 1
        and has_function_privilege('authenticated', 'public.admin_search_tx(text)', 'execute')
        and not has_function_privilege('anon', 'public.admin_search_tx(text)', 'execute')
       then '✅ ⑤ admin_search_tx 一個版本、登入的人叫得動、anon 叫不動' else '🔴 ⑤ admin_search_tx 版本或授權不對' end,
  case when public.admin_search_tx('S01') ->> 'reason' = 'forbidden'
       then '✅ ⑥ 沒有總部權限的身分搜不到' else '🔴 ⑥ 沒有權限也搜得到' end
) as "驗證";
