-- ════════════════════════════════════════════════════════════════════
-- 2026-12-06 A1（自由店）第二將：甫 與 ❤️❤️❤️ ® 對調位置（使用者在對話裡交代）
--
-- 場次 d7faa924-c4b1-4527-b31d-4c8e3ab9d06c，第二將 d3f07af2-349e-4c3b-9674-045cc82cb704
--   現在  seat_ring [3,2,1,4] ＝ 潁（起莊）→ 佳展 → 甫 → ❤️❤️❤️ ®
--   改成  seat_ring [3,2,4,1] ＝ 潁（起莊）→ 佳展 → ❤️❤️❤️ ® → 甫
-- 已經打了 3 局（22:37～22:42），平板的「重選位置」只能在第一局之前用，所以走 SQL。
--
-- · 只改 session_rounds.seat_ring（同 tbl_reorder_round_tx 的做法），起莊不變。
-- · 已打的 3 局是照「座位號＝人」記的（誰胡、誰放槍、積分），對調位置不會改到它們的分數。
-- · 只影響之後：現在佳展當莊，下一個當莊從 甫 換成 ❤️❤️❤️ ®。
-- · 擋牆：這一將還在打、順序還是 [3,2,1,4]、沒有等確認的局 —— 其中一個不成立就不改（驗證段會說）。
-- ════════════════════════════════════════════════════════════════════

update public.session_rounds
   set seat_ring = '{3,2,4,1}'::smallint[]
 where id = 'd3f07af2-349e-4c3b-9674-045cc82cb704'
   and status = 'playing'
   and seat_ring = '{3,2,1,4}'::smallint[]
   and not exists (select 1 from public.hands h where h.round_id = 'd3f07af2-349e-4c3b-9674-045cc82cb704' and h.status = 'pending');

-- 叫四台平板重新讀狀態（同重選位置那支）
select public._tbl_ping('d7faa924-c4b1-4527-b31d-4c8e3ab9d06c');

-- ── 驗證（單一 SELECT）──
select
  case when r.seat_ring = '{3,2,4,1}'::smallint[] then '✅ 已對調：潁 → 佳展 → ❤️❤️❤️ ® → 甫'
       else '🔴 沒有改到，現在是 ' || r.seat_ring::text || '（狀態 ' || r.status || '）' end as "① 順序",
  case when r.first_dealer_seat = 3 then '✅ 起莊仍是潁' else '🔴 起莊變了' end as "② 起莊",
  (select count(*) from public.hands h where h.round_id = r.id and h.status = 'confirmed')::text || ' 局，分數沒動' as "③ 已打的局",
  case when r.status = 'playing' then '✅ 這一將還在打' else '🔴 ' || r.status end as "④ 狀態"
  from public.session_rounds r
 where r.id = 'd3f07af2-349e-4c3b-9674-045cc82cb704';
