-- ════════════════════════════════════════════════════════════════════
-- 2026-12-07 A1（自由店）第三將：還原成桌上實際打的莊家順序
-- 更正同日的 sql/applied/2026-12-07_A1第三將潁自摸改成立.sql —— 那一份把潁補送的自摸排回 00:32 的位置，
-- 但桌上一直是照「補送當時的平板」在打（使用者確認：第 12 局甫當莊、第 13 局西風佳展當莊、現在 ❤️ 當莊）。
-- ⇒ 潁補送那一下本來就把自摸補進去了，後面也已經照常在跑；是那份 SQL 把莊家弄亂。
--
-- 場次 d7faa924-c4b1-4527-b31d-4c8e3ab9d06c，第三將 80ed4934-db09-4f3f-8a24-3ca1f804bc1d
--   座位：1 甫　2 佳展　3 潁　4 ❤️❤️❤️ ®　　這一將順序 [2,4,3,1]　底 50、每台 20、莊家 1 台＋連莊每次 2 台
--
--   局  這一局                         莊家（桌上實際）  積分（甫／佳展／潁／❤️）
--   9   ❤️ 胡、潁放槍 0 台（00:35）     ❤️ 連 0          0／0／−70／+70              ← 還原
--   10  潁自摸 1 台（00:42 補送）       ❤️ 連 1          −70／−70／+270／−130        ← 還原
--   11  ❤️ 搶槓胡、潁放槍 2 台（00:43）  潁 連 0          0／0／−110／+110            ← 還原
--   12  ❤️ 門清一摸三 3 台（00:46）南風  甫 連 0          −130／−110／−110／+350      ← 還原
--   13  潁自摸 1 台（00:48）西風         佳展 連 0        −70／−90／+230／−70          ← 莊家由 ❤️ 改佳展
--   下一局：第 14 局，西風，莊家 ❤️❤️❤️ ®（跟桌上一致）
--   00:32 被取消的那一筆維持作廢。
--
-- · 擋牆：這一將還是只到第 13 局、沒有等確認的局、五筆都還是上一份改完的樣子 —— 不成立就一筆都不改
--   （不用 raise，硬規則 1.8），驗證段會說。
-- ════════════════════════════════════════════════════════════════════

do $$
declare v_ok boolean;
begin
  select
        exists (select 1 from public.hands where id = '11c4421b-fcd7-4d3b-a194-46d52bb446e8' and status = 'confirmed' and hand_no = 9  and dealer_seat = 4)
    and exists (select 1 from public.hands where id = 'bb1a1cf7-94d7-45e3-952b-23f9fd93180c' and status = 'confirmed' and hand_no = 10 and dealer_seat = 3)
    and exists (select 1 from public.hands where id = '8d01a7c6-2355-459d-83ed-250427efe98c' and status = 'confirmed' and hand_no = 11 and dealer_seat = 1)
    and exists (select 1 from public.hands where id = 'b6bed451-b4ee-4ea3-94cb-c2aa58559b99' and status = 'confirmed' and hand_no = 12 and dealer_seat = 2)
    and exists (select 1 from public.hands where id = 'cbe9ca06-ad82-4c52-80ea-ad84c9980111' and status = 'confirmed' and hand_no = 13 and dealer_seat = 4)
    and not exists (select 1 from public.hands x
                     where x.round_id = '80ed4934-db09-4f3f-8a24-3ca1f804bc1d'
                       and (x.hand_no >= 14 or x.status = 'pending'))
    into v_ok;

  if not v_ok then
    perform set_config('migi.a1fix2', '🔴 一筆都沒改：又多記了局、有等確認的局，或資料跟寫這份時不一樣', true);
    return;
  end if;

  -- 互換第 9、10 局：00:42 補送的自摸先放暫時局號
  update public.hands set hand_no = 100 where id = '11c4421b-fcd7-4d3b-a194-46d52bb446e8';

  -- 第 9 局：00:35 ❤️ 胡、潁放槍 0 台，莊家 ❤️ 連 0 ⇒ 50 + 莊家 1 台 = 70
  update public.hands
     set hand_no = 9, wind = 2, dealer_seat = 4, renzhuang = 0
   where id = 'bb1a1cf7-94d7-45e3-952b-23f9fd93180c';

  -- 第 10 局：00:42 潁自摸 1 台，莊家 ❤️ 連 1 ⇒ 閒家各 70、莊家 50 + 20×(1＋1＋2) = 130
  update public.hands
     set hand_no = 10, wind = 2, dealer_seat = 4, renzhuang = 1,
         score_delta = '{"1":-70,"2":-70,"3":270,"4":-130}', proposed_delta = '{"1":-70,"2":-70,"3":270,"4":-130}'
   where id = '11c4421b-fcd7-4d3b-a194-46d52bb446e8';

  -- 第 11 局：00:43 ❤️ 搶槓胡、潁放槍 2 台，莊家潁 ⇒ 50 + 20×(2＋1) = 110
  update public.hands
     set wind = 2, dealer_seat = 3, renzhuang = 0,
         score_delta = '{"1":0,"2":0,"3":-110,"4":110}', proposed_delta = '{"1":0,"2":0,"3":-110,"4":110}'
   where id = '8d01a7c6-2355-459d-83ed-250427efe98c';

  -- 第 12 局：00:46 ❤️ 門清一摸三 3 台，南風、莊家甫 ⇒ 閒家各 110、莊家 130
  update public.hands
     set wind = 2, dealer_seat = 1, renzhuang = 0,
         score_delta = '{"1":-130,"2":-110,"3":-110,"4":350}', proposed_delta = '{"1":-130,"2":-110,"3":-110,"4":350}'
   where id = 'b6bed451-b4ee-4ea3-94cb-c2aa58559b99';

  -- 第 13 局：00:48 潁自摸 1 台，西風、莊家佳展 ⇒ 閒家各 70、莊家 90
  update public.hands
     set wind = 3, dealer_seat = 2, renzhuang = 0,
         score_delta = '{"1":-70,"2":-90,"3":230,"4":-70}', proposed_delta = '{"1":-70,"2":-90,"3":230,"4":-70}'
   where id = 'cbe9ca06-ad82-4c52-80ea-ad84c9980111';

  perform set_config('migi.a1fix2', '✅ 五筆都改了', true);
end $$;

-- 叫四台平板重新讀狀態
select public._tbl_ping('d7faa924-c4b1-4527-b31d-4c8e3ab9d06c');

-- ── 驗證（單一 SELECT）──
select
  coalesce(nullif(current_setting('migi.a1fix2', true), ''), '🔴 沒有訊息') as "① 執行",
  (select string_agg(h.hand_no || ' 局 莊' || h.dealer_seat || ' ' || h.score_delta::text, '　' order by h.hand_no)
     from public.hands h
    where h.round_id = '80ed4934-db09-4f3f-8a24-3ca1f804bc1d' and h.hand_no >= 9 and h.status = 'confirmed') as "② 第 9 局以後",
  (select case when s ->> 'dealer_seat' = '4' and s ->> 'hand_no' = '14' and s ->> 'renzhuang' = '0' and s ->> 'wind' = '3'
               then '✅ 下一局：第 14 局，西風，莊家 ❤️❤️❤️ ®'
               else '🔴 現在是 ' || s::text end
     from (select public._tbl_round_state('80ed4934-db09-4f3f-8a24-3ca1f804bc1d') s) z) as "③ 接下來",
  (select string_agg(m.display_name || ' ' || (b ->> sp.seat::text), '　' order by sp.seat)
     from public.session_players sp join public.members m on m.id = sp.member_id
     cross join (select public._tbl_balances('d7faa924-c4b1-4527-b31d-4c8e3ab9d06c') b) bb
    where sp.session_id = 'd7faa924-c4b1-4527-b31d-4c8e3ab9d06c' and sp.left_at is null) as "④ 目前積分（應為 甫 3090　佳展 1110　潁 1320　❤️ 2480）";
