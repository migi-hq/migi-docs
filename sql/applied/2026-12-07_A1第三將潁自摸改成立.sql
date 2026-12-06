-- 🔴 這一份的結果是錯的，同日已由 2026-12-07_A1第三將還原成桌上實際的莊家.sql 更正 ——
--    桌上一直照補送當時的平板在打，排回 00:32 反而把莊家弄亂。
--    教訓：補送之後桌上已經照平板繼續打了，就不要改歷史順序；先問「桌上現在誰當莊」再決定。
-- ════════════════════════════════════════════════════════════════════
-- 2026-12-07 A1（自由店）第三將：潁 00:32 的自摸被取消、00:42 補送 ⇒ 把補送那一筆排回第 9 局，後面重算莊家與積分
-- （使用者在對話裡交代：「是潁補送的」。00:32 被取消的那一筆維持作廢，不動）
--
-- 場次 d7faa924-c4b1-4527-b31d-4c8e3ab9d06c，第三將 80ed4934-db09-4f3f-8a24-3ca1f804bc1d
--   座位：1 甫　2 佳展　3 潁　4 ❤️❤️❤️ ®　　這一將順序 [2,4,3,1]　底 50、每台 20、莊家 1 台＋連莊每次 2 台
--
--   實際打的順序 → 改成：
--   局  這一局                         莊家        積分（甫／佳展／潁／❤️）
--   9   潁自摸 1 台（00:42 補送那筆）   ❤️ 連 0     −70／−70／+230／−90    原本第 10 局、莊家 ❤️ 連 1：−70／−70／+270／−130
--   10  ❤️ 胡、潁放槍 0 台（00:35）     潁 連 0     0／0／−70／+70         原本第 9 局、莊家 ❤️；金額不變
--   11  ❤️ 胡、潁放槍 2 台（00:43）     甫 連 0     0／0／−90／+90         原本莊家潁：±110
--   12  ❤️ 門清一摸三 3 台（00:46）西風  佳展 連 0   −110／−130／−110／+350  原本南風、莊家甫：−130／−110／−110／+350
--   下一局：第 13 局，西風，莊家 ❤️❤️❤️ ®（改之前：第 13 局，南風，莊家佳展）
--   積分合計：甫 +20、佳展 −20、潁 −20、❤️ +20
--
-- · 莊家、局數、連莊、圈風都是從已確認的局算出來的（_tbl_round_state）；hands 上的 dealer_seat／renzhuang／wind
--   只是紀錄，這裡一起改成正確的值。
-- · 第 9、10 兩局互換局號：先把 00:35 那一局放到暫時的 100，避免「同一將局號不重複」撞在一起。
-- · 擋牆：這一將還是只到第 12 局、沒有等確認的局、四筆都還是現在的樣子 —— 不成立就一筆都不改
--   （不用 raise，硬規則 1.8），驗證段會說；那時請把驗證結果貼給我。
-- ════════════════════════════════════════════════════════════════════

do $$
declare v_ok boolean;
begin
  select
        exists (select 1 from public.hands where id = 'bb1a1cf7-94d7-45e3-952b-23f9fd93180c' and status = 'confirmed' and hand_no = 9  and dealer_seat = 4)
    and exists (select 1 from public.hands where id = '11c4421b-fcd7-4d3b-a194-46d52bb446e8' and status = 'confirmed' and hand_no = 10 and dealer_seat = 4)
    and exists (select 1 from public.hands where id = '8d01a7c6-2355-459d-83ed-250427efe98c' and status = 'confirmed' and hand_no = 11 and dealer_seat = 3)
    and exists (select 1 from public.hands where id = 'b6bed451-b4ee-4ea3-94cb-c2aa58559b99' and status = 'confirmed' and hand_no = 12 and dealer_seat = 1)
    and not exists (select 1 from public.hands x
                     where x.round_id = '80ed4934-db09-4f3f-8a24-3ca1f804bc1d'
                       and (x.hand_no >= 13 or x.status = 'pending'))
    into v_ok;

  if not v_ok then
    perform set_config('migi.a1fix', '🔴 一筆都沒改：又多記了局、有等確認的局，或資料跟寫這份時不一樣', true);
    return;
  end if;

  -- 00:35 ❤️ 胡（原第 9 局）先放暫時的局號
  update public.hands set hand_no = 100 where id = 'bb1a1cf7-94d7-45e3-952b-23f9fd93180c';

  -- 00:42 潁自摸（原第 10 局）→ 第 9 局：莊家 ❤️ 連 0 ⇒ 閒家各 70、莊家 90
  update public.hands
     set hand_no = 9, wind = 2, dealer_seat = 4, renzhuang = 0,
         score_delta = '{"1":-70,"2":-70,"3":230,"4":-90}', proposed_delta = '{"1":-70,"2":-70,"3":230,"4":-90}'
   where id = '11c4421b-fcd7-4d3b-a194-46d52bb446e8';

  -- 00:35 ❤️ 胡、潁放槍 0 台 → 第 10 局：莊家潁 ⇒ 50 + 莊家 1 台 = 70（金額不變）
  update public.hands
     set hand_no = 10, wind = 2, dealer_seat = 3, renzhuang = 0
   where id = 'bb1a1cf7-94d7-45e3-952b-23f9fd93180c';

  -- 00:43 ❤️ 胡、潁放槍 2 台 → 第 11 局：莊家甫（沒參與）⇒ 50 + 2×20 = 90
  update public.hands
     set wind = 2, dealer_seat = 1, renzhuang = 0,
         score_delta = '{"1":0,"2":0,"3":-90,"4":90}', proposed_delta = '{"1":0,"2":0,"3":-90,"4":90}'
   where id = '8d01a7c6-2355-459d-83ed-250427efe98c';

  -- 00:46 ❤️ 門清一摸三 3 台 → 第 12 局：西風、莊家佳展 ⇒ 閒家各 110、莊家 130
  update public.hands
     set wind = 3, dealer_seat = 2, renzhuang = 0,
         score_delta = '{"1":-110,"2":-130,"3":-110,"4":350}', proposed_delta = '{"1":-110,"2":-130,"3":-110,"4":350}'
   where id = 'b6bed451-b4ee-4ea3-94cb-c2aa58559b99';

  perform set_config('migi.a1fix', '✅ 四筆都改了', true);
end $$;

-- 叫四台平板重新讀狀態
select public._tbl_ping('d7faa924-c4b1-4527-b31d-4c8e3ab9d06c');

-- ── 驗證（單一 SELECT）──
select
  coalesce(nullif(current_setting('migi.a1fix', true), ''), '🔴 沒有訊息') as "① 執行",
  (select string_agg(h.hand_no || ' 局 ' || case h.result when 'tsumo' then '自摸' else '胡' end
                     || ' 莊' || h.dealer_seat || ' ' || h.score_delta::text, '　' order by h.hand_no)
     from public.hands h
    where h.round_id = '80ed4934-db09-4f3f-8a24-3ca1f804bc1d' and h.hand_no >= 9 and h.status = 'confirmed') as "② 第 9 局以後",
  (select case when s ->> 'dealer_seat' = '4' and s ->> 'hand_no' = '13' and s ->> 'renzhuang' = '0' and s ->> 'wind' = '3'
               then '✅ 下一局：第 13 局，西風，莊家 ❤️❤️❤️ ®'
               else '🔴 現在是 ' || s::text end
     from (select public._tbl_round_state('80ed4934-db09-4f3f-8a24-3ca1f804bc1d') s) z) as "③ 接下來",
  (select string_agg(m.display_name || ' ' || (b ->> sp.seat::text), '　' order by sp.seat)
     from public.session_players sp join public.members m on m.id = sp.member_id
     cross join (select public._tbl_balances('d7faa924-c4b1-4527-b31d-4c8e3ab9d06c') b) bb
    where sp.session_id = 'd7faa924-c4b1-4527-b31d-4c8e3ab9d06c' and sp.left_at is null) as "④ 目前積分（甫 +20、佳展 −20、潁 −20、❤️ +20）";
