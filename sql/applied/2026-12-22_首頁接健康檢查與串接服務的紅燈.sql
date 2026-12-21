/* ============================================================
   首頁「要處理的事」接上健康檢查與串接服務的紅燈
   2026-12-22 · 使用者照建議

   ── 為什麼 ──────────────────────────────────────────
   12-07 定的三頁分工：健康檢查＝系統自己的狀況、串接服務＝外部服務的額度與到期，
   「首頁只放這兩頁的紅燈，點了跳過去」—— 但一直沒接。
   ⇒ 排程失敗、LINE 推播額度快用完，要有人自己點進那兩頁才知道。
   10-16 推播額度用完那次，四天沒有人發現，118 則成桌通知沒送到客人。

   ── 怎麼做 ──────────────────────────────────────────
   todo 多兩個鍵 health／integrations：{ bad, warn, first }
     bad   ＝ 要處理的項目數　warn ＝ 要留意的項目數
     first ＝ 第一項有狀況的名稱（要處理的排前面），首頁寫在小字
   🔴 判斷只有 _health_checks()／_integration_checks() 各一份（後台兩頁與錯誤儀表都讀它們），這裡只數，不另外判斷
   · 不分門市：兩支都是全公司一份
   · 已停用（off）不算
   · 只是多兩個鍵、簽名不變 ⇒ create or replace，授權不會掉；舊版前端不讀這兩個鍵，照常運作
   ============================================================ */

create or replace function public.admin_home_tx(p_store uuid default null::uuid, p_cmp text default 'week'::text)
 returns jsonb
 language plpgsql
 stable security definer
 set search_path to 'public'
as $function$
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
      'payables', (select jsonb_build_object('n', count(*), 'amount', coalesce(sum(b.amount), 0),
                            'late', count(*) filter (where b.due_on < (now() at time zone 'Asia/Taipei')::date),
                            'store', (array_agg(b.store_id order by b.due_on))[1])
                     from inv_bills b where b.store_id = any(v_stores) and b.status = 'open'
                      and b.due_on <= (now() at time zone 'Asia/Taipei')::date + 3),
      -- 2026-12-16 訂閱快扣款或快到取消期限（總部的一律看得到，門市的跟著上方選的店）
      'subs', (select jsonb_build_object('n', count(*), 'first', (array_agg(x.name || ' ' || x.notice order by x.due))[1])
                 from (select b.name, least(b.next_on, b.cancel_by) as due,
                              public._sub_notice(b.cycle, b.next_on, b.cancel_by, (now() at time zone 'Asia/Taipei')::date) as notice
                         from subscriptions b
                        where b.org_id = v_org and b.is_active and (b.store_id is null or b.store_id = any(v_stores))) x
                where x.notice is not null),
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
                                    and ts.deleted_at is null and ts.store_id = any(v_stores))),
      /* 🆕 12-09 店員掃財產標籤回報、還沒處理的（算所屬門市）。點了開財產清冊 */
      'asset_reports', (select jsonb_build_object('n', count(*), 'assets', count(distinct r.asset_id),
                                'store', (array_agg(a.store_id order by r.created_at))[1])
                          from fin_asset_reports r join fin_assets a on a.id = r.asset_id
                         where r.org_id = v_org and r.status = 'open' and a.deleted_at is null
                           and a.store_id = any(v_stores)),
      /* 🆕 12-22 健康檢查與串接服務的紅燈：只數，判斷在那兩支（全公司一份，不分門市） */
      'health', (select jsonb_build_object(
                          'bad',  count(*) filter (where i->>'status' = 'bad'),
                          'warn', count(*) filter (where i->>'status' = 'warn'),
                          'first', (array_agg(i->>'title' order by (i->>'status') = 'warn') filter (where i->>'status' in ('bad', 'warn')))[1])
                   from jsonb_array_elements(public._health_checks() -> 'items') i),
      'integrations', (select jsonb_build_object(
                          'bad',  count(*) filter (where i->>'status' = 'bad'),
                          'warn', count(*) filter (where i->>'status' = 'warn'),
                          'first', (array_agg(i->>'title' order by (i->>'status') = 'warn') filter (where i->>'status' in ('bad', 'warn')))[1])
                   from jsonb_array_elements(public._integration_checks() -> 'items') i)),
    'live', jsonb_build_object(
      'open_tables', (select count(distinct ts.table_id) from table_sessions ts
                       where ts.store_id = any(v_stores) and ts.status = 'open' and ts.deleted_at is null),
      'tables', (select count(*) from tables t
                  where t.store_id = any(v_stores) and t.is_active and t.deleted_at is null),
      'waiting', (select count(*) from match_queue_players p
                    join match_queues q on q.id = p.queue_id join members m on m.id = p.member_id
                   where q.store_id = any(v_stores) and q.status = 'waiting' and p.left_at is null and not m.is_test)));
end $function$;

/* ── 驗證（單一 SELECT）──
   ④ 是正對照：拿一份假的檢查結果（一項要處理、一項留意、一項正常、一項停用）跑同一段數法，
      要數出 1／1、第一項是「要處理」那一項 —— 不然今天兩頁都正常（0／0），數法寫錯也看不出來 */
select
  case when (select count(*) from pg_proc where proname = 'admin_home_tx' and pronamespace = 'public'::regnamespace) = 1
       then '✅' else '🔴' end || ' ① 只有一個版本' || E'\n' ||
  case when pg_get_functiondef('public.admin_home_tx'::regproc) ~ '_health_checks\(\)' and pg_get_functiondef('public.admin_home_tx'::regproc) ~ '_integration_checks\(\)'
       then '✅' else '🔴' end || ' ② 讀健康檢查與串接服務那兩支' || E'\n' ||
  case when has_function_privilege('authenticated', 'public.admin_home_tx(uuid, text)', 'execute')
       then '✅' else '🔴' end || ' ③ 後台照舊叫得動' || E'\n' ||
  (select case when count(*) filter (where i->>'status' = 'bad') = 1 and count(*) filter (where i->>'status' = 'warn') = 1
                and (array_agg(i->>'title' order by (i->>'status') = 'warn') filter (where i->>'status' in ('bad', 'warn')))[1] = '要處理那一項'
               then '✅' else '🔴' end || ' ④ 正對照：假資料數出 1 項要處理、1 項留意，第一項是要處理那一項'
     from jsonb_array_elements('[{"status":"warn","title":"留意那一項"},{"status":"ok","title":"正常"},{"status":"bad","title":"要處理那一項"},{"status":"off","title":"停用"}]'::jsonb) i) || E'\n' ||
  (select '✅ ⑤ 現在：健康檢查 要處理 ' || count(*) filter (where i->>'status' = 'bad') || '、留意 ' || count(*) filter (where i->>'status' = 'warn')
     from jsonb_array_elements(public._health_checks() -> 'items') i) || '；' ||
  (select '串接服務 要處理 ' || count(*) filter (where i->>'status' = 'bad') || '、留意 ' || count(*) filter (where i->>'status' = 'warn')
     from jsonb_array_elements(public._integration_checks() -> 'items') i)
  as "驗證";
