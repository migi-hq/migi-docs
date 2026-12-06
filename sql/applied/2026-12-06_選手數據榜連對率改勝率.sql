-- ════════════════════════════════════════════════════════════════════
-- 2026-12-06 選手數據榜：連對率 → 勝率
--
-- 使用者：「台麻前二率沒有意義，有其他指標嗎」
--   連對率（第 1、2 名的比例）是日麻的指標 —— 日麻有順位馬，第二名也拿分；
--   台麻看的是桌上積分，第二名照樣可能是負的。
-- ⇒ 換成「勝率」＝ 桌上積分為正的場數 ÷ 有計分的場數，**跟會員 App 成績頁的平均勝率同一個定義**
--   （_member_stats_core：final_score > 0 算勝、0 是平不算勝、純娛樂 final_score 是 null 不進分母），
--   打滿 5 場才給（同成績頁的門檻）。
--
-- 只改 _mahjong_report_core 的「③ 選手數據榜」兩行，其餘逐字照線上版（pg_get_functiondef 12-06 撈的）。
-- CREATE OR REPLACE、簽名不變 ⇒ 授權不變（這支前端叫不到，只給 admin_mahjong_report_tx 用）。
-- ⚠ 前端 migi-admin 讀新的鍵 win_rate；這份先跑，前端再推（反過來那一欄會暫時是「—」）。
-- ════════════════════════════════════════════════════════════════════

create or replace function public._mahjong_report_core(p_org uuid, p_from date, p_to date, p_store uuid)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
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

    /* ③ 選手數據榜：打滿規定局數才上榜；全店平均以「每一局每個座位」算
       勝率 ＝ 桌上積分為正的場數 ÷ 有計分的場數（同 _member_stats_core；純娛樂 final_score 是 null 不進分母） */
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
               case when g.scored >= v_min_games then round(100.0 * g.wins / g.scored, 1) end as win_rate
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
                       count(*) filter (where finish_rank = 1) as top,
                       count(final_score) as scored, count(*) filter (where final_score > 0) as wins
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
end $function$;

-- ── 驗證（單一 SELECT；問的是「實際回傳長什麼樣」，不是掃函式全文 —— 硬規則 3.5）──
with r as (
  select public._mahjong_report_core(
           (select org_id from stores where code = 'S01' and not coalesce(is_virtual, false) limit 1),
           date '2026-09-25', ((now() at time zone 'Asia/Taipei') - interval '6 hours')::date, null) as j
), pl as (select x from r, jsonb_array_elements(r.j -> 'players') x)
select
  case when (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname = '_mahjong_report_core') = 1
       then '✅' else '🔴' end || ' ① 只有一個版本' as "①",
  case when (select count(*) from pl) > 0 and (select bool_and(x ? 'win_rate') from pl)
       then '✅ ② 每位上榜的人都有勝率（' || (select count(*) from pl) || ' 人）' else '🔴 ② 沒有勝率這個鍵' end as "②",
  case when (select bool_or(x ? 'top2_rate') from pl) then '🔴 ③ 舊的連對率還在' else '✅ ③ 連對率拿掉了' end as "③",
  -- 正對照：要真的有人拿到數字（全部是 null 的話 ② 照樣會過）
  case when (select count(*) from pl where (x ->> 'win_rate') is not null) > 0
        and (select bool_and((x ->> 'win_rate')::numeric between 0 and 100) from pl where (x ->> 'win_rate') is not null)
       then '✅ ④ 有 ' || (select count(*) from pl where (x ->> 'win_rate') is not null) || ' 人有勝率，最高 '
            || (select max((x ->> 'win_rate')::numeric) from pl) || '%'
       else '🔴 ④ 沒有人有勝率數字' end as "④",
  case when has_function_privilege('authenticated', 'public._mahjong_report_core(uuid,date,date,uuid)', 'execute')
         or has_function_privilege('anon', 'public._mahjong_report_core(uuid,date,date,uuid)', 'execute')
       then '🔴 ⑤ 前端叫得到內部函式' else '✅ ⑤ 前端照樣叫不到' end as "⑤";
