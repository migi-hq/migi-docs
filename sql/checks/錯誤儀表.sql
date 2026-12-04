/* ============================================================
   錯誤儀表 —— **每次 session 開始跑一次**
   2026-08-28 建立 · 唯讀 · 可重複執行，不是 migration

   ⚠ 檔名刻意沒有日期：它不是「某一天的查證紀錄」，是**常駐工具**。

   ── 為什麼存在 ──────────────────────────────────────
   埋點的寫入端做好了（migi-web 從 2026-07、POS 從 2026-08-26），
   但**讀取端是零** —— 錯誤一直在累積而沒有人打開來看。

   🔴 2026-08-28 第一次打開，50 筆 `app_error` 裡找到一個**還活著的結構問題**：
     `(t.players || []).map is not a function` ×5 ——
     後端三支 RPC 用同一個 key 名 `players` 表達兩種形狀
     （`list_match_queues_tx` 回數字、另外兩支回陣列），
     而 `|| []` 擋不住「是數字」這種真值。
   → **那 50 筆躺了一個多月沒有人看過。** 這支就是為了不要再發生。

   ── 為什麼是「session 開始跑」而不是排程 ────────────
   排程要有人看告警，而那個人不存在（硬規則 5.5）。
   CLAUDE.md 每次 session 都會載入 —— **把它寫進 CLAUDE.md 就是機制本身**，
   不是靠記性。⚠ 這跟硬規則 1.6／1.7 是同一個想法：
   把檢查綁在一個「一定會發生的動作」上。

   ── 讀法 ────────────────────────────────────────────
   · ①② 是**新東西**（近 7 天）—— 有東西就要看
   · ③④ 是全期統計 —— 用來判斷「這是新問題還是老朋友」
   · ⑤ 是資料品質，不是錯誤

   ── 🔴 2026-09-04：①③ 開始過濾「開發期的 HMR 噪音」──────────
   `npm run dev` 連的是正式資料庫（硬規則 11.6），而改程式時 HMR
   會產生一堆暫態錯誤（`X is not defined`、
   `Cannot access 'y' before initialization`）——
   **那是編輯過程不是產品問題。**
   🔴 實測：近 30 天 88 筆錯誤裡 **74 筆是這種**，也就是唯一的監控面
     有 84% 是雜訊，而真的問題被埋在裡面。
   ✅ **寫入端已經擋掉**（`migi-web/main.jsx`＋`ErrorBoundary.jsx`、
     `migi-pos/lib/analytics.js`＋`main.jsx` 都加了 `import.meta.env.DEV` 守衛）。
   🔴 **但歷史那 80 筆改不掉** —— `trg_app_events_no_mutate`
     連 UPDATE 與 DELETE 都擋。所以 ①③ 要在讀取端過濾。
   ⚠ 過濾條件只認**這一族的訊息形狀**，不是「所有含 not defined 的」——
     真的產品錯誤也可能長這樣（例如漏了 import 就上線）。
     🎯 判準：`is not defined` / `before initial` 這兩個字串在**正式版**
       幾乎不可能出現（build 會先擋下來，硬規則 11），所以拿它們當標記
       是安全的。要是哪天真的漏了一個上線，那也**應該**被當成噪音濾掉之後
       靠 ② 的事件量與客訴發現 —— 不要為了這個把 84% 的雜訊放回來。

   ── 📌 一個教訓（2026-09-04）───────────────────────────
   我當天沒跑這一支，而是**隨手改了一份查詢** —— 那份只讀
   `props->>'msg'`，於是 60 筆用 `props->>'message'` 的完全沒被算到，
   我因此以為「儀表有 bug」。**儀表本來就 `coalesce` 兩個鍵（見 ① 第 40 行）。**
   🎯 **有現成工具就跑現成的。** 即興的查詢沒有人審過。
   （寫入端 2026-09-04 已統一成 `msg`，但歷史那 60 筆是 `message`
     且改不掉 —— 所以 `coalesce` 要一直留著。同 `wallet_txns.type`
     那個「歷史值凍結、只讀不寫」的做法。）
   ============================================================ */

select 序, 項目, 內容 from (

  /* ① 近 7 天的錯誤。空的是好事。 */
  select 1 as 序, '① 近 7 天的錯誤（空的是好事）' as 項目,
         coalesce((select string_agg(
                     to_char(mx,'MM-DD') || '　' || ev || '　' || knd ||
                     '　×' || n::text || '　' || msg, E'\n' order by mx desc)
                     from (
                       select event as ev,
                              coalesce(props->>'kind','(無)') as knd,
                              /* 🔴 `url` 一定要在這裡（2026-09-05 補）。
                                 在此之前 `kind='resource'` 的 26 筆全部顯示
                                 「**(無訊息)**」—— 而 `main.jsx:48` 明明有記 `url`，
                                 **是儀表沒去讀它**（同硬規則 3.5：先懷疑儀器）。
                                 ⚠ 那一格是這份儀表最糟的形狀：**反覆出現又無法解釋**，
                                   而那正好會訓練人忽略它。
                                 🎯 讀了 url 之後立刻可判讀：
                                   `static.line-scdn.net/liff/...` = LIFF SDK 的可選擴充（無害）
                                   `storage/.../member-avatars/...` = 頭像檔不存在
                                   `app.migi.tw/assets/...` = 舊版 hash，舊分頁還開著
                                 ⚠ **刻意不過濾那些已知無害的** —— 過濾掉的話，
                                   真的發生 LIFF CDN 中斷時它會變成看不見。 */
                              /* 2026-10-21 補 `detail`：簡訊送達失敗（sms_error）的內容寫在 detail，
                                 沒讀它的話 ① 只印「(無訊息)」，看不出是電信商退件 */
                              left(coalesce(props->>'message', props->>'msg',
                                            props->>'error', props->>'fn',
                                            props->>'url', props->>'detail', '(無訊息)'), 80) as msg,
                              count(*) as n, max(created_at) as mx
                         from app_events
                        /* 🔴 **用後綴比對，不要列清單**（2026-09-08 改）。
                           原本寫死 `in ('app_error','pos_error')`，而
                           `migi-admin` 那天加了 `admin_error` ⇒ 它在儀表上
                           **完全看不見**，也就是「建了上報卻沒有人讀」。
                           ⚠ 三端的錯誤事件都以 `_error` 結尾，所以讓它變成
                             **結構性的**：第四端出現時不用有人記得回來加一格。
                           📌 同 `analytics.js` 用 `admin_` / `pos_` 前綴的理由。 */
                        where event like '%\_error' escape '\'
                          and created_at > now() - interval '7 days'
                          -- 🔴 濾掉開發期 HMR 噪音（見檔頭）。歷史那 80 筆改不掉。
                          and coalesce(props->>'msg', props->>'message', '')
                              !~* '(is not defined|before initial)'
                        group by 1,2,3
                        order by max(created_at) desc
                        limit 15) s),
                  '✅ 近 7 天沒有錯誤') as 內容

  union all
  /* ② 近 7 天有沒有事件進來。
        🔴 「零筆」不代表沒問題 —— 可能是**埋點自己壞了**。
          埋點是靜默的：`app_events` 有 CHECK（event 格式、props <= 8192），
          違反就插入失敗而那一筆直接消失。 */
  select 2, '② 近 7 天的事件量（零筆要懷疑埋點自己壞了）',
         coalesce((select string_agg(d || '　' || n::text || ' 筆', E'\n' order by d desc)
                     from (select to_char(created_at,'MM-DD') d, count(*) n
                             from app_events
                            where created_at > now() - interval '7 days'
                            group by 1) s),
                  '🔴 近 7 天一筆事件都沒有 —— 先確認埋點還活著')

  union all
  /* ③ 全期錯誤排行。用來分辨「新問題」與「已經修好的老朋友」。 */
  select 3, '③ 全期錯誤排行（前 10）',
         coalesce((select string_agg(
                     knd || '　×' || n::text || '　' ||
                     to_char(mn,'MM-DD') || '→' || to_char(mx,'MM-DD') || '　' || msg,
                     E'\n' order by n desc)
                     from (
                       select coalesce(props->>'kind','(無)') as knd,
                              -- ⚠ 同 ①：`url` 要讀，不然 resource 那類永遠是「(無訊息)」
                              left(coalesce(props->>'message', props->>'msg',
                                            props->>'error', props->>'url', props->>'detail', '(無訊息)'), 70) as msg,
                              count(*) as n,
                              min(created_at) as mn, max(created_at) as mx
                         from app_events
                        /* 🔴 **用後綴比對，不要列清單**（2026-09-08 改）。
                           原本寫死 `in ('app_error','pos_error')`，而
                           `migi-admin` 那天加了 `admin_error` ⇒ 它在儀表上
                           **完全看不見**，也就是「建了上報卻沒有人讀」。
                           ⚠ 三端的錯誤事件都以 `_error` 結尾，所以讓它變成
                             **結構性的**：第四端出現時不用有人記得回來加一格。
                           📌 同 `analytics.js` 用 `admin_` / `pos_` 前綴的理由。 */
                        where event like '%\_error' escape '\'
                          -- 同 ①：濾掉開發期 HMR 噪音
                          and coalesce(props->>'msg', props->>'message', '')
                              !~* '(is not defined|before initial)'
                        group by 1,2 order by count(*) desc limit 10) s),
                  '（沒有錯誤紀錄）')

  union all
  /* ④ POS 有沒有在用。
        ⚠ `pos_nav` 是「哪些功能有人用」唯一的入口（待辦 23）。
          它很少代表 POS 沒被實際操作，不代表埋點壞了。 */
  select 4, '④ POS 事件分佈（pos_nav 很少 = POS 還沒被真的用）',
         coalesce((select string_agg(event || ' ×' || n::text, '　' order by n desc)
                     from (select event, count(*) n from app_events
                            where event like 'pos%' group by event) s),
                  '（POS 還沒有任何事件）')

  union all
  /* ⑤ 測試資料有沒有混進營運數據。
        🔴 CLAUDE.md 記過：POS 的事件 member_id 一律是 null → is_test 恆為 false
          → 測試門市的操作會混進營運數據**且不報錯**。
          2026-08-26 已修（補門市與會員兩條推導路徑），
          但**修之前的歷史資料仍然標成 is_test=false**。
        ⚠ 所以做報表查 `v_real_app_events` 時，2026-08-26 之前的資料要另外排除。 */
  /* ⑥ baseline 有沒有過期。
        🔴 `sql/_baseline/` 是「某一天的完整結構」，**不會自動同步**。
          而 CLAUDE.md 記過：有人會直接在 Dashboard 改而不留檔
          （承重牆 `uq_members_line_user` 就是這樣來的）——
          那種變更**連 `applied/` 都沒有**，baseline 一過期就真的會漏。
        ⚠ 數字不一樣不代表壞掉，代表「該重跑
          `sql/checks/匯出完整結構baseline.sql` 了」。
        📌 更新 baseline 時，記得把下面這五個數字一起改。

        🔴 **⑥ 只數「有幾個」，數不到「權限變了」**（2026-08-29 發現）。
          收掉 12 支函式的 PUBLIC 執行權之後，表／函式／索引／policy
          **四個數字一個都沒動** —— 而那是一次真正的安全性變更。
          → 所以第 ⑦ 段數的是**授權**：明確授權 anon 的支數，
            以及「只靠 PUBLIC 進來」的支數（**那個應該永遠是 0**）。 */
  select 6, '⑥ 結構物件數 vs baseline（2026-12-04：表93 函式503 索引153 policy33；帶can 期望 21）',
         (select '表 ' || (select count(*)::text from pg_class c
                            join pg_namespace n on n.oid=c.relnamespace
                           where n.nspname='public' and c.relkind='r')
              || '　函式 ' || (select count(*)::text from pg_proc p
                              where p.pronamespace='public'::regnamespace and p.prokind='f')
              || '　索引 ' || (select count(*)::text from pg_index x
                              join pg_class t on t.oid=x.indrelid
                              join pg_namespace n on n.oid=t.relnamespace
                             where n.nspname='public'
                               and not exists (select 1 from pg_constraint con
                                                where con.conindid=x.indexrelid))
              || '　policy ' || (select count(*)::text from pg_policies
                                 where schemaname='public')
              /* 🔴 **policy 的「條數」抓不到「條件被改鬆了」**（同下面那段對授權的說明）。
                    2026-09-04 收緊 20 條 policy，四個數字**一個都沒動** ——
                    因為那是 drop + create 同名，數量不變。
                 → 所以這裡多數一個「帶 `can()` 的有幾條」：
                    3 條寫入（products／order_items／order_payments）
                    ＋ 17 條敏感讀取 = **20**
                    ＋ 1 條成就（member_achievements 的總部讀取，成就系統上線時加）= **21**（2026-10-05 更新）。
                 ⚠ 少了就是有人把權限判斷拿掉了，而**那不會有任何症狀** ——
                    症狀是「開了 JWT 之後會員讀得到全 org 的手機與消費明細」。
                 ⚠ 多了通常是新功能加了一條總部讀取：核對是哪一條、確定是刻意的，再把這裡的期望值改掉
                    （2026-10-05 就是這樣：期望值停在 20，⑥ 一直印紅，而那是儀表過期不是權限被拿掉）。 */
              || '　帶 can() ' || (select count(*)::text from pg_policies
                                   where schemaname='public' and coalesce(qual,'') like '%can(%')
              || case when (select count(*) from pg_policies
                             where schemaname='public' and coalesce(qual,'') like '%can(%') < 21
                      then E'\n  🔴 帶 can() 的 policy 少於 21 條 —— 有人把權限判斷拿掉了'
                      when (select count(*) from pg_policies
                             where schemaname='public' and coalesce(qual,'') like '%can(%') > 21
                      then E'\n  ⚠ 帶 can() 的 policy 多於 21 條 —— 新加的那一條核對過是刻意的，就把期望值改掉'
                      else '' end
              || case when (select count(*) from pg_class c
                             join pg_namespace n on n.oid=c.relnamespace
                            where n.nspname='public' and c.relkind='r') = 93
                       and (select count(*) from pg_proc p
                             where p.pronamespace='public'::regnamespace and p.prokind='f') = 503
                       and (select count(*) from pg_index x
                              join pg_class t on t.oid=x.indrelid
                              join pg_namespace n on n.oid=t.relnamespace
                             where n.nspname='public'
                               and not exists (select 1 from pg_constraint con
                                                where con.conindid=x.indexrelid)) = 153
                       and (select count(*) from pg_policies where schemaname='public') = 33
                      then E'\n  ✅ 與 baseline 相同'
                      else E'\n  ⚠ 與 baseline 不同 —— 重跑 sql/checks/匯出完整結構baseline.sql'
                 end)

  union all
  /* ⑦ 函式授權有沒有漂。
        🔴 **「anon 叫得動」有兩種來源，而它們的意思完全不同**（硬規則 2.6）：
          · **明確授權**  —— 有人決定要給前端叫的
          · **PUBLIC 繼承** —— 建函式時的預設值，**沒有人做過那個決定**
        `has_function_privilege` 分不出這兩種，所以這裡一律用 `aclexplode`。
        ⚠ 「只靠 PUBLIC」那個數字**應該永遠是 0** ——
          不是 0 就代表有人新建了函式而沒有明確決定它的授權範圍，
          **而新函式預設是 PUBLIC 可執行**（＝任何人叫得動）。 */
  /* 🔴 **2026-09-11：期望值從 129 改成 95，而那個減少是刻意的。**
        09-05～09-09 之間有 **41 處 `revoke execute … from anon`**，
        散在 15 個檔案裡（檔名就寫著「收掉 anon」／「pos 函式全面收掉 anon」／
        「營運函式收掉 anon」）。同一段時間函式從 169 增到 185。
     🎯 **所以這個數字的兩個方向意思完全不同**：
       · **變少** ＝ 有人收緊了 ⇒ 提醒一下就好
       · **變多** ＝ 有人把函式開放給前端 ⇒ 那是**要逐支確認的事**
     ⚠ 舊版寫 `<> 129` 一律警告 —— 而「收緊之後永遠紅」正是
       這個專案記過三次的病（永遠紅的檢查會訓練人忽略紅色）。 */
  /* 93 ＝ 10-05 baseline 89 ＋ 計分板 tbl_bonus_tx（10-09）＋ tbl_undo_draw_tx（10-10）＋ tbl_report_battery_tx（10-09）
          ＋ tbl_report_tx（10-11）—— 四支都是平板用憑證叫的，刻意給 anon
     99 ＝ 93 ＋ tbl_reorder_round_tx（10-11 重選位置）＋ tbl_phone_code_tx、tbl_phone_redeem_tx（10-13 手機計分）
          ＋ tbl_swap_code_tx、tbl_swap_redeem_tx（10-15 換人上桌）＋ tbl_reset_round_tx（10-16 回到第一局）
          —— 六支都是平板／手機用裝置憑證或配對碼叫的，刻意給 anon（⑰ 確認過都有身分檢查）
     🔴 2026-10-20 才補上：10-11 之後這一格**一直印「變多了」**，九天沒人對 —— 同 ⑳ 那四天
     100 ＝ 99 ＋ get_login_methods_tx（10-21 手機簡訊登入備援：登入頁還沒登入就要知道顯示哪幾種登入方式，只回三個開關）
     101 ＝ 100 ＋ tbl_my_send_mode_tx（10-30 選牌型頁記住這一場上次用哪一種送出；平板／手機用裝置憑證叫，身分由 _tbl_device 認）
     99  ＝ 101 − send_table_invite_tx − respond_table_invite_tx（10-30 配桌揪桌接上真的後端時刻意收回 anon，只留 authenticated；
          10-31 才對上 —— 收緊那天這一格印的是「比 baseline 少」） */
  select 7, '⑦ 函式授權 vs baseline（2026-10-31：明確 anon 99、只靠 PUBLIC 0）',
         (select '明確授權 anon ' || count(*) filter (where anon明確)::text
              || '　只靠 PUBLIC ' || count(*) filter (where public有 and not anon明確)::text
              || '　兩者都沒有 ' || count(*) filter (where not anon明確 and not public有)::text
              || case when count(*) filter (where public有 and not anon明確) > 0
                      then E'\n  🔴 有函式只靠 PUBLIC 進來 —— 那不是決定，是預設值。逐支確認要不要給 anon'
                      when count(*) filter (where anon明確) > 99
                      then E'\n  🔴 明確授權 anon 的支數**變多了** —— 有人把函式開放給前端，逐支確認'
                      when count(*) filter (where anon明確) < 99
                      then E'\n  ⚠ 比 baseline 少（有人收緊了，方向是對的）—— 重跑匯出把基準對上'
                      else E'\n  ✅ 與 baseline 相同' end
            from (select
                    exists (select 1 from aclexplode(coalesce(p.proacl,'{}')) a
                             where a.grantee = 'anon'::regrole::oid
                               and a.privilege_type = 'EXECUTE') as anon明確,
                    (p.proacl is null or exists (select 1 from aclexplode(p.proacl) a
                             where a.grantee = 0
                               and a.privilege_type = 'EXECUTE')) as public有
                   from pg_proc p
                  where p.pronamespace = 'public'::regnamespace and p.prokind = 'f') s)

  union all
  /* ⑧ 最近有沒有新會員。
        🔴 **這一段的存在是因為 2026-09-01 漏了一次**：
          創辦人 8/29 用 LIFF 註冊出一個全新帳號（`山劍八舞澤`），
          而 `analytics.js` 那份寫死的測試帳號清單不知道 ——
          他在 App 上的每一個動作都不算測試。
          🟢 當時零影響（`toGA4` 是 false），但那正是待辦 37 的形狀。

        🎯 **判準很簡單：真實客人還沒出現**（`orgs.live_from` 是 null）。
          所以**現在任何一個新會員，不是你在測試，就是第一個真客人** ——
          兩種都值得在 session 開頭看到一眼。
        ⚠ `is_test = false` 的新會員**不一定是錯的** ——
          上線之後那就是正常的。這一格是**提醒**不是告警。
        ⏳ 上線（設好 `live_from`）之後這一段就沒有意義了，那時可以拿掉。 */
  select 8, '⑧ 近 14 天的新會員（上線前：不是你在測試就是第一個真客人）',
         coalesce((select string_agg(
                     to_char(created_at,'MM-DD') || '　' || display_name ||
                     '　' || case when is_test then 'is_test ✅' else '🔴 is_test = false' end ||
                     case when line_user_id is not null then '　LINE ✅' else '' end,
                     E'\n' order by created_at desc)
                     from members
                    where deleted_at is null
                      and not is_bot      -- 電腦對手是系統帳號不是新會員（2026-11-11 建了三個：教練熊、廚師熊、商人熊）
                      and created_at > now() - interval '14 days'),
                  '✅ 近 14 天沒有新會員')

  union all
  /* ⑨ 上線清單還剩幾項。
        🔴 **這一段存在是因為「我會提醒你」不是一個機制。**
          CLAUDE.md 硬規則 1.6 記過「靠『記得更新』已經被證明行不通一次了」，
          硬規則 12 記過「排程要有人看告警，而那個人不存在」——
          兩條的解法都一樣：**綁在一個一定會發生的動作上**。
          而這份儀表就是那個動作（每次 session 開始跑）。

        🔴 更根本的問題：**「上線」沒有明確的觸發點。**
          你不會某天宣布「今天上線」—— 你會是**某天第一個真客人走進來**，
          而那一刻沒有任何東西會響。第 ⑧ 段就是在盯那件事。

        📄 完整說明在 `docs/09-環境流程/上線當天要設的東西.md`，
          這裡只印**還沒做的**與**查得到的**。
        ⚠ 有兩項 SQL 看不到（在前端與 LINE 後台），所以固定列出來提醒 ——
          **看不到不等於不用做**，那正是最容易漏的兩項。

        🔴 **但「固定列出來」有代價，而 2026-09-10 付了一次**：
          那兩項 09-05 就完成了，這裡卻印了五天的 ⏳。
          ⇒ **寫死的格子會過期，而且不會有人發現** ——
            同硬規則 1.6「靠『記得更新』已經被證明行不通」。
          → 所以那兩行現在**附上一行 curl**：讓下一個人能在五秒內
            自己確認，而不是相信一句話。 */
  select 9, '⑨ 上線清單（📄 docs/09-環境流程/上線當天要設的東西.md）',
         (select string_agg(項, E'\n') from (
            select 1 as ord, case when (select live_from from orgs where id='11111111-1111-1111-1111-111111111111'::uuid) is null
                   then '🔴 ① orgs.live_from 還沒設 —— 每一支 v_real_* 都回 0 列（設計上的空，不是 bug）'
                   else '✅ ① live_from = ' || (select live_from::date::text from orgs where id='11111111-1111-1111-1111-111111111111'::uuid) end as 項
            union all
            select 2, case when exists (select 1 from members where is_test and line_user_id is not null and deleted_at is null)
                   then '🟡 ② 自己人的 is_test 還是 true（' ||
                        (select count(*)::text from members where is_test and deleted_at is null) ||
                        ' 個）—— 🔴 跟 ① 是同一個動作的兩半'
                   else '✅ ② 綁了 LINE 的帳號都不是測試了（剩下 ' ||
                        (select count(*)::text from members where is_test and deleted_at is null) ||
                        ' 個測試帳號是測試01～04，維持測試）' end
            union all
            select 3, case when exists (select 1 from rank_seasons where now() >= starts_at and now() < ends_at)
                   then '✅ ③ 賽季涵蓋今天' else '🔴 ③ 今天不在任何賽季裡 —— 段位分不會結算' end
            union all
            /* 🎯 合併工具的截止點就是 ①（見 db-現況快照與上線清單 ⑥.5）。
                  ⚠ 跑之前先重跑 `2026-09-04_合併會員前的盤點.sql` ——
                    每加一張帶 member_id 的表，那份 SQL 就少搬一個欄位。 */
            /* ④ 會員合併 —— **刻意不上線，等觸發條件**（2026-09-04 決定）。
               🔴 **它不是「還沒做」，是「做好了放著」**：
                 實作在 `sql/_設計稿未落地/2026-09-04_會員合併.sql`，
                 觸發條件是「第一個不是自己人的會員出現」（第 ⑧ 段在盯）
                 或設 `live_from` 那天。
               ⚠ 今天用不到的理由很硬：**5 個會員裡只有 1 個綁了 LINE**
                 ⇒ 重複帳號的前提（兩個都走過 LINE 註冊）**不成立**。

               🎯 **但這一格仍然要留著，因為它在盯一個會漂的數字：**
                 那份實作**明寫要搬 25 個欄位**，而每加一張帶 `member_id`
                 的表就少搬一個 —— **不會報錯，只會把資料留在死帳號上**。
               📌 實證：CLAUDE.md 記「23 個外鍵」，2026-09-04 實查 **25** ——
                 差額全是同一週自己新建的 `season_standings` / `season_champions`，
                 而**沒有任何東西提醒過我**。 */
            /* 🔴 2026-10-10 改：原本「外鍵 ≠ 25 就紅」—— 封測一開始外鍵已經 40 個，那一格會永遠紅，
                  而永遠紅的格子會訓練人忽略紅色。合併稿本來就過期了，紅燈不會讓它變新。
               ✅ 改成資訊格：印目前的外鍵數 ＋ 一句提醒。
               📌 同日使用者拍板：觸發時機從「第一位真客人」延到「設 live_from（正式上線）那天」——
                  封測 5 人都綁 LINE ＋ 驗過手機、沒有重複；真的發生就寫一次性 SQL 處理。 */
            select 4, '⏸ ④ 會員合併：等設 live_from 那天再做（稿在 _設計稿未落地/，寫的是 25 個外鍵，現在 '
                      || (select count(*)::text from pg_constraint
                           where contype='f' and confrelid='public.members'::regclass)
                      || ' 個 —— 稿已過期，要用之前先重跑 checks/2026-09-04_合併會員前的盤點.sql）'
            union all
            select 5, case when exists (select 1 from staff where member_id is not null and deleted_at is null)
                   then '✅ ⑤ 有店員綁了會員（LINE 登入那條路）'
                   else '⏳ ⑤ 沒有任何 staff 綁會員 —— 店員登入還沒有人能登（待辦 20）' end
            union all
            /* 🔴 這兩項 SQL 查不到，但**看不到不等於不用做**。
               ⚠ 它們**不是檢查，是備忘** —— 沒有任何東西會讓它們自己變綠。

               🔴 **2026-09-10 更正：兩項在 2026-09-05 就都做完了，
                 而這兩行從那天起整整五天都還印著 ⏳。**
                 也就是每一次 session 開頭都會看到兩個假的待辦。
               🎯 **那正是這個專案記過三次的病**（硬規則 3.5 第三次、
                 3.6c、PENDING 那個 break-glass 帳號的紅字）：
                 **一個永遠不會變綠的格子，會訓練人略過整份儀表。**
                 ⚠ 而它比「沒有這一格」更糟：它讓人以為儀表在盯著。

               ✅ 查證方式（一行，不需要資料庫）：
               ```bash
               curl -s -o /dev/null -w "%{http_code}" https://migi.tw/privacy
               curl -s -o /dev/null -w "%{http_code}" -L https://line.me/R/ti/p/@254blful
               ```
               兩個都回 200 就是還活著。⚠ **下一個人請照著跑，不要相信這兩行字** ——
               它們跟 2026-09-05 之前那兩行一樣，只是有人打上去的。 */
            select 6, '✅ ⑥ LINE 官方帳號 @254blful（2026-09-05；⏳ 只剩圖文選單，見待辦 38）'
            union all
            select 7, '✅ ⑦ 隱私權政策與服務條款 migi.tw/privacy · /terms（App 已接，profile.jsx:498）'
            union all
            select 8, '⏳ ⑧ GA4/Meta 的 toGA4 還是 false —— ✅ 前置條件（待辦 37）已完成，隨時可開'
            order by ord) y)

  union all
  /* ⑩ 帳號救援這條路還活著嗎。
        🔴 **這一段在盯一個沒有症狀的單點依賴。**
        客人換了 LINE 帳號時，唯一的自助救援是
        `claim_member_by_phone_tx`，而它的擋牆是「**最近驗證過手機**」
        ⇒ **沒有簡訊能力，整條救援路就斷了**。

        ⚠ 斷掉的症狀是：**所有換了 LINE 的客人都救不回來，
          而且沒有人會發現** —— 除非有客人打電話來抱怨。
          簡訊商欠費、token 過期、帳戶停用，任何一個都會造成這件事。
        🎯 那正是硬規則 5.5 的形狀：需要有人維護的東西，
          要先確認「壞掉的時候有人會知道」。

        ⚠ **這是資訊格不是告警格**（同第 ⑧ 段）：
          上線前本來就沒什麼人在驗手機，回 0 是正常的。
          真正要看的是**送出與成功的落差** ——
          「發很多、成功很少」＝簡訊沒送到（而 Edge Function 那邊
          只會在 log 裡留一行，沒有人在看）。
        📌 `sent_at` 有值就是發出去了；`verified_at` 有值才是驗過。 */
  select 10, '⑩ 帳號救援（換 LINE 靠自助認領，而它需要簡訊）',
         (select '近 30 天：發出 ' || count(*) filter (where sent_at > now() - interval '30 days')
              || ' 筆　驗證成功 ' || count(*) filter (where verified_at is not null and sent_at > now() - interval '30 days')
              || E'\n  最後一次成功：'
              || coalesce(to_char(max(verified_at) at time zone 'Asia/Taipei', 'MM-DD HH24:MI'), '（從來沒有）')
              || '　累計 ' || count(*) || ' 筆'
              || case
                   when count(*) filter (where sent_at > now() - interval '30 days') = 0
                     then E'\n  ⚠ 近 30 天沒有人驗手機 —— 上線前正常，上線後要留意'
                   when count(*) filter (where verified_at is not null and sent_at > now() - interval '30 days') = 0
                     then E'\n  🔴 有發出但**一次都沒成功** —— 簡訊可能根本沒送到'
                   else '' end
            from phone_otps)

  union all
  /* ⑪ 會員 App 開機拿不拿得到 Supabase session。
        🔴 **這一格是待辦 14 收尾的通過條件，不是參考資訊。**

        2026-09-05 把 21 支會員 RPC 改成「必須有 JWT」，結果 App
        大面積停在讀取中，當天就回滾成相容模式（`coalesce`）。
        回滾檔自己寫下了原因：
        > 那份 SQL 的驗證段 8/8 全過，但驗的是「函式行為對不對」，
        > **不是「真實使用者拿不拿得到 session」** —— 兩件事。

        🎯 所以這一格把那個問不出來的問題變成一個數字。
          **`ext` 的 `no_login` 是正常的**（一般瀏覽器還沒登入 LINE，
          導去登入就解決）—— 真正的紅燈是
          **`nth >= 2` 還在失敗**：導過一次回來仍然沒有 session。

        ⚠ 回 0 筆**不等於通過** —— 也可能是根本沒有人開過 App
          （同第 ⑧ 段的邏輯）。所以這裡把「最後一次」也印出來。
        📌 埋點在 `migi-web/src/lib/line.js` 的 `probeSession()`，
          測試帳號照樣寫入（`track()` 只擋 GA4／Meta）。 */
  select 11, '⑪ 會員 App 拿到 session 了嗎（🔴 待辦 14 的通過條件）',
         coalesce((
           /* ⚠ 分兩層是**必要的**：`count(*)` 不能出現在 `group by` 的
              運算式裡（`group by 1` 會拿到含聚合的那一欄，直接 42803）。 */
           select string_agg(g.env || ' · ' || g.result
                    || case when g.result <> 'ok' and g.maxnth >= 2
                            then ' 🔴 導過登入還是失敗' else '' end
                    || '：' || g.n || ' 次', E'\n  ' order by g.n desc)
             from (
               select coalesce(e.props ->> 'env', '?')    as env,
                      coalesce(e.props ->> 'result', '?') as result,
                      max(coalesce((e.props ->> 'nth')::int, 1)) as maxnth,
                      count(*) as n
                 from app_events e
                where e.event = 'member_session'
                  and e.created_at > now() - interval '7 days'
                group by 1, 2
             ) g
         ), '（近 7 天沒有任何一筆 —— 可能是沒人開過 App，也可能是這版還沒部署）')
         || E'\n  最後一次：'
         || coalesce((select to_char(max(created_at) at time zone 'Asia/Taipei', 'MM-DD HH24:MI')
                        from app_events where event = 'member_session'), '（從來沒有）')
         /* 🔴 **判準看先後，不看「近 7 天有沒有失敗」**（2026-09-11 改）。
            那 5 筆 `whoami_failed` 是 09-09 的，當天 15:09 那一版就修好了，
            而「近 7 天全部 ok」的寫法會讓這一格**一路紅到 09-16** ——
            問題早就不存在，紅的只是時間窗口還沒滾過去。
            ⚠ 一個永遠紅的檢查會讓人學會忽略紅色（硬規則 3.5 那一族），
              而這一格正是待辦 14 的收尾條件，紅錯了代價很高。
          🎯 真正要問的是：**最後一次失敗之後，有沒有再失敗過。**
          ⚠ 「完全沒有樣本」要說成 ⚪ 不是 ✅ ——
            沒有人在 LINE 裡開過 App **不是通過**，是沒有資料。 */
         || E'\n  '
         || (with liff as (
               select max(created_at) filter (where props->>'result' = 'ok')  as ok_at,
                      max(created_at) filter (where props->>'result' <> 'ok') as bad_at,
                      count(*) filter (where props->>'result' = 'ok')         as ok_n
                 from app_events
                where event = 'member_session' and props->>'env' = 'liff')
             select case
               when ok_at is null and bad_at is null
                 then '⚪ 從來沒有人在 LINE 裡開過 App —— 不是通過，是沒有樣本'
               when bad_at is null
                 then '✅ liff 從來沒有失敗過（' || ok_n || ' 次全部 ok）'
               when ok_at is null or ok_at < bad_at
                 then '🔴 最後一次 liff 是**失敗**的（'
                      || to_char(bad_at at time zone 'Asia/Taipei','MM-DD HH24:MI')
                      || '）—— 這是活著的問題，不是歷史'
               else '✅ 最後一次失敗是 '
                    || to_char(bad_at at time zone 'Asia/Taipei','MM-DD HH24:MI')
                    || '，之後到 '
                    || to_char(ok_at at time zone 'Asia/Taipei','MM-DD HH24:MI')
                    || ' 都沒有再失敗過' end
             from liff)

  union all
  /* ⑬ 還有誰靠「退回」拿到資料（2026-09-11 加，待辦 14 的收尾判準）。
        🔴 **`member_id_src` 自己答不出這個問題** —— 它只有 `src`，
          而 `param` 6 筆到底是真實客人還是本機 dev，差別是天與地：
          前者代表退回還不能拿掉，後者代表已經可以。
        🎯 **答案在同一個 `_sid` 的 `member_session` 事件裡**（它有 host）。
          2026-09-11 實查：六筆 param **全部** 對應 `ext/no_login/local`。
        ⚠ 教訓：一個埋點答不出問題時，先問「有沒有別的事件在同一個 session 裡」，
          不要直接下「資料不足」的結論 —— 那會讓一件已經成立的事被當成待辦。
        📌 2026-09-11 起 `member_id_src` 自己也帶 host 了（`migi-web` 7384efd），
          所以新資料不必關聯；這一格仍然留著，因為**舊資料只能靠關聯**。 */
  select 13, '⑬ 誰靠退回拿到資料（param 且不是本機 ⇒ 退回還不能拿掉）',
         coalesce((
           select string_agg(g.k || '　' || g.n || ' 次', E'\n  ' order by g.k)
             from (
               select coalesce(s.props->>'src','?')
                      || ' · '
                      || coalesce(s.props->>'host',      -- 新資料自己有
                                  (select e.props->>'host' from app_events e
                                    where e.event='member_session'
                                      and e.props->>'_sid' = s.props->>'_sid'
                                    limit 1),            -- 舊資料靠同一次的登入探針
                                  '(不知道從哪打的)') as k,
                      count(*) as n
                 from app_events s
                where s.event = 'member_id_src'
                group by 1
             ) g), '（還沒有任何一筆 —— 可能是這版還沒部署，也可能是沒人開過 App）')
         || E'\n  '
         || case when (select count(*) from app_events s
                        where s.event='member_id_src'
                          and s.props->>'src' = 'param'
                          and coalesce(s.props->>'host',
                                (select e.props->>'host' from app_events e
                                  where e.event='member_session'
                                    and e.props->>'_sid' = s.props->>'_sid' limit 1),
                                '?') <> 'local') > 0
                 then '🔴 有非本機的 param —— **退回還不能拿掉**，逐筆看是誰'
                 else '✅ param 全部來自本機（等同歸零）⇒ 退回可以拿掉了' end

  union all
  /* ⑫ 報表用的檢視表有沒有漏欄位（2026-09-11 加，由 baseline 抓到）。
        🔴 `v_real_*` 是**報表唯一該查的東西**（直接查原表會把測試資料
          算進營運數據且不報錯），而它們的欄位是**寫死的清單** ——
          底層表加一欄不會跟著進去。
        ⚠ 症狀是零：查詢不報錯，只是那一欄不存在，
          而寫報表的人得到的結論是「這個系統沒有這筆資料」。
        📌 2026-09-11 第一次跑就抓到四支：`v_real_order_items` 缺 `spec`
          （而進銷存正要用它算「每項每天賣幾份」）、
          `v_real_session_players` 缺 `final_score`、
          `v_real_members` 缺 `rating`、`v_real_match_queues` 缺 `auto_seat`。
        ⚠ **改成 `select x.*` 也不會自動跟上** —— Postgres 建立當下就展開了。
          所以這一格不是提醒，它是這件事唯一會被發現的方式。 */
  select 12, '⑫ v_real_* 有沒有漏掉底層表的欄位（漏了不會報錯）',
         coalesce((
           select string_agg(z.vname || '：' || z.cols, E'\n  ' order by z.vname)
             from (
               select v.table_name as vname,
                      string_agg(distinct t.column_name, ' · ') as cols
                 from information_schema.columns v
                 join information_schema.columns t
                   on t.table_schema = 'public'
                  and t.table_name   = replace(v.table_name, 'v_real_', '')
                where v.table_schema = 'public'
                  and v.table_name like 'v\_real\_%'
                  and not exists (
                    select 1 from information_schema.columns v2
                     where v2.table_schema = 'public'
                       and v2.table_name  = v.table_name
                       and v2.column_name = t.column_name)
                group by v.table_name
             ) z),
           '✅ 12 支都沒有漏（底層表加欄位時這一格會自己變紅）')

  union all
  /* ⑭ Storage 用量與孤兒檔（2026-09-11 加，做團徽 bucket 時浮出來的）。
        🔴 **換頭像、換團徽、解散團、刪帳號，四種都會留下檔案，
          而沒有任何東西在收。** 頭像那支的註解自己寫著
          「交給日後的清理排程」，而那個排程不存在。

        🟢 今天零成本：三個 bucket 加起來 0 個檔案 —— 頭像那條路實測
          通過但正式站從來沒有人真的傳過照片。
        🎯 **打卡照片一上線就會變成真的成本**（那是第一個有量的：
          每個人每次來店一張，而且遠大於 512 KB）。

        ⚠ 判準刻意**不是「孤兒 > 0 就紅」** —— 換一次頭像就會留一個，
          那種檢查會永遠紅，而永遠紅的檢查會讓人學會忽略紅色
          （這個專案記過四次的症狀）。所以少量算正常累積。
        🆕 2026-11-14 `store-photos` 有寫入端了（管理後台「門市」頁）：沒有任何門市的 photos 指向它就算孤兒
          （縮圖 `.s.` 照樣算在原圖身上）。後台拿掉照片時會順手刪檔，刪不掉的才會留在這裡。 */
  select 14, '⑭ Storage 用量與孤兒檔（換一次就留一個，沒有人在收）',
         case when (select count(*) from storage.objects) = 0
           then '⚪ 三個 bucket 全空（0 個檔案）—— 孤兒清理今天零成本，不要先做'
           else (
             with f as (
               select o.bucket_id,
                      count(*) as n,
                      coalesce(sum((o.metadata->>'size')::bigint), 0) as bytes,
                      /* 🆕 2026-09-25 三個修正，少了任一個都會誤報孤兒：
                         · 縮圖 `x.s.webp` 算在原圖 `x.webp` 身上（去掉 .s 再比對）
                         · 隱藏中的會員，照片路徑在保險箱 member_hidden 裡
                         · 成就徽章 bucket：沒有任何成就的 badge_path 指向它才算孤兒 */
                      count(*) filter (where case o.bucket_id
                        when 'member-avatars'
                          then not exists (select 1 from members m
                                            where m.avatar_photo_path = regexp_replace(o.name, '\.s(\.(webp|jpg))$', '\1'))
                           and not exists (select 1 from member_hidden h
                                            where h.avatar_photo_path = regexp_replace(o.name, '\.s(\.(webp|jpg))$', '\1'))
                        when 'team-crests'
                          then not exists (select 1 from teams t
                                            where t.crest_path = regexp_replace(o.name, '\.s(\.(webp|jpg))$', '\1'))
                        when 'achievement-badges'
                          then not exists (select 1 from achievements a
                                            where a.badge_path = o.name and a.deleted_at is null)
                        when 'store-photos'
                          then not exists (select 1 from stores s
                                            where s.photos ? regexp_replace(o.name, '\.s(\.(webp|jpg))$', '\1'))
                        else false end) as orphan
                 from storage.objects o
                group by o.bucket_id)
             select (select string_agg(f.bucket_id || '  ' || f.n || ' 個 · '
                              || round(f.bytes / 1024.0)::text || ' KB'
                              || case when f.orphan > 0
                                      then '　🧟 孤兒 ' || f.orphan || ' 個' else '' end,
                              E'\n  ' order by f.bucket_id) from f)
                 || E'\n  ' ||
                    (select case
                       when coalesce(sum(f.orphan), 0) = 0
                         then '✅ 沒有孤兒檔'
                       when coalesce(sum(f.orphan), 0) <= 20
                         then '⚪ 孤兒 ' || sum(f.orphan) || ' 個 —— 換過頭像或團徽就會留一個，這個量不用動'
                       else '🔴 孤兒 ' || sum(f.orphan) || ' 個 —— 清理排程該做了，'
                            || '**一次涵蓋全部 bucket**，不要為單一種照片做一個'
                     end from f)) end

  union all
  /* ⑮ 成就徽章被「同名覆蓋」（2026-09-25 加）。
        🔴 規則是**改圖一律換新檔名**（ach_x.v2.webp），不可以覆蓋同一個路徑 ——
          CDN 與瀏覽器會繼續給舊圖，有人看到新的、有人看到舊的，而且不報錯。
        本機那一條由 push 前的 badgeimmutable.py 擋（改正本資料夾裡的同名檔）；
        **這一格擋的是另一條路：直接在 Supabase 後台上傳同名檔覆蓋**，
        那一條本機看不到，後台的權限也擋不住。
        判準：Storage 覆蓋時會更新 updated_at ⇒ 比 created_at 晚一分鐘以上就是被蓋過。
        ⚠ bucket 還不存在或是空的時印 ⚪，不假裝通過。 */
  select 15, '⑮ 成就徽章有沒有被同名覆蓋（改圖要換新檔名）',
         case when not exists (select 1 from storage.objects where bucket_id = 'achievement-badges')
           then '⚪ achievement-badges 還沒有檔案，這一格測不了'
           else coalesce((
             select '🔴 ' || count(*) || ' 張被覆蓋過：' || string_agg(o.name, '、' order by o.name)
                    || E'\n  → 重新上傳成新檔名（例 ach_x.v2.webp），再把 achievements.badge_path 改過去'
               from storage.objects o
              where o.bucket_id = 'achievement-badges'
                and o.updated_at > o.created_at + interval '1 minute'
             having count(*) > 0),
             '✅ ' || (select count(*) from storage.objects where bucket_id = 'achievement-badges')
               || ' 張都沒有被覆蓋過') end

  union all
  /* ⑯ 檢視表有沒有被前端角色讀得到（2026-09-29 加）。
        🔴 檢視表預設用擁有者的身分查 ⇒ **RLS 不作用**，而 public schema 被 PostgREST 開放、
          anon 金鑰本來就是公開的 ⇒ anon 讀得到的檢視表 ＝ 任何人都讀得到。
        📌 2026-09-29 查到 22 支全部 anon 可讀（連寫入權都有），v_wallet_balance_check 直接吐
          會員 id／暱稱／餘額 —— 那天用 `報表檢視表補欄位並收回前端權限.sql` 收掉。
        ⚠ **它一定會再發生**：Supabase 的 default privileges 讓新建的檢視表一建立就是 anon 全開。
          所以這一格不是提醒，是唯一會發現的方式。後台要報表 → 走 DEFINER ＋ can() 的 RPC。 */
  select 16, '⑯ 檢視表有沒有被 anon／authenticated 讀得到（檢視表繞過 RLS）',
         coalesce((
           select '🔴 ' || count(*) || ' 支前端讀得到：' || string_agg(c.relname, '、' order by c.relname)
                  || E'\n  → revoke all on public.<檢視表> from public, anon, authenticated'
             from pg_class c
            where c.relnamespace = 'public'::regnamespace and c.relkind in ('v', 'm')
              and (has_table_privilege('anon', c.oid, 'SELECT')
                   or has_table_privilege('authenticated', c.oid, 'SELECT'))
           having count(*) > 0),
           '✅ ' || (select count(*) from pg_class where relnamespace = 'public'::regnamespace and relkind in ('v', 'm'))
             || ' 支檢視表前端都讀不到')

  union all
  /* ⑰ 前端叫得動、收「指定人」的參數、函式裡卻沒有任何身分檢查（2026-09-29 加）。
        🔴 DEFINER 函式本來就繞過 RLS，所以「你是誰」只能靠函式自己問 current_member_id()／
          current_staff()／can()／_api_staff_only()。把身分當參數收（p_member／p_inviter…）
          ＝ 知道別人的 id 就能冒名。9/11、9/20 只掃了叫 p_member_id 的，這一格**不看參數叫什麼**。
        ✅ 原本延後的 4 支同日已補完（現況快照增補 ⑪），期望是「沒有新的」而且延後清單空白。
          下面那份名單留著只為了萬一有人把它們的檢查拿掉時，印得出是哪一支。 */
  select 17, '⑰ 前端叫得動卻不檢查身分的函式（冒名的洞）',
         (with x as (
            select p.proname
              from pg_proc p, lateral (select pg_get_functiondef(p.oid) d) f
             where p.pronamespace = 'public'::regnamespace and p.prokind = 'f' and p.prosecdef
               and (has_function_privilege('anon', p.oid, 'EXECUTE') or has_function_privilege('authenticated', p.oid, 'EXECUTE'))
               and pg_get_function_result(p.oid) <> 'trigger'
               and f.d !~ 'current_member_id\(\)|current_staff\(\)|\mcan\(|_api_staff_only|_tbl_(device|auth|hash)|p_token|migi_jwt'
               and pg_get_function_identity_arguments(p.oid) ~ 'p_(member|member_id|inviter|invitee|liker|blocker|opener|queue|order_id|session_id|invoice_id|team|a|b|target|buddy|blocked)\M')
          select coalesce(
                   (select '🔴 ' || string_agg(proname, '、' order by proname) from x
                     where proname not in ('_blocked_between','_try_auto_seat_tx','has_daypass_tx','pos_queue_members_tx')),
                   '✅ 沒有新的') || E'\n  ⚪ 刻意延後：' ||
                 coalesce((select string_agg(proname, '、' order by proname) from x
                            where proname in ('_blocked_between','_try_auto_seat_tx','has_daypass_tx','pos_queue_members_tx')), '（已全部處理）'))

  union all
  /* ⑱ 預設權限還是「全關」嗎（2026-09-29 加）。
        🔴 這是讓新東西「一出生就安全」的那道開關。有人（或 Supabase 的某次更新）把它改回去的話，
          新功能又會一出生就公開 —— 而且沒有任何症狀。 */
  select 18, '⑱ 新建東西的預設權限還是全關嗎',
         case when exists (
                select 1 from pg_default_acl d, aclexplode(d.defaclacl) a
                 where d.defaclrole = 'postgres'::regrole and d.defaclnamespace = 'public'::regnamespace
                   and a.grantee in ('anon'::regrole::oid, 'authenticated'::regrole::oid))
              then '🔴 postgres 在 public 的預設又開放給前端了 —— 重跑 sql/applied/2026-09-29_預設權限改成全關.sql'
              when not exists (
                select 1 from pg_default_acl d
                 where d.defaclrole = 'postgres'::regrole and d.defaclnamespace = 0 and d.defaclobjtype = 'f'
                   and not exists (select 1 from aclexplode(d.defaclacl) a where a.grantee = 0))
              then '🔴 全域那條（新函式給 PUBLIC）又回來了 —— 同上'
              else '✅ 全關：新建的函式／表／檢視表前端碰不到，要用的要明確 grant' end

  union all
  /* ⑲ 賽季有沒有照時間結算（2026-09-30 加）。
        pg_cron `season-close` 每 10 分鐘結算「已結束、還沒結算」的賽季（sweep_season_close_tx）。
        🔴 它壞掉的症狀是「什麼都沒發生」：沒有雀神、名次沒存、段位分沒重置，而且不報錯。
          ⇒ 結束超過 1 小時還沒結算就紅；結算失敗會寫 season_close_error，也列出來。 */
  select 19, '⑲ 賽季結算有沒有照時間跑',
         coalesce(
           (select '下一次結算：' || rs.code || ' 在 ' || to_char(rs.ends_at at time zone 'Asia/Taipei', 'YYYY-MM-DD HH24:MI') || ' 結束後 10 分鐘內'
              from rank_seasons rs
             where rs.ends_at >= now() - interval '1 hour'
               and not exists (select 1 from season_champions c where c.org_id = rs.org_id and c.season = rs.code)
             order by rs.ends_at limit 1), '（沒有排定中的賽季）')
         || coalesce(
           (select E'\n  🔴 已結束超過 1 小時還沒結算：' || string_agg(rs.code || '（' || to_char(rs.ends_at at time zone 'Asia/Taipei', 'MM-DD HH24:MI') || ' 結束）', '、')
              from rank_seasons rs
             where rs.ends_at < now() - interval '1 hour'
               and not exists (select 1 from season_champions c where c.org_id = rs.org_id and c.season = rs.code)
            having count(*) > 0), '')
         || coalesce(
           (select E'\n  🔴 近 30 天結算失敗 ' || count(*) || ' 次，最後一次：' || max(props ->> 'message')
              from app_events where event = 'season_close_error' and created_at > now() - interval '30 days'
            having count(*) > 0), '')
         || coalesce(
           (select case when not exists (select 1 from cron.job where jobname = 'season-close' and active)
                        then E'\n  🔴 排程 season-close 不見了或被停用' end), '')
         /* ★ 2026-10-10：下一季有沒有自動建好（_ensure_next_seasons，結算排程每 10 分鐘先跑它，建到「現在＋60 天」）。
              空檔的症狀：排行榜與段位頁回空、成績頁照樣算本季，而且結算時下一季的起點段位分會漏寫。 */
         || coalesce(
           (select case when not exists (select 1 from rank_seasons where now() >= starts_at and now() < ends_at)
                        then E'\n  🔴 現在沒有進行中的賽季（兩季之間有空檔）' end), '')
         || coalesce(
           (select E'\n  已排到 ' || code || '（打到 ' || to_char((ends_at at time zone 'Asia/Taipei') - interval '1 second', 'YYYY-MM-DD') || '）'
                   || case when ends_at < now() + interval '30 days'
                           then ' 🔴 最後一季 30 天內就結束，卻還沒有下一季 —— 自動建季沒在動' else '' end
              from rank_seasons order by ends_at desc limit 1), '')
         || coalesce(
           (select E'\n  🔴 近 30 天自動建季失敗 ' || count(*) || ' 次，最後一次：' || max(props ->> 'message')
              from app_events where event = 'season_create_error' and created_at > now() - interval '30 days'
            having count(*) > 0), '')

  union all
  /* ⑳ LINE 推播寄件匣（2026-10-05 加）。
        🔴 推播失敗**客人不會知道**，店員也不會 —— 只有這一格看得到。
        · 等待中卡超過 5 分鐘 ＝ Edge Function line-push 沒在跑，或 LINE_MESSAGING_TOKEN 沒設／錯了
        · 免費則數（輕用量每月 200）用完，LINE 回 429，之後全部送不出去
        · 「沒加好友」多 ＝ 門市 QR 那條「先加好友」的路沒走好（推播只送得到好友）
        🔴 2026-10-20：10-16 下午額度用完，這一格當下就會紅，**但四天沒有人跑儀表**（118 則成桌／結束卡沒送出）。
          ⇒ 補兩件：① 用到 80% 先亮 ⚠（用完才紅＝已經在掉通知了）② 方案則數只寫在下面 k.cap 一個地方
          ⚠ 升級方案之後**改 k.cap**（輕用量 200／中用量 3000／高用量 6000），不然比例會是錯的
          ⚠ LINE 的則數是「一則訊息 × 收件人數」，而且按日本時間月初歸零；這裡用台北月初算，月初那一小時會差一點 */
  select 20, '⑳ LINE 推播寄件匣（近 7 天）',
         (select '送出 ' || count(d.id) filter (where d.status = 'sent')
              || '　不送 ' || count(d.id) filter (where d.status = 'skipped')
              || '（沒加好友 ' || count(d.id) filter (where d.reason = 'not_friend') || '）'
              || '　失敗 ' || count(d.id) filter (where d.status = 'failed')
              || '　等待中 ' || count(d.id) filter (where d.status in ('pending', 'sending'))
              || '　本月已送 ' || m.sent || ' / ' || k.cap || ' 則（' || k.plan || '）'
              || case when m.sent >= k.cap * 0.8 and m.sent < k.cap
                      then E'\n  ⚠ 本月免費則數已用 ' || round(m.sent * 100.0 / k.cap) || '%，用完就全部送不出去 —— 考慮升方案'
                      else '' end
              || case when exists (select 1 from notification_deliveries
                                    where status in ('pending', 'sending') and created_at < now() - interval '5 minutes'
                                      and coalesce(reason, '') <> 'line_busy')
                      then E'\n  🔴 有待送的超過 5 分鐘還沒送出 —— Edge Function line-push 沒在跑，或 LINE_MESSAGING_TOKEN 沒設／錯了（看 Edge Function 的 Logs）'
                      else '' end
              /* 🔴 2026-10-21 改：原本「近 30 天有 quota 就紅」—— 10-21 升級中用量、測試推播 03:26 送出 200 之後，
                    這一格還會**紅滿一個月**（永遠紅的格子會訓練人忽略紅色）。
                    ⇒ 只看「最後一次 quota 失敗」有沒有晚於「最後一次成功送出」：晚於＝現在還送不出去。 */
              || case when (select max(updated_at) from notification_deliveries where reason = 'quota')
                           > coalesce((select max(sent_at) from notification_deliveries where status = 'sent'), '-infinity')
                      then E'\n  🔴 免費則數用完了 —— 最後一次額度不足晚於最後一次成功送出，之後的推播都送不出去，要升方案'
                      else '' end
              || coalesce((select E'\n  ⚠ 近 7 天失敗的原因：' || string_agg(distinct coalesce(reason, '?'), '、')
                             from notification_deliveries
                            where status = 'failed' and created_at > now() - interval '7 days'
                           having count(*) > 0), '')
              || coalesce((select E'\n  ⚠ 近 1 小時呼叫 line-push 有 ' || count(*) || ' 次不是 200（最後一次：'
                                  || coalesce((array_agg(coalesce(status_code::text, error_msg) order by created desc))[1], '?') || '）'
                             from net._http_response
                            where created > now() - interval '1 hour' and (status_code is null or status_code <> 200)
                           having count(*) > 0), '')
              || case when not exists (select 1 from cron.job where jobname = 'line-push-sweep' and active)
                      then E'\n  🔴 排程 line-push-sweep 不見了或被停用' else '' end
            -- k × m 一定是一列，近 7 天的寄件匣用 left join 接上 ⇒ 一則都沒有時這一格照樣印（全部是 0），不會整格消失
            from (select 3000 as cap, '中用量' as plan) k   -- 🔴 改方案時改這裡（輕用量 200／中用量 3000／高用量 6000）；2026-10-21 升中用量
            cross join (select count(*) as sent from notification_deliveries
                         where status = 'sent'
                           and sent_at >= date_trunc('month', now() at time zone 'Asia/Taipei') at time zone 'Asia/Taipei') m
            left join notification_deliveries d on d.created_at > now() - interval '7 days'
           group by k.cap, k.plan, m.sent)

  union all
  /* ㉑ 錢包兩格對不對得上（2026-10-22 加）。
        `wallet_txns.bonus_amount` 由觸發器填（贈點先扣），贈點餘額不存欄位、從流水加總。
        🔴 對不上的症狀是零：結帳照常、餘額照常，只有日後開發票（只開本金部分）與退款（扣回已用贈點）會算錯。
        ⇒ 盯三件事：贈點不為負、贈點不超過總餘額、流水加總等於 wallets.balance 快取。 */
  select 21, '㉑ 錢包本金與贈點兩格（贈點 0～總餘額、流水加總＝餘額快取）',
         (with s as (
            select w.member_id, w.balance,
                   coalesce(sum(t.amount), 0) as tot, coalesce(sum(t.bonus_amount), 0) as bon
              from wallets w left join wallet_txns t on t.member_id = w.member_id and t.status = 'completed'
             group by w.member_id, w.balance)
          select case when count(*) filter (where bon < 0 or bon > tot or tot <> balance) = 0
                      then '✅ ' || count(*) || ' 個錢包都對得上（贈點合計 ' || sum(bon) || ' 點）'
                      else '🔴 ' || count(*) filter (where bon < 0 or bon > tot or tot <> balance)
                           || ' 個錢包對不上 —— 查 trg_wallet_txn_fill_bonus 有沒有被停用，或有人繞過帳本直接改了 wallets.balance' end
            from s)

  union all
  /* ㉒ 好友練習賽有沒有被算進段位（2026-10-31 加）。
        好友練習賽不算段位分、不發成就；排除寫在十幾支函式裡，漏一支不會報錯，只會被灌分。
        ⇒ 這一格看結果不看函式：mode = friendly 的玩家只要有 rating_after 或 score_points 就紅，不管是哪一支漏改。
        另外盯收尾排程 friendly-sweep（沒有它，沒湊滿的局會一直掛著把人卡住）。 */
  select 22, '㉒ 好友練習賽不算段位（玩家沒有段位分、收尾排程在跑）',
         (select case when count(*) filter (where sp.rating_after is not null or sp.score_points is not null) = 0
                      then '✅ ' || count(distinct ts.id) || ' 場好友練習賽、' || count(*) || ' 位玩家都沒有段位分'
                      else '🔴 ' || count(*) filter (where sp.rating_after is not null or sp.score_points is not null)
                           || ' 位好友練習賽的玩家有段位分 —— 有一支結算或段位函式沒排除 mode = friendly' end
                 || case when not exists (select 1 from cron.job where jobname = 'friendly-sweep' and active)
                         then E'\n  🔴 排程 friendly-sweep 不見了或被停用' else '' end
            from table_sessions ts
            join session_players sp on sp.session_id = ts.id
           where ts.mode = 'friendly')

  union all
  /* ㉓ 線上牌局的即時通話連得上嗎（2026-11-13 加）。
        通話是手機直接互連，沒有開 Cloudflare 轉送（使用者 11-13 暫緩，怕被濫用刷卡）⇒ 部分行動網路／公共 Wi-Fi 的人之間會連不上。
        每一對第一次連上或判定連不上，發起的那一方記一筆 voice_link（ok／ms／state）。
        ⚠ 這一格是給「要不要開轉送」的數據，不是告警：失敗比例長期偏高（例如超過 15%）就該回頭評估開轉送（防線先做，見線上好友房.md） */
  select 23, '㉓ 即時通話連線（近 7 天；失敗多就該評估開 Cloudflare 轉送）',
         (select case when count(*) = 0 then '⚪ 近 7 天沒有人用過即時通話'
                      else '連上 ' || count(*) filter (where props->>'ok' = 'true') || '　連不上 ' || count(*) filter (where props->>'ok' = 'false')
                           || '（' || round(100.0 * count(*) filter (where props->>'ok' = 'false') / count(*)) || '%）'
                           || coalesce('　連上平均 ' || round(avg((props->>'ms')::numeric) filter (where props->>'ok' = 'true') / 1000, 1) || ' 秒', '')
                           || case when count(*) >= 10 and count(*) filter (where props->>'ok' = 'false') * 100 > count(*) * 15
                                   then E'\n  ⚠ 連不上超過 15% —— 評估開 Cloudflare 轉送（開之前先做防線）' else '' end end
            from app_events where event = 'voice_link' and created_at > now() - interval '7 days')

  union all
  /* ㉔ 即時通話的轉送憑證發了多少（2026-11-14 加，Cloudflare 轉送開通前先做的防線）。
        online_ice_log：每次 Edge Function 要發轉送憑證就記一筆（有沒有資格、為什麼沒有）。
        ⚠ 轉送還沒開通時這一格只是用量參考（有資格也只拿到公開位址）；開通之後，單人次數暴增或被限次擋很多 ⇒ 有人在挖憑證，
          緊急處理：到 Cloudflare 後台刪掉那把 TURN 金鑰（發出去的憑證立刻失效） */
  select 24, '㉔ 即時通話轉送憑證（近 24 小時；開通轉送後單人暴增 ⇒ 可能有人在挖憑證）',
         (select case when count(*) = 0 then '⚪ 近 24 小時沒有人要過轉送憑證'
                 else '近 24 小時 ' || count(*) || ' 次（有資格 ' || count(*) filter (where eligible) || '）'
                      || coalesce('　被限次擋 ' || nullif(count(*) filter (where reason = 'daily_limit'), 0), '')
                      || '　單人最多 ' || (select max(n) from (select count(*) n from online_ice_log where created_at > now() - interval '24 hours' group by member_id) x) || ' 次'
                      || case when count(*) filter (where reason = 'daily_limit') > 0 then E'\n  ⚠ 有人被限次擋下 —— 看是誰、是不是正常重新整理太多次' else '' end end
            from online_ice_log where created_at > now() - interval '24 hours')

  union all
  /* ㉕ 2026-12-04：LINE 大頭貼每日同步（Edge Function line-avatar-sync，pg_cron 每天台北 03:10）。
        起因：很久沒開 App 的會員 LINE 大頭貼網址過期，排行榜上的頭像每個人打開成績頁都載不到，灌滿 ①。
        not_friend 是沒加官方帳號好友或封鎖了 —— 查不到是正常的，不亮燈。 */
  select 25, '㉕ LINE 大頭貼每日同步（很久沒開 App 的會員，官方帳號替他更新網址）',
         (select '最後一次 ' || coalesce(to_char(max(checked_at) at time zone 'Asia/Taipei', 'MM-DD HH24:MI'), '從沒跑過')
                 || '　近 2 天：查到 ' || count(*) filter (where result = 'ok' and checked_at > now() - interval '2 days')
                 || '（換了網址 ' || count(*) filter (where changed_at > now() - interval '2 days') || '）'
                 || '　不是好友 ' || count(*) filter (where result = 'not_friend' and checked_at > now() - interval '2 days')
                 || '　沒有照片 ' || count(*) filter (where result = 'no_picture' and checked_at > now() - interval '2 days')
                 || '　出錯 ' || count(*) filter (where result = 'error' and checked_at > now() - interval '2 days')
                 || case when count(*) filter (where result = 'error' and checked_at > now() - interval '2 days') > 0
                         then E'\n  ⚠ 有查詢出錯：' || coalesce((select string_agg(distinct coalesce(detail, '?'), '、') from line_avatar_checks
                                                                  where result = 'error' and checked_at > now() - interval '2 days'), '?')
                              || '（bad_token ＝ LINE_MESSAGING_TOKEN 失效；line_busy ＝ LINE 那邊忙，明天會再查）' else '' end
                 || case when max(checked_at) < now() - interval '2 days'
                         then E'\n  🔴 超過兩天沒有跑 —— 看 Edge Function line-avatar-sync 的 Logs，或排程被停了' else '' end
                 || case when not exists (select 1 from cron.job where jobname = 'line-avatar-sync' and active)
                         then E'\n  🔴 排程 line-avatar-sync 不見了或被停用' else '' end
            from line_avatar_checks)

  union all
  select 5, '⑤ 測試標記（修好前的歷史資料仍標成營運）',
         (select 'is_test=true ' || count(*) filter (where is_test)::text ||
                 '　is_test=false ' || count(*) filter (where not is_test)::text ||
                 E'\n  其中 2026-08-26 之前且 is_test=false：' ||
                 count(*) filter (where not is_test and created_at < '2026-08-26')::text ||
                 ' 筆（那些其實都是測試）'
            from app_events)

) x order by 序;
