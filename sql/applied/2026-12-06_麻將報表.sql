/* ============================================================
   麻將報表七份（2026-12-06，使用者：「側邊欄要新增麻將相關報表，參考世界級競賽系統」→ 預覽看完「都做」）
   📄 預覽：https://claude.ai/artifact/5efq6Y3Mj2PgjhPKVfWZvn
   參考：日本職業麻將聯賽（M.League）與天鳳的公開數據項目，換成台灣麻將

     ① 牌型統計     每個牌型出現幾局、佔有選牌型的胡牌幾 %、那一局平均幾台（含從沒出現過的牌型）
     ② 胡牌結構     自摸／放槍胡／流局／包牌、平均台數、最大台、台數分布、每將幾局
     ③ 選手數據榜   每人：局數、胡牌率、自摸佔胡牌、放槍率、平均台數；打滿 5 場才給平均順位／首位率／連對率
     ④ 莊家與連莊   莊家對閒家的胡牌率、放槍率；連莊分布
     ⑤ 座位與公平性 以起莊的人為東，四個位置的平均順位、首位率、胡牌率、每將平均積分
     ⑥ 對局節奏     每局、每將幾分鐘，按確認要等幾秒，每一桌
     ⑦ 紀錄榜       單局最大台、最長連莊（同一段只算一次）、單場最多積分

   定義跟會員 App 同一套（不另外寫一份）：
     · 一局 ＝ 已入帳的胡、自摸、流局、包牌（咔啦碰與分紅不是一局）—— 同 _member_hand_counts
     · 一局幾台 ＝ _hand_tai_total（唯一一份）
     · 規定局數 ＝ _hand_min_count()（30）；名次要打滿 5 場 —— 同 _member_stats_core 的 v_min_games
   範圍：開打日（營業日，06:00 換日）在期間內的場次；不含好友練習賽、虛擬門市；**有測試帳號的場次整場排除**
   ============================================================ */

create or replace function public._mahjong_report_core(p_org uuid, p_from date, p_to date, p_store uuid)
returns jsonb
language plpgsql security definer
set search_path to 'public'
as $$
declare
  v_min_hands int := public._hand_min_count();
  v_min_games constant int := 5;   -- 同 _member_stats_core 的 v_min_games（成績頁的名次分布）
begin
  -- 範圍內的場次
  drop table if exists pg_temp._mj_s;
  create temp table _mj_s on commit drop as
  select s.id, s.table_id, s.store_id, s.started_at
    from table_sessions s join stores st on st.id = s.store_id
   where st.org_id = p_org and not coalesce(st.is_virtual, false) and (p_store is null or st.id = p_store)
     and s.deleted_at is null and s.status in ('open', 'completed') and coalesce(s.mode, '') <> 'friendly'
     and public._biz_date(s.started_at) between p_from and p_to
     and not exists (select 1 from session_players sp join members m on m.id = sp.member_id
                      where sp.session_id = s.id and m.is_test);

  -- 每一局（同 _member_hand_counts 的條件）
  drop table if exists pg_temp._mj_h;
  create temp table _mj_h on commit drop as
  select h.id, h.session_id, h.round_id, h.result, h.winner_seat, h.deal_in_seat, h.dealer_seat,
         coalesce(h.renzhuang, 0) as renzhuang, coalesce(h.patterns, '[]'::jsonb) as patterns,
         coalesce(h.manual_tai, false) as manual, h.created_at, h.confirmed_at,
         public._hand_tai_total(h.result, h.tai_pattern, h.patterns, h.winner_seat, h.deal_in_seat, h.dealer_seat, h.renzhuang) as tai,
         s.table_id
    from hands h join _mj_s s on s.id = h.session_id
   where h.status = 'confirmed' and h.result in ('tsumo', 'ron', 'draw', 'bao');

  -- 有名次、有座位的人（座位號在一場裡代表同一個人）
  drop table if exists pg_temp._mj_p;
  create temp table _mj_p on commit drop as
  select sp.member_id, sp.session_id, sp.seat, sp.finish_rank, sp.final_score
    from session_players sp join _mj_s s on s.id = sp.session_id join members m on m.id = sp.member_id
   where sp.finish_rank is not null and sp.seat is not null and not m.is_bot;

  -- 每一局花了幾分鐘：跟同一場上一局入帳的間隔
  drop table if exists pg_temp._mj_g;
  create temp table _mj_g on commit drop as
  select table_id, extract(epoch from (confirmed_at - lag(confirmed_at) over (partition by session_id order by confirmed_at))) / 60.0 as gap
    from _mj_h;

  return jsonb_build_object(
    'ok', true, 'from', p_from, 'to', p_to, 'min_hands', v_min_hands, 'min_games', v_min_games,
    'sessions', (select count(distinct session_id) from _mj_h),

    /* ② 胡牌結構 */
    'structure', (select jsonb_build_object(
        'hands', count(*), 'rounds', count(distinct round_id),
        'tsumo', count(*) filter (where result = 'tsumo'), 'ron', count(*) filter (where result = 'ron'),
        'draw', count(*) filter (where result = 'draw'), 'bao', count(*) filter (where result = 'bao'),
        'avg_tai', round(avg(tai) filter (where result in ('tsumo', 'ron')), 2),
        'max_tai', max(tai) filter (where result in ('tsumo', 'ron')))
      from _mj_h),
    'tai_dist', coalesce((select jsonb_agg(jsonb_build_object('k', k, 'n', n) order by o) from (
        select case when tai >= 16 then '16+' when tai >= 12 then '12–15' when tai >= 8 then '8–11' else tai::text end as k,
               min(tai) as o, count(*) as n
          from _mj_h where result in ('tsumo', 'ron') group by 1) z), '[]'::jsonb),

    /* ① 牌型統計：用數字鍵打台數的局沒有牌型，不在分母裡；從沒出現過的牌型也列（n = 0） */
    'patterns', jsonb_build_object(
        'wins', (select count(*) from _mj_h where result in ('tsumo', 'ron') and not manual),
        'no_pattern', (select count(*) from _mj_h where result in ('tsumo', 'ron') and not manual and jsonb_array_length(patterns) = 0),
        'manual', (select count(*) from _mj_h where result in ('tsumo', 'ron') and manual),
        'rows', coalesce((select jsonb_agg(jsonb_build_object('code', sp.code, 'label', sp.label, 'tai', sp.tai,
                                                              'n', coalesce(c.n, 0), 'avg_tai', c.avgt)
                                           order by coalesce(c.n, 0) desc, sp.sort)
            from scoring_patterns sp
            left join (select x ->> 'code' as code, count(*) as n, round(avg(h.tai), 1) as avgt
                         from _mj_h h cross join jsonb_array_elements(h.patterns) x
                        where h.result in ('tsumo', 'ron') and not h.manual group by 1) c on c.code = sp.code
           where sp.is_active or c.n > 0), '[]'::jsonb)),

    /* ③ 選手數據榜：打滿規定局數才上榜；全店平均以「每一局每個座位」算 */
    'overall', (select jsonb_build_object(
        'hu_rate', round(100.0 * count(*) filter (where result in ('tsumo', 'ron')) / nullif(count(*) * 4, 0), 1),
        'deal_in_rate', round(100.0 * count(*) filter (where result = 'ron') / nullif(count(*) * 4, 0), 1),
        'ts_share', round(100.0 * count(*) filter (where result = 'tsumo') / nullif(count(*) filter (where result in ('tsumo', 'ron')), 0), 1),
        'players', (select count(distinct member_id) from _mj_p))
      from _mj_h),
    'players', coalesce((select jsonb_agg(x order by x.hu_rate desc nulls last, x.hands desc) from (
        select a.member_id, m.display_name as name, a.hands, g.games,
               round(100.0 * a.hu / nullif(a.hands, 0), 1) as hu_rate,
               round(100.0 * a.ts / nullif(a.hu, 0), 1) as ts_share,
               round(100.0 * a.di / nullif(a.hands, 0), 1) as deal_in_rate,
               a.avg_tai, a.max_tai, a.max_renz,
               case when g.games >= v_min_games then g.avg_rank end as avg_rank,
               case when g.games >= v_min_games then round(100.0 * g.top / g.games, 1) end as top_rate,
               case when g.games >= v_min_games then round(100.0 * g.top2 / g.games, 1) end as top2_rate
          from (select p.member_id, count(*) as hands,
                       count(*) filter (where h.winner_seat = p.seat and h.result in ('tsumo', 'ron')) as hu,
                       count(*) filter (where h.winner_seat = p.seat and h.result = 'tsumo') as ts,
                       count(*) filter (where h.deal_in_seat = p.seat and h.result = 'ron') as di,
                       round(avg(h.tai) filter (where h.winner_seat = p.seat and h.result in ('tsumo', 'ron')), 2) as avg_tai,
                       max(h.tai) filter (where h.winner_seat = p.seat and h.result in ('tsumo', 'ron')) as max_tai,
                       max(h.renzhuang) filter (where h.dealer_seat = p.seat) as max_renz
                  from _mj_p p join _mj_h h on h.session_id = p.session_id
                 group by 1) a
          join (select member_id, count(*) as games, round(avg(finish_rank), 2) as avg_rank,
                       count(*) filter (where finish_rank = 1) as top, count(*) filter (where finish_rank <= 2) as top2
                  from _mj_p group by 1) g using (member_id)
          join members m on m.id = a.member_id
         where a.hands >= v_min_hands) x), '[]'::jsonb),

    /* ④ 莊家與連莊：閒家是三家平均 */
    'dealer', (select jsonb_build_object(
        'hands', count(*),
        'dealer_win', round(100.0 * count(*) filter (where result in ('tsumo', 'ron') and winner_seat = dealer_seat) / nullif(count(*), 0), 1),
        'other_win', round(100.0 * count(*) filter (where result in ('tsumo', 'ron') and winner_seat <> dealer_seat) / nullif(count(*) * 3, 0), 1),
        'dealer_dealin', round(100.0 * count(*) filter (where result = 'ron' and deal_in_seat = dealer_seat) / nullif(count(*), 0), 1),
        'other_dealin', round(100.0 * count(*) filter (where result = 'ron' and deal_in_seat <> dealer_seat) / nullif(count(*) * 3, 0), 1),
        'with_renz', count(*) filter (where renzhuang > 0))
      from _mj_h),
    'renz_dist', coalesce((select jsonb_agg(jsonb_build_object('k', renzhuang, 'n', n) order by renzhuang)
        from (select renzhuang, count(*) as n from _mj_h group by 1) z), '[]'::jsonb),

    /* ⑤ 座位與公平性：每一將（打完、四人位置齊）以起莊的人為東；積分算那一將所有入帳（含咔啦碰、分紅） */
    'seats', (with rr as (
        select r.id, r.seat_ring, r.first_dealer_seat
          from session_rounds r join _mj_s s on s.id = r.session_id
         where r.status = 'finished' and array_length(r.seat_ring, 1) = 4 and r.first_dealer_seat = any(r.seat_ring)
      ), sc as (
        select rr.id as rid, x.seat,
               (array_position(rr.seat_ring, x.seat) - array_position(rr.seat_ring, rr.first_dealer_seat) + 4) % 4 as pos,
               coalesce((select sum((h.score_delta ->> x.seat::text)::int) from hands h
                          where h.round_id = rr.id and h.status = 'confirmed'), 0) as pts,
               (select count(*) from _mj_h h where h.round_id = rr.id and h.result in ('tsumo', 'ron') and h.winner_seat = x.seat) as wins,
               (select count(*) from _mj_h h where h.round_id = rr.id) as hands
          from rr cross join unnest(rr.seat_ring) as x(seat)
      ), rk as (select sc.*, rank() over (partition by rid order by pts desc) as rnk from sc)
      select jsonb_build_object(
        'rounds', (select count(distinct rid) from rk),
        'by_pos', coalesce((select jsonb_agg(jsonb_build_object('pos', pos, 'avg_rank', ar, 'top', tp, 'hu', hu, 'avg_pts', ap) order by pos)
            from (select pos, round(avg(rnk), 2) as ar, round(100.0 * count(*) filter (where rnk = 1) / count(*), 1) as tp,
                         round(100.0 * sum(wins) / nullif(sum(hands), 0), 1) as hu, round(avg(pts)) as ap
                    from rk group by pos) z), '[]'::jsonb))),

    /* ⑥ 對局節奏：一局的時間超過 30 分鐘（中間休息）或不到 20 秒（補登）不算 */
    'pace', jsonb_build_object(
        'hand_min', (select round(percentile_cont(0.5) within group (order by gap)::numeric, 1) from _mj_g where gap between 0.3 and 30),
        'round_min', (select round(percentile_cont(0.5) within group (order by extract(epoch from (r.finished_at - r.started_at)) / 60.0)::numeric)
                        from session_rounds r join _mj_s s on s.id = r.session_id
                       where r.status = 'finished' and r.finished_at > r.started_at),
        'hands_per_round', (select round(count(*)::numeric / nullif(count(distinct round_id), 0), 1) from _mj_h),
        'confirm_med_s', (select round(percentile_cont(0.5) within group (order by extract(epoch from (confirmed_at - created_at)))::numeric)
                            from _mj_h where confirmed_at > created_at),
        'confirm_p90_s', (select round(percentile_cont(0.9) within group (order by extract(epoch from (confirmed_at - created_at)))::numeric)
                            from _mj_h where confirmed_at > created_at),
        'by_table', coalesce((select jsonb_agg(jsonb_build_object('label', t.label, 'store', st.code, 'n', z.n, 'med', z.med) order by z.med desc, t.label)
            from (select table_id, count(*) as n, round(percentile_cont(0.5) within group (order by gap)::numeric, 1) as med
                    from _mj_g where gap between 0.3 and 30 group by 1 having count(*) >= 30) z
            join tables t on t.id = z.table_id join stores st on st.id = t.store_id), '[]'::jsonb)),

    /* ⑦ 紀錄榜 */
    'records', jsonb_build_object(
        'top_tai', coalesce((select jsonb_agg(x) from (
            select h.tai, h.result, h.manual, public._biz_date(h.confirmed_at) as day, t.label as tbl, h.session_id,
                   (select m.display_name from session_players sp join members m on m.id = sp.member_id
                     where sp.session_id = h.session_id and sp.seat = h.winner_seat limit 1) as who,
                   (select string_agg(coalesce(p.label, e ->> 'code'), '、') from jsonb_array_elements(h.patterns) e
                      left join scoring_patterns p on p.code = e ->> 'code') as pats
              from _mj_h h left join tables t on t.id = h.table_id
             where h.result in ('tsumo', 'ron')
             order by h.tai desc, h.confirmed_at desc limit 5) x), '[]'::jsonb),
        -- 連莊同一段（同一將、同一位莊家）只算一次，取那一段最長的
        'top_renz', coalesce((select jsonb_agg(x) from (
            select z.renzhuang, public._biz_date(z.at) as day, t.label as tbl, z.session_id,
                   (select m.display_name from session_players sp join members m on m.id = sp.member_id
                     where sp.session_id = z.session_id and sp.seat = z.dealer_seat limit 1) as who
              from (select session_id, round_id, dealer_seat, max(renzhuang) as renzhuang, max(confirmed_at) as at, max(table_id::text)::uuid as table_id
                      from _mj_h where renzhuang > 0 group by 1, 2, 3) z
              left join tables t on t.id = z.table_id
             order by z.renzhuang desc, z.at desc limit 5) x), '[]'::jsonb),
        'top_score', coalesce((select jsonb_agg(x) from (
            select p.final_score, m.display_name as who, public._biz_date(s.started_at) as day, t.label as tbl, p.session_id
              from _mj_p p join _mj_s s on s.id = p.session_id join members m on m.id = p.member_id
              left join tables t on t.id = s.table_id
             where p.final_score is not null
             order by p.final_score desc, s.started_at desc limit 5) x), '[]'::jsonb)));
end $$;

revoke execute on function public._mahjong_report_core(uuid, date, date, uuid) from public, anon, authenticated;

create or replace function public.admin_mahjong_report_tx(p_from date default null, p_to date default null, p_store uuid default null)
returns jsonb
language plpgsql security definer
set search_path to 'public'
as $$
begin
  if not public.can('ops.read') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden', 'message', '只有總部看得到報表');
  end if;
  if p_from is null or p_to is null or p_from > p_to then
    return jsonb_build_object('ok', false, 'reason', 'bad_range', 'message', '請選期間（開始日期不能晚於結束日期）');
  end if;
  return public._mahjong_report_core(public.current_org_id(), p_from, p_to, p_store);
end $$;

revoke execute on function public.admin_mahjong_report_tx(date, date, uuid) from public, anon;
grant execute on function public.admin_mahjong_report_tx(date, date, uuid) to authenticated;

/* ── 驗證（單一 SELECT）────────────────────────────── */
with core as (
  select public._mahjong_report_core('11111111-1111-1111-1111-111111111111'::uuid, date '2026-01-01', public._biz_date(now()), null) as j
), direct as (   -- 對照：不經過函式、自己數一次「全部門市、不含好友練習賽與有測試帳號的場次」的局數
  select count(*) as n
    from hands h join table_sessions s on s.id = h.session_id join stores st on st.id = s.store_id
   where h.status = 'confirmed' and h.result in ('tsumo', 'ron', 'draw', 'bao')
     and s.deleted_at is null and s.status in ('open', 'completed') and coalesce(s.mode, '') <> 'friendly'
     and not coalesce(st.is_virtual, false) and st.org_id = '11111111-1111-1111-1111-111111111111'::uuid
     and public._biz_date(s.started_at) >= date '2026-01-01'
     and not exists (select 1 from session_players sp join members m on m.id = sp.member_id where sp.session_id = s.id and m.is_test)
)
select concat_ws(E'\n',
  case when (select count(*) from pg_proc where proname = 'admin_mahjong_report_tx' and pronamespace = 'public'::regnamespace) = 1
        and has_function_privilege('authenticated', 'public.admin_mahjong_report_tx(date,date,uuid)', 'execute')
        and not has_function_privilege('anon', 'public.admin_mahjong_report_tx(date,date,uuid)', 'execute')
       then '✅ ① admin_mahjong_report_tx 一個版本、登入的人叫得動、anon 叫不動' else '🔴 ① 版本或授權不對' end,
  case when not has_function_privilege('authenticated', 'public._mahjong_report_core(uuid,date,date,uuid)', 'execute')
        and not has_function_privilege('anon', 'public._mahjong_report_core(uuid,date,date,uuid)', 'execute')
       then '✅ ② _mahjong_report_core 前端叫不到' else '🔴 ② _mahjong_report_core 前端叫得到' end,
  (select case when (j -> 'structure' ->> 'hands')::int = (select n from direct) and (select n from direct) > 0
               then '✅ ③ 局數跟自己數的一樣：' || (j -> 'structure' ->> 'hands') || ' 局（' || (j ->> 'sessions') || ' 場）'
               else '🔴 ③ 局數對不上：函式 ' || coalesce(j -> 'structure' ->> 'hands', 'null') || '，自己數 ' || (select n from direct) end from core),
  -- ⚠ 不可以寫成 where 條件：條件不成立時這一格會整格消失（concat_ws 跳過 null），看起來像全過
  (select case when jsonb_array_length(j -> 'players') > 0 and coalesce((j -> 'seats' ->> 'rounds')::int, 0) > 0
                    and jsonb_array_length(j -> 'records' -> 'top_tai') > 0 then '✅' else '🔴' end
          || ' ④ 七份都有東西：牌型 ' || jsonb_array_length(j -> 'patterns' -> 'rows') || ' 種、上榜 ' || jsonb_array_length(j -> 'players') || ' 人、'
          || coalesce(j -> 'seats' ->> 'rounds', '0') || ' 將、每局 ' || coalesce(j -> 'pace' ->> 'hand_min', '—') || ' 分、最大台 '
          || coalesce(j -> 'structure' ->> 'max_tai', '—') || '、紀錄 ' || jsonb_array_length(j -> 'records' -> 'top_tai') || ' 筆'
     from core),
  case when public.admin_mahjong_report_tx(date '2026-01-01', date '2026-12-31', null) ->> 'reason' = 'forbidden'
       then '✅ ⑤ 沒有總部權限的身分被擋下' else '🔴 ⑤ 沒有權限也拿得到' end
) as "驗證";
