# MIGI 資料庫現況快照

> ### 🆕 2026-12-26 增補 417（歸檔 `聊天室卡片行距與收起選單`）
> **基準：`sql/applied/` 有 751 個檔案、public 函式 858 支、表 172**（都沒變）。驗證 4/4，提交後查過線上。
> · 重建六支、簽名與權限不變：`_lc_pb`（按鈕多 `inputOption = closeRichMenu`，按下去收起圖文選單）、`_lc_card`、`_lc_ask`、`_lc_seats`、`_lc_mine`、`_lc_list`（行距拉開）。

> ### 🆕 2026-12-26 增補 416（歸檔 `附憑證_費用與進貨單`）
> **基準：`sql/applied/` 有 750 個檔案、public 函式 858 支**（＋6）、表 172（＋1）。驗證 7/7，提交後查過線上；行為測試 `checks/2026-12-25_驗附憑證.sql` 11/11，沒留下樣本。
> · 新表 `fin_vouchers`（0 policy）：一個檔案一列，手動登記的費用掛 `entry_id`、進貨單來的掛 `receipt_id`；檔案在 bucket `asset-files`，路徑 `<機構>/voucher/<門市>/<檔名>`。
> · 新欄：`orgs.fin_voucher_from`（這天起才標缺憑證，＝2026-12-26）、`fin_categories.no_voucher`（薪資三個細項不用附）。
> · 🔴 要不要附、缺不缺只有 `_vc_entry(費用)`／`_vc_receipt(進貨單, 店長能不能打開)` 一份（表頭 `_vc_head`），前端叫不到、前端只畫。
> · 前端叫的三支：`admin_fin_voucher_add_tx`、`admin_fin_voucher_delete_tx`、`admin_fin_voucher_kind_tx`。
> · 改到：`admin_fin_month_tx`、`admin_fin_range_tx`、`admin_inv_overview_tx`、`admin_inv_receipts_tx`、`admin_inv_receipt_tx`、`admin_inv_po_tx`（多回憑證狀態）、`_fin_close_detail`（月結多一項「費用缺憑證」）、`_fin_export_core`（匯出帶憑證檔）、`_asset_file_ok`（多 `voucher` 路徑）。

> ### 🆕 2026-12-26 增補 415（歸檔 `LINE卡片小灰字加深`、`官方帳號聊天室配桌`）
> **基準：`sql/applied/` 有 749 個檔案、public 函式 852 支**（＋20）、表 171。驗證 ①–④、①–⑤ 全過，提交後查過線上。
> · 五張 LINE 卡片（`_push_flex`、`_push_settle_flex`、`_push_point_flex`、`_push_daily_flex`、`line_welcome_flex_tx`）的小灰字改成 `#726D69`（＝ --gray-2，對比 5.11）。**新的 LINE 卡片不要再用 #8B8582**（3.64，不合格）。
> · 聊天室配桌：`line_chat_tx(LINE id, 文字, 按鈕資料, 時間)` 回要傳的訊息，`line_chat_release_tx` 在沒傳成功時把壓下的成桌推播放回；其他 18 支 `_lc_*` 組卡片。
> · 🔴 這 20 支收 LINE id 當身分，**只給 service_role**，不可以開放給前端。報名、開桌、退出叫的是 App 同一組函式，規則不另外寫。
> · 沒有新表、新欄位；選擇狀態帶在按鈕資料裡。啟用還要部署 `line-webhook` 與改圖文選單（《LINE官方帳號開通步驟》第 7 節）。

> ### 🆕 2026-12-26 增補 414（歸檔 `換班接空班與不能上的日子`）
> **基準：`sql/applied/` 有 747 個檔案、public 函式 832 支**（＋34）、表 171（＋5）。驗證 ①–④ 全過，提交後查過線上；行為測試 `checks/2026-12-26_驗換班接空班.sql`（線上 17/17，沒留下樣本）。
> · 新表（0 policy）：`staff_shift_asks`（換班與接空班的申請）、`staff_shift_open`（開放給大家接的空班）、`staff_off_fills`（誰填了哪個月）、`staff_roster_seen`（誰看過班表）、`staff_fixed_hours`（總部固定時間，改了留舊的那一列）。
> · 新欄：`staff_day_off.from_min／to_min`（只有幾個小時不能上）、`staff_roster_need.off_due_day／pub_day`（20、25）。
> · 🔴 能不能上只有 `_shift_check` 一份，句子跟前端 `lib/roster.js` 的 `checkShift`／`issuesOf` 要一樣；換班核准時 `staff_shifts` 與 `staff_shifts_pub` 一起改（`_shift_give`、`_open_give`）。
> · 改到：`admin_roster_tx`（多回核准、空班、填寫進度、看過人數、薪水大約）、`admin_roster_off_tx`、`staff_my_shifts_tx`（會寫入看過的時間）、`_clock_shifts` 與 `admin_clock_tx`（含總部固定時間）、`admin_hr_create_tx`（可選 MIGI 總部）；提示文字「店員管理」換成「員工管理」。

> ### 🆕 2026-12-26 增補 413（歸檔 `儲值退款`）
> **基準：`sql/applied/` 有 746 個檔案、public 函式 798 支**（＋9）、表 166（＋1）。驗證 ①–⑤ 全過、行為 10/10，提交後查過線上，沒留下樣本。
> · 新表 `wallet_refunds`（0 policy）；新欄 `orgs.wallet_refund_limit`（null ＝ 退款都不用另一位核准）。
> · 🔴 能退多少只有 `_wallet_refund_calc(會員)` 一份；後台六支 `admin_wallet_refund*`：讀 `can('wallet.read')`、寫 `can('wallet.write')`。退款寫一筆 type＝refund 的流水、錢包歸零。
> · 改到 `_wallet_txn_block_frozen`（退款等核准時點數鎖住）、`_wallet_spend_notify`（退款留 App 通知，不傳 LINE）、`admin_wallet_tx`／`admin_wallets_tx`／`admin_wallet_save_limits_tx`（多帶退款欄位）。

> ### 🆕 2026-12-26 增補 412（歸檔 `App使用分析`）
> **基準：`sql/applied/` 有 745 個檔案、public 函式 789 支**（＋2）、表 165。驗證 ①–⑥ 全過，提交後查過線上。
> · `admin_app_usage_tx(from, to)`（`can('ops.read')`）→ `_app_usage_core`（前端叫不到）：只讀 `app_events`，不含測試帳號、早上 6 點換日。後台「CRM › App 使用分析」用。
> · 圖文選單點擊讀 `menu_open`（`props.item` 六格）；走勢固定看到結束日為止的 30 天／12 週／12 個月。

> ### 🆕 2026-12-25 增補 411（歸檔 `合約管理改名提示文字`）
> **基準：`sql/applied/` 有 744 個檔案、public 函式 787 支**（沒增減）。驗證 2/2，提交後查過線上。
> · `admin_fin_save_entry_tx`、`admin_fin_delete_entry_tx` 的提示文字「合約與到期」換成「合約管理」，其他沒動。

> ### 🆕 2026-12-25 增補 410（歸檔 `稅務行事曆`）
> **基準：`sql/applied/` 有 743 個檔案、public 函式 787 支**（＋7）、表 165（＋3）。驗證 ①–⑧ 全過，提交後查過線上；行為 14/14（`checks/2026-12-25_驗稅務行事曆.sql`，沒留下樣本）。
> · 新表（0 policy）：`tax_settings`（每間店的報稅設定，沒有這一列＝都不用）、`tax_records`（標記已繳）、`tax_files`（繳款書，bucket `asset-files`，路徑 `<機構>/tax/<門市>/`）。
> · 🔴 要繳什麼、哪天之前只有 `_tax_items(門市, 到哪天)` 一份，算出來的、不存；房東代扣看合約，其他看設定。順延在 `_workday`（讀 `tw_holidays`）。
> · 改到 `admin_home_tx`（todo 多 `tax`）、`_cash_events`（標記已繳的代扣不再列）、`_asset_file_ok`（多 `tax` 路徑）。

> ### 🆕 2026-12-25 增補 409（歸檔 `加盟契約改名與付款對象地址`）
> **基準：`sql/applied/` 有 742 個檔案、public 函式 780 支**（沒增減）。只改資料，驗證 4/4，提交後查過線上。
> · 合約「MAYU 加盟約」改名「MAYU 加盟契約」；付款對象補 18 家地址（共 22 家有地址），「氣球雄派對」改「氣球熊派對」。後台地圖連結用「名稱＋地址」查。

> ### 🆕 2026-12-25 增補 408（歸檔 `打卡`）
> **基準：`sql/applied/` 有 741 個檔案、public 函式 780 支**（＋20）、表 162（＋6）。驗證 ①–④ 全過，提交後查過線上；行為 13/13（`checks/2026-12-25_驗打卡.sql`，沒留下樣本）。
> · 新表（都是 0 policy）：`staff_clock`（一次上下班一列，不能刪）、`staff_clock_log`（修改紀錄，只能加）、`staff_clock_reqs`（店員申請補打）、`staff_clock_absent`（那一班沒來）、`staff_clock_sets`（店裡的網路、提早與遲到幾分鐘）、`staff_clock_tries`（連錯網路打不了的紀錄，看得出店裡換了網路）。
> · 🔴 有沒有連店裡的 WiFi 只看 `_client_ip()`（請求標頭 `cf-connecting-ip`，不看可以自己填的 `x-forwarded-for`）；讀不到就一律打不了。
> · 後台五支 `admin_clock_*`：`can('hr.…')` 或 `_roster_mgr(門市)`，店長不能動自己的；店員四支 `staff_clock_*`：身分從登入取。遲到早退不存欄位，前端 `lib/clock.js` 拿已發布的班表比。

> ### 🆕 2026-12-25 增補 407（歸檔 `點數紀錄寫出贈點到期日`）
> **基準：`sql/applied/` 有 740 個檔案、public 函式 760 支**（這份沒有新增）。驗證 ①–③ 與行為 4/4 全過，提交後查過線上。
> · `get_wallet_tx` 多回 `bonus_expiring`：[{on, points}]，有期限的贈點照到期日加總、近的在前；會員 App 點數紀錄頁在餘額下方寫最快到期的，點了看全部。

> ### 🆕 2026-12-25 增補 406（歸檔 `排班_店長可以改`）
> **基準：`sql/applied/` 有 739 個檔案、public 函式 760 支**（＋1）、表 156。驗證 3/3 與行為 7/7 全過，提交後查過線上。
> · 新函式 `_roster_mgr(門市)`：登入的人是不是這間店的店長（前端叫不到）。五支 `admin_roster_*` 改問「`can('hr.…')` 或 `_roster_mgr(p_store)`」；店長過不了 `can('hr.…')`，人事資料照樣看不到。

> ### 🆕 2026-12-24 增補 405（歸檔 `排班`）
> **基準：`sql/applied/` 有 738 個檔案、public 函式 759 支**（＋10）、表 156（＋5）。驗證 ①–⑥ 全過，提交後查過線上，行為 13/13（`checks/2026-12-24_驗排班.sql`，沒留下樣本）。
> · 新表（都是 0 policy）：`staff_shifts_pub`（店員看得到的那一份班表）、`staff_day_off`（不能上的日子）、`staff_roster_need`（每天幾點到幾點要有人）、`staff_shift_log`（改班紀錄）、`tw_holidays`（國定假日，2026、2027 各 16 天，只有當天、不含補假）。`staff_shifts` 多 `updated_by_staff_id`、`updated_at`。
> · 🔴 「還沒發布」不存欄位：`_roster_drafts` 比 `staff_shifts` 與 `staff_shifts_pub` 的差別。舊的 2,169 班都當作已發布。
> · 後台：`admin_roster_tx`（讀一個月）、`admin_roster_save_tx`、`admin_roster_off_tx`、`admin_roster_publish_tx`、`admin_roster_need_tx`，都是 `can('hr.write')`；店員自己看：`staff_my_shifts_tx()`（身分從登入取，只回已發布的）。

> ### 🆕 2026-12-24 增補 404（歸檔 `優惠券限定門市`）
> **基準：`sql/applied/` 有 737 個檔案、public 函式 749 支**（＋1）、表 151。驗證 ①–④ 與行為 8/8 全過，提交後查過線上。
> · `coupons.store_ids`（uuid[]，null ＝ 全部門市）。擋在計價核心 `_cart_pricing`（多 `p_store_id`）⇒ 報價、`_auto_coupons`、`checkout_tx` 一起生效；`pos_quote_tx` 多 `p_store_id`（有桌次時用那一場的門市）。
> · `admin_upsert_coupon_tx` 多 `p_store_ids`：成本算門市一定要選店（`need_store`）、發出後不能改（`issued_locked`）。新函式 `_coupon_store_label`，`_coupon_benefit` 自動加「，限 ○○店」。

> ### 🆕 2026-12-24 增補 403（歸檔 `贈點期限與贈點來源`）
> **基準：`sql/applied/` 有 736 個檔案、public 函式 748 支**（＋3）、表 151（＋2）。驗證 ①–⑥ 與行為 12/12 全過，提交後查過線上。
> · 新表 `wallet_bonus_lots`（贈點一批一列：剩幾點、`expires_on`、誰出 `bearer_store_id`，null ＝ 總部）、`wallet_bonus_uses`（哪一筆流水用掉哪一批的幾點，拆帳從這裡加總）；都是 0 policy。
> · 記批次的是 `wallet_txns` 的觸發器 `trg_wallet_txn_bonus_track`（`_wallet_bonus_track`），贈點裡先扣快到期的；記不進去不擋結帳，記 `wallet_error`。排程 `bonus-expire`（台北 00:05，`_wallet_bonus_daily`）收回到期的、到期前 30 天通知（種類 `point_expire`）。
> · 新欄位 `topup_plans.bonus_months`、`wallet_adjustments.bonus_months`／`bearer_store_id`。`admin_topup_plan_save_tx` 多 `p_months`、`admin_wallet_adjust_tx` 多 `p_months`、`p_bearer`。流水種類多 `expire`。
> · 儲值落在哪個方案只剩 `_topup_plan_pick` 一份（`calc_topup_bonus_tx` 也改叫它）。

> ### 🆕 2026-12-24 增補 402（歸檔 `店員業績改讀人事資料的姓名`）
> **基準：`sql/applied/` 有 735 個檔案、public 函式 745 支**（沒增減）、表 149。驗證 3/3，提交後查過線上。
> · `admin_match_rank_tx` 多回 `people`：[第幾個名字, 店員 id, 人事資料上的姓名, 離職了沒]，由 `staff_match_names` 對到 `staff`；離職的也回。`links`、`staff` 照舊。

> ### 🆕 2026-12-24 增補 401（歸檔 `600點以上傳LINE`）
> **基準：`sql/applied/` 有 734 個檔案、public 函式 745 支**（＋1）、表 149。驗證 ①–④ 與行為 5/5 全過，提交後查過線上。
> · `orgs.wallet_line_limit`（600，null ＝ 都不傳）：一次用點數（或總部扣點）到這個數字，除了 App 通知再排一則 LINE。
> · 新函式 `_push_point_flex`（卡片，前端叫不到）；改到 `_push_enqueue`（`point_spend` 看門檻）、`_push_messages`、`admin_wallet_save_limits_tx`（鍵 `line`）、`admin_wallets_tx`（多回 `line_limit`）。寄送程式 `line-push` 沒動。

> ### 🆕 2026-12-24 增補 400（歸檔 `每次用點數留一則通知`）
> **基準：`sql/applied/` 有 733 個檔案、public 函式 744 支**（＋1 −1）、表 149。驗證 ①–④ 與行為 6/6 全過，提交後查過線上。
> · 觸發器 `trg_wallet_txn_notify`（`wallet_txns` 新增後、金額為負）→ `_wallet_spend_notify`（前端叫不到）：結帳用點數、總部扣點各留一則 `app_notifications`，種類 `point_spend`；通知寫不進去不擋結帳，記 `app_events` 的 `wallet_error`。
> · 拿掉 `orgs.wallet_confirm_limit`（600 點客人確認，決定不做）與 `admin_wallet_set_limits_tx`。

> ### 🆕 2026-12-24 增補 399（歸檔 `儲值上限與餘額上限`）
> **基準：`sql/applied/` 有 732 個檔案、public 函式 744 支**（＋2）、表 149。驗證 ①–④ 與行為 8/8 全過，提交後查過線上。
> · `orgs.wallet_topup_max`（單筆儲值，10,000 元）、`orgs.wallet_balance_max`（餘額含贈點，10,000 點）；null ＝ 不設。觸發器 `trg_topup_caps`（`topup_orders` 新增前）擋，不改 `topup_tx`、不擋後台補點。
> · 新函式 `admin_wallet_save_limits_tx(jsonb)` 四個數字一起存；`admin_wallets_tx` 多回兩個上限。舊的 `admin_wallet_set_limits_tx` 前端已經不叫，下一份錢包 SQL 順手拿掉。

> ### 🆕 2026-12-23 增補 398（歸檔 `班表12筆下班時間改下午3點`）
> **基準：`sql/applied/` 有 731 個檔案、public 函式 742 支**（結構沒變，只改資料）。`staff_shifts` 2025/08–09 有 12 筆下班時間 03:00 改成 15:00（班表原檔打 1100-0300，是下午 3 點）；驗證 4/4，提交後查過線上。

> ### 🆕 2026-12-23 增補 397（歸檔 `員工編號`）
> **基準：`sql/applied/` 有 730 個檔案、public 函式 742 支**（＋1）。驗證 7/7，提交後查過線上（黃偉晉 M001）。
> · `staff.staff_no` 員工編號、`orgs.staff_no_last` 給到幾號；觸發器 `trg_staff_set_no`（`_staff_set_no`，前端叫不到）自動給、給了不能改、同一位會員沿用、Email 系統帳號不給。`admin_hr_staff_tx` 多回 `staff_no`。

> ### 🆕 2026-12-23 增補 396（歸檔 `點數錢包後台第2批_補扣點核准凍結對帳`）
> **基準：`sql/applied/` 有 729 個檔案、public 函式 741 支**（＋11）、表 149（＋2）。驗證 ①–⑥ 與行為 11/11 全過，提交後查過線上。
> · 兩張新表（RLS 開、0 policy）：`wallet_adjustments` 補扣點調整單（單號 WA-年月日-流水號，超過門檻要另一位核准）、`wallet_freezes` 凍結紀錄（`unfrozen_at` 是 null ＝ 現在凍結中）。
> · `orgs.wallet_adjust_limit`（1,000）、`orgs.wallet_confirm_limit`（600，客人確認流程還沒做）；null ＝ 不設門檻。
> · 觸發器 `trg_wallet_txn_block_frozen`：凍結期間消費那幾種流水寫不進去。
> · 新函式九支 `admin_wallet_*`（讀 `can(wallet.read)`、寫 `can(wallet.write)`）＋ 內部兩支 `_wallet_adjust_post`、`_wallet_txn_block_frozen`；`_wallet_txn_kind` 多第三個參數；`admin_wallets_tx`、`admin_wallet_tx` 多回凍結、等核准與門檻。

> ### 🆕 2026-12-23 增補 395（歸檔 `班表上的名字清單`）
> **基準：`sql/applied/` 有 728 個檔案、public 函式 730 支**（＋1）。`admin_match_names_tx()`（`can(hr.read)`）：班表與配桌紀錄上有哪些名字、最近一次出現、給了哪位店員；人事資料卡「班表上的名字」的選單讀它。驗證 3/3，提交後查過線上。

> ### 🆕 2026-12-23 增補 394（歸檔 `合約連動財務`）
> **基準：`sql/applied/` 有 727 個檔案、public 函式 729 支**（＋4）。驗證 10/10、行為 18/18（`sql/checks/2026-12-23_驗合約連動財務.sql`），提交後查過線上。
> · `contracts` 加 `supplier_id`、`auto`、`auto_from`、`pay_day`（31 ＝ 月底）、`category_code`、`deposit_entry_id`、`deposit_back`、`withhold`、`open_end`；`fin_entries` 加 `contract_id`、`contract_month`，source 多 `contract`。
> · 新函式：`_contract_post(日期)`（pg_cron `contract-post` 每天台北 00:25）、`_rent_split(租金總額)`、`_contract_pay_name`（三支前端叫不到）、`admin_contract_pay_delete_tx`（這個月沒付）。
> · 改到 `admin_contracts_tx`、`admin_contract_save_tx`、`admin_fin_range_tx`、`admin_fin_save_entry_tx`、`admin_fin_delete_entry_tx`、`_fin_pending`、`_fin_recall`、`_cash_events`、`admin_home_tx`。
> · 資料：兩份合約（自由店店面租約 每月 1 號 39,822；MAYU 加盟約 每月月底 14,000、2024/11/01 起沒有到期日）；32 筆店租、25 筆加盟月費掛上合約，加盟月費日期改成月底；12/13 那筆加盟月費拿掉，12/31 由合約記回來。

> ### 🆕 2026-12-23 增補 393（歸檔 `班表刪掉柏睿12個午班`）
> **基準：`sql/applied/` 有 726 個檔案、public 函式 725 支**（只改資料）。`staff_shifts` 剩 2,169 班；刪掉的 12 班是複製上個月班表沒清掉的。提交後查過線上。

> ### 🆕 2026-12-23 增補 392（歸檔 `店員配桌_班表目標與自己看`）
> **基準：`sql/applied/` 有 725 個檔案、public 函式 725 支**（＋5）、表 147（＋3）。驗證 7/7，提交後查過線上。
> · 三張新表（RLS 開、0 policy）：`staff_shifts` 班表 2,181 班（2024/08/12～2026/12/31，之後排班功能接著用同一張）、`staff_match_targets` 個人目標（從那個月起沿用）、`staff_match_names` 紀錄上的稱呼對到哪位店員。
> · `admin_match_rank_tx(門市)`（`can(ops.read)`）、`admin_match_link_tx`／`admin_match_targets_save_tx`（`can(hr.write)`）、`staff_my_matches_tx()`（店員本人，只回自己的）；共用 `_match_pack` 前端叫不到。
> · 🔴 班表維持原樣；跟配桌紀錄不一樣（換班、代班）時以配桌紀錄為準，只在 `migi-admin/src/lib/matchRank.js` 算的時候處理。

> ### 🆕 2026-12-23 增補 391（歸檔 `匯入配桌獎金紀錄`）
> **基準：`sql/applied/` 有 724 個檔案、public 函式 720 支**（沒有新函式）、表 144（＋1）。驗證 7/7，提交後查過線上。
> · 新表 `staff_match_log`：店員配成一桌一列，自由店 5,308 桌（2024/09/01～2026/12/23）、獎金 265,400。RLS 開、0 policy。
> · 🔴 `booked_at` 是配成的時間、`play_on`＋`play_time` 是開打時間；算在誰的哪一班看 booked_at。`staff_name` 是紀錄上的稱呼，不是 `staff.name`。
> · 配桌與獎金以這張為準，不是 `match_queues.credited_staff_id`。讀取函式與班表在下一份（還沒跑）。

> ### 🆕 2026-12-23 增補 390（歸檔 `人事資料卡`）
> **基準：`sql/applied/` 有 723 個檔案、public 函式 720 支**（＋23）、表 143（＋9）、觸發器 95。驗證 ①–⑨ 全過，提交後查過線上；行為測試 37/37（`sql/checks/2026-12-23_驗人事資料卡.sql`，回滾後查過沒留東西）。
> · 九張表（都開 RLS、0 policy）：`staff_hr`（人事資料）、`staff_wages`（調薪）、`staff_insurance`（五種保險）、`staff_changes`（轉店換角色）、`staff_files`（契約與證件）、`hr_check_items`／`staff_checks`（要做的事）、`staff_hr_audit`（修改紀錄，觸發器自己寫）、`min_wages`（基本工資）。
> · 16 支 `admin_hr_*`：讀 `can('hr.read')`、寫 `can('hr.write')` ＝ 總部與執行長，店長看不到。
> · 🔴 身分證字號與銀行帳號加密存（鑰匙在 vault 的 `hr_field_key`），表裡只有密文與遮住的樣子；完整的只有 `admin_hr_reveal_tx` 給，看一次記一次。
> · 🔴 「這個人還要做的事」只有 `_staff_todos(店員)` 一份：清單上的件數、資料卡的清單都讀它。`hr_check_items.auto_key` 有值的 8 項由系統判斷、不能手動勾；要人勾的（交付鑰匙、訓練）只列給到職 90 天內的人。
> · `admin_hr_save_tx` 只動有送來的欄位。檔案放原本的 `asset-files`，`_asset_file_ok` 多認人事文件的路徑。

> ### 🆕 2026-12-23 增補 389（歸檔 `點數錢包後台_儲值方案與錢包查詢`）
> **基準：`sql/applied/` 有 722 個檔案、public 函式 697 支**（＋8）。驗證 ①–④ 全過；行為測試 ⓐ–ⓔ、ⓖ 過，ⓕ 是測試寫錯（見下），另用 `sql/checks/2026-12-23_驗儲值方案新增修改刪除.sql` 重驗 4/4；提交後查過線上。
> · 新函式 7 支給管理後台（讀 `can('wallet.read')`、寫 `can('wallet.write')`，目前都是總部與執行長）：
>   `admin_topup_plans_tx()`、`admin_topup_plan_save_tx(id, 金額, 贈點, 快捷, 上架)`、`admin_topup_plan_delete_tx(id)`、
>   `admin_wallets_tx()`、`admin_wallet_tx(會員)`、`admin_topups_tx(起, 訖)`、`admin_topup_void_tx(儲值單, 原因)`。
> · 新函式 `_wallet_txn_kind(種類, 對方科目)`（前端叫不到）：流水在畫面上算哪一種（topup／bonus／spend／reversal／refund／adjust），只有這一份。
> · `topup_plans` 多兩欄 `updated_at`、`updated_by_staff_id`（誰、什麼時候在後台改的；之前改的沒有記）。
> · 後台只管全公司共用的那一組方案（`store_id is null`）；刪掉一檔不影響以前的儲值單（每張單自己記了 `bonus_points`）。
> · 作廢儲值單：後台那支只做檢查（原因必填、點數用掉了擋下），實際動作仍是原本的 `topup_void_tx`；原因寫在反向流水的 `note`。
> · 一位會員的流水結餘：同一次結帳的幾筆 `created_at` 一樣（都是交易開始的時間）⇒ 照「儲值 → 贈點 → 其他」排再累加。
> · 🔴 ⓕ 紅的原因：`calc_topup_bonus_tx` 是 STABLE，同一句裡看的是那一句開始時的資料，看不到同一句裡剛刪掉的那一檔。
>   **驗證段裡「會寫入的函式」和「用 STABLE 函式查它的結果」要分成兩句寫**（同 12-13 應付那次的教訓）。

> ### 🆕 2026-12-23 增補 388（歸檔 `財產補上付款對象與廠牌`）
> **基準：`sql/applied/` 有 721 個檔案、public 函式 689 支**（只改資料）。驗證 6/6，提交後查過線上。
> · 付款對象多 7 家（言午設計、莉豐電器工程行、蔘天地餐飲設備、新世膜、南台灣、DADO、丁國益），類型都是「其他」。
> · 開店投資 55 筆有 52 筆填好付款對象；空著的 3 筆：滅火器（沒回答）、營業用電工程（個人師傅，不填）、店面租賃押金（等合約）。金額沒變（3,637,744）。
> · 財產卡廠牌補 6 張（華菱、四方城 ×2、LEADER 力頓 LD-300、銀豹、iPhone 12 Pro）。

> ### 🆕 2026-12-23 增補 387（歸檔 `財產卡改白話與付款對象`）
> **基準：`sql/applied/` 有 720 個檔案、public 函式 689 支**。驗證 5/5，提交後查過線上。
> · 新函式 `_fin_asset_supplier(財產)`：財產卡的供應商 ＝ 底下付款的付款對象（金額大的在前、「、」接），前端叫不到。`admin_fin_assets_tx`、`staff_scan_asset_tx` 改讀它；`fin_assets.supplier` 那一欄不再用。
> · `admin_fin_month_tx` 的開店投資、`admin_fin_assets_tx` 的每筆付款多回 `supplier`。
> · 資料：11 張財產卡與 11 筆開店投資備註改成白話（不寫編號、汰換、拆出、單據）；「智慧型手機（公務機）」改名「公務手機」。金額沒變。

> ### 🆕 2026-12-23 增補 386（歸檔 `電磁爐改全名`）
> **基準：`sql/applied/` 有 719 個檔案、public 函式 688 支**（只改資料）。驗證 3/3，提交後查過線上。
> · 兩台電磁爐（S01-LV-016、S01-LV-017）的財產卡名稱與開店投資那兩筆付款的名稱，改成全名「商用 4200 瓦電磁爐」；規格照舊「IH 爐」，金額沒變。

> ### 🆕 2026-12-23 增補 385（歸檔 `財產卡說明與付款備註不重複`）
> **基準：`sql/applied/` 有 718 個檔案、public 函式 688 支**（只改資料）。驗證 5/5，提交後查過線上。
> · 財產卡 15 張：廠牌搬到 `fin_assets.brand_model`（iPhone、新世膜、小米、啟點 ×3）；`spec` 只留規格（電磁爐寫「IH 爐」，IH 不是廠牌），講錢的話（運費、補助、怎麼拆單）拿掉。
> · 開店投資付款備註 10 筆：只寫廠牌或跟財產卡重複的清掉，還有備註的剩 13 筆（都是「這筆錢怎麼來的」）。金額沒變（3,637,744）。

> ### 🆕 2026-12-23 增補 384（歸檔 `費用名稱跟著品項走`）
> **基準：`sql/applied/` 有 717 個檔案、public 函式 688 支**。驗證 5/5，提交後查過線上（名稱對不上 0 筆、費用總額沒變）。
> · 新函式 `_inv_entry_name(費用)`（進貨單來的費用名稱怎麼組，只有這一份；前端叫不到）、`_inv_item_rename_sync()` ＋ 觸發器 `trg_inv_items_rename_sync`（品項改名或改單位 ⇒ 進貨明細與費用名稱一起改）；索引 `ix_inv_receipt_lines_fin_entry`。
> · `admin_fin_save_entry_tx`：進貨單來的費用名稱有改就擋（`name_locked`），只有「一行、沒有品項」的可以改，明細跟著改；`admin_fin_range_tx` 的 receipt 多回 `name_lock`。
> · 資料：「鑰匙圈」→「MAYU 鑰匙圈 1,000 個」；兩筆「衛生紙（包數不明）、擦手紙 1 串」的括號搬到備註。

> ### 🆕 2026-12-23 增補 383（歸檔 `開店投資也有備註與兩筆更正`）
> **基準：`sql/applied/` 有 716 個檔案、public 函式 686 支**。驗證全過，提交後查過線上。
> · 開店投資 20 筆名稱的括號搬到 `fin_entries.memo`（兩組用「；」接）；`admin_fin_month_tx`（開店投資）、`admin_fin_assets_tx` 多回 memo。2025/06/03 紙杯 50 個改旺來昌；會員卡 2024/12/28 是 1,000 張。

> ### 🆕 2026-12-23 增補 382（歸檔 `費用多一格備註`）
> **基準：`sql/applied/` 有 715 個檔案、public 函式 686 支**。驗證全過，提交後查過線上。
> · `fin_entries.memo`（≤200 字）＝備註；`note` 照舊是名稱。名稱最後面那組括號 317 筆搬過去（含運費、實發、包數不明…），品名本身的括號與開店投資不動。
> · `admin_fin_save_entry_tx` 多 `p_memo`（沒送不動、空白清掉）；清單、匯出、每月固定帶入都帶備註；財產登記維修：廠商在付款對象名單上就填付款對象，不在就寫備註。

> ### 🆕 2026-12-23 增補 381（歸檔 `帳單發票號碼可以日後補`）
> **基準：`sql/applied/` 有 714 個檔案、public 函式 686 支**。驗證 3/3，提交後查過線上。
> · 月結帳單沒有發票號碼也能登記（`admin_inv_bill_save_tx` 拿掉 need_invoice）；新函式 `admin_inv_bill_invoice_tx(帳單, 號碼)` 補上或改掉，進貨單與費用的憑證跟著改，付過款的也能補。

> ### 🆕 2026-12-23 增補 380（歸檔 `紙杯改旺來昌與會員卡統一名稱`）
> **基準：`sql/applied/` 有 713 個檔案**。結構不變，只動資料。驗證 4/4，提交後查過線上：2026/01/26 的 50 個紙杯改旺來昌（統一發票、稅 5），「會員卡 2,000 張（啟點）」改「會員卡 2,000 張」。

> ### 🆕 2026-12-23 增補 379（歸檔 `應付的進貨單列出品項`）
> **基準：`sql/applied/` 有 712 個檔案、public 函式 685 支**。驗證全過，提交後查過線上。
> · 新函式 `_inv_receipt_items(進貨單)`：一張進貨單的品項與數量組成一行（前端叫不到）；`admin_inv_payables_tx` 的每張進貨單多回 `items`。

> ### 🆕 2026-12-23 增補 378（歸檔 `登記代辦與公證費補上付款對象`）
> **基準：`sql/applied/` 有 711 個檔案**。結構不變，只動資料。驗證 4/4，提交後查過線上；名單 46 家（多林木吟記帳事務所、鼓山美術聯合事務所）。

> ### 🆕 2026-12-23 增補 377（歸檔 `維修保險簽證補上付款對象`）
> **基準：`sql/applied/` 有 710 個檔案**。結構不變，只動資料。驗證 5/5，提交後查過線上；函式 684 支、名單 44 家（多吉安工程、泰安產物保險、示成手機醫院、冰友冷凍、高雄銀行）。
> · 12 筆 46,473 元補上付款對象，財產卡維修紀錄的「找誰修」（`fin_asset_events.vendor`）7 筆同步填好。

> ### 🆕 2026-12-23 增補 376（歸檔 `合買的11筆拆開`）
> **基準：`sql/applied/` 有 709 個檔案**。結構不變，只動資料。驗證 8/8，提交後查過線上；函式 684 支、品項 121 個（多煮紅茶的鍋子、雪平鍋、糖桶、冷水壺、陶瓷湯匙）。
> · 自由店費用 1,338 → 1,345 筆，合計維持 7,058,588 元。名稱有頓號而沒拆的都拆完了；同一張單買好幾樣的，費用仍是一筆、金額看進貨單明細。

> ### 🆕 2026-12-23 增補 375（歸檔 `付款對象多一個類型KOL`）
> **基準：`sql/applied/` 有 708 個檔案**。驗證 3/3，提交後查過線上；函式數不變（684 支）、名單 39 家。
> · `inv_suppliers.payee_kind` 多一個值 `kol`（存檔函式同步）；「KOL 伯夷」改名「伯夷」，伯夷、高雄點類型改 KOL。

> ### 🆕 2026-12-23 增補 374（歸檔 `罰鍰車馬費與福利補上付款對象`）
> **基準：`sql/applied/` 有 707 個檔案**。結構不變，只動資料。驗證 4/4，提交後查過線上；名單 39 家。
> · 罰鍰、WorkDo、車馬費、氣球 11 筆 85,530 直接填付款對象；中秋禮盒（E3選物）、急救用品（丁丁藥局）3 筆 7,313 換成進貨單。車馬費、計程車資的名稱拿掉對象名字。自由店費用合計 7,058,588 不變。

> ### 🆕 2026-12-23 增補 373（歸檔 `麻將用品印刷文具補上付款對象`）
> **基準：`sql/applied/` 有 706 個檔案**。結構不變，只動資料。驗證 5/5，提交後查過線上；名單 32 家。
> · 麻將用品、印刷品、文具 24 筆 52,229 換成進貨單 18 張；影印、形象攝影、防翻群機器人、KOL 7 筆 25,666 直接填付款對象。新增大創、健豪、健大鎖印行（進貨）、晴宏影印、多點影像、高雄點（其他）。
> · 改名：價目牌 → 客製小物價格牌；高雄點 IG、FB 廣告 → KOL 社群宣傳貼文（IG、FB）。自由店費用合計 7,058,588 不變。

> ### 🆕 2026-12-23 增補 372（歸檔 `MAYU總部與中華電信`）
> **基準：`sql/applied/` 有 705 個檔案**。結構不變，只動資料。驗證 4/4，提交後查過線上；名單 26 家。
> · 付款對象「MAYU 大順店」改名「MAYU 總部」（類型仍是進貨，49 張進貨單跟著改名）；加盟月費 26 筆記給它。新增中華電信（電信），網路與公務手機 60 筆記給它。自由店費用合計 7,058,588 不變。

> ### 🆕 2026-12-23 增補 371（歸檔 `修繕零件補上跟誰買`）
> **基準：`sql/applied/` 有 704 個檔案**。結構不變，只動資料。驗證 3/3，提交後查過線上。
> · 修繕費 6 筆 2,285 換成進貨單：延長線、水龍頭零件是蝦皮；螺絲起子 2 筆是振宇五金；拉線器、排水管是小北百貨。自由店費用合計 7,058,588 不變。

> ### 🆕 2026-12-23 增補 370（歸檔 `供應商改成付款對象`）
> **基準：`sql/applied/` 有 703 個檔案**。驗證 5/5，提交後查過線上；函式數不變（684 支）、名單 25 家。
> · `inv_suppliers.payee_kind`（goods／landlord／utility／telecom／software／franchise／other，預設 goods；回傳與送出的鍵叫 `kind`）。進過貨、有品項或採購單的類型只能是 goods（回 `has_goods`）。
> · `subscriptions.supplier_id`：訂閱的付款對象；扣款記的費用不另外存，`admin_fin_range_tx`（doc.supplier）與 `_fin_export_core` 直接讀訂閱上的。`admin_subs_tx` 多回 `payees`。
> · 新增台灣電力公司、台灣自來水公司、Anthropic、OpenAI、Google、Gandi；電費 29、水費 2、Claude API 2 筆與 5 項訂閱已補。

> ### 🆕 2026-12-23 增補 369（歸檔 `燈泡與照明燈改成振宇五金`）
> **基準：`sql/applied/` 有 702 個檔案**。結構不變，只動資料。驗證 4/4，提交後查過線上；供應商 19 家（新增振宇五金）。
> · 燈泡 2 筆、照明燈 2 筆共 1,246 換成振宇五金的進貨單 4 張；425 那筆原名「員工烤肉照明燈」，從職工福利改成修繕費。自由店費用合計 7,058,588 不變。

> ### 🆕 2026-12-23 增補 368（歸檔 `麻將椅報廢3張與處分損失進每月損益`）
> **基準：`sql/applied/` 有 701 個檔案**。驗證 6/6，提交後查過線上；函式數不變（684 支）。
> · `_fin_pnl_core`：財產報廢或出售那個月，「還沒攤完的金額 − 賣價」算進 `dep`（損失正、利益負），另外回 `disp`（已含在 dep 裡，只給畫面標出來）。
> · 麻將椅 S01-FF-001 60 張拆成 57 張（148,974）與 S01-FF-002 3 張（7,841，2025/08/11 報廢，帳面 6,138）；補購 3 張 7,800 從費用改成財產 S01-LV-035。
> · 自由店費用合計 7,058,588、開店投資 55 筆 3,637,744。

> ### 🆕 2026-12-23 增補 367（歸檔 `A4立牌與標籤紙改成九乘九`）
> **基準：`sql/applied/` 有 700 個檔案**。結構不變，只動資料。驗證 5/5，提交後查過線上。
> · A4立牌、標籤紙 4 筆 510 換成九乘九的進貨單 3 張（九乘九共 20 張 4,766）；財產 S01-LV-033 滅火器單位改「支」。自由店費用合計 7,066,388 不變。

> ### 🆕 2026-12-23 增補 366（歸檔 `供應商只能從名單選`）
> **基準：`sql/applied/` 有 699 個檔案**。驗證 6/6，提交後查過線上；函式數不變（684 支）、供應商 18 家。
> · `_fin_supplier_id(p_org, p_name)` 只找不新增（舊的三個參數那一版已刪）；`admin_fin_save_entry_tx` 遇到名單上沒有的回 `no_supplier`。新增供應商只有「供應商」那一頁。

> ### 🆕 2026-12-23 增補 365（歸檔 `手動登記的費用可以填供應商`）
> **基準：`sql/applied/` 有 698 個檔案**。驗證 10/10，提交後查過線上；函式 +1（684 支）。
> · `fin_entries.supplier_id`（只給手動登記的；進貨單、退貨單來的看單子）；`admin_fin_save_entry_tx` 多 `p_supplier`（名稱；null ＝ 不動、空字串 ＝ 拿掉）。
> · `admin_fin_range_tx` 每筆回 `supplier`、`admin_fin_month_tx` 回 `suppliers`、`_fin_recall` 帶供應商、`_fin_carry` 供應商跟著帶、`_fin_export_core` 三種來源都有供應商。
> · 同日接著跑 `供應商只能從名單選`（增補 366）：`_fin_supplier_id` 改成只找不新增。

> ### 🆕 2026-12-23 增補 364（歸檔 `名稱拿掉付款日與疏通劑`）
> **基準：`sql/applied/` 有 697 個檔案**。結構不變，只動資料。驗證 5/5，提交後查過線上。
> · 電費、勞健保、店租、加盟月費 44 筆名稱拿掉付款日；2025/05/22 的 184 改成小北百貨的進貨單「疏通劑 1 瓶」（新增非庫存品項）。自由店費用合計 7,066,388 不變。

> ### 🆕 2026-12-23 增補 363（歸檔 `水龍頭更換與製冰機疏通拆開`）
> **基準：`sql/applied/` 有 696 個檔案**。結構不變，只動資料。驗證 4/4，提交後查過線上。
> · 2026/04/20 的 1,200 拆成水龍頭更換 800（修繕費）與製冰機管路疏通 400（清潔）；2024年9月網路月租費名稱拿掉付款日。

> ### 🆕 2026-12-23 增補 362（歸檔 `A4立牌與標籤紙拆開`）
> **基準：`sql/applied/` 有 695 個檔案**。結構不變，只動資料。驗證 4/4，提交後查過線上。
> · 立牌三筆統一叫「A4立牌」（印刷品，420）；2025/02/04 拆出「標籤紙」90（文具用品），金額推估，合計 510 不變。

> ### 🆕 2026-12-23 增補 361（歸檔 `整理手動登記的費用`）
> **基準：`sql/applied/` 有 694 個檔案**。結構不變，只動資料。驗證 7/7，提交後查過線上。
> · 加盟月費、網路、公務手機 83 筆名稱補年月；小便斗清潔併成「小便斗疏通」；營業登記代辦移到律師及顧問；收納盒 3 筆移到麻將用品。
> · 工業電扇、雨傘架、滅火器、吸菸區窗簾（11,930）從費用改列財產清冊 S01-LV-031～034；新增供應商「九乘九」17 張 4,256（is_history）。自由店總支出 7,392,167 不變。

> ### 🆕 2026-12-23 增補 360（歸檔 `費用名稱拿掉供應商`）
> **基準：`sql/applied/` 有 693 個檔案**。驗證 6/6，提交後查過線上；函式數不變（683 支）。
> · `admin_inv_receipt_post_tx`、`admin_inv_return_save_tx` 記費用時名稱不再加「供應商：」；`admin_fin_range_tx` 的退貨那一筆（`doc`）多回 `supplier`。
> · 現有 808 筆費用名稱拿掉前綴（合計 1,013,230 不變）。供應商一律從進貨單／退貨單查，不寫在名稱裡。

> ### 🆕 2026-12-23 增補 359（歸檔 `品項合併與進貨費用名稱統一`）
> **基準：`sql/applied/` 有 692 個檔案**。驗證 6/6，提交後查過線上；函式 +1（683 支）。
> · 新函式 `_inv_receipt_names(p_receipt, p_category)`：進貨單帶進每月費用的名稱（「水餃 10 包、…」）**全系統唯一一份**，前端叫不到；`admin_inv_receipt_post_tx` 改叫它，算不算庫存都寫數量、有千分位。要改寫法只改這一支。
> · 現有 292 筆費用照同一支重寫；品項「免洗湯匙」併進「元寶彎湯匙PS」；沙茶醬、醬油、番茄醬、辣椒醬的預設供應商改旺來昌。

> ### 🆕 2026-12-23 增補 358（歸檔 `面紙盒的供應商是蝦皮`）
> **基準：`sql/applied/` 有 691 個檔案**。結構不變，只動資料。驗證 3/3，提交後查過線上。
> · 新增供應商「蝦皮」（面紙盒 914）⇒ 每張進貨單都有供應商。

> ### 🆕 2026-12-23 增補 357（歸檔 `大順店的紙杯改叫MAYU紙杯`）
> **基準：`sql/applied/` 有 690 個檔案**。結構不變，只動資料。驗證 3/3，提交後查過線上。
> · 品項「紙杯」改名「MAYU 紙杯」（大順店 45 張）；另建「紙杯」接旺來昌 8 張。

> ### 🆕 2026-12-23 增補 356（歸檔 `還原歷史進貨_零碎耗材`）
> **基準：`sql/applied/` 有 689 個檔案**。結構不變，只動資料。驗證 6/6，提交後查過線上。
> · 自由店匯入的零碎耗材費用 55 筆 23,944 標刪除、換成進貨單 55 張；新增供應商「宜得利」與 21 個非庫存品項。**四種進貨、營業耗材、清潔用品的舊帳全部都有進貨單了**。

> ### 🆕 2026-12-23 增補 355（歸檔 `還原歷史進貨_紙杯吸管`）
> **基準：`sql/applied/` 有 688 個檔案**。結構不變，只動資料。驗證 6/6，提交後查過線上。
> · 自由店匯入的紙杯、吸管費用 86 筆 120,352 標刪除、換成進貨單 86 張（MAYU 大順店 45、旺來昌 39、志成 2）。新增非庫存品項：紙杯、杯蓋、紙碗、吸油紙、免洗湯匙、氣炸鍋紙、食物紙袋、免洗筷。

> ### 🆕 2026-12-22 增補 354（歸檔 `厚片與鑰匙圈改成跟MAYU大順店買`）
> **基準：`sql/applied/` 有 687 個檔案**。結構不變，只動資料。驗證 4/4，提交後查過線上。
> · 供應商「淘寶」改名「MAYU 大順店」（鑰匙圈 14,880）；2024/09/10 跟同行買的厚片 640 也掛上去 ⇒ 每張進貨單都有供應商了。

> ### 🆕 2026-12-22 增補 353（歸檔 `YouTube月租費改名`）
> **基準：`sql/applied/` 有 686 個檔案**。結構不變，只改 29 筆費用的名稱（「YouTube 月租費」→「YouTube Music Premium」，跟訂閱同名）。驗證 3/3，提交後查過線上。

> ### 🆕 2026-12-22 增補 352（歸檔 `還原歷史進貨_鍋燒`）
> **基準：`sql/applied/` 有 685 個檔案**。結構不變，只動資料。驗證 6/6，提交後查過線上。
> · 自由店匯入的鍋燒費用 16 筆 21,676 標刪除、換成進貨單 16 張（宵賈宵旺 7、合懋 7、全聯 2）。**四種進貨（餐點、飲料、零食、周邊）從此全部都有進貨單**，`admin_inv_overview_tx` 的 `backfill_n` ＝ 0。

> ### 🆕 2026-12-22 增補 351（歸檔 `還原歷史進貨_炸物醬料鑰匙圈`）
> **基準：`sql/applied/` 有 684 個檔案**。結構不變，只動資料。驗證 6/6，提交後查過線上。
> · 自由店匯入的炸物、醬料、鑰匙圈費用 100 筆 59,917 標刪除、換成進貨單 100 張（合懋 57、好市多 22、旺來昌 20、淘寶 1）；吸管、竹籤 936 改記營業耗材。
> · 新增供應商「好市多」「淘寶」，非庫存品項「吸管」「竹籤」「調味料」。四種進貨裡還沒補的只剩鍋燒 16 筆 21,676。

> ### 🆕 2026-12-22 增補 350（歸檔 `還原歷史進貨_雞蛋青江菜`）
> **基準：`sql/applied/` 有 683 個檔案**。結構不變，只動資料。驗證 6/6，提交後查過線上。
> · 自由店匯入的雞蛋、青江菜費用 104 筆 13,817 標刪除、換成進貨單 104 張 13,257（尚青 97 張、全聯 7 張；數量照金額推估）。差的 560 是 2025/01/15 帳上打成 700、實際 140（使用者確認）。
> · 刪掉重複開的 `PR-S01-261216-0003`（160，使用者指定）。還沒補進貨單的剩 115 筆 81,292。

> ### 🆕 2026-12-22 增補 349（歸檔 `還原歷史進貨_全聯零食`）
> **基準：`sql/applied/` 有 682 個檔案**。結構不變，只動資料。驗證 5/5，提交後查過線上。
> · 自由店匯入的零食費用 42 筆 6,212 標刪除、換成全聯進貨單 42 張（`is_history`，84 包，包數照金額推估）記的。還沒補進貨單的剩 219 筆 95,109。

> ### 🆕 2026-12-22 增補 348（歸檔 `現金與銀行`）
> **基準：`sql/applied/` 有 681 個檔案**。驗證 6/6 ＋ 行為 10/10（`sql/checks/2026-12-22_驗現金與銀行.sql`，回滾後三張表 0 列），提交後查過線上；`public` 表 134 張、函式 682 支。
> · 新表 `cash_accounts`（`store_id` 空的＝總部）、`cash_balances`（主鍵 `account_id, on_date`，一天一筆，刪帳戶時一起刪）、`cash_plans`（預計的收支，負的＝要付；`every` 空的或 `month`）；`orgs.cash_floor` ＝ 安全存量，0＝沒設。三張 RLS 開、0 policy。**不進損益**。
> · 🔴 `_cash_events(p_org, p_upto)` 是「接下來要付什麼」唯一一份，前端叫不到：廠商帳單（過期算今天）、每月固定（跟 `_fin_carry` 同一套日期）、訂閱、薪水（`c_payday` ＝ 7，付上個月的）、勞健保（下個月底）、其他費用與營收（近 3 個完整月份平均，一週一筆）、自己加的。新增一種固定來源時，要同時從「其他費用」的平均裡扣掉，不然會算兩次。
> · 新函式 `admin_cash_tx`／`admin_cash_account_save_tx`／`admin_cash_account_delete_tx`／`admin_cash_update_tx`／`admin_cash_plan_save_tx`／`admin_cash_plan_delete_tx`／`admin_cash_floor_tx`：`can('finance.read／write')`、只給 authenticated。

> ### 🆕 2026-12-22 增補 347（歸檔 `掃發票帶入_品名與統編對照`）
> **基準：`sql/applied/` 有 680 個檔案**。驗證 5/5 ＋ 行為 8/8（`sql/checks/2026-12-22_驗掃發票帶入.sql`，回滾後查過兩張表 0 列、沒有測試進貨單），提交後查過線上；`public` 表 131 張、函式 674 支。
> · 新表 `inv_vendor_names`（哪一家供應商的發票上寫什麼 → 哪個 `inv_items`；`per` ＝ 發票上 1 個等於幾個品項單位；`(supplier_id, src_text)` 唯一）、`inv_vendor_bans`（賣方統編 → 供應商，`(org_id, ban)` 唯一；連鎖店分店統編不同，所以不只看 `inv_suppliers.tax_id`）。兩張 RLS 開、0 policy。
> · 🔴 品項名稱用自己的，發票上的名稱只當對照，不要拿發票品名當品項名。
> · 新函式 `admin_inv_scan_lookup_tx(p_store, p_ban, p_invoice_no, p_supplier)`：掃完先查（認供應商、這家的對照、`dup` 這張發票登記過沒有）；`admin_inv_scan_learn_tx(p_receipt, p_ban, p_names)`：入庫成功後記住，品項讀那張進貨單那一行實際存的 `item_id`，不收前端說的。權限 `_inv_can`、只給 authenticated。
> · 入庫函式 `admin_inv_receipt_post_tx` 沒有改。

> ### 🆕 2026-12-22 增補 346（歸檔 `合約與到期`）
> **基準：`sql/applied/` 有 679 個檔案**。驗證 6/6 ＋ 行為 13/13（`sql/checks/2026-12-22_驗合約與到期.sql`，回滾後查過三張表 0 列），提交後查過線上；`public` 表 129 張、函式 671 支。
> · 新表 `contracts`（店租約、保險、加盟、證照、電信、其他；`store_id` 空的＝總部；軟刪除）、`contract_terms`（續約前的每一期）、`contract_files`（檔案在 `asset-files`）。三張 RLS 開、0 policy、前端不能直接碰。**不記帳**，損益不讀它。
> · 🔴 `contracts.due_on` 是資料庫自己算的欄位（`end_on - coalesce(notice_days, 0)`）：「哪天之前要處理」只有這一個答案，合約頁與首頁都讀它。
> · 新函式 `admin_contracts_tx`／`admin_contract_save_tx`／`admin_contract_renew_tx`／`admin_contract_delete_tx`／`admin_contract_file_add_tx`／`admin_contract_file_delete_tx`：`can('finance.read／write')`、只給 authenticated。
> · `_asset_file_ok` 多認 `<機構>/contracts/<合約>/<檔名>`（刻意不看合約有沒有刪除：刪掉合約之後前端才來刪檔案）；`admin_home_tx` 的 `todo` 多 `contracts`：`{ n, late, first, first_on }`，過期或 60 天內要處理的。兩支簽名不變。

> ### 🆕 2026-12-22 增補 345（歸檔 `串接服務加叫貨小幫手額度`）
> **基準：`sql/applied/` 有 678 個檔案**。驗證 6/6，提交後查過線上（兩列、限制 1 或 2、串接服務 7 列）。
> · `line_quota_status` 的 CHECK 從 `id = 1` 放寬成 `id in (1, 2)`：1 ＝ MIGI 咪吉麻將（客人用），2 ＝ 叫貨小幫手。`line_quota_due_tx`／`line_quota_report_tx` 照舊只認 1。
> · 新函式 `order_bot_quota_report_tx(p_type, p_cap, p_used, p_error)`：只給 service_role，Edge Function `order-bot` 傳完叫貨單、打開供應商頁時回報進 id = 2。
> · 新函式 `_order_bot_quota_item()`：串接服務「叫貨小幫手｜推播額度（本月）」那一列，≥ 80% 留意、用完要處理；`_integration_checks()` 在最後 return 前接上它。

> ### 🆕 2026-12-22 增補 344（歸檔 `首頁接健康檢查與串接服務的紅燈`）
> **基準：`sql/applied/` 有 677 個檔案**。驗證 5/5（含假資料正對照），提交後查過線上。
> · `admin_home_tx` 的 `todo` 多 `health`／`integrations`：`{ bad, warn, first }`，只數 `_health_checks()`／`_integration_checks()` 的結果，判斷不另寫一份。簽名不變。

> ### 🆕 2026-12-22 增補 343（歸檔 `作廢的訂單記在作廢那天`）
> **基準：`sql/applied/` 有 676 個檔案**。驗證 4/4 ＋ 行為 5/5（`sql/checks/2026-12-22_驗作廢記在作廢那天.sql`，回滾後查過），提交後查過線上。
> · `_fin_pnl_core`：付過款、之後作廢（有 `voided_at`）的單，付款那個月記正的、作廢那天的營業日所在月份記負的（金額、折扣、各營收類別）。沒有作廢時間的舊單、上線日之前付款的單照舊不算。簽名不變。

> ### 🆕 2026-12-21 增補 342（歸檔 `損益表細項加總`）
> **基準：`sql/applied/` 有 675 個檔案**。驗證 3/3（今年全公司費用細項加總 2,794,150 ＝ 大類加總），提交後查過線上。
> · 新函式 `admin_fin_item_totals_tx(p_store, p_from, p_to)`：DEFINER、`can('finance.read')`、只給 authenticated。回 `rows: [{ month, code, amount }]` ＝ 每個細項每個月的費用加總。
> · `p_store` 給 null ＝ 全公司，範圍跟 `_fin_pnl_core` 一樣（沒刪除的門市，虛擬門市只算總部）⇒ 細項加起來等於大類。每月損益的損益表展開細項讀它；每月費用登記照舊讀 `admin_fin_range_tx`。

> ### 🆕 2026-12-21 增補 341（歸檔 `預算回傳各大類變動比例` ＋ `預算變動比例修正全固定的大類`）
> **基準：`sql/applied/` 有 674 個檔案**。驗證 4/4 ＋ 4/4，提交後查過線上（版本 1、修正在、authenticated 有）。
> · `admin_fin_budget_tx` 多回 `vshare`：`{ 大類代碼: 變動比例 0～1 }` ＝ 近 12 個月實際費用裡細項設成「變動」的金額占比；那段期間完全沒費用才看細項設定的個數。預算頁用它算打平營收與安全邊際。
> · 🔴 第一版錯：全部是固定費用時 `sum(...) filter (where 變動)` 是 null 不是 0 ⇒ 退回看細項個數（自由店管理被算成 60%、人事 12.5%）。第二份把那一段 coalesce 成 0。

> ### 🆕 2026-12-21 增補 340（歸檔 `修改店員_原地改姓名角色門市`）
> **基準：`sql/applied/` 有 672 個檔案**。驗證 6/6 ＋ 行為 11/11（`sql/checks/2026-12-21_驗修改店員.sql`，回滾後查過沒留東西），提交後查過線上；`public` 函式 662 支。
> · 新函式 `admin_update_staff_tx(p_staff_id, p_store_id, p_role, p_name)`：`can('staff.write')`、DEFINER、只給 authenticated；**原地改那一列**（staff_id 不變），`updated_by` 從登入身分取。
> · 🔴 不用 `grant_staff_tx` 改門市：它用「會員＋門市」找列，換門市會多建一列新的 staff_id，過去的操作紀錄跟新身分斷開。
> · 擋：姓名必填、角色四種、門市要是本機構還在的、**不能改自己的角色**（改姓名可以）、同一位會員同一間店只能一列。

> ### 🆕 2026-12-21 增補 339（歸檔 `兩平上座率改名打平上座率`）
> **基準：`sql/applied/` 有 671 個檔案**。只換給人看的字。驗證 3/3，提交後查過線上。
> · `_daily_report_payload`（LINE 日報「（打平 42%」）、`admin_set_report_target_tx`、`admin_fin_budget_save_tx`（錯誤訊息）「兩平」→「打平」；欄位名 `breakeven_occupancy` 不改。
> · ⏸ 打平上座率自動算刻意沒做：系統只記到全店約 4% 的桌時，等正式上線（全部桌走 POS）再做。

> ### 🆕 2026-12-21 增補 338（歸檔 `預算`）
> **基準：`sql/applied/` 有 670 個檔案**。驗證 6/6，提交後查過線上。
> · 新表 `fin_budgets`（store_id, month, line, amount；PK 三欄）：line ＝ `rev` 或費用大類代碼（`grp_*`）；RLS 開、0 policy。折舊與攤提不訂預算。
> · `report_targets.revenue_target` 刪掉 ⇒ 營收目標只在 `fin_budgets`（line `rev`）；`report_targets` 只剩兩平上座率。
> · `_ops_report_core` 的「本月營收目標」改讀 `fin_budgets`（只換那一行）；`admin_set_report_target_tx` 簽名不變，營收寫 `fin_budgets`。
> · 新函式 `admin_fin_budget_tx(store, from, to)`（can finance.read，store null ＝ 全部門市加總）、
>   `admin_fin_budget_save_tx(store, cells jsonb, breakeven)`（can target.write，amount null ＝ 刪那一格）；兩支 grant authenticated。

> ### 🆕 2026-12-20 增補 337（歸檔 `Claude與ChatGPT補上付款卡片`）
> **基準：`sql/applied/` 有 669 個檔案**。只改資料。驗證 3/3，提交後查過線上。
> · Claude Max 4～7 月 ⇒ 中信 MUJI 9097（使用者確認）；Claude 九筆全部有卡（9097 ×5、3779 ×4）。
> · ChatGPT Go 七筆 ⇒ 台新 Richart 7506（停用卡）；訂閱「目前用的卡」仍是 9119，12/23 起刷哪張待使用者確認。

> ### 🆕 2026-12-20 增補 336（歸檔 `補登Claude_API預付額度`）
> **基準：`sql/applied/` 有 668 個檔案**。只改資料。驗證 2/2，提交後查過線上。
> · 總部每月費用 2026/08/09 兩筆「Claude API 預付額度 US$5」各 $160（估計），憑證＝收據、附 Anthropic 收據號碼；不是訂閱（用完才再買）。

> ### 🆕 2026-12-20 增補 335（歸檔 `Claude訂閱記成富邦Costco卡`）
> **基準：`sql/applied/` 有 667 個檔案**。只改資料。驗證 4/4，提交後查過線上。
> · Claude Max：訂閱目前用的卡 ＝ 富邦 Costco 3779；9～12 月四筆 ＝ 3779、8 月 ＝ 中信 MUJI 9097（依 Anthropic 收據）；4～7 月沒有收據，卡片留空。
> · 付款卡片現有四張：國泰 CUBE 9119、富邦 Costco 3779、中信 MUJI 9097、台新 Richart 7506（停用）。

> ### 🆕 2026-12-20 增補 334（歸檔 `訂閱頁人員回傳職稱`）
> **基準：`sql/applied/` 有 666 個檔案**。函式數不變。驗證 2/2，提交後查過線上。
> · `admin_subs_tx` 的 `staff` 每人多回 `role`；前端顯示「職稱 名字」（職稱中文照 `lib/staff.js` 的 `ROLE_LABEL`）。

> ### 🆕 2026-12-20 增補 333（歸檔 `Gandi網域記成國泰CUBE卡`）
> **基準：`sql/applied/` 有 665 個檔案**。只改資料。驗證 2/2，提交後查過線上。
> · Gandi 網域：訂閱目前用的卡、6/20 那筆扣款都設成國泰 CUBE 卡 9119（Gandi 後台只存這張 Visa，儲存日 6/20 ＝ 付款日）。

> ### 🆕 2026-12-20 增補 332（歸檔 `付款卡片持卡人連動人員`）
> **基準：`sql/applied/` 有 664 個檔案**。函式數不變。驗證 5/5，提交後查過線上。
> · `pay_cards.holder_staff_id`（→ `staff`）取代打字的 `holder`（已刪；唯一一張「執行長 黃偉晉」對到人員黃偉晉）。
> · `admin_pay_card_save_tx` 收 `p_data.holder_id`（要是同機構、沒刪的人員，否則 `bad_holder`）；`admin_subs_tx` 卡片回 `holder_id`。

> ### 🆕 2026-12-20 增補 331（歸檔 `訂閱自動記帳合併月結與卡片`）
> **基準：`sql/applied/` 有 663 個檔案**。函式數不變。驗證 3/3，提交後查過線上。
> · `_sub_post` 同時有增補 329 的「已結算月份 ⇒ 記在下一個未結算月份 1 號」與增補 330 的「扣款帶 `card_id`」。
> · 🔴 之後要改 `_sub_post` 一律從線上 `pg_get_functiondef` 撈，不要從 applied 的檔案複製（同一天兩份各自從舊版改，後跑的蓋掉先跑的）。

> ### 🆕 2026-12-20 增補 330（歸檔 `訂閱扣款各記一張卡`）
> **基準：`sql/applied/` 有 662 個檔案**。函式數不變（`admin_sub_charge_amount_tx` DROP 重建）。驗證 6/6，提交後查過線上。
> · `sub_charges.card_id`（→ `pay_cards`）：這一筆用哪張卡付的；現有 51 筆裡 41 筆照訂閱當時的卡帶入。
> · `admin_sub_charge_amount_tx(id, amount, p_card_id, p_set_card)`：`p_set_card = true` 才改卡（null ＝ 清掉），別的機構的卡回 `bad_card`。authenticated 才叫得到。
> · `admin_subs_tx` 每筆扣款多回 `card_id`。
> · 🔴 這一份的 `_sub_post` 蓋掉了增補 329（月結）加的「已結算月份改記下一個月」⇒ 合併版另一份 `訂閱自動記帳合併月結與卡片`。

> ### 🆕 2026-12-20 增補 329（歸檔 `月結與匯出`）
> **基準：`sql/applied/` 有 661 個檔案**。函式 645 → 659 支（新增 14 支，見下）。驗證 9/9 ＋ 行為 22/22（`sql/checks/2026-12-20_驗月結鎖帳.sql`，全部回滾），提交後查過線上。
> · 新表 `fin_close_state`（一間店一列：`closed_month` 已結到哪個月、`first_month` 第一次結算的月份）、`fin_close_log`（結算／重新打開的紀錄，含 snapshot 與原因，只增不改）。兩張都開 RLS、0 policy。
> · 擋寫入的觸發器：`trg_fin_entries_close_guard`（`_fin_entries_close_guard`）、`trg_inv_moves_close_guard`（`_inv_moves_close_guard`，台北日期）、`trg_fin_assets_close_guard`（`_fin_assets_close_guard`，只擋會改到已結算月份折舊的欄位）。擋的那句話由 `_fin_close_guard(store, date, what)` 組，財產另有 `_fin_close_asset_guard`。
> · 小工具：`_fin_closed_through(store)`（回月底日期，沒結過是 null）、`_fin_month_label(date)`。
> · 跳過已結算月份：`_fin_carry`（每月固定費用帶入）、`_sub_post`（訂閱扣款落在已結算月份 ⇒ 記在下一個未結算月份 1 號）。
> · `can('finance.reopen')` 只給 owner。
> · 給後台：`admin_fin_close_tx`、`admin_fin_close_month_tx`、`admin_fin_close_do_tx`、`admin_fin_reopen_tx`、`admin_fin_export_tx`（內部 `_fin_export_core`、`_fin_close_detail`，前端叫不到；`_fin_close_detail` 另授權給 `supabase_read_only_user`）。
> · 不鎖：POS 訂單、錢包（`live_from` 還沒設，POS 營收不進損益）。

> ### 🆕 2026-12-20 增補 328（歸檔 `訂閱扣款附帳單`）
> **基準：`sql/applied/` 有 660 個檔案**。函式 644 → 645 支（新增 `admin_sub_charge_file_tx`）。驗證 4/4，提交後查過線上。
> · `sub_charges` 多 `file_path`、`file_name`（一筆扣款一個檔）。檔案放 bucket `asset-files`，路徑 `<機構>/subs/<扣款>/<亂數>`。
> · `_asset_file_ok` 多一種：第二段是 `subs` ⇒ 扣款屬於這個機構＋`can('finance.write'／'finance.read')`；財產的三條原封不動。
> · `admin_sub_charge_file_tx(id, path, name)`：path 給 null ＝ 拿掉；回 `old_path` 讓前端刪舊檔。authenticated 才叫得到。
> · `admin_subs_tx` 多回 `org` 與每筆扣款的 `file`（`{path, name}`）。

> ### 🆕 2026-12-20 增補 327（歸檔 `Gandi網域改成付款日`）
> **基準：`sql/applied/` 有 659 個檔案**。只改資料。驗證 2/2，提交後查過線上。
> · Gandi 網域：扣款與每月費用 6/23 → 6/20（Gandi 帳單 2026062000038 的付款日；6/23 是電子發票開立日）、下次續約 2027/6/20、憑證備註補帳單編號。

> ### 🆕 2026-12-20 增補 326（歸檔 `補登Gandi網域訂閱`）
> **基準：`sql/applied/` 有 658 個檔案**。只新增資料，結構沒動。驗證 2/2，提交後查過線上。
> · `subscriptions` 一筆 Gandi 網域：記在總部、年繳台幣 744、下次 2027/6/23，卡片先空著。
> · 2026/6/23 一筆 744 進總部 `fin_entries`（`voucher = 'invoice'`、`voucher_note = 'BK03361224'`）。發票沒打統編，進項稅額不能扣抵（已提醒使用者）。

> ### 🆕 2026-12-20 增補 325（歸檔 `YouTube訂閱改用途`）
> **基準：`sql/applied/` 有 657 個檔案**。只改一格資料。驗證 1/1，提交後查過線上。
> · YouTube Music Premium 用途改成「店內音樂與電視 YouTube 播放」，仍記在自由店。⚠ 個人方案不含公開演出授權（已提醒使用者）。

> ### 🆕 2026-12-20 增補 324（歸檔 `補登ChatGPT訂閱`）
> **基準：`sql/applied/` 有 656 個檔案**。只新增資料，結構沒動。驗證 3/3，提交後查過線上。
> · `subscriptions` 一筆 ChatGPT Go：記在總部、台幣 270、每月 23 號、下次 2026/12/23，卡片先空著。帳單本來就是台幣 ⇒ 不標估計值。
> · 5/21、6/21 Plus 690，7/23～11/23 Go 270，共 7 筆扣款＋7 筆總部 `fin_entries`，合計 2,730（4/21 試用 $0 不記）。

> ### 🆕 2026-12-20 增補 323（歸檔 `補登Claude訂閱`）
> **基準：`sql/applied/` 有 655 個檔案**。只新增資料，結構沒動。驗證 3/3，提交後查過線上。
> · `subscriptions` 一筆 Claude Max：記在總部、USD 105（含 5% 稅）、每月 2 號、下次 2027/1/2，卡片先空著。先付再用 ⇒ 費用記在扣款日。
> · 4/18～12/2 共 9 筆扣款（全標估計值，1 美元暫用 32 元）＋ 9 筆總部 `fin_entries`，合計 26,531。

> ### 🆕 2026-12-19 增補 322（歸檔 `外幣訂閱估計值跟著實際扣款`）
> **基準：`sql/applied/` 有 654 個檔案**。函式數不變（只改內容）。驗證 3/3，提交後查過線上。
> · `admin_sub_charge_amount_tx`：填的是外幣訂閱最近的一筆扣款 ⇒ `subscriptions.twd` 改成這次的實際台幣（下次扣款日先記這個數）；台幣訂閱、較早的月份不動。
> · 一次對齊：Google Workspace 估計台幣 448 → 468（11 月實際扣款）。

> ### 🆕 2026-12-19 增補 321（歸檔 `補登Google_Workspace訂閱`）
> **基準：`sql/applied/` 有 653 個檔案**。只新增資料，結構沒動。驗證 3/3，提交後查過線上。
> · `subscriptions` 一筆 Google Workspace Business Standard：記在總部（`store_id` null）、USD 14、`anchor_day = 31`（月底）、下次 12/31、國泰 CUBE 卡 9119。
>   Google 用完再收（每月 1 號扣上個月）⇒ 費用照所屬月份記在月底。
> · 7～11 月 5 筆 `sub_charges`（全標估計值，1 美元暫用 32 元）＋ 5 筆總部 `fin_entries`（`source = 'sub'`）：202／224／224／427／448，合計 1,525。

> ### 🆕 2026-12-19 增補 320（歸檔 `總部記帳單位`）
> **基準：`sql/applied/` 有 652 個檔案**。函式 643 → 644 支（新增 `_hq_store`）。驗證 7/7，提交後查過線上。
> · `stores` 多一列「MIGI 總部」：`code = 'HQ'`、`store_type = '總部'`（CHECK 加了這個值）、`is_virtual = true`、`is_active = false`、掛總部法人。
>   POS／會員 App 的 `list_stores_tx` 只列 `is_active` ⇒ 看不到；後台記錢的頁面用前端 `finStores()` 才列出來。
> · `_hq_store(org)`（只有 postgres／service_role）找總部那一列。
> · 門市範圍加上總部（`not is_virtual or store_type = '總部'`）：`_fin_pnl_core`（p_store null ＝ 全公司，含總部）、`admin_fin_assets_tx`、`admin_fin_asset_save_tx`、`admin_fin_asset_move_tx`。
> · `_sub_post`：`store_id` 是 null（記在總部）的訂閱，扣款寫進總部的 `fin_entries`（之前不進任何損益）。
> · `admin_fin_pnl_tx` 多回 `hq`；選總部時沒有營收的月份 `src = 'hq'`、`rev_total = 0`。
> · 營收類別 `royalty_in`「權利金收入」（留給日後收加盟店月費，只有總部能選，前端過濾）。
> · 🔴 總部費用不分攤到門市（使用者）：門市損益、回本與預算都不含總部。

> ### 🆕 2026-12-19 增補 319（歸檔 `回本與預算`）
> **基準：`sql/applied/` 有 651 個檔案**。函式 641 → 643 支。驗證 5/5，提交後查過線上。
> · `fin_categories.pay_hourly`（薪資支出－兼職）`cost_behavior` 改成 `fixed`（使用者：24 小時營業、沒客人班也照排）。
> · 新增 `_fin_payback_core(org, store)`（只有 postgres／service_role）＋ `admin_fin_payback_tx(store)`（`can('finance.read')`，authenticated）：
>   回 `capex`（這間店開店投資合計、押金、各大類）與 `months`（營收、固定、變動、折舊；state ＝ done／pre／miss）。
>   營收與折舊直接讀 `_fin_pnl_core`；固定＋變動逐月等於每月損益費用 − 折舊。自由店：done 28、miss 1（本月）、pre 5（2024/03–07）。

> ### 🆕 2026-12-19 增補 318（歸檔 `補登自由店11月薪資`）
> **基準：`sql/applied/` 有 650 個檔案**。只新增資料，結構沒動。驗證 5/5，提交後查過線上。
> · 自由店 2026/11 人事 8 筆 128,018，都記在 11/30、`source = 'import'`：薪資支出－兼職 7 筆 119,030（一人一筆、應發）、
>   保險費－勞健保 1 筆 8,988（使用者：比照 9、10 月 ⇒ 繳費單 9,431 扣員工自付 443；11 月的繳費單還沒看到，金額不同再改這一筆）。
> · 補完之後 11 月：營收 323,098、費用 289,509（含折舊 53,319）、損益 33,589（10.4%）；主要成本 154,015，占營收 47.7%。

> ### 🆕 2026-12-19 增補 317（歸檔 `進貨明細回傳費用細項`）
> **基準：`sql/applied/` 有 649 個檔案**。函式仍 641 支（只改內容）。驗證 5/5，提交後查過線上。
> · `admin_inv_buys_tx` 每一行多回 `category_code`、`category`（`fin_categories.label`）—— 進貨統計的「分細項」與依品項的細項分組用。
>   簽名沒變；原本的呼叫點（進貨紀錄、叫貨統計、買過的東西）不讀這兩個鍵。12-19 已入庫的 1,066 行全部對得到細項。
> · ⚠ 這支一次最多回 2000 行：進貨統計期間選「全部」而超過時，最舊的會被切掉（到那時改成後端加總）。

> ### 🆕 2026-12-18 增補 316（歸檔 `每月固定費用舊月份也標固定`）
> **基準：`sql/applied/` 有 648 個檔案**。函式 640 → 641（新增 `_fin_series_key`）。驗證 6/6，提交後查過線上。
> · `admin_fin_range_tx` 每筆費用多回 `series`：這一筆勾了每月固定，或同店、同細項、同名稱（`_fin_series_key`＝去掉開頭年月與結尾括號）
>   在當天或之後有一筆勾了每月固定 ⇒ true。前端「每月固定」篩選與「固定」標籤看它；勾選框仍是 `is_fixed`。
> · 🔴 **不去補勾舊月份的 `is_fixed`**：勾了之後刪舊月份某一筆，`_fin_carry` 會以為漏了自動補回。`_fin_note_key` 不動（`_fin_carry` 在用）。
> · 12-18 標出 110 筆舊的（加盟月費 24、店租 30、公務手機月租費 28、網路月租費 28）。

> ### 🆕 2026-12-18 增補 315（歸檔 `YouTube舊費用改成訂閱記的`、`還原歷史進貨_小北百貨垃圾袋洗碗精`、`還原歷史進貨_小北百貨混在一起的14筆`）
> **基準：`sql/applied/` 有 647 個檔案**。只改資料，函式仍 640 支。三份驗證 3/3、4/4、5/5，提交後都查過線上。
> · 12-16 搬進「訂閱與月費」時掛上訂閱的 29 筆 YouTube 舊費用，來源從 import／carried 改成 sub（金額日期不動）。
>   🔴 每月費用頁與後端（存檔、刪除）都只認 `source = 'sub'` 才鎖住 ⇒ 以後把舊費用掛到訂閱上，**來源要一起改成 sub**。
> · 小北百貨再還原 69 張（單買垃圾袋、洗碗精 55 張 6,803；混在一起的 14 張 3,322，多 10 個品項）⇒ 小北百貨共 104 張 23,121、15 個品項。

> ### 🆕 2026-12-18 增補 314（歸檔 `小北百貨建檔與還原歷史進貨`）
> **基準：`sql/applied/` 有 644 個檔案**。只加資料，函式仍 640 支。驗證 6/6，提交後查過線上。
> 新供應商「小北百貨」＋ 5 個非庫存品項（衛生紙、擦手紙、洗碗精、碧麗珠、垃圾袋）；35 張歷史進貨單 12,996，舊費用換成進貨單記的。

> ### 🆕 2026-12-18 增補 313（歸檔 `還原歷史進貨_樂清`）
> **基準：`sql/applied/` 有 643 個檔案**。只加資料，函式仍 640 支。驗證 6/6，提交後查過線上（16 張 29,040、舊的 16 筆費用都標刪除）。
> 樂清 16 張歷史進貨單（is_history，不動庫存、不進應付），費用改由進貨單記：營業耗材 15 筆 16,511、清潔用品 16 筆 12,529。

> ### 🆕 2026-12-18 增補 312（歸檔 `樂清品項_尿石去除劑與精油芳香`）
> **基準：`sql/applied/` 有 642 個檔案**。只加資料，函式仍 640 支、沒有新表。驗證 3/3，提交後查過線上。
> 樂清多 7 個品項（尿石去除劑、精油芳香、洗手乳機台、洗手乳、酒精機、酒精除菌包、清菌酒精 4L），都是用品、非庫存、含稅、記清潔用品。

> ### 🆕 2026-12-17 增補 311（歸檔 `進貨單入庫後改收貨日與備註`）
> **基準：`sql/applied/` 有 641 個檔案**。函式 639 → **640 支**（新增 `admin_inv_receipt_edit_tx`，只給 authenticated）。驗證 6/6，提交後查過線上。
> `inv_receipts` 加 `edited_at`、`edited_by_staff_id`（入庫後最後一次改收貨日或備註；發票號碼不算）；`admin_inv_receipt_tx` 的 receipt 多回 `edited_at`、`edited_by`。
> 改收貨日 ⇒ 同一張的 `fin_entries.entry_date` 跟著改（`return_id is null` 的那幾筆）；`inv_moves` 只增不改，維持原本時間。擋：作廢、已在月結帳單、未來、晚於退貨日。

> ### 🆕 2026-12-17 增補 310（歸檔 `還原歷史進貨_可樂機原料`）
> **基準：`sql/applied/` 有 640 個檔案**。只改資料，函式仍 639 支、沒有新表。驗證 6/6，提交後查過線上。
> 太古可口可樂多 109 張歷史進貨單（`is_history = true`、428 行、483,995），舊費用「可樂機原料」109 筆標刪除、換成進貨單記的；庫存與應付都沒動。

> ### 🆕 2026-12-17 增補 309（歸檔 `擦手紙與紙巾改記營業耗材`）
> **基準：`sql/applied/` 有 639 個檔案**。只改資料，函式仍 639 支、沒有新表。驗證 4/4，提交後查過線上。
> 樂清擦手紙、柔拭紙巾兩個品項改記 `ops_supplies`，連同已開的採購單、進貨單明細與那筆 360 元費用。
> `inv_items.kind` 從這天起**畫面不再用**：存檔時前端照 `cost_category` 推（四個進貨細項對應 food／drink／snack／merch，其餘 supply），分組一律看 `cost_category`。

> ### 🆕 2026-12-16 增補 308（歸檔 `每家供應商各自的單價`）
> **基準：`sql/applied/` 有 638 個檔案**。函式共 639 支（多 `_inv_item_reprice`，前端叫不到），簽名都沒變、沒有新表。行為 5/5，提交後查過線上。
> `inv_items.buy_price` ＝ 跟**預設供應商**最近一次買的單價：`admin_inv_receipt_post_tx` 只有跟那家買才更新（原本不管跟誰買都蓋）、`admin_inv_receipt_void_tx` 退回前一次、`admin_inv_item_supplier_tx` 換家就跟著換並清掉搭贈；`admin_inv_overview_tx` 每個品項多回 `sup_prices`（供應商 id → 最近一次單價）。

> ### 🆕 2026-12-16 增補 307（歸檔 `訂閱改成設定每月扣款日`）
> **基準：`sql/applied/` 有 637 個檔案**。函式仍 638 支、簽名沒變。`admin_sub_save_tx` 收 `day`／`month`／`cancel_days`，下次扣款日由後端算；`admin_subs_tx` 多回 `day`、`cancel_days`。YouTube 29 筆扣款與每月費用搬到當月 1 號。行為 4/4，提交後查過線上。

> ### 🆕 2026-12-16 增補 306（歸檔 `訂閱與月費`）
> **基準：`sql/applied/` 有 636 個檔案**。函式共 638 支。驗證與行為 8/8，提交後查過線上。
> 三張新表（RLS 開、0 policy）：`pay_cards`（名稱＋末四碼，不存完整卡號）、`subscriptions`（store_id null ＝ 總部）、`sub_charges`（同一項同一天只有一筆，entry_id 指到每月費用）。
> `fin_entries.source` 多一種 `sub`；排程 `sub-charge` 每天台北 00:20 跑 `_sub_post()`。提醒天數只有 `_sub_notice` 一份（清單與首頁共用）。

> ### 🆕 2026-12-16 增補 305（歸檔 `退貨給廠商與店間調撥`）
> **基準：`sql/applied/` 有 635 個檔案**。函式共 630 支。驗證與行為 8/8，提交後查過線上（四張表 RLS 開、0 列；八支新函式只有 authenticated 叫得動）。
> - 新表 `inv_returns`、`inv_return_lines`、`inv_transfers`、`inv_transfer_lines`（0 policy）；單號 RT、TR
> - `fin_entries` 加 `return_id`、`transfer_id`，source 多 return、transfer，**這兩種金額可以是負的**；`inv_moves.type` 多 return_void
> - 新函式 `admin_inv_return_save／refunded／void_tx`、`admin_inv_transfers／transfer／transfer_save／receive／cancel_tx`
> - `admin_inv_receipt_tx` 多回 can_return、returns、每行 id 與 returned_qty；`admin_inv_receipts_tx` 多回 returned；`admin_fin_range_tx` 每筆多回 doc
>
> ### 🆕 2026-12-16 增補 304（歸檔 `提示文字老闆改執行長`）
> **基準：`sql/applied/` 有 634 個檔案**。15 支函式回給畫面的提示文字「老闆」改「執行長」，判斷、權限、簽名都沒變；role 的值照舊是 owner。驗證通過，提交後查過線上。
>
> ### 🆕 2026-12-16 增補 303（歸檔 `採購單進度帶職稱`）
> **基準：`sql/applied/` 有 633 個檔案**。`admin_inv_po_tx` 多回 `roles`（by／approved／called／ended／edited 各是什麼職稱），其他不變。驗證通過，提交後查過線上。
>
> ### 🆕 2026-12-16 增補 302（歸檔 `採購單叫貨前可以修改`）
> **基準：`sql/applied/` 有 632 個檔案**。驗證全過（行為 6/6），提交後查過線上。
> - `admin_inv_po_save_tx` 改簽名：`(p_store, p_supplier, p_expected, p_note, p_lines, p_expected_hour, p_id, p_ordered, p_ordered_hour)`，給 `p_id` 就是修改那一張（單號不變）。`p_ordered`、`p_ordered_hour` 不看，只為了舊畫面送來不出錯，之後可以收掉。
> - 能改的條件：pending／sent、`called_at` 與 `line_sent_at` 都空、沒有任何進貨單；`admin_inv_po_tx` 回 `can_edit`（同一個條件）、`edited_at`、`edited_by`。
> - `inv_pos` 加 `edited_at`、`edited_by_staff_id`，拿掉 `ordered_hour`。`ordered_on` 開單時是當天，真的叫貨那一刻改成那一天。
> - `_inv_po_order_text` 的時間：叫過了寫 `called_at`，還沒叫寫現在。
>
> ### 🆕 2026-12-15 增補 301（歸檔 `叫貨內容加採購人與手機`）
> **基準：`sql/applied/` 有 631 個檔案**。只改 `_inv_po_order_text`：單號移到門市與日期下面，最下面加採購人（開單的人的 staff.name）與手機（他的會員手機，沒有就帶門市電話）。驗證 2/2，提交後查過線上。
>
> ### 🆕 2026-12-15 增補 300（歸檔 `採購單叫貨與到貨加鐘點`）
> **基準：`sql/applied/` 有 630 個檔案**。驗證 3/3，提交後查過線上。
> - `inv_pos` 加 `ordered_hour`、`expected_hour`（0～23，空的＝沒指定；舊單都是空的）。
> - `admin_inv_po_save_tx` 改簽名：最後多 `p_ordered_hour int = null, p_expected_hour int = null`（舊版已 DROP，授權補回 authenticated）；同一天到貨的鐘點不能比叫貨早。
> - `admin_inv_po_tx` 多回這兩格；`_inv_po_order_text` 有鐘點就接在日期後面（12/15 23:00、希望 12/17 14:00 到貨）。
>
> ### 🆕 2026-12-15 增補 299（歸檔 `採購單記下叫貨時間`）
> **基準：`sql/applied/` 有 629 個檔案**。驗證 3/3，提交後查過線上。
> - `inv_pos` 加 `called_at`、`called_by_staff_id`：真的跟廠商叫貨的時間與誰叫的；空的＝還沒叫（舊單不回填）。
> - 🆕 `admin_inv_po_called_tx(p_id, p_called = true)`：標記已叫貨，false 是復原（已經傳進群組的不給復原）；只給 authenticated，門市範圍問 `_inv_can`。
> - `order_bot_sent_tx` 傳成功時一併記 `called_at`；`admin_inv_pos_tx`、`admin_inv_po_tx` 多回 `called_at`（後者多 `called_by`）。
> - `_inv_po_order_text` 重新排版：門市與日期／「・品名 × 數量 單位」／到貨、備註、單號，中間空一行。
> - 🔴 `status = 'sent'` 只代表可以收貨，不代表叫了貨；畫面的「待叫貨／已叫貨」看 `called_at`。
>
> ### 🆕 2026-12-15 增補 298（歸檔 `刪掉厚片沒分口味`）
> **基準：`sql/applied/` 有 628 個檔案**。只改資料：進貨品項「厚片（沒分口味）」刪掉（沒有任何單在用；使用者：「留著沒意義，厚片金額都不一樣」）。各口味 15 種照舊。驗證 2/2，提交後查過線上。
>
> ### 🆕 2026-12-15 增補 297（歸檔 `0910厚片改成巧克力`）
> **基準：`sql/applied/` 有 627 個檔案**。只改資料，結構沒變：補登的進貨單 `PR-S01-240910-0002` 口味改成巧克力厚片，每月費用那一筆名稱跟著改。驗證 3/3，提交後查過線上。
> - 品項「厚片（沒分口味）」從此沒有任何單在用（同日刪掉，見增補 298）。
>
> ### 🆕 2026-12-15 增補 296（歸檔 `叫貨小幫手_群組叫貨`）
> **基準：`sql/applied/` 有 626 個檔案**。表多 2 張、函式多 7 支（public 一般函式共 621 支）、`inv_pos` 多 3 欄；沒有改任何既有函式。驗證 6/6，提交後查過線上。
> - 🆕 `line_bot_groups`（`group_id` 主鍵，`C` ＋ 32 個十六進位字）：叫貨小幫手（另一個 LINE 官方帳號 `@949hsmkj`）加入過的群組；`left_at` 有值＝已經不在裡面。RLS 開、0 policy。
> - 🆕 `inv_supplier_groups`（主鍵 `supplier_id, store_id`）：這間店跟這家廠商的叫貨群組（跟客戶編號一樣跟著店）。RLS 開、0 policy。
> - 🆕 `inv_pos.line_sent_at`／`line_sent_by_staff_id`／`line_sent_n`：小幫手把這張採購單傳到群組的時間、誰按的、傳了幾次。
> - 🆕 `_inv_po_order_text(po)`：叫貨內容**唯一一份**（門市與日期、客戶編號、每一行、希望到貨日、備註、單號）；`_inv_po_qty(n)` 數量寫法（同前端 fmtQty）。
> - 🆕 後台三支（`authenticated`）：`admin_order_bot_tx(store)` 讀群組與綁定（`_inv_can`）、`admin_inv_supplier_group_tx(supplier, store, group)` 綁定或解除（`can('finance.write')`）、
>   `admin_inv_po_send_info_tx(po)` 叫貨內容＋會傳到哪個群組＋傳過沒有（`_inv_can`；等核准與已取消的 `can_send = false`）。
> - 🆕 只給服務身分兩支：`order_bot_group_tx(group, name, event)` 加入／離開群組、`order_bot_sent_tx(po, staff)` 傳成功後記一筆。Edge Function `order-bot` 在叫。
> - ⏳ 行為測試 `sql/checks/2026-12-15_驗叫貨小幫手.sql`（11 格）還沒跑；真的傳到 LINE 群組要等 Edge Function 部署、小幫手進群組後實機按一次。
>
> ### 🆕 2026-12-15 增補 295（歸檔 `POS賣出扣庫存與當下成本`）
> **基準：`sql/applied/` 有 625 個檔案**。函式多 6 支、觸發器多 2 個、`order_items` 多 1 欄。驗證 7/7，提交後查過線上。
> - 🆕 `order_items.unit_cost numeric(14,4)`：賣出當下一份的食材成本（結帳時蓋上去，之後不改；null ＝ 當時算不出來）。`v_real_order_items` 跟著多這一欄。舊訂單不補。
> - 🆕 `trg_order_items_stock`（`order_items` AFTER INSERT，statement 級）：記成本 ＋ 照 `product_recipes` 扣庫存（`inv_moves.type = 'sale'`、`ref_table = 'orders'`）。
>   只扣庫存品項、測試帳號的訂單不扣、帳面可以是負的；兩段各自包起來，出錯不擋結帳、記 `app_events` 的 `inv_error`。
> - 🆕 `trg_orders_void_stock`（`orders` 的 status：paid → void）：把這張訂單扣掉的加回去（`sale_void`），成本用當初扣的數字。
> - 🆕 `_product_unit_cost(product, store)`：一份成本唯一一份算法；`_inv_item_cost(item)`：品項進貨單價攤掉買幾送幾（`admin_product_items_tx` 改叫它，簽名不變）。
> - 🆕 `admin_inv_moves_tx(store, item, limit)`：後台讀一個品項的異動紀錄（`_inv_can`）；`_inv_log_error`。內部用的 5 支前端都叫不到。
> - `_health_checks`：`inv_` 開頭的錯誤在畫面上寫「庫存」（只多一個分支）。
> - 行為 10/10（`sql/checks/2026-12-14_驗POS賣出扣庫存.sql`，含「故意讓扣庫存失敗 ⇒ 訂單照樣成立」），回滾後查過線上沒留樣本。
>
> ### 🆕 2026-12-14 增補 294（歸檔 `商品庫存消耗說明改一句`）
> **基準：`sql/applied/` 有 624 個檔案**。只改 `product_recipes` 的資料表說明一句（「賣一份會消耗哪些品項」），結構與行為都沒變。驗證 3/3，提交後查過線上。
> - 全資料庫的說明與函式都沒有舊名字了 —— 增補 293 那份的驗證 ⑥ 印紅就是被舊的那句說明觸發的。
> - ⚠ 不要再重跑增補 293 那一份：它會把說明寫回舊的那句。
>
> ### 🆕 2026-12-14 增補 293（歸檔 `商品庫存消耗改名`）
> **基準：`sql/applied/` 有 623 個檔案**。只改文字，結構與行為都沒變。提交後查過線上。
> - 管理後台商品卡片那一區定名「**庫存消耗**」（原本叫「一份用掉」；程式代號 `product_recipes`、`p_uses`、`bad_uses` 照舊）。
> - `admin_upsert_product_tx`：回給畫面的 5 句訊息與 1 行註解換成新名字（`CREATE OR REPLACE`，簽名與授權不變）；全庫沒有函式還寫舊名字。
> - `product_recipes` 的表說明與 `yield` 欄位說明改寫。⚠ 表說明裡「賣一份用掉哪些品項」是一般句子，不是舊名字 —— 那份 SQL 的驗證 ⑥ 因此印紅，不是漏改。
>
> ### 🆕 2026-12-14 增補 292（歸檔 `優惠券好處說明與招待只送一份`）
> **基準：`sql/applied/` 有 622 個檔案**。函式多 1 支、其餘簽名都沒變。驗證 4/4 ＋ 行為 5/5（`sql/checks/2026-12-14_驗優惠券招待只送一份.sql`），提交後查過線上。
> - 🆕 `_coupon_benefit(coupon_id)`：優惠券好處說明的**唯一來源**（「飲料免費招待 1 杯」「當日暢打不限時數」「餐飲 85 折，滿 $200 可用」）；前端直接叫不到。
>   `pos_quote_tx` 的 coupon_options、`pos_member_detail_tx`、`get_wallet_tx`、`admin_list_coupons_tx` 都多回 `benefit`。
> - `_cart_pricing`：免費券一張只免 **1 份**（適用範圍裡最貴的那一份；原本整個範圍全免）。
> - `_auto_coupons`：多一類「指定商品免費券」也自動用；四類各最多一張。
> - `get_wallet_tx` 不再列出過期或用過的券。
>
> ### 🆕 2026-12-14 增補 291（歸檔 `乾麵改成80元`）
> **基準：`sql/applied/` 有 621 個檔案**。只有資料：`FNB-MEAL-ZHAJ` 炸醬乾麵、`FNB-MEAL-MALA` 椒麻乾麵 100 → 80（牛肉麵 160 沒動），結構沒變。提交後查過線上。
>
> ### 🆕 2026-12-14 增補 290（歸檔 `同名商品只能有一個`）
> **基準：`sql/applied/` 有 620 個檔案**。索引 176 → **177**。驗證 4/4 ＋ 行為 7/7（`sql/checks/2026-12-14_驗同名商品擋下.sql`），提交後查過線上（測試沒留東西）。
> - 唯一索引 **`uq_products_name (org_id, btrim(name)) where deleted_at is null`**：同名的商品只能有一個（停用的也算、刪掉的不算）。
> - `admin_upsert_product_tx` 多一道同名檢查，回 `dup_name`，訊息寫出原本那一個的貨號（簽名不變）；兩人同時建由索引擋下，一樣回 `dup_name`。
>
> ### 🆕 2026-12-14 增補 289（歸檔 `厚片各口味上POS`）
> **基準：`sql/applied/` 有 619 個檔案**。`product_taxonomy` 多一個子類 `TST`「厚片」（排在甜點後面，POS 多一個分頁）；
> `products` 多 15 個 `FNB-TST-*`（一種口味一個，都 60 元，品名跟 `inv_items` 同名），`FNB-DES-TOAST` 停用；
> `product_recipes` 15 列（每種口味 ＝ 自己那個品項 1 片做 1 份）。驗證 6/6（跑了兩次：第一次那張表還沒有），提交後查過線上（POS 清單 15 種）。
>
> ### 🆕 2026-12-14 增補 288（歸檔 `商品一份用掉與毛利`）
> **基準：`sql/applied/` 有 618 個檔案**。表 113 → **114**、函式 606 → **607**。驗證 6/6 ＋ 行為 8/8（`sql/checks/2026-12-14_驗商品一份用掉.sql`），提交後查過線上（測試沒留東西）。
> - 新表 **`product_recipes`**（RLS 開、0 policy）：`product_id`／`line_no`／`item_id`（→ `inv_items`）或 `item_group`（同一類任一種，存名稱尾字，例「厚片」）恰好一個／`yield`（一個單位做幾份）。
>   《進銷存系統設計》第八節那一張表，日後 POS 結帳扣庫存也讀它。寫入只走存商品那一支。
> - `admin_upsert_product_tx` 多第 14 個參數 **`p_uses jsonb default null`**（DROP 重建、已補 GRANT）：null＝不動、陣列＝整組換掉、`[]`＝清掉；
>   元素 `{ item: 品項 uuid 或 'g:尾字', yield }`。先整組檢查完才動商品（這支失敗是回 `ok:false`）。
> - `admin_list_products_tx` 每個商品多回 `uses`。
> - 新函式 **`admin_product_items_tx()`**（`can('product.write')`）：每個品項 `key／name／unit／supplier／active／is_stock／cost／q12／p12／a12`；
>   `cost` ＝ `buy_price` 把買幾送幾攤進去（40 元買 25 送 1 ⇒ 38.4615），後三個是近 12 個月進了多少、其中花錢買的、付了多少。
> - 成本與毛利的加減乘除在前端 `migi-admin/src/lib/margin.js`（有測試）；「哪些品項算同一類」只有 `turnover.js` 的 `groupItems` 一份定義。
>
> ### 🆕 2026-12-14 增補 287（歸檔 `本季延長到2027年6月底`）
> **基準：`sql/applied/` 有 617 個檔案**。只有資料：`rank_seasons` 剩一列 —— 2026H2「2026–2027 段位賽」2026-07-01 → 2027-07-01（不含），2027H1 刪除；結構沒變。
>
> ### 🆕 2026-12-14 增補 286（歸檔 `馬芬厚片分口味`）
> **基準：`sql/applied/` 有 616 個檔案**。只有資料：新增 19 個口味品項（「巧克力厚片」…，4 個停用），馬芬 27 張歷史單換成 213 行；原本的「厚片」改名「厚片（沒分口味）」並停用。
>
> ### 🆕 2026-12-14 增補 285（歸檔 `還原歷史進貨_馬芬厚片`）
> **基準：`sql/applied/` 有 615 個檔案**。只有資料：馬芬厚片 27 張＋跟同行買 1 張，共 1,860 片 36,005（運費 960），結構沒變。
>
> ### 🆕 2026-12-13 增補 284（歸檔 `還原歷史進貨_水餃`）
> **基準：`sql/applied/` 有 614 個檔案**。只有資料：友利水餃 37 張 424 包 77,880、自由黃昏市場水餃攤 6 張 18 包（推估）3,145，結構沒變。
>
> ### 🆕 2026-12-13 增補 283（歸檔 `應付與付款排程`）
> **基準：`sql/applied/` 有 613 個檔案**。
> 新表 `inv_bills`（0 policy；status open／paid／cancelled、period_on 結帳日、amount、due_on、paid_on、pay_method）；`inv_receipts` 加 `bill_id`、`pay_later`（觸發器 `trg_inv_receipts_pay_later` 照入庫當下供應商是不是月結寫，歷史進貨一律 false）；
> `inv_suppliers` 加 `close_day`／`pay_month`／`pay_day`（31 ＝ 月底；`pay_days` 停用）。新函式 10 支（共 606）：`admin_inv_payables_tx`、`admin_inv_bill_save／pay／unpay／cancel_tx`、內部 `_month_day`、`_inv_close_on`、`_inv_due_on`（到期日只有這兩支算）、`_inv_set_invoice`、`_inv_receipt_pay_later`。付款不寫 `fin_entries`。
>
> ### 🆕 2026-12-13 增補 282（歸檔 `進貨單拉麵名稱加日式`）
> **基準：`sql/applied/` 有 612 個檔案**。只改 2026/09/11 那張進貨單兩行的說明與它的每月費用，結構沒變。
>
> ### 🆕 2026-12-13 增補 281（歸檔 `進貨紀錄回傳贈送數量`）
> **基準：`sql/applied/` 有 611 個檔案**。`admin_inv_buys_tx` 每一行多回 `free_qty`（`qty` 仍是含贈的總數）。
> 跑的時候第 1 格是 false：驗證字串比「26 包」而資料庫回「26.000」，函式沒問題（線上查過），檔案裡的比對已改。
>
> ### 🆕 2026-12-13 增補 280（歸檔 `庫存品項記預設供應商`）
> **基準：`sql/applied/` 有 610 個檔案**。驗證 4/4，提交後查過線上（34 樣有預設供應商，只有鑰匙圈空著）。
> - 🆕 `inv_items.supplier_id`：預設供應商；空的第一次入庫時由 `admin_inv_receipt_post_tx` 自動記，已經有的不改。
> - 🆕 `admin_inv_item_supplier_tx(p_item, p_supplier)`（只有總部）；`admin_inv_overview_tx` 的品項多回 `supplier_id`、`supplier`。
>
> ### 🆕 2026-12-13 增補 279（歸檔 `還原歷史進貨_紅家牛肉麵`）
> **基準：`sql/applied/` 有 609 個檔案**。驗證 7/7，提交後查過線上（歷史進貨單 59 張 100,800，函式 595 支）。
> - 🆕 `inv_receipts.is_history`：補登的歷史進貨。🔴 **沒有寫 `inv_moves`**（不動庫存，作廢也不扣）、不算 `_fin_receipt_from`（開始用進貨單的日期）、
>   `admin_inv_recall_tx` 不帶它裡面沒對到品項的行（試吃、散裝）。單號用進貨日：`PR-S01-YYMMDD-000N`。
> - 匯入的 46 筆「牛肉麵」「刀削麵」費用標刪除，換成 59 筆 `source = 'receipt'`。
>
> ### 🆕 2026-12-13 增補 278（歸檔 `建庫存品項_其餘一次建完`、`進貨單其他費用`）
> **基準：`sql/applied/` 有 608 個檔案**。驗證 6/6、6/6，提交後查過線上（函式 595 支、庫存 25 樣、非庫存 10 樣、供應商 9 家）。
> - `inv_receipts.other`／`inv_receipt_lines.other`：袋子、運費（正）或折扣（負），含稅；整張的 `total` 已包含，照金額比例攤到各行。
> - 🔴 行上的 `amount` 仍是標的價錢（記住的單價、進價紀錄用它）；**庫存成本、每月費用、作廢退回一律 `amount + other`**，新寫讀進貨金額的函式照這個分。
> - `admin_inv_receipt_post_tx` 多第 9 個參數 `p_other`（預設 0，照這張單的課稅別打）。
>
> ### 🆕 2026-12-13 增補 277（歸檔 `建庫存品項_四種麵`、`建庫存品項_水餃`、`買幾送幾`）
> **基準：`sql/applied/` 有 606 個檔案**。驗證 4/4、3/3、6/6，提交後查過線上（函式 595 支、庫存品項 12 樣）。
> - `inv_items.free_every`／`free_qty`：每買滿幾個送幾個（兩個一起有或一起沒有）；🆕 `admin_inv_item_free_tx(p_item, p_every, p_free)`，只有總部。
> - `inv_receipt_lines.free_qty`／`inv_po_lines.free_qty`：那一行裡送的；🔴 行上的 `qty` 是**含送的總數**。前端送 `qty`（買的）＋ `free`（送的）。
> - 單價 `buy_price` 照買的數量算、平均成本照拿到的數量算、每月費用照實際付的金額。
> - 讀的四支多回 `free_qty`：進貨單、採購單、帶出上次、總覽（另回 `free_every`）。
>
> ### 🆕 2026-12-13 增補 276（歸檔 `2026-12-13_非庫存品項記數量與進價紀錄.sql`）
> **基準：`sql/applied/` 有 603 個檔案**。驗證 8/8（含行為，子交易跑完退掉），提交後查過線上（函式 594 支）。
> · `inv_items.is_stock`（預設 true）：false ＝ 非庫存，只記進價與數量，🔴 **一律不寫 `inv_moves`**，不進盤點、損耗；`kind` 多一個 `supply`（用品）
> · `inv_receipt_lines`／`inv_po_lines` 的 `expense` 行現在可以帶 `item_id` ＋ `qty`：前端送 `note`（名稱）＋ `qty` ＋ `unit`，後端用名稱認、沒有就自動建非庫存品項（`_inv_misc_item`，檢查在 `_inv_misc_check`，都不給前端叫）
> · 🆕 `admin_inv_buys_tx(p_store, p_from, p_to, p_item)`：已入庫進貨單的每一行；進價紀錄與「依供應商」買過的東西都讀它
> · `admin_inv_item_save_tx` 多 `p_stock`（不給＝不變；有庫存異動或正在盤點的不能改成非庫存）；`admin_inv_overview_tx` 的品項多 `is_stock`、`buy_avg`（總金額 ÷ 總數量）
>
> ### 🆕 2026-12-13 增補 275（歸檔 `2026-12-13_刪除已取消的採購單.sql`、`2026-12-13_刪除作廢的進貨單.sql`）
> **基準：`sql/applied/` 有 602 個檔案**。兩份都驗證 5/5，提交後查過線上（函式 591 支）。
> · 🆕 `admin_inv_po_delete_tx(p_id)`：只刪 `cancelled` 而且沒有任何進貨單的採購單（有作廢的進貨單會叫你先刪那一張）
> · 🆕 `admin_inv_receipt_delete_tx(p_id)`：只刪 `void` 的進貨單，連同明細與已軟刪的每月費用；**`inv_moves` 留著**（只增不改，+1 −1 為 0）
> · 兩支都只給 `can('finance.write')`（總部與老闆），authenticated 可叫、anon 不行；單號不回收
>
> ### 🆕 2026-12-12 增補 274（歸檔 `2026-12-12_品項進貨單價可選課稅別.sql`）
> **基準：`sql/applied/` 有 600 個檔案**。驗證 5/5（含行為 5 項，子交易跑完退掉），提交後查過線上。
> · `inv_items.buy_tax text not null default 'incl'`（incl／excl／exempt）＝ 單價是用哪一種報的；🔴 `buy_price` 仍一律存實付（未稅的已乘 1.05）
> · `admin_inv_item_price_tx(p_item, p_price, p_tax default 'incl')`：DROP 重建、重新授權；p_price 是照 p_tax 報的價
> · `admin_inv_receipt_post_tx`：入庫更新單價時 buy_tax 跟著那張單的課稅別；`admin_inv_overview_tx` items 多 `buy_tax`；`admin_inv_pos_tx` 多 `est_total`

> ### 🆕 2026-12-12 增補 273（歸檔 `2026-12-12_LINE推播額度直接問LINE.sql`）
> **基準：`sql/applied/` 有 599 個檔案**。驗證 5/5（含行為 5 項，子交易跑完退掉），提交後查過線上。
> · 🆕 表 `line_quota_status`（只有一列、RLS 開、0 policy）：kind／cap／used／checked_at／asked_at／cap_since／cap_before／error
> · 🆕 `line_quota_due_tx(p_key)`、`line_quota_report_tx(p_key, p_type, p_cap, p_used, p_error)`：只有 service_role 叫得到，另外比對 vault 的 push_worker_key
> · `_integration_plans()` 改成 stable definer：LINE 上限讀 `line_quota_status.cap`，沒問到才用輕用量 200
> · `_integration_checks()` 的 line_quota：已用取「LINE 說的＋之後送的」與自己數的較大值；多一行月底預估，預估超過上限就 warn
> · `_push_kick()`：沒有東西要送但超過 3 小時沒問過額度，也叫一次 line-push（先記 asked_at）

> ### 🆕 2026-12-12 增補 272（歸檔 `2026-12-12_供應商付款方式加刷卡.sql`）
> **基準：`sql/applied/` 有 598 個檔案**。驗證 3/3，提交後查過線上。
> · `inv_suppliers.pay_methods` 多一個允許值 `card`（刷卡）：約束與 `admin_inv_supplier_save_tx` 的兩處檢查都放行；簽名與授權沒變

> ### 🆕 2026-12-12 增補 271（歸檔 `2026-12-12_品項進貨單價補發票號碼與課稅別.sql`）
> **基準：`sql/applied/` 有 597 個檔案**。驗證 5/5（含行為 12 項，子交易跑完退掉），提交後查過線上。
> · `inv_items.buy_price numeric`（含稅、每一個庫存單位；> 0）：`admin_inv_item_price_tx(p_item, p_price)` 設定（null ＝ 清掉）；入庫時自動更新成最近一次的，補登較早的不蓋。七樣飲料已填
> · `inv_suppliers.tax_mode`（可空）、`inv_receipts.tax_mode not null default 'incl'`、`inv_receipts.tax bigint default 0`：incl 含稅／excl 未稅／exempt 免稅或無發票
> · 🔴 `inv_receipts.total`、`inv_receipt_lines.amount`、庫存成本、每月費用一律存**含稅**（實付）；未稅 ＝ total − tax
> · `admin_inv_receipt_post_tx` 多第 8 個參數 `p_tax text default 'incl'`（DROP 重建、重新授權，只有一個版本）；未稅時先過 `_inv_lines_with_tax`（前端叫不到）換成含稅
> · 🆕 `admin_inv_receipt_invoice_tx(p_id, p_invoice_no)`：入庫後補或改發票號碼，每月費用那幾筆的 voucher 跟著變；同號碼不擋、回 `same` 張數
> · `admin_inv_overview_tx`：items 多 `buy_price`、suppliers 多 `tax_mode`；`admin_inv_receipt_tx`：receipt 多 `tax_mode`、`tax`；`admin_inv_supplier_save_tx` 的 p_data 多收 `tax_mode`

> ### 🆕 2026-12-12 增補 270（歸檔 `2026-12-12_供應商加客戶編號截單時間Email.sql`）
> **基準：`sql/applied/` 有 596 個檔案**。驗證 4/4（含行為 5 項，子交易跑完退掉），提交後查過線上。
> · `inv_suppliers` 多三欄：`customer_nos jsonb not null default '{}'`（{ 門市 id: 廠商給這間店的客戶編號 }，約束只收物件）、`order_cutoff time`（幾點前叫貨）、`email text`
> · `admin_inv_overview_tx` 的 suppliers 多回 `customer_no`（p_store 那間店的）、`order_cutoff`（HH:MM）、`email`
> · `admin_inv_supplier_save_tx` 的 p_data 多收 `store_id`＋`customer_no`（只改那間店，空白＝拿掉）、`order_cutoff`、`email`；沒送的不動。兩支簽名與授權都沒變

> ### 🆕 2026-12-12 增補 269（歸檔 `2026-12-12_建檔_可樂機原料七個庫存品項.sql`）
> **基準：`sql/applied/` 有 595 個檔案**。只改資料、不改結構；驗證 3/3，提交後查過線上。
> · `inv_items` 第一批 7 項，都是可樂機原料（品名照使用者給的）：二氧化碳7.5公斤（桶）、可口可樂20L、ZERO、雪碧、柳橙、蘋果、檸檬紅茶（袋）；`drink`／`cogs_drink`／每週盤；單價寫在備註。庫存都是 0、還沒有進貨單
> · 在 Dashboard 跑沒有登入身分 ⇒ 建立人是空的

> ### 🆕 2026-12-11 增補 268（歸檔 `2026-12-11_建檔_自由黃昏市場水餃攤與水餃對照.sql`）
> **基準：`sql/applied/` 有 594 個檔案**。只改資料、不改結構；驗證 4 格，提交後查過線上。
> · `inv_suppliers` 多一家「自由黃昏市場水餃攤」（自己去買、當場付清、現金；憑證種類空著）⇒ 現在 2 家
> · `inv_backfill_items` 自由店的「水餃」標成已確認：包、友利水餃、單價 170 → 2024-08-28 起 180 → 2026-02-22 起 190；備註記下 6 筆在水餃攤買的 ⇒ 進度 1／31
> · 在 Dashboard 跑沒有登入身分 ⇒ 這兩筆的建立人、修改人是空的

> ### 🆕 2026-12-11 增補 267（歸檔 `2026-12-11_供應商付款條件合併與付款方式複選.sql`）
> **基準：`sql/applied/` 有 593 個檔案**。驗證 5/5，提交後查過線上（付款相關欄位只剩 `pay_days`／`pay_methods`／`pay_terms`、存檔一個版本、授權沒變）。
> · `inv_suppliers.pay_terms` 只剩 `on_receipt`（畫面寫「當場付清」）｜`monthly`；原本的 `cash`、`cod` 併成 `on_receipt`（都是拿到貨就付清）
> · 🔴 `inv_suppliers.pay_method`（單一值）**已刪**，改成 `pay_methods text[]`（`cash`／`transfer` 可複選）；既有資料搬過去
> · `admin_inv_supplier_save_tx`（簽名不變）：`p_data.pay_methods` 收陣列；相容舊版前端：`pay_method` 字串、`pay_terms` 的 `cash`／`cod` 照樣收
> · `admin_inv_overview_tx`：`suppliers` 的 `pay_method` 鍵換成 `pay_methods`（陣列）
> · 行為 10/10（`sql/checks/2026-12-11_驗供應商資料擴充.sql` 同一份改成新值，多一格 ③b 測舊值相容），回滾後查過沒留樣本
> ⚠ 下面增補 266 寫的 `pay_terms`（cash／cod／monthly）與 `pay_method` 是當時的樣子，以這一則為準

> ### 🆕 2026-12-11 增補 266（歸檔 `2026-12-11_供應商資料擴充.sql`）
> **基準：`sql/applied/` 有 592 個檔案**。驗證 7/7，提交後查過線上（`inv_suppliers` 27 欄、存檔只剩新簽名一版、兩支大函式都換到）。
> · `inv_suppliers` 加 16 欄：`full_name`（發票抬頭）、`tax_id`（8 碼）、`line_id`、`address`、`order_via`（line／phone／visit／web／self）、
>   `delivery_days smallint[]`（0 週日…6 週六）、`lead_days`、`min_order`、`pay_terms`（cash／cod／monthly）、`pay_days`、`pay_method`（cash／transfer）、
>   `bank_name`／`bank_branch`／`bank_account`／`bank_holder`、`voucher`（invoice／receipt／none）
> · 🔴 `admin_inv_supplier_save_tx` **改簽名成 `(p_id uuid, p_data jsonb)`**（舊的 6 個參數那版已 DROP）：欄位用一包 JSON 收，之後加欄位不用再改簽名。
>   統編去掉空白與橫線後檢查碼不對 ⇒ `bad_tax_id`；不是月結 ⇒ `pay_days` 清掉、月結沒填算 30；送貨日排序去重
> · 🆕 `_tw_tax_id_ok(text)`（內部，前端與唯讀身分都叫不到）：統編檢查碼，乘數 1,2,1,2,1,2,4,1，總和能被 5 整除（第 7 碼是 7 時加 1 也算）
> · `admin_inv_overview_tx`：`suppliers` 每一家多回上面那些欄位；`bank`（銀行、分行、帳號、戶名）只給 `can('finance.write')`，店長拿到 null
> · `admin_inv_receipt_post_tx`：沒打發票號碼時，每月費用那一筆的 `voucher` 照供應商設定記 `receipt`／`none`；供應商設統一發票卻沒打號碼的照舊留空
> · 行為 9/9（`sql/checks/2026-12-11_驗供應商資料擴充.sql`），回滾後查過沒留樣本

> ### 🆕 2026-12-11 增補 265（歸檔 `2026-12-11_歷史進貨還原_品項對照.sql`）
> **基準：`sql/applied/` 有 591 個檔案**。驗證 7/7，提交後查過線上；`admin_inv_*` 25 → 27 支、沒有多載。
> · 新表 `inv_backfill_items`（RLS 開、0 policy）：一間店一個歷史品名一列 —— `mode`（item 進庫存／expense 只記費用）、`unit`、`buy_unit`＋`buy_ratio`、
>   `price_per`（unit／buy）、`prices jsonb`（`[{from: null 或日期, price}]`，第一段 from 是 null）、`supplier`、`note`、`confirmed`。自由店種了 31 樣建議（都還沒確認）
> · 🆕 `_inv_history_parts(store, from, to)`（內部）：把每月費用的進貨備註拆成品名的**唯一一份**；`admin_inv_purchase_history_tx` 改叫它（回傳不變）
> · 🆕 `admin_inv_backfill_tx(store)`／`admin_inv_backfill_save_tx(…)`：只給 `can('finance.write')`；只看還沒掛進貨單的歷史進貨（`receipt_id is null`）；存了就標已確認
> · `admin_inv_overview_tx` 多回 `backfill_n`（這間店還沒還原的歷史進貨筆數，只給老闆與總部）—— 庫存總覽靠它決定要不要顯示入口
> · 行為 9/9（`sql/checks/2026-12-11_驗歷史進貨還原品項對照.sql`）；自由店 486 筆、786,816 元、31 樣

> ### 🆕 2026-12-11 增補 264（歸檔 `2026-12-11_店長盤點看不到帳面數.sql`）
> **基準：`sql/applied/` 有 590 個檔案**。驗證 3/3，提交後查過線上（一個版本、授權沒變）。
> · `admin_inv_count_tx`（簽名不變）：還沒完成的盤點單，`book`（帳面數）只給 `can('finance.write')` 的人（老闆、總部），店長拿到 null；
>   完成之後每個人都看得到快照。`cost`（平均成本）照舊回。前端沒拿到帳面數就不畫「帳面」「差異」兩欄
> · 行為 4/4（`sql/checks/2026-12-11_驗店長盤點看不到帳面數.sql`）：店長的草稿拿不到帳面數、同一張總部看得到、店長照樣能完成、完成後看得到

> ### 🆕 2026-12-11 增補 263（歸檔 `2026-12-10_進銷存_盤點損耗與歷史進貨分析.sql`）
> **基準：`sql/applied/` 有 589 個檔案**。驗證 4 格 ✅ ＋ 第 ⑤ 格 ⚪（那一格在 Dashboard 沒有登入身分，本來就試算不了），提交後查過線上；`admin_inv_*` 16 → 25 支、沒有多載。
> · 新表 2 張（RLS 開、0 policy）：`inv_counts`（盤點單：`scope` full／weekly、`is_opening`、`status` draft／posted，一間店同時只能有一張草稿）＋ `inv_count_lines`
> · `_inv_move`：`opening`（期初）跟進貨一樣照單價算加權平均
> · RPC：`admin_inv_counts_tx`／`count_tx`／`count_start_tx`／`count_save_tx`／`count_post_tx`（第一張入帳的盤點＝期初，平均成本是 0 的品項要填單價）／
>   `count_discard_tx`／`waste_tx`（原因 expired／spilled／tasting／staff_meal／other）／`wastes_tx`／`purchase_history_tx`
> · ✅ 同日補行為測試 23/23（`sql/checks/2026-12-11_驗盤點與損耗.sql`，用還沒有進銷存紀錄的台南東區店測，跑完回滾、線上查過沒留資料）；
>   自由店的歷史進貨分析讀得到 486 筆、786,816 元、拆出 31 樣東西

> ### 🆕 2026-12-11 增補 262（歸檔 `2026-12-10_開始用進貨單後擋手動記進貨.sql`）
> 驗證 4/4，提交後查過線上。
> · 🆕 `_fin_receipt_from(門市)`（內部，前端叫不到）＝ 這間店第一張已入庫進貨單的收貨日；沒有進貨單 ⇒ null（誰都不擋）
> · `admin_fin_save_entry_tx`：分界日（含）之後，四個進貨細項（`cogs_food`／`cogs_drink`／`cogs_snack`／`cogs_merch`）不能手動新增，
>   也不能把既有的一筆改成它們或改金額、日期、門市（回 `use_receipt`）；只改備註可以。分界日之前的照舊能補登
> · `admin_fin_range_tx` 多回 `receipt_from`。12-11 線上 0 間店開始擋（進貨單 0 張）

> ### 🆕 2026-12-11 增補 261（歸檔 `2026-12-11_店長進貨上限與超收核准.sql`）
> 驗證 9/9 ＋ 行為 26/26（`sql/checks/2026-12-11_驗店長進貨上限與超收核准.sql`），提交後查過線上；`admin_inv_*` 15 → 16 支。
> · `orgs`：`inv_po_approval_limit` 預設與現值 5000 → **8000**；🆕 `inv_direct_limit`（預設 1500）、`inv_po_tolerance_pct`（預設 10，0～100）
> · `inv_pos` 多 `est_total`（拿去比核准門檻的預估：沒填金額的品項用平均成本估）、`raise_note`、`raised_by_staff_id`、`raised_at`
> · `admin_inv_receipt_post_tx`（簽名不變）對店長多兩道擋牆（老闆、總部不受限）：
>   沒掛採購單而合計 ＞ `inv_direct_limit` ⇒ `need_po`；掛採購單而「已入庫累計＋這一張」＞ 核准門檻且 ＞ `est_total ×（1＋容許%）` ⇒ `over_po`（回 `got`、`est`）
> · 🆕 `admin_inv_po_raise_tx(p_id, p_amount, p_reason)`：把預估調到實際金額；店長調到超過核准門檻 ⇒ 採購單回 `pending`、原本的核准清掉；沒過門檻或老闆自己調 ⇒ 直接改
> · `admin_inv_po_approve_tx` 核准後叫 `_inv_po_refresh`（收過一部分的回到 `partial`）；`admin_inv_po_save_tx` 存 `est_total`
> · `admin_inv_set_po_limit_tx` 改簽名 `(p_amount, p_direct default null, p_tolerance default null)`（null 不改）；
>   `admin_inv_overview_tx` 多回 `direct_limit`、`po_tolerance`；`admin_inv_po_tx` 多回 `est_total`、`raise_note`、`raised_by`、`raised_at`

> ### 🆕 2026-12-10 增補 260（歸檔 `2026-12-09_進銷存_品項供應商進貨單採購單.sql`）
> **基準：`sql/applied/` 有 586 個檔案**。驗證 12/12，提交後查過線上；public 表 108 張、一般函式 569 支（549 ＋ 15 支 `admin_inv_*` ＋ 4 支內部 ＋ 流水防改觸發器）。
> · 新表 8 張（全部 RLS 開、0 policy）：`inv_suppliers`／`inv_items`／`inv_store_items`（門市 × 品項：安全庫存、平均成本）／
>   `inv_moves`（異動流水，觸發器 `trg_inv_moves_no_mutate` 擋改擋刪）／`inv_receipts`＋`inv_receipt_lines`（進貨單，多 `po_id`／`po_line_id`）／
>   `inv_pos`＋`inv_po_lines`（採購單：pending／sent／partial／received／closed／cancelled，行上記 `received_qty`）
> · `fin_entries` 加 `receipt_id`；`source` 多 `receipt`（約束 `fin_entries_receipt_source`：兩者同有同無）。進貨單來的那幾筆金額、細項、日期、門市鎖住、不能刪
> · `orgs.inv_po_approval_limit`（預設 5000）；`next_doc_no` 多 `receipt → PR`、`po → PO`
> · 🔴 `can('admin.access')` 多給 `manager`（其他碼不變）；門市範圍的進銷存函式問 `_inv_can(門市)`：`can('finance.write')` 或店長且是自己那間店
> · RPC：`admin_inv_overview_tx`（多回 `po_limit`、`can_master`）／`item_save`／`safety`／`supplier_save`／`receipts`／`receipt`／`recall`／
>   `receipt_post_tx(…, p_lines, p_po)`／`receipt_void_tx`／`pos_tx`／`po_tx`／`po_save_tx`／`po_approve_tx`／`po_end_tx`／`set_po_limit_tx`

> ### 🆕 2026-12-09 增補 259（歸檔 `2026-12-09_同一張發票對多筆付款.sql`）
> **基準：`sql/applied/` 有 585 個檔案**。驗證 7/7，提交後查過線上；public 一般函式 549 支。
> · 同一張發票＝同一個 `path`；掛在幾筆付款，`fin_asset_files` 就有幾列（沒有新表）
> · 新 RPC：`admin_fin_asset_file_share_tx(p_id, p_entries uuid[])`（只限同一項財產的付款，只收 doc，回 `added`）、
>   `admin_fin_asset_file_restore_tx(p_id)`（10 分鐘內拿掉的、同一個 path 同一個時間的一起放回）
> · `admin_fin_asset_file_delete_tx(p_id)` 簽名沒變，改成**整張刪**：同一個 path 的列全部標刪除，回 `path`、`removed`

> ### 🆕 2026-12-09 增補 258（歸檔 `2026-12-09_財產處分與撤銷處分.sql`）
> **基準：`sql/applied/` 有 584 個檔案**。驗證 6/6，提交後查過線上；public 一般函式 547 支。
> · `fin_assets` 加 `disposal_amount`（出售賣價，只有 sold 能有）、`disposal_book`（處分當下帳面價值）；`fin_assets_in_use_no_disposal` 一併涵蓋這兩欄、新約束 `fin_assets_sale_amount`
> · 新 RPC：`admin_fin_asset_dispose_tx(p_id, p_kind 'disposed'|'sold', p_date 必填, p_amount 出售必填, p_note)` 回 `{book, gain}`；
>   `admin_fin_asset_reinstate_tx(p_id, p_reason 必填)`（先寫一筆 `fin_asset_audit` action `reinstate`，再改回 in_use）
> · 🗑 `admin_fin_asset_status_tx` 刪除；`fin_asset_audit_action_check` 多 `reinstate`；稽核觸發器多記 `disposal_amount`
> · `admin_fin_asset_card_tx` 多回 `disposal {amount, book, gain}`（12-09 之前處分的 3 項是 null）

> ### 🆕 2026-12-09 增補 257（歸檔 `2026-12-09_掃財產標籤_店員看與回報.sql`）
> **基準：`sql/applied/` 有 583 個檔案**。驗證 7/7，提交後查過線上；public 一般函式 546 支。
> · 新表 `fin_asset_reports`（店員回報：一句話 ≤200、照片 ≤3、status open／dismissed／repaired、`repair_event_id`），RLS 開、0 policy
> · `_asset_scan_ok(text)`：總部與老闆全部；其他店員看「所屬或存放門市是自己店」的財產（Storage policy 也叫它，所以給 authenticated）
> · `staff_scan_asset_tx(p_code)`：掃碼頁，**不回任何金額**；`staff_report_asset_tx(p_asset, p_content, p_photos)`：回報（照片要先傳到 `<org>/<asset>/report/…`）
> · `_asset_file_ok` 多兩種：店員傳／看回報照片（路徑第三段 `report`）、店員看那項財產登記成 photo 的檔（憑證看不到）
> · `admin_fin_asset_card_tx` 多回 `reports`；新 `admin_fin_asset_reports_tx(p_store)` 回 `{open: {財產id: 筆數}}`；`admin_fin_asset_report_dismiss_tx(p_id, p_note)`（原因必填）
> · `admin_fin_asset_repair_tx` 多 `p_report uuid default null`（DROP 重建）：存好維修那一筆回報變 repaired；回傳多 `event_id`
> · 觸發器 `trg_asset_event_reopen_report`：維修紀錄被軟刪 ⇒ 掛在上面的回報回到 open
> · `admin_home_tx` 的 `todo` 多 `asset_reports {n, assets, store}`

> ### 🆕 2026-12-08 增補 256（歸檔 `2026-12-08_押金細項改口語名稱.sql`）
> **基準：`sql/applied/` 有 582 個檔案**。只改資料、沒改結構。驗證 4/4，提交後查過線上。
> · `fin_categories`：`cap_deposit` 存出保證金－店面押金 → **店面押金**、`cap_util_dep` 存出保證金－水電瓦斯押金 → **水電瓦斯押金**；
>   `account` 照舊是存出保證金（12-04「細項用正式科目名稱」的例外，只限這兩個）

> ### 🆕 2026-12-08 增補 255（歸檔 `2026-12-08_財產卡_照片憑證與修改紀錄.sql`）
> **基準：`sql/applied/` 有 581 個檔案**。驗證 7/7，提交後查過線上；public 一般函式 540 支。
> · 新表 `fin_asset_files`（財產的照片 photo／憑證 doc，可掛到某一筆付款 `entry_id`，軟刪）、`fin_asset_audit`（修改紀錄），兩張都開 RLS、0 policy
> · Storage bucket `asset-files`：不公開、10 MB、只收 jpeg／png／webp／pdf；路徑 `<org>/<asset>/<uuid>.<副檔名>`；
>   `storage.objects` 三條 policy（讀、傳、刪）都問 `_asset_file_ok(name, 寫不寫)`（同機構 ＋ `can('finance.read'／'finance.write')`）
> · `fin_entries` 加 `voucher`（invoice／receipt／none）＋ `voucher_note`（100 字內）；選 none 一定要寫原因（`admin_fin_entry_voucher_tx` 擋）
> · 觸發器 `trg_fin_assets_audit`（財產卡每一欄前後值、建立、刪除）＋ `trg_fin_entries_asset_audit`（付款掛上／拿掉）；既有 36 項各補一筆「建立」
> · 新 RPC（authenticated，anon 叫不動）：`admin_fin_asset_card_tx(p_id)` 回 `{org, vouchers, files, audit}`、
>   `admin_fin_asset_file_add_tx`、`admin_fin_asset_file_delete_tx`、`admin_fin_entry_voucher_tx`

> ### 🆕 2026-12-08 增補 254（歸檔 `2026-12-08_室內裝修拆出營業用電與光纖.sql`）
> **基準：`sql/applied/` 有 580 個檔案**。只改資料、沒改結構（函式、表都沒動）。驗證全綠，提交後查過線上。
> · 自由店 `S01-TI-001` 室內裝修工程拆成三張財產卡（使用者：三個不同廠商的工程）：
>   TI-001 室內裝修工程（設計公司）2,548,000／TI-002 網路光纖佈線（弱電公司）3,600／TI-003 營業用電工程（水電公司，含台電規費）25,000，
>   都是租賃權益改良 5 年；TI-003 從 2024/11 開始提列（原本跟著裝修從 2024/08，多提 3 個月）
> · 那筆 25,000 付款的名稱改成「營業用電工程（含申請規費）」

> ### 🆕 2026-12-08 增補 253（歸檔 `2026-12-08_健康檢查與串接服務不重複.sql`）
> **基準：`sql/applied/` 有 579 個檔案**。驗證 5/5，提交後查過線上。函式 531 → 533。
> · `_cron_state(jobname)`：「這個排程有沒有照時間跑」唯一一份（停用、近 24 小時失敗、超過兩倍間隔又 10 分鐘沒跑），健康檢查與串接服務都叫它
> · `_integration_cron_jobs()`：歸串接服務的排程（line-push-sweep、line-avatar-sync）；健康檢查列排程時跳過它們（排程 10 格）
> · 兩支都前端叫不到、授權給 `supabase_read_only_user`

> ### 🆕 2026-12-08 增補 252（歸檔 `2026-12-08_後台串接服務.sql`）
> **基準：`sql/applied/` 有 578 個檔案**。驗證 6/6（④ 正對照：6 格都跑得出來；⑤ 本月推播 60 則兩邊對得上），提交後查過線上。函式 528 → 531。
> · `_integration_plans()`：方案上限唯一一份（LINE 中用量 3000 則；Supabase 免費方案 500 MB／1 GB，12-08 使用者確認是免費）
> · `_integration_checks()`：LINE 推播額度與寄送、大頭貼同步、驗證碼簡訊、Supabase 容量的唯一一份判斷，回 `{ at, items[] }`；
>   前端叫不到，另外授權給 `supabase_read_only_user`（錯誤儀表 ⑩⑳㉕ 也讀它）
> · `admin_integrations_tx()`：`can('ops.read')` 才給，後台「系統 › 串接服務」讀這支

> ### 🆕 2026-12-08 增補 251（歸檔 `2026-12-08_小熊升級餅乾數改成1片3片.sql`）
> **基準：`sql/applied/` 有 577 個檔案**。驗證 6/6，提交後查過線上。函式 527 → 528。
> · `_bear_need(lv)`：小熊升一級要多少成長值（Lv1 10、Lv2 30、之後 100），全系統只有這一份；前端與唯讀連線都叫不到
> · `feed_bear_tx`：升級迴圈改讀 `_bear_need`，回傳多 `need`；`get_my_profile_tx` 的 `app_state` 多 `need`
> · `member_app_state.bear.grow` 是「這一級已累積的成長值」，不再等於百分比；已餵過的 9 位照新規則重算過等級

> ### 🆕 2026-12-08 增補 250（歸檔 `2026-12-08_後台健康檢查.sql`）
> **基準：`sql/applied/` 有 576 個檔案**。驗證 5/5（④ 正對照：跑出 17 格，錯誤 2、排程 11＋1、權限 3，要處理 0 格），提交後查過線上。函式 525 → 527。
> · `_health_checks()`：錯誤、排程、權限的唯一一份判斷，回 `{ at, items[] }`；前端叫不到，**另外授權給 `supabase_read_only_user`**（錯誤儀表也讀它）
> · `admin_health_tx()`：`can('ops.read')` 才給，後台「系統 › 健康檢查」讀這支
> · 排程那一段只看 `cron.job_run_details` 最近一萬筆 runid（20 萬筆、只有 runid 有索引）

> ### 🆕 2026-12-06 增補 249（歸檔 `2026-12-06_選手數據榜連對率改勝率.sql`）
> **基準：`sql/applied/` 有 572 個檔案**。驗證 5/5（④ 正對照：181 位上榜、18 位打滿 5 場有勝率，最高 85.7%），提交後查過線上。函式數不變 525。
> · `_mahjong_report_core` 的 players：`top2_rate`（連對率）拿掉，換成 **`win_rate`**（桌上積分為正的場數 ÷ 有計分的場數，純娛樂不進分母，打滿 5 場才給）
>   —— 跟 `_member_stats_core` 的平均勝率同一個定義（使用者 12-06：「台麻前二率沒有意義」）
>
> ### 🆕 2026-12-06 增補 248（歸檔 `2026-12-06_麻將報表.sql`）
> **基準：`sql/applied/` 有 571 個檔案**。驗證 5/5（③ 正對照：函式算的 6,722 局 ＝ 不經過函式自己數的），提交後查過線上。函式 523 → 525。
> · 🆕 `admin_mahjong_report_tx(p_from, p_to, p_store)`（DEFINER、`can('ops.read')`、只給 authenticated）→ `_mahjong_report_core`（前端叫不到）
>   一次回七份：patterns／structure＋tai_dist／players＋overall／dealer＋renz_dist／seats／pace／records
> · 定義跟會員 App 同一套：一局 ＝ 胡、自摸、流局、包牌（同 `_member_hand_counts`）、台數 `_hand_tai_total`、規定局數 `_hand_min_count()`、名次 5 場
> · 範圍：開打營業日在期間內；排除好友練習賽、虛擬門市、**有測試帳號的場次整場**
>
> ### 🆕 2026-12-06 增補 247（歸檔 `2026-12-06_首頁計分板只算牌局中斷線與全域搜尋.sql`）
> **基準：`sql/applied/` 有 570 個檔案**。驗證 6/6（④ 是資訊格：自由店沒在牌局裡卻離線的平板 4 台），提交後查過線上。函式 522 → 523。
> · `admin_home_tx` 的 `todo.devices` 改成只算「坐在開著的牌局裡、超過 10 分鐘沒回報」的平板或手機（第一版連沒在用的平板也算，首頁會永遠掛著 4 台）
> · 🆕 `admin_search_tx(p_q)`（DEFINER、`can('ops.read')`、只給 authenticated）：會員（暱稱、手機 ≥4 碼，需 `member.read`）、
>   財產（編號、名稱、序號、標籤、廠牌型號，需 `finance.read`）、單號（訂單號、交易號 ≥4 字，需 `finance.read`），各最多 8 筆
>
> ### 🆕 2026-12-06 增補 246（歸檔 `2026-12-06_後台首頁.sql`）
> **基準：`sql/applied/` 有 569 個檔案**。驗證 5/5（第一次 ④ 紅：取樣挑到好友練習賽的虛擬門市，改成只挑真門市後全綠），提交後查過線上。函式 520 → 522。
> · 🆕 `admin_home_tx(p_store, p_cmp)`（DEFINER、`can('ops.read')`、只給 authenticated）：今天到現在 vs 比較日同一時間（yday／week／year＝52 週前），
>   每小時營收累計、要處理的事（評價檢舉、配桌湊滿 10 分鐘沒帶桌、打完 30 分鐘沒收桌、計分板離線）、現在店裡
> · 🆕 `_home_window(org, store, 起, 訖)`（前端叫不到）：營收（上線日之前回 null）、來客、新客、桌時使用率；定義同 `_ops_report_core`
>
> ### 🆕 2026-12-06 增補 245（歸檔 `2026-12-06_刷卡設備拆成讀卡機與消費機.sql`）
> **基準：`sql/applied/` 有 568 個檔案**。只改資料，結構與函式數不變（520）。驗證 1/1，提交後查過線上。
> · S01-LV-011 改「會員卡消費機」6,574；🆕 S01-LV-030「會員卡讀卡機」2,261（原讀卡機，2024/08/12 已報廢）；S01-LV-027 改名「會員卡讀卡機」
> · 2024/06/24 那張 8,835 單據拆成兩筆（6,574 ＋ 2,261，讀卡機以汰換價推估），合計不變
>
> ### 🆕 2026-12-06 增補 244（歸檔 `2026-12-06_既有修繕費掛上財產維修履歷.sql`）
> **基準：`sql/applied/` 有 567 個檔案**。只改資料，結構與函式數不變（520）。驗證 1/1，提交後查過線上。
> · 匯入的 9 筆修繕費補成正式流程：`fin_asset_events` 多 9 筆 `repair`（`entry_id` 掛著那筆費用），費用名稱改「財產名稱維修：內容」
> · 對應：麻將椅 S01-FF-001 ×3（更換腳架）、製冰機 S01-LV-002 ×2、商用冷凍櫃 S01-LV-007 ×2、監視攝影機 S01-LV-006、公務手機 S01-LV-014
> · 店面本身的小修（水電、門窗、燈具）刻意不掛 —— 那是地點的維修不是某項財產的，留在每月費用
>
> ### 🆕 2026-12-06 增補 243（歸檔 `2026-12-06_費用清單回傳來源.sql`）
> **基準：`sql/applied/` 有 566 個檔案**。驗證 3/3，提交後查過線上。函式數不變（520）。
> · `admin_fin_range_tx` 每筆費用多回 `source`（manual／carried／import）；畫面的「來源」篩選另外用 `repair` 認出資產維修
> · 當下分佈：費用 1,269 筆全部是 `import`（過去的帳都是 SQL 匯入的），manual 與 carried 都還是 0
>
> ### 🆕 2026-12-06 增補 242（歸檔 `2026-12-06_維修費在每月費用鎖住.sql`）
> **基準：`sql/applied/` 有 565 個檔案**。驗證 4/4 ＋ 行為 9/9（`sql/checks/2026-12-06_驗維修費鎖住.sql`），提交後查過線上、測試沒留資料。函式數不變（520）。
> · `admin_fin_range_tx` 每筆費用多回 `repair`（`asset_id`／`asset_code`／`asset_name`，不是維修費就是 null）
> · `admin_fin_save_entry_tx`：維修順便記的修繕費不能改金額、細項、門市（`from_repair`），日期與備註可以
> · `admin_fin_delete_entry_tx`：那一筆不能在每月費用刪（`from_repair`），要到資產清冊刪維修紀錄
> · 「連著」＝有一筆還沒刪的 `fin_asset_events`（repair）指著它、而且財產還沒被刪；財產刪掉就不再鎖
>
> ### 🆕 2026-12-06 增補 241（歸檔 `2026-12-06_財產履歷_移轉維修盤點.sql`）
> **基準：`sql/applied/` 有 564 個檔案**。驗證 6/6 ＋ 行為 12/12（`sql/checks/2026-12-06_驗財產履歷.sql`），提交後查過線上、測試沒留資料。public 函式 516 → 520。
> · 🆕 表 `fin_asset_events`（財產履歷，`kind ∈ move|repair|count`；移轉記 from/to 的門市或地點＋移完的 `location`／`custodian`；
>   維修記 `vendor`／`content`／`amount`／`entry_id`（順便記的修繕費 → fin_entries）；盤點記 `count_id`／`result ∈ found|missing|damaged`；軟刪除）
> · 🆕 表 `fin_asset_counts`（一次盤點：所屬門市 `store_id`、在哪盤 `place_store_id`／`place_id` 擇一、`count_date`）。在幾項、不在幾項不存數字，從履歷算
> · 兩張表 RLS 開、0 policy，前端沒有表權限
> · 🆕 `admin_fin_asset_move_tx(6)`（只換存放地點，所屬門市不變；已報廢的不能移）／`admin_fin_asset_repair_tx(6)`（可順便記 `ops_repair` 到所屬門市）／
>   `admin_fin_asset_event_delete_tx(id)`（維修順便記的修繕費一起刪）／`admin_fin_count_tx(store, place, date, lines)`（那個地點使用中的財產要全部給結果）
> · `admin_fin_assets_tx` 多回每項財產的 `events` 與每個地點最近一次盤點 `counts`（簽名沒變）
>
> ### 🆕 2026-12-06 增補 240（歸檔 `2026-12-06_地點主檔與財產卡欄位.sql`）
> **基準：`sql/applied/` 有 563 個檔案**。驗證 8/8 ＋ 行為 12/12（`sql/checks/2026-12-06_驗地點主檔與財產卡.sql`），提交後查過線上、測試沒留資料。
> · 🆕 表 `places`（地點主檔：倉庫／辦公室／其他，`kind ∈ warehouse|office|other`）；RLS 開、0 policy；同機構名稱不重複（`uq_places_name`）。**門市不在這張表**（在 `stores`）
> · `fin_assets` 加 9 欄：存放地點 `place_store_id`（→ stores）／`place_id`（→ places），`fin_assets_one_place` 擋兩欄都填；
>   財產卡 `supplier`／`brand_model`／`serial_no`／`warranty_until`／`invoice_no`／`custodian`／`tag_no`（`uq_fin_assets_tag_no` 同機構不重複）。
>   `location` 改當「細部位置」。舊的 33 項存放地點補成所屬門市
> · 🆕 `admin_places_tx()`／`admin_place_save_tx(6)`／`admin_place_delete_tx(id)`（還放著財產的不能刪）
> · `admin_fin_asset_save_tx` 改簽名 14 → 22 參數（DROP 重建、授權補回 authenticated）；`admin_fin_assets_tx` 多回 `place_id`／`place_name`／七欄／`places`
>
> ### 🆕 2026-12-05 增補 239（歸檔 `2026-12-05_伯夷長勝車馬費改細項.sql`）
> **基準：`sql/applied/` 有 562 個檔案**。驗證 3/3，提交後查過線上。只改資料：
> 伯夷（網紅）兩筆 6,050、長勝（麻將桌廠商）10,000 從勞務費－律師及顧問改記廣告費－活動及贈品（`mkt_event`），名稱補上身分
>
> ### 🆕 2026-12-05 增補 238（歸檔 `2026-12-05_開辦費改列費用.sql`）
> **基準：`sql/applied/` 有 561 個檔案**。驗證 4/4，提交後查過線上。
> 營業登記代辦費 6,150（2024-05-13）從開店投資「開辦費」改回每月費用「勞務費－會計師」（`adm_accounting`）；`cap_opening` 停用、說明寫停用理由
> （所得稅法 2009 年修正後開辦費不再攤提；IFRS 第 38 號第 69 段開業前支出發生時認列費用）。資產清冊「還沒列冊」只剩店面押金。
> 費用 1,269 筆；開店投資合計 3,618,014
>
> ### 🆕 2026-12-05 增補 237（歸檔 `2026-12-05_固定費用帶入認得年月寫法.sql`）
> **基準：`sql/applied/` 有 560 個檔案**。驗證 6/6，提交後查過線上。
> 新函式 `_fin_note_key(備註)`（去掉開頭「YYYY年M月」或「M 月」，比對是不是同一筆）、`_fin_note_shift(備註, 月)`（把開頭年月換成那個月，跨年換年份）；
> `_fin_carry` 改叫它們（原本只認「N 月」⇒「2026年11月店租」勾每月固定後原名帶進 12 月、跟「2026年12月店租」重複）。
> 資料：12 月重複帶入那筆（00b37e9c…）軟刪除；改由「2026年12月店租」當每月固定。費用 1,268 筆 6,898,836 不變
>
> ### 🆕 2026-12-05 增補 236（歸檔 `2026-12-05_電費名稱拿掉含水費.sql`）
> **基準：`sql/applied/` 有 559 個檔案**。驗證 2/2，提交後查過線上。只改名稱：電費 23 筆拿掉「含水費，」（使用者），電費 29 筆 631,763 不變
>
> ### 🆕 2026-12-05 增補 235（歸檔 `2026-12-05_電費名稱拿掉水費備註.sql`）
> **基準：`sql/applied/` 有 558 個檔案**。驗證 2/2，提交後查過線上。只改一筆名稱：2024-12-31 電費 12,505 →「2024年12月電費（2025年1月付款）」
>
> ### 🆕 2026-12-05 增補 234（歸檔 `2026-12-05_補登自由店10月電費.sql`）
> **基準：`sql/applied/` 有 557 個檔案**。驗證 3/3，提交後查過線上。只動資料。
> · 2026-10-31 電費 28,136（使用者給的金額，含水費）；電費 2024/06–2026/10 共 29 筆 631,763；費用 1,268 筆，總額 6,898,836
>
> ### 🆕 2026-12-05 增補 233（歸檔 `2026-12-05_補登自由店營收_2024年8月到2025年12月.sql`）
> **基準：`sql/applied/` 有 556 個檔案**。驗證 3/3，提交後查過線上。只動資料。
> · 自由店 2024/08–2025/12 每月營收全記 `unsorted`（來源損益表月份工作表「營收小計」＝ 每日營業收入加總，不含怡珊小物／蝦皮）：17 個月 4,429,200，每月五類各一列（85 列，同後台補登的形狀）
> · 2026/01–11 使用者自己在後台補過（也都是未分類）；自由店營收 2024/08–2026/11 共 28 個月 8,402,892
>
> ### 🆕 2026-12-05 增補 232（歸檔 `2026-12-05_香氛運費改併擴香機.sql`）
> **基準：`sql/applied/` 有 555 個檔案**。驗證 4/4，提交後查過線上。只動資料。
> · 2024/08/12 運費 2,137 從香氛精油（費用，回到 2,670）改併擴香機 2 組（開店投資 6,031，財產 S01-LV-019 費用化列管）
> · 費用 1,267 筆，總額 6,872,837 → 6,870,700；2024/08 損益總數不變（從清潔用品移到折舊與攤提）
> · `docs/_資產/自由店財產目錄.xlsx` 同步：S01-LV-019 成本 6,031、改列費用拿掉那列、殘值欄改 0（說明 B7 一併更新）
>
> ### 🆕 2026-12-05 增補 231（歸檔 `2026-12-05_加盟月費拆月與網路費移月.sql`）
> **基準：`sql/applied/` 有 554 個檔案**。驗證 4/4，提交後查過線上。只動資料。
> · 加盟月費 2025/03/31 23,000 → 2025/02/28 9,000 ＋ 2025/03/31 14,000（加盟月費 25 筆、總額不變 345,000）
> · 網路月租費 2024/08/29 那筆 → 2024-09-01（9 月的帳單）；費用 1,267 筆，總額不變 6,872,837
> · 盤點結論：房屋稅、大樓管理費、刷卡與 LINE Pay 手續費 —— 店裡沒有
>
> ### 🆕 2026-12-05 增補 230（歸檔 `2026-12-05_運費併進貨品那一筆.sql`）
> **基準：`sql/applied/` 有 553 個檔案**。驗證全綠，提交後查過線上。只動資料。
> · 進貨運費、關稅併進貨品那一筆（一張單據一筆，名稱「…（含運費 N）」）：紙杯 40 對、籌碼卡、香氛精油、辦公椅零件 06/29 併進口關稅
> · 2026/02/10「紙杯 2,000 個」拆成兩張單（2,220、2,176）；2026/03/31 辦公椅零件是另一張單（零件免費只付運費 2,005），保留
> · 44 筆運費標刪除；費用 1,310 → 1,266 筆，總額不變 6,872,837；四個細項金額都不變
>
> ### 🆕 2026-12-05 增補 229（歸檔 `2026-12-05_補登自由店電費.sql`）
> **基準：`sql/applied/` 有 552 個檔案**。驗證 3/3，提交後查過線上。只動資料。
> · `ops_power` 補 25 筆 567,619：2024/09、10 各 41,154（9–10 月合併帳單 82,308 平均攤）＋ 2024/11–2026/09 每月一筆（損益表月份工作表「水電費」＝ 上個月的電，記在上個月月底，含水費）
> · 電費 2024/06–2026/09 一個月一筆共 28 筆 603,627；費用 1,310 筆，總額 6,872,837
>
> ### 🆕 2026-12-05 增補 228（歸檔 `2026-12-05_勞健保改用繳費單金額.sql`）
> **基準：`sql/applied/` 有 551 個檔案**。驗證 3/3，提交後查過線上。只動資料。
> · 2025/04–2026/10 勞健保 19 筆：「依薪資表」66,942 → 「繳費單扣員工自付」183,274（來源《自由店損益表.xlsx》月份工作表的勞健保 ＝ 上個月的繳費單）
> · 勞健保 29 筆 400,961；費用 1,285 筆，總額 6,188,886 → 6,305,218
>
> ### 🆕 2026-12-05 增補 227（歸檔 `2026-12-05_營收加未分類.sql`）
> **基準：`sql/applied/` 有 550 個檔案**。驗證 2/2，提交後查過線上。只動資料（fin_categories 加一列）。
> · 🆕 營收類別 `unsorted`「未分類」（sort 50、科目營業收入）：補登時分不出檯費／餐飲／周邊的總額；營收類別 4 → 5。POS 的 `products.revenue_type` 不會有這個值
>
> ### 🆕 2026-12-05 增補 224–226（歸檔 `2026-12-05_補登自由店店租.sql`、`…_營業登記代辦費改列開辦費.sql`、`…_補登公共意外責任險.sql`）
> **基準：`sql/applied/` 有 549 個檔案**。三份驗證都全綠，提交後查過線上。只動資料。
> · 224 店租：補 2024/11–2026/12 共 26 筆 1,020,906（2025/01 前 35,000、2025/02 起 39,822），記在每月 1 號；店租 2024/05–2026/12 一個月一筆共 32 筆
> · 225 2024/05/13「會計師事務所代辦費」6,150：expense／`adm_accounting` → capex／`cap_opening`，名稱「營業登記代辦費（會計師事務所）」；`adm_accounting` 剩 0 筆
> · 226 補 2026-10-01 公共意外責任險保費 3,660（`occ_insurance` 共 2 筆）
> · 費用 1,259 → 1,285 筆，總額 5,170,470 → 6,188,886
>
> ### 🆕 2026-12-05 增補 223（歸檔 `2026-12-05_匯入自由店薪資.sql`）
> **基準：`sql/applied/` 有 546 個檔案**。驗證 6/6，提交後查過線上。只動資料。
> · 薪資 183 筆 2,884,471（`pay_salary`／`pay_hourly`，2024/08–2026/10，一人一月一筆記在月底，`source = import`，不含黃偉晉）
>   金額 ＝ 應發 ＝ 實發＋預支＋獎金＋員工自付勞健保；名稱寫拆法「YYYY年M月薪資－名字（實發 x＋…）」
> · 2024/08–2025/03 的 8 張勞健保繳費單改成公司負擔（扣員工自付共 20,056）；2025/04–2026/10 新增 19 筆「公司負擔（依薪資表）」66,942（不含勞退、職災，偏低）
> · 費用 1,057 → 1,259 筆，總額 2,239,113 → 5,170,470
>
> ### 🆕 2026-12-05 增補 222（歸檔 `2026-12-05_勞健保店租電費記在所屬月份.sql`）
> **基準：`sql/applied/` 有 545 個檔案**。驗證 4/4，提交後查過線上。只動資料。
> · 權責發生制：勞健保 10 筆日期 → 所屬月份月底、店租 6 筆 → 所屬月份 1 號，付款日寫進名稱括號
> · 6–8 月電費 36,008 拆成三筆（06/30 12,003、07/31 12,003、08/31 12,002）⇒ 費用 1,055 → 1,057 筆，總額不變 2,239,113
>
> ### 🆕 2026-12-05 增補 221（歸檔 `2026-12-05_進貨運費跟著東西記.sql`）
> **基準：`sql/applied/` 有 544 個檔案**。驗證 5/5，提交後查過線上。只動資料。
> · 紙杯運費 42 筆 8,820：運費 → 營業耗材；辦公椅運費 2,005 → 修繕費（改名「辦公椅零件運費」）；`adm_freight` 剩 0 筆
> · `adm_freight` 說明改成「寄東西出去的運費。買東西的運費跟著那樣東西記」
>
> ### 🆕 2026-12-05 增補 220（歸檔 `2026-12-05_每月費用依期間查詢.sql`）
> **基準：`sql/applied/` 有 543 個檔案**。驗證 3/3，提交後查過線上。函式 510 → 511。
> · 🆕 `admin_fin_range_tx(p_store uuid, p_from date, p_to date)`：STABLE、DEFINER、finance.read，只給 authenticated；回 `{ok, from, to, expenses:[{id,date,code,amount,note,fixed}]}`（含頭尾兩天）。只讀，不呼叫 `_fin_carry`
>
> ### 🆕 2026-12-05 增補 219（歸檔 `2026-12-05_開店投資備註與科目整理.sql`）
> **基準：`sql/applied/` 有 542 個檔案**。驗證 6/6，提交後查過線上。只動資料。
> · 開店投資 47 筆：改名 36、換細項 10（付款細項跟所屬財產科目對齊，對不上 8 → 0；兩張運費單改資訊設備）；金額不動 3,615,877
> · 每月費用「辦公椅零件稅費」→「辦公椅零件進口關稅」（263，留在修繕費：進口關稅算進買的東西的成本）
>
> ### 🆕 2026-12-05 增補 218（歸檔 `2026-12-05_每月費用備註與科目整理.sql`）
> **基準：`sql/applied/` 有 541 個檔案**。驗證 6/6，提交後查過線上。函式數不變（510）。只動資料與細項。
> · 🆕 細項 `adm_fine`「其他費用－罰鍰」（管理、其他費用或損失、variable；稅法不能列費用，報稅時剔除）
> · 匯入的自由店費用 364 筆：348 筆只改備註（266 → 253 種寫法）、16 筆換細項；金額不動（1,055 筆 2,239,113）
> · 細項說明更新：pay_welfare（員工旅遊）、adm_legal（外部人士車馬費）、ops_card_fee（銀行手續費）、ops_tiles（補充的麻將椅）
>
> ### 🆕 2026-12-05 增補 217（歸檔 `2026-12-05_折舊殘值改成0.sql`）
> **基準：`sql/applied/` 有 540 個檔案**。驗證 6/6，提交後查過線上。表、函式數不變（510）。
> · `_fin_dep_residual` 改成一律回 0（原本成本÷(年數+1)，是實務慣例不是法條）；全系統只有這一支決定殘值
> · 自由店照年數攤四項：每月折舊 44,433 → 53,319；12 月累計 1,546,251、帳面 1,652,914；每月損益的折舊與攤提加總 1,857,963
>
> ### 🆕 2026-12-04 增補 216（歸檔 `2026-12-04_資產清冊.sql`）
> **基準：`sql/applied/` 有 539 個檔案**。驗證 10/10，提交後查過線上。表 93 → 94、函式 +8。
> · 🆕 表 `fin_assets`（財產目錄：code 唯一／name／spec／qty／unit／account → fin_accounts／treatment ∈ depreciate·expensed／acquired_on／in_service_on／useful_years（depreciate 才有）／status ∈ in_use·disposed·sold／disposed_on 可空／disposal_note／location／note），RLS 開、0 policy
> · 🆕 `fin_entries.asset_id` → fin_assets（只限 capex，`fin_entries_asset_capex_only`）；財產成本 ＝ 掛在它底下的付款加總，不另存
> · 🆕 `_fin_dep_residual(cost, years)`＝成本÷(年數+1)、`_fin_dep_monthly(cost, years)`；`_fin_asset_calc(org, store, asof)` 回 cost/residual/monthly/months/accum/book
> · 🆕 `admin_fin_assets_tx`／`admin_fin_asset_save_tx`（14 參數，p_entries uuid[] ＝ 整份付款清單）／`admin_fin_asset_status_tx`／`admin_fin_asset_delete_tx`：finance.read／write，只給 authenticated
> · `_fin_pnl_core` 每月多 `dep`（折舊＋費用化列管當月付款），併進 `exp_total` 與 `exp.dep`；`admin_fin_pnl_tx` 的 groups 多一個 `{code:'dep', label:'折舊與攤提'}`
> · `admin_fin_delete_entry_tx`：付款掛在財產底下 ⇒ 回 `in_asset` 不刪
> · 資料：自由店財產 33 項（照年數攤 4：3,199,165／費用化列管 29：311,712，報廢 1），連 46 筆付款；32 筆 capex 改 expense
>
> ### 🆕 2026-12-04 增補 215（歸檔 `2026-12-04_牌具改麻將用品.sql`）
> **基準：`sql/applied/` 有 538 個檔案**。驗證 1/1，提交後查過線上。只動資料：`ops_tiles` 名稱 → 「雜項購置－麻將用品」（子目沒有官方標準，使用者定）
>
> ### 🆕 2026-12-04 增補 214（歸檔 `2026-12-04_費用細項改正式名稱並加說明.sql`）
> **基準：`sql/applied/` 有 537 個檔案**。驗證 8/8，提交後查過線上。函式數不變（存細項那支 DROP 重建）。
> · 🆕 `fin_categories.description`（白話說明＋例子）；費用 39 ＋ 開店投資 11 個細項全部改名並填說明
> · 名稱來源：財政部營所稅結算申報書（111 年度）營業費用第 10～32 欄＋明細表；開店投資用經濟部會計科目。同科目多個細項寫「科目－子目」
> · `admin_fin_category_save_tx` 多 `p_description text default null`（null ＝ 不變、空白 ＝ 清掉、最多 60 字）；`admin_fin_month_tx`／`admin_fin_categories_tx` 回傳 description
>
> ### 🆕 2026-12-04 增補 213（歸檔 `2026-12-04_空調扣掉政府補助.sql`）
> **基準：`sql/applied/` 有 536 個檔案**。驗證 2/2，提交後查過線上。只動資料。
> · 匯入的空調 342,000 → 220,750（政府補助 121,250 沖減成本，備註留總價與補助）⇒ 匯入的開店投資 79 筆 3,649,078
>
> ### 🆕 2026-12-04 增補 212（歸檔 `2026-12-04_空調只留342000那一筆.sql`）
> **基準：`sql/applied/` 有 535 個檔案**。驗證 3/3，提交後查過線上。只動資料。
> · 匯入的空調只留 2024-08-12 的 342,000，14 期 × 10,000 軟刪 ⇒ 匯入的開店投資剩 79 筆 3,770,328
>
> ### 🆕 2026-12-04 增補 211（歸檔 `2026-12-04_刪掉匯入的8月薪資.sql`）
> **基準：`sql/applied/` 有 534 個檔案**。驗證 3/3，提交後查過線上。只動資料。
> · 匯入資料裡唯一一筆薪資（2024-09-07「8月薪資」104,174）軟刪 ⇒ 匯入的每月費用剩 1,023 筆 2,205,912
>
> ### 🆕 2026-12-04 增補 210（歸檔 `2026-12-04_匯入自由店期初與營運支出.sql`）
> **基準：`sql/applied/` 有 533 個檔案**。驗證 7/7，提交後查過線上。表、函式數不變（只動約束與資料）。
> · `fin_entries_source_check` 改成 `source ∈ ('manual','carried','import')` —— `import` ＝ 從 Excel 匯入的舊帳，整批認得回來
> · 🆕 費用細項 `adm_royalty`「加盟月費」（`grp_adm`、sort 6090、科目 權利金、固定）
> · 資料：MAYU 高雄自由店 2024-03-29～2026-12-03，開店投資 93 筆 3,910,328 ＋ 每月費用 1,024 筆 2,310,086 ＝ 6,220,414；`is_fixed = false`、登記人記老闆
> · 撤掉整批：`update fin_entries set deleted_at = now() where source = 'import' and store_id = '22222222-2222-2222-2222-222222222222'`
>
> ### 🆕 2026-12-04 增補 209（歸檔 `2026-12-04_LINE大頭貼每日同步.sql`）
> **基準：`sql/applied/` 有 532 個檔案**。驗證 5/5，第一次手動觸發後查過線上（169 位：查到 146、換網址 145、不是好友 23）。表 93、函式 503。
> · 🆕 表 `line_avatar_checks(member_id pk → members, checked_at, result ∈ ok／no_picture／not_friend／error, detail, changed_at)`，RLS 開、0 policy
> · 🆕 `line_avatar_claim_tx(p_key, p_limit)`、`line_avatar_report_tx(p_key, p_member_id, p_result, p_url, p_detail)`：只給 service_role，鑰匙比對 vault `push_worker_key`
> · 🆕 `_line_avatar_kick()`（pg_net 打 Edge Function `line-avatar-sync`）＋ pg_cron `line-avatar-sync` `10 19 * * *`（台北 03:10）
> · ⚠ 指向 members 的外鍵多一個（合併會員時要搬）
>
> ### 🆕 2026-12-04 增補 208（歸檔 `2026-12-04_營收起算日併入上線日.sql`）
> **基準：`sql/applied/` 有 531 個檔案**。驗證 7/7，提交後查過線上。表 92、函式 500（不變）。
> · 🗑 **`orgs.pos_revenue_from` 已刪**（增補 205 加的），併入 `orgs.live_from`
> · `_fin_pnl_core`：`cut` 改讀 live_from（欄位名 `lv`）、`os_all` 多帶 `paid_at`、營收只算 `paid_at >= lv`
> · `admin_fin_set_month_revenue_tx`：`v_cut := _biz_date(live_from)`
> · `_member_orders_core`、`_ops_report_core`（2 處）：`o.paid_at >= coalesce(live_from, 'infinity')`
> · ⇒ 「從哪天起訂單是真的」全庫只剩 live_from（同 `v_real_*`、`_tier_spend`）；上線日設成那天台北 06:00
> · ⚠ 增補 205–207 寫的 `pos_revenue_from` 已經不存在
>
> ### 🆕 2026-12-04 增補 207（歸檔 `2026-12-04_會員消費紀錄也看POS營收起算日.sql`）
> **基準：`sql/applied/` 有 530 個檔案**。驗證 4/4，提交後查過線上（起算日在 `_member_orders_core` 出現 1 次、只有一個版本；訂單沒被動）。表 92、函式 500（不變）。
> · `_member_orders_core`（會員 App 錢包「最近消費」＋ POS 會員查詢「最近消費」共用）：消費單那一段多 `_biz_date(o.paid_at) >= coalesce(pos_revenue_from, '9999-12-31')` ⇒ 起算日沒設時一筆訂單都不列
> · 儲值單那一段不變；POS 桌帳收據 `get_session_member_orders_tx` 不變
>
> ### 🆕 2026-12-04 增補 206（歸檔 `2026-12-04_終身價值也看POS營收起算日.sql`）
> **基準：`sql/applied/` 有 529 個檔案**。驗證 2/2，提交後查過線上（`_ops_report_core` 裡起算日出現 2 次、只有一個版本；付款訂單 145 筆沒被動）。表 92、函式 500（不變）。
> · `_ops_report_core` 的客人終身價值（lifetime）讀訂單那一行多 `_biz_date(o.paid_at) >= coalesce(pos_revenue_from, '9999-12-31')` ⇒ 累計營收、平均每位貢獻跟著起算日；客人數、回頭率不受影響
>
> ### 🆕 2026-12-04 增補 205（歸檔 `2026-12-04_POS營收起算日.sql`）
> **基準：`sql/applied/` 有 528 個檔案**。驗證 4/4，提交後查過線上。表 92、函式 500（不變）。
> · 🆕 `orgs.pos_revenue_from date`（可空）：POS 營收起算日。null ＝ 訂單一律不算營收（現在）；有值 ＝ 那天（營業日）起才算
> · `_fin_pnl_core`：營收只算起算日之後的訂單；月份起點仍算第一筆訂單（不管起算日）
> · `admin_fin_set_month_revenue_tx`：整個月都在起算日之後、又有訂單才回 has_orders
> · `_ops_report_core`：`insert into _os` 多一行 `_biz_date(o.paid_at) >= coalesce(pos_revenue_from, '9999-12-31')`（文字替換只改這一行）
>
> ### 🆕 2026-12-04 增補 204（歸檔 `2026-12-04_開店投資也能管理分類.sql`）
> **基準：527 個檔案**。驗證 3/3，提交後查過線上。`admin_fin_categories_tx()` → **`admin_fin_categories_tx(p_kind text)`**（DROP 重建、只給 authenticated）；
> save／active／delete 三支改成費用與開店投資都能管（種類跟著大類，開店投資 cost_behavior 一律 null、科目只能選 kind = capex 的）

> ### 🆕 2026-12-04 增補 203（歸檔 `2026-12-04_暫停每日報表LINE推播.sql`）
> **基準：`sql/applied/` 有 526 個檔案**。驗證 1/1，提交後查過線上。只改排程：`daily-report`（每天 22:30 UTC ＝ 台北 06:30）active = false，結構不變。

> ### 🆕 2026-12-04 增補 202（歸檔 `2026-12-04_開店投資三大類.sql`）
> **基準：`sql/applied/` 有 525 個檔案**。驗證 5/5，提交後查過線上。表 92、函式 500（不變）。
> · 開店投資改三層：大類 `cg_fixed` 固定資產／`cg_deposit` 押金／`cg_intang` 開辦與無形 → 11 細項（原 4 個代碼保留、改名掛上大類，新增
>   `cap_aircon`／`cap_kitchen`／`cap_it`／`cap_furniture`／`cap_cip`／`cap_util_dep`／`cap_franchise`）
> · `fin_categories_group_check` 放寬成費用與開店投資都能有大類；新增 `fin_categories_capex_item_check`（開店投資細項要有科目與大類）
> · `fin_accounts` 開店投資科目照經濟部代碼表：租賃權益改良、機（器）具及設備、生財器具、未完工程及預付購置設備款、開辦費、特許權、存出保證金（拿掉「（資產）」後綴），共 34 個
> · `admin_fin_pnl_tx` 的大類清單只取費用的（不然開店投資的大類會變成損益表欄位）

> ### 🆕 2026-12-04 增補 201（歸檔 `2026-12-04_費用分類管理.sql`）
> **基準：`sql/applied/` 有 524 個檔案**。驗證 5/5，提交後查過線上；行為 13/13（`sql/checks/2026-12-04_驗費用分類管理.sql`，回滾後沒有殘留）。
> 表 91 → **92**、函式 496 → **500**。
> · 🆕 `fin_accounts(name pk, kind revenue|expense|capex, sort)`：會計科目清單 31 個（費用 26 照查核準則條名、開店投資 4、營收 1）。RLS 開、0 policy
> · `fin_categories`：`account` 外鍵到 `fin_accounts(name)`（on update cascade）；費用細項一定要有科目、固定／變動、大類（`fin_categories_expense_item_check`）；
>   同一種類細項名稱不能重複（`uq_fin_categories_label`，不分大小寫、去頭尾空白）；補稽核欄位 `created_by_staff_id`／`updated_by_staff_id`／`updated_at`
> · 🆕 `admin_fin_categories_tx()`、`admin_fin_category_save_tx(code, parent, label, account, behavior)`、`admin_fin_category_active_tx(code, active)`、
>   `admin_fin_category_delete_tx(code)`：全部 can('finance.write')、只給 authenticated；只管費用細項，大類／開店投資／營收回 not_found；
>   刪除只限從沒登記過（含已刪除的那幾筆）
> · 改：`admin_fin_month_tx` 類別連停用的也回（多 `active`）；`admin_fin_save_entry_tx` 停用的細項只能用在「改一筆本來就是它的」；
>   `_fin_carry`／`_fin_pending`／`_fin_recall` 跳過停用的細項

> ### 🆕 2026-12-04 增補 200（歸檔 `2026-12-04_費用會計科目照查核準則更新.sql`）
> **基準：`sql/applied/` 有 523 個檔案**。驗證 3/3，提交後查過線上。只改資料，表、函式數不變（91／496）。
> `fin_categories.account` 改成《營利事業所得稅查核準則》第五章第二節的條名：勞退提撥 → 薪資支出（第 71 條）、
> 水電瓦斯費 → 水電費瓦斯費（第 82 條）、牌具與桌墊耗損 → 雜項購置（第 84 條）、其他費用 → 其他費用或損失（第 103 條）、
> 進貨（銷貨成本）→ 進貨（經濟部代碼表 512）。大樓管理費維持租金支出；開店投資與營收不動。仍是草稿，待會計師確認

> ### 🆕 2026-12-04 增補 199（歸檔 `2026-12-04_每月損益.sql`）
> **基準：`sql/applied/` 有 522 個檔案**。驗證 4/4，提交後查過線上；行為 6/6（`sql/checks/2026-12-04_驗每月損益.sql`，回滾後樣本 0 列）。
> 函式 493 → **496**，表 91（不變）。
> · `_fin_pnl_core(org, store)`（內部）：每個月一列 `{month, src, rev_total, rev{四類}, discount, exp_total, exp{大類}}`
>   · src：`sys` 有訂單（已付款、排除測試帳號、營業日，同報表 `_ops_report_core` 的 `_os`；營收 ＝ payable，四類是品項小計、另列折扣）／
>     `man` 沒訂單有補登／`mix` 兩樣都有（相加）／`miss` 都沒有（rev_total ＝ null）
>   · 起點：最早一筆 fin_entries（含開店投資）或最早一筆訂單的月份；終點：這個月。store 給 null ＝ 全部實體門市
> · `admin_fin_pnl_tx(store)`：can('finance.read')；`admin_fin_set_month_revenue_tx(store, month, amounts jsonb)`：can('finance.write')，
>   有系統訂單的月份回 `has_orders`；存法 ＝ 那個月原本的營收登記標刪除，再在 1 號寫四列

> ### 🆕 2026-12-04 增補 198（歸檔 `2026-12-04_費用分類改三層.sql`）
> **基準：`sql/applied/` 有 521 個檔案**。驗證 7/7，提交後查過線上；行為 6/6（`sql/checks/2026-12-04_驗費用分類三層.sql`，回滾後樣本 0 列）。
> 函式 493（不變，只改既有的），表 91（不變）。
> · 使用者：「我要一次到尾，費用分類也要細分，參考世界級企業」。分層對照商品（大分類 → 子分類 → 營收類別 ＋ 開關）
> · `fin_categories` 加 `parent_code`（細項 → 大類）、`is_group`、`account`（會計科目，🔴 草稿待會計師確認）、`cost_behavior`（fixed／variable）；
>   CHECK `fin_categories_behavior_check`、`fin_categories_group_check`（大類只能是費用、不掛在別的大類下）
> · 大類 6（照 USAR 損益表順序）：`grp_cogs` 銷貨成本／`grp_labor` 人事／`grp_ops` 營運／`grp_mkt` 行銷／`grp_occ` 場地／`grp_adm` 管理
> · 細項 38（前綴 `cogs_`4／`pay_`8／`ops_`11／`mkt_`3／`occ_`4／`adm_`8），一個細項只對一個會計科目
> · 🗑 12-03 的舊 8 類（cogs／payroll／rent／utilities／marketing／maintenance／fees／admin）**已刪除**（一筆都沒用過）
>   ⇒ `sql/checks/2026-12-04_驗每月費用登記.sql` 用舊代碼，之後跑不動
> · 開店投資補會計科目（租賃權益改良、生財器具、存出保證金為資產；開辦費為費用），營收補「營業收入」
> · `admin_fin_month_tx` 的 categories 多回 `parent`／`group`／`account`／`behavior`；`admin_fin_save_entry_tx` 只收細項（不能記在大類上）
> · `_fin_pending` 改成**同細項就算對上**（照筆數一筆抵一筆，不再比備註）

> ### 🆕 2026-12-04 增補 197（歸檔 `2026-12-04_每月費用登記_固定費用與提醒.sql`）
> **基準：`sql/applied/` 有 520 個檔案**。驗證 8/8，提交後查過線上；行為 11/11（`sql/checks/2026-12-04_驗每月費用登記.sql`，回滾後樣本 0 列）。
> 函式 489 → **493**，表 90 → **91**。
> · 用途：管理後台「每月費用登記」（12-03 的「營收與費用」改版，卡片式）的三個功能：每月固定自動帶入、還沒登記的提醒、記住上次的類別
> · `fin_entries` 加三欄：`is_fixed`（每月固定，只有費用，CHECK `fin_entries_fixed_expense_only`）、
>   `from_entry_id`（從上個月哪一筆來）、`source` ∈ `manual`／`carried`（CHECK `fin_entries_source_check`）
>   · 唯一索引 `uq_fin_carry (from_entry_id) where source = 'carried'`：一筆固定費用只往下帶一次，**刪掉的也算** ⇒ 刪了不會長回來
> · 新表 `fin_entry_skips`（`entry_id` 主鍵 ＝ 上個月那一筆、`store_id`、`skipped_by_staff_id`）：提醒按「這個月沒有」。RLS 開、0 條 policy
> · 內部函式（前端叫不到，只有 postgres／service_role）：
>   `_fin_carry(store, upto)` 從最早一筆固定費用一路帶到那個月（還沒到那一天的不帶、月底帶到月底、那個月已有同類別同備註的不帶）
>   `_fin_pending(store, month)` 上個月非固定、這個月沒被指著也沒有同類別同備註、沒按跳過的
>   `_fin_recall(store, month)` 登記過的備註各留最近一筆（開頭「N 月」換成這個月）
> · `admin_fin_month_tx` **改成 volatile**（打開月份時先叫 `_fin_carry`，會寫入），多回 `carried`／`pending`／`recall`，費用每筆多 `fixed`／`from`／`source`
> · `admin_fin_save_entry_tx` **DROP 重建，8 個參數**（多 `p_fixed`、`p_from`，都有預設值）；新增 `admin_fin_skip_tx(p_entry)`。授權只給 authenticated，函式裡 `can('finance.write')`

> ### 🆕 2026-12-03 增補 196（歸檔 `2026-12-03_營收與費用登記.sql`）
> **基準：`sql/applied/` 有 519 個檔案**。驗證 8/8，提交後查過線上；行為 18/18（`sql/checks/2026-12-03_驗營收與費用登記.sql`，回滾後樣本 0 列）。
> 函式 485 → **489**，表 88 → **90**。
> · 用途：管理後台「營收與費用」頁手動登記每日營收、費用、開店投資（使用者要補過去兩年的帳，一間店、每天一筆、自己打）。
>   🔴 **過去的營收不補成訂單**：這兩張表跟 `orders` 完全分開（訂單會連動會員等級、發票、來店紀錄）
> · 新表 `fin_categories`（主檔 16 列，`code` 主鍵）：`kind` ∈ `revenue`／`expense`／`capex`、`label`、`sort`、`is_active`
>   · 營收 4：`venue_fee`／`fnb`／`retail`／`other` —— **代碼跟 `products.revenue_type` 同一組**（日後兩邊的數字才接得起來）
>   · 費用 8：`cogs` 進貨成本／`payroll` 人事／`rent` 租金／`utilities` 水電瓦斯網路／`marketing` 行銷／`maintenance` 設備維修與耗材／`fees` 系統與手續費／`admin` 管理雜支
>   · 開店投資 4：`cap_fitout` 裝修／`cap_equipment` 設備／`cap_deposit` 押金／`cap_opening` 開辦費（押金是一個類別，不另開欄位）
> · 新表 `fin_entries`：`org_id`／`store_id`／`entry_date`／`kind`／`category_code`／`amount`（bigint，≥ 0）／`note`／
>   `created_by_staff_id`／`updated_by_staff_id`／`created_at`／`updated_at`／`deleted_at`（軟刪）
>   · 部分唯一索引 `uq_fin_revenue_day (store_id, entry_date, category_code) WHERE kind = 'revenue' AND deleted_at IS NULL`：每日營收一天一類一格；費用與開店投資同一天可以很多筆
>   · 索引 `ix_fin_entries_store_date`
>   · 「沒填」與「0」是兩件事：沒有那一列 ＝ 還沒補；金額 0 ＝ 那天確實沒有收入（公休）
> · 兩張表 RLS 開、0 policy，`anon`／`authenticated` 對表沒有任何權限 —— 只能走下面四支
> · 新函式（全部 DEFINER、`can('finance.write')` ＝ 總部與老闆、操作者從 `current_staff()` 取、只授權 `authenticated`）：
>   · `admin_fin_month_tx(p_store, p_month)` → `{ok, month, today, categories, revenue[], expenses[], capex[]（整間店）, months[]（每個月補了幾天、營收與費用合計）}`
>   · `admin_fin_set_revenue_tx(p_store, p_date, p_code, p_amount)`：寫一格；`p_amount` 給 null ＝ 清空那一格。擋未來日期與 2015 年以前（`bad_date`）、不是營收類別（`bad_category`）、負數（`bad_amount`）
>   · `admin_fin_save_entry_tx(p_id, p_store, p_date, p_code, p_amount, p_note)`：新增（`p_id` null）或修改費用／開店投資；種類由類別帶出、金額要大於 0、備註去頭尾空白最多 200 字
>   · `admin_fin_delete_entry_tx(p_id)`：軟刪，找不到回 `not_found`
> · ⏳ 還沒做：每月損益、切換日（上線前讀 `fin_entries`、上線後讀 `orders`）、回本進度、月結鎖定、匯出給會計師
> · 📌 順帶補記兩份先前歸檔時沒寫增補的：`2026-11-19_報價自動套用優惠券.sql`（`pos_quote_tx` 多 `p_auto_coupons`、新增 `_auto_coupons`，函式 484 → 485）、
>   `2026-11-20_陳81評價改回還沒評.sql`（只改資料）
>
> ### 🆕 2026-11-18 增補 195（歸檔 `2026-11-18_同桌文字評價.sql`、`2026-11-18_萱設成名人玩家.sql`）
> **基準：`sql/applied/` 有 515 個檔案**。驗證 8/8，提交後查過線上。函式 477 → **484**，表 87 → **88**。
> · 新表 `member_reviews`（同桌文字評價）：`session_id`／`rater_id`／`target_id`／`good`／`body`（1～30 字）／`reported_at`／`removed_at`／`removed_by_staff_id`；
>   唯一 `(session_id, rater_id, target_id)`；RLS 開、0 policy，前端與 anon 都碰不到表
> · 新函式：會員 `set_review_tx(target, session, body)`（好評負評看讚／倒讚，空字串＝刪掉）、`list_member_reviews_tx(target, filter, before, limit)`（不回寫的人與門市）、
>   `report_review_tx(review)`（只有被評的人）；後台 `admin_list_reviews_tx`、`admin_review_action_tx(review, remove|restore|dismiss)`（`can('review.write')`）；
>   內部 `_review_text_problem`（禁字）、`_trg_vote_removed_drop_review`（讚／倒讚收回時刪留言，掛在 `member_likes`、`member_dislikes` 的 after delete）
> · ✅ 檢字規則修正 `2026-11-18_評價檢字修正.sql` 已跑（10/10，提交後查過線上；基準 516 個檔案）——
>   不再誤擋「值得信賴」「online」
> · 資料：萱（11/17 加入那位）`legend_title = '名人玩家'`
>
> ### 🆕 2026-11-14 增補 194（歸檔 `2026-11-14_桌況回傳在座客人名字.sql`）
> **基準：`sql/applied/` 有 513 個檔案**。驗證 4/4，提交後查過線上；函式數 477 不變。
> · 改 `list_tables_tx`：每張桌多回 `player_names`（在座、沒離座的人，照座位再照入座時間；被隱藏的會員本來就是「隱藏的會員」）。
>   名字叫 `player_names` 不叫 `players`（待辦 35：`players` 這個名字在別支是陣列、曾經在這支是數字）。簽名不變
> · ⚠ 跑的當下沒有桌在打，驗證段只證明了「空桌名字數 ＝ 0」；正對照另外用同一段寫法套在最近一場收過的牌局（4 人 → 4 個名字）
> · ⏳ POS 桌卡還沒讀它（等整合版外觀定案）
>
> ### 🆕 2026-11-14 增補 193（歸檔 `2026-11-14_生日券發放與生日鎖.sql` ＋ `…_發券函式修正變數撞名.sql`）
> **基準：`sql/applied/` 有 512 個檔案**。驗證 5/5 ＋ 修正 4/4，兩份都提交後查過線上。函式 476 → **477**（多 `pos_set_member_birthday_tx`）。
> · 改 `admin_upsert_coupon_tx`：「免費 ＋ 指定當日暢打（`SVC-TBL-DAY`）」＝ 生日券（kind `birthday`），效期欄位不存；其他不參與折扣的商品照舊不准做免費券。回傳多 `kind`
> · 改 `admin_grant_coupon_tx`：生日券逐人算效期（生日前後各 15 天，台北日期；過了生日 ＋15 天看明年；2/29 平年當 2/28）、逐人檢查資格
>   （有生日／註冊滿 30 天／來店過＝有付款訂單或坐過非好友練習賽的場次／可用日在 60 天內／那一年沒發過），不符合的放 `skipped` 並寫原因；生日券每人一張。一般券回傳多 `skipped: []`
> · 改 `set_my_birthday_tx`：生日填過就不能自己改（`birthday_locked`），填一樣的照回成功
> · 🆕 `pos_set_member_birthday_tx(member, birthday)`：只有店員能叫，每次改寫一列 🆕 `member_birthday_changes`（RLS 開、0 policy）。⏳ POS 畫面還沒做
> · 改 `admin_list_coupons_tx`（多回 `kind`）、`admin_list_member_coupons_tx`（多回 `valid_from`）
> · 🔴 第一份讓發券函式多了 record 變數 `m`，跟「名單都存在嗎」那一句的表格別名 `m` 撞名 ⇒ **所有券都發不出去**，修正檔改名 `bm`。
>   中間沒有人發券，沒有損失。驗證段只看「新版內容在不在」所以沒抓到 —— 修正檔的驗證段改成真的發一次
>
> ### 🆕 2026-11-14 增補 192（歸檔 `2026-11-14_檯費優惠擇優與生日券計價.sql` ＋ `…_修正鎖住檯費那一輪.sql`）
> **基準：`sql/applied/` 有 510 個檔案**。驗證 7/7 ＋ 修正 3/3，兩份都提交後查過線上；行為 13/13（`sql/checks/2026-11-14_驗檯費優惠擇優與生日券計價.sql`）。函式數 476 不變。
> · 🔴 **檯費只用一種優惠**：`_cart_pricing` 在券／牌咖團優惠（商人熊）／會員折扣三個裡挑折最多的；一樣大時用會員折扣，券要「嚴格比較多」才用。
>   券只折檯費又沒比較多 ⇒ 結帳失敗並說明（券不會被用掉）；同時涵蓋餐飲的券 ⇒ 鎖住檯費重算一次、改折餐飲。
>   餐飲券、商品券不再讓商人熊消失（推翻 11-01「選了券就走正常結帳」）。回傳多 `fee_choice`、`fee_options`
> · 🆕 `coupons.kind` 可以是 `birthday`：免費送一份指定商品（當日暢打），那個商品不參與折扣也照送、只送一份，不算檯費優惠（不跟商人熊搶）
> · 🆕 `member_coupons.valid_from`（幾時起能用，`_cart_pricing` 會擋）、`birthday_year` ＋ 唯一索引 `uq_member_coupons_birthday_year`（每人每年一張生日券）
> · 改 `pos_quote_tx`：多回 `coupon_options`（每一張券這次單獨用能不能用、省多少、不能用的原因），報價失敗時也回；簽名不變
> · 改 `pos_member_detail_tx`（券多回 `valid_from`、`kind`）、`get_wallet_tx`（券多回 `valid_from`）
> · ⚠ 第一份**不能重跑**：它用字串取代替兩支清單函式加欄位，重跑會加第二次
>
> ### 🆕 2026-11-14 增補 191（歸檔 `2026-11-14_收掉優惠券舊欄位applies_to.sql`）
> **基準：`sql/applied/` 有 508 個檔案**。驗證 5/5，提交後查過線上（函式 477 → **476**）。待辦 0.8 到這裡全部收完。
> · 🗑 `coupons.applies_to`（連同 `coupons_applies_to_check`）、觸發器 `trg_coupons_applies_to_frozen` 與它的函式 —— 適用範圍只剩規則表 `coupon_scopes`
> · 改 `pos_member_detail_tx`：券不再回 `applies_to`（POS 從來沒讀它），其餘照舊；簽名不變、店員照樣叫得動
>
> ### 🆕 2026-11-14 增補 190（歸檔 `2026-11-14_發券後台.sql`）
> **基準：`sql/applied/` 有 507 個檔案**。驗證 5/5，提交後查過線上（函式 472 → **477**、表 86 不變）；行為 14/14（`sql/checks/2026-11-14_驗發券後台.sql`，含「後台發的券在結帳計價真的折得到」正對照），回滾後券 5 張、發出 7 張，沒留下測試券。
> · 🆕 `member_coupons.granted_by_staff_id`（誰發的，後端從登入身分填）、`grant_note`（發券備註，只有後台看得到）；11-14 之前發的 7 張是 null
> · 🆕 `admin_list_coupons_tx()`（含發出／未使用／已用／過期張數、適用範圍）、`admin_upsert_coupon_tx(...)`（新增與編輯共用；🔴 已發出的券不能改折扣內容；舊分類 kind 由適用範圍推出來）、
>   `admin_set_coupon_active_tx`（停用＝不能再發，已發出的照樣能用）、`admin_grant_coupon_tx(coupon, members[], qty, note)`（最多 200 位、每人 1～10 張；到期日在發券那一刻算好寫進每一張）、
>   `admin_list_member_coupons_tx(coupon, status, limit)`；權限碼 `coupon.write`，全部只給 authenticated
>
> ### 🆕 2026-11-14 增補 189（歸檔 `2026-11-14_門市照片與地圖位置.sql`）
> **基準：`sql/applied/` 有 506 個檔案**。驗證 5/5 ＋ 行為 12/12（`sql/checks/2026-11-14_驗門市照片與地圖位置.sql`），提交後查過線上；行為測試回滾後 Storage 0 個檔案、S01 沒被改到。線上：表 86 不變、函式 469 → **472**、public policy 33 不變、**storage policy 0 → 2**。
> · 🆕 `_store_photo_writable(name)`：`can('store.write')` ＋ 路徑第一層是本機構某間門市的 id（Storage 規則用，authenticated 叫得動）
> · 🆕 storage 規則 `store_photos_insert`／`store_photos_delete`（bucket store-photos，只給 authenticated、只認上面那支）；不給 select／update（公開 bucket 走公開網址，改圖換新檔名）
> · 🆕 `admin_set_store_photos_tx(id, photos jsonb)`：換整份照片清單（最多 8 張、路徑必須是 `<門市 id>/<uuid>.webp|jpg`、要真的已上傳），回傳 `removed` 讓後台刪檔
> · 🆕 `admin_set_store_location_tx(id, lat, lng)`：兩個都空＝清掉；範圍限台灣（緯度 21～27、經度 118～123），四捨五入到 6 位
> · 改 `admin_list_stores_tx` 多回 lat／lng／photos；`list_stores_tx` 多回 parking／photos（會員 App 門市抽屜用，anon 照舊叫得動）
> · 錯誤儀表 ⑭：store-photos 開始算孤兒檔（沒有任何門市的 photos 指向它）
>
> ### 🆕 2026-11-14 增補 188（歸檔 `2026-11-14_即時通話轉送憑證的防線.sql`）
> **基準：`sql/applied/` 有 505 個檔案**。驗證 5/5 ＋ 行為 6/6（`sql/checks/2026-11-14_驗轉送憑證的防線.sql`），提交後查過線上；行為測試回滾後沒留下任何紀錄。線上：表 85 → **86**、函式 468 → **469**、policy 33 不變。
> · 🆕 `online_ice_log`（每次 Edge Function 要發即時通話的轉送憑證就記一筆：org／session／member／eligible／reason）；RLS 開、0 policy ⇒ 前端讀寫不了
> · 🆕 `online_ice_issue_tx(session, member)`：有資格 ＝ 進行中的線上牌局、自己坐著、同桌至少一個別的真人、24 小時內有資格不超過 30 次；不合格回原因（not_open／not_seated／no_humans／daily_limit），不是線上牌局回 not_online 且不記。只有 service_role 叫得動
> · Cloudflare 轉送還沒開通（使用者暫緩）；這是開通前先做的防線，錯誤儀表 ㉔ 看發放量
>
> ### 🆕 2026-11-13 增補 187（歸檔 `2026-11-13_線上好友房_小熊表情.sql`）
> **基準：`sql/applied/` 有 504 個檔案**。驗證 6/6，提交後查過線上。線上：表 85、policy 33 不變，函式 467 → **468**（+1）。
> · 🆕 `online_seats.emote`（文字，最後一個表情的代碼）、`online_seats.emote_at`（送出時間）—— 只記最後一個，不留歷史
> · 🆕 `online_emote_tx(session, seat, code)`：座位要有人坐著、代碼格式 `^[a-z]{2,16}$`、同一個座位 2 秒內只能送一次（`too_fast`）；寫完 `_tbl_ping` 通知四支手機。只有 service_role（Edge Function `online-game`）叫得動
>   合法代碼的白名單在 `core.mjs` 的 `EMOTES`（nice／cheer／hurry／close／thanks／sorry），句子在 App
> · ✏️ `_online_ctx` 的 `presence` 每個座位多帶 `emote`、`emote_at`（其餘一字不改）
> ⏳ 行為測試 `sql/checks/2026-11-13_驗小熊表情.sql` 會寫入再回滾，唯讀 MCP 跑不了，要在 Dashboard 跑
>

> ### 🆕 2026-11-12 增補 186（歸檔 `2026-11-12_好友練習賽公開佇列.sql`）
> **基準：`sql/applied/` 有 503 個檔案**。驗證 8/8 ＋ 行為 9/9（`sql/checks/2026-11-12_驗好友練習賽公開佇列.sql`），提交後查過線上；行為測試回滾後沒有留下任何樣本。線上：表 85、policy 33 不變，函式 464 → **467**（+3）。
> · 🆕 `friendly_games.is_public`（預設 false）＋ 約束 `friendly_games_public_online_check`（公開的一定是線上開打）；
>   `friendly_game_players.join_source` 多一個值 `queue`（從佇列加入，跟邀請連結的 `link` 分開）
> · 🆕 `_friendly_join(game, source)`：加入的本體（原本寫在 `join_friendly_game_tx` 裡，一字不改搬過來）；從佇列加入時那一場不是公開的 ⇒ 回 `not_found`。前端叫不到
>   ✏️ `join_friendly_game_tx(token)` 改成找到那一場就交給本體（簽名不變）。🔴 **以後改「加入好友練習賽」的規則改 `_friendly_join`**
> · 🆕 `join_public_friendly_tx(game)` 從佇列加入；`list_friendly_queue_tx()` 佇列清單（公開、線上、等人中、沒過開打時間、我不在裡面、沒封鎖、未滿；欄位照配桌清單取名）。兩支開給 authenticated
> · ✏️ `create_friendly_game_tx` 多一個參數 `p_public boolean default false`（放最後；DROP 重建、GRANT 補回）；`_friendly_view` 多回 `is_public`
>

> ### 🆕 2026-11-12 增補 185（歸檔 `2026-11-12_線上開打30分鐘沒動作就收掉.sql`）
> **基準：`sql/applied/` 有 502 個檔案**。驗證 9/9（含拿卡住的那一場做正負對照，測完退回），提交後查過線上。線上：表 85、policy 33 不變，函式 462 → **464**（+2）。
> · 🆕 `_friendly_last_active(game)`：一場好友練習賽最後一次有動靜的時間 ＝ 開打時間、計分板的局、線上的動作（`online_hands.updated_at`，電腦代打也算）取最晚。
>   🆕 `_friendly_idle_limit(mode)`：`online` 30 分鐘、其餘 6 小時。兩支都只給內部用（前端叫不到）
> · ✏️ `sweep_friendly_tx` 第 ③ 段改用上面兩支：線上開打 30 分鐘沒動作就收（計分板維持 6 小時，算法逐場比對跟原本一樣）；
>   作廢時的通知字依玩法不同。簽名不變，授權沒動
>

> ### 🆕 2026-11-11 增補 184（歸檔 `2026-11-11_刪掉舊的加電腦對手函式.sql`）
> **基準：`sql/applied/` 有 501 個檔案**。驗證 4/4，提交後查過線上。線上：表 85、policy 33 不變，函式 463 → **462**（−1）。
> · 🗑 `add_friendly_bots_tx(game, count)` 刪掉了（一次加幾位、照固定順序加）。加電腦對手只剩 `add_friendly_bot_tx(game, bear)`（指定哪一隻）一支。
>   刪之前查過：正式站會員 App（v1111-1943）、三個前端與牌桌後端的程式、資料庫裡的函式與排程，都沒有人叫它
>   ⚠ 下面增補 181、183 提到「舊的那支還留著」的句子已經不是現況；`sql/checks/2026-11-11_驗好友練習賽電腦對手.sql` 因此不能重跑（檔頭有註記）

> ### 🆕 2026-11-11 增補 183（歸檔 `2026-11-11_線上開打不進手機計分板.sql`、`2026-11-11_加電腦對手指定哪一隻.sql`）
> **基準：`sql/applied/` 有 500 個檔案**。兩份的驗證 6/6、5/5，提交後都查過線上。線上：表 85 不變、函式 461 → **463**（＋2）、policy 33 不變。
> · 🆕 `_is_online_session(session)`：這一場是不是好友練習賽的線上開打（`friendly_games.play_mode = 'online'`）。**全系統唯一一份定義**，前端叫不到
> · `_tbl_device`：手機找「這個人現在坐在哪一場」時**跳過線上開打的場次** ⇒ 計分板當成沒有牌局。
>   計分板每一支函式（讀狀態、送出一局、確認、回溯…）都先經過它認裝置，所以改這一處就全部擋住。
>   🔴 起因：線上開打在資料上也是一場開著的牌局，手機計分板綁人不綁桌 ⇒ 線上打到一半打開計分板會看到同一場、還按得了自摸放槍。
>   行為測試 8/8（`sql/checks/2026-11-11_驗線上開打不進手機計分板.sql`）：認裝置回的桌是空的、從計分板送一局送不進去、那一場的計分紀錄維持 0 局
> · `_tbl_state_for_device`：沒有牌局時多回 **`online_playing`**（這支手機的主人正在線上開打）—— 計分板畫面靠它寫「正在線上對戰中」
> · 🆕 `add_friendly_bot_tx(game, bear)`：加電腦對手**指定哪一隻**（`coach`／`chef`／`merchant`）。擋的東西同舊那支，多兩道：代號不認得、那一隻已經在這一場。
>   開給 authenticated；身分只認 `current_member_id()`。行為測試 8/8（`sql/checks/2026-11-11_驗加電腦對手指定哪一隻.sql`）
>   ⏳ 舊的 `add_friendly_bots_tx(game, count)` 還留著（正式站的 App 還在叫）；新版抽屜上線之後沒有人叫，可以刪
> · 📌 歸檔當下對過：線上開打的場次裡 `hands` 21 局 ＝ 線上牌局自己結算寫的 21 局（`online_hands.hand_id`）⇒ 擋住之前沒有人從計分板寫進去過
>
> ### 🆕 2026-11-11 增補 182（歸檔 `2026-11-11_電腦對手改名與頭像.sql`）
> **基準：`sql/applied/` 有 498 個檔案**。驗證 9/9，提交後查過線上。線上：表 85、函式 461、policy 33 都不變（沒有新函式，四支都是原地改）。
> · 三個電腦對手改名：**教練熊（`avatar_bear = 'coach'`）、廚師熊（`chef`）、商人熊（`merchant`）**，頭銜維持「電腦對手」。
>   ⚠ 下面增補 181 寫的「電腦一號／二號／三號、段位熊頭像」已經不是現況。
>   這三個頭像代號只有電腦在用：客人的選頭像清單裡沒有，`set_avatar_tx` 也不收；前端 `images.js` 的 `BOT_BEARS` 認得
> · `add_friendly_bots_tx`：加電腦的先後順序改照頭像代號排（教練熊 → 廚師熊 → 商人熊），不看名字
> · **電腦帳號只出現在好友練習賽線上開打的「加電腦對手」**：`pos_search_members_tx`、`admin_find_members_tx`、`list_members_tx` 三支都加了 `not is_bot`
>   （實際跑一次會員清單：列出 183 位、電腦 0 位）。🔴 **新寫「列出會員給店員或總部看」的函式時要自己排除 `is_bot`**
> · `v_real_members` 補上 `is_bot` 欄位（members 加了欄位而檢視表是寫死的清單，錯誤儀表 ⑫ 當天就紅了）；授權不變，前端讀不到
> · 錯誤儀表 ⑧「近 14 天的新會員」不列電腦
>
> ### 🆕 2026-11-11 增補 181（歸檔 `2026-11-11_好友練習賽_電腦對手.sql`）
> **基準：`sql/applied/` 有 497 個檔案**。驗證 8/8 ＋ 行為 10/10（`sql/checks/2026-11-11_驗好友練習賽電腦對手.sql`），提交後查過線上；行為測試回滾後沒有留下任何樣本。
> 線上：表 85 不變、函式 460 → **461**（＋1）、policy 33 不變；會員多 3 列（電腦對手）共 186。
> · `members` 多一欄 **`is_bot boolean NOT NULL DEFAULT false`**：電腦對手（系統帳號，不是真人）。
>   每個機構三位：電腦一號（銀牌熊頭像）、電腦二號（金牌熊）、電腦三號（白金熊），頭銜「電腦對手」；**一律同時是 `is_test = true`**、沒有 LINE、沒有手機。
>   🔴 **數會員、列會員時要記得它們存在**：排行、報表、`v_real_*` 因為 `is_test` 本來就不會算到；但後台會員清單與 POS 會員搜尋會列出來（還沒濾）
> · `friendly_game_players.join_source` 的 CHECK 多一個值 `bot`（原本 open／link／buddy）
> · 🆕 `add_friendly_bots_tx(game, count)`：開這一場的人替**等人中的線上開打**加 1～3 位電腦；湊滿四位直接成桌。開給 authenticated；身分只認 `current_member_id()`。
>   同一位電腦可以同時在很多場裡（這支不經過「同時只能一場」的檢查）
> · `_friendly_start`：成桌通知不發給電腦。`_settle_notify_on_rank`：牌局結束的通知（與後面排的 LINE 推播）不發給電腦
> · `_friendly_view`、`_online_ctx`：`players` 每人多回 `is_bot`
> · 誰替電腦出牌：Edge Function `online-game`（電腦的座位等同一直開著電腦代打；爆卡時替它選結束整場）。牌理在 `engine.mjs` 的 `botMove`，不在資料庫
>
> ### 🆕 2026-11-11 增補 180（歸檔 `2026-11-11_好友練習賽_特殊規則.sql`）
> **基準：`sql/applied/` 有 496 個檔案**。驗證 8/8 ＋ 行為 7/7（`sql/checks/2026-11-11_驗好友練習賽特殊規則.sql`），提交後查過線上；行為測試回滾後沒有留下任何樣本。
> 線上：表 85、函式 460、policy 33 都不變（一支改簽名、兩支 CREATE OR REPLACE）。
> · `friendly_games` 多一欄 **`special_rules text[] NOT NULL DEFAULT '{}'`**，CHECK `special_rules <@ {quanhong, shaigui, baozi}`：
>   這一場開了哪幾個特殊規則（全紅／骰龜／豹子，代碼同 `scoring_patterns`）。空的 ＝ 都不開（預設）
> · `create_friendly_game_tx` **多一個參數 `p_special_rules text[] default '{}'`**（放最後、有預設值 ⇒ 沒送的舊版 App 照樣叫得動）。
>   改簽名 ⇒ 先 DROP 舊的再重建，GRANT 補給 authenticated（anon、PUBLIC 叫不動）。不認得的代碼直接擋；重複的收成一個、順序固定。回傳多 `special_rules`
> · `_friendly_view(game, member)`：多回 `special_rules`（等人卡、成桌彈窗、邀請卡片讀的）
> · `_online_ctx(session)`：`session` 多回 `special_rules`（牌桌後端照它算台）
> · 🔴 行為變了：線上打以前三個骰子規則一律都算，**現在預設都不算**，開局的人勾了才算。
>   Edge Function `online-game` 要重新部署才會照這一欄算（還沒部署的舊版不認得這一欄，照舊三個都算）
>
> ### 🆕 2026-11-11 增補 179（歸檔 `2026-11-11_線上好友房_自己開電腦代打.sql`）
> **基準：`sql/applied/` 有 495 個檔案**。驗證 7/7 ＋ 行為 8/8（`sql/checks/2026-11-11_驗自己開電腦代打.sql`），提交後查過線上；行為測試回滾後沒有留下任何樣本。
> 線上：表 85 不變、函式 459 → **460**（＋1）、policy 33 不變。
> · `online_seats` 多一欄 **`auto_on boolean NOT NULL DEFAULT false`**：這個座位的人自己開了「電腦代打」。
>   🔴 跟 `auto_since` 是兩件事、不要併成一欄：`auto_since` ＝ 逾時之後後端替他出手，**本人一動就清掉**；`auto_on` ＝ 他自己開的，**要自己關**
>   （併在一起的話，開著代打的人自己的手機每送一個動作就會把標籤清掉）
> · 🆕 `online_set_auto_tx(session, seat, on)`：寫 `auto_on` 並通知四支手機重讀。**只有 service_role 叫得動**；座位由 Edge Function 從登入身分認好傳進來，沒有會員編號參數。
>   不是線上好友房 ⇒ `not_online`；座位沒人坐（含還沒開第一將、座位還沒排）⇒ `bad_seat`
> · `_online_ctx(session)`：`presence` 每個座位多回 `auto_on`；`session` 多回 `game_type`、`started_at`（牌桌底部資訊列的玩法與使用時間）。其餘沒動
> · ⚠ Edge Function `online-game` 要重新部署才有新動作 `auto`，也才會把 `game_type`、`started_at` 交給畫面（`core.mjs` 的畫面是挑欄位給的，不是整包丟）
>
> ### 🆕 2026-11-11 增補 178（歸檔 `2026-11-11_線上好友房_牌桌帶小熊配件.sql`）
> **基準：`sql/applied/` 有 494 個檔案**。驗證 7/7 ＋ 行為 7/7（`sql/checks/2026-11-11_驗牌桌帶小熊配件.sql`），提交後查過線上；行為測試回滾後沒有留下任何樣本。
> 線上：表 85 不變、函式 458 → **459**（＋1）、policy 33 不變。
> · 🆕 `_member_outfit(member) returns jsonb`：這個人的小熊現在穿什麼。只留目前還擁有的那幾件（對 `_member_closet`）；沒存過、沒穿 ⇒ `{}` 不是 null。
>   **只有 service_role 叫得動**（anon、authenticated、PUBLIC 都沒有）—— 給牌桌後端與其他 DEFINER 函式從內部叫
> · `get_my_closet_tx()`：穿搭那一段改叫 `_member_outfit`，回傳跟原本一模一樣（113 位逐人比對 0 位不同）。簽名沒變、授權沒掉
> · `_online_ctx(session)`：`players` 每人多一個 `outfit`（物件）。Edge Function `online-game` 不用重新部署 —— 它把 players 原樣交給畫面
> · 📌 目前只有 1 個成就會送配件（`beanie`），線上只有 1 位會員穿著配件；其餘配件的取得方式還沒有後端來源
>
> ### 🆕 2026-11-11 增補 177（歸檔 `2026-11-11_線上好友房_開一場選線上打.sql`）
> **基準：`sql/applied/` 有 493 個檔案**。驗證 7/7 ＋ 行為 12/12（`sql/checks/2026-11-11_驗開一場選線上打.sql`），提交後查過線上；行為測試回滾後沒有留下任何樣本。
> 線上：表 85、函式 458、policy 33 都不變（一支改簽名、兩支 CREATE OR REPLACE）。
> · `create_friendly_game_tx` **多一個參數 `p_play_mode text default 'scoreboard'`**（放最後、有預設值 ⇒ 沒送的舊版 App 照樣叫得動）。
>   改簽名 ⇒ 先 DROP 舊的再重建，GRANT 補給 authenticated（anon、PUBLIC 叫不動）。只收 `scoreboard`／`online`；**線上打只有台麻**。回傳多 `play_mode`
> · `_friendly_view` 多回 `play_mode`（等人卡、進行中要知道去計分板還是去牌桌）
> · `_friendly_start`：成桌通知（`friendly_ok`）的文字照打法分，線上打 ⇒「好友練習賽成桌了！打開牌桌開始線上打牌」；payload 多帶 `play_mode`。
>   座位照舊留空：計分板的由四支手機定座位，線上打的由 `online_start_round_tx` 擲骰子排
> · 📌 行為測試的做法值得沿用：在交易裡換 `request.jwt.claims`（`app_metadata.line_user_id`）讓四個測試帳號輪流「登入」，
>   走真的 `current_member_id()` 那條路 —— 開一場 → 邀請連結加入 ×3 → 成桌 → `online_me_tx` → 開第一將，一次驗完

> ### 🆕 2026-11-11 增補 176（歸檔 `2026-11-11_線上好友房_建局與動作.sql`）
> **基準：`sql/applied/` 有 492 個檔案**。驗證 8/8 ＋ 行為 20/20（`sql/checks/2026-11-11_驗線上好友房建局與動作.sql`），提交後查過線上；行為測試回滾後沒有留下任何樣本。
> 線上：表 85 不變、函式 451 → **458**（＋7）、policy 33 不變。牌局規則不在資料庫，在 `supabase/functions/online-game/engine.mjs`。
> · `online_me_tx()`：**唯一開給 authenticated 的一支**。我在哪一場線上牌局、坐幾號、頻道；身分只認 `current_member_id()`，沒有任何會員 id 參數
> · `_online_ctx(session)`：這一場的整包資料 —— **含四家手牌與牌山**（`online_hands.state`）⇒ 🔴 只有 service_role 叫得動，永遠不要開給前端
> · `_online_block(session)`：這一場還能不能繼續寫（回原因或 null）：場次沒開著／不是線上好友房／已結算／有人爆卡還沒決定
> · `online_start_round_tx(...)`：開一將。鎖住場次（四支手機同時叫只開出一將）；座位號 1～4 還沒排才隨機排；
>   定座位那一擲從 1 號數到誰誰是東，定莊家那一擲從東家數到誰誰當莊；`seat_ring` 從莊家排起；同時建第一局（`state.dealer` 必須是 0、骰子必須等於定莊家那一擲）
> · `online_next_hand_tx(...)`：同一將的下一局。局號、莊家、連莊一律以 `_tbl_round_state` 為準，後端送的對不上回 `out_of_sync`
> · `online_commit_tx(...)`：寫回一個動作，**比對版本**（對不上回 `stale`）；記上線時間與代打。這一局打完 ⇒ 往 `hands` **先寫 pending 再改 confirmed**
>   （爆卡夾帳、爆卡偵測、碎片的觸發器才會動），四家增減加起來不是 0 就整筆退回；這一將四圈打完 ⇒ `session_rounds` 標 finished（最後一將由既有觸發器自動結算）
> · `online_bust_decide_tx(session, seat, amount)`：同計分板 `tbl_bust_decide_tx`，差別只在座位由後端認好傳進來
> · 🔴 改「一局打完怎麼入帳」要跟計分板 `tbl_confirm_hand_tx` 一起看 —— 兩條路寫進同一張 `hands`

> ### 🆕 2026-11-11 增補 175（歸檔 `2026-11-11_線上好友房_資料表.sql`）
> **基準：`sql/applied/` 有 491 個檔案**。驗證 9/9 ＋ 行為 11/11（`sql/checks/2026-11-11_驗線上好友房資料表.sql`），提交後查過線上；行為測試回滾後三張表都是 0 列。
> 線上：表 82 → **85**、函式 450 → **451**（多一支觸發器函式）、policy 33 不變。
> · `friendly_games.play_mode text NOT NULL DEFAULT 'scoreboard'`，CHECK ∈ `scoreboard`（實體牌、四支手機記分）／`online`（線上好友房）
> · 🆕 `online_hands`（20 欄）：線上好友房每一局的引擎狀態。`state jsonb` 含**四家手牌與牌山**；`version`（每個動作 +1，寫回時比對）、
>   `deadline_at`（這一步最晚幾點，過了由後端代打）、`dice`／`seat_dice`（三顆、1～6）、`hand_id` → `hands`（打完寫進去的那一筆）。
>   `uq_online_hands_playing (session_id) WHERE status = 'playing'`：同一場同時只能一局在打
> · 🆕 `online_actions`（8 欄）：每一個動作一筆，**只能新增**（觸發器 `trg_online_actions_no_mutate` ＋ service_role 沒有 UPDATE／DELETE）；
>   `uq_online_actions_version (online_hand_id, version)`：兩支手機同時按只有一個算數；`actor` ∈ `player`／`auto`／`system`
> · 🆕 `online_seats`（5 欄，主鍵 session_id ＋ seat）：每個座位的 `last_seen_at`、`auto_since`（逾時被代打）；**誰坐哪裡照舊看 `session_players.seat`**
> · 🔴 三張表都開 RLS、**0 policy**、anon 與 authenticated 一個權限都沒有 ⇒ 只有後端（Edge Function 用 service_role）讀寫，前端一律走函式
> · 🔴 座位一律 1～4（代表人）；引擎內部的 0～3 是這一將的出牌順序（對應 `session_rounds.seat_ring`），換算放後端程式，不進資料庫
> · 這一批只有資料表；建局、每個動作、寫入 `hands` 是下一批

> ### 🆕 2026-11-10 增補 174（歸檔 `2026-11-10_打了幾將算全部打完的將.sql`）
> **基準：`sql/applied/` 有 490 個檔案**。驗證 6/6，提交後查過線上（只剩一個版本、函式裡已經沒有時間過濾）。
> · `_member_round_minutes` **不再用時間長短排除任何一將**（增補 173 的「只算 10～120 分」作廢）：打完的將 ＝ `session_rounds.status = 'finished'`
>   ＝ 正常打完 ＋ 爆卡結束；提前收桌、停在 `playing` 的那一將不算。`rounds` 就是「打了幾將」，`avg_min` 是這些將的平均分鐘
> · 回傳欄位不變 ⇒ 成績頁（`_member_stats_core`）與 POS 會員查詢（`pos_member_detail_tx`）自動跟著改
> · 📌 超過 2 小時的將：真客人 121／127／133 分是真的打得久；981／1159／6796 分是測試01～04 在測試門市留下的

> ### 🆕 2026-11-10 增補 173（歸檔 `2026-11-10_成績頁平均每將時間.sql`）
> **基準：`sql/applied/` 有 489 個檔案**。驗證 6/6，提交後查過線上。
> · 新函式 `_member_round_minutes(org, member, from, to) → (rounds, avg_min)`：**平均每將時間唯一一份算法**（每一將 started_at→finished_at，不含將與將之間的休息；只算 10～120 分的將；不算好友練習賽、作廢、刪除；範圍看 finished_at）。只給 service_role
> · `_member_stats_core` 的 season／all 多回 `round_min`、`rounds`；`pos_member_detail_tx` 的 `pace` 改叫同一支（昨天是內嵌的一份）
> · 🔴 改「一將怎麼算時間」只改 `_member_round_minutes`

> ### 🆕 2026-11-09 增補 172（歸檔 `2026-11-09_門清自摸改名門清一摸三.sql`）
> **基準：`sql/applied/` 有 488 個檔案**。只改資料、結構不變。驗證 5/5，提交後查過線上。
> · `scoring_patterns.menqing_tsumo.label` 與成就 `tile_02.name`：「門清自摸」→「門清一摸三」；代碼、台數（3）、成就事件 `pattern_menqing_tsumo` 都不變

> ### 🆕 2026-11-09 增補 171（歸檔 `2026-11-09_有花的局平胡與門清互斥.sql`）
> **基準：`sql/applied/` 有 487 個檔案**。驗證 7/7，提交後查過線上。
> · `scoring_patterns.flower_conflicts text[] NOT NULL DEFAULT '{}'`：**有花的局才加上的互斥**（雙向）；平胡 ＝ `{menqing}`
> · 有花的局併進互斥的三處：`_tbl_state_for_device`（回給計分板的 conflicts）、`tbl_submit_hand_tx`（送出檢查兩處 unnest）、`_tbl_practice_cfg`（教學模式固定有花 ⇒ 直接併）
> · 🔴 新增「看玩法才互斥」的規則時填這一欄，不要在函式裡寫死；計分板畫面只讀 conflicts，不用改

> ### 🆕 2026-11-09 增補 170（歸檔 `2026-11-09_會員查詢加平均3將時間.sql`）
> **基準：`sql/applied/` 有 486 個檔案**。驗證 5/5，提交後查過線上（1 個版本、有 pace、authenticated 仍可叫）。
> · `pos_member_detail_tx` 多回 `pace`：`{ rounds, per_round_min, three_min }` ＝ 這位會員打完的每一將（`session_rounds.started_at → finished_at`）平均 × 3；一將都沒有是 null
> · **不含將與將之間的休息**（只加每一將自己的時間）；只算 10～120 分的將、不算好友練習賽與作廢場次
> · CREATE OR REPLACE、簽名不變；POS 會員查詢打完 3 將以上才顯示這一格

> ### 🆕 2026-11-09 增補 169（歸檔 `2026-11-09_平胡照店內台數表.sql`）
> **基準：`sql/applied/` 有 485 個檔案**。只改資料、結構不變。驗證 5/5，提交後查過線上。
> · `scoring_patterns.pinghu`：`result_only = 'ron'`（自摸無平胡），`conflicts` 加 `duting／zhenghua／huagang／qiqiangyi／baxian`（中洞單吊無平胡、有花無平胡），共 12 個
> · 依據：店內「詳細台數表」平胡那一行。後端 `tbl_submit_hand_tx` 與計分板畫面都讀主檔，不用改函式；`migi-table/src/preview.jsx` 的副本同批改
> · 舊局不重算

> ### 🆕 2026-11-09 增補 168（歸檔 `2026-11-09_髮飾獨立成一個部位.sql`）
> **基準：`sql/applied/` 有 484 個檔案**。驗證 5/5，提交後查過線上（1 個版本、白名單有 hair、authenticated 仍可叫）。
> · `set_my_outfit_tx` 部位白名單 `head／hair／neck／hand／feet`（新增 hair 髮飾）—— 前端 `closet.jsx` 的 `NO_OUTFIT` 是同一份清單，加部位兩邊一起加
> · 簽名不變（CREATE OR REPLACE），授權沒動；`get_my_closet_tx` 不看部位名，不用改
> · 松果髮夾（pinecone）從前端刪掉：沒有成就送它（`achievements.grants_closet` 只有 onboarding_12 → beanie）、沒有人穿著

> ### 🆕 2026-11-09 增補 167（歸檔 `2026-11-09_只打完1將也算段位分.sql`）
> **基準：`sql/applied/` 有 483 個檔案**。驗證 9/9，提交後查過線上（兩道門檻、8 位段位分）。
> · `apply_session_rounds_tx`：只擋「一將都沒打完」（`v_rounds < 1`）；只打完 1 將的定位賽加倍本來就看 `v_rounds = 1`，所以「約 2、3 將只打完 1 將」自動照約 1 將算
> · `_score_settle_tx`：`v_nfin >= 1` 就叫 apply_session_rounds_tx（原本 `>= 2` 或約 1 將）
> · `_push_settle_fields`：`rating`／`rating_short` 有 score_points 就印，拿掉「未滿 2 將」那句
> · 補算 11-09 A1（aeb6e45d…）、11-06 A1（f9fdbdeb…）：名次清掉後重跑 `_score_settle_tx`；結算通知 on conflict 擋住、LINE 寄送紀錄仍各 4 筆
> · ⚠ 補算的 rating_after 是 11-09 當下的值 ⇒ 11-06 那場在段位走勢圖上的點跟之後的場次順序對不上

> ### 🆕 2026-11-09 增補 166（歸檔 `2026-11-09_小熊穿搭存後端.sql`）
> **基準：`sql/applied/` 有 482 個檔案**。驗證 5/5，提交後查過線上；行為 6/6（`sql/checks/2026-11-09_驗小熊穿搭存後端.sql`，回滾後查過 110 列 outfit 全空）。
> · `member_app_state.outfit jsonb NOT NULL DEFAULT '{}'`：小熊穿搭 `{ head, neck, hand, feet }` → 配件代碼。🔴 **不要併進 `bear`**（`bear` 是前端整包送的，放進去就能自己塞沒拿到的配件）
> · `set_my_outfit_tx(p_outfit jsonb)`：只收那四個部位；每一件都要在 `_member_closet` 裡，否則整筆拒絕（`not_owned`／`bad_slot`）、原本的不動。只給 authenticated
> · `get_my_closet_tx()` 多回 `outfit`：只留目前還擁有的那幾件
> · 部位歸屬（哪件配件屬於哪個部位）在前端 `lib/closet.jsx`，後端只管擁有

> ### 🆕 2026-11-09 增補 165（歸檔 `2026-11-09_成就清單回傳配件獎勵.sql`）
> **基準：`sql/applied/` 有 481 個檔案**。驗證 3/3，提交後查過線上（一個版本、含 grants_closet、授權沒變）。
> · `get_my_achievements_tx()` 每枚成就多回 `grants_closet`（送哪件小熊配件的代碼）；剪影成就還沒解鎖時跟 `grants_title` 一樣遮成 null。簽名不變
> · 會員 App 成就詳情多一行「配件獎勵」，名稱用 `lib/closet.jsx` 的 `CLOSET_ITEMS`

> ### 🆕 2026-11-09 增補 164（歸檔 `2026-11-09_成就送小熊配件_第一次贏得牌局送毛線帽.sql`）
> **基準：`sql/applied/` 有 480 個檔案**。驗證 7/7，提交後查過線上（毛線帽設定、三支函式、觸發器、授權都在）。
> · `achievements.grants_closet text`（CHECK 只管格式 `^[a-z][a-z0-9_]{0,30}$`）：解鎖這枚成就送的小熊配件代碼，對應 `migi-web/src/lib/closet.jsx` 的 `CLOSET_ITEMS.key`。目前只有 `onboarding_12`「第一次贏得牌局」＝ `beanie`
> · `_member_closet(member)`：誰擁有哪幾件**唯一一份定義**，從解鎖紀錄算出、不另存（同 `_member_titles`）；配件永久，刻意不過濾 `deleted_at`／`is_active`。前端叫不到
> · `get_my_closet_tx()`：會員 App 讀這支 → `{ owned:[{item,source,got_at}], how:[{item,achievement,condition}] }`（how 只列看得到的成就）。只給 authenticated
> · 觸發器 `trg_member_achievements_closet`（member_achievements after insert／update of status）：解鎖會送配件的成就時發 `bear_item_granted` ⇒ 成就「第一個配件」（onboarding_15）。在此之前沒有任何東西發這個事件
> · 當天補發：贏過的 96 人都有毛線帽、onboarding_15 解鎖 96 人；連帶 9 人湊滿新手成就解鎖 onboarding_29「新手畢業」（稱號「新手村制霸」）
> · ⏳ 穿了什麼還沒存後端（離開頁面就脫掉）；抽獎、商城等其他來源要用時再加（`_member_closet` 加一段 union）

> ### 🆕 2026-11-07 增補 163（歸檔 `2026-11-07_我的點心回傳已發現.sql`）
> **基準：`sql/applied/` 有 479 個檔案**。驗證 4/4，提交後查過線上（一個版本、含 found）。
> · `get_my_snacks_tx()` 多回傳 `found`：**曾經拿到過**的點心代號陣列（`snack_grants` 有任何一筆 `qty > 0` 的 kind）；原本四個數字的鍵不變
> · 會員 App 點心抽屜「已發現 N / 4」讀它（`lib/snackDrawer.jsx` 的 `foundCount`）。🔴 不要用「現在還有 > 0」算 —— 餅乾餵完就變 0

> ### 🆕 2026-11-06 增補 162（歸檔 `2026-11-06_開打時間改用第一將選莊.sql`）
> **基準：`sql/applied/` 有 478 個檔案**。驗證 6/6，提交後查過線上（五支各一個版本）。
> · 🆕 `_session_played_from(session_id)`：第 1 將那一列的 `started_at`（＝第一將選完莊家）；沒用計分板 ⇒ null。只給內部呼叫
> · 畫面上的「開打時間」一律 `coalesce(_session_played_from, activated_at, …)`：`_game_row`（開打、打了多久）、`_member_stats_core`（麻將足跡）、
>   `pos_list_private_sessions_tx`（只改顯示，排序與日期判斷仍是帶桌時間）、`pos_session_record_tx`
> · 跟增補 160 的 `_session_played_until` 是一對：**畫面上的牌局時間 ＝ 選完莊 → 最後一局打完**；`activated_at`／`ended_at` 仍是帶桌與收桌（狀態判斷、排序、走勢圖用）

> ### 🆕 2026-11-06 增補 161（歸檔 `2026-11-06_POS牌局紀錄回起始積分與追加.sql`）
> **基準：`sql/applied/` 有 477 個檔案**。驗證 3/3，提交後查過線上（第一次跑驗證段漏了欄位名稱整份回滾，修好重跑）。
> · `pos_session_record_tx`：`session.start_points`（級距起始積分）＋ 每位 `extra`（爆卡追加合計，同 `_tbl_state_for_device` 的 extras）——
>   POS 名次表「積分 ＝ 起始 ＋ 追加 ＋ 得失」比照計分板結算卡；簽名不變、授權不變

> ### 🆕 2026-11-06 增補 160（歸檔 `2026-11-06_會員App牌局時間改用最後一局.sql`）
> **基準：`sql/applied/` 有 476 個檔案**。驗證 5/5，提交後查過線上（函式 443 → 444）。
> · 🆕 `_session_played_until(session_id)`：這一場最後一局打完的時間（條件同 `_session_hands`：已確認、沒撤銷；沒記分 ⇒ null）。只給內部呼叫
> · `_game_row` 多回 `played_until`（沒記分退回收桌時間；還在打是 null），`duration_minutes` 改用它算；**`ended_at` 不變**（走勢圖與排序用）
> · `_member_stats_core` 麻將足跡的累積分鐘改用最後一局；「要收了桌才算」不變。營運報表的佔桌時間不改

> ### 🆕 2026-11-06 增補 159（歸檔 `2026-11-06_包桌列表回最後一局時間.sql`）
> **基準：`sql/applied/` 有 475 個檔案**。驗證 2/2，提交後查過線上。
> · `pos_list_private_sessions_tx` 每場多回 `last_hand_at`（最後一局確認的時間）—— POS 顯示打完的時間，不顯示收桌時間（收桌常常晚好幾個小時）

> ### 🆕 2026-11-06 增補 158（歸檔 `2026-11-06_提前結束桌上積分照實算.sql`）
> **基準：`sql/applied/` 有 474 個檔案**。驗證 5/5，提交後查過線上（沒有多發結算通知）。
> · `_score_settle_tx`：整場桌上積分（`final_score`）改成**加總所有已確認的局**（含沒打完那一將），整場名次（`finish_rank`）照它排；
>   段位分仍只用打完的將（`apply_session_rounds_tx` 的 payload 不變）；一將都沒打完仍不寫名次
> · 回填 5 場（11-06 A1、10-31 A2、10-23 A1、10-18 A1、10-16 A1）的桌上積分與名次，段位分不動。
>   有名次、有計分板紀錄的已收桌場次 77 場，桌上積分全部等於所有局的加總

> ### 🆕 2026-11-06 增補 157（歸檔 `2026-11-06_POS包桌場次列表.sql`）
> **基準：`sql/applied/` 有 473 個檔案**。驗證 3/3（11-06 凌晨 A1 那一場在清單裡、4 人 98 局），提交後查過線上。
> · 🆕 函式 `pos_list_private_sessions_tx(p_store_id, p_day)`（authenticated，`_api_staff_only` ＋ `current_org_id()`）：
>   某間店某一天（開打時間的台北日曆日）的包桌場次（`mode = 'private'`、不含取消開桌），每場回桌號、起訖、狀態、計分板局數、四人名次與桌上積分
>   給 POS「包桌預約」頁下面的「這一天的包桌」

> ### 🆕 2026-11-06 增補 156（歸檔 `2026-11-06_POS看牌局紀錄.sql`）
> **基準：`sql/applied/` 有 472 個檔案**。驗證 3/3（試讀 A2 一場 4 人 69 局），提交後查過線上。
> · 🆕 函式 `pos_session_record_tx(p_session_id)`（authenticated，函式裡 `_api_staff_only`，只看 `current_org_id()` 那個機構）：
>   回 `session`（桌、玩法、花、將數、級距、純娛樂、起訖、狀態）、`players`（座位、名字、名次、桌上積分、`rating_delta`＝`score_points` 同平板）、
>   `hands`（沿用 `_session_hands`）、`unfinished_rounds`（沒打完的將，那幾局不算進桌上積分）
> · ⚠ `current_staff()` 沒有 `org_id` 欄位（staff_id／member_id／store_id／role／name），要機構用 `current_org_id()`

> ### 🆕 2026-11-06 增補 155（歸檔 `2026-11-06_餵小熊接帳本.sql`）
> **基準：`sql/applied/` 有 471 個檔案**。驗證 4/4，提交後查過線上。
> · 🆕 函式 `feed_bear_tx(p_kind, p_qty, p_idem_key)`（authenticated）：同一個交易裡扣點心（叫 `consume_snack_tx`，帳本 `snack_grants`）→ 加成長值 → 滿 100 升一級，
>   寫 `member_app_state.bear` 的 `lv`／`grow`。成長值只有這裡一份：cookie 10、milktea 15、pudding 25、tiramisu 50；一次 1～99 個；同一把冪等鍵重送不扣不加
> · `save_app_state_tx` 改成忽略 `lv`、`grow`（同 snacks、titles）——等級只有餵食會改
> · 101 隻小熊的示範初始值「Lv1、60%」改成「Lv1、0%」（帳本餵食 0 筆，沒有真的養出來的）

> ### 🆕 2026-11-06 增補 154（歸檔 `2026-11-06_預設背景改名牌桌上的小宇宙.sql`）
> **基準：`sql/applied/` 有 470 個檔案**。驗證 ✅，提交後查過線上。只改資料，schema 不變。
> · `shop_items` 的 `starry` 改名「牌桌上的小宇宙」（原「大熊星座的啟示」）。
>   上架中：牌桌上的小宇宙（0）、歐拉小鎮的星空（5）、冰川峽灣的極光（20）、燈塔島的暴風雨（5）；熊熊賞櫻仍下架

> ### 🆕 2026-11-06 增補 153（歸檔 `2026-11-06_大熊星座的啟示說明改成宇宙的中心.sql`）
> **基準：`sql/applied/` 有 469 個檔案**。驗證 ✅，提交後查過線上。只改資料，schema 不變。
> · `shop_items` 的 `starry` 說明改成「在咪吉海姆有一個傳說，牌桌就是宇宙的中心。所有的星星都從這裡出發，飛向夜空的盡頭。」（41 字）

> ### 🆕 2026-11-06 增補 152（歸檔 `2026-11-06_燈塔島的暴風雨說明改寫.sql`）
> **基準：`sql/applied/` 有 468 個檔案**。驗證 ✅，提交後查過線上。只改資料，schema 不變。
> · `shop_items` 的 `storm` 說明改成「咪吉海姆的外海有一座燈塔島。暴風雨的晚上，燈塔的光一圈一圈轉著，告訴海上的船：家在這裡。」（44 字）

> ### 🆕 2026-11-06 增補 151（歸檔 `2026-11-06_商城重新上架燈塔島的暴風雨.sql`）
> **基準：`sql/applied/` 有 467 個檔案**。驗證 2/2，提交後查過線上。只改資料，schema 不變。
> · `shop_items` 的 `storm`（燈塔島的暴風雨，入門 5 碎片，排序 40）`is_active` 改回 true —— 前端 11-06 照插畫重做之後重新上架。
>   上架中：大熊星座的啟示（0）、歐拉小鎮的星空（5）、冰川峽灣的極光（20）、燈塔島的暴風雨（5）

> ### 🆕 2026-11-05 增補 150（歸檔 `2026-11-05_大熊星座的啟示說明加長.sql`）
> **基準：`sql/applied/` 有 466 個檔案**。驗證 ✅，提交後查過線上。只改資料，schema 不變。
> · `shop_items` 的 `starry` 說明改成「霧再大、夜再長，抬頭總找得到那七顆星。迷路的船看見它，就知道家在哪個方向。」（37 字，使用者從六種寫法選 A；不寫「勺口兩顆指北」那一類）

> ### 🆕 2026-11-05 增補 149（歸檔 `2026-11-05_刪除A3誤按提早結算那一場.sql`）
> **基準：`sql/applied/` 有 465 個檔案**。驗證 ✅，提交後查過線上。資料修正，schema 不變。
> · 刪除 A3 誤按提早結算的那一場（場次 `1c3540be…`、配桌房 `c3c8cf83…`，一局都沒打）：入座、配桌名單、成桌與結算通知、2 個讚與 2 個餅乾整筆刪
> · 4 張檯費單（MG-S01-261105-0007～0010）收款紀錄不能刪 ⇒ 改作廢、`session_id` 清空，`void_source = system`；Y、yuhsin 讚數各扣 1

> ### 🆕 2026-11-05 增補 148（歸檔 `2026-11-05_報表檢視表補會員來源與作廢欄位.sql`）
> **基準：`sql/applied/` 有 464 個檔案**。驗證 4/4，提交後查過線上（錯誤儀表 ⑫ 那四支歸零）。
> · `v_real_members` 補會員來源 6 欄；`v_real_orders`／`v_real_table_sessions`／`v_real_topup_orders` 補作廢稽核 3 欄（`voided_at`／`voided_by_staff_id`／`void_source`）
> · 篩選條件不變；anon／authenticated 仍然讀不到（⑯）

> ### 🆕 2026-11-05 增補 147（歸檔 `2026-11-05_商城上架冰川峽灣的極光.sql`）
> **基準：`sql/applied/` 有 463 個檔案**。驗證 2/2，提交後查過線上。
> · `shop_items` 新增 `aurora` 冰川峽灣的極光（normal、20 碎片、sort 25、有說明）。上架中：`starry` 0、`town` 5、`aurora` 20

> ### 🆕 2026-11-05 增補 146（歸檔 `2026-11-05_商城背景加說明文字.sql`）
> **基準：`sql/applied/` 有 462 個檔案**。驗證 4/4，提交後查過線上。
> · `shop_items.description`（新欄，text）：牌桌商城抽屜標題下面那段說明，四款都填了（照《小熊宇宙》設定集）
> · `get_my_shop_tx` 每一款多回 `description`（CREATE OR REPLACE，授權不變：authenticated 可叫、anon 不行）

> ### 🆕 2026-11-05 增補 145（歸檔 `2026-11-05_預設背景改名大熊星座的啟示.sql`）
> **基準：`sql/applied/` 有 461 個檔案**。驗證 2/2，提交後查過線上。
> · `shop_items` 的 `starry` 改名「大熊星座的啟示」（只改 name，代碼與動畫不變）。上架中：`starry` 大熊星座的啟示（0）、`town` 歐拉小鎮的星空（5）

> ### 🆕 2026-11-05 增補 144（歸檔 `2026-11-05_美麻牌局不發碎片.sql`）
> **基準：`sql/applied/` 有 460 個檔案**。驗證 7/7，提交後查過線上（兩支都有美麻條件、收回 4 筆共 70）。
> · `trg_hands_shards`：`game_type = '美麻'` 整場不發碎片（null 算台麻）；`_tbl_state_for_device` 的 `pending.shards` 美麻回 0
> · `shard_grants` 補 4 筆 `reason = 'admin'` 負數（`idem_key` 開頭 `mahjong_us_revoke:`、`ref_id` ＝ 場次 id），收回 10-09 美麻那一場的 70 個：
>   收回後 Jun 0、Y 28、yuhsin 9、澤 1

> ### 🆕 2026-11-05 增補 143（歸檔 `2026-11-05_計分板回傳碎片數.sql`）
> **基準：`sql/applied/` 有 459 個檔案**。驗證 6/6，提交後查過線上（版本 1、兩個鍵都在）；正在打的 A1 用同一段加總對過帳本，數字一致。
> · `_tbl_state_for_device`（計分板讀狀態）多回兩個數字，平板只畫不算：
>   `pending.shards` ＝ 這一局入帳後胡的人拿幾個（叫 `_hand_shards`；不是胡牌／自摸、好友練習賽 ⇒ 0）；
>   `my_shards` ＝ `{將號: 個數}`，這一台的人這一場每一將實際拿到幾個（加總 `shard_grants`，撤銷的局已扣回；0 個的將不列）
> · 同日美麻排除見增補 144

> ### 🆕 2026-11-04 增補 142（歸檔 `2026-11-04_預設背景改名大熊星的指引.sql`）
> **基準：`sql/applied/` 有 458 個檔案**。驗證 2/2，提交後查過線上。
> · `shop_items` 的 `starry` 改名「大熊星的指引」（只改 name，代碼不變）。上架中：`starry` 大熊星的指引（0）、`town` 歐拉小鎮的星空（5）

> ### 🆕 2026-11-04 增補 141（歸檔 `2026-11-04_歐拉小鎮的星空上架_預設改名宇宙.sql`）
> **基準：`sql/applied/` 有 457 個檔案**。驗證 4/4，提交後查過線上。
> · `shop_items`：`starry` 改名「宇宙」；🆕 `town`「歐拉小鎮的星空」（table_bg、basic、5、sort 20）；`storm` 下架（is_active = false、sort 40，資料保留）
> · 上架中只剩兩列：`starry` 宇宙（0）、`town` 歐拉小鎮的星空（5）

> ### 🆕 2026-11-03 增補 140（歸檔 `2026-11-03_暴風雨上架與改名.sql`）
> **基準：`sql/applied/` 有 456 個檔案**。驗證 4/4，提交後查過線上。
> · `shop_items`：`starry` 改名「歐拉小鎮的星空」；🆕 `storm`「燈塔島的暴風雨」（basic、5、sort 20）；`sakura` 下架（is_active = false、sort 30，資料保留）

> ### 🆕 2026-11-03 增補 139（歸檔 `2026-11-03_櫻花改名熊熊賞櫻.sql`）
> **基準：`sql/applied/` 有 455 個檔案**。驗證 1/1，提交後查過線上。
> · `shop_items` 的 `sakura` 改名「熊熊賞櫻」（只改 name，代碼沒變）

> ### 🆕 2026-11-03 增補 138（歸檔 `2026-11-03_牌桌商城.sql`）
> **基準：`sql/applied/` 有 454 個檔案**。驗證 6/6，提交後查過線上。
> · 🆕 表 `shop_items`（code PK、kind ∈ table_bg、name、tier ∈ default／basic／normal／rare、price、sort、is_active；預設款 ⇔ 價格 0）
>   目前兩列：`starry` 熊熊星空（預設、0）、`sakura` 櫻花（稀有、40）。**code 也是計分板認背景的代碼，不要改**
> · 🆕 表 `member_items`（member_id ＋ item_code PK、source ∈ shop／grant）；🆕 表 `member_equips`（member_id ＋ slot PK、slot ∈ table_bg）
>   三張都 RLS 開、0 policy
> · `shard_grants.reason` 多 `shop`（兌換記負的，冪等鍵 `shop:<會員>:<款式>`）
> · 🆕 `get_my_shop_tx()`／`buy_shop_item_tx(code)`／`equip_shop_item_tx(code)` 給 authenticated，身分 `current_member_id()`；兌換用 advisory lock 鎖這個人的碎片帳
> · 🆕 `_member_table_bg(member)` 某人計分板該畫哪款（選了、還擁有、還上架 ⇒ 那一款；否則預設）—— 前端叫不到
> · `_tbl_state_for_device`：players[] 多 `table_bg`、device 多 `owner_bg`

> ### 🆕 2026-11-03 增補 137（歸檔 `2026-11-03_碎片改成帳本.sql`）
> **基準：`sql/applied/` 有 453 個檔案**。驗證 5/5，提交後查過線上（559 筆、總數 590）。
> · 🆕 表 `shard_grants`（碎片帳本，比照 `snack_grants`）：`member_id`／`qty`（≠ 0）／`reason ∈ hand, hand_undo, admin`／`ref_id`（hands.id）／`idem_key` 唯一。
>   RLS 開、0 policy；觸發器 `trg_shard_grants_no_mutate` 擋 UPDATE 與 DELETE（只加不改）
> · 🆕 `hands` 觸發器 `trg_hands_shards`（AFTER INSERT OR UPDATE OF status）：變成 confirmed 時發給**當下**坐胡牌位置的人；從 confirmed 變走時補一筆負的收回
> · 🆕 `_hand_shards(patterns)` —— 一局給幾個碎片的唯一一份算法（主檔台數 ≥ 2 的牌型，按幾次算幾個）
> · `get_my_shards_tx()` 改讀帳本加總；🗑 `_member_shards_earned` 已刪（增補 136 那一支）
> · ⚠ 換人上桌：碎片留給當時胡牌的人，不跟著位置走（分數照舊跟著位置）

> ### 🆕 2026-11-03 增補 136（歸檔 `2026-11-03_頂條碎片數.sql`）
> **基準：`sql/applied/` 有 452 個檔案**。驗證 4/4（會員加總 590 ＝ 每一局直接算 590，134 人有碎片），提交後查過線上。
> · `_member_shards_earned(member)` —— 碎片「拿到幾個」唯一一份算法（每胡一個主檔台數 ≥ 2 的牌型 1 個、按幾次算幾個；只算已入帳的局；好友練習賽不算）。從 `hands` 即時算，不存帳本；**前端叫不到**
> · `get_my_shards_tx()` → `{ shard }`，身分 `current_member_id()`，只給 authenticated —— 會員 App 頂條讀這支
> · 規則與價格：`docs/03-會員App與社交/桌邊背景皮膚.md`「牌桌商城的貨幣：碎片」

> ### 🆕 2026-11-03 增補 135（歸檔 `2026-11-03_報表每天走勢補上座率與來客.sql`）
> **基準：`sql/applied/` 有 451 個檔案**。驗證 4/4，提交後查過線上。
> · `_ops_report_core` 多回 `heat.by_day[].minutes`、`heat.by_day[].visits`、`table.cap_day`（一天的可用桌分鐘）——報表庫每一份的趨勢圖用

> ### 🆕 2026-11-03 增補 134（歸檔 `2026-11-03_通知種類加日報.sql`）
> **基準：`sql/applied/` 有 450 個檔案**。驗證 3/3（真的寫一筆再回滾），提交後查過線上。
> · `app_notifications_type_check` 加 `daily_report`（共 14 種）。
>   🔴 第二批漏了這一條 ⇒ 日報的測試按鈕回「資料有誤」，06:30 的排程也會失敗；那份驗證段只組了內容、沒有真的寫入

> ### 🆕 2026-11-03 增補 133（歸檔 `2026-11-03_上線日起才累積消費與報表.sql`）
> **基準：`sql/applied/` 有 449 個檔案**。驗證 7/7（含子交易正對照，已回滾），提交後查過線上。
> · 新函式 `_tier_spend(member, org default null)`：會員等級累積消費的唯一一份算法，只算 `paid_at ≥ orgs.live_from`，沒設 ⇒ 0（前端叫不到）
> · `recalc_member_tier_tx`、`member_tier_progress_tx` 改叫它；後者多回 `counting_from`（上線日，`get_wallet_tx`／`pos_member_detail_tx` 還沒往外傳）
> · `_ops_report_core`：新客分群與客人終身價值加上線日條件（`v_live`／`v_live_d`，沒設看全部）

> ### 🆕 2026-11-03 增補 132（歸檔 `2026-11-03_營運報表第二批.sql`）
> **基準：`sql/applied/` 有 448 個檔案**。驗證 11/11，提交後查過線上。
> · `table_sessions`／`orders`／`topup_orders` 各加 `voided_at`、`voided_by_staff_id`（→ staff）、`void_source`（staff／system）；
>   觸發器 `trg_*_audit_void` → `_audit_void()`，狀態變成作廢那一刻蓋章（身分取 `current_staff()`，沒有就是 system）
> · 新表 `report_targets`（PK store_id ＋ month；revenue_target、breakeven_occupancy 0～1；RLS 開、0 policy）
>   ＋ `admin_set_report_target_tx(store, month, revenue, breakeven)`（`can('target.write')`）
> · 報表拆兩層：`_ops_report_core(org, from, to, store)`（唯一一份算法，誰都叫不到）＋ `admin_ops_report_tx`（權限檢查後叫它）；
>   新回 `targets`／`segments`（by_tier、by_rank）／`lifetime`／`exceptions.void_by`
> · `admin_ops_detail_tx(from, to, store, kind)`：sessions／orders／new_customers／rooms／voids，最多 500 筆
> · LINE 日報：通知種類 `daily_report`；`_push_daily_flex`、`_daily_report_payload`、`_daily_report_send`、
>   `admin_send_daily_report_tx`（傳到自己的 LINE）；`_push_messages`、`_push_enqueue`（白名單加 daily_report）、
>   `list_notifications_tx`（排除 daily_report）改過；pg_cron `daily-report` `30 22 * * *`（台北 06:30）

> ### 🆕 2026-11-03 增補 131（歸檔 `2026-11-03_開始記錄之前的會員算老闆帶來.sql`）
> **基準：`sql/applied/` 有 447 個檔案**。驗證 5/5，提交後查過線上。
> · 只動資料：11-02 開始記錄之前註冊、來源是空的非測試會員 145 位 → `acquisition_source = 'staff'`、
>   `referred_by_staff_id` ＝ 老闆那一列 staff、`acquisition_at` ＝ 註冊時間、`acquisition_backfilled = true`（使用者：開始記錄之前全算老闆的）
> · 老闆自己維持 null；邀請連結補記的 12 位不動；`acquisition_backfilled` 的欄位說明改成兩種補記都寫
> · 現況：staff 145（補記）／member 12（補記）／null 1（老闆）

> ### 🆕 2026-11-03 增補 130（歸檔 `2026-11-03_營運報表第一批優化.sql`）
> **基準：`sql/applied/` 有 446 個檔案**。驗證 11/11，提交後查過線上（一個版本、DEFINER）。
> · `admin_ops_report_tx` 簽名不變，原有的鍵都在，新增：`table` 的產能欄位（active_tables／avg_session_minutes／play_minutes／
>   scoreboard_sessions／close_gap／by_mode／by_stake／by_table）、`sales`、`liability`、`customers`、`fnb`、`funnel`、`exceptions`、
>   `heat.grid`（星期 × 小時 佔桌分鐘）、`generated_at`
> · 🔴 **來店改成「入座過 ＋ 有付款訂單」**（暫存表 `_va`）：近 30 天 260 人次，舊算法只算付款人 79；
>   新客、7 日回流、30 日活躍、客單價、綁定客人來店都改用它
> · 錢包負債看全機構（`wallet_txns` 加總，本金／贈點分開），不受日期與門市篩選

> ### 🆕 2026-11-03 增補 129（歸檔 `2026-11-02_營運報表.sql`）
> **基準：`sql/applied/` 有 445 個檔案**。驗證 7/7，提交後查過線上（兩支各一個版本）。
> · 新函式 `_biz_date(timestamptz)`：營業日，台北時間凌晨 6 點換日（只有 postgres／service_role）
> · 新 RPC `admin_ops_report_tx(p_from date, p_to date, p_store uuid)`（DEFINER、authenticated，`can('ops.read')`；**不宣告 stable**，裡面建暫存表）
>   回 `table`（場數、營收、上座率、客單價、檯費／餐飲／周邊）、`profit`、`retention`、`acquisition`（各來源註冊 → 打 1 場 → 打 2 場）、`ops`（白跑率、店員）、`heat`（24 小時／7 天／每天）
> · 資料讀原始表、只排除 `members.is_test`（不讀 `v_real_*`：上線日沒設、門市還標測試，那些檢視表全是 0）；會員來源那一區不受門市篩選影響
> · 三個指標回 null ＋ 原因：餐飲毛利率（成本全 0）、庫存警示（沒有進銷存）、流失預警（生命週期沒人更新）

> ### 🆕 2026-11-03 增補 128（歸檔 `2026-11-03_創辦人測試按讚的餅乾扣回.sql`）
> **基準：`sql/applied/` 有 444 個檔案**。驗證 5/5，提交後查過線上。
> · `trg_snack_achievements()`：扣除只有 `reason = 'feed'` 才發 `snack_consumed`（成就「餵一次小熊」）；總部調整（admin）等其他扣除不發
> · 資料：創辦人 snack_grants 補一筆 admin −8（冪等鍵 `admin:2026-11-03:founder-test-likes`），10-07 測試按讚的 8 個扣回，剩 6 個

> ### 🆕 2026-11-03 增補 127（歸檔 `2026-11-03_我的小熊餅乾數.sql`）
> **基準：`sql/applied/` 有 443 個檔案**。驗證 4/4，提交後查過線上。
> · 新 RPC `get_my_snacks_tx()`（DEFINER、authenticated；身分 current_member_id）：回 cookie／milktea／pudding／tiramisu 各幾個，**從帳本 snack_grants 加總**
> · ⚠ `member_app_state.bear.snacks` 是顯示用副本、不可靠：grant／consume 用 `jsonb_set` 寫 `{snacks,<kind>}`，bear 裡沒有 snacks 這一層時寫不進去（11-03 查 22 位有 4 位是空的）——要數字一律讀帳本

> ### 🆕 2026-11-02 增補 126（歸檔 `2026-11-02_牌咖團顧問_廚師熊多發小熊餅乾.sql`）
> **基準：`sql/applied/` 有 442 個檔案**。驗證 6/6，提交後查過線上；行為測試 `sql/checks/2026-11-02_驗廚師熊多發小熊餅乾.sql` 5/5（回滾後查過沒留樣本）。
> · `snack_grants_reason_check` 多一個值 `chef`（like／daily／task／draw／admin／feed／chef）
> · 新函式 `_chef_perk_on_rank()`（觸發器函式，只有 postgres／service_role）＋ 觸發器 `trg_session_players_chef_perk`
>   （session_players AFTER UPDATE，statement 級、transition tables，同 `trg_session_players_settle_notify` 的寫法）
> · 規則：名次從空變成有值那一刻、不是好友練習賽、`_advisor_table_team` 挑到的團顧問是 chef ⇒ 四人各 `grant_snack_tx` 1 個 cookie，
>   冪等鍵 `chef:<場次>:<會員>`；發放失敗不擋成績，記 `app_events` 的 `advisor_error`

> ### 🆕 2026-11-02 增補 125（歸檔 `2026-11-02_會員來源記錄.sql`）
> **基準：`sql/applied/` 有 441 個檔案**。驗證 8/8，提交後查過線上。只記錄、不發獎勵。
> · `members.acquisition_source`（原本就有、全空）加 CHECK `members_acquisition_source_chk`：
>   `staff` 店員 QR／`member` 會員邀請連結／`ad` 廣告／`other` 官網等自有管道／`none` 沒標記／**null ＝ 2026-11-02 開始記錄之前**
> · `members` 加 `acquisition_channel`、`acquisition_campaign`、`referred_by_staff_id`（→ staff）、`referred_by_member_id`（→ members）、
>   `acquisition_at`、`acquisition_backfilled`（not null default false）；指向 members 的外鍵 54 → 55
> · `staff` 加 `referral_code`（唯一索引 `uq_staff_referral_code`）
> · 新表 `acquisition_channels`（code、kind ∈ ad/other、label、sort；RLS 開、0 policy）：google、meta（ad）、site、line_oa（other）
> · 觸發器：`trg_members_acquisition_init`（新會員一律從 none 開始，前端指定不了）；
>   `trg_acq_buddy_link`／`trg_acq_team_link`（used_by 寫入）、`trg_acq_queue_link`（invited_by）、`trg_acq_friendly_link`（join_source = link，推薦人＝開局的人）
> · 唯一寫入點 `_set_acquisition`（只寫還是 none、註冊不到 1 小時、不是自己帶自己）；前端叫不動
> · 新 RPC（authenticated）：`pos_my_referral_code_tx()`（店員拿自己的推薦碼，沒有就建）、
>   `redeem_staff_referral_tx(p_code)`、`set_my_acquisition_channel_tx(p_channel, p_campaign)`
> · 舊會員補記 12 位（牌咖團連結 10、牌咖連結 2，`acquisition_backfilled = true`）；其餘 146 位維持 null

> ### 🆕 2026-11-01 增補 124（歸檔 `2026-11-01_牌咖團顧問_商人熊檯費折50.sql` ＋ `2026-11-01_商人熊改成全有或全無_用券就不折.sql`）
> **基準：`sql/applied/` 有 440 個檔案**。驗證 9/9 ＋ 4/4，兩份都提交後查過線上；行為測試 `sql/checks/2026-11-01_驗商人熊檯費折50.sql`。
> · 新表 `advisor_perk_uses`（誰、哪天、哪一團、哪四位、哪一筆訂單；唯一索引 `uq_advisor_perk_once_a_day (member_id, kind, use_date)`；RLS 開、0 policy）
> · `orders` 加 `advisor_discount`（not null default 0）、`advisor_team_id`；約束 `orders_amount_balance` 改成 payable = subtotal − coupon − tier − advisor
> · `v_real_orders` 最後補那兩欄
> · 新函式 `_advisor_table_team(p_org, p_members uuid[])`：四人的共同團（只看有顧問的；多個時挑最早湊齊四人的）
> · 改簽名（DROP 重建、補回原授權）：`_join_plan`／`_cart_pricing`／`checkout_tx`（內部，只有 postgres／service_role）、
>   `join_session_tx`／`pos_checkout_with_topup_tx`／`pos_quote_tx`（多 `p_table_members uuid[]`，authenticated）
> · 規則：以「這一桌」為單位 —— 四位同一個商人熊團、直營、四位今天都沒在別桌用過 ⇒ 這次付檯費的每一位折 50；少一位全部沒有；
>   有選券就不算（`_cart_pricing`）；有折就沒有等級折扣（等級折扣率也記 0）
> · `_member_orders_core`／`get_session_member_orders_tx`／`get_order_tx` 多回 `advisor_discount`

> ### 🆕 2026-11-01 增補 123（歸檔 `2026-11-01_牌咖團顧問.sql`）
> **基準：`sql/applied/` 有 438 個檔案**。驗證 8/8，提交後查過線上。
> · `teams` 加三欄：`advisor`（`chef`／`merchant`／null，CHECK `teams_advisor_check`）、`advisor_set_at`、`advisor_set_by`（→ members）
> · `create_team_tx` 改簽名，最後多 `p_advisor text default null`（DROP 重建，授權 authenticated，anon 收掉）
> · 新函式 `set_team_advisor_tx(p_team_id uuid, p_advisor text)`：只有團長、只能在 advisor 是 null 時選一次（`where advisor is null` 擋）
> · `_team_card` 多回 `advisor` ⇒ `get_team_tx`／`list_my_teams_tx`／`list_hot_teams_tx`／`search_teams_tx` 都帶得出來
> · ⚠ 加成還沒接：商人熊（檯費每人少 50 元）要改 `_cart_pricing`；廚師熊（每人 +1 小熊餅乾）要先把餅乾從 `member_app_state.bear.snacks`（前端整包覆寫）改成後端記帳

> ### 🆕 2026-10-31 增補 122（歸檔 `2026-10-31_創辦人帳號改成非測試.sql`）
> **基準：`sql/applied/` 有 437 個檔案**。只改資料、不動結構（表、函式、索引數不變）。驗證 2/2，提交後查過線上。
> · 創辦人的會員帳號（本狩 岡五郎，`69016205-…`）`is_test` 改成 false；測試帳號剩測試01～04 四個
> · 連動：名人堂不再排除他、賽季結算照常重置段位分、`placeholder_ranks_tx` 不再塞隨機名次、
>   `dev_reset_test_data_tx`／`dev_set_test_balance_tx` 碰不到他、之後的埋點不標測試
> · 段位分不歸零（算段位的只有 10-14～10-16 三場封測牌局，每場同桌 3 位真客人）

> ### 🆕 2026-10-31 增補 121（歸檔 `2026-10-28_好友練習賽_結算與排除.sql`）
> **基準：`sql/applied/` 有 436 個檔案**。驗證 10/10，提交後查過線上（改過的 20 支各一個版本）。沒有新表。
> · 結算：`_score_settle_tx` 遇到 `mode = 'friendly'` 不算段位分、不發成就，`friendly_games` 標成打完；結算通知與 LINE 結算卡片
>   （`_settle_notify_on_rank` 與推播三支）有好友練習賽的版本（不寫段位分）
> · 排除好友練習賽：`_member_stats_core`、`get_my_games_tx`、`get_member_card_tx`、`_pair_history`、`_member_home_store`、
>   `_team_session_ids`、`list_recent_players_tx`；`like_player_tx`／`dislike_player_tx` 對好友練習賽回擋
> · `_game_row` 的 kind 多 `friendly`；`_tbl_state_for_device` 的 session 回 `mode`，好友練習賽不標全國第一（no1）
> · 後台：`admin_list_stores_tx` 不列虛擬門市（`stores.is_virtual`）、`admin_pair_table_device_tx` 不准把平板配到練習賽房間
> · 新的五支（整支建立）：`_friendly_close`、`sweep_friendly_tx`、`_friendly_sync_member`（觸發器 `trg_session_players_friendly_sync`：
>   換人上桌時 `friendly_game_players` 跟著換）、`_friendly_stats`、`get_my_friendly_tx`（多回 stats／trend／records）；內部四支前端叫不到
> · 行為測試 11/11：`sql/checks/2026-10-28_驗好友練習賽結算與排除.sql`（結算不碰段位分、通知與 LINE 卡片、成績頁不多一場、
>   常去門市不變、不能按讚、打完 15 分鐘收掉並重用練習賽房間、換人上桌、開打 6 小時沒記分作廢；全部退回，事後查過沒留資料）

> ### 🆕 2026-10-31 增補 120（歸檔 `2026-10-31_排行榜第一名回傳勝率.sql`）
> **基準：`sql/applied/` 有 435 個檔案**。驗證 5/5，提交後查過線上（1 個版本、anon 與 authenticated 授權照舊）。函式數、表數不變。
> · `get_season_leaderboard_tx`（簽名不變）：`rows[0]`（第一名）多 `scored`／`wins`／`min_games`，問的是 `_member_stats_core` 的本季那一份
>   （跟他成績頁的平均勝率同一個算法）；第一名 `see_score = '只有自己'` 且看的人不是他自己 ⇒ 改回 `stats_private: true`、不給數字。
>   其他列不變。前端第一名卡片「打了幾場」換成「勝率」（migi-web stats.jsx）

> ### 🆕 2026-10-31 增補 119（歸檔 `2026-10-31_牌咖與牌咖團邀請卡片資料.sql`）
> **基準：`sql/applied/` 有 434 個檔案**。驗證 4/4，提交後查過線上（兩支各一個版本、新欄位在、authenticated 叫得動）。
> 簽名都沒變（CREATE OR REPLACE），只是回傳多了欄位，給 LINE 邀請卡片用：
> · `create_buddy_invite_link_tx()` 多回 `rank`（members.rank）、`season_rank`（`season_rank_rows_display_tx` 本季名次）、
>   `win_pct`（`_member_stats_core` 本季 wins ÷ scored，scored 滿 min_games 才給）；邀請人 `see_score = '只有自己'` 時 `win_pct` 一律 null
> · `create_team_invite_link_tx(p_team_id)` 多回 `leader_name`（團長暱稱）、`member_count`（沒離團的人數）、`my_name`（發邀請的人）
> · 行為測試 3/3：`sql/checks/2026-10-31_驗牌咖與牌咖團邀請卡片資料.sql`（勝率跟成績頁一致、「只有自己」不給勝率有正對照 63%、團長與人數對得上；全部退回）

> ### 🆕 2026-10-30 增補 118（歸檔 `2026-10-30_配桌揪桌與邀請連結.sql`）
> **基準：`sql/applied/` 有 433 個檔案**。驗證 9/9 ＋ 行為 14/14（`sql/checks/2026-10-30_驗配桌揪桌與邀請連結.sql`，回滾後查過沒有留下連結、房、invited_by），
> 提交後另查線上。public 函式 406 → **408**、表 74 → **75**、policy 不變 33。
> · `match_queue_players.invited_by`（fk members，可空）：誰把這個人帶進這一房 —— 揪桌（`join_source = 'invite'`）是發邀請的人、連結（`'link'`）是連結的主人
> · 🆕 表 `queue_invite_links`（org、queue、token 唯一、created_by、created_at；唯一 `uq_queue_invite_links_owner (queue_id, created_by)`）：RLS 開、0 policy。
>   一房一個邀請人一條、可以重複用，房還在等人就有效（沒有自己的到期欄位）
> · `send_table_invite_tx`（簽名不變）：補擋 房不在等人／發的人不在房裡／不是牌咖（兩個方向都算）／對方隱藏／對方已在房裡；
>   同一個人同一房只發一則（不管誰邀、回覆過沒）；互黑仍然靜默不發
> · `respond_table_invite_tx`（簽名不變）：要有那一房的 table_req 才行（「找不到這則邀請」）；回覆就寫 `done_at`；接受 ⇒ `join_match_queue_tx(…, 'invite')` ＋ 記 invited_by
> · `list_notifications_tx`：table_req 回 `invite_status`（這則之後進過那一房 ⇒ accepted、done_at ⇒ rejected、房不在等人 ⇒ expired、其餘 pending）
> · 🆕 `create_queue_invite_link_tx(p_queue)` → `{ok, token, my_name, store_name, stake_label, play_at, game_type, flower, rounds}`（同一人同一房回同一條）
> · 🆕 `redeem_queue_invite_tx(p_token)` → `{ok, joined, already, status, queue_id, message}`；報名擋牆的 raise 接住回 `reason = 'cannot_join'` ＋ 原話；房不在等人回 `closed`
> · 授權：上面四支只有 authenticated（anon、PUBLIC 都收回；send／respond 原本 anon ＋ PUBLIC 都有）

> ### 🆕 2026-10-30 增補 117（歸檔 `2026-10-30_換機代碼平板接手與本人換裝置.sql`）
> **基準：`sql/applied/` 有 432 個檔案**。驗證 3/3，提交後另查線上（兩支各 1 個版本）。函式數、表數、授權都不變。
> · `_tbl_device`：平板的 `bound_session_id` 有值、那一場還開著、而且它還坐在那個位置上 ⇒ 回傳的 `table_id` 換成那一場的桌（只改回傳值）；
>   否則清掉綁定、回到它原本那一桌。`table_devices.table_id` 永遠是平板原本那一桌
> · `tbl_swap_redeem_tx`：平板、或本人自己的手機輸入換機代碼 ＝ 同一個人換裝置（回 `move`，紀錄 to_member ＝ from_member）；
>   平板接手時寫 `bound_session_id`。擋：位置已在這台（self）、別間店的平板（other_store）、好友練習賽（phone_only）、
>   平板正坐在別的牌局（tablet_busy）。換人上桌那條照舊，預覽多回 `from_avatar`

> ### 🆕 2026-10-30 增補 116（歸檔 `2026-10-30_練習賽房間與記住送出方式.sql`）
> **基準：`sql/applied/` 有 431 個檔案**（同日另有 `2026-10-30_A1第15局拿掉MIGI.sql`，只改一局的資料、不動結構）。
> 驗證 3/3，提交後另查線上。public 函式 405 → **406**（＋`tbl_my_send_mode_tx`），表與 policy 不變；明確授權 anon 100 → **101**。
> · `_friendly_start`：新建的練習賽房間桌名改成「練習賽房間 N」（原本 `F0001`；同一列 stores 底下不能重名所以帶編號）
> · `tbl_my_send_mode_tx(p_token)` → `{ ok, mode: 'pat' | 'num' }`：這台裝置的人**在這一場**最後一次送出胡牌／自摸是不是數字鍵（`hands.manual_tai`），
>   沒場次、沒座位、這一場還沒送過一律 `pat`。不另存設定。
> · `v_real_stores` 補上 `is_virtual`（權限不變，前端讀不到）

> ### 🆕 2026-10-29 增補 115（歸檔 `2026-10-29_手機計分板回傳本人頭像.sql`）
> **基準：`sql/applied/` 有 429 個檔案**。驗證 2/2，提交後另查線上（兩處都在、1 個版本）。函式數、表數不變。
> · `_tbl_state_for_device` 的 `device` 兩處（有場次、沒場次）都多 `owner_avatar`：`{avatar_source, avatar_url, avatar_bear, avatar_photo_path}`，
>   跟 players[] 的頭像欄位同名；平板沒有 member ⇒ null。前端手機「目前沒有牌局」名字上面畫本人頭像（migi-table）。

> ### 🆕 2026-10-28 增補 114（歸檔 `2026-10-28_好友練習賽_地基.sql`）
> **基準：`sql/applied/` 有 428 個檔案**。驗證 10/10，提交後另查線上。public 函式 393 → **405**（＋12）、表 72 → **74**（＋2）、policy 不變 33。
> 📄 規格 `docs/03-會員App與社交/好友練習賽.md`
> · `stores.is_virtual`（預設 false）＋ 每個機構一間虛擬門市「好友練習賽」（代碼 `FRIENDLY`、不營業）。底下的虛擬桌由 `_friendly_start` 自己建（`F0001`…），打完重用
> · `table_sessions.mode` 收 `matched`／`private`／**`friendly`**（約束改名 `table_sessions_mode_check`）
> · `app_notifications.type` 多 `friendly_ok`／`friendly_invite`／`friendly_out`（約束改名 `app_notifications_type_check`）；三種都**不在** `_push_enqueue` 的推播白名單
> · 🆕 表 `friendly_games`（waiting → playing → finished／cancelled，`invite_token` 唯一、`session_id` 指 `table_sessions`）、
>   `friendly_game_players`（`uq_friendly_player_active (game_id, member_id) where left_at is null`）。兩張 RLS 開、0 policy
> · 🆕 前端（authenticated）：`create_friendly_game_tx`、`join_friendly_game_tx`（加入不了回 reason，不 raise）、`leave_friendly_game_tx`、
>   `cancel_friendly_game_tx`、`send_friendly_invite_tx`、`get_my_friendly_tx`
> · 🆕 內部（前端叫不到）：`_friendly_active_game`、`_friendly_in_match`、`_friendly_view`、`_friendly_invite`、`_friendly_start`、`sweep_friendly_tx`（pg_cron `friendly-sweep` 每 5 分鐘）
> · `_check_join_conflict` 開頭多一道「在好友練習賽裡就擋」（簽名不變）
> · ⚠ 結算還沒分開（第 ② 批）：在那之前打完會照正式段位賽結算 ⇒ 前端入口不要先開

> ### 🆕 2026-10-28 增補 113（歸檔 `2026-10-28_成績頁比率改看規定局數.sql`）
> **基準：`sql/applied/` 有 427 個檔案**。驗證 5/5，提交後另查線上（四支各 1 個版本、授權不變）。public 函式 392 → **393**、表不變。
> · 🆕 `_hand_min_count()`：規定局數**唯一一份**（30），前端叫不到。排行榜「數據排行」上榜與成績頁三個比率都看它。
> · `get_season_leaderboard_tx`：原本函式裡的常數 30 改叫 `_hand_min_count()`（數字不變）。
> · `_member_stats_core` 多回 `'min_hands'`；`get_my_stats_range_tx` 一起帶出去。成績頁胡牌率／放槍率／自摸率改看局數（`migi-web` bf8107e），
>   平均勝率、名次分布仍看 `min_games`（5 場）。

> ### 🆕 2026-10-28 增補 112（歸檔 `2026-10-28_牌局回放讀逐局紀錄.sql`）
> **基準：`sql/applied/` 有 426 個檔案**。驗證 5/5，提交後另查線上（兩支都是 DEFINER、讀的那支只有 authenticated、身分看 `current_member_id()`）。public 函式 390 → **392**、表不變。
> · 🆕 `_session_hands(p_session_id)`：這一場 `status = 'confirmed'` 且沒撤銷的每一局，由舊到新；牌型帶 `scoring_patterns.label`、
>   `tai_total` 用 `_hand_tai_total`。前端角色全收回。
> · 🆕 `get_my_game_hands_tx(p_session_id)`：會員 App「牌局回放」讀（`migi-web` lib/replay.jsx）；不在 `session_players` 裡回 `not_in_session`，回 `my_seat` ＋ `hands`。

> ### 🆕 2026-10-28 增補 111（歸檔 `2026-10-28_給同桌評價倒讚.sql`）
> **基準：`sql/applied/` 有 425 個檔案**。驗證 5/5 ＋ 行為 9/9（`sql/checks/2026-10-28_驗給同桌評價倒讚.sql`，回滾後查過 `member_dislikes` 0 列），
> 提交後另查線上（表與函式都在、按讚撤倒讚、`_game_row` 回 `disliked_by_me`、只有 authenticated 叫得動）。public 函式 389 → **390**、表 → **72**。
> · 🆕 表 `member_dislikes`（org、rater、target、session 必填、created_at）：開 RLS、**0 條 policy**、前端角色全收回 ⇒ 只有 DEFINER 與後台讀得到。
>   唯一 (rater, target, session)；check rater ≠ target。**只有總部後台看得到，先只記錄**（使用者拍板，用途日後再定）。
> · 🆕 `dislike_player_tx(p_target, p_on, p_session)`：身分只認 `current_member_id()`；兩人都要坐過那一場；按倒讚會撤掉同一場對他的讚並扣回讚數。
> · `like_player_tx`：按讚時撤掉同一場的倒讚（讚與倒讚二選一）。`_game_row` 每位玩家多 `disliked_by_me`。

> ### 🆕 2026-10-28 增補 110（歸檔 `2026-10-27_計分板標記全國第一.sql`）
> **基準：`sql/applied/` 有 424 個檔案**。驗證 4/4（實際叫一次：4 位玩家都有 no1、1 位是第一），提交後另查線上（1 個版本、有 no1、anon／authenticated 仍叫不到；public 函式數 389 不變）。
> · `_tbl_state_for_device` 的 players 每一列多 `no1`（布林，不是會員 id）：本季 `season_rank_rows_display_tx` 的 rank_no = 1 ——
>   跟會員 App 排行榜同一支，第 1 名只有一個人；沒有進行中的賽季 ⇒ 沒有人是 no1。只改三處（DO 區塊 replace、每處檢查有換到）。
> · 前端 `migi-table` 4d5ee29：第 1 將第 1 局播「強者登場」、名字下面「目前全國 #1」（CLAUDE.md 13.9b-2）。

> ### 🆕 2026-10-27 增補 109（歸檔 `2026-10-27_報表檢視表補贈點欄位.sql`）
> **基準：`sql/applied/` 有 423 個檔案**。驗證 4/4，提交後另查線上（19 欄、anon 讀不到、全部 `v_real_*` 漏欄數 0）。
> · 錯誤儀表 ⑫ 抓到：`v_real_wallet_txns` 漏了 10-22 加的 `wallet_txns.bonus_amount`（增補 105）。
>   `create or replace view` 只在尾端加一欄，其餘照線上版本；權限保留，前端角色仍讀不到。
> 🔴 又一次「底層表加欄位，報表檢視表沒跟上」—— 加欄位那一批就要順手看 ⑫，不要等下一次 session。

> ### 🆕 2026-10-27 增補 108（歸檔 `2026-10-27_最近亮點_近30天最大台.sql`）
> **基準：`sql/applied/` 有 422 個檔案**。驗證 5/5，提交後另查線上（3 支新函式、`get_member_card_tx` 與 `_member_hand_counts` 都已改叫新的、各 1 個版本）。
> 使用者：「個人設定頁有一個近期最大的一手，沒實裝嗎」→「照妳建議」。
> · `_hand_tai_total(result, tai_pattern, patterns, winner, deal_in, dealer, renzhuang)`：「這一局幾台」**唯一一份**
>   ＝ 牌型台（已乘豹子）＋ 莊家台 ×（1 ＋ 豹子次數）。🔴 修正：原本莊家台沒乘豹子倍數，跟平板不一致（7 局變大，沒有豹子的 0 局變）。
> · `_member_hand_counts` 改叫它（成績頁「單局最大台」、排行榜「單局最大台數」跟著修正）。
> · `_member_highlight(org, member)`：近 30 天（那一局入帳時間）自己胡的局裡台數最大、同台數取最近；
>   回 tai／result／renzhuang／is_dealer／manual／at／store／table／patterns（中文，不含自摸，豹子寫 ×N 倍）。**不回放槍的人**。當天 120 位有亮點。
> · `get_my_highlight_tx()`（authenticated，身分 `current_member_id()`）；`get_member_card_tx` 的 `highlight` 由 null 改成它（對方「只有自己」看成績時仍 null）。
> · 前端 `migi-web` 67fa1db：`lib/highlight.jsx` 的 `HighlightCard`，個人頁與他人個人卡共用。

> ### 🆕 2026-10-27 增補 107（歸檔 `2026-10-26_管理後台刪除門市.sql`）
> **基準：`sql/applied/` 有 421 個檔案**。驗證 5/5 ＋ 行為 8/8（`sql/checks/2026-10-26_驗管理後台刪除門市.sql`，回滾後門市仍 7 間），提交後另查線上。
> 使用者：「可以刪除門市嗎」→「目前都是測試資料，也不能刪除嗎」⇒ 能不能刪看**有沒有真客人的紀錄**，不是有沒有紀錄。
> · `_store_real_record_count(store)`：訂單、儲值單、錢包流水、牌局座位、配桌房成員、包桌預約屬於 `is_test = false` 會員的筆數（唯一一份算式，只給後端）。
>   當天：S01 549 筆（永遠只能停用）、S02 0 筆（145 筆訂單全是測試帳號的）。
> · `admin_list_stores_tx` 多回 `can_delete`（停用中且上面是 0）。
> · `admin_delete_store_tx(p_id)`：要先停用、沒有真客人紀錄、沒有店員掛在這間店 ⇒ 門市與它的桌位標 `deleted_at`，資料本身不刪（按錯可以改回 null 救回）。
>   代號不重用（新增算 max＋1 含已刪除的）。前端：門市頁停用改成開關、能刪的才有刪除鈕（`migi-admin` 76d53bb）。

> ### 🆕 2026-10-26 增補 106（歸檔 `2026-10-23_管理後台門市與桌位.sql`）
> **基準：`sql/applied/` 有 420 個檔案**。驗證 5/5 ＋ 行為 19/19（`sql/checks/2026-10-23_驗管理後台門市與桌位.sql`，回滾後門市仍 7 間），
> 提交後另查線上（6 支都在）。管理後台「門市」頁的後端（`migi-admin` 5acc064），權限一律 `can('store.write')`、只給 authenticated：
> · `admin_list_stores_tx()`：含停用的門市＋桌數、近 14 天場次、啟用中的固定牌局數；另回法人選單。
> · `admin_upsert_store_tx(p_id …12 參數)`：p_id null ＝ 新增，代號自動 S08、S09…（交易鎖）；`orgs.live_from` 未到 ⇒ 標成測試。擋同名、類型、營業時間格式。
> · `admin_set_store_active_tx(p_id, p_active)`：停用擋 ① 沒收桌的牌局 ② 有人的配桌房 ③ 未來的包桌預約 ④ 最後一間；
>   通過時關掉那間店的 `recurring_tables`、把沒人的等待中 `match_queues` 改成 cancelled。重新啟用不會打開固定牌局。
> · `admin_list_tables_tx`／`admin_upsert_table_tx`（桌號同店不可重複）／`admin_set_table_active_tx`（權限檢查後交給 POS 的 `set_table_active_tx`）。
> · 起因：S02～S07 是範例（使用者 10-23 確認），封測客人在 App 看得到，S02 還有固定牌局每天開空房。

> ### 🆕 2026-10-22 增補 105（歸檔 `2026-10-22_錢包流水記贈點部分.sql`）
> **基準：`sql/applied/` 有 419 個檔案**。驗證 7/7 ＋ 行為 13/13（`sql/checks/2026-10-22_驗錢包流水記贈點部分.sql`，回滾後流水仍 284 筆），
> 提交後另查線上（欄位、兩個觸發器都啟用、43 筆帶贈點部分、3 支新函式）。
> 本金與贈點分帳的第一步（📄 `docs/07-營運商業/電子發票與儲值點數.md` 第三、六節）：
> · `wallet_txns.bonus_amount bigint not null default 0` ＝ 這一筆裡屬於贈點的部分（正負號同 `amount`；本金 ＝ `amount − bonus_amount`），
>   約束 `chk_bonus_amount_within`（不可超過整筆、不可反號）。
> · 觸發器 `trg_wallet_txn_fill_bonus`（BEFORE INSERT，`_wallet_txn_fill_bonus`）**一律覆寫**呼叫端送的值；規則只有一份 `_wallet_bonus_part`：
>   儲值贈點（`promo_expense` 正數）整筆算贈點、其餘進帳算本金；扣點贈點先扣；沖正照原單退回或扣回；本金不夠的差額由贈點補，兩格都不為負。
>   ⇒ 7 支寫入函式**一行都沒改**，以後新寫的也自動照規則記。
> · **不存贈點餘額欄位**：`wallet_pools(member)` 從流水加總回 `{balance, bonus, principal}`（只給 service_role）。
> · 既有 284 筆（全部測試帳號）照時間重播回填；回填時在同一交易裡暫停過 `trg_txn_no_update`，已打開。
> · 錯誤儀表加 ㉑ 盯「每個錢包贈點在 0 與總餘額之間、流水加總等於 `wallets.balance`」。

> ### 🆕 2026-10-22 增補 104（歸檔 `2026-10-22_牌風型法家改成型玩家.sql`）
> **基準：`sql/applied/` 有 418 個檔案**。只改資料、沒動結構。驗證 ✅，提交後另查線上（6 位 14:20 改成型玩家、已沒有任何「法家」）。
> · 牌風問卷結果 `members.style->>'type'` 的「◯◯型法家」是錯字，改成「◯◯型玩家」（使用者 10-22）；前端 `migi-web` 15db6c1。
> · 驗證印出「社交型玩家 3」：多的那一位是測試01，它 10-07 就已經是新名稱，不是這次改的。

> ### 🆕 2026-10-22 增補 103（歸檔 `2026-10-22_每將同分並列.sql`）
> **基準：`sql/applied/` 有 417 個檔案**。驗證 6/6，提交後另查線上（兩支各 1 個版本、定義已換成 rank()、名次檢查接受並列）。
> 使用者：「同分就並列」，並列的段位分「都拿較高的名次」（不取平均），整場名次也並列。
> · `_score_settle_tx`：每一將的名次與整場的 `finish_rank` 都改用 `rank()`（+120、+120、0、−240 ⇒ 1、1、3、4）。
>   在此之前同分由座位號小的排前面（`row_number()` ＋ 座位）。
> · `apply_session_rounds_tx`：名次檢查從「剛好 1–4 各一個」改成「合法的並列名次」（1,1,3,4 可以；1,2,2,3 不行）；
>   段位分照名次查 `rank_points` ⇒ 並列的人拿較高那個名次的分數（並列第 1 兩人都 +30）。⚠ 段位分總量會比沒並列時多。
> · 已結算的場次不重算。`placeholder_ranks_tx` 送 1–4 各一個，照樣通過。`_member_stats_core` 的名次分布是逐一計數，並列不影響。
> · 前端：計分板「將結束」「牌局結束」兩張卡的名次改成同一種並列排法（`migi-table` c07a06d，`rankOf`）。

> ### 🆕 2026-10-21 增補 102（歸檔 `2026-10-21_排行榜回傳我與前後兩位.sql`）
> **基準：`sql/applied/` 有 416 個檔案**。驗證 5/5（含模擬兩位真會員登入：第 2 名拿到三列、第 1 名兩列），提交後另查線上（1 個版本、定義裡有 `around_me`）。
> · `get_season_leaderboard_tx(p_org_id, p_limit)` 多回 `around_me`：我的上一名、我、我的下一名（最多三列，`is_me` 標自己），
>   我是誰看 `current_member_id()`；沒登入、本季還沒上榜 ⇒ 空陣列。簽名不變（授權照舊 anon、authenticated）。
> · 名次與段位分讀 `season_rank_rows_display_tx`（同上面的榜）；同分時用 `rank_no, member_id` 排先後，`rows` 也改成同一個排法。
> · 前端：會員 App 賽季排行榜底部釘這三列（`migi-web` b1a08b0）。⚠ 唯讀 MCP 叫不動這支（`permission denied`），查線上只能看定義。

> ### 🆕 2026-10-21 增補 101（歸檔 `2026-10-21_手機簡訊登入備援.sql`）
> **基準：`sql/applied/` 有 415 個檔案**。驗證 7/7，提交後另查線上（3 個開關欄位、4 支新函式、用途 CHECK 都在）。
> 起因：使用者問「整個 LINE 商用帳號被停權怎麼辦」⇒ 店員 POS 與會員 App 各加一條手機簡訊登入的備用路，**兩條都預設關**。
> · `phone_otps.purpose` 多 `staff_login`、`member_login`；`otp_request_tx` 認得這兩種（其餘逐字照舊）。
> · `orgs` 新欄位：`staff_login_line_enabled`（預設 true）、`staff_login_phone_enabled`、`member_login_phone_enabled`（預設 false）。
> · 新函式：`get_staff_by_phone_tx`／`get_member_by_phone_tx`（只認 `phone_verified_at` 有值的手機，只給 service_role）、
>   `get_login_methods_tx(p_org_id)`（anon 可讀，回 line／phone／member_phone）、
>   `admin_set_login_methods_tx(p_line, p_phone, p_member_phone)`（`can('settings.write')`，擋店員兩個都關）。
> · 真正擋登入的是 Edge Function：`staff-login` 加 `sms_send`／`sms_verify`，`line-login` 加 `phone_login_send`／`phone_login_verify`；
>   手機簡訊要讀到「開」才放行，讀不到開關就擋。發出的 session 跟 LINE 登入是同一個身分。
> 前端：後台「系統設定」頁（migi-admin 997a66c）、POS 登入頁（migi-pos ee420b0）、會員 App 登入畫面（migi-web f3706f9）。

> ### 🆕 2026-10-21 增補 100（歸檔 `2026-10-21_店員取消配桌房.sql`）
> **基準：`sql/applied/` 有 414 個檔案**。驗證 4/4，提交後另查線上（1 個版本、authenticated 可執行、anon 不可）。
> · 新函式 `pos_cancel_queue_tx(p_org_id, p_queue, p_reason)`：店員取消**有人在**的配桌房（waiting／matched）。
>   房裡每一位收到一則 `table_expired` App 通知（內文「店家取消了 MM/DD HH:MM 的牌局（門市）：原因」，`payload.cancelled_by_store = true`；不推 LINE）、
>   標離開 `leave_reason = 'cancelled'` ＋ `left_by_staff_id`，房改 `cancelled`。已帶到桌（seated）回 `seated`；已取消／流局冪等回 `already`。
>   身分：`_api_staff_only()` ＋ `current_staff()`，不收前端送的店員 id。
> · 沒人報名的房照舊用 `pos_close_queue_tx`（關閉這桌）。
> 行為測試 4/4（回滾後查過沒留樣本）：`sql/checks/2026-10-21_驗店員取消配桌房.sql`。前端 migi-pos 89c26d9：卡片「取消牌局」＋確認彈窗（選填原因）。

> ### 🆕 2026-10-21 增補 99（歸檔 `2026-10-21_成桌卡片按鈕與警語拉開間距.sql`）
> **基準：`sql/applied/` 有 413 個檔案**。驗證 4/4（拿最近一則成桌通知實際組卡），提交後另查線上（`_push_flex` 1 個版本，結構沒變）。
> · `_push_flex`（簽名不變）：成桌卡片「查看牌局詳情」按鈕上方間距 `md`（8px）→ `xl`（16px），跟警語拉開。其餘逐字照舊。

> ### 🆕 2026-10-21 增補 98（歸檔 `2026-10-21_店家開的配桌房清空後保留到開打.sql`）
> **基準：`sql/applied/` 有 412 個檔案**。驗證 5/5，提交後另查線上（三支各 1 個版本、authenticated 仍可執行，結構沒變）。
> · `leave_match_queue_tx`、`pos_remove_queue_member_tx`、`pos_move_queue_member_tx`（簽名不變）：
>   最後一人離開時，**店家開的房（`source` 是 `pos` 或 `recurring`）不取消**，空著等人報名，到期由 `sweep_expired_queues_tx` 標流局；
>   客人自己開的房（`member`）照舊取消。原本只有固定牌局保留，店家開桌會被一起關掉。
> 前端 migi-pos 6dd74a3：移除／移動最後一人時寫「這桌先空著，開打時間前還能再加人」。

> ### 🆕 2026-10-21 增補 97（歸檔 `2026-10-21_配桌黑名單擋下時回傳是誰.sql`）
> **基準：`sql/applied/` 有 411 個檔案**。驗證 5/5，提交後另查線上（兩支各 1 個版本、authenticated 仍可執行，結構沒變）。
> · `pos_add_queue_member_tx`、`pos_move_queue_member_tx`（簽名不變）：黑名單擋下時掃完整桌，多回 `blocked_names`（桌上每一位互為黑名單的人的暱稱，依報名先後）。原本找到第一位就停、不回名字。
> · 客人自己報名的 `join_match_queue_tx` 刻意不動，照舊只說「此桌目前無法加入」（不讓客人知道誰封鎖了他）。
> 前端 migi-pos b68430f：提示改成「某某 與 A、B 互為黑名單，請幫他換一桌」（使用者：不要寫某人，有幾位列幾位）。

> ### 🆕 2026-10-21 增補 96（歸檔 `2026-10-21_POS店員代客人管理黑名單.sql`）
> **基準：`sql/applied/` 有 410 個檔案**。驗證 5/5，提交後另查線上。
> · `member_blocks` 新增 `created_by_staff_id uuid → staff(id)`：店員在 POS 替客人加的才有值（`current_staff()` 解析），客人自己加的是 null。
> · `block_member_tx`／`unblock_member_tx`（簽名不變）：店員替**別的**客人操作（`p_blocker` 不是自己）時用 `p_blocker`，機構改用 `current_org_id()`、兩人都要是該機構會員；
>   其餘情況照舊只認登入的本人（店員本人在會員 App 封鎖別人也走這一條，不記成店員代加）。
> 行為測試 4/4：`sql/checks/2026-10-21_驗POS店員代客人管理黑名單.sql`（店員代加有記店員、代移出、會員冒用別人 id 只封到自己、沒登入 28000）。
> 前端 migi-pos 21fb94f：會員資料「黑名單」區塊（名單預設收起）。

> ### 🆕 2026-10-21 增補 95（歸檔 `2026-10-21_報表會員檢視表補名人頭銜.sql`）
> **基準：`sql/applied/` 有 409 個檔案**。驗證 3/3，提交後另查線上：錯誤儀表 ⑫ 回到「都沒有漏」。
> · `v_real_members` 最後一欄補上 `legend_title`（10-17 加欄位時漏了）。權限照舊只有 postgres、service_role。

> ### 🆕 2026-10-21 增補 94（歸檔 `2026-10-21_牌咖團加入通知帶加入的人.sql`）
> **基準：`sql/applied/` 有 408 個檔案**。驗證 6/6，提交後另查線上（結構沒變）。
> · `apply_team_tx`、`redeem_team_invite_tx`、`respond_team_request_tx`（簽名不變）：「某某加入了團」「某某用邀請連結加入了」那則 `team_ok` 的 `ref_id` 改記加入的人（其他 `team_ok` 仍是 null）。
> · `list_notifications_tx`：`actor` 多認 `team_ok` 的 `ref_id`、`table_req` 的 `payload.from_id`（邀請人）。
> · 舊的 4 筆「加入了」通知補上 `ref_id`（團裡同名團員剛好一位才補）。
> 前端（migi-web）：有 `actor` 就畫那個人的頭像；牌咖團沒有 `actor` 的才畫加入牌咖團徽章。

> ### 🆕 2026-10-21 增補 93（歸檔 `2026-10-21_通知接受牌咖邀請帶對方頭像.sql`）
> **基準：`sql/applied/` 有 407 個檔案**。驗證 4/4，提交後另查線上（結構沒變）。
> · `list_notifications_tx`（簽名不變）：`actor` 多查 `buddy_ok`（`ref_id` ＝ 接受的人）⇒ 「已接受你的牌咖邀請」畫對方頭像，不再是預設小熊。
>   現在九種通知只有牌局四種（畫牌局圖）與牌咖團三種（畫加入牌咖團徽章）沒有 `actor`，那是前端刻意的。

> ### 🆕 2026-10-20 增補 92（歸檔 `2026-10-20_成桌卡片查看牌局詳情改黑底白字.sql`）
> **基準：`sql/applied/` 有 406 個檔案**。驗證 5/5（拿最近一則成桌通知實際組卡），提交後另查線上（public 函式 370、表 71，結構沒變）。
> · `_push_flex(p_notif)`（簽名不變）：成桌卡「查看牌局詳情」改成墨色底 `#2E2B2C` ＋ 白字、拿掉灰框（同牌局結束卡「查看成績」那顆的墨色）。

> ### 🆕 2026-10-20 增補 91（歸檔 `2026-10-20_同團與牌咖個人卡分層.sql`）
> **基準：`sql/applied/` 有 405 個檔案**。驗證 5/5，提交後另查線上（public 函式 370、表 71，結構沒變）。
> · `get_member_card_tx(p_target)`（簽名不變）：多回 `partial`（同團但不是牌咖才是 true）。
>   同團只回 `style`／`sched`／`together` 與 `can_invite = true`（同團不必先同桌過）；**`stats`／`baby_tile`／`highlight` 不在回傳裡**。
>   牌咖、本人照舊全開；陌生人照舊只有公開那一半 ＋ `can_invite`。`locked` 不變（同團 false ⇒ 頭像不模糊）。

> ### 🆕 2026-10-20 增補 90（歸檔 `2026-10-20_副團長也能審核入團申請.sql`）
> **基準：`sql/applied/` 有 404 個檔案**。驗證 5/5，提交後另查線上（public 函式 370、表 71，結構沒變）。四支簽名不變：
> · `list_team_requests_tx`、`respond_team_request_tx`（`kind='apply'`）：`role in ('leader','co_leader')`，副團長也能看、也能審核
> · `apply_team_tx`：申請時團長 ＋ 每一位副團長各收一則 `team_req`（`ref_id` 同一筆申請）
> · `get_team_tx`：`pending_count` 副團長也數；`members[].member_id` **每位團員都回**（原本只給團長；團員列表點了看個人卡要用）
> 移除團員、改團名團徽、轉讓團長仍然只有團長。

> ### 🆕 2026-10-20 增補 89（歸檔 `2026-10-20_牌咖團成員申請與邀請通知回傳頭像.sql`）
> **基準：`sql/applied/` 有 403 個檔案**。驗證 4/4，提交後另查線上（public 函式 370、表 71，結構沒變）。
> 三支簽名不變，只多回頭像欄位（`avatar_url／avatar_bear／avatar_source／avatar_photo_path`，同 `list_recent_players_tx`）：
> · `get_team_tx` 的 `members[]`、`list_team_requests_tx` 的 `requests[]`
> · `list_notifications_tx` 每則多一個 `actor`（上面四欄 ＋ `rank`）：`buddy_req` ＝ `ref_id`（邀請人）；
>   `team_req` ＝ 申請單 `kind='invite'` 取 `created_by`（邀請的人）、`apply` 取 `member_id`（申請的人）；其他類型 null。
> ⚠ 待審核名單與審核（`respond_team_request_tx`）仍然只有團長，副團長看不到。

> ### 🆕 2026-10-20 增補 88（歸檔 `2026-10-20_回到第一局每一將都能用.sql`、`2026-10-20_換人上桌代碼也能換手機.sql`）
> **基準：`sql/applied/` 有 402 個檔案**。驗證 4/4 與 5/5，兩份提交後都另查線上（public 函式 370、表 71，結構沒變）。
> · `tbl_reset_round_tx(p_token)`（簽名不變）：拿掉「只有第 1 將」，每一將畫面上第 2、3 局都能回到第一局；
>   將已打完回 `not_playing`；等確認、整場有人爆卡過、已結算、已到第 4 局照舊擋。教學 `engine.js` 同一條。
> · `tbl_phone_redeem_tx(p_code, p_token)`（簽名不變）：查不到配對碼時再查 `session_seat_swaps` 的換人上桌代碼 ——
>   還沒配對（或同一個人）的手機輸入 ⇒ **同一個人換手機**：這支變成他的永久手機計分板、他的位置交給這支（平板給的代碼也一樣）、
>   他其他手機停用；紀錄 `to_member_id = from_member_id`（＝換手機不是換人）。別人已配好的手機在配對頁輸入 ⇒ `use_takeover`，不動。
>   回傳多 `changed_phone`。起因：妮妮 10/17、10/19 拿了 18 組換人上桌代碼想換手機，一組都用不了。

> ### 🆕 2026-10-19 增補 87（歸檔 `2026-10-19_POS配桌改開打時間.sql`；同日另歸檔兩份 A1 第 2 將輪莊資料更正，結構沒變）
> **基準：`sql/applied/` 有 400 個檔案**。驗證 7/7，提交後另查線上（public 函式 369 → 370、表 71）。
> · `match_queues` 加三欄：`play_at_changed_by_staff_id`（→ staff）、`play_at_changed_at`、`play_at_original`（第一次改之前的開打時間）。
> · 🆕 `pos_set_queue_play_at_tx(p_queue uuid, p_play_at timestamptz)`：DEFINER、只給 authenticated、開頭 `_api_staff_only`；
>   只收 waiting／matched／seated（seated 已開打回 `already_started`），新時間要晚於現在、7 天內；
>   **`expires_at` 跟著改**（原本 expires_at ＝ play_at，只延 play_at 照樣會被掃成流局）；房裡的人收一則 `system` 通知。
> · `generate_recurring_instances_tx`：判斷「這一場產生過了沒」改認 `play_at = 時間 or play_at_original = 時間`（改過時間的固定牌局不會被再產生一場）。
> · `v_real_match_queues` 補上三個新欄位，仍然不給 anon 讀。

> ### 🆕 2026-10-18 增補 86（歸檔 `2026-10-18_場次資料回傳成績算好了沒.sql`）
> **基準：`sql/applied/` 有 397 個檔案**。驗證 4/4，提交後另查線上（public 函式 369、表 71，結構沒變）。
> `get_session_tx(p_session_id)`（簽名不變、DEFINER、只給 authenticated、開頭 `_api_staff_only`）：回傳多一個
> `game_over` ＝ `public._session_scored(s.id)`（跟 `list_tables_tx` 的 `game_over` 同一個判斷）。
> POS 收桌按鈕用它：配桌在成績算好之前反灰，另有「提前結束」（migi-pos 1b867cd）。

> ### 🆕 2026-10-18 增補 85（歸檔 `2026-10-18_全部牌咖團列出自己的團.sql`）
> **基準：`sql/applied/` 有 396 個檔案**。驗證 4/4，提交後另查線上（public 函式 369、表 71，結構沒變）。
> `search_teams_tx(p_q, p_limit)`（簽名不變、DEFINER、只給 authenticated）：**不再濾掉自己已經加入的團**；
> 不開放申請（`join_policy = 'closed'`）的照舊不列。前端用自己的團清單判斷「已加入」並排最前面（migi-web e166e96）。

> ### 🆕 2026-10-18 增補 84（歸檔 `2026-10-18_A1測試開桌作廢並刪除配桌紀錄.sql`）
> **基準：`sql/applied/` 有 395 個檔案**。驗證 7/7，提交後另查線上。只改資料不改結構。
> 高雄自由店 A1 一場測試開桌（沒有實際收錢）：場次 `b60497e9…` 改 voided、訂單 MG-S01-261018-0001 改 void，
> 配桌房 `ce98c4f7…`、四人報名、四則成桌通知、四筆入座紀錄刪除；代付人黃凱的來店紀錄重算（2 → 1 天，最後 10/13）。
> ⚠ 當時已送出的 LINE 成桌卡片收不回來。

> ### 🆕 2026-10-17 增補 83（歸檔 `2026-10-17_手機配對碼重按沿用同一組.sql`）
> **基準：`sql/applied/` 有 394 個檔案**。驗證 4/4，提交後另查線上（public 函式 369、表 71，結構沒變）。
> `my_phone_code_tx()`（簽名不變、DEFINER、只給 authenticated）：自己產生、沒用掉、剩 1 小時以上的那一組 ⇒ **直接回同一組**；
> 沒有可用的才作廢舊的、產生新的（24 小時）。起因：A2 兩位新客人重按產生 2～3 組，主畫面帶著的那組被自己作廢。

> ### 🆕 2026-10-17 增補 82（歸檔 `2026-10-17_遊戲BOY頭銜改成名人玩家.sql`）
> **基準：`sql/applied/` 有 393 個檔案**。驗證 2/2，提交後另查線上（public 函式 369、表 71）。
> 只改資料不改結構：遊戲BOY 的 `members.legend_title` ＝「名人玩家」（原「傳奇玩家」），全庫仍只有 1 位有值。
> 📌 畫面用詞同日改成「名人同桌／名人玩家」（migi-web 53cb732）；欄位名 `legend_title` 是代號，不跟著改。

> ### 🆕 2026-10-17 增補 81（歸檔 `2026-10-17_傳奇玩家標記_牌局詳情.sql` ＋ `2026-10-17_傳奇玩家頭銜改成傳奇玩家.sql`）
> **基準：`sql/applied/` 有 392 個檔案**。驗證 5/5 與 2/2，兩份都提交後另查線上。
> 🆕 `members.legend_title text`（總部指定的傳奇玩家頭銜；null ＝ 不是）。沒有任何給前端的寫入路徑，目前用 SQL 設；全庫只有遊戲BOY ＝「傳奇玩家」。
> `_game_row`（簽名不變）：`players[]` 每人多 `legend`（被隱藏的會員回 null）—— `get_my_games_tx`／`get_game_tx` 都經過它。
> ⚠ `get_my_profile_tx`、`get_member_card_tx` **沒有**回這一欄（個人檔案先不做）。
> 📌 增補 80（388 份）到這一則之間另有 2 份歸檔沒記（10-16 葉昌閔手機、10-17 簡訊送達狀態）—— 簡訊那份見 CLAUDE.md 待辦 51。

> ### 🆕 2026-10-16 增補 80（歸檔 `2026-10-16_計分板回到第一局.sql`）
> **基準：`sql/applied/` 有 388 個檔案**。驗證 3/3，提交後另查線上；行為 5/5（`sql/checks/2026-10-16_驗回到第一局.sql`）。
> 🆕 `tbl_reset_round_tx(p_token)`（DEFINER，給 anon／authenticated）：第 1 將、已記 1～2 局（咔啦碰與分紅不算局）、沒有等確認的局、
> 這一場沒有爆卡時，把這一將已記的局全部標成 `undone` 並 `_tbl_ping`；回 `{ok, undone}`，擋下時回 `nothing`／`too_late`／`pending_exists`／`bust`／`not_first_round`。
> 🔴 **增補 79（353 份）到這一則之間有 34 份歸檔沒有記進快照**（`2026-10-13_成桌卡片配對碼放大…` 到 `2026-10-15_配桌開放1將`）——
> 那一段要用之前請直接 `pg_get_functiondef` 查線上，或重跑 `sql/checks/2026-08-28_現況全匯出.sql` 補齊。

> ### 🆕 2026-10-13 增補 79（歸檔 `2026-10-13_後台列出客人的手機.sql`）
> **基準：`sql/applied/` 有 353 個檔案**。驗證 5/5，提交後另查線上。
> 🆕 `_tbl_device_report(table_devices)`（平板與手機共用的狀態欄位：版本、離線原因、近 24 小時錯誤與斷網；前端叫不到）。
> `list_table_devices_tx`：平板那組只列 `kind = 'tablet'`；🆕 `phones`＝最近 30 天在這間店用過、還能用的客人手機（多 `owner`／`table`／`this_game_only`）。
> `_tbl_device`：手機每次連線把它最後在哪間店用寫進 `table_devices.store_id`（桌不寫回）。
> `revoke_table_device_tx`：手機也能停用（手機可能還沒記過門市）。

> ### 🆕 2026-10-13 增補 78（歸檔 `2026-10-13_天胡不疊.sql`）
> **基準：`sql/applied/` 有 352 個檔案**。函式數不變。驗證 5/5，提交後另查線上；行為 4/4（`sql/checks/2026-10-13_驗天胡不疊.sql`）。
> `scoring_patterns.tianhu.conflicts` ＝ `{duting, menqing, menqing_tsumo, pinghu, zimo}`（原本空的）；`result_only = tsumo`、`dealer_only` 不變。
> `tbl_submit_hand_tx`（簽名不變）：自摸自動帶「自摸」1 台的條件改成「選了的牌型都沒有跟自摸互斥（雙向看 conflicts）」，
>   不再寫死門清自摸。前端同一條規則在 `migi-table/src/lib/rules.js` 的 `blocksZimo()`。

> ### 🆕 2026-10-13 增補 77（歸檔 `2026-10-13_手機計分_後端.sql`）
> **基準：`sql/applied/` 有 351 個檔案**。驗證 10/10，提交後另查線上（13 台平板全部 kind=tablet、沒被動到）。
> 行為測試 **16/16** `sql/checks/2026-10-13_驗手機計分.sql`（自己造樣本、整段回滾；第一次跑因為樣本會員坐在舊測試牌局裡停下，改成只挑沒在打牌的會員）。
> `table_devices`：🆕 `kind`（tablet／phone，預設 tablet）、`member_id`（手機的主人）、`bound_session_id`（有值＝只限那一場）；
>   `store_id`／`table_id` 改成可空；CHECK `table_devices_kind_check`：平板一定綁桌、手機一定綁人且不綁桌。
> 🆕 `table_phone_codes`（6 位數配對碼，用一次；`session_id` 有值＝平板發的、只限那一場；`notification_id`＝成桌通知發的）、
>   `table_phone_code_fails`（猜錯紀錄：10 分鐘 60 次就暫停兌換）。兩張都開 RLS、0 policy。
> 🆕 函式：`tbl_phone_redeem_tx(p_code, p_token)`、`tbl_phone_code_tx(p_token)`（anon／authenticated）；
>   內部 `_tbl_new_phone_code`、`_tbl_device_stale`（45 秒）、`_tbl_phone_code_on_table_ok`（觸發器 `trg_app_notifications_phone_code`）。
> 改：`_tbl_device`（手機換上它主人現在那一場的桌；最後上線改 15 秒記一次）、`tbl_claim_seat_tx`（手機只能選自己、別台斷線 45 秒才能接手、回 took_over）、
>   `_tbl_state_for_device`（每人多 `is_mine`／`stale`／`device_label`，裝置多 `kind`／`owner`）、`_push_fields`（`phone_code`）、`_push_flex`（配對碼一格＋「加到主畫面」連結）。

> ### 🆕 2026-10-12 增補 76（歸檔 `2026-10-12_計分板數字鍵直接輸入台數.sql`）
> **基準：`sql/applied/` 有 350 個檔案**。函式數不變（`tbl_submit_hand_tx` DROP 重建、另兩支改內容）。驗證 5/5，提交後另查線上；行為 7/7（`sql/checks/2026-10-12_驗計分板數字鍵台數.sql`）。
> 🆕 `hands.manual_tai boolean not null default false`（9/23 刪掉、10-12 加回）：計分板用數字鍵直接輸入台數的那一局。
> `tbl_submit_hand_tx(p_token, p_result, p_deal_in_seat, p_patterns, p_manual_tai)`：多一個參數（預設 null ＝ 選牌型）。
>   · 數字鍵：只有胡／自摸、0～99 台、不能同時帶牌型；台數只算牌型（莊家台照舊系統加）、不自動帶自摸、沒有豹子
>   · anon／authenticated／service_role 明確授權，PUBLIC 沒有
> `_tbl_state_for_device`：待確認、本將歷史、牌局紀錄三處多回 `manual_tai`。
> `_ach_session_events`：「8 台以上」三處排除手動台數（牌型成就本來就看 patterns，自然不觸發）。

> ### 🆕 2026-10-12 增補 75（歸檔 `2026-10-12_段位徽章回填路徑.sql`）
> **基準：`sql/applied/` 有 349 個檔案**。結構不變（只改七列資料）。驗證 3/3，提交後另查線上。
> `rank_18`／`rank_02`～`rank_06`／`season_06` 的 `badge_path` 指向 Storage `achievement-badges` 的 `ach_<code>.webp`
>   （銅／銀／金／白金／鑽石／紫盾／皇冠）。正本在 `docs/_資產/成就徽章/`，已登記在已發布清單。

> ### 🆕 2026-10-12 增補 74（歸檔 `2026-10-12_成就新增升上銅牌熊.sql`）
> **基準：`sql/applied/` 有 348 個檔案**。結構不變（函式數不變，改一支 ＋ 新增一列成就）。驗證 4/4，提交後另查線上；行為 3/3（`sql/checks/2026-10-12_驗升上銅牌熊.sql`）。
> 🆕 成就 `rank_18`「升上銅牌熊」（段位區，sort 96，事件 `rank_reach_bronze`，prestige／norm）。
>   · `trg_members_rank_events` 的跨階迴圈從 `sort >= 2` 改成 `sort >= 1`：段位從「沒有」變成銅牌也發事件
>   · 補發給當時有段位的 15 人（冪等鍵 `backfill:2026-10-12:<會員>`）；連帶 1 人湊滿 `rank_17` 段位收藏家
>   · ⚠ 與新手引導的 `onboarding_26`「取得正式段位」同一刻解鎖 —— 使用者知道重疊、選擇兩枚都留
>   · 徽章圖 `ach_rank_18.webp` 等七張待上傳，`badge_path` 由 `sql/pending/2026-10-12_段位徽章回填路徑.sql` 回填

> ### 🆕 2026-10-11 增補 73（歸檔 `2026-10-11_計分板重選這一將的位置.sql`）
> **基準：`sql/applied/` 有 347 個檔案**。函式 350 → **351**（＋1）。驗證 3/3，提交後另查線上；行為 5/5（`sql/checks/2026-10-11_驗計分板重選位置.sql`）。
> 🆕 `tbl_reorder_round_tx(p_token, p_dealer_seat, p_next_seat, p_opposite_seat)`：平板「重選位置」，改**這一將**的 `seat_ring` 與 `first_dealer_seat`。
>   · 只在這一將還沒有任何一局時可以改（咔啦碰、分紅不算一局）；有一局在等確認時不能改；這一將打完了要從「開始下一將」選
>   · 🔴 **不改 `session_players.seat`**（座位號代表人，前面幾將的局都記在座位號上）
>   · DEFINER、裝置憑證認身分；anon／authenticated 明確授權、PUBLIC 沒有
>   · 第一將原本的 `tbl_set_order_tx`（記分前重定、會改座位號）仍在，開局定座位照舊用它

> ### 🆕 2026-10-11 增補 72（歸檔 `2026-10-11_A1第三將YuDe與呦對調.sql`）
> **基準：`sql/applied/` 有 346 個檔案**。結構不變（只改一列資料）。驗證 1/1，提交後另查線上。
> ✏️ 一次性資料修正：A1 那一場第三將選錯位置，`session_rounds.seat_ring` `{4,2,3,1}` → `{4,3,2,1}`（YuDe 與呦對調）。
> 📌 **選錯位置的正確修法是改那一將的 `seat_ring`，不是改 `session_players.seat`** —— 座位號代表那個人，
>   已經打過的局（`hands.winner_seat`／`deal_in_seat`／`dealer_seat`）都記在座位號上。只在那一將還沒有任何一局時才能這樣改。

> ### 🆕 2026-10-11 增補 71（歸檔 `2026-10-11_成績不等收桌.sql`）
> **基準：`sql/applied/` 有 345 個檔案**。函式數不變（350）。驗證 4/4，提交後另查線上（新寫法 1／6／1／1、舊寫法 0）。
> ✏️ 四支只換一個條件：「已收桌」→「**已收桌，或這個人已經有名次**」（`s.status = 'completed' or sp.finish_rank is not null`），
>   跟對局紀錄 `get_my_games_tx` 同一個判斷 ⇒ 約定的將數打完、名次寫進去那一刻，成績頁、全國排名、個人卡就跟著變，不用等店員按收桌。
>   `_member_hand_counts`（每一局統計）·`_member_stats_core`（成績頁，6 處）·`_season_rank_rows_core`（全國排名場數）·`get_member_card_tx`（同桌過才能加牌咖）。
> ⚠ 麻將足跡的「打了幾分鐘」看收桌時間（`ended_at`），還沒收桌的那一場分鐘數照舊不算 —— 那是事實不是漏算。
> 行為測試 `sql/checks/2026-10-11_驗成績不等收桌.sql` **3/3**（交易內把一場改回還沒收桌再算：場數 1、局數 71 照算；
>   正對照：照舊規則只剩 0 場 ⇒ 測試確實造出了差別。全部回滾）。
>   ⚠ 有局數的舊場次全在同一張桌、而那張桌正開著 ⇒ 測試要先把樣本借到同店空桌，不然會撞「一張桌只能一場開著」。

> ### 🆕 2026-10-11 增補 70（歸檔 `2026-10-11_牌型改名邊張單吊中洞.sql`）
> **基準：`sql/applied/` 有 344 個檔案**。函式數不變（350）。驗證 2/2，提交後另查線上。
> ✏️ `scoring_patterns.label`：`duting` 獨聽 → **邊張單吊中洞**（代碼不動）。計分板按鈕的小字同批拿掉（`migi-table` 66c61af，`PAT_NOTE` 已清空）。
> ⚠ 成就主檔 `achievements` 的 tile_04「獨聽」、tile_06「三元牌」、tile_09「風牌」**刻意不改**（使用者 2026-10-11：都不用改）——
>   牌型名稱與成就名稱分開存，成就沿用舊稱不是漏改。

> ### 🆕 2026-10-11 增補 69（歸檔 `2026-10-11_牌型改名中發白東南西北.sql`）
> **基準：`sql/applied/` 有 343 個檔案**。函式數不變（350）。驗證 3/3，提交後另查線上。
> ✏️ `scoring_patterns.label`：`triplet_dragon` 三元牌 → **中發白**、`triplet_wind` 風牌 → **東南西北**（代碼不動，`hands.patterns` 存的是代碼）。
>   全庫函式沒有寫死這兩個名字（掃描 0 支；同一查詢找「台」35 支，查詢是活的）。計分板按鈕的小字同批拿掉（`migi-table` c78829e）。

> ### 🆕 2026-10-11 增補 68（歸檔 `2026-10-11_計分板回報版本離線原因與錯誤.sql`）
> **基準：`sql/applied/` 有 342 個檔案**。函式 +1（public 一般函式現為 350；明確授權 anon 92 → 93）。驗證 3/3，提交後另查線上；
> 行為測試 `sql/checks/2026-10-11_驗計分板回報.sql` 8/8（交易內造一台假平板，全部回滾）。
> ✏️ `table_devices` 加四欄：`app_version`／`app_loaded_at`（平板開機回報）、`gone_reason`／`gone_at`（最後一次離開前景的原因，回前景就清掉）。
>   CHECK `table_devices_gone_reason_check`：`gone_reason` 是 null 或 `hidden`／`closed`。
> 🆕 `tbl_report_tx(p_token text, p_kind text, p_data jsonb default '{}')` → `{ ok }`，DEFINER，**anon ＋ authenticated**（平板用憑證叫，身分由 `_tbl_device` 決定）。
>   kind：`hello`（版本）／`gone`（hidden｜closed ＋ 當時電量）／`back`／`offline_was`（斷了幾秒 ⇒ `app_events` `table_offline`）／
>   `error`（⇒ `app_events` `table_error`，**每台每小時最多 30 筆**，超過回 `skipped`）；其他回 `bad_kind`。`is_test` 跟門市。
> ✏️ `list_table_devices_tx`（簽名不變）每台多回 `app_version`、`app_loaded_at`、`gone_reason`、`gone_at`、
>   `errors_24h`、`last_error {at,msg,kind,fn}`、`offline_24h`、`offline_max_s`。
>   📌 `table_error` 以 `_error` 結尾 ⇒ 錯誤儀表自動看得到，不用改儀表。

> ### 🆕 2026-10-10 增補 67（歸檔 `2026-10-10_報表檢視表補藏起來的場次欄位.sql`）
> **基準：`sql/applied/` 有 341 個檔案**。函式數不變。驗證 3/3，提交後另查線上。
> ✏️ `v_real_session_players` 最後面加 `hidden_from_history_at`（10-09 session_players 新加的欄位，錯誤儀表 ⑫ 抓到）。
>   CREATE OR REPLACE，原有欄位、條件、權限都不動；前端仍然讀不到。

> ### 🆕 2026-10-10 增補 66（歸檔 `2026-10-10_賽季自動建下一季.sql`）
> **基準：`sql/applied/` 有 340 個檔案**。函式 +1（public 一般函式現為 349）。驗證 5/5，提交後另查線上（賽季仍是 2026H2、2027H1 兩季，沒有多建）；
> 行為測試 `sql/checks/2026-10-10_驗賽季自動建下一季.sql`（交易內建季後全部退回）。
> 🆕 `_ensure_next_seasons(p_org_id, p_until timestamptz default now() + 60 天)` → `{ ok, created: [代碼…] }`，DEFINER，**只有 service_role**。
>   · 從最後一季的 `ends_at` 接著建，直到 `p_until` 那一刻有一季在進行（區間含開始不含結束 ⇒ 期限正好是季末時會再多建一季）
>   · 台北時間 1/1–6/30 ＝ `YYYYH1`「YYYY 段位春季賽」、7/1–12/31 ＝ `YYYYH2`「YYYY 段位秋季賽」；一次最多 8 季；一季都沒有的機構不建
>   · 全庫唯一會寫 `rank_seasons` 的函式（在此之前 0 支，賽季都是手動建的）
> ✏️ `sweep_season_close_tx`（簽名不變）：結算前先對每個有賽季的機構叫一次；失敗不擋結算，寫 `app_events` `season_create_error`。
>   回傳多一個 `created_seasons`。2027H2 會在 2027-05-01 前後自動出現。

> ### 🆕 2026-10-10 增補 65（歸檔 `2026-10-10_每一局統計收成一支共用函式.sql`）
> **基準：`sql/applied/` 有 339 個檔案**。函式 +1（public 一般函式現為 348）。驗證 7/7，提交後另查線上（全庫寫了「局的結果」條件的只剩一支）。
> 🆕 `_member_hand_counts(p_org_id, p_from timestamptz default null, p_member_ids uuid[] default null)`
>   → `table(member_id, hands, hu, tsumo, deal_in, max_tai, max_renzhuang)`，DEFINER，**只有 service_role**。
>   · 「一局怎麼算」的**唯一一份**：已收桌、有名次、有座位；局只算已入帳的胡／自摸／流局／包牌（咔啦碰、分紅不算）；
>     單局台數＝牌型台＋莊台（跟平板同一套）。
>   · `p_from` null ＝ 不限時間（生涯）；`p_member_ids` null ＝ 這個機構所有人；一局都沒有的人不會出現。
> ✏️ `_member_stats_core`：本季（`p_from = v_win`）、生涯（null）各叫一次；`get_season_leaderboard_tx`：傳段位排行那一批人的名單（空名單傳 `'{}'` 不傳 null）。
>   兩支簽名、授權都沒變；驗證是改前改後每位會員、每個機構的整份回傳逐字相同。
>   ⇒ 增補 63 那句「要一起改、兩份是抄寫」**從這一份起不成立**：改「一局怎麼算」只改 `_member_hand_counts`。

> ### 🆕 2026-10-10 增補 64（歸檔 `2026-10-10_排行榜補頭像欄位.sql`）
> **基準：`sql/applied/` 有 338 個檔案**。函式數不變。驗證 3/3，提交後另查線上（版本數 1、數據排行還在）。
> ✏️ `get_season_leaderboard_tx`：`rows`／`champions`／`hand_leaders` 每一列多回 `avatar_source／avatar_url／avatar_photo_path／avatar_bear`（同 `list_buddies_tx` 那一組）。
>   在此之前排行榜從來沒回頭像，前端一律畫預設小熊（`migi-web` 0a67aaf 起改用 `<Avatar member>`）。

> ### 🆕 2026-10-10 增補 63（歸檔 `2026-10-10_排行榜加胡牌率自摸率放槍率.sql`）
> **基準：`sql/applied/` 有 337 個檔案**。函式數不變。驗證 4/4，提交後另查線上（版本數 1）。
> ✏️ `get_season_leaderboard_tx`（簽名不變）多回 `hand_leaders`：`{ min_hands, hu[], tsumo[], deal_in[] }`，每列 `rank_no／id／name／rank_label／hands／n／rate`，各最多 5 列。
>   · 名單＝`season_rank_rows_display_tx` 同一批人；局數與次數的算法跟 `_member_stats_core`「每一局」那一段同一套（驗證段逐人比對過）
>   · 規定局數 `v_min_hands = 30`（只寫在這支函式裡）；放槍率由低排到高；同率同名次（`rank()`）
>   ⚠ 改「一局怎麼算」時，這裡跟 `_member_stats_core` 要一起改 —— 兩份目前是逐字相同的抄寫，不是同一支函式。

> ### 🆕 2026-10-10 增補 62（歸檔 `2026-10-10_牌型新增骰龜.sql`）
> **基準：`sql/applied/` 有 336 個檔案**。只加資料、結構不變：`scoring_patterns.shaigui`「骰龜」2 台、最多 1 次、special、排序 417（全紅與 MIGI 之間）。驗證 1/1，提交後另查線上。
>   ⚠ 有花的局牌型格變 31 格（6 排），平板用 `.grid.tight` 收緊間距（`migi-table` a102d2f）。

> ### 🆕 2026-10-10 增補 61（歸檔 `2026-10-10_局號唯一排除分紅.sql`）
> **基準：`sql/applied/` 有 335 個檔案**。函式數不變。驗證 3/3，提交後另查線上。
> ✏️ `uq_hands_confirmed_no` 改成 `(round_id, hand_no) where status = 'confirmed' and result not in ('kala', 'bonus')` —— 原本只排除咔啦碰。
>   🔴 現場故障：分紅送出時拿了下一局的局號，下一局最後一人確認時撞索引 ⇒ 整筆回滾、平板只顯示「系統忙碌中」（A1 連續四次）。
>   ⚠ 以後再新增「不算一局」的結果種類，這條索引要一起排除。

> ### 🆕 2026-10-10 增補 60（歸檔 `2026-10-10_A1第17局改牌型.sql`）
> **基準：`sql/applied/` 有 334 個檔案**。**只改資料**：A1 第 17 局牌型改成混一色＋三元牌＋全紅＋豹子×3（18 台），金額仍是 510（點錯牌型、金額剛好相同），各家累計不變。驗證 4/4，提交後另查線上。

> ### 🆕 2026-10-10 增補 59（歸檔 `2026-10-10_豹子連底一起乘.sql`）
> **基準：`sql/applied/` 有 333 個檔案**。驗證 5/5，提交後另查線上。
> ✏️ `tbl_submit_hand_tx`：豹子改成**整筆都乘（含底）**—— 每一份 ＝ `v_base * v_mult ＋ v_unit ×（乘過的牌型台數 ＋ 莊家台 × v_mult）`。
>   ⚠ 57 那句「底不乘」已過期，以這裡為準。平板寫成「N 底 M 台」（N ＝ 倍數）。

> ### 🆕 2026-10-10 增補 58（歸檔 `2026-10-10_牌型新增全紅.sql`）
> **基準：`sql/applied/` 有 332 個檔案**。只加資料、結構不變：`scoring_patterns.quanhong`「全紅」1 台、最多 1 次、special、排序 415（天胡與 MIGI 之間）。驗證 4/4，提交後另查線上。

> ### 🆕 2026-10-10 增補 57（歸檔 `2026-10-10_智慧計分板豹子.sql`）
> **基準：`sql/applied/` 有 331 個檔案**。函式數不變。驗證 7/7，提交後另查線上（含乘倍數那一行在自摸自動帶之後、算錢之前）。
> 🆕 `scoring_patterns.baozi`「豹子」：0 台、最多 2 次、special、排序 430。
> ✏️ `tbl_submit_hand_tx`：倍數 `v_mult` ＝ 1 ＋ 豹子次數；**牌型台數（含自動帶的自摸）× 倍數**存進 `hands.tai_pattern`，**每一份的莊家台也 × 倍數**，底不乘。
>   ⚠ 前端 `migi-table/src/lib/rules.js`（`baoziMult`／`multOfPatterns`）與教學 `engine.js` 同一套；顯示莊家台時要自己再乘倍數（後端不存莊家台）。

> ### 🆕 2026-10-10 增補 56（歸檔 `2026-10-10_智慧計分板流局回溯.sql`）
> **基準：`sql/applied/` 有 330 個檔案**。函式 346 → **347**。驗證 5/5，提交後另查線上。
> 🆕 `tbl_undo_draw_tx(p_token)`：撤銷「上一局的流局」—— 照抄 `tbl_undo_last_tx`，多兩道：最後一筆已入帳的局必須是 `draw`（`not_draw`）、有人爆卡在等決定不能撤（`bust_pending`）。DEFINER，開給 anon ＋ authenticated。
>   ⚠ 教學模式的同一條規則在 `migi-table/src/lib/engine.js` 的 `undoDraw`。

> ### 🆕 2026-10-09 增補 55（歸檔 `2026-10-09_A1誤按流局撤銷.sql`）
> **基準：`sql/applied/` 有 329 個檔案**。**只改資料，結構不變**：A1 那場誤按的流局標成 `undone`（照 `tbl_undo_last_tx` 的做法），驗證 4/4，提交後另查線上。

> ### 🆕 2026-10-09 增補 54（歸檔 `2026-10-09_智慧計分板支援美麻.sql`）
> **基準：`sql/applied/` 有 328 個檔案**。函式數不變（346），四支各一個版本。驗證 7/7，提交後另查線上。
> ✏️ 智慧計分板放行美麻：`_tbl_state_for_device` 的 `supported` 改成「台麻或美麻」；`tbl_submit_hand_tx`／`tbl_bonus_tx`／`tbl_set_order_tx` 的擋牆同樣改成 `not in ('台麻','美麻')`，訊息改「只支援台麻與美麻」。
>   ✅ 美麻沿用台麻的計分規則（同一套台數／自摸／包牌／咔啦碰／分紅），沒有美麻自己的算法 —— 2026-12-03 使用者確認：差別只在美麻開場可以換手牌，計分不變。

> ### 🆕 2026-10-09 增補 53（歸檔 `2026-10-09_分紅改成每台固定10積分.sql`）
> **基準：`sql/applied/` 有 327 個檔案**。函式數不變（346）。驗證 4/4，提交後另查線上。
> ✏️ `tbl_bonus_tx`：金額改成**台數 × 10**（固定，不看這桌級距），台數 1～99，不再限 10 的倍數；紀錄的 `tai_unit` 寫 10。
>   ⚠ 52 那句「台數 × 這桌每台積分、10 的倍數」已過期，以這裡為準。

> ### 🆕 2026-10-09 增補 52（歸檔 `2026-10-09_智慧計分板分紅.sql`）
> **基準：`sql/applied/` 有 326 個檔案**。函式 345 → **346**（＋`tbl_bonus_tx`）。驗證 6/6，提交後另查線上。
> | | |
> |---|---|
> | ✏️ `hands_result_check`／`hands_result_shape` | 結果多一種 `bonus`（形狀同咔啦碰：winner＝收的人、deal_in＝付的人） |
> | 🆕 `tbl_bonus_tx(p_token, p_to_seat, p_tai)` | 分紅：台數 × 每台積分，只收 10 的倍數、10～990 台；付的人按就生效；先寫待確認再生效（經過爆卡檢查）；分完會歸零就擋；anon／authenticated |
> | ✏️ 5 支 6 處 | `_ach_session_events`／`_score_settle_tx` ×2／`_tbl_round_state`／`_tbl_state_for_device`／`tbl_confirm_hand_tx`：「不是咔啦碰才算一局」→「不是咔啦碰也不是分紅」 |
> ⚠ 前端計分引擎 `migi-table/src/lib/engine.js`（教學模式與預覽）同一套規則，改規則兩邊一起改（CLAUDE.md 待辦 51）。

> ### 🆕 2026-10-09 增補 51（歸檔 `2026-10-09_創辦人舊牌局從本人紀錄藏起來.sql`）
> **基準：`sql/applied/` 有 325 個檔案**。函式數不變（345）。驗證 6/6，提交後另查線上。
> | | |
> |---|---|
> | 🆕 `session_players.hidden_from_history_at` | 有值＝這一場不出現在**這個人自己的**牌局紀錄與麻將足跡；牌局本身與同桌其他人不受影響，清成 null 就回來 |
> | ✏️ `get_my_games_tx` | 略過 `hidden_from_history_at` 有值的場次（簽名不變） |
> | ✏️ `_member_stats_core` | 只有「麻將足跡」（mysess：打牌時間／去過幾店／遇過幾位對手）略過；其餘統計本來就只算有名次的 |
> 資料：創辦人 13 場全部藏起來（接 ㊼ 段位重來），那幾場的「給同桌評價」標成完成。

> ### 🆕 2026-10-09 增補 ㊿（歸檔 `2026-10-09_刪除三種義大利麵.sql`）
> **基準：`sql/applied/` 有 324 個檔案**。只改資料，結構與函式數不變（345）。驗證 2/2，提交後另查線上。
> ✏️ `products`：FNB-MEAL-PSTG／PSTR／PSTW（青醬燻雞、紅醬香腸、白醬培根義大利麵）軟刪除（`deleted_at`），
>   同後台「刪除商品」。三種都沒賣過、沒有券綁著。主食剩 7 種。

> ### 🆕 2026-10-09 增補 ㊾（歸檔 `2026-10-09_計分板回報電池電量.sql`）
> **基準：`sql/applied/` 有 323 個檔案**。函式 344 → **345**（＋`tbl_report_battery_tx`）。驗證 5/5，提交後另查線上。
> | | |
> |---|---|
> | 🆕 `table_devices.battery_level`／`battery_charging`／`battery_at` | 平板最後回報的電量（0–100，CHECK `table_devices_battery_level_check`）、是否充電、回報時間；null＝沒回報過 |
> | 🆕 `tbl_report_battery_tx(p_token, p_level, p_charging)` | 平板用憑證回報自己的電量（先過 `_tbl_device`）；anon／authenticated 可叫 |
> | ✏️ `list_table_devices_tx` | 每台多回三個電量欄位（簽名不變） |
> 前端：`migi-table` a8ec495（頂條電池、電量一變或每 5 分鐘回報）、`migi-admin` 2faa4c4（卡片電量，20% 以下沒充電標紅）。

> ### 🆕 2026-10-09 增補 ㊽（歸檔 `2026-10-09_高雄自由店桌號改成A1-1.sql` ＋ `…改回A1.sql`）
> **基準：`sql/applied/` 有 322 個檔案**。只改資料，結構與函式數不變（344）。兩份驗證都全綠，提交後另查線上。
> ⚪ 淨效果是零：高雄自由店桌名改成 A1-1… 之後又改回 A1–A5／B1–B5／C1–C4（我把「計分板桌號」誤解成桌子改名）。
> 📌 使用者真正要的是**計分板頂條的「桌號」顯示平板自己的編號**（`table_devices.label`，A1-1～A1-4）——
>   後端 `_tbl_state_for_device` 本來就回 `device.label`，只改前端（`migi-table` 626b815）。

> ### 🆕 2026-10-09 增補 ㊼（歸檔 `2026-10-09_創辦人段位重來.sql`）
> **基準：`sql/applied/` 有 320 個檔案**。只改資料，結構與函式數不變（344）。驗證 5/5，提交後另查線上。
> ✏️ 創辦人（手機 0910768736）段位分 0、未定級、`rating_games` 0、`best_rank_tier` 清空；
>   他 12 場的 `finish_rank`／`score_points`／`rating_after`／`final_score` 清成 null ⇒ 退出排行榜，下次打完重打定位賽。
>   牌局紀錄 13 列、成就 7 枚保留；同桌其他人不動；沒有多發通知。
>   ⚠ ㊻ 之後排行榜暫時是空的（測試01～04 被藏、創辦人退出），封測客人打完第一場就會出現。

> ### 🆕 2026-10-08 增補 ㊻（歸檔 `2026-10-08_排行榜先藏起測試01到04.sql`）
> **基準：`sql/applied/` 有 319 個檔案**。函式數不變（344）。驗證 6/6，提交後另查線上（一個版本、排除名單在、權限仍只有 postgres／service_role）。
> ✏️ `season_rank_rows_display_tx`（排行榜與成績頁「全國排名」）：排除測試01～04 四個固定帳號，名次排除後重算。
>   🔴 不是排除全部測試帳號 —— 創辦人也是測試帳號，要留在榜上。結算用的 `season_rank_rows_tx` 沒動（本來就排除所有測試帳號）。
>   上線（設 `live_from`）之後測試帳號本來就不上榜，這段排除自然沒作用。

> ### 🆕 2026-10-07 增補 ㊺（歸檔 `2026-10-07_給同桌評價記得讚過與牌咖.sql`）
> **基準：`sql/applied/` 有 318 個檔案**（其中 `.sql` 316 份，另外 2 個是 M1 的 .ts／.py；前幾段增補數的也是檔案總數）。函式數不變（344）。驗證 5/5 ＋ 1 格無樣本，提交後另查線上。
> ✏️ `_game_row` 的 players 每人多兩個欄位（get_game_tx 等都經過它）：
>   `liked_by_me`（這一場我讚過他沒，查 member_likes）、`buddy_state`（'buddy' 兩個方向都算／'invited' 我送過還沒回／null）。
>   ⇒ 「給同桌評價」抽屜重開時記得讚過誰、按鈕寫「已是牌咖／已邀請」（migi-web 932db47）。
>
> ### 🆕 2026-10-07 增補 ㊹（歸檔 `2026-10-07_LINE卡片開頭改回一行小字.sql`）
> **基準：`sql/applied/` 有 317 個 `.sql`**。函式數不變（344），只改四支的內容。驗證 7/7，提交後另查線上。
> ✏️ `_push_text`／`_push_flex`／`_push_settle_text`／`_push_settle_flex`：卡片開頭從「名字一行＋大字」改回**一行小字**
>   （使用者看過實機）：「名字，你的牌局成桌了！」／「名字，這場牌局結束了！」。手機通知列：「…你的牌局成桌了！明天 21:00」／「…牌局結束！第 N 名 · 段位分 +N」。
>   細項、按鈕、kilo 尺寸都沒動。⚠ 上面 ㊸ 那句「開頭名字一行＋大字」已過期。
>
> ### 🆕 2026-10-07 增補 ㊸（歸檔 `2026-10-07_LINE確定會到與歡迎卡片.sql`）
> **基準：`sql/applied/` 有 316 個 `.sql`**。函式 340 → 344（＋`_url_encode`／`_push_when_short`／`line_attend_confirm_tx`／`line_welcome_flex_tx`）。驗證 11/11，提交後另查線上。
> 🆕 `match_queue_players.attend_confirmed_at`：客人在 LINE 成桌卡片按「確定會到」的時間。只由 `line_attend_confirm_tx` 寫。
> 🆕 `line_attend_confirm_tx(line_user_id, queue_id)`／`line_welcome_flex_tx(name)`：只給 service_role（接收程式 `line-webhook`）。
>   「確定會到」只認真的在那一房、還沒離開、房還沒結束的人；回 `{ok, reply}`，reply 是官方帳號要回的那一句。
> ✏️ 三張 LINE 卡片定案版：開頭「名字一行＋大字」（成桌了！／牌局結束了／歡迎加入＋MIGI 配桌計分系統），全部 `size: kilo`。
>   成桌卡片多地址（點了開 Google 地圖）、積分一列、「確定會到」（postback `attend:<queue>`）；
>   牌局結束卡片細項分兩段、加花費時間（開打到最後一局確認；沒有計分板紀錄就不畫）。
> ✏️ `pos_list_queues_tx_core` 每人多回 `attend_confirmed`（POS 座位卡「✓ 會到」，migi-pos 4db0cc8）。
>
> ### 🆕 2026-10-07 增補 ㊷（歸檔 `2026-10-07_結算抽屜完成與查看成績.sql`）
> **基準：`sql/applied/` 有 315 個 `.sql`**。函式 339 → 340。驗證 4/4，提交後另查線上。
> 🆕 `app_notifications.done_at`：這則通知要做的事做完了沒（**跟 read_at 已讀分開**）。目前只有 settle 用：「給同桌評價」抽屜按了「完成」。
> 🆕 `mark_settle_done_tx(session)`：本人那一場的 settle 記成完成（順便標已讀），只給 authenticated。
> ✏️ `list_notifications_tx` 每則多回 `done`；`_push_settle_fields` 的「查看成績」網址多帶 `&settle=<session>`。
>   ⇒ App：那一場還沒完成就開「給同桌評價」抽屜，完成了就到成績頁（migi-web 94f1d49）。
>
> ### 🆕 2026-10-07 增補 ㊶（歸檔 `2026-10-07_單則通知標成已讀.sql`）
> **基準：`sql/applied/` 有 314 個 `.sql`**。函式 338 → 339。驗證 3/3，提交後另查線上。
> 🆕 `mark_notif_read_tx(p_id)`：只把**那一則**標成已讀，只認登入的本人（`current_member_id`），只給 authenticated。
>   用途：配桌頁的結算提示按「查看 ›」就消失（migi-web 8c5d262，提示只列沒讀過的 settle）。
>   既有的 `mark_notifs_read_tx` 是全部標已讀，那會連鈴鐺上其他沒看過的一起清掉。
>
> ### 🆕 2026-10-07 增補 ㊵（歸檔 `2026-10-07_牌局結束卡片_沒有逐將紀錄時照約定將數.sql`）
> **基準：`sql/applied/` 有 313 個 `.sql`**。函式數不變（338）。驗證 ① ③ ✅、② 線上無樣本 ⚪，提交後另查線上。
> ✏️ `_push_settle_fields`：有名次卻沒有任何 `session_rounds`（隨機名次給的成績）⇒ 將數照 `planned_rounds`，
>   不再印「2 將（打完 0 將）」「未滿 2 將，不計段位分」。用計分板打的照實際打完幾將。
>
> ### 🆕 2026-10-07 增補 ㊴（歸檔 `2026-10-07_LINE推播_牌局結束.sql`）
> **基準：`sql/applied/` 有 312 個 `.sql`**。函式 333 → 338（＋5，算式對得上）。驗證 8/8（⑥ 線上無樣本 ⚪），提交後另查線上。
> 🆕 唯一索引 `uq_app_notifications_settle_once (member_id, ref_id) where type = 'settle'`：同一場同一人只有一則「牌局結算完成」。
> 🆕 觸發器 `trg_session_players_settle_notify`（每個陳述式一次，帶新舊兩張表）→ `_settle_notify_on_rank()`：
>   名次從 null 變成有值的那一刻，替整桌每一位建 settle 通知 ⇒ **App 通知改在成績算好時出現，不再等收桌**。
>   收桌時 `settle_session_tx` 那段 insert 撞唯一索引、被它自己的例外處理略過；沒名次的場次照舊由收桌建通知。
> ✏️ `_push_enqueue` 白名單 `('table_ok', 'settle')`。
> 🆕 `_push_signed`／`_push_settle_fields`／`_push_settle_text`／`_push_settle_flex`：牌局結束卡片（段位分讀 `score_points`，同平板）。
> ✏️ `_push_messages` 依通知種類分流；`push_claim_tx` 過期判斷分種類（配桌看房間與開打時間，結算只看 6 小時），
>   結算通知沒有名次 ⇒ `skipped / no_result`。
>
> ### 🆕 2026-10-07 增補 ㊳（歸檔 `2026-10-05_LINE推播_加卡片版.sql`）
> **基準：`sql/applied/` 有 311 個 `.sql`**。函式 330 → 333（＋`_push_fields`／`_push_flex`／`_push_messages`）。驗證 5/5，提交後另查線上。
> 🆕 `_push_fields(notif)`：配桌湊滿推播的唯一一份內容（時間、門市、桌號、玩法、同桌、稱呼）；文字版與卡片版都讀它。
> 🆕 `_push_flex(notif)`：LINE Flex 卡片（粉色標題列、開打時間最大、黑色「查看牌局詳情」開 `?tab=match`）。
> 🆕 `_push_messages(notif)`：決定送哪幾個框，預設 `card`；通知 payload 帶 `style` 可改 `text`／`both`。
> ✏️ `_push_text` 改讀 `_push_fields`；`push_claim_tx` 交件多帶 `messages`（`text` 仍留給舊版推播程式）。
> ⚠ 推播程式 `line-push` 這時**還沒部署**、`LINE_MESSAGING_TOKEN` 還沒設 ⇒ 寄件匣 0 筆，一則都還沒送過。
>
> ### 🆕 2026-10-06 增補 ㊲（歸檔 `2026-10-06_封測客人不給隨機名次.sql`）
> **基準：`sql/applied/` 有 310 個 `.sql`**。函式數不變（330）。驗證 4/4，提交後另查線上（版本數 1、新閘門在、仍是 DEFINER）。
> ✏️ `placeholder_ranks_tx` 多一道閘門：桌上四人有任何一位 `is_test = false` 就回 `real_players`、什麼都不寫，其餘逐字照舊。
>   起點：封測（CLAUDE.md 待辦 49）要讓 4 位真客人打牌，而上線前收桌沒打完一將會塞隨機名次與段位分。
>   ⇒ 真客人的桌：有用計分板 → 照真成績；沒打完一將 → 沒有名次。四位都是測試帳號的桌照舊。
>
> ### 🆕 2026-10-06 增補 ㊱（歸檔 `2026-10-06_門市清單回傳代號.sql`）
> **基準：`sql/applied/` 有 309 個 `.sql`**。函式數不變（330）。驗證 4/4，提交後另查線上（7 間都有代號、anon 照樣讀得到）。
> ✏️ `list_stores_tx` 多回 `code`（S01～S07），其餘逐字照舊。用途：門市 QR 帶 `?store=S01`，會員 App 註冊時比對後存成預設門市
>   （migi-web 同日修：在此之前網址帶的門市**從來沒有存過**，完成頁卻說「已為你設定預設門市」）。
>
> ### 🆕 2026-10-05 增補 ㉟（歸檔 `2026-10-05_LINE推播_配桌湊滿.sql`）
> **基準：`sql/applied/` 有 308 個 `.sql`**。表 65 → 66、函式 325 → 330（＋5，算式對得上）。驗證 8/8，提交後另查線上。
> 🆕 擴充套件 **`pg_net`**（請求在交易提交後才送出，回滾就不送）。
> 🆕 表 `notification_deliveries`（推播寄件匣）：一則通知一個管道一列，`status` ∈ pending／sending／sent／skipped／failed，
>   `reason` 記不送或失敗的原因，`retry_key` 是送 LINE 時的 `X-Line-Retry-Key`。RLS 開、0 policy、anon／authenticated 無權限。
>   🔴 **刻意沒有 `member_id`**：誰收從 `app_notifications` 查（指向 members 的外鍵已 40 個）。
> 🆕 觸發器 `trg_app_notifications_push`（每個陳述式一次）→ `_push_enqueue()`：白名單只有 `table_ok`，排進寄件匣後叫 `_push_kick()`。
> 🆕 `_push_kick()`：有到期的待送才用 `net.http_post` 打 Edge Function `line-push`，header 帶 vault 裡的 `push_worker_key`。
> 🆕 `_push_text(notif)`：送的那一刻才組訊息（時間／店名＋桌號／同桌／LIFF 連結）。改文案改這支。
> 🆕 `push_claim_tx(key, limit)`／`push_report_tx(...)`：只給 service_role；鑰匙不對回空陣列／forbidden。
>   不送的當場標 skipped：`member_gone`／`no_line`／`bad_line_id`（測試帳號的假 id）／`stale`（房取消、牌局已過、塞超過 6 小時）。
>   retry 退避 1、2、4、8 分鐘，第 5 次失敗改 failed／`too_many_attempts`；卡在 sending 超過 5 分鐘退回 pending。
> 🆕 vault secret `push_worker_key`（資料庫自己產生）、pg_cron `line-push-sweep`（每分鐘）。
> ⚠ LINE 的 channel access token **不在資料庫**，在 Edge Function Secrets 的 `LINE_MESSAGING_TOKEN`。
>
> ### 🆕 2026-10-04 增補 ㉞（歸檔 `2026-10-04_成績頁補每一局的統計.sql`）
> **基準：`sql/applied/` 有 305 個 `.sql`**。函式數不變（325）。驗證 5/5（含正對照：函式回的局／胡／自摸／放槍與單局最大台，跟直接數 hands 一樣），提交後另查線上。
> ✏️ `_member_stats_core`（`get_my_stats_tx` 與他人個人卡共用）讀電子計分的 `hands`：
>   本季 `hand_count`／`hu_count`／`tsumo_count`／`deal_in_count`／`max_tai`／`max_renzhuang`；生涯前四樣。
>   · 局＝胡、自摸、流局、包牌（咔啦碰不算一局）；放槍只算別人胡、包牌不算放槍
>   · 🔴 **單局最大台含莊台**（使用者 10-04 更正）：牌型台 ＋ 莊台，莊台跟平板「莊 X 台」同一套
>     （放槍看胡與放槍兩家有沒有莊家、自摸一律有；1 ＋ 2 × 連莊）。⚠ 改莊台規則時兩邊要一起改（migi-table 的 `rules.js`）
>   · 比例（胡牌率＝胡÷局、放槍率＝放槍÷局、自摸率＝自摸÷胡）由前端算，跟平均勝率同一條最少場數門檻
>
> ### 🆕 2026-10-04 增補 ㉝（歸檔 `2026-10-04_桌況回傳要店員處理的事.sql`）
> **基準：`sql/applied/` 有 304 個 `.sql`**。函式數不變（325）。驗證 4/4（含正對照：有平板的桌 device_seen 筆數＝平板數）＋ 行為 6/6
> （`sql/checks/2026-10-04_驗桌況回傳要店員處理的事.sql`：自己造一局等確認＋一筆爆卡，等誰、爆卡的是誰、算完成績不再等、空桌不受影響），提交後另查線上。
> ✏️ `list_tables_tx` 多回四樣**事實**（POS 桌況的店員提醒用）：
>   `pending_since`（正在等確認那一局的送出時間）／`pending_waiting`（還沒按也沒取消的人名）／
>   `bust_name`（爆卡待決定的那一位；成績算完就是 null，跟平板同一個判斷）／`device_seen`（每台平板 `{label, last_seen_at}`）。
>   🔴 **門檻不在後端**：等確認 3 分鐘、離線 1 分鐘只寫在 `migi-pos/src/lib/tabletAlerts.js`（桌況卡片與座位頁共用）。
>     要改門檻改那一支，不要在 SQL 裡另算一份。
>
> ### 🆕 2026-10-02 增補 ㉜（歸檔 `2026-10-02_POS看四台平板畫面.sql`）
> **基準：`sql/applied/` 有 303 個 `.sql`**。函式數 323 → **325**（＋`_tbl_state_for_device`、＋`pos_tbl_watch_tx`）。
> 驗證 6/6 ＋ 行為 5/5（`sql/checks/2026-10-02_驗POS看四台平板畫面.sql`），提交後另查線上（版本、內容、授權）。
> ✏️ 平板讀狀態拆成「共用核心 ＋ 兩個入口」，POS 座位頁才能看到跟平板**一模一樣**的四格畫面：
>   · `_tbl_state_for_device(table_devices)`：原本 `tbl_state_tx` 的全文，只把認平板那一行換成直接收平板。**前端叫不到**。
>   · `tbl_state_tx(token)`：平板用，認出平板 → 叫核心。簽名與授權沒變。
>   · 🆕 `pos_tbl_watch_tx(table_id)`：POS 用，回 `{ok, devices:[{device_id,label,last_seen_at,state}]}`。
>     只給 authenticated；身分問 `current_staff()` ＋ `has_store_access()`（not_staff／not_found／forbidden）。
>     ⚠ 不經過認平板那一步 ⇒ **不會改到平板的最後上線時間**（不然店員開著座位頁，平板看起來永遠在線）。
>   🔴 以後改平板畫面要的資料，**改核心那一支**，兩個入口自動一起變。
>
> ### 🆕 2026-10-02 增補 ㉛（歸檔 `2026-10-02_桌況標打完待收桌.sql`）
> **基準：`sql/applied/` 有 302 個 `.sql`**。函式數不變。驗證 5/5（含反向：還在打的、空桌都不是打完），提交後另查線上。
> ✏️ `list_tables_tx` 多回 `game_over`：這一場已經有人有名次（判斷只用 `_session_scored`）＝ 打完了、等店員收桌。
>   POS 桌況把那張桌標「已打完 · 待收桌」。`status` 維持 off／use／idle 三值不動（舊版 POS 遇到沒見過的值會畫成灰卡）。
>
> ### 🆕 2026-10-02 增補 ㉚（歸檔 `2026-10-02_牌局結束時間不等收桌.sql`）
> **基準：`sql/applied/` 有 301 個 `.sql`**。函式數不變（323）。驗證 4/4（含正對照：已收桌的結束時間沒變），提交後另查線上。
> ✏️ `_game_row` 的 `ended_at` 與 `duration_minutes`：**收桌時間，還沒收桌就用這個人這一場的結算時間**（`session_players.settled_at`）。
>   使用者（10-02，App 牌局詳情）：「沒顯示結束時間與花費時間」—— 同一天 ㉙ 讓打完沒收桌的場次出現在 App，這兩格就跟著要有值。
>
> ### 🆕 2026-10-02 增補 ㉙（歸檔 `2026-10-02_我的牌局只認登入身分.sql`）
> **基準：`sql/applied/` 有 300 個 `.sql`**。函式數不變（323）。驗證 8/8（含行為：沒登入拒絕、傳別人的 id 只回自己的、打完沒收桌要列、還在打不可以列），提交後另查線上。
> ✏️ `get_my_games_tx`（會員 App「我的牌局」）兩件事一起改：
>   ① **只認登入身分**：沒登入回 28000；前端傳的 `p_member_id` 一律忽略。授權收成只剩 authenticated（anon 與 PUBLIC 都收）。
>     🔴 在此之前 anon 叫得動又會改用前端傳的會員 id ⇒ 知道別人的 uuid 就能讀他的牌局歷史。09-20、09-29 兩批身分修正都漏了這一支。
>   ② **打完就列，不等收桌**：已收桌，或這個人在這一場已經有名次（最後一將打完就自動結算）就列；排序用收桌時間，沒收桌的用結算時間。
>     使用者（10-02）：「我打完了，但 App 沒有自動出現紀錄」——結算成績與收桌是兩件事（CLAUDE.md 13.9c），客人的紀錄不該等店員。
>
> ### 🆕 2026-10-02 增補 ㉘（歸檔 `2026-10-02_牌局歷史顯示當時的段位.sql`）
> **基準：`sql/applied/` 有 299 個 `.sql`**（另有 2 個非 SQL 檔：`M1_儲值EdgeFunction.ts`、`M1_計費邏輯測試.py`）。函式數不變（323）。
> 驗證 5/5（含正對照：打完時「銅牌熊 II」、現在「銀牌熊 III」⇒ 回傳前者），提交後另查線上。
> ✏️ `_game_row`（會員 App 牌局歷史 `get_my_games_tx`／`get_game_tx` 都經過它）每位玩家的 `rank`：
>   被隱藏 ⇒ null；有 `rating_after` ⇒ `rank_from_rating(rating_after)`（那一場打完時的段位）；場次還 open ⇒ 現在的段位；其餘 ⇒ null。
>   使用者規則（10-02）：**「這個人是誰」顯示現在的（頭像、暱稱、稱號），「那一場發生了什麼」顯示當下的（名次、積分、段位）**。
>   ⚠ 原本被隱藏的人段位照樣露出來 —— 保險箱 `member_hidden` 沒有段位欄位。
>
> ### 🆕 2026-10-01 增補 ㉗（歸檔 `2026-10-01_包桌加時間與升級暢打.sql`）
> **基準：`sql/applied/` 有 298 個 `.sql`**（10-02 更正：原本寫 300，是連兩個非 SQL 檔一起數了）。函式數不變（323：報價與收款拆掉重建）。驗證 8/8，提交後另查線上；
> 行為測試 `sql/checks/2026-10-01_驗包桌加時間與升級暢打.sql` 13/13，回滾後複查乾淨（延長紀錄 0、加時品項 0、價格原樣）。
> ⚠ 第一次跑 12/13：預約函式先問身分才查時數，測試沒帶會員 ⇒ 停在 not_logged_in。改成交易內模擬測試03 登入（錯的是測試不是函式）。
> 使用者規則：包桌只剩 2 小時 100／5 小時 150；加時間＝加 2 小時（100，套會員折扣，可重複）或升級當日暢打（補到 300 為止、不打折）；
>   再加 2 小時會到暢打價時自動改成升級、只收差額；升級後跟真的當日暢打一樣（這桌不計時、今天這間店開別桌也免檯費）。
> | | |
> |---|---|
> | 🆕 商品 `SVC-TBL-PX02`（＝P02 價、可折）／`SVC-TBL-DAYUP`（補差價單位＝DAY、P02、P05 的最大公因數，目前 50，不可折） | 升級差額不固定，用「單位 × 數量」收 |
> | ⏸ 停用 `SVC-TBL-P24`／`PX05`／`PX24` | 開桌與預約不再收 24 小時（`open_session_tx` 只收 120／300、三支預約只收 2／5） |
> | ✏️ 觸發器 | 同步看 P02／P05／DAY；擋直接改價看 PX02／DAYUP |
> | ✏️ `session_extensions` | 多 `kind ∈ 2h／daypass`；`to_minutes`、`order_id` 改可空；唯一索引 `uq_session_extensions_daypass(場次, 會員) where kind='daypass'` |
> | ✏️ `has_daypass_tx_core` | 也認「今天在這間店升級過」的延長紀錄（訂單已付或沒有訂單），原本買暢打照舊 |
> | ✏️ `_pkg_time` | 每人：分鐘數、到期時間、`upgrade_price`（＝DAY − 開桌價 − 加過的 2 小時段數 × PX02）；狀態 daypass／capped／owed／paid |
> | ✏️ `pos_pkg_quote_tx`／`pos_pkg_extend_tx` 多 `p_kind text default '2h'` | 回傳 `cover[]` 每人 `result`、`list_amount`；收款同一張訂單重送回 `replayed` |
> | 📊 報表 | `DAYUP` 是暢打營收的一部分；「暢打售出金額」要把它算進去 |
>
> ### 🆕 2026-10-01 增補 ㉖（歸檔 `2026-10-01_包桌續時_各補各的.sql`）
> **基準：`sql/applied/` 有 297 個 `.sql`**。函式 324 → **323**（拿掉 `_pkg_shares`；報價與收款拆掉重建，數量不變）。
> 驗證 5/5，提交後另查線上；行為測試 `sql/checks/2026-10-01_驗包桌續時_各補各的.sql` 12/12，回滾後複查乾淨（延長紀錄 0 筆、包桌價原值）。
> 🆕 表 `session_extensions(場次, 會員, to_minutes ∈ 300／1440, paid_by, order_id)`：誰的續時補到哪一檔、誰付的。
>   唯一 `(session_id, member_id, to_minutes)`；RLS 開、前端讀不到。⚠ 指向 `members` 的外鍵多 2 個（合併會員時要搬）。
> ✏️ `_pkg_time`：某一檔算補完 ＝ 每位在座、非暢打的人都有那一檔的延長紀錄（不再照入座時的代付算）。
> ✏️ `pos_pkg_quote_tx(場次, 付款人, p_for uuid[])`／`pos_pkg_extend_tx(…, p_for, …)`：多「替誰補」，預設替自己。
>   使用者規則：「續時預設各補各的，也可以代付」。
>
> ### 🆕 2026-10-01 增補 ㉕（歸檔 `2026-10-01_包桌續時_POS讀取.sql`）
> **基準：`sql/applied/` 有 296 個 `.sql`**。函式 323 → **324**。驗證 3/3（含配桌場次回 not_private 的負對照），提交後另查線上。
> 🆕 `pos_pkg_state_tx(場次)`：POS 桌工作區讀包桌續時狀態（含會員 id，收款報價要用）。只給登入的人，開頭 `_api_staff_only`。
>
> ### 🆕 2026-10-01 增補 ㉔（歸檔 `2026-10-01_包桌續時_四人名單.sql`）
> **基準：`sql/applied/` 有 295 個 `.sql`**。函式數不變（323）。驗證 4/4，提交後另查線上；行為測試 16/16（多兩格四人名單），回滾後複查乾淨。
> ✏️ `_pkg_time` 多回 `players`：桌上每一位客人各一列（座位、名字、`owed`／`paid`／`daypass`、代付人名字）。
>   使用者要計分板鎖定時「直接顯示 4 位」；`payers`（誰要付幾份）照舊給 POS 收款用。
>
> ### 🆕 2026-10-01 增補 ㉓（歸檔 `2026-10-01_收桌只結算打完的將.sql`）
> **基準：`sql/applied/` 有 294 個 `.sql`**。函式數不變（323）。驗證 4/4，提交後另查線上；
> 行為測試 `sql/checks/2026-10-01_驗收桌只結算打完的將.sql` 4/4（兩格對照也真的有發成就：16 筆、5 筆），回滾後複查乾淨。
> ⚠ 第一版跑失敗（同一支函式分兩步改、中間狀態不完整 ⇒ 42601），整份回滾、線上沒變；修正版改成全部改完才重建一次。
> | | |
> |---|---|
> | ✏️ `_score_settle_tx` | 桌上積分只算打完的將（含咔啦碰）；**打完 1 將就寫名次與桌上積分**，段位分仍要 2 將 ⇒ 只打 1 將的場次「有名次、沒有段位分」（拍板） |
> | ✏️ `settle_session_tx` | 兩段成就只在 `_session_scored()`（有名次）時才發 ⇒ 一將都沒打完就不發「完成一場牌局」這類成就 |
>
> ### 🆕 2026-10-01 增補 ㉒（歸檔 `2026-10-01_包桌續時.sql`）
> **基準：`sql/applied/` 有 293 個 `.sql`**（版控當場數的）。商品 ＋2、函式 316 → **323**（＋7）。驗證 5/5，提交後另查線上；
> 行為測試 `sql/checks/2026-10-01_驗包桌續時.sql` 14/14（回滾後複查：測試平板 0、延長訂單 0、價格原樣）。📄 規則：`docs/02-POS與開桌/包桌續時.md`
> | | |
> |---|---|
> | 🆕 商品 `SVC-TBL-PX05`／`SVC-TBL-PX24` | 包桌延長，價格＝兩檔包桌檯費的差額（目前各 50）。`is_system`、可折扣 |
> | 🆕 觸發器 `trg_products_pkg_tier_sync`／`trg_products_pkg_ext_guard` | 包桌檯費改價時延長價自動跟著變；直接改延長價被擋 |
> | 🆕 `_pkg_time(場次, 帶不帶會員id)` | **唯一一份**包桌計時：起點＝第一將建立時間、到期前 30 分 warn、寬限 15 分、之後 locked；已付清的延長段從 `orders` 算（不另存）。只有後端叫得到 |
> | 🆕 `_pkg_shares(場次)` | 誰要付幾份：付款人＝代付人或自己、入座時暢打免收的不算、已離座不算 |
> | 🆕 `pos_pkg_quote_tx(場次, 付款人)`／`pos_pkg_extend_tx(…, 付款)` | POS 報價與收款；份數後端算，金額走 `_cart_pricing`，收款走 `pos_addon_checkout_tx`。只給登入的人，開頭 `_api_staff_only` |
> | ✏️ `tbl_submit_hand_tx`／`tbl_start_round_tx` | locked 時回 `pkg_locked`（後端擋，不只是畫面） |
> | ✏️ `tbl_state_tx` | 多回 `pkg`（不含會員 id） |
> | ✏️ `list_tables_tx` | 每張桌多回 `pkg_phase` |
>
> ### 🆕 2026-10-01 增補 ㉑（歸檔 `2026-10-01_優惠券適用範圍改成規則表.sql`）
> **基準：`sql/applied/` 有 292 個 `.sql`**（當場數的：版控 291 ＋ 這一份）。⚠ 增補 ⑳／⑲ 寫的 293／292 是多算的，以這一次為準。
> 資料表 ＋1、函式 313 → **316**。驗證 ①–⑥ 全綠，提交後另查線上；行為測試 `sql/checks/2026-10-01_驗優惠券適用範圍規則表.sql`：舊的三種範圍新舊 120/120、新範圍 8/8、報價＝實收 ⓒ 綠。
> | | |
> |---|---|
> | 🆕 `coupon_scopes(coupon_id, scope_type, scope_value)` | 券的適用範圍規則，一張券可多列；**沒有任何一列＝全品項**。`scope_type` ∈ `revenue_type`／`subcategory`／`product`。觸發器 `trg_coupon_scopes_check` 驗值存在於主檔。既有 5 張券已搬進來 |
> | 🆕 `_coupon_scope_label(券)` | 給人看的那一句：「全品項」「限檯費」「限飲料、甜點」「限 拿鐵」。只有後端叫得到 |
> | 🆕 `trg_coupons_applies_to_frozen` | **寫入 `coupons.applies_to` 會被擋**（舊欄位凍結，只讀不寫；contract 之後整欄拿掉） |
> | ✏️ `_cart_pricing` | 券改成逐品項判斷適用；指定商品免費券只從那個商品扣 |
> | ✏️ `pos_member_detail_tx`／`get_wallet_tx` | 每張券多回 `scope_label`。POS 兩處顯示已改讀它（`migi-pos` 2bbc5f4） |
> ⏳ contract：`coupons.applies_to` 與 `coupons_applies_to_check` 還在。四個前端已經沒有任何一處讀它（10-01 掃過），拿掉前再查一次後端函式有沒有人讀。
>
> ### 🆕 2026-10-01 增補 ⑳（歸檔 `2026-10-01_結帳報價共用核心.sql`）
> **基準：`sql/applied/` 有 293 個 `.sql`**。函式 310 → **313**。驗證 5/5，提交後另查線上；行為測試 `sql/checks/2026-10-01_驗結帳報價共用核心.sql`：
> 結帳新舊 96/96（成功與失敗各 48）、報價＝實收 96/96、入座新舊 7/7（4 案真的入座）、入座報價＝實收 7/7。
> | | |
> |---|---|
> | 🆕 `_cart_pricing(org, 會員, 品項, 券)` | **全系統唯一一份計價**：小計、三個桶、券折抵、等級只折檯費、應付。純計算不寫入。只有後端叫得到 |
> | 🆕 `_join_plan(場次, 會員, 入座方式, 代付, 品項)` | 入座前的全部檢查 ＋ 檯費那一行（份數、暢打、代付）。只有後端叫得到 |
> | 🆕 `pos_quote_tx(場次, 會員, 入座方式, 代付, 品項, 券)` | POS 結帳頁的報價。模式由後端判斷（quick／join／addon），錯誤回 `{ok:false, message}`。只給登入的人，開頭 `_api_staff_only` |
> | ✏️ `checkout_tx` | 金額改叫 `_cart_pricing`（先鎖券再算）；簽名、授權、回傳欄位都不變 |
> | ✏️ `join_session_tx` | 檢查與檯費改叫 `_join_plan`；簽名、授權、回傳欄位都不變 |
> ⚠ 唯一的行為改變：兩張以上的券依「店員選的順序」套用（在此之前查詢沒有排序）。
>
> ### 🆕 2026-10-01 增補 ⑲（歸檔 `2026-10-01_報表會員檢視表補最高段位.sql`）
> **基準：`sql/applied/` 有 292 個 `.sql`**。函式數不變（310）。驗證 3/3，提交後另查線上。
> ✏️ `v_real_members` 補上 `best_rank_tier`（09-30 新增的欄位沒跟進報表檢視表，錯誤儀表 ⑫ 抓到）；前端仍然讀不到。
>
> ### 🆕 2026-10-01 增補 ⑱（歸檔 `2026-09-30_賽季自動結算與賽季成就.sql`）
> **基準：`sql/applied/` 有 291 個 `.sql`**。資料表 ＋1、函式 308 → **310**。驗證 8/8，提交後另查線上；行為測試 9/9（`sql/checks/2026-09-30_驗賽季結算與賽季成就.sql`，含全勤負對照，回滾後複查乾淨）；排程 10-01 00:10 首跑成功。
> | | |
> |---|---|
> | 🆕 `season_start_ratings` | 每一季開始時每個人的段位分（org、season、member 為鍵）。結算上一季、降完階的那一刻寫入。RLS 開、0 policy、前端讀不到 |
> | 🆕 `sweep_season_close_tx()` | 找「已結束、還沒結算」的賽季 → `reset_season_ratings_tx` → 存下一季起點 → 發賽季成就。每一季各自包起來，失敗寫 `season_close_error`。只有 postgres |
> | 🆕 `_ach_season_close_events(org, season)` | 結算後發：前百、前十、雀神、二度稱王、賽季進步、賽季全勤、整季不降階（本季至少 10 場）。前端叫不到 |
> | 🆕 pg_cron `season-close` | `*/10 * * * *`。**在此之前沒有任何東西會觸發賽季結算** |
> | ✏️ `_ach_session_events` | 多判「賽季首戰」（本季以前打過、這是本季第一場） |
> | ✏️ 成就 | 賽季榮耀 7 枚上架（名人堂不建）、`rank_12` 上架；`rank_06` 改公開；`rank_16` 搬成彩蛋 `easter_13` |
> ⚠ 錯誤儀表 ⑲ 盯「結束超過 1 小時還沒結算／結算失敗／排程不見」。
>
> ### 🆕 2026-09-30 增補 ⑰（歸檔 `2026-09-30_起始積分後台與追加積分紀錄.sql`）
> **基準：`sql/applied/` 有 290 個 `.sql`**。函式 306 → **308**。驗證 4/4，提交後另查線上；行為測試 11/11（`sql/checks/2026-09-30_驗起始積分後台與追加積分紀錄.sql`，回滾後複查乾淨）。
> | | |
> |---|---|
> | 🆕 `admin_list_stake_levels_tx()` | 管理後台「積分級距」頁：全部級距（含停用）＋ 每個級距現在有幾桌在打（`open_tables`）。`can('stake.write')`，只給 authenticated |
> | 🆕 `admin_set_stake_start_points_tx(id, points)` | 只改 `stake_levels.start_points`（1–9,999,999），`updated_by` 取自 `current_staff()`。名稱／底／台／純娛樂不開放。只給 authenticated |
> | ✏️ `tbl_state_tx` | 多回 `bust_log`（追加 added／不追加 ended，新的在前；將／風圈／局號取自造成爆卡的那一局）。**另開一個鍵，不混進 `log`**（舊版平板會畫壞） |
> ⚠ 起始積分是即時讀的（`_tbl_balances`、`tbl_state_tx`）⇒ 改了之後，正在打的桌每個人的積分會立刻跟著變。
>
> ### 🆕 2026-09-30 增補 ⑯（歸檔 `2026-09-30_爆卡與追加積分.sql`）
> **基準：`sql/applied/` 有 289 個 `.sql`**。資料表 ＋1、函式 302 → **306**。驗證 7/7、行為測試 11/11（`sql/checks/2026-09-30_驗爆卡與追加積分.sql`）。
> | | |
> |---|---|
> | 🆕 `session_busts` | 一列＝一次爆卡：`seat`／`hand_id`／`by_seat`（胡的人）／`decision` pending·added·ended·voided／`added_points`。RLS 開、0 policy |
> | 🆕 `_tbl_balances(session)` | 每個座位剩多少 ＝ 起始 ＋ 追加 ＋ 已生效得失。前端叫不到 |
> | 🆕 `trg_hands_bust_clamp` | `hands` BEFORE INSERT：爆卡中不准送；金額夾到付的人剩的（一個收款人拿實付合計；包牌照比例分） |
> | 🆕 `trg_hands_bust_detect` | `hands` AFTER UPDATE OF status：生效時誰歸零就記 pending；撤銷就 voided |
> | 🆕 `tbl_bust_decide_tx(token, amount)` | 爆卡的人決定：> 0 追加；0 不追加 ⇒ 這一將標成打完並結算成績（約定 2 將以上）。anon ＋ authenticated |
> | ✏️ `tbl_state_tx` | 多回 `extras`、`bust`、`session.ended_reason`／`session.bust_seat` |
> | ✏️ `_ach_session_events` ＋ 成就 | 「爆卡」`game_25`、「讓對手爆卡」`game_26` 接上並上架（純娛樂不算） |

> ### 🆕 2026-09-30 增補 ⑮（歸檔 `2026-09-30_成就第2批_牌局局勢段位.sql`）
> **基準：`sql/applied/` 有 288 個 `.sql`**。函式 300 → **302**。驗證 9/9，提交後另查線上。
> | | |
> |---|---|
> | 🆕 成就 53 枚 | 牌局 `game_01–27`／局勢轉折 `swing_01–09`／段位 `rank_01–17`，上架 50。**先不上架**：`game_25/26`（爆卡，等門檻）、`rank_12`（整季不降階，跟賽季區同批）。`game_01/02` 是累積型（各 4 級） |
> | 🆕 `_ach_session_events(session)` | 收桌時判定牌局／局勢轉折／同桌對象／單場段位分；**純娛樂（final_score null）不算積分類與局勢類**。前端叫不到 |
> | 🆕 `trg_members_rank_events` | `members` AFTER UPDATE OF rank：同階升級、跨階（中間每一階都算）、段位分 300／600／900、回到巔峰 |
> | ✏️ `settle_session_tx` | 原本的成就事件之後呼叫 `_ach_session_events`；失敗不回滾收桌，**寫 `ach_error` 埋點** |
> | ✏️ `apply_session_rounds_tx` | 低段降階保護真的夾住時發 `rank_protected`（保級成功） |

> ### 🆕 2026-09-30 增補 ⑭（歸檔 `2026-09-30_段位熊頭像永久解鎖.sql`）
> **基準：`sql/applied/` 有 287 個 `.sql`**。函式 297 → **300**（297 ＋ 3 支新增）。驗證 9/9，提交後另查線上。
> | | |
> |---|---|
> | 🆕 `members.best_rank_tier` | 曾經到過的最高段位（FK → `rank_tiers.code`），**只升不降**。回填：目前段位／歷來 `rating_after`／賽季快照取最高 |
> | 🆕 `trg_members_best_rank` | `members` 的 BEFORE INSERT／UPDATE OF rank：段位每次變動就維護最高段位（每場結算、換季降階、補名次全部涵蓋） |
> | 🆕 `_rank_tier_of(rank)` | 「銀牌熊 III」→ `silver`，唯一一份對照。前端叫不到 |
> | 🆕 `_member_bear_unlocks(member)` | 解鎖了哪幾隻段位熊：最高段位以下全部（至少銅牌）＋ 當過賽季冠軍就有 `quegod`。前端叫不到 |
> | ✏️ `get_my_avatar_tx` | 多回 `unlocked_bears`；**身分只認 JWT**（原本沒登入時退回前端送的 id）。收回 anon／PUBLIC |
> | ✏️ `set_avatar_tx` | 選段位熊或雀神熊時要已解鎖，否則回 `bear_locked`；其他造型鍵照舊不擋。收回 anon／PUBLIC |

> ### 🆕 2026-09-30 增補 ⑬（歸檔 `2026-09-30_他人個人卡限牌咖.sql`）
> **基準：`sql/applied/` 有 286 個 `.sql`**。函式 294 → **297**。驗證 10/10、行為測試 12/12（`sql/checks/2026-09-30_驗他人個人卡限牌咖.sql`）。
> | | |
> |---|---|
> | 🆕 `get_member_card_tx(p_target)` | 會員 App 他人個人卡唯一的資料來源。公開：頭像／名字／稱號／段位／獲讚／自我介紹。限牌咖（含同團）：`style`／`sched`／`baby_tile`／`together`（同桌紀錄）／`stats`。非牌咖只回 `can_invite`，**不回同桌次數**。封鎖回 `blocked`。只給 authenticated |
> | 🆕 `_member_stats_core(org, member)` | 成績的唯一算法，從 `get_my_stats_tx` 機械抽出（拿掉身分兩行）。前端叫不到 |
> | 🆕 `_pair_history(org, a, b)` | 兩人的同桌場數／上次同桌／常一起打，從 `list_buddies_tx` 抽出。前端叫不到 |
> | ✏️ `get_my_stats_tx` · `list_buddies_tx` | 改成叫上面兩支，回傳不變（行為測試逐字比對過） |
> | ✏️ `members.see_score` | 只剩「牌咖」（預設）／「只有自己」；只管個人卡的成績區塊。`set_my_see_score_tx` 收到「所有人」視同「牌咖」 |
> | ✏️ `get_season_leaderboard_tx` | 排行榜與名人堂**加回 `id`**（09-04 拿掉的理由 09-20 已不成立，使用者 09-30 拍板） |

> ### 🆕 2026-09-29 增補 ⑫（歸檔 `2026-09-29_牌咖團邀請連結.sql`）
> **基準：`sql/applied/` 有 283 個 `.sql`**。資料表 60 → **61**、函式 292 → **294**。行為測試 9/9。
> | | |
> |---|---|
> | 🆕 `team_invite_links` | 一次性入團連結：`token`（32 位 16 進位，unique）、`expires_at`（預設 7 天）、`used_by`／`used_at`（成對）。RLS 開、0 policy、前端讀不到 |
> | 🆕 `create_team_invite_link_tx(p_team_id)` | 團長／副團長發一條新的；一團同時最多 20 條沒用掉的。只給 authenticated |
> | 🆕 `redeem_team_invite_tx(p_token)` | 憑連結直接入團（身分取自登入）；沒進成不消耗；懸著的邀請／申請一起了結；通知團長。只給 authenticated |
> | 📌 | 第一份照硬規則 2.7（預設全關）寫的 SQL —— 兩支都明確 grant |

> ### 🆕 2026-09-29 增補 ⑪（歸檔 `2026-09-29_延後的7支補身分檢查.sql`）
> **基準：`sql/applied/` 有 282 個 `.sql`**。函式 286 → **292**（6 支內層）。行為測試 8/8（含客人報名湊滿 → 自動帶桌），REST 實測 401。
> | | |
> |---|---|
> | 🆕 `*_core` ×6 | `pos_table_forecast_tx`／`pos_queue_members_tx`／`_try_auto_seat_tx`／`pos_list_queues_tx`／`pos_list_recurring_tx`／`has_daypass_tx` 的**原本程式**，只給 service_role 與內部呼叫 |
> | 🔁 同名外層 ×6 | 改成 plpgsql：先 `_api_staff_only()` 再轉給內層；簽名不變，POS 前端不用改 |
> | 🔁 內部呼叫改接內層 | `pos_seat_queue_tx`、`_finalize_queue_full_tx`、`sweep_auto_seat_tx`、`_try_auto_seat_tx_core` —— 客人報名湊滿與排程不會撞到「限店員」 |
> | 🔒 `_blocked_between` | 前端權限收回（前端根本沒在叫） |
> | ✅ 結構掃描 | 「前端叫得動、收指定人參數、沒有身分檢查」的函式 **0 支** |
> | ⚠ 以後要改這 6 支的邏輯 | **改 `_core` 那支**，外層只負責檢查身分 |

> ### 🆕 2026-09-29 增補 ⑩（歸檔 `2026-09-29_預設權限改成全關.sql`）
> **基準：`sql/applied/` 有 281 個 `.sql`**。物件數量不變（只改預設權限）。
> | | |
> |---|---|
> | 🔒 `pg_default_acl`（postgres × public） | 函式／表／序列**不再預設給 anon、authenticated**；service_role 保留 |
> | 🔒 `pg_default_acl`（postgres × 全域 × 函式） | 新增一列，只有 postgres —— 收掉 Postgres 內建「新函式給 PUBLIC」 |
> | ⚪ supabase_admin 那一組、storage schema | 刻意不動（Supabase 自己用的身分／schema） |
> | 📌 以後 | 給前端叫的新 RPC 要明確 `grant execute … to authenticated`（硬規則 2.7）；錯誤儀表 ⑰⑱ 盯著 |

> ### 🆕 2026-09-29 增補 ⑨（歸檔 `2026-09-29_補上函式的身分檢查.sql`）
> **基準：`sql/applied/` 有 280 個 `.sql`**。函式 285 → **286**（新 `_api_staff_only`），其餘數量不變。行為測試 14/14，REST 實測過。
> | | |
> |---|---|
> | 🆕 `_api_staff_only()` | 從 API 進來（有 `request.jwt.claims` 或 `request.method`）又不是店員 ⇒ 42501。排程與 SQL Editor 沒有 API 身分 ⇒ 放行。前端叫不到 |
> | 🔁 15 支「只認本人」 | 通知／未讀／已讀、最近同桌、報名與開房、牌咖邀請與回覆與移除、封鎖與解封、按讚、約桌邀請與回覆、我的配桌 —— 身分一律 `current_member_id()`，沒登入 28000 |
> | 🔁 3 支「本人或店員」 | `leave_match_queue_tx`／`list_buddies_tx`／`list_blocks_tx` |
> | 🔁 2 支「清單公開、身分選填」 | `list_match_queues_tx`／`list_match_queues_by_city_tx` |
> | 🔁 `update_play_at_tx` | 只有開房的人或店員能改（原本任何人都能改任何房） |
> | 🔁 15 支「限店員」 | POS 的讀寫函式、`calc_session_fee_tx`、`cleanup_empty_sessions_tx`、`sweep_auto_seat_tx`、`list_tables_tx`、`get_session_tx` 等 |
> | 🔒 15 支前端完全叫不到 | `list_members_tx`（原本 anon 給 org id 就回全部會員手機）、`dev_*` 兩支、發票三支、`_finalize_queue_full_tx`、`_check_join_conflict`、排程用的幾支等；只給 service_role |
> | 🔒 3 支只收 anon | `get_session_tx`／`list_tables_tx`／`next_doc_no` |
> | ⏳ 延後 | 純 SQL 的 `pos_list_queues_tx`／`pos_list_recurring_tx`；會被報名路徑從內部叫的 `pos_queue_members_tx`／`pos_table_forecast_tx`／`_try_auto_seat_tx`；只回是否的 `_blocked_between`／`has_daypass_tx` |

> ### 🆕 2026-09-29 增補 ⑧（歸檔 `2026-09-29_報表檢視表補欄位並收回前端權限.sql`）
> **基準：`sql/applied/` 有 279 個 `.sql`**。資料表 60、函式 285、檢視表 22 —— 數量不變。
> | | |
> |---|---|
> | 🔁 5 支 `v_real_*` 補欄位 | `table_sessions`＋`score_channel`／`closed_by_staff_id`、`match_queues`＋`credited_staff_id`、`stores`＋`on_duty_staff_id`／`on_duty_since`、`members`＋`hidden_at`、`session_players`＋`device_id`。過濾條件不變 |
> | 🔒 **22 支檢視表收回 anon／authenticated／PUBLIC 的全部權限** | 檢視表用擁有者身分查 ⇒ 繞過 RLS；在此之前任何人拿公開的 anon 金鑰都讀得到（實測 `v_wallet_balance_check` 吐會員餘額）。現在 REST 回 401 `permission denied`。service_role 與 postgres 擁有的 DEFINER 函式不受影響 |
> | ⚠ 新建的檢視表 | Supabase 的 default privileges 會讓它一建立就是 anon 全開 —— 錯誤儀表第 ⑯ 格在盯 |

> ### 🆕 2026-09-29 增補 ⑦（歸檔三份：`打完自動結算成績_收桌記錄是誰按的`／`配桌完成記當班店員`／`配桌玩法拿掉預設值`）
> **基準：`sql/applied/` 有 278 個 `.sql`**（另有 `.ts`／`.py` 各一個，不算）。唯讀 MCP 量過：
> 資料表 60、函式 279 → **285**（新 6 支）、檢視表 22、索引 178、policy 33、CHECK 148、觸發器 52 —— 其餘不變。
> | | |
> |---|---|
> | 🆕 `table_sessions.closed_by_staff_id` | 按收桌的店員（登入身分、只記第一次按的人）。**稽核用，不是獎金歸屬** |
> | 🆕 `stores.on_duty_staff_id`／`on_duty_since` | 這間店現在當班的店員；POS 門市確定或切換時寫、交班登出清掉（只清自己） |
> | 🆕 `match_queues.credited_staff_id` | 配桌完成（waiting → matched）那一刻的當班店員 ＝ **獎金歸屬**；退回 waiting 清掉 |
> | 🆕 `_session_scored(uuid)` | 「這場成績算過了沒」唯一定義 ＝ 有人已有 `finish_rank`。不給前端叫 |
> | 🆕 `pos_set_on_duty_tx(p_store_id)`／`pos_clear_on_duty_tx()` | POS 登記／清除當班；身分從 JWT 取。authenticated 可叫，anon／PUBLIC 不行 |
> | 🆕 觸發器 `trg_session_rounds_auto_score`（after update of status） | 最後一將（`round_no >= planned_rounds`，約定 ≥ 2 將）打完 ⇒ 自動呼叫 `_score_settle_tx`；失敗吞掉，收桌補算 |
> | 🆕 觸發器 `trg_session_rounds_guard`（before insert／update of status） | 成績算完後擋開新一將、擋 finished → playing |
> | 🆕 觸發器 `trg_match_queues_credit`（before update of status） | 湊滿那一刻把 `stores.on_duty_staff_id` 複製到 `credited_staff_id` |
> | 🔁 `_score_settle_tx` | 不再放掉平板（搬到收桌） |
> | 🔁 `settle_session_tx` | 放掉平板、寫 `closed_by_staff_id`；已有名次就不再結算（段位分不重複加） |
> | 🔁 `tbl_state_tx` | 多回 `rating_delta`（座位 → `score_points`），成績算完才有，否則 null |
> | 🔁 `match_queues.game_type` 預設值 | 不合法的 `'16張'` → **`'台麻'`**（CHECK 只收 台麻／美麻） |
> | ⏳ `v_real_table_sessions`（25 欄）／`v_real_match_queues`（23 欄） | **還沒有** `closed_by_staff_id`／`credited_staff_id` —— 做獎金報表之前要補 |

> ### 🆕 2026-09-27 增補 ⑥（歸檔 `2026-09-27_每一將重新定座位.sql`）
> **基準：`sql/applied/` 有 275 個 `.sql`**。量過：資料表 60、函式 279（舊的兩參數版 DROP、新版補回，淨 0）、CHECK 147 → **148**。
> | | |
> |---|---|
> | 🆕 `session_rounds.seat_ring smallint[]` | 這一將的繞桌順序 `[莊家, 下家, 對家, 上家]`（座位號）；**null ＝ 1→2→3→4**（第一將與舊資料）。座位號本身永遠代表那個人，換位子只改這一欄 |
> | 🆕 `session_rounds_seat_ring_chk` | null，或「剛好 4 格且 1～4 都在」（＝一個排列）。⚠ CHECK 裡不能放子查詢，第一版因此被 0A000 擋下 |
> | 🔁 `tbl_start_round_tx(p_token, p_dealer_seat, p_next_seat, p_opposite_seat)` | 改簽名（DROP 重建、anon／authenticated 已補回）。下家／對家要嘛都給、要嘛都不給（`bad_order`）；都不給 ＝ 舊版平板，順序是預設 |
> | 🔁 `_tbl_round_state` | 換莊改照這一將的 `seat_ring` 輪；回傳多一個 `seat_ring` 鍵 |

> ### 🆕 2026-09-26 增補 ⑤（歸檔 `2026-09-26_配桌列表回傳頭像.sql`）
> **基準：`sql/applied/` 有 274 個 `.sql`**。資料表 60、函式 279 —— 不變（只改既有函式）。
> | | |
> |---|---|
> | 🔁 `pos_list_queues_tx` | `members` 每人多回 `avatar_source`／`avatar_photo_path`／`avatar_bear`／`avatar_url`（與 `get_session_tx` 同一組鍵）。在此之前 POS 配桌列表的座位卡一律畫通用小熊 |
> | ⚪ `pos_queue_members_tx` | 刻意不動：結帳頁預帶座位時會再叫 `pos_member_detail_tx` 補齊頭像 |

> ### 🆕 2026-09-25 增補 ④（歸檔 `2026-09-25_停用平板改成總部權限.sql`，含前一份 `自摸一家取消整局作廢.sql`）
> **基準：`sql/applied/` 有 273 個 `.sql`**。量過：資料表 60、函式 279、檢視表 22、索引 178、policy 33、CHECK 147 —— 與增補 ② 相同（兩份都只改既有函式）。
> | | |
> |---|---|
> | 🔁 `tbl_confirm_hand_tx` | **全有或全無**：任何一人取消 ⇒ `status='rejected'`、`score_delta` 歸零、不推進；全部確認才一次寫入 `proposed_delta` |
> | 🔁 `revoke_table_device_tx` | 加 `can('device.write')` ⇒ **只有總部停得掉平板**（原本任何有該店權限的店員都可以）。POS 的平板管理頁同日整頁拿掉 |
> | ⚪ `list_table_devices_tx` | 刻意不動：唯讀，後台那一頁在用 |

> ### 🆕 2026-09-25 增補 ③（歸檔 `2026-09-25_成就徽章搬進Storage.sql`）
> **基準：`sql/applied/` 有 272 個 `.sql`**。資料表 60、函式 279 —— 與增補 ② 相同（這一批沒有新表、沒有新函式）。
> | | |
> |---|---|
> | 🆕 Storage bucket `achievement-badges` | 公開、上限 256 KB、只收 webp／png；**沒有寫入 policy**（只有 Dashboard／service_role 傳得進去） |
> | 🆕 `achievements.badge_path` | 徽章圖在 bucket 裡的路徑（不是完整網址）；null＝沒有圖，前端用 emoji。🔴 改圖換新檔名再改這一欄，不要覆蓋 |
> | 🔁 `get_my_achievements_tx()` | 多回 `badge_path`（遮蔽的成就照樣回，前端本來就畫灰階剪影） |

> ### 🆕 2026-09-25 增補 ②（歸檔 `2026-09-25_會員隱藏帳號.sql` 時量的，量法同 09-23 那段）
> **基準：`sql/applied/` 有 271 個 `.sql`**（最後歸檔的是 `2026-09-25_會員隱藏帳號.sql`）
> ```
> 資料表 60   函式 279   檢視表 22   索引 178   policy 33   CHECK 147
> ```
> 📌 與上一段的差額**全部**是這一批：資料表 +2（`member_hidden`／`member_hide_log`）、
>   函式 +6、索引 +2（兩張新表的主鍵）、CHECK +2（紀錄表的 action／source）。
>
> **這一批的結構變動**（系統**沒有刪除帳號**，只有隱藏 —— 使用者 2026-09-25 拍板）：
> | | |
> |---|---|
> | 🆕 `members.hidden_at` | 有值＝隱藏中：他打不開 App，別人看到問號 |
> | 🔁 `members_avatar_source_chk` | 多一個值 `hidden`（三端前端畫 `/hidden-avatar.svg`） |
> | 🆕 `member_hidden` | 保險箱：隱藏時搬進來的名字／頭像三來源／自介／稱號／打法／作息／寶貝牌，恢復時搬回去。RLS 開、0 policy |
> | 🆕 `member_hide_log` | 隱藏與恢復的紀錄（action／source self·hq／操作者／原因）。RLS 開、0 policy |
> | 🆕 函式 | `hide_my_account_tx()`（本人）、`admin_hide_member_tx`／`admin_unhide_member_tx`／`admin_find_members_tx`（總部，`can('member.hide')`）、兩支 `_core`（只有 owner 叫得動） |
> | 🔁 函式 | `current_member_id()`（跳過隱藏中的人）、`get_member_by_line_tx`（回 `hidden`）、`_season_rank_rows_core`／`get_season_leaderboard_tx`（排名與名人堂濾掉）、`list_buddies_tx`／`list_recent_players_tx`（牌咖與最近同桌濾掉）、`send_buddy_invite_tx`（擋對隱藏會員送邀請） |

> ### 🆕 2026-09-25 增補（歸檔 `2026-09-25_桌邊記分_逐家確認與咔啦碰包牌.sql` 時量的，量法同 09-23 那段）
> **基準：`sql/applied/` 有 268 個 `.sql`**（最後歸檔的是 `2026-09-25_桌邊記分_逐家確認與咔啦碰包牌.sql`）
> ```
> 資料表 58   函式 273   檢視表 22   索引 176   policy 33   CHECK 145
> ```
> ⚠ 函式 256 → 273 不全是這一批：09-23 之後還有別的歸檔。這一批**沒有新增函式**（六支都是 CREATE OR REPLACE）。
>
> **這一批的結構變動**：
> | | |
> |---|---|
> | 🆕 `stake_levels.start_points` | 智慧計分板每人開局的積分（頂部「總積分」），NOT NULL 預設 2000，建立時回填 底 × 20 |
> | 🆕 `hands.proposed_delta` | 送出時提出的每家金額；**`score_delta` 從此是「已生效的」**，每一家確認時才把他那一份搬過去 |
> | 🆕 `hands.cancelled_seats` | 按了取消的座位；全部需要確認的人都取消 ⇒ `status = rejected`（這局不算） |
> | 🔁 `hands.result` | 多兩種：`kala`（咔啦碰：winner＝收的人、deal_in＝付的人）、`bao`（包牌：deal_in＝付的人、winner 空） |
> | 🔁 `uq_hands_confirmed_no` | 排除咔啦碰（它跟當局共用局號） |
> | 🔁 `scoring_patterns` | 三元牌上限 3 → 2、風牌 4 → 3；🆕 `migi`（8 台，`achievement_event = migi_hu`） |
> | 🔁 函式 | `tbl_submit_hand_tx`（咔啦碰／包牌）、`tbl_confirm_hand_tx`（逐家確認）、`_tbl_round_state`（咔啦碰不推進、莊家包牌才下莊）、`tbl_state_tx`（起始積分、整場紀錄 `log`、`avatar_photo_path`）、`_score_settle_tx`（收桌時照已確認的部分收尾；MIGI 成就改看牌型）、`tbl_undo_last_tx`（照時間挑最後一筆） |

> ### 🆕 2026-09-23 增補（歸檔時量的，**連量法一起寫**）
> **基準：`sql/applied/` 有 265 個 `.sql`**（最後歸檔的是 `2026-09-23_電子計分_資料表.sql`）
> ```
> 資料表 58   ← pg_class relkind='r'，schema public
> 函式  256   ← pg_proc prokind='f'
> 檢視表 22   ← pg_class relkind='v'
> 索引  176   ← pg_indexes（含 pkey 與唯一約束產生的索引）
> policy 33   ← pg_policies
> CHECK 144   ← pg_constraint contype='c'
> ```
> ⚠ 下面舊段落的數字用的量法不明（見 2026-09-20 那段），**不要拿來跟這組相減**。
>
> **09-22～23 的結構變動**（下面的正文還沒整合進去）：
> | | |
> |---|---|
> | 🆕 `scoring_patterns` | 計台表主檔，27 項，無 org_id（全台統一） |
> | 🆕 `table_devices` | 桌邊平板，`token_hash` 存 SHA-256 不存明文 |
> | 🆕 `session_rounds` | 一將（`round_no`、`first_dealer_seat`、`status`） |
> | 🆕 `hands` | 一把（`wind` 圈風、`patterns` jsonb、`tai_pattern`、`score_delta` jsonb、`status` 待確認／已確認…） |
> | 🔁 `session_players.seat` | text → **smallint 1–4**（下家鏈序號），＋ `device_id` |
> | 🆕 `table_sessions.score_channel` | 記分板廣播頻道（隨機 32 字元） |
> | 🆕 函式 | `_member_titles`、`get_my_titles_tx`、`_season_rank_rows_core`、`season_rank_rows_display_tx` |
> | 🔁 函式 | `get_my_achievements_tx` 多回 `grants_title`；`set_my_title_tx`／`save_app_state_tx`／`get_my_profile_tx` 改讀 `_member_titles` |
> | 🔴 已知問題 | 22 個檢視表 anon 讀得到且繞過 RLS（另開任務處理） |

> **產生日期：2026-08-28**（前一版是 2026-08-14，已整份取代）
> **最後校對：2026-09-19**
> **基準：`sql/applied/` 有 232 個 `.sql`**（最後歸檔的是
> `2026-09-19_收桌發結算通知與單場詳情.sql`）
> **2026-09-19 重數：資料表 50 ／ 函式 231 ／ 索引 96 ／ policy 29（帶 `can()` 20）**
>
> 🔴 **2026-09-20 這四個數字對不起來，而且我算不回去** ——
> 當天實測 `資料表 54 ／ 函式 240 ／ 索引 163 ／ policy 33（帶 can 21）`。
> 表與函式的差額大致解釋得了（09-19～20 新增了成就系統三張表與七支 RPC），
> **但索引 96 → 163 差太多，那不是一天的工作量** ⇒ 兩邊的量法不同。
> 試過幾種量法都湊不出 96（扣掉 pkey 是 109、只算唯一索引是 89、
> 只算部分索引是 59）。
> ⚠ **刻意不覆蓋那一行** —— 用一個量法不明的數字去蓋掉另一個，
> 只會讓下一個人同樣無法判斷（硬規則 3.5：先懷疑儀器）。
> → **要重數就連「怎麼數的」一起寫進去**，否則這一行只能當作「有變動」的訊號，
> 不能當事實用。
> **🧱 baseline：`sql/_baseline/2026-12-04_完整結構.sql`**（2487 段 DDL、1452 KB，基準 applied 530 份；前一份是 10-05 的）
> ✅ 2026-12-04 產生時與線上逐項對過（錯誤儀表第 ⑥ 段那一套量法，這次條件也加上索引）：
> `表 93　函式 503　索引 153（不含約束帶出的）　policy 33（帶 can() 21）　檢視表 22　觸發器 78　明確授權 anon 99　只靠 PUBLIC 0`
> 📌 10-05 → 12-04：表 +28、函式 +178、索引 +36、policy 不變；明確 anon 89 → 99（全部是計分板裝置憑證與登入方式那幾支，儀表 ⑦ 註解逐支列過）。
> ⚠ 這次 CSV 被整份貼進對話過一次（硬規則 1.65 寫了不要貼）—— 轉檔用的是**下載的檔案**，不是貼上的那份。
>
> （以下是 10-05 那一份的紀錄）
> ✅ 2026-10-05 產生時與線上逐項對過（同一套量法，即錯誤儀表第 ⑥ 段那支）：
> `表 65　函式 325　索引 117（不含約束帶出的）　policy 33　明確授權 anon 89　只靠 PUBLIC 0`
> 📌 09-19 → 10-05：表 +14、函式 +93、policy +4；明確 anon 96 → 89（09-29 預設權限改成全關之後新建的不再自動給 anon，方向是對的）。
>
> （以下是 09-19 那一份的紀錄）
> 🔴 **那份 09-11 的 baseline 過期了八天而沒有人發現** —— 中間新增了
> `teams` / `team_members` / `team_requests` / `bookings` 四張表與 46 支函式。
> 是**錯誤儀表第 ⑥ 段**把它抓出來的（表 46→50、函式 185→229），不是有人記得。
> ⚠ 同時把儀表第 ⑥⑦ 段的期望值一起對上（表 50／函式 231／明確 anon 96）——
> 不改的話那兩格會從今天起永遠紅，而永遠紅的檢查會訓練人忽略整份儀表。
>
> ### 📊 2026-09-14 重新量過的整體數字
> ```
> 資料表 50 　函式 225 　檢視表 22 　RLS policy 29 　CHECK 約束 112 　pg_cron 6
> ```
> ⚠ **這幾個數字是當場查的，不是從上一版抄的**（硬規則 3.56：
> 「數量」這一類的期望值一律當場查出來再寫）。
> 🔴 但**數字對不代表內容沒變** —— 一支函式被改掉、一條 policy 被改鬆，
> 這幾個數字完全不會動。它們只回答「有沒有多／少了東西」。
>
> ### ⏰ pg_cron 六個排程（2026-09-14 查 `cron.job`）
> ```
> auto-seat-matched        */5  * * * *   湊滿的房自動帶桌
> migi_sweep_expired       */5  * * * *   過期的配桌房
> cleanup-empty-sessions   */10 * * * *   空桌回收
> gen-recurring-instances  0 */6 * * *    常態局產生
> daily-wallet-audit       0 21 * * *     錢包稽核（台北 05:00）
> team-leader-handover     0 20 * * *     🆕 團長失聯自動推舉（台北 04:00）
> ```
> ⚠ 時間都是 **UTC**，台北要 +8。最後一個是 2026-09-13 新增的。
>
> ⚠ **這一次是校對不是重新產生**：下面每一節的敘述沒有整份重跑
> `sql/checks/2026-08-28_現況全匯出.sql` 去逐行對照，
> 只把**這一輪改到的東西**（牌咖團那一節）與上面那組數字對過線上。
> 🎯 所以它仍然適用那句話：**要動 schema 一律先
> `pg_get_functiondef` 撈線上版**，這份只當背景。
>
> 🔴 **這個數字在整份文件裡只出現這一次。** 2026-09-07 之前它同時
> 寫在檔頭與「怎麼知道它過期了」那一節，而**兩處漂開過三次**
> （136/150、158/185）—— 而第三次發生時，那一節裡就寫著
> 上一次漂移的檢討與修法「哪天把這一行改成引用檔頭」。
> **沒有人做那個修法，所以它又發生了一次。**
> 🎯 同一個數字寫兩個地方，就是同一族的病（`--gray-4` 一值兩用、
> `paid_count` 一名兩義）—— **判準是「這個值改了，哪些東西要跟著動」**。
>
> 🔴 **`pos_list_queues_tx` 2026-09-07 改簽名**（DROP ＋ 重建 ＋ 補 GRANT）：
> `(p_org, p_store, p_before timestamptz default null, p_limit int default 20)`
> · 進行中的房（waiting／matched／seated+開著）**永遠全給，不分頁**
>   —— 被截掉會出現「有一桌在等你結帳但它在第二頁」
> · 已收桌的才分頁，`p_limit` 夾在 1..100，依 `ended_at desc`
> · **時間窗口整個拿掉了**（先前是「只留今天」→「留 7 天」）——
>   配桌是延續的，前兩位可能是上一班找到的、靠下一班完成，
>   任何日／班的邊界都會把同一件事切成兩半
> ⚠ 前端只用 `p_limit`（成長式 20→40→60）；`p_before` 留給日後
>   migi-admin 的檔案庫（那一頁不輪詢，游標分頁才對）。**今天沒有呼叫點。**
>
> 🆕 **`session_players.final_score`**（2026-09-06 新增，integer nullable）
> ＝ 這一場的**桌上積分**，四家相加為 0。
> · `null` = 這桌不計積分（`stake_levels.is_hygiene`，純娛樂）或還沒資料
>   🔴 **null 不是 0** —— 0 是「打平」，塞給純娛樂的桌會變成
>     「純娛樂 · 第 1 名 · +1200」這種自相矛盾的畫面
>
> ### 🔴 而「純娛樂 ⇒ null」這條 2026-09-20 起**有到期日了**
> 那一列的底台從 `0/0` 改成 **`30/10`**（`is_hygiene` 維持 `true`）——
> 今天不受影響（`placeholder_ranks_tx` 看的是 `is_hygiene`，先短路成 null），
> **但記分板上線那天它會算得出真的分數**。
> ⚠ 屆時 `get_my_stats_tx:76,104` 的 `final_score is not null`
>   **會靜默把純娛樂算進勝率與連勝**，而 `:62` 那句註解會變成謊話。
>   ⇒ 那一批要把總計那兩行換成 `not hygiene`（各級距那段本來就是看旗標）。
> 📄 `docs/02-POS與開桌/桌邊記分板設計.md` §4
> · ⚠ 與 `score_points` 不同：**那一欄裝的是段位分**（M4 正名 `rating_delta`）
> · 欄位名沿用 M4 設計稿（`game_players.final_score` 是**一將**的，
>   這裡是**一場**的 —— 同概念不同粒度，由表名區分）
> ✅ `get_my_games_tx` 已回傳它（玩家陣列 **13 個鍵**），
>   牌局詳情顯示成「積分 +120 ／ 段位分 +60」。
> ⏳ **勝率／最長連勝／單場最多積分／積分走勢還沒接** —— 那是聚合，
>   要另外算（`final_score > 0` 的比例、最長連續正值⋯）。
>
> 🔴 **`apply_session_rounds_tx` 的兩個語意 2026-09-06 都改了**：
> · `finish_rank` = **最後一將**的名次（不再是段位分加總的排名）
>   ⇒ 同分那條「由 `member_id` 字典序決定」的隱形規則整條消失
> · `score_points` = 每一將**實際變動**的加總（夾過降階保護之後）
>   ⇒ 卡在階級下限的人墊底時記 0 而不是 −20，
>     不會再出現「段位分 −10 但走勢圖 +30」那種同頁矛盾
> ⏳ M4 接上桌上分數後 `finish_rank` 改依桌上總分排、同分比座位
>
> ⏳ **2026-09-06 新增 `placeholder_ranks_tx`**：電子計分之前，
> `settle_session_tx` 收桌時給一份**隨機名次**並走真的
> `apply_session_rounds_tx`（段位分、定位賽、降階保護全部照真規則）。
> 🔴 **只在 `orgs.live_from` 還沒到時作用** —— 上線那天自動停止，
> 不需要有人記得移除。`anon` / `PUBLIC` 都收掉了，只有內部呼叫得動。
>
> 🎉 **2026-09-06：配桌整條路第一次從頭跑完** ——
> 湊滿 → 自動配桌 → 佔桌 → POS 收四份檯費（100/100/90/95 = 385，
> 等級折扣只折檯費那條規則同時被驗到）→ **開打 12:14 → 收桌 12:59**。
> ✅ `activate_session_tx` 與 `settle_session_tx` 也都走過真的資料了。
>
> 🔴 那一天在配桌線上一共修了 **11 個 bug，沒有一個會報錯**。
> 除了下面列的七個，還有：
> · `create_match_queue_tx` 對 `play_at` **完全沒有驗證**（可以開一個
>   開打時間在過去的房），且 `expires_at` 不看 `play_at`
> · 🔴 **冪等鍵撞到已作廢的場次** ⇒ 一個房只要被取消開桌一次，
>   就**永遠配不到新的桌**，而畫面上寫著「已成桌」
>   （`uq_sessions_idem` 是 UNIQUE，所以修法只能在產生鑰匙的地方）
> · 取消之後的房回到 `waiting` 而 `sweep_auto_seat_tx` **只掃 `matched`**
>   ⇒ 滿的房再也不會被配桌
> · 空桌回收用「桌建立 + 30 分」而不是「最晚開打 + 30 分」
>   ⇒ 一張 11:45 才配到、局是 11:30 的桌被佔到 12:20
>
> ✅ 同日新增：`match_queues.auto_seat`（自動配桌只做一次，取消後改手動）
> 與 **`pos_move_session_tx`（換桌）** —— 系統裡原本完全沒有換桌這個東西。
> `pos_list_queues_tx` 同日補回 `auto_seat`（**23 個鍵**），
> POS 才畫得出「這房要手動配桌」。
>
> ⚠ **兩支配桌 RPC 都不回 `table_label`**（`pos_seat_queue_tx` 回
> `ok / already / reason / session_id / members`，`_try_auto_seat_tx`
> 直接往上丟）—— 前端寫「已帶到 ${r.table_label}」會印出 `undefined`。
> `no_free_table` 那一條**有** `next_free_table` / `next_free_at`。
>
> ✅ **2026-09-06：自動配桌整條路第一次跑通**（`open_method='auto'` 在
> 這之前是 0 次）。四個測試帳號報名同一房 → `_finalize_queue_full_tx`
> → `sweep_auto_seat_tx` → A3 桌被佔住、`activated_at` null（預留中）。
> 🔴 同一次抓到**四個只有真的跑一次才會發現的 bug**，都已修：
> · `get_my_active_queue_tx` 沒有 `seated` ⇒ 成桌後會員 App 的房間消失
> · `pos_list_queues_tx` 的 seated 只活 10 分鐘 ⇒ 檯費沒收卡片就不見
> · 同一支不放行 `matched` ⇒ POS 的「已滿 · 沒有空桌」永遠不會顯示
> · 🔴 **`cleanup_empty_sessions_tx(30)` 會把配桌預留的桌清掉** ——
>   自動配桌是「湊滿就佔桌」（可能空等兩小時），而配桌佔的桌
>   在客人到店結帳前 `session_players` 永遠是 0
>   ⇒ **每一張自動配到的桌都必定在 30 分鐘後被作廢，一次都成功不了**。
>   實測 A3：00:25:37 建立 → 01:00:00 被排程作廢（沒有操作者）。
>   ✅ 改成保留到 `play_at + 寬限`，回傳多一個 `held_for_queue` 讓保護看得見。
> ⚠ 四個都**不會報錯**，只是東西不見或不出現。
>
> ✅ **第五個也修了**：桌被作廢時配桌房**不會被還原** ——
> 房永遠停在 `seated`、桌沒了，客人的配桌畫面無聲消失。
> 🎯 用**觸發器**（`trg_session_voided_release_queue`）不改函式，因為
> 桌會變 `voided` 有兩條路（店員按取消／排程回收），改函式會漏掉第三條。
> 兩種結局由「開打時間過了沒」決定：還沒到 → 房回 `waiting` ＋ 通知；
> 過了寬限 → `expired` ＋ 標離開（比照 `sweep_expired_queues_tx`）。
> ⚠ **寬限必須與 `cleanup_empty_sessions_tx` 一致（30 分）** ——
> 不一致會變成「排程收桌 → 觸發器放回 waiting → 又配一張桌 → 又被收」的無限循環。
> ⚠ 回 `waiting` 時**要延長 `expires_at`**，否則 `sweep_expired_queues_tx`
> （每 5 分鐘）下一輪就把它判流局，客人回到排隊三分鐘又被踢掉。
>
> ✅ **第六個（使用者發現）**：`_check_join_conflict` 只掃 `waiting`／`matched`
> ⇒ **成桌之後還能再開一桌**，而那支的規則本身寫著「同時只能參加一場」。
> ⚠ **不能只是把 `seated` 加進去** —— 它是終點狀態，打完收桌之後房仍然是
> `seated`，無條件擋會讓**打過一場的人從此永遠報不了名**。
> ✅ 綁「那張桌還開著」（`migi_seat_is_live()`），與另外兩支同一個界線。
> 📌 順帶補了原本漏掉的 `q.org_id = p_org_id` —— 舊版完全沒有比對 org。
>
> ✅ **第七個**：`get_my_active_queue_tx` 是 `order by joined_at desc`
> ⇒ 一個人在兩個房時**必定顯示後加入的那個**，也就是**沒有桌的那個**
> —— 客人已經被配到 A3 了，畫面卻寫「還差 2 位」。
> 改成「**活著的房優先**」（seated › matched › waiting）。
> 🎯 **修守衛不會修好已經產生的資料** —— 同一份還做了兩件一次性清理：
> 釋放孤兒房（觸發器只對今後的作廢生效）、清掉重複的房籍
> （`leave_reason='switched'`，CHECK 本來就允許的值）。
>
> 🎯 **「seated 且桌還開著」這個述詞現在出現在三支函式裡**，
> 只有 `_check_join_conflict` 改用了 `migi_seat_is_live()`；
> `get_my_active_queue_tx`（EXISTS 形）與 `pos_list_queues_tx`（已 join `ts`）
> 還是各寫一份 —— **下次動那兩支時一起換掉**。
> ⏳ `sql/pending/` 有 **1 份，而且刻意跑不動**：
> `2026-09-05_測試世界與正式世界分開.sql`（第 ⓪ 段要求「至少一間正式門市」，
> 今天 7 間全是 `is_test` ⇒ 上線當天標好真門市之後才跑）
>
> ✅ **2026-09-05：測試01～04 拿到合成的 `line_user_id`**（`TEST-01`…`TEST-04`）
> ＋ 可用密碼登入的 auth user ⇒ **不需要 LINE 帳號也能測多人社交**。
> 🎯 那不是 JWT 旁路（硬規則 5.7）—— 它們走的是跟真客人**完全一樣**的
> `app_metadata.line_user_id → migi_jwt_line_id() → current_member_id()`，
> 產品碼零改動，認證由 Supabase Auth 的密碼負責。
> 📄 怎麼登入：`docs/09-環境流程/用測試帳號登入會員App.md`
>
> 📌 **2026-09-05 歸檔的兩份（待辦 14）只改函式內容、不動結構** ——
> 實測 `函式 169 · 資料表 46 · 檢視表 22 · RLS policy 29` 與上一版**完全相同**，
> 所以本檔其餘內容不受影響（硬規則 1.6 的重跑匯出這次沒有東西會變）。
> 🔴 **但那 21 支會員 RPC 現在是「相容模式」，洞是開著的**：
> `p_member_id := coalesce(current_member_id(), p_member_id)`
> ⇒ 有 session 的走 JWT，沒有的仍然採信前端送的 id。
> 待辦 14 的收尾就是把那個 `coalesce` 拿掉，而那要等
> **每一條進入 App 的路都被實測過拿得到 session**（上次就是沒驗這一步才炸的）。
>
> 🔴 **2026-09-03 更正一個會讓人誤判的寫法**：上一版寫「148 個檔案」而且
> 說「依檔名排序最後一個是 `門市真實資料.sql`」，**兩個都會誤導**：
> · 148 是**全部檔案**（含 `M1_儲值EdgeFunction.ts` / `M1_計費邏輯測試.py`），
>   而人比對時多半只會數 `*.sql` —— 兩邊差 2，看起來像過期但其實沒有
> · 「依檔名排序最後一個」**取決於排序規則**（PowerShell 的中文排序與
>   git／VS Code 不同），同一個資料夾會得到不同答案
> → 從現在起記 **`.sql` 的數量**，並直接寫**最後歸檔的檔名**（那個沒有歧義）。
>

> ✅ **2026-09-01：`players` 一個 key 兩種形狀已全部收完**（待辦 35）。
> `list_tables_tx` 與 `list_match_queues_tx` 只回 **`player_count`**（數字）；
> `get_my_games_tx` 與 `get_my_active_queue_tx` 的 `players` 是**陣列**，不變。
> ⚠ `pos_add_queue_member_tx` 的 `players` 仍在（一次性操作結果，刻意不動）。
> 🎯 **要回「有哪些人」請叫 `player_names`，不要再用 `players`。**
> ### 🔴 2026-09-09：消費明細拆成會員與店員兩支（待辦 14 的 ①②③a）
> ```
> _member_orders_core(member, limit, before)   ← 查詢本體「搬」過去，不是抄
>   ├─ get_my_orders_tx      會員：coalesce(current_member_id(), p_member_id)
>   └─ pos_member_orders_tx  店員：can('member.lookup') ＋ 同 org
> ```
> 🔴 **為什麼非拆不可**：POS 是「**店員查客人**」，而店員本人也是會員
> ⇒ 若走同一支，`current_member_id()` 會回**他自己**，
> **店員查客人時看到自己的帳，而且不會報錯**。
> ⚠ 也**不可以讓 POS 那支去呼叫 `get_my_orders_tx`** —— 同一個理由。
>
> 🎯 驗證用**筆數**而不是函式自己回報的字串（否則一支「永遠回 jwt 但沒覆寫」
> 的實作也會全綠）：同一組身分、兩支函式、**兩個相反的正確答案**
> ```
> get_my_orders_tx(測試01)      以咖勁凱的 JWT → 回 3 筆（咖勁凱）✅ 覆寫生效
> pos_member_orders_tx(測試01)  同一個身分     → 回 8 筆（測試01）✅ 沒被蓋掉
> ```
>
> **`can()` 同批長出第一個權限碼分岔** —— 在此之前它是一行
> `role in ('hq','owner')`，註解寫著「等真的出現『店長可以但店員不行』的碼再分岔」。
> 🎯 那一刻來了，**只是方向相反**：`member.read` 那一族是總部限定（報表、匯出），
> 而**查客人的餘額與最近消費是前場每天在做的事** ⇒ 新增 **`member.lookup`**
> （任何有 staff 列的人），**不放寬任何既有的碼**。
> ⚠ `can()` 被 **20 條 policy** 呼叫，所以驗證段用負對照盯著既有碼沒被改壞。
>
> **`get_my_orders_tx` 回傳多一個 `id_src`**（`jwt` / `param` / `jwt_override`）——
> 🎯 **那是待辦 14 收尾條件的量測端**：收掉 `anon` 之前要等 `param` 歸零，
> 而在此之前那個數字完全不存在。
> ⚠ 為什麼是回傳一個鍵而不是函式自己埋：它是 **STABLE** ⇒ **函式體裡不能 INSERT**。
> 🔴 `jwt_override` 是順帶換到的：它同時抓得到 **bug**（前端送錯 id）與**攻擊**
> （拿別人的 uuid 來查），而**在此之前那件事完全沒有痕跡**。
> ⏳ **`anon` 還在，收它是第 ③c 步。**
>
> **當下規模（2026-09-09 實測）：函式 183 · anon 明確 108 · PUBLIC 106**
>
> **（以下為 2026-09-08 的數字）當下規模：函式 181 · 資料表 46 · 檢視表 22 · RLS policy 29**
> （帶 `can()` 的 policy 20 · 明確授權 anon 的函式 **108** · **只靠 PUBLIC 的 0**）
>
> 📌 上一版（2026-09-05）是 函式 169 · anon 129 · PUBLIC 124。
>   函式 +12 是後台那三頁（商品 RPC 化 4 支、場次查詢 1 支、會員等級 2 支、
>   升等進度 1 支…）；**anon 129 → 108 是 2026-09-08 四份收斂的結果**，
>   不是漂移（見下面「2026-09-08 的授權收斂」）。
>
> ⚠ **「只靠 PUBLIC 0」不等於「PUBLIC 都收乾淨了」** —— 實際上
> **106 支函式 PUBLIC 仍然有 EXECUTE**，只是它們同時也明確授權給 anon。
> 🔴 所以要真的關掉一支給前端的函式，**兩行都要寫**（硬規則 2.6／2.6b）：
> ```sql
> revoke execute on function f(...) from public;   -- 舊的走這條
> revoke execute on function f(...) from anon;     -- 新建的走這條
> ```
> 只收一邊**不會報錯，也不會有效果** —— 兩個方向我在 2026-08-29 各踩過一次。
>
> 📌 **會員合併（`member_merges` ＋ `merge_members_tx`）當天建了又移除了。**
> 🔴 它一度處在**最糟的狀態**：第一次跑時驗證段炸在第 ③ 格，
> 而 **DO 區塊的 exception handler 把錯誤接住了沒往上拋 ⇒ DDL 照樣提交**
> —— 函式在線上、看起來正常、只驗到第 ② 格（硬規則 7 那個形狀）。
> ⚠ **這個機制值得記住**：`DO $$ ... exception when others ... $$` 裡的
> 驗證段失敗，**不會回滾同一份 SQL 前面的 DDL**。
> ✅ 實作退回 `sql/_設計稿未落地/2026-09-04_會員合併.sql`（要用直接跑）。
> （`public` 沒有任何擴充套件 —— 都在 `extensions`，見下面 btree_gist 那一段）
> ⚠ 這四個數字是**給下一個人比對用的** —— 對不上就是這份文件過期了，
>   而那個檢查**只要一句 SQL，不需要讀完整份文件**。
>
> 🔴 **2026-09-01 踩到一次，記在這裡因為它會再發生**：
> 依這條規則重跑之後，`public` 的函式數從 **157 變成 347**。
> 原因是賽季那份寫了 `create extension if not exists btree_gist;`
> **沒指定 schema** → 進了 `public` → **帶 188 支函式進來**，
> 而且依硬規則 2.6b 的 default privileges，那 188 支**全部明確授權給 anon**。
> ✅ **已搬到 `extensions` 並實測 7/7 通過**（`2026-09-01_btree_gist搬去extensions.sql`），
> 這個專案其他可搬的擴充（pgcrypto／uuid-ossp／pg_stat_statements）本來就在那裡。
> ⚠ **只搬 schema，沒有收那 188 個 anon 授權** —— 它們是 GiST 的型別支援函式，
>   索引掃描時由索引機制自己呼叫，收掉可能讓寫入 `rank_seasons` 失敗
>   **而症狀出現在完全無關的地方**。收益不成比例。
> 📌 **日後 `create extension` 一律寫 `with schema extensions`。**
> 🎯 **這是硬規則 1.6 第一次真的抓到東西** ——
>   而它抓到的不是「文件過期」，是**一個沒有人會發現的授權變動**。
>
> 🔴 **2026-08-30 補記一次漂移**：本文件在此之前**完全沒有 `phone_otps`、
> `members.phone_verified_at`、`otp_*` 那一整批** —— 也就是 08-30 上午的
> 簡訊驗證地基歸檔時**沒有依硬規則 1.6 同步更新**。
> ⚠ 這是這條規則第二次被跳過。**規則本身沒有錯，是執行時沒做。**
>
> 📌 依硬規則 1.6，歷次歸檔已同步更新本文件：
> `p_rounds` 與 `rounds` 欄位預設值、`topup_void_tx` 的 anon 授權、
> `orgs.live_from` 新欄位、`v_real_*` 從 5 個變 12 個、
> `set_my_profile_basics_tx` 與 `migi_norm_phone` 兩支新函式、`members_phone_chk`、
> `register_member_tx` 的暱稱正規化與 `display_name_reserved`、
> **簡訊驗證整批（`phone_otps` ＋ 8 支函式 ＋ `phone_verified_at`）**、
> **段位整批（`rank_tiers` / `rank_points` / `season_champions` ＋ `members.rank` 可為 null
> ＋ `get_my_games_tx` 補 `my_rating_after` / `settled_at`）**、
> **成績整批（`get_my_stats_tx` / `season_standings` / `season_rank_rows_tx`）**、
> **`migi_jwt_uuid` ＋ `can` 兩支新函式 ＋ 三條寫入 policy 收緊（見下面「身分與權限」）**、
> **2026-09-08 後台三頁整批**（商品改走 RPC 的 4 支 `admin_*_product_tx`、
> 場次查詢 `admin_search_sessions_tx`、會員等級 `admin_list_member_tiers_tx` ＋
> `admin_update_member_tier_tx` ＋ `member_tiers` 加 `updated_at` / `updated_by`、
> 升等進度 `member_tier_progress_tx`）、
> **2026-09-08 兩份授權收斂（anon 129 → 114，見「授權地雷」那一節）**。
> 來源：`sql/checks/2026-08-28_現況全匯出.sql`（pg_proc / pg_class / pg_constraint / pg_index / information_schema）

## 怎麼用這份

**它是背景事實的鏡像**：這張表有哪些欄位、這個約束在管什麼、這支函式有沒有授權給 anon。
這類問題直接查這裡，不用再跑一次查詢。

🔴 **但它不取代逐次查證。** 硬規則 3 永遠成立：
**改既有函式一律先 `pg_get_functiondef` 撈線上版**，這份只當背景參考。

## 怎麼知道它過期了（硬規則 1.7）

比對現在 `sql/applied/` 的 `.sql` 數與**檔頭的基準** —— **不同就是過期**。
這個檢查不需要資料庫。

```powershell
(Get-ChildItem "sql\applied" -Filter *.sql).Count
```

✅ **2026-09-07：這裡不再複寫那個數字了。**
🔴 它原本寫在這一行與檔頭**兩個地方**，而兩處漂開過**三次**
（136/150 → 2026-09-04 修 → 158/185 → 2026-09-07 又抓到）。
而第三次被抓到時，**這一段裡就寫著上一次的檢討**，還有修法
「或者哪天把這一行改成引用檔頭」—— 沒有人做，所以它又發生了。
🎯 **教訓不是「要記得同步」**（那已經失敗三次），
是**把重複的那一份刪掉**。同硬規則 1.6／1.7 的形狀：
靠記性的機制會壞，靠結構的不會。

⚠ **但它只能證明「確定過期」，不能證明「還是新的」。**
直接在 Dashboard 手改、沒留檔案的東西抓不到 ——
而那不是假設：`uq_members_line_user` 就是這樣來的（承重牆，`sql/` 裡完全找不到）。

📌 硬規則 1.6：**歸檔 `pending/` → `applied/` 時一併重跑匯出**。
上一版就是因為靠「記得更新」而在兩週內爛掉 —— 它連 `products` 這張表都沒有。

---

## 🔴 授權地雷（2026-08-28 新發現）

硬規則 2.5：**「函式在包裝裡跑得動」不代表「前端叫得動」** ——
權限是在**呼叫點**檢查的，而在 DEFINER 裡呼叫端的權限根本不會被檢查。

| 函式 | 狀況（2026-09-08 重新查證） | 後果 |
|---|---|---|
| `topup_void_tx` | DEFINER、**anon=🔴 仍在**、**三端 0 個呼叫點** | 2026-08-28 為了「日後做作廢儲值」補的授權，而那個功能到今天還沒做 ⇒ **一支沒人叫卻對外開著的作廢函式**。⏳ 待收 |
| `reverse_txn_tx` | INVOKER、**anon ＋ PUBLIC 都在**、**0 個呼叫點** | 🔴 **沖銷錢包交易**（`p_original_txn_id`）。⏳ 待收 |
| ~~`charge_matched_tx`~~ | ✅ anon=無 PUBLIC=無 | 本來就沒授權給任何人。舊世代收費函式，**死碼候選**（待辦 28） |
| ~~`charge_private_tx`~~ | ✅ 同上 | 同上 |
| ~~`checkout_tx`~~ | ✅ **2026-09-08 收乾淨**（anon／PUBLIC／authenticated 全收，只留 service_role） | 收之前是「有授權但不該被直接呼叫」；實測三端 0 個呼叫點，只被三支 DEFINER 包裝內部叫 |
| ~~`_charge_core`／`charge_fnb_tx`~~ | ✅ **2026-09-08 收乾淨** | 兩支一起收 —— 都是 INVOKER 且外層叫內層，只收一層會變成「外層叫得動、內層失敗」 |

### 🔴 2026-09-08 的授權收斂（anon 129 → 114）

兩份 SQL，起點都是「**這支到底有沒有人在叫**」而不是「它看起來危不危險」。

**① `2026-09-08_收掉三支沒人叫的會員函式.sql`**
`clear_avatar_photo_tx`（刪頭像照片，前端走 Edge Function）／
`set_invoice_pref_tx`（改發票載具統編，**三端都沒有人叫**）／
`member_rank_tx`（只被 3 支 DEFINER 內部呼叫）。三支全收，只留 `service_role`。
🔴 前兩支是真的洞：**知道一個 member uuid 就能刪別人的照片、改別人的發票設定**。
⚠ `social.js:516` 的註解本來就寫著「任何人可以刪掉任何會員的照片」——
  那個洞當時搬去 Edge Function 解決了，**但 RPC 的 anon 授權沒有跟著收**。

**② `2026-09-08_營運函式收掉anon.sql`**
POS 專用的 11 支收 `public` ＋ `anon`，**保留 `authenticated`**。
🎯 **能做的原因是一個過期的理由**：CLAUDE.md 待辦 20 把它們歸類為
「現況的必然 —— POS 用 anon key，收了會當場打壞收銀機」，
而**店員登入 2026-09-04 就做完了** ⇒ 每一支 POS 的 RPC 現在都帶店員 JWT。
✅ 實機端到端驗過（本機 POS ＋ 真實店員 session）：
```
店員 JWT  pos_member_detail_tx 200 ✅   has_daypass_tx 200 ✅
anon      兩支都是 401 · code=42501 permission denied
負對照    list_tables_tx 200 ✅   get_wallet_tx 200 ✅   ← 沒有誤傷
```

### ⚠ 刻意留著 anon 的兩支（不是漏掉）
· **`log_app_event_tx`** —— 三端埋點入口，而 migi-web **在還沒登入時就要發事件**
  （`member_session` 探針**就是在 `no_login` ＝ 沒有 session ＝ anon 那一刻發的**）。
  🔴 收了會讓那些列消失 ⇒ **探針看起來全綠，而那是假的**。一個會說謊的儀器比沒有更糟。
· **`get_my_orders_tx`** —— web（會員看自己）與 POS（店員查客人）都在叫，
  要先解「店員視角 vs 會員視角」才動得了。

### 🔴 掃描條件本身的盲點（2026-09-08 發現）—— 而換了判準之後又多找出 6 支
前兩份用的判準是「**簽名含 `p_member_id` 且 anon 叫得動且沒查 `current_member_id()`**」，
而 **`reverse_txn_tx`（`p_original_txn_id`）與 `topup_void_tx`（`p_topup_id`）
用的不是 member id，所以整批掃描都看不到它們**。
🎯 **金流函式不一定用會員當鍵** —— 沖銷用交易 id、作廢用單號。

✅ **判準換成「函式名裡有沒有動錢／動身分的動詞」**：
```
topup|checkout|charge|refund|reverse|void|grant|revoke|
rebind|merge|claim|settle|adjust|fix_wallet|reconcile
```
⇒ **當場又多找出 4 支**（第四批）：
| 函式 | 前端 | 怎麼收 |
|---|---|---|
| `settle_session_tx` 收桌 | POS ×1 | `public`＋`anon`，留 `authenticated` |
| `void_session_tx` 取消開桌 | POS ×1 | 同上 |
| `void_invoice_tx` 作廢發票 | **0**（發票整條未接、`invoices` 0 筆） | 全收 |
| `calc_topup_bonus_tx` 贈點試算 | **0**（只被 `topup_tx` 等兩支 DEFINER 內部叫） | 全收 |

🔴 前兩支的嚴重程度容易被低估：它們不動錢，但**知道一個 session id
  就能讓店裡正在打的一桌消失**，而店員看到的症狀是「系統自己把桌收了」，
  且查不到是誰（`p_staff_id` 從 `current_staff()` 覆寫，anon 呼叫時是 null）。

📌 **`settle_session_tx` 對找不到的場次是回 `{ok:false, reason:'session_not_found'}`
  不是拋例外** —— 所以驗證段那格印「假 session 居然沒報錯」是設計行為，
  不是異常（同硬規則 4 那一族：業務錯誤回值不 raise）。

### ⚠ 第四批也刻意不動兩類
· **`list_topup_plans_tx`** —— 儲值方案主檔，**會員 App 與 POS 都在讀**，
  而未登入的會員 App 是 anon。收了錢包頁的儲值方案會空掉。
· **`trg_session_voided_release_queue` / `trg_topup_set_no`** ——
  被上面那個正則**誤抓**的觸發器函式（名字裡有 `void` / `topup`）。
  🎯 `returns trigger` 的函式直接呼叫會被 Postgres 自己擋下
    （`trigger functions can only be called as triggers`），**沒有攻擊面**。
  ⚠ 寫在這裡是為了讓下一個人看到清單時不會又去「修」它們。

→ 四批之後 `anon` 明確授權 **129 → 108**，PUBLIC **124 → 106**。

---

## 🔴 身分與權限：`sub` 被當成兩種東西（2026-09-04）

### 地雷本身

`auth.uid()` 的定義是把 JWT 的 `sub` **cast 成 uuid**：
```sql
(nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub')::uuid
```
而系統裡 `sub` **有兩種來源**：

| 路徑 | `sub` 是什麼 |
|---|---|
| 總部（Supabase Auth Email，`admin@migi.tw`） | **uuid** → 比對 `staff.auth_uid` |
| 會員／店員（LINE） | **`U4af49806…`** → 比對 `members.line_user_id` |

🔴 而 `current_org_id()` 的 `coalesce` **第一行就叫 `auth.uid()`**
⇒ `sub` 是 LINE id 時它**不是回 null，是拋錯**：
```
invalid input syntax for type uuid: "U4af4980629abc..."
```
28 條 RLS policy 全部依賴這支函式 ⇒ **發出第一張會員／店員 JWT 的那一刻，
每一次查詢都會炸。**

⚠ **今天不是活著的 bug**：Edge Function `line-login` **沒有發任何 Supabase JWT**
（它在伺服器端驗完 LINE 的 id_token 後直接呼叫 `register_member_tx`）。
→ 這是**地雷不是火災**，它會在待辦 14／20 上線的那一刻引爆。

✅ **2026-09-04 已修**：新增 `migi_jwt_uuid()`（像 uuid 才轉，不像回 null），
`current_org_id()` 與 `current_staff()` 改用它。**語意完全不變，兩條路都在。**
⚠ 用 `CASE` 不是 `AND` —— **Postgres 不保證 `AND` 的求值順序**，
  寫成 `where sub ~ '…' and auth_uid = sub::uuid` 仍然可能先做 cast。
📌 只有那兩支函式用到 `auth.uid()`，**沒有任何 RLS policy 直接用**。

### 29 條 policy 的分布（2026-09-04 全部看過了）

| | 條數 | |
|---|---|---|
| 公開主檔（`using true`） | 4 | `member_tiers`／`product_taxonomy`／`queue_tags`／`topup_plans` —— 本來就該全 org 可讀 |
| **`ALL`（含寫入）→ 總部** | **3** | `products`／`order_items`／`order_payments` |
| **`SELECT` → 總部** | **17** | 個資 5 ＋ 錢 6 ＋ 營運 6（見下表） |
| `SELECT` ＋ org（維持） | 5 | `products`／`stores`／`tables`／`stake_levels`／`orgs` |

⇒ **帶 `can()` 的共 20 條**。錯誤儀表第 ⑥ 段會盯這個數字 ——
🔴 **policy 的「條數」抓不到「條件被改鬆了」**（收緊那 20 條時，
表／函式／索引／policy 四個數字**一個都沒動**）。

### 🔒 46 張表全部開了 RLS，其中 20 張是 **0 policy**

> 🔴 **2026-09-14 重查：現在是 50 張全開、24 張 0 policy。**
> 多出來的四張是後來建的（牌咖團三張 ＋ `bookings`），它們**一建立就是
> 0 policy**，所以下面那份清單少列了它們。
> 🎯 **0 policy 是這個系統裡最安全的狀態**，不是漏掉的意思 ——
> 只有 SECURITY DEFINER 進得去，開了 JWT 之後照樣讀不到。
> ⚠ 下面那張表沒有重新列，因為它是 2026-09-04 逐張看過的**判讀結果**
> 而不是機器產物；要補的是那四張的**決定**，而那個決定就在牌咖團／包桌那兩節。

```
app_events        app_notifications  buddy_invites     doc_counters
invoices          legal_entities     match_queue_players  match_queues
member_app_state  member_blocks      member_likes      phone_otps
rank_points       rank_seasons       rank_sub_levels   rank_tiers
recurring_tables  season_champions   season_standings  wallet_balance_audit
```
🎯 **0 policy 是這個系統裡最安全的狀態**（只有 DEFINER 進得去），
不是「漏掉沒設」的意思。

🔴 **這推翻了 CLAUDE.md 待辦 23.5 的一句話**，它寫：
> 「`app_events` 的 RLS 是 `org_id = current_org_id()`；POS 用 anon 讀不到。
>   ⚠ 待辦 14／20 上線那天這個保護就破。」

**後半段是錯的** —— `app_events` 根本沒有 policy，**開 JWT 之後照樣讀不到**。
📌 也就是「只有總部分析數據的人看得到」這個承諾，
今天是靠**鎖死**達成的，不是靠「沒人有 session」。

### 17 條收緊的讀取，三個權限碼

| 碼 | 表 |
|---|---|
| `member.read` | `members`／`member_availability`／`member_interactions`（**店員備註**）／`mahjong_buddies`／`member_coupons` |
| `finance.read` | `wallets`／`wallet_txns`／`orders`／`order_items`／`order_payments`／`topup_orders` |
| `ops.read` | `table_sessions`／`session_players`／`staff`／`coupons`（**券的定義**）／`pricing_tiers`／`bonus_rules` |

⚠ **今天這三個碼的答案完全一樣**（`can()` 一律看 hq/owner）——
分成三個是因為「店長能看自己店的訂單，但不能看全部會員的手機」
是必然會出現的區分，而到那天**只要改 `can()` 一支**（待辦 29 ①）。

### 維持 org 級的 5 條是決定，不是漏掉

`products` 🔴 **承重**（migi-admin 5 處直接查）；
`stores`／`tables`／`stake_levels` 是店家公開資訊；
`orgs` 的條件是 `id = current_org_id()`，已經是最緊的形狀。

🎯 **收緊幾乎沒有風險，因為 2026-09-04 掃過三個 repo 的 `.from(`：
整個系統只有 `migi-admin/src/lib/products.js` 直接查表**（`products` ×5），
其餘全是 `Array.from` 或 `supabase.storage.from`（Storage 的 policy 在
`storage` schema，與這 29 條無關）。
📌 順帶挖到兩處註解，是硬規則 4 留下的疤：
`migi-web/src/lib/avatar.js:187`「以前是 `supabase.from('members')`，
**而它從來沒有運作過**」、`social.js:375`「兩份都是死的」。

### ⚠ 已知代價（沒有症狀）

收緊之後，新加的直接查表程式碼會**回空陣列而且不報錯**。
而在此之前，**開了 JWT 的會員反而會讓那種寫法「看起來會動」**（因為他有 org）
—— 那更糟：**一個只在某些身分下才會動的查詢。**
→ 通則不變：**三端一律走 DEFINER RPC**（硬規則 4）。

### 三條寫入 policy（2026-09-04 收緊）

```sql
for all to authenticated
using (org_id = current_org_id() and can('product.write'))   -- products
using (org_id = current_org_id() and can('order.write'))     -- order_items / order_payments
```
🔴 **不能直接刪** —— `migi-admin/src/lib/products.js` 有 5 處直接
`.from('products')` 寫入，而 migi-admin 用的是真的 Supabase Auth。
**那條 policy 是承重的**，所以是**限縮角色**不是移除。

⚠ `order_payments` **原本只有那一條 policy**，所以同批**先補了
`order_payments_read_org`（SELECT）** 才收緊寫入 ——
不然會連讀取一起關掉（過度阻擋跟沒擋一樣糟）。
`products`（`products_org`）與 `order_items`（`oi_org`）各自另有 SELECT policy。

### `can()` 為什麼不是 `is_hq()`

待辦 29 ①：**判斷點一律呼叫 `can('動詞.名詞')`，不要比對 role 字串** ——
即使今天的實作就是一行 `role in ('hq','owner')`。
重點是**「權限怎麼決定」與「誰有權限」從第一天就分家**：
日後換成查 `role_permissions` 表時，**所有呼叫點一行都不用改**。
⚠ `authenticated` 的 EXECUTE **必須留著** —— policy 運算式是用**查詢者的身分**
執行的，收掉會讓那三條 policy 拋 permission denied（**不是擋住，是壞掉**）。

---

## 🎯 三個待辦其實已經做完了（文件漂移，2026-08-28 發現）

| 待辦 | CLAUDE.md 寫的 | 實際 |
|---|---|---|
| **5**（配桌） | 「⚠ 現在不要先建 `auto_assign` 欄位」 | 🎯 **`tables.auto_assign` 已存在**（NOT NULL default true），還有 `set_table_auto_assign_tx` |
| **5**（收桌保留給現場） | 「收桌彈窗加一個勾選」 | 🎯 **`settle_session_tx` 已有 `p_keep_for_walkin`** —— 後端做好了，只差前端 |
| **17**（贈點級距主檔） | 「建 `topup_plans` 主檔」 | 🎯 **`topup_plans` 表 ＋ `calc_topup_bonus_tx` ＋ `list_topup_plans_tx` 全都在** —— 只差 `topup_tx` 拿它驗證、POS 前端讀它 |

📌 固定牌局的後端也整套都在：`recurring_tables` 表、`pos_create_recurring_tx`、
`generate_recurring_instances_tx`、`pos_set_recurring_enabled_tx`。

---

## 🔴 `rounds` 的值決定帶不帶得了桌

`pos_seat_queue_tx` 解析 `rounds` 時**只吃「三/3」或「二/2」**，其餘一律回
`rounds_not_supported` —— 而且**只是不帶桌，不報錯**。

後果：房間湊滿 → `status='matched'` → 排程每 5 分鐘試一次 → 每次都失敗 →
**客人以為成桌了，桌永遠不會出現，沒有任何人知道。**

✅ **2026-08-28 已把五個地方的預設值從 `'一將'` 改成 `'2 將'`**
（三支建房函式的 `p_rounds` ＋ 兩張表的欄位預設）。
⚠ **既有的 33 個「一將」房沒有被動到**（全部已 expired/cancelled，不是活的問題）。
⚠ 但值本身**沒有 CHECK 約束** —— 明確傳一個不支援的值仍然存得進去。
  真要根治是讓約束與 `pos_seat_queue_tx` 的判準同源，那是另一個決定。

---

## ⚠️ 最容易踩的坑：`void` 還是 `voided`？

**不同表用不同值，沒有統一。**（`dev_reset_test_data_tx` 曾因此寫錯）

| 表 | 作廢值 | 完整允許值 |
|---|---|---|
| `table_sessions.status` | **`voided`** | open / completed / voided |
| `orders.status` | `void` | open / preparing / **served** / paid / void |
| `topup_orders.status` | `void` | pending / paid / void / refunded |
| `invoices.status` | `void` | pending / issued / void / failed |

**只有 `table_sessions` 用 `voided`，其餘一律 `void`。**

📌 `orders.status` 的 `preparing` / `served` **從來沒被用過**（`checkout_tx` 一律寫 `paid`）——
出餐佇列的狀態機地基已經在了，見 `docs/07-營運商業/首店餐飲籌備.md` 12-9。

---

## 一、欄位

> 讀法：`!` = NOT NULL，`=xxx` = 預設值。

| 表 | 欄位 |
|---|---|
| `app_events` | id! │ org_id! │ member_id │ event! │ props jsonb!={} │ client_ts │ created_at! │ **is_test!=false** │ store_id |
| `app_notifications` | id! │ org_id! │ member_id! │ type! │ payload jsonb!={} │ ref_id │ read_at │ created_at! |
| `bonus_rules` | id! │ org_id! │ store_id │ rule_key! │ amount! │ min_spend │ is_active!=true │ deleted_at │ created_at! │ updated_at! │ created_by │ updated_by |
| `buddy_invites` | id! │ org_id! │ inviter_id! │ invitee_id! │ status!=pending │ responded_at │ created_at! |
| `coupons` | id! │ org_id! │ name! │ kind! │ discount_type! │ discount_value │ applies_to │ valid_days │ valid_until │ is_active!=true │ deleted_at │ created_at! │ updated_at! │ created_by │ updated_by │ min_spend │ max_discount │ **free_product_id** │ cost_bearer!=store |
| `doc_counters` | org_id! │ store_id! │ doc_type! │ doc_date! │ last_no!=0 |
| `invoices` | id! │ org_id! │ entity_id │ store_id │ ref_table! │ ref_id! │ kind!=invoice │ parent_invoice_id │ status!=pending │ invoice_no │ invoice_at │ random_code │ period │ tax_type!='1' │ tax_rate!=0.05 │ sales_amount! │ tax_amount! │ total_amount! │ buyer_type!=B2C │ buyer_tax_id │ buyer_title │ carrier_type │ carrier_no │ donate_code │ donate_org_name │ print_mark!=false │ items jsonb!=[] │ void_at │ void_reason │ provider │ provider_ref │ raw │ idempotency_key │ created_at! │ created_by |
| `legal_entities` | id! │ org_id! │ name! │ tax_id │ kind! │ bank_account jsonb │ is_active!=true │ created_at! │ updated_at! |
| `mahjong_buddies` | id! │ org_id! │ member_id! │ buddy_id! │ **origin!** │ co_play_count!=1 │ **compat_score** │ linked_at! │ deleted_at │ created_at! |
| `match_queue_players` | id! │ org_id! │ queue_id! │ member_id! │ join_source │ joined_at! │ left_at │ leave_reason │ no_show!=false │ leave_detail │ **left_by_staff_id → staff**（2026-09-10：是誰讓他離開的，自己退房是 null）|
| `match_queues` | id! │ org_id! │ store_id! │ stake_level_id! │ game_type!='16張' │ **rounds!='2 將'**（2026-08-28 由 `'一將'` 改，見下）│ seats!=4 │ prefs jsonb!={} │ status!=waiting │ opened_by │ **play_at!** │ **matched_at** │ matched_session_id │ expires_at!=now()+2h │ created_at! │ updated_at! │ source!=member │ tags jsonb!=[] │ recurring_id │ recurring_freq │ flower │ **open_at** |
| `member_app_state` | member_id! │ org_id! │ bear jsonb!={} │ titles jsonb!=[] │ updated_at! |
| `member_availability` | id! │ org_id! │ member_id! │ weekday! │ slot! │ preference!=often │ **source!=stated** │ created_at! │ updated_at! |
| `member_blocks` | id! │ org_id! │ blocker_id! │ blocked_id! │ reason │ created_at! |
| `member_coupons` | id! │ org_id! │ member_id! │ coupon_id! │ status!=active │ granted_at! │ used_at │ used_txn_id │ **expires_at** │ created_at! │ code │ used_order │ discounted_amount │ cost_bearer |
| `member_interactions` | id! │ org_id! │ member_id! │ **staff_id** │ channel!=system │ kind! │ note │ created_at! │ created_by |
| `member_likes` | id! │ org_id! │ liker_id! │ target_id! │ session_id │ created_at! |
| `member_tiers` | **code!**（PK）│ label! │ discount_pct!=0 │ threshold_amount │ sort!=0 │ is_active!=true │ note │ created_at! │ **updated_at** │ **updated_by**<br>⚠ 後兩欄 2026-09-08 新增（後台編輯頁）。在此之前**改折扣完全沒有紀錄**，<br>而那是**不可回溯**的（硬規則 5.6）。<br>🔴 `threshold_amount` 為 **null ＝ 邀請制**（`chef_special`），不是「門檻是 0」。<br>📌 實際值 **0 / 6,000 / 20,000 / null** —— CLAUDE.md 一度記成「暫定 0 / 10,000 / 50,000」，<br>而那個錯的數字被《首店周邊商品規劃》拿去算杯子回本。**「暫定」兩個字讓沒有人回來對過。** |
| `members` | id! │ org_id! │ **line_user_id** │ display_name! │ phone │ home_store_id │ **tier!=bubble_tea** │ gender │ **birthday** │ occupation │ district │ acquisition_source │ avatar_url │ **last_visit_at** │ **visit_count!=0** │ lifecycle!=new │ **primary_staff_id** │ deleted_at │ created_at! │ updated_at! │ created_by │ updated_by │ **tier_override** │ last_app_active_at │ rank!='銅牌熊 I' │ title!='新手上路' │ likes_count!=0 │ **is_test!=false** │ about │ sched │ style jsonb │ see_score!='牌咖' │ baby_tile jsonb │ avatar_source!=bear │ avatar_photo_path │ avatar_photo_at │ avatar_blocked!=false │ avatar_removed_count!=0 │ inv_type!=member │ inv_carrier │ inv_donate_code │ inv_tax_id │ inv_title │ **phone_verified_at** |
| `order_items` | id! │ order_id! │ **product_id!** │ qty!=1 │ created_at! │ org_id! │ name │ unit_price! │ line_total │ **revenue_type!** │ **spec**（2026-09-10）<br>🆕 **`spec`** ＝ 結帳當下的規格快照，跟 `name` / `unit_price` 同一個道理。<br>🔴 **沒有它的話，商品改過份量之後「那一筆賣了幾顆」永遠算不回來** ——<br>而那正是進銷存第一個要問的數字（每項每日份數 × 進貨週期 = 冷凍櫃容量）。<br>⚠ 由 `checkout_tx` **回查主檔蓋章，不採信前端**（同 `unit_price`）。<br>📌 既有的 224 筆全是 null，那是對的：它們成立時這個欄位還不存在。<br><br>🔴 **所以收據上會有兩種列，而那不是 bug**（2026-09-11 量到）：<br>`89 筆`舊快照的 **`name` 裡還帶著「（10 顆／份）」**，而 `spec` 是 null。<br>```<br>舊　水餃（10 顆／份）　×1<br>新　水餃　10 顆／份　×1<br>```<br>⚠ **不可以回填** —— 快照存的是「當時的品名」，改了就是偽造歷史。<br>2026-09-11 那份 SQL 的第 ⑤ 格就是在盯「有沒有人去回填」。<br>📌 兩種列會並存到那 89 筆滾出查詢範圍為止，這是快照的本質不是缺陷。 |
| `order_payments` | id! │ org_id! │ store_id! │ order_id! │ method! │ amount! │ cash_received │ change_given │ ref_no │ staff_id │ created_at! |
| `orders` | id! │ org_id! │ store_id! │ member_id │ table_id │ **session_id** │ status!=open │ **channel!=counter** │ total_points!=0 │ deleted_at │ created_at! │ updated_at! │ **created_by** │ **updated_by** │ order_no │ subtotal!=0 │ coupon_discount!=0 │ tier_discount!=0 │ payable!=0 │ points_used!=0 │ cash_due!=0 │ tier_at_order │ **idempotency_key** │ wallet_txn_id │ paid_at │ entity_id │ is_test!=false │ tier_discount_pct │ txn_no |
| `orgs` | id! │ name! │ plan!=self │ deleted_at │ created_at! │ updated_at! │ created_by │ updated_by │ 🎯 **live_from**（2026-08-28 新增） |
| `phone_otps` | 🆕 2026-08-30。id! │ org_id! │ phone! │ code_hash! │ purpose! │ line_user_id │ attempts!=0 │ sent_at!=now() │ expires_at! │ verified_at │ consumed_at |
| `rank_tiers` | 🆕 2026-08-31 段位區間主檔。code!（PK）│ label! │ min_rating! │ **auto!=true** │ **band!='low'** │ sort! │ note。<br>✅ **2026-09-01 全面改成從 0 起算**：銅 **0**／銀 145／金 325／白金 505／鑽石 685／大師 865。<br>⚠ **銅牌大階寬 145，其餘 180** —— 銅牌的第一小階只要 10 分（見 `rank_sub_levels`）。<br>🔴 `sub_count` **已移除**（2026-09-01）：小階門檻改成資料，它從此沒有人讀，而且會誤導。<br>⚠ **大師熊 `auto=false`** —— 要「本季 ≥20 個不同對手」，**分數再高也只到鑽石熊 I**。<br>🔴 因此 `rank_detail_tx` / `rank_from_rating` **永遠不會回「大師熊」**，只有 `member_rank_tx` 會。<br>⚠ `band` 決定順位點：low（銅銀金）/ mid（白金鑽石）/ top（大師）。<br>⚠ RLS 啟用、**0 條 policy**：只被 DEFINER 函式讀。 |
| `rank_sub_levels` | 🆕 2026-09-01 小階門檻。tier_code!（FK）│ sub!（IV/III/II/I）│ **offset_pts!** │ sort!。PK (tier_code, sub)。20 列（大師熊 0 列）。<br>🔴 **存的是「距離大階下限幾分」不是絕對值** —— `rank_tiers.min_rating` 仍是唯一真相，**兩者不可能對不起來**。<br>銅牌 `0/10/55/100`（間距 10/45/45）；其餘四階 `0/45/90/135`。<br>🎯 **它取代了「區間平均切四段」那個算法** —— 銅牌 145÷4=36 會算成 0/36/72/108，不是 0/10/55/100。<br>🎯 收益當天就兌現：銅牌 III 從 5 改 10 時**一支函式都不用動**。 |
| `rank_points` | 🆕 2026-08-31 順位點主檔。band! │ place!（PK 兩欄）│ points!。**band 沒有 CHECK，只有 PK** ⇒ 加一組是免費的。<br>**16 列**，**分段正和**：low `+30/+15/0/−20`（**+25**）／mid `+30/+10/−10/−30`（0）／top `+30/+5/−20/−40`（**−25**）。<br>✅ **2026-09-01 新增 `placement`（定位賽）`+30/+15/+10/+5`** —— 四組裡唯一**沒有負數**的，那正是它存在的理由。<br>🔴 **只在「人生第一場」套用**，第二場就回到 low（第 4 名扣 20）。<br>⚠ 判準是「有沒有結算過的場次」，**不是 `rating_games = 0`**（那個每季歸零，而且逐將遞增）。 |
| `season_champions` | 🆕 2026-08-31。season! │ org_id! │ member_id │ rating │ awarded_at!。<br>🔴 **降階之前先記冠軍** —— 降完就再也算不出來了（不可回溯）。<br>⚠ 沒有人到大師時 `member_id` 是 **null**（誠實的「本季從缺」）。<br>✅ **2026-09-01 改 PK 為 `(org_id, season)`** —— 原本是 `(season)` 一欄，<br>兩個 org 不可能在同一季各有冠軍，而那張表**明明有 `org_id`**。<br>表當時是空的所以零成本。<br>✅ 同日加外鍵 `(org_id, season) → rank_seasons(org_id, code)`：<br>季別字串從「流程規範」變成**資料庫規則**。 |
| `rank_tiers.min_opponents` | 🆕 2026-09-01。**本季要遇過幾個不同對手才給這個段位**；null = 沒有這個條件。<br>只有 `master` 有值：**50**（2026-09-01 從 20 改成 50）。<br>🔴 **它是資料不是程式碼**：`member_rank_tx` 讀它，`list_rank_tiers_tx` 回傳它，<br>前端三處文案（級距表底下、教學第 5 步 ×2）全部從主檔拿。<br>⚠ 改之前那個數字同時寫在四個地方，而它一天內就改過一次。 |
| `rank_seasons` | 🆕 2026-09-01 賽季起訖。code! │ org_id! │ label! │ starts_at! │ ends_at! │ created_at!。**PK (org_id, code)**。<br>2 列：`2026H2` 2026 秋季賽（07-01 → 2027-01-01）／`2027H1` 2027 春季賽。<br>🔴 **`ends_at` 不含**（半開區間），所以 07-01 結束與 07-01 開始不算重疊。<br>🔴 **`rank_seasons_no_overlap`：`exclude using gist (org_id =, tstzrange &&)`**<br>—— 兩季重疊 = 「現在第幾季」有兩個答案。<br>⚠ 需要 **`btree_gist`**（`org_id WITH =` 要它；gist 原生只認範圍型別）。<br>⚠ RLS 啟用、**0 條 policy**，比照 `rank_tiers`。<br>⚠ **季別名稱與切點是資料不是程式碼** —— 改名／改切點就是一句 UPDATE。 |

> 🆕 **2026-08-31 段位那一批新增的欄位**
> · `members.rating!=0` / `rating_games!=0`
>   ✅ **2026-09-01 預設從 1000 改成 0** —— 起點就是銅牌熊 IV。
>   🎯 **0 分比 1000 分好懂**：沒有人需要解釋「為什麼我一開始有 1000 分」。
>   ⚠ 改的當天全部重設為 0，因為**有段位的 0 人、有名次的 `session_players` 0 列**
>     —— 一場計分的牌局都還沒發生過。電子計分上線後就沒有這個機會了。
> · `session_players.rating_after`（那一場打完幾分）
>   ✅ **2026-08-31 起真的有讀者**：`get_my_games_tx` 回傳它，
>     成績頁的段位走勢圖（`migi-web/src/lib/ranktrend.jsx`）畫的就是這一欄。
>   🔴 **老實記一筆**：建立當天我在檔頭寫「成績頁要畫段位走勢圖就需要它」——
>     **那時候沒有任何人說過要做走勢圖**，我是從對 LOL 的印象推出一個需求，
>     再拿那個需求去合理化一個欄位。那正是「建了沒人讀」，而我一邊引用
>     那條規則一邊犯它。當天使用者問「我們有段位走勢圖嗎？」才發現。
>   📌 它撐得住的理由**不是**「圖需要它」，而是**不可回溯**：
>     不記的話，日後想在牌局紀錄上顯示「那場你還是銀牌熊」永遠做不到。
> 🔴 ~~`members.peak_rating`~~ **同日建了又刪掉**：歸零／降階設計不需要它，
>   而降階保護也不需要（規則是「不掉階」的話，當前分數本身就記著他到過哪一階）。
> 🔴 ~~小級（I–IV）沒有自己的門檻欄位，由區間平均切四段算出來~~
>   → **2026-09-01 改成 `rank_sub_levels`**。那個算法表達不出「銅牌第一階只要 10 分」
>   （145÷4=36），而那一條正是「打完第一場一定升級」的來源。
>   ⚠ 存**位移**不存絕對值，所以沒有第二個真相來源。
> **IV 最低、I 最高**（銅牌 IV **0** ／ III **10** ／ II 55 ／ I 100）。
> ⚠ **分數下限 0**（＝銅牌 IV，最低那一階的 `min_rating`，由 `min(min_rating) where auto` 算出來）。
>
> 🛡 **平時的降階保護（銅／銀／金）夾的是「大階」下限，不是小階：**
> ```
> 金牌熊 I 460 ── 連輸 ──> 440 → 420 → … → 325
>                                            ↑ 金牌熊 IV，卡在這裡
> ```
> ⇒ **會掉分、會掉小階、不會掉大階。** 銅 0 ／ 銀 145 ／ 金 325 就是各自的地板。
> ⚠ 白金以上**沒有**這個 clamp —— 那條線就是「平時開始會掉」的起點。
> ⚠ 賽季末降 2 大階是**另一種降階**（`reset_season_ratings_tx`），保護不管用。
>   文件曾經把這兩種混成一種，導致平時保護被誤刪過一次。

> 🔴 **`members.phone_verified_at`（2026-08-30 起才真的有人寫）** ——
> 欄位早就在，但在 `otp_consume_tx` 出現之前**掃全庫 0 支函式會寫它**。
> 也就是客人真的驗過簡訊，卻沒有人在他身上蓋章。
> 🎯 而**自助認領的分級完全建立在那個章上面**（未驗過的帳號只有在
> 沒有訂單也沒有餘額時才放行），所以那不是一個裝飾欄位。
>
> ⚠ `phone_otps` **啟用了 RLS 而且刻意 0 條 policy** ——
> 那不是漏掉：它只能被 service_role（Edge Function）碰到，
> 任何前端角色一律讀不到也寫不到。**驗證碼的雜湊沒有任何人需要看見。**

### 🎯 `orgs.live_from` —— 報表的第三層防線

**營運起始時間。`null` = 還沒上線 → 12 個 `v_real_*` 一律回 0 列。**

前兩層（根實體 `is_test`、自己的 `is_test`）**都依賴標記被正確設定**，
而那會壞 —— 2026-08-28 找到兩筆漏網事件（`test_event` 與一筆 `app_error`），
**兩筆都沒有門市也沒有會員，任何關聯都認不出它們是測試**。

🎯 **`coalesce(live_from, 'infinity')` 讓「忘記設」的後果是「報表全空」，
不是「報表錯的」。** 這個專案一再踩的坑（`is_test` 恆為 false、RLS 濾成空陣列、
`|| []` 讓數字通過）全都是「壞掉了但看起來正常」——**這個設計刻意讓失敗吵。**

⚠ **上線那天要做的唯一一件事**：
```sql
update orgs set live_from = '<真實客人開始使用的時間>';
```
🔴 那不是「修 bug 的日期」，是**真實客人開始使用**的時間。

### 12 個 `v_real_*`（報表一律查這些，不要查原表）

```
根實體  v_real_stores          v_real_members
交易    v_real_orders          v_real_order_items     v_real_order_payments
        v_real_topup_orders    v_real_wallet_txns     v_real_invoices
桌      v_real_table_sessions  v_real_session_players
配桌    v_real_match_queues
埋點    v_real_app_events
```

📌 **子表直接引用父表的 view**（`v_real_order_items` → `exists(v_real_orders)`）
—— 規則只定義一次，不可能漂。
⚠ 這些 view **一個授權都沒有** —— 只有 `service_role`／Dashboard 讀得到，
  跟「只有總部分析數據的人看得到」是一致的。
| `pricing_tiers` | id! │ org_id! │ store_id │ mode! │ rule_key! │ min_unit │ max_unit │ points! │ sort_order!=0 │ is_active!=true │ deleted_at │ created_at! │ updated_at! │ created_by │ updated_by |
| `product_taxonomy` | **dimension!** │ **code!**（PK 是兩者）│ label! │ parent_code │ sku_prefix │ sort!=0 │ is_active!=true │ note │ created_at! │ default_revenue_type<br>🆕 **2026-09-10 餐飲底下補到五個子分類**，而它們就是 **POS 結帳頁的商品分頁**：<br>`DRK 飲料 20 · DES 甜點 22 · FRY 炸物 24 · SNK 零嘴 26 · MEAL 主食 28`（數字是 `sort` ＝ 由左到右）。<br>🔴 **`MEAL` 的中文從「餐點」改成「主食」** —— 五類並列之後它會跟上一層的「餐飲」撞名。<br>🔴 **不要為分頁新增 `display_group` 欄位**（《首店餐飲籌備》第 10-1 節的提議已標成不做）：<br>`subcategory` 本來就在回答這件事，再加一個就是「一個事實兩個名字」。<br>🎯 真正會分岔的是**出餐站**（蛋塔歸甜點卻走廚房），那是第三個維度。 |
| `products` | id! │ org_id! │ **sku!** │ name! │ **category!** │ **unit_price!** │ unit_cost │ **is_active!=true** │ deleted_at │ created_at! │ updated_at! │ created_by │ updated_by │ **stock_qty!=0** │ **is_available!=true** │ **revenue_type!** │ **subcategory** │ **tracks_stock!=true** │ **is_system!=false** │ **discountable!=true** │ **spec**（2026-09-10）<br>🆕 **`spec`** ＝ 規格說明（「10 顆／份」），可空，POS 的商品卡與購物車印在品名下面。<br>🔴 它是**說明不是選項**：同一個商品要賣兩種份量（6 個裝／10 個裝）要**開兩個 SKU**，<br>在這一欄塞兩個值只會讓畫面說一件收不到錢的事。檯費那七支就是那種變體。<br>⚠ 沒填就整行不畫，不留空位。<br>📊 **2026-09-10 起共 39 筆**：32 餐飲（《首店餐飲籌備》第 1 節）＋ 7 檯費。<br>🔴 **餐飲 32 筆的 `stock_qty` 與 `unit_cost` 全是 0，那是刻意的** ——<br>會扣 `stock_qty` 的函式**至今 0 支**，填數字只會生出第二個「水餃 50」<br>（賣掉 224 筆從來沒動過，2026-09-10 一併清成 0）。 |
| `queue_tags` | code!（PK）│ label! │ sort_order!=0 │ is_active!=true │ created_at! |
| `recurring_tables` | id! │ org_id! │ store_id! │ weekday │ start_time! │ stake_level_id! │ game_type!='16張' │ **rounds!='2 將'**（同上）│ seats!=4 │ enabled!=true │ note │ created_at! │ frequency!=weekly │ flower │ lead_hours!=24 │ tags jsonb!=[] |
| `session_players` | id! │ org_id! │ session_id! │ member_id! │ join_type!=opener │ status!=playing │ charged_points!=0 │ **joined_at!** │ created_at! │ created_by │ finish_rank │ score_points │ settled_at │ **order_id** │ seat │ **left_at** │ **paid_by** │ **fee_waived_amount!=0** │ **fee_waived_reason** |
| `staff` | id! │ org_id! │ store_id │ **auth_uid** │ name! │ **role!=floor** │ deleted_at │ created_at! │ updated_at! │ created_by │ updated_by │ **member_id** |
| `stake_levels` | id! │ org_id! │ store_id │ label! │ base │ tai │ is_hygiene!=false │ sort_order!=0 │ is_active!=true │ deleted_at │ created_at! │ updated_at! │ created_by │ updated_by |
| `stores` | id! │ org_id! │ name! │ address │ is_active!=true │ deleted_at │ created_at! │ updated_at! │ created_by │ updated_by │ **code!** │ city │ district │ lat │ lng │ open_time │ close_time │ **store_type** │ **is_test!=false** │ entity_id │ phone │ parking │ photos jsonb!=[] │ note |
| `table_sessions` | id! │ org_id! │ store_id! │ table_id! │ **mode!** │ stake_level_id │ status!=open │ planned_minutes │ started_at! │ **ended_at** │ fee_points │ promoted_by_staff_id │ open_method │ deleted_at │ created_at! │ updated_at! │ created_by │ **updated_by** │ planned_rounds │ opened_by_staff_id │ activated_at │ idempotency_key │ is_test!=false │ game_type │ flower |
| `tables` | id! │ org_id! │ store_id! │ label! │ is_active!=true │ deleted_at │ created_at! │ updated_at! │ created_by │ updated_by │ area │ seats!=4 │ sort_order!=0 │ note │ 🎯 **auto_assign!=true** |
| `topup_orders` | id! │ org_id! │ store_id! │ member_id! │ topup_no │ points! │ **bonus_points!=0** │ amount_twd! │ pay_method! │ status!=paid │ external_ref │ idempotency_key │ invoice_no │ invoice_at │ wallet_txn_id │ staff_id │ note │ created_at! │ created_by │ entity_id │ held_by_entity │ **session_id** │ **cash_received** │ **change_given** │ txn_no |
| `topup_plans` | id! │ org_id! │ store_id │ **min_amount!** │ **bonus_points!=0** │ is_quick!=false │ sort_order!=0 │ is_active!=true │ created_at! |
| `wallet_balance_audit` | id bigint!（序列）│ member_id! │ org_id! │ old_balance! │ new_balance! │ delta! │ txn_sum │ is_synced │ db_user │ changed_at! |
| `wallet_txns` | id! │ org_id! │ store_id │ served_store_id │ member_id! │ **type txn_type!**（enum）│ amount! │ status!（enum）=completed │ counter_account │ reverses_txn_id │ idempotency_key │ external_ref │ **ref_table** │ **ref_id** │ staff_id │ note │ created_at! │ created_by |
| `wallets` | member_id!（PK）│ org_id! │ **balance!=0** │ updated_at! |

⚠ **`members` 沒有 `points_balance`** —— 餘額在 `wallets.balance`。
⚠ **`tables` 沒有 `status`** —— 桌況是從 `table_sessions` 動態算的。

---

## 🆕 牌咖團（2026-09-11 建立，三張表）

牌咖團**等同公會**（使用者 2026-09-11 拍板），不是一桌四個人。
前端 `buddies.jsx:136` 那個 `團員 · N/4` 是錯的，要拿掉。

```
teams          15 欄  org_id · name · intro · crest_emoji · crest_path · crest_blocked
                      home_store_id · join_policy · monthly_goal · member_limit
                      created_by · created_at · updated_at · deleted_at
team_members    9 欄  team_id · member_id · role · joined_at · left_at · left_reason
team_requests  11 欄  team_id · member_id · kind · status · created_by
                      decided_by · decided_at · expires_at
```
· `join_policy ∈ open | approval | closed` —— **三態**。八個朋友的團最常見
  的狀態就是「不要陌生人」，兩態少掉的正是那一個。
· `kind ∈ apply | invite` —— 申請與邀請是同一張表的兩個方向。
  🔴 `uq_team_request_pending` 保證同一組人同時只在談一筆。
  🎯 兩個方向撞在一起時**直接成交**，那正是雙方都同意的意思。
· 🆕 `role ∈ leader | co_leader | member`（2026-09-14 加了副團長）。
  **副團長只能做一件事：邀請人入團**（規格，不是省略）。撈全庫 16 支團相關
  函式逐行看過，每一支的權限都寫成 `role = 'leader'`（正向）
  ⇒ 多一個角色值**不會讓任何一支自動放行**，那一批只改了 `invite_to_team_tx`。
  📌 判準記著：權限寫成「**是不是** leader」時加角色是安全的；
    寫成「**不是** leader 就…」時加角色會靜靜擴權。這個系統目前沒有反向的。
  ⚠ **團長一位 vs 副團長無上限**是兩種不同的東西在保證：
    團長由 `uq_team_one_leader`（部分唯一索引）擋，函式寫錯也插不進第二個；
    副團長是**完全沒有限制**（沒索引、沒 CHECK、函式裡也沒計數），0 位到全團都行。
    那個不對稱是對的：團長是位子，副團長是能力。
· `left_reason ∈ quit | kicked | disband` —— 移除寫 `kicked` 不重用 `quit`，
  否則那個欄位會說一件沒發生的事（同 2026-09-10 配桌那批的決定）。
· 三張表都 **RLS 開啟、0 條 policy** ⇒ 完全鎖死，只有 DEFINER 進得去。

### 🔴 「一起打了 N 場」只有一份定義：`_team_session_ids(team)`
```
一場算進團的戰績  ⇔  該場次每一位在座玩家，坐下的那一刻都還在團裡
                 且  在座人數 ≥ 2
```
· **整桌都是團員才算**（使用者明確推翻「兩位以上」）。兩個團員加兩個
  陌生人那桌不算 —— 那是配桌不是團的活動，正好對上包桌的語意。
· **資格看當時不看現在**（比對 `joined_at ~ left_at` 區間）。
  🔴 不這樣做的話，一個人退團會讓他參與過的每一場全部失效，
    團的總場數突然掉下來而且沒有任何地方會說為什麼。
· 下限放 2 不放 4 —— 只來三人的包桌是真的會發生（檯費就收三份）。
· 時間戳**只用 `session_players.joined_at`**，同時當「當時在不在團裡」
  與「這場算哪個月」用。刻意不碰 `table_sessions.started_at`
  （測試 fixture 那一欄比 `ended_at` 還晚）。
⚠ 驗證：`sql/checks/2026-09-11_驗牌咖團場次判定.sql`（12 格，含兩個方向的時間區間）。

### 函式 30 支（19 支對外給 `authenticated`，11 支內部誰都叫不到）
（2026-09-14 當場查 `pg_proc` ＋ `aclexplode` 重列，不是從上一版抄的）
```
讀    list_my_teams_tx · get_team_tx · search_teams_tx · list_hot_teams_tx
建改  create_team_tx · update_team_tx · set_team_crest_tx
加入  apply_team_tx · invite_to_team_tx · respond_team_request_tx
      cancel_team_request_tx · list_team_requests_tx
治理  leave_team_tx · kick_team_member_tx · transfer_team_leader_tx
      claim_team_leader_tx · 🆕 set_team_co_leader_tx
總部  admin_remove_team_crest_tx（`can('member.write')`，與頭像下架同一個碼）
      🆕 disband_team_tx（`can('team.disband')` —— **已經不是團長的功能了**）
內部  _team_session_ids · _team_card · _team_expire_requests · _team_notify
      _is_team_leader · _team_claim_check · _team_top_contributor
      🆕 _team_disband · sweep_team_leaders_tx
      team_crest_guard_tx · clear_team_crest_tx（見下面團徽那一節）
```
🔴 **`disband_team_tx` 2026-09-14 從「團長」收成「總部」**（使用者決定）。
  只藏前端按鈕不算做完 —— 它本來 authenticated 叫得動而且只認「你是不是團長」，
  規則會只活在畫面上。
  ⚠ **而收它有一個地雷**：`leave_team_tx` 在「團長是最後一個人」時
  **直接呼叫它**，只收那一支的話**一人團的團長會永遠出不來**，
  而且他看到的訊息是「只有總部可以解散」——跟他按的動作完全對不上。
  ✅ 所以收尾抽成 `_team_disband(team, by)`（不含任何權限），
  退出走收尾、不走那道門。同一個名字兩件事，拆開才收得動。
  ⚠ **migi-admin 今天沒有牌咖團畫面** ⇒ 總部要解散團只能從 SQL Editor 叫。
    那是已知取捨，寫在 `sql/applied/2026-09-14_解散團收歸總部.sql` 的檔頭。

🆕 **`_team_card` 多回一個 `my_request`**（`'apply'` / `'invite'` / `null`，
  2026-09-14）＝「我跟這個團之間有沒有一筆還在談的」。
  🔴 **回文字不回布林**，因為那兩種的下一步完全相反：`apply` 再按一次必定回
  `already_pending`（要擋），`invite` 按下去**當場入團**（要鼓勵）。
  🔴 **必須自己算過期**（`expires_at > now()`）—— `_team_expire_requests`
  是被動的，過期的申請會一直停在 `pending`，只看 status 會讓畫面永遠鎖著
  「申請中」。線上已經有四支這樣算（`get_team_tx`／`list_my_teams_tx`／
  `list_notifications_tx`／`list_team_requests_tx`），這是跟上不是發明第二套。
  ⚠ 這張卡從此**與看的人有關**（同一個團不同人拿到的值不同）
  ⇒ 日後要快取團卡**不可以跨使用者共用**。

⚠ `get_team_tx` 的名冊排序 2026-09-14 改成**明寫的名次**（leader 0 / co_leader 1
  / member 2）。原本是 `order by role` 字串序，而 `'co_leader' < 'leader'`
  ⇒ **副團長會排到團長上面**。它先前看起來對，純粹因為 leader 剛好排在
  member 前面 —— 同「收據排序不要靠字母巧合」那個坑。
🔴 **這一批一律不收 `p_member_id`，身分只從 JWT 取**，而且
  `revoke from anon, public` ＋ `grant to authenticated`。
  全庫已經有 53 支簽名帶那個參數，不要變成 54（待辦 14）。
  ⚠ 已知代價：某個客人的 Supabase session 沒發成功時，牌咖團整頁 403，
    而其他頁照常。**那是大聲失敗**，比靜靜拿到別人的資料好。

🔴 **名冊只有團長拿得到 `member_id`**（2026-09-04 排行榜定的原則：
  不需要身分就不要交出身分）。
🔴 **名冊不給「上次來店」** —— 每一款手遊的公會名冊都有那一欄，但
  2026-08-26 為「常來時段」畫的那條線擋著：對別人的單向側寫不給客人看。
  給的是「本月一起打了幾場」，那是共同事實。

### ✅ 團徽照片（2026-09-11，使用者決定**不審核**）
```
bucket   team-crests   公開 · 512 KB · webp/jpeg   ← 與 member-avatars 逐項相同
         🔴 0 條 storage policy ⇒ 寫入只剩 service_role
函式     _is_team_leader（內部）—— 「誰能換團徽」全系統只有這一份
         team_crest_guard_tx / clear_team_crest_tx —— **只給 service_role**
Edge     team-crest（已部署，Verify JWT 開著）
```
🔴 後兩支收 `p_member_id` 是刻意的也是安全的：Edge Function 手上只有
  驗過簽的 LINE `sub`，**沒有會員 JWT** ⇒ `current_member_id()` 必為 null。
  同 `get_staff_by_line_tx` 的先例。**它們不算待辦 14 那 53 支。**
🔴 `set_team_crest_tx` 多一道牆：路徑必須以自己的 `team_id` 開頭 ——
  少了它，前端可以把**別人的圖**掛到自己團上，而且不會報錯。
⚠ 實機打過五項（無 key 401／無 token／`../` 路徑／假 token 真的去問了 LINE／
  CORS 200），`bad_team_id` 在任何事發生之前就擋掉路徑注入。

⚠ **已知缺口，四個 bucket 共通**：換頭像、換團徽、解散團、刪帳號
  都會留下孤兒檔，而**沒有任何東西在收**。
  🟢 今天零成本 —— `storage.objects` 目前 **0 個檔案**（三個 bucket 全空）。
  🎯 打卡照片一上線就會變成真成本（那是第一個有量的）。清理要做時
    一次涵蓋全部 bucket，不要為團徽單獨做一個。
📌 `store-photos` 是**建了沒人寫**：全庫只有 `get_store_detail_tx` 讀
  `stores.photos`，沒有任何寫入端，7 間門市 0 筆有值。

## 🆕 包桌預約（2026-09-11 建立，`bookings` 一張表）

使用者 2026-09-11：「**牌咖團最重要的功能就是預約包桌，這是首要**」。

```
bookings  17 欄  org_id · store_id · team_id · member_id
                 play_at · planned_hours · table_count · party_size · note
                 status · table_id · seated_session_id
                 cancelled_reason · created_by_staff_id
函式      客人  booking_capacity_tx · create_booking_tx
                cancel_booking_tx   · list_my_bookings_tx        身分＝JWT
          店員  pos_list_bookings_tx · pos_seat_booking_tx
                pos_mark_booking_tx                              身分＝current_staff()
          內部  _booking_capacity · _booking_expire
```
· RLS 開著、**0 條 policy** ⇒ 完全鎖死，只有 DEFINER 進得去。
· `planned_hours ∈ 2 / 5 / 24`，對齊既有三支包桌商品（`SVC-TBL-P02/P05/P24`，
  **單人計價** 100／150／200）。存的是**時長級距不是價格** —— 價格結帳時查主檔。
· `status ∈ booked · seated · cancelled · no_show · expired`。
  🔴 **五個值不可以合併** —— `cancelled` 是客人取消、`no_show` 是他沒來、
  `expired` 是系統過時收掉。合成一個的話**爽約率永遠算不出來**，
  而那是日後要不要收訂金的唯一依據。

### 🔴 預約佔的是「容量」不是某一張桌
```
建立時   只記「幾桌」，table_id 是 null
當天     店員才指定桌（pos_seat_booking_tx）
```
⚠ 一建立就綁死一張桌的話，那是自動帶桌「湊滿就佔桌、空等兩小時」
  （待辦 34）的放大版 —— 預約可以提前 90 天。
📌 所以**我文件裡原本那句「接上 `list_tables_tx` 既有的 `is_hold`」只對一半** ——
  那支的 `hold_kind` 只有 `queue` 與 `setup`，兩個都是「現在就佔住」。
  要不要多一個值，是**指定桌之後**的事。

### 🔴 容量判定刻意不管現在有沒有人在打
```
free = 店裡可用桌數 − 同時段其他「還活著的預約」佔走的桌數
```
⚠ **不扣掉正在打的桌**：現場客人幾點走沒有人知道，把猜測算進去會讓系統
  **用一個假的精確度拒絕真的預約**。這道牆防的是「同一個時段答應兩組人」，
  現場滿不滿是店員當下的判斷。
🔴 區間重疊只有一種寫法：`a < b+hb 且 b < a+ha`。
  寫成「開始時間在區間內」會漏掉**被整個包住**的那一種
  （別人 10:00 訂 24 小時，你 14:00 訂 2 小時）。
  ⚠ 假資料六種相對位置 ＋ 真資料各驗過一次。

### 🔴 `team_id` 可空，那是刻意的
沒有團的客人打電話來訂位**一定會發生**，而系統做不到時櫃檯就會
另外發明一套（紙本、LINE 訊息、店長的腦袋）。
⇒ **一個預約機制，牌咖團只是它的入口之一**，所以這張表不叫 `team_bookings`。

⚠ 驗證：`sql/checks/2026-09-11_驗包桌預約流程.sql`（16 格＋2 格回滾確認）。

⏳ **還沒做**：前端（會員 App 的預約抽屜、POS 的當日預約清單）。

---

⏳ **牌咖團還沒做**：前端已改完但**還沒實機看過**（`buddies.jsx`
  2026-09-11 接上真後端，`npm run build` 與四個靜態檢查器都過）。

## 二、CHECK 約束（全部）

🔴 硬規則 3.8：**錯誤訊息只給約束名字不給定義**，看到 `xxx_check` 就推論它在管什麼是猜的。

### 金流

| 約束 | 定義 |
|---|---|
| `orders.orders_amount_balance` | `payable = subtotal - coupon_discount - tier_discount` 且 `cash_due = payable - points_used`，且五個金額欄位皆 >= 0 |
| `orders.orders_status_check` | open / preparing / served / paid / void |
| `orders.orders_channel_check` | counter / table_qr / online |
| `order_payments.cash_fields_only_for_cash` | `method<>'cash'` → cash_received 與 change_given **都必須 NULL**；`method='cash'` → cash_received NOT NULL 且 **>= amount**，且 `change_given = cash_received - amount` |
| `order_payments.order_payments_method_check` | cash / credit_card / line_pay |
| `order_payments.order_payments_amount_check` | amount > 0 |
| `order_items.order_items_qty_check` | qty > 0 |
| `order_items.order_items_revenue_type_chk` | NULL 或 venue_fee / fnb / retail / other（⚠ 欄位本身是 NOT NULL，所以 NULL 走不到） |
| `wallets.wallets_balance_check` | balance >= 0 |
| `wallet_txns.chk_amount_direction` | type ∈ topup/refund/reversal/adjust **不限方向**；type ∈ table_fee/fnb/merch/event_fee/**spend** 則 **amount < 0** |

### 商品與券

| 約束 | 定義 |
|---|---|
| `products.products_category_check` | fnb / merch / service |
| `products.products_revenue_type_check` | NULL 或 venue_fee / fnb / retail / other |
| `products.products_unit_price_check` | unit_price >= 0 |
| `products.products_stock_qty_check` | stock_qty >= 0 |
| `product_taxonomy.product_taxonomy_dimension_check` | **category / subcategory / revenue_type** |
| `coupons.coupons_kind_check` | table_discount / unlimited_play / ride / fnb / topup_bonus / generic |
| `coupons.coupons_discount_type_check` | **percent / fixed / free** |
| `coupons.coupons_applies_to_check` | NULL 或 table_fee / fnb / **ride** / **topup** ⚠ 後兩個不是商品分類（待辦 0.8） |
| `coupons.coupons_cost_bearer_chk` | store / hq |
| `coupons.coupons_min_spend_check` / `max_discount_check` | NULL 或 >= 0 |
| `member_coupons.member_coupons_status_check` | active / used / expired |
| `member_coupons.member_coupons_cost_bearer_chk` | NULL 或 store / hq |
| `member_coupons.member_coupons_discounted_amount_check` | NULL 或 >= 0 |

### 會員

| 約束 | 定義 |
|---|---|
| `members.members_tier_chk` | NULL 或 bubble_tea / caramel_pudding / tiramisu / chef_special |
| `members.members_tier_override_chk` | 同上（作用於 `tier_override`）|
| `members.members_display_name_chk` | NOT NULL 且 `= migi_norm_nickname(display_name)` 且長度 **1–12** 且不含 `migi\|官方\|客服\|店長\|管理員\|系統\|admin` |
| `members.members_gender_check` | NULL 或 female / male / other |
| `members.members_lifecycle_check` | new / growing / regular / at_risk / churned |
| `members.members_sched_chk` | NULL 或 早上為主／下午為主／晚上為主／深夜為主／**不一定**（NOT VALID）|
| `members.members_see_score_chk` | 所有人／牌咖／只有自己（NOT VALID）|
| `members.members_avatar_source_chk` | bear / photo　⚠ **只有兩個值** —— LINE 大頭貼要走 `photo`（抓下來存自己的 storage），不要加第三個值 |
| `members.avatar_bear` | 🆕 2026-08-29。會員選用的小熊造型名稱（例：`金牌熊`）。**null = 沒選過，依 `rank` 推導**（維持原行為）。<br>⚠ **刻意不加 CHECK**：小熊清單是**內容**不是狀態，會增加；壞值時 `rankBearSrc()` 會 fallback 回**銅牌熊**，不會壞掉。<br>📌 渲染規則：`rankBearSrc(avatar_bear \|\| rank)` |
| `members.rank` | NOT NULL **DEFAULT `'銅牌熊 I'`**，🔴 **沒有 CHECK**。<br>⚠ `rankBearSrc()` 是用 `indexOf` 逐條比對關鍵字（雀神→大師→鑽石→白金→金牌→銀牌→其餘銅牌），<br>所以 `'大師級銅牌熊'` 會匹配到**大師** —— 順序決定結果。今天只有系統在寫這欄，但值得知道 |
| `members.members_phone_chk` | NULL 或 `= migi_norm_phone(phone)`（2026-08-28 新增）—— **等於強制只收 09 開頭 10 碼**，市話與國際格式在寫入時就被擋 |
| `members.members_inv_type_chk` | member / mobile / citizen / donate / company / paper |
| `member_tiers.member_tiers_pct_chk` | 0 <= discount_pct <= 100 |
| `member_availability.*_slot_check` | **morning / afternoon / evening / late**<br>🔴 **幾點到幾點的定義在 `migi_slot_of(ts)`**（2026-09-01 建，全系統唯一一份）：<br>`late 00–06`／`morning 06–12`／`afternoon 12–18`／`evening 18–24`（**台北時間**）。<br>⚠ M3 的推斷引擎要用**同一支**，不要再寫一份「晚上是幾點」<br>—— 那就是同一個名字兩種意思（同待辦 35 那個病）。<br>⚠ 該函式 anon 與 PUBLIC 都收掉了，只給 service_role（只被 DEFINER 內部呼叫）。 |
| `member_availability.*_preference_check` | **often / sometimes / never** |
| `member_availability.*_source_check` | **stated / inferred** |
| `member_availability.*_weekday_check` | 0–6 |
| `member_interactions.*_channel_check` | system / staff |
| `member_interactions.*_kind_check` | care / birthday / winback / welcome / note |
| `member_blocks` / `member_likes` / `buddy_invites` | 各有「不可對自己」的 CHECK |
| `mahjong_buddies.*_origin_check` | **pre_existing / matched** 🎯 護城河深度 = `count(*) where origin='matched'` |
| `mahjong_buddies.mahjong_buddies_check` | member_id <> buddy_id |
| `buddy_invites.*_status_check` | pending / accepted / rejected |
| `phone_otps.phone_otps_purpose_check` | **register / claim / change** 🆕 2026-08-30。<br>⚠ 註冊流程實際用的是 **`register`**（驗過之後由後端決定是註冊還是認領）；<br>`claim` 留給日後獨立出來的認領入口，`change` 給個人設定改手機 |

### 桌與配桌

| 約束 | 定義 |
|---|---|
| `table_sessions.*_status_check` | open / completed / **voided** |
| `table_sessions.*_mode_check` | matched / private |
| `table_sessions.*_open_method_check` | NULL 或 **auto / manual** |
| `table_sessions.*_game_type_chk` | NULL 或 台麻 / 美麻 |
| `table_sessions.*_flower_chk` | NULL 或 無花 / 有花 |
| `session_players.*_join_type_check` | opener / mid_join / sub |
| `session_players.*_status_check` | **playing / completed / late / forfeit**（⚠ 沒有 `left`）|
| `session_players.chk_finish_rank` | NULL 或 1–4（NOT VALID）|
| `match_queues.*_status_check` | waiting / matched / seated / cancelled / expired |
| `match_queues.*_source_check` | member / **pos** / recurring |
| `match_queues.*_seats_check` | 2–4 |
| `match_queues.*_game_type_chk` / `*_flower_chk` | 台麻／美麻、無花／有花（NOT VALID）|
| `match_queue_players.*_leave_reason_check` | quit / cancelled / expired / **switched** / **staff_removed**（後者 2026-09-10 新增）<br>⚠ `switched` 在 2026-09-10 之前**沒有任何函式寫過** —— schema 為「移動」保留的字，線上唯一那一列是手動改的 |
| `recurring_tables.*_frequency_check` | daily / weekly |
| `recurring_tables.recurring_lead_hours_chk` | 1–720 |
| `pricing_tiers.*_mode_check` | matched / private |

### 其他

| 約束 | 定義 |
|---|---|
| `app_events.app_events_event_check` | 🔴 **不是白名單，是格式** —— `event ~ '^[a-z][a-z0-9_]{0,49}$'` |
| `app_events.app_events_props_check` | `pg_column_size(props) <= 8192` |
| `app_notifications.*_type_check` | settle / buddy_req / buddy_ok / table_req / table_ok / system / table_expired / **team_req** / **team_ok** / **team_out** ＝ 10 個<br>⚠ 這一行 2026-09-15 補過：它先前停在 7 個，漏了牌咖團那批（`team_req`／`team_ok`，2026-09-11 加的）。<br>📌 `team_out` ＝「你不在這個團了」（被移出／團解散）。**刻意不借用 `team_ok`** —— 那個名字的意思是「團的好消息」。 |
| `invoices.invoices_amount_chk` | `sales_amount + tax_amount = total_amount` |
| `invoices.invoices_status_chk` | pending / issued / void / failed |
| `invoices.invoices_kind_chk` | invoice / allowance |
| `invoices.invoices_ref_chk` | ref_table ∈ orders / topup_orders |
| `invoices.invoices_tax_chk` | tax_type ∈ 1/2/3/4/9 |
| `topup_orders.*_status_check` | pending / paid / void / refunded |
| `topup_orders.*_pay_method_check` | cash / credit_card / line_pay / **jko** / other |
| `topup_orders.*_points_check` | points > 0；`bonus_points >= 0`；`amount_twd > 0` |
| `topup_plans.*` | min_amount >= 0；bonus_points >= 0 |
| `staff.staff_role_check` | **floor / manager / hq / owner** |
| `stores.stores_store_type_chk` | NULL 或 直營／加盟／系統授權／自家場 |
| `legal_entities.legal_entities_kind_chk` | hq / franchise / licensed |
| `orgs.orgs_plan_check` | self / franchise / licensed |
| `bonus_rules.*_rule_key_check` | match_made / visit_commission |

---

## 三、唯一性（約束與索引兩邊）

🔴 2026-08-26 的教訓：查「有沒有唯一限制」時 **`pg_constraint` 與 `pg_index` 兩邊都要看** ——
`CREATE UNIQUE INDEX` 建的**不會出現在 `pg_constraint` 裡**。

### 部分唯一索引（有 WHERE 條件 —— 最容易誤判的一類）

| 索引 | 定義 |
|---|---|
| 🔴 `members.uq_members_line_user` | `(line_user_id)` WHERE line_user_id IS NOT NULL AND deleted_at IS NULL —— **全域唯一，承重牆**（`sql/` 裡找不到，Dashboard 手建）|
| `members.uq_members_line` | `(org_id, line_user_id)` 同條件 —— M0 地基，與上者意圖矛盾但兩個都留 |
| `members.uq_members_phone` | `(org_id, phone)` WHERE phone IS NOT NULL AND deleted_at IS NULL |
| `table_sessions.uq_sessions_open_table` | `(table_id)` WHERE **status='open' AND deleted_at IS NULL** 🎯 收桌自動放桌就靠這個 |
| `table_sessions.uq_sessions_idem` | `(idempotency_key)` WHERE NOT NULL |
| `orders.uq_orders_idem` | `(idempotency_key)` WHERE NOT NULL |
| `orders.orders_org_no_uq` | `(org_id, order_no)` |
| `wallet_txns.uq_txn_idempotency` | `(org_id, idempotency_key)` WHERE NOT NULL |
| `topup_orders.topup_orders_idem_uq` | `(org_id, idempotency_key)` WHERE NOT NULL |
| `topup_orders.topup_orders_org_no_uq` | `(org_id, topup_no)` |
| `mahjong_buddies.uq_buddies` | `(member_id, buddy_id)` WHERE deleted_at IS NULL |
| `session_players.uq_session_player` | `(session_id, member_id)` ⚠ **無 WHERE** —— 帳號合併最刺的一個 |
| `staff.uq_staff_member_store` | `(member_id, store_id)` WHERE deleted_at IS NULL —— 一人可多列，同店只能一列 |
| `match_queue_players.uq_queue_member` | `(queue_id, member_id)` WHERE left_at IS NULL |
| `buddy_invites.uq_pending_invite` | `(inviter_id, invitee_id)` WHERE status='pending' |
| `member_blocks.uq_block_pair` | `(blocker_id, blocked_id)` |
| `member_likes.uq_like_per_session` | `(liker_id, target_id, session_id)` WHERE session_id IS NOT NULL |
| `member_availability.uq_availability` | `(member_id, weekday, slot, source)` |
| `member_coupons.member_coupons_org_code_uq` | `(org_id, code)` |
| `products.uq_products_sku` | `(org_id, sku)` WHERE deleted_at IS NULL |
| `tables.uq_tables_store_label` | `(store_id, label)` WHERE deleted_at IS NULL |
| 🆕 `stake_levels.uq_stake_label` | `(org_id, label)` WHERE deleted_at IS NULL —— **同 org 內唯一，含店限定**（2026-09-20）|
| `stores.stores_org_code_uq` | `(org_id, code)` |
| `topup_plans.uq_topup_plans_tier` | `(org_id, coalesce(store_id,'000…'), min_amount)` |

✅ 全部 `indisvalid = true`（INVALID 的索引會存在、看得到、但完全不擋，而且沒有症狀）。

### 🎯 `uq_stake_label` 為什麼含店限定（2026-09-20）
一般的做法會拆成「全連鎖」與「店限定」兩個部分索引
（`topup_plans.uq_topup_plans_tier` 就是用 `coalesce(store_id,'000…')` 繞開
**Postgres 的唯一索引視多個 NULL 為相異**這件事）。
**這一個刻意不拆** —— 拍板的規則是「積分全台統一，要客製也由總部設定」，
而且 **label 本身就是底台的寫法**（`50/20` ＝ 底 50 台 20）
⇒ 同名不同值是一個會說謊的名字，沒有正當用途。
📌 它同時讓前端 `match.jsx` 用 label 回推級距的寫法變成安全的。

### 約束型唯一

`staff.staff_auth_uid_key` UNIQUE(auth_uid) ⚠ **總部 Email 那條路一人只能一列**
`invoices.invoices_idempotency_key_key` UNIQUE(idempotency_key)

### 複合主鍵

`doc_counters (org_id, store_id, doc_type, doc_date)`｜`product_taxonomy (dimension, code)`
`member_tiers (code)`｜`queue_tags (code)`｜`wallets (member_id)`｜`member_app_state (member_id)`

---

## 四、函式（全部，含授權）

> 讀法：`DEFINER/INVOKER`　`anon=` 是 POS 與會員 App 用的角色。
> 🔴 硬規則 2.5：**讓前端第一次直接呼叫某支既有 RPC 時，必須先確認它有 `anon EXECUTE`。**

### 🔴 `pos_` 前綴的函式一律不給 anon（2026-09-09 起）

```
19 支 pos_*     anon 0 · PUBLIC 0 · authenticated 19
全庫 anon 明確授權   108 → 95
全庫 PUBLIC          106 → 93
函式總數             183（不變）
```
`2026-09-09_pos函式全面收掉anon.sql`（7/7 全過）。收之前 **13 支 anon 叫得動、
而且零權限檢查**，其中最嚴重的是：

```
pos_search_members_tx(p_org_id, p_keyword)
回傳 id · nickname · phone · tier · rank · title · avatar · balance · is_test
比對 display_name ilike '%kw%' OR phone like '%kw%'   limit 20
```
`p_org_id` 寫在公開前端的打包檔裡 ⇒ 送 `keyword = '0'` 就能列出 20 個會員的
**手機、餘額、member_id** —— 正是 2026-08-30 收掉 `register_member_tx` 時堵住的洞。
✅ 同批補上 `can('member.lookup')`，且 `p_org_id := public.current_org_id()`
（**只收授權不夠** —— 收成 `authenticated` 之後任何登入的會員仍然叫得動）。

🎯 **判準是前綴本身，不是簽名也不是動詞。** 一支叫 `pos_*` 的函式，
**照定義就是店員操作** —— 那是**結構性的**，不用維護一份清單。
🔴 前四批（2026-09-04／09-08）用「簽名含 `p_member_id`」與金錢動詞正則，
  **13 支全部漏掉** —— 那些判準描述的是「它長什麼樣子」，
  而前綴描述的是「**它是什麼**」。同 `analytics.js` 用 `pos_` / `admin_` 前綴、
  錯誤儀表改掃 `%\_error` 的理由：**讓涵蓋範圍是結構，不是一份要維護的清單。**

⚠ **刻意仍然給 anon 的四支**（負對照，這批沒動）：
`log_app_event_tx`（埋點）／`get_my_orders_tx`／`list_topup_plans_tx`／`list_tables_tx`。

### 金流（🔴 全部是 INVOKER —— 前端不可直接呼叫）

```
checkout_tx(p_member_id, p_store_id, p_items jsonb, p_coupon_ids uuid[],
            p_points_used, p_payments jsonb, p_idempotency_key, p_staff_id)   INVOKER anon=✅
_charge_core(...)                                                              INVOKER anon=✅
charge_fnb_tx(...)                                                             INVOKER anon=✅
reverse_txn_tx(p_original_txn_id, p_idempotency_key, p_reason)                 INVOKER anon=✅
charge_matched_tx(...)                                                         INVOKER anon=無 auth=無 🔴 死碼候選
charge_private_tx(...)                                                         INVOKER anon=無 auth=無 🔴 死碼候選
```

### 結帳包裝層（DEFINER，前端呼叫這些）

```
join_session_tx(p_session_id, p_member_id, p_join_type, p_coupon_ids, p_points_used,
                p_payments, p_staff_id, p_idempotency_key, p_pay_for uuid[], p_items)  DEFINER ✅
pos_addon_checkout_tx(p_session_id, p_member_id, p_items, p_coupon_ids,
                      p_points_used, p_payments, p_idempotency_key, p_staff_id)        DEFINER ✅
pos_quick_checkout_tx(p_member_id, p_store_id, p_items, p_coupon_ids, p_points_used,
                      p_payments, p_idempotency_key, p_staff_id, p_topup_points,
                      p_topup_amount, p_topup_method, p_topup_cash_received,
                      p_topup_change_given, p_note)                                    DEFINER ✅
pos_checkout_with_topup_tx(p_session_id, p_member_id, p_join_type, p_items, p_coupon_ids,
                      p_points_used, p_payments, p_pay_for, p_staff_id, p_idempotency_key,
                      p_topup_points, p_topup_bonus, p_topup_amount, p_topup_method,
                      p_topup_cash_received, p_topup_change_given)                     DEFINER ✅
topup_tx(p_member_id, p_store_id, p_points, p_amount_twd, p_pay_method,
         p_idempotency_key, p_bonus_points, p_external_ref, p_staff_id, p_note)        DEFINER ✅
topup_void_tx(p_topup_id, p_idempotency_key, p_staff_id, p_reason)          DEFINER anon=無 🔴
calc_topup_bonus_tx(p_org_id, p_store_id, p_amount_twd)                                DEFINER ✅
calc_session_fee_tx(p_session_id, p_join_type, p_member_id)                             DEFINER ✅
has_daypass_tx(p_org_id, p_member_id, p_store_id)                                       DEFINER ✅
```

### 錢包稽核

```
fix_wallet_balance_tx(p_org_id, p_member_id)      reconcile_wallets_tx(p_org_id)
audit_wallet_balance()                             daily_wallet_audit_tx(p_org_id)
```

### 開桌 / 桌況

```
open_session_tx(p_table_id, p_mode, p_stake_level_id, p_planned_rounds, p_planned_minutes,
                p_staff_id, p_open_method, p_idempotency_key, p_game_type, p_flower)
activate_session_tx(p_session_id, p_staff_id)
settle_session_tx(p_session_id, p_staff_id, 🎯 p_keep_for_walkin)
void_session_tx(p_session_id, p_staff_id)
cleanup_empty_sessions_tx(p_idle_minutes)
get_session_tx(p_session_id)          get_session_member_orders_tx(p_session_id, p_member_id)
list_tables_tx(p_org_id, p_store_id)  set_table_active_tx / 🎯 set_table_auto_assign_tx
check_session_blocks_tx(p_session_id, p_member_id)
```

### 配桌 / 固定局

```
create_match_queue_tx / join_match_queue_tx / leave_match_queue_tx / update_play_at_tx
list_match_queues_tx / list_match_queues_by_city_tx / get_my_active_queue_tx
dev_clear_my_queues_tx / sweep_expired_queues_tx / sweep_auto_seat_tx
_check_join_conflict / _finalize_queue_full_tx / _try_auto_seat_tx
pos_create_queue_tx / pos_list_queues_tx / pos_close_queue_tx / pos_seat_queue_tx
pos_add_queue_member_tx / pos_queue_members_tx / pos_table_forecast_tx
🎯 pos_create_recurring_tx / pos_list_recurring_tx / pos_set_recurring_enabled_tx
🎯 pos_set_recurring_tags_tx / generate_recurring_instances_tx
send_table_invite_tx / respond_table_invite_tx / list_queue_tags_tx
```

### 社交

```
send_buddy_invite_tx / respond_buddy_invite_tx / remove_buddy_tx

list_buddies_tx(p_org_id, p_member)  DEFINER · anon ✅
  ✅ 2026-09-01 補 `last_played_at`（簽名不變）—— 牌咖卡的「上次同桌」。
  ⚠ **從 `session_players` 即時算，`mahjong_buddies` 沒有這個欄位、也不該加**
    （同待辦 1 的 B 案：存計數欄位會出現「欄位與事實對不上而且無從得知
    哪邊才對」，退款／作廢／補登漏一次回沖就永久偏差）。
  🔴 **不加 `finish_rank is not null` 的條件** —— 同桌是**事實**，
    輸贏才需要結算。加了的話這一格在 M4 的 L0 電子計分之前永遠是空的，而且沒有症狀。
  ✅ 2026-09-01 再補 `play_pattern`（**常一起打**，取代牌咖卡的「段位」那一格）。
    回**結構** `{weekday, slot, n}` 不回句子 —— 組字是顯示規則，不住在資料庫裡。
    🔴 **門檻是「眾數要過半」不是「≥ 2 次」**：
      週六 2 次／週日 2 次會讓 `≥2` 宣稱「常在週六」，而一半的場次不是週六。
      **「最多的那一個」不等於「常」。**
    兩層退化：`(星期,時段)` 過半 → 給星期｜只有 `時段` 過半 → `weekday: null`｜
      都沒過半 → **整個回 null**（前端顯示 `—`）。另加總同桌 ≥ 3 場。
    🔒 **只統計「查看者自己也坐過」的場次** —— 那是兩人共同的事實，
      不是對他的側寫（硬規則 26 的界線：行為推斷只有總部看得到）。
      ⚠ 日後想加「他通常幾點來」就越線了。
  🗑 **刻意不回傳 `win_count` / `loss_count`**：牌咖卡的「勝 / 負」那一格
    2026-09-01 拿掉了（電子計分之前每一格都會是 `0 / 0`）。
    📌 定義當天有拍板：**分數比對方高就是勝**（+20 對 +10 記一勝）。
      要加回來時 `loss` 一定要**後端各自數**，不可以用「同桌次數 − 勝」
      —— 那會把**平手**與**未結算**的場次全部算成輸。
    ⚠ 那是**對戰成績**不是勝率；成績頁的「各級距勝率」沒有對手可以比，
      **仍然沒有定義**。
list_recent_players_tx / like_player_tx / _blocked_between
block_member_tx / unblock_member_tx / list_blocks_tx
list_notifications_tx / mark_notifs_read_tx / unread_count_tx
```

### 會員 / 個人檔案

```
register_member_tx(p_org_id, p_display_name, p_phone, p_line_user_id, p_home_store_id, p_created_by)
  find-or-bind-or-create，回傳 action ∈
    existing_line / rebound / line_conflict / existing_phone / created
  ⚠ **raise 的訊息是英文代碼不是中文人話**（前端必須自己翻，見 App.jsx 的 REG_ERR）：
    phone_invalid ／ display_name_reserved ／ display_name too long (max 12)
    ／ display_name required ／ need phone or line_user_id ／ org_id required
  ✅ 2026-08-28 起：**暱稱與手機都在「查詢之前」與「寫入之前」正規化**
    （migi_norm_nickname／migi_norm_phone），禁字改成明確 raise
    `display_name_reserved` 而不是讓 CHECK 拋 23514。
    🔴 在此之前只做 trim → 暱稱有連續兩個空格或全形空格就撞
      members_display_name_chk，客人看到「資料有誤」而永遠註冊不了。
rebind_line_user_tx(p_member_id, p_new_line_user_id, p_staff_id, p_reason)
  ⚠ 這是**店員的補救工具**不是註冊流程的一部分（簽名有 p_staff_id 就是證據）
get_wallet_tx / get_my_orders_tx

get_my_profile_tx(p_org_id, p_member_id)  DEFINER · STABLE · anon ✅
  ✅ **2026-09-01 補兩個埋點用的欄位**（簽名不變，待辦 37）：
  | 欄位 | 回答什麼 | 誰決定 |
  |---|---|---|
  | `is_test` | **這個人**是不是測試帳號 | 🔴 **人**（`members.is_test` DEFAULT **false**） |
  | `live` | **整間店**上線了沒有 | ✅ **事實**（`orgs.live_from` 有值**且已到**） |

  🔴 **只有 `is_test` 不夠**：它預設 `false` ⇒ **新的測試帳號預設會被當成
    真實客人**，而且沒有症狀。2026-08-29 真的發生了（創辦人用 LIFF
    註冊出 `山劍八舞澤`，而前端那份寫死的 uuid 清單不知道）。
  🎯 **`live` 不是猜的是定義**：`live_from` 是 null 就是還沒開店 ⇒
    那時沒有任何人是真實客人。12 支 `v_real_*` 一直用同一個事實。
  ⇒ 前端判準是 `!live || is_test`：上線前**沒有人需要記得標記任何帳號**。
  ⚠ **兩個都要在這一支回**，不能只放在 `register_member_tx`：
    創辦人是**註冊完約一小時後**才被標成測試的
    （`app_events` 裡 2 筆 false、632 筆 true，分界在 8/29 07:00）——
    只存註冊當下的值等於沒修。同 CLAUDE.md 的快取鐵律：
    **只能有一個寫入點，而且要會自我校正。**
  ⚠ 前端 `App.jsx` 開機也拉一次 —— 在此之前 `fetchMyProfile()`
    只在配桌／個人設定／獎勵頁 mount 時跑，而**預設落地頁是錢包**。

get_my_games_tx(p_org_id, p_member_id, p_limit = 20)
  DEFINER · STABLE · language=sql · anon ✅
  ⚠ 只回 `table_sessions.status = 'completed'` 且我坐過的場次
  ✅ 2026-08-31 補回傳兩欄（簽名不變）：
    `my_rating_after`（那一場結算後的段位分數）
    `settled_at`（結算時間 —— **不是 `ended_at`**，收桌與結算是兩個動作）
    → 成績頁的**段位走勢圖**唯一的資料來源（`lib/ranktrend.jsx`）
  ⚠ M4／電子計分之前這兩欄**全部是 null**，那是預期的不是壞掉

get_my_stats_tx(p_org_id, p_member_id)                    ★ 2026-09-03 新增
  DEFINER · STABLE · language=plpgsql · anon ✅
  → { ok, season_from, min_games,
      season: { games, avg_rank, ranks, national_rank, national_total,
                opp_rating, opp_rank, stakes[],
                scored, wins, best_score, streak },        ★ 2026-09-07
      all:    { games, avg_rank, ranks, stakes[],
                minutes, peak_rating, peak_rank, stores, opponents,
                best_rank,
                scored, wins, best_score } }               ★ 2026-09-07
  stakes[] 每一列 = { label, games, scored, wins, hygiene }  ★ hygiene 2026-09-07

  ── ★ 桌上積分那一批（2026-09-07，簽名沒變 ⇒ CREATE OR REPLACE）──
  `scored` **有積分的場數**（分母）· `wins` 積分 > 0 · `best_score` max
  `streak` 最長連勝 —— **只有 season 有**（連勝會被打斷、會重來，
          是賽季性質不是生涯性質）。⚠ 平（0 分）**會中斷連勝**。
  🔴 **分母是 `scored` 不是 `games`**：純娛樂的 `final_score` 是
    **null 不是 0** ⇒ 不進分母。用 `games` 當分母的話，常打純娛樂的人
    勝率會被稀釋成一個爬不上去的數字，**而畫面上完全看不出原因**。
  🔴 **`hygiene` 不是裝飾**：`scored = 0` 有兩種完全不同的原因 ——
    純娛樂（設計，那桌不計積分）與 09-06 之前收的桌（欄位還不存在），
    **在數字上一模一樣**。少了這個旗標，前端只能對兩件事說同一句話。
  🔴 **絕不可以改回讀 `score_points`** —— 它叫 score，裝的是**段位分**
    （`apply_session_rounds_tx` 寫的），用它等於「只要沒掉段就算贏」，
    而且定位賽四家得點全是正的 ⇒ 第 4 名會算成勝。2026-09-01 移除過一次。
  ⚠ 連勝排序用 **`coalesce(ended_at, settled_at)`** 不是 `settled_at` ——
    `sql/_工具/測試戰績_造.sql` 造的 8 場 `settled_at` 全部相同，
    照它排是任意順序。段位走勢圖用的也是同一個時間軸。

### 🔴 賽季名次快照（2026-09-03）—— 排名只能有一個定義
```
season_standings(org_id, season, member_id, rating, rank_no, games, recorded_at)
  PK (org_id, season, member_id) ＋ ix_season_standings_member (org_id, member_id, rank_no)
  RLS 開著、**0 條 policy** —— 跟 rank_tiers / rank_points / rank_seasons /
  season_champions 一致：誰都不能直接讀，只有 DEFINER 函式讀得到
  （它裝的是全體會員的分數與名次）

season_rank_rows_tx(p_org_id, p_from, p_to = null)
  → setof (member_id, rating, rank_no, games)
  DEFINER · STABLE · 🔴 **anon 與 PUBLIC 都收掉了**（只有 service_role）
```
🎯 **`get_my_stats_tx` 的即時排名與 `reset_season_ratings_tx` 的名次快照
  都呼叫 `season_rank_rows_tx`。** 各寫一份的症狀是
  「他看到自己第 3 名，歷史卻記成第 5 名」—— **而且不會報錯**。
  （同 `migi_slot_of()` / `rating_window_start_tx()` 那兩次的做法。）

⚠ **`reset_season_ratings_tx` 的順序有兩個不能反的地方**：
  ① 先記冠軍 ② **再存名次快照** ③ 才降 2 大階。
  🔴 快照寫在降階之後，存下來的就是**新一季的起點**而不是那一季的成績 ——
    而那個錯誤在畫面上完全看不出來。
  ⚠ 快照的上限用那一季的 `ends_at` 不是 `now()` ——
    結算晚了幾天的話，那幾天的牌局屬於**下一季**。

⚠ **冠軍 ≠ 榜首，兩者刻意不同**：
  `season_champions` 要求「**是大師熊**」（含 50 位不同對手），
  `season_standings` 第 1 名只看**分數最高**。
  ⇒ **沒有人到大師熊的那一季，冠軍是 null 但榜首有人。**
    那是對的：雀神熊是頒給達標者的，排行榜是排所有人的。
  ✅ `season_champions.member_id` 是 nullable，所以「沒有冠軍」插得進去。

✅ **大師熊以上段位分沒有上限**（2026-09-03 實測 900 → 960）——
  `apply_session_rounds_tx` 只有下限（低段 `greatest(v_new, v_floor)`），
  **沒有任何 `least(...)`**。所以拿段位分排名在榜首附近依然分得出高下。
  🔴 哪天有人加了封頂，排行榜會靜靜變成一堆並列而**不會報錯** ——
    那支 SQL 的驗證段第 ⑩ 格就是在守這件事。

⚠ **驗證段要插 `rank_seasons` 必須避開現有賽季的區間**（2026-09-03 炸過一次）：
  `EXCLUDE USING gist (org_id WITH =, tstzrange(starts_at, ends_at) WITH &&)`。
  現有只有 2026H2（2026-07-01 → 2027-07-01，2026-12-14 延長），
  所以測試用 **2020 年**那一段。
  ✅ 那次炸掉**沒有留下任何測試資料** —— `begin…exception` 的子交易會把
    任何例外回滾到儲存點，而 DDL 在 DO 區塊外面所以照樣提交。
    **這個樣板是 fail-safe 的。**

  ### 🎯 分工原則（2026-09-03 盤點後定的，兩邊都不要放同一種東西）
  ```
  足跡／歷史（all）  只增不減的「量」    → 總數・最高・第一次
  賽季 KPI（season） 會上下的「率與位置」 → 比率・名次・排名
  ```
  🔴 **放錯邊的代價很具體**：累計數字放進賽季，**換季那天全部歸零**，
    客人會以為紀錄不見了；「率」放進足跡，那個數字十年不會動。
  ⚠ 所以 `minutes` / `stores` / `opponents` / `peak_*` 一律在 `all`，
    `opp_rating` / `national_rank` 一律在 `season`。

  ### 🔴 各級距「勝率」已停用到 M4（2026-09-03，同一天建了又拆）
  `stakes[]` 現在**只回 `label` 與 `games`**（沒有 `wins`、沒有 `pct`）。
  原因是一個資料層的誤會，值得記著：
  ```sql
  -- apply_session_rounds_tx 裡：
  score_points = (e->>'pts')::int      -- pts 累加自 rank_points（段位積分）
  ```
  ⇒ **`session_players.score_points` 裝的是段位積分，不是桌上積分。**
    實測創辦人九場，它與段位分變動**逐列相同**（60 / 30 / 0 / −40 …）。
  ⇒ 我當天早上定的「勝 = `score_points > 0`」實際上等於
    「**段位分有沒有上升**」—— 而使用者明確講過不要用 MIGI 積分。
    它的效果是「名次 ≤ 2 才算贏」，也就是日麻的**連對率**。
  🔴 **桌上積分在資料庫裡根本沒有欄位**（`session_players` 只有
    `charged_points` 檯費、`score_points` 段位分、`rating_after`）。
    要等**電子計分（M4）**。
  🔴 **`score_points` 這個欄位名本身是陷阱**（一個名字兩種意思，
    CLAUDE.md 記過三次的病）。M4 時要一起處理：真正的桌上分數另開欄位，
    或把這一欄正名成 `rating_delta`。**不要在那之前讓任何新功能讀它。**
  📌 同一批也拿掉了 `avg_score`（前端「平均得點」那一格已刪 —— 它印的是
    平均段位分，而段位走勢圖已經在講同一件事）與 `champions`
    （前端「雀神次數」那一格已刪）。**回了沒人讀就是下一個「建了沒人讀」。**

  ★ 2026-09-03 補的（`create or replace`、簽名沒變）：

  · **`ranks`** = 名次分布 `{"1":n,"2":n,"3":n,"4":n}`，**回次數不回百分比**。
    🔴 為什麼要它：**平均順位單獨看不出人** —— `2.5` 同時是
      「永遠 2、3 名」與「一半第一、一半第四」的答案。天鳳／雀魂的個人頁
      頭條就是這個分布，平均順位反而是附註。
    🎯 對 MIGI 更硬：段位規則裡**第 4 名扣最多**（鑽石以上 −30／−40）
      ⇒「4 位幾次」直接就是「我為什麼掉分」的答案。
    ⚠ **四個鍵一律都在**（沒拿過第 3 名就是 `"3": 0`）——
      少一個鍵的話前端得寫 `?? 0`，那是第二份預設值。

  · **`min_games` = 5（樣本數門檻）**。目前只有**名次分布的百分比**在用
    （勝率停用中，見上）；M4 把勝率接回來時要用**同一個**，不要另挑數字。
    🔴 為什麼要門檻：天鳳／雀魂／Chess.com Insights 全都有 ——
      「100% · 3 場」不是成績是噪音。
    ✅ **門檻在後端不在前端** —— 放前端的話它會變成第二份規則，
      而下一個加百分比的地方一定會忘記套。門檻值一併回傳，
      前端才講得出「再 N 場看比率」而不用自己寫死一個 5。
    ⚠ 判斷要用 `== null` **不是** `!x` —— **0% 是一個真的成績**（全輸），
      `!0` 會把它誤判成未達門檻。
    ⚠ 名次分布的**次數**不套門檻：次數在任何場數下都是事實，只有百分比要。

  · **`opp_rating` / `opp_rank`（本季對手平均段位）**
    🎯 **校正用的**：平均順位 2.1 在「對手都是銅牌」與「對手都是大師」
      之下意義完全不同 —— 少了它就分不出「我很強」與「我遇到的人很弱」。
    ⚠ 取對手**當時的** `rating_after`，**不是**他們現在的 `members.rating`
      —— 後者會一直漂，今天算出來的數字下週就變了，而那一季的事實不該變。
    ⚠ 不含自己（驗證段有正對照：把自己算進去會從 50 變成 137）。

  · **`best_rank`（最高全國排名，`all` 底下）** ★ 2026-09-03
    ```
    best_rank = min(season_standings 各季名次, 本季目前名次)
    ```
    🎯 **含「本季目前」是刻意的** —— 只看已結算賽季的話，正在第 1 名的人
      會看到 `—`，而「最高」問的是「你到過最好的位置」。
    ⚠ 測試帳號回 **null**（不列入榜單），所以今天每個人都是 null ——
      **那是對的不是壞了**。

  · **足跡四項（`all` 底下）**：`minutes`（累積分鐘）、
    `peak_rating` ＋ `peak_rank`（生涯最高）、`stores`、`opponents`。
    🎯 **不需要 `peak_rating` 欄位** —— `session_players.rating_after`
      每一場都記著，`max()` 就是生涯最高。
    ⚠ `opponents` 用 `count(distinct member_id)`：同一個人打十次還是一個人
      （驗證段有正對照：`count(*)` 的寫法會得到 4 而不是 2）。
    ⚠ 沒打過的人：`minutes/stores/opponents` 是 **0**（真的是零），
      但 **`peak_rating` 是 null**（「還沒有最高」不是「最高是 0 分」）。
    📌 個人檔案「我的麻將足跡」六格讀它 ——
      生涯場數・累積時數・造訪門市／交手過的人・生涯最高・最長連勝（M4，`—`）。
  成績頁的 KPI 四格（平均順位／全國排名）與各積分級距勝率，
  以及「查看歷史累積數據」那個切換 —— **本季與歷史一次回兩份**。

  🎯 **勝 ＝ `session_players.score_points > 0`（桌上積分為正）**
    🔴 **不是 `rating`／MIGI 段位積分** —— 拿 rating 判斷會變成
      「只要沒掉段就算贏」，意思完全不同。
    ⚠ `> 0` 不是 `>= 0`，剛好打平不算贏。期望值約 50% 不是四人桌的 25%。
  ⚠ **本季用 `rating_window_start_tx(org)`**，不要再寫第二份「本季」。
    它回 null（一季都沒建）時本季＝全部，兩份會一樣。
  ⚠ `stakes` **只回打過的**，長度隨人而異，而且本季與歷史的長度**不一樣**
    （本季沒打過但以前打過的只出現在 `all`）。
  🔴 **`all` 刻意沒有 `national_rank`** —— `rating` 每季歸零（換季降 2 個段位），
    「歷代總排名」在這個制度下沒有意義。前端那一格改放「打了幾場」。
  🔴 **全國排名的母體 = 本季打過至少一場已結算牌局 ＋ `is_test = false`。**
    不能拿全部會員排：`members.rating` 是 `NOT NULL DEFAULT 0`，
    沒打過的人也有 0 分，那樣分母會變成「開過帳號的人數」。
    ⚠ 所以**測試帳號自己永遠回 null**，而今天所有帳號都是測試帳號
      ⇒ 這一格現在一定是 `—`。**那是對的不是壞了。**
  🔴 **胡牌率／放槍率／自摸率不在這裡，而且今天做不出來**：
    2026-09-03 掃過 `information_schema.tables`，符合
    `hand|round|tile|replay|discard|win|record` 的表**一張都沒有** ——
    不是「還沒排到」是**沒有任何來源**。要等 **M4 的 L0 電子計分**
    （`hands`：誰胡／誰放槍／自摸／台數／連莊）—— **不用等牌譜辨識**。
    🔴 M 編號以 `里程碑總路線圖.md` 為準：**M4 ＝ 段位機制 ＋ 牌譜辨識**，
      **M5 ＝ 連鎖化**，跟牌譜無關。
    ⚠ **自摸率比另外兩個更深**：胡牌率只要知道「誰胡了」，
      自摸率還要知道「**怎麼胡的**」（自摸／放槍／詐胡）——
      **電子計分即使上線也給不出來**，一定要牌譜。
  📌 前端那一區（2026-09-03 定版）：
    · **本季 8 格**：打了幾場・平均順位・全國排名・**對手平均段位**・
      勝率(—)・胡牌率(—)・放槍率(—)・自摸率(—)
    · **歷史 8 格**：**生涯場數**・平均順位 ＋ 三組「率／次數」成對
      （胡牌率＋胡牌次數同一列，一列一個主題）
    兩份底下都再接**名次分布**與**各積分級距勝率**。
    ⚠ 歷史那份叫「生涯場數」不叫「打了幾場」—— 同一個標籤在兩個時間範圍
      出現，客人切過去會以為數字沒更新。
    ⚠ 順序刻意把**有數字的排前面** —— 幾個「率」排最上面的話整塊看起來像壞了。
  ⚠ **為什麼不讓前端拿 `get_my_games_tx` 自己加總**：那支有 `p_limit`，
    前 N 筆的平均不是本季平均，**而且畫面上看不出來**（同待辦 1 的累積消費）。
set_my_nickname_tx / set_my_avatar_tx / set_my_title_tx / set_my_about_tx
set_my_sched_tx / set_my_style_tx / set_my_baby_tile_tx / set_my_see_score_tx
set_my_home_store_tx / set_my_birthday_tx / set_my_availability_tx / get_my_availability_tx
set_avatar_tx / admin_remove_avatar_tx / save_app_state_tx / mark_app_active_tx
set_invoice_pref_tx / list_members_tx

set_my_profile_basics_tx(p_org_id, p_member_id, p_birthday date = null, p_gender text = null)
  DEFINER · anon ✅ · 2026-08-28 新增
  ⚠ **null = 不動那一欄**（不是清空）—— 註冊時生日與性別可以分開補
  ⚠ 性別在函式裡驗（回 `gender_invalid`），不是丟給 CHECK 拋 23514
```

### 🔴 身分與簡訊驗證（2026-08-30 · **全部只給 service_role**）

```
otp_request_tx(p_org_id, p_phone, p_purpose, p_line_user_id)      → 產碼 ＋ 三道限流
otp_verify_tx(p_org_id, p_phone, p_code, p_purpose)               → 驗碼（5 次上限）
phone_recently_verified_tx(p_org_id, p_phone, p_line_user_id, p_purpose) → 15 分鐘內驗過？
otp_consume_tx(p_org_id, p_phone, p_line_user_id, p_purpose, p_member_id) → 用掉 ＋ 蓋章
claim_member_by_phone_tx(p_org_id, p_phone, p_line_user_id, p_purpose='register')
set_member_phone_tx(p_org_id, p_line_user_id, p_phone)
get_member_by_line_tx(p_org_id, p_line_user_id)                   → whoami（手機遮罩）
phone_in_use_tx(p_org_id, p_phone, p_line_user_id)                → ⏳ 目前沒有人呼叫
register_member_tx(...)                                           → 🔴 2026-08-30 收回 anon
```

🔴 **這九支一律 `只給 service_role`，前端一個都叫不動。**
  它們每一支不是「改你是誰」就是「決定要不要把一個帳號交給你」——
  唯一的入口是 Edge Function `line-login`（驗過 LINE 簽章之後才碰得到）。
  ⚠ 收的時候**兩個方向都要收**（硬規則 2.6／2.6b）：
  `revoke from public`（舊函式的 PUBLIC 繼承）＋
  `revoke from anon`（新函式的 default privileges 明確授權）。

🔴 **`get_my_profile_tx` 回的是完整手機，不是遮罩**（2026-08-30 下午改回來）。
  它一度做成 `phone_masked`（`0910***736`），當天就換掉 ——
  遮罩答不出「**這是我的哪一支**」，而那是個人設定顯示它的唯一用途。
  ⚠ 代價：這支是 **anon ＋ 前端送 `p_member_id`** ⇒ 知道某人的 member uuid
    就查得到他的手機。**已知並接受的取捨**（它本來就已經回生日與性別了），
    待辦 14 改吃 `auth.uid()` 之後歸零。
  ⚠ **`get_member_by_line_tx`（whoami）仍然是遮罩的** —— 那條路上沒有畫面
    在讀它。兩支的行為不同是刻意的，不是漏改。

📌 **`phone_in_use_tx` 現在沒有任何呼叫端。**
  它原本給註冊第 2 步「邊打邊查這支號碼有人用嗎」，
  2026-08-30 整個拿掉 —— 那個訊息是死路（**真正的號碼主人也被擋在門外**），
  而且它本身是一個「有 LINE 就能一直問某支號碼是不是會員」的查詢器。
  ⚠ 先留著不刪：它是**唯一**「不會順手建立帳號」的手機查詢，
  日後 POS 幫客人註冊時很可能會用到。**但下次盤點死碼時要重新問一次。**

### 🆕 段位（2026-08-31）

> 🔴 **規則以《決策紀錄》第二十三節為準。** 這一段只寫「資料庫裡實際是什麼」。
> ⚠ 2026-08-31 當天做過兩版：先是我憑對 LOL 的印象做的 Elo 版（已作廢），
>   當天改成拍板的**分段正和**。`apply_session_results_tx` 已刪除。

```
apply_session_rounds_tx(p_session_id, p_rounds)     🔴 只給 service_role
  p_rounds = [ [ {"member_id":"…","finish_rank":1}, …四人 ], …一將一個陣列 ]
  一將一將依序套用 → 寫 finish_rank/score_points/rating_after → 更新 rating/rank
  🎓 **人生第一場走 `placement` band**（2026-09-01）：+30/+15/+10/+5，不會扣分
     ⚠ 判準：`not exists (有別的 session 的 finish_rank)`，**不是 `rating_games = 0`**
       · `rating_games` 每季歸零 ⇒ 會變成每季送一次
       · 它逐將遞增 ⇒ 同一場的第 2 將就不算了，承諾只兌現一半
     ⚠ `finish_rank` 是整場收尾才寫的 ⇒ 判斷不會被這一場自己汙染
  🛡 銅／銀／金夾在**大階**下限（會掉小階、不會掉大階）
  ⚠ 未滿 2 將 → too_few_rounds　｜　不是四人 → need_four_players
  ⚠ 冪等：任一人已有 finish_rank → already_applied（重按不會再扣一次分）
  ⚠ 名次必須剛好是 1..n（不接受並列、不接受跳號）
reset_season_ratings_tx(org, season, drop_tiers=2)  🔴 只給 service_role
  先記冠軍 → 所有人降 2 大階 → 夾在下限 0　｜　同一季只能結一次
  🔴 **2026-09-01 起不能再寫死 360** —— 那個寫法能成立是因為六個大階以前都 180 寬，
     現在銅牌是 145。改成 **`目前大階的 min − 往下 N 階的 min`**，依他當下的段位算。
     ```
     鑽石 I 820 → 685−325=360 → 460 = 金牌 I     ✅ 真的降兩階
     銀牌 IV 145 → 只剩一階可降 → 145−0=145 → 0   ✅ 夾在下限
     ```
  ✅ 2026-09-01：季別不在 rank_seasons → season_not_found
     （在此之前 p_season 是**呼叫端隨手打的字串**，打錯不會有人知道）
member_opponents_tx(member_id) → int  🔴 anon 與 PUBLIC 都收掉，只給 service_role
  🆕 2026-09-02。**「本季不同對手數」全系統唯一的一份定義。**
  🔴 在此之前那段查詢**只寫在 `member_rank_tx` 裡**，而 Hero 也要同一個數字
    ⇒ 複製一份就是兩份「本季」的定義（而它 9/1 才剛從「最近 50 場」改成「本季」）。
  ✅ 2026-09-01 視窗＝「**上次歸零之後**」（＝本季）
  ⚠ 過濾的是**我那一列**的 settled_at，不是對手那一列的
  🔴 它**自己會退化**，這是刻意的：
     有當季 → 當季開始｜沒當季但有過去的季 → 最後一季 ends_at｜一季都沒有 → 退回最近 50 場
     寫死「本季，沒有就不給大師」會在忘記建下一季時**靜靜把大師降成鑽石**
  ⚠ 那個 fallback 的 `limit 50` 是**視窗大小**，跟門檻 `min_opponents`
    **是兩件事**，數字剛好一樣是巧合。

member_rank_tx(member_id) → text  anon ✅  含大師的對手多樣性判斷
  ✅ 2026-09-02 起只問 `member_opponents_tx` 的結果，不自己查
get_my_rank_tx(org, member) → jsonb anon ✅  成績頁 Hero 用（含大師的對手多樣性）
  ✅ 2026-09-01 多回 `season`（code/label/starts_at/ends_at/days_left），
     **未定位的人也有** —— 那顆膠囊跟他有沒有段位無關
  ✅ **2026-09-02 多回 `opponents` / `opponents_need`，但只在鑽石熊 I 以上**。
     🎯 在爬到那裡之前，大師熊的條件完全不影響他 ——
       提早顯示只是一個看不懂而且令人焦慮的數字（「不同對手 0 / 50」）。
     ⚠ 門檻是**算出來的**（最高 auto 階 ＋ 它最後一個小級的位移 = 820），
       **不要寫死** —— 那個數字 9/1 才因為銅牌熊調整而從 815 變過一次。
     ⚠ 前端靠「這兩個鍵在不在」決定顯不顯示，**不自己判斷段位**
  ⚠ 沒有涵蓋現在的季別時 `season` 是 **null**，前端就不畫膠囊。
     **不要退回上一季** —— 客人沒有辦法知道那一季已經結束了
current_season_tx(org)        → jsonb 🔴 anon 與 PUBLIC 都收掉，只給 service_role
rating_window_start_tx(org)   → timestamptz 🔴 同上
  ⚠ 兩支都只被 DEFINER 函式從內部呼叫（呼叫端權限不會被檢查，所以不用授權）
rank_detail_tx(rating)    → jsonb anon ✅
  小級：rank / tier / sub / band / tier_min / progress / to_next / at_top
  大階：next_tier / to_next_tier / tier_progress   ← Hero 的進度條用這一組
rank_from_rating(rating)  → text  anon ✅  只是取 rank_detail_tx 的 rank
```

🔴 **名次只給 service_role**：那是店員登記的**事實**，不是客人可以宣告的。
  讓前端叫得動就等於「自己填自己第一名」（同待辦 40 的稱號那個病）。
  ⏳ 店員登入（待辦 20）做好之後 POS 包一層 DEFINER 呼叫；
  名次的最終來源是**電子計分**（決策紀錄二十四）。

### 🔴 兩條容易搞混的降階規則

| | 銅／銀／金 | 白金以上 |
|---|---|---|
| **賽季中** | 🛡 **不掉階**（扣分後夾在當前階的下限） | ✅ 會掉 |
| **賽季末** | ✅ **降 2 大階** | ✅ 降 2 大階 |

🎯 **賽季中的保護不需要 `peak_rating`** —— 規則是「不掉階」的話，
  當前分數本身就記著他到過哪一階（因為他掉不出去），夾在當前階下限即可自我維持。
⚠ **階內仍然可以降小級**（I→II→III→IV）。
⚠ **band 會在一場之內重算** —— 白金掉到金牌之後，下一將吃的是低段的 −20 不是 −30。
⚠ **大階寬度從主檔算，不要寫死 180** —— 每階 45 一定會調。

### 🎯 小級與大階是兩組數字，不要混用

| | 用在哪 |
|---|---|
| **小級**（`progress` / `to_next`） | 標題的「金牌熊 **II**」—— 動得比較頻繁，細顆粒回饋 |
| **大階**（`tier_progress` / `to_next_tier`） | **成績頁 Hero 的進度條與副標** |

🔴 **進度條一定要用大階**：獎勵是小熊，而**小熊只在大階換** ——
  進度條填滿卻什麼都沒發生，是最糟的一種回饋。
⚠ **進度條與副標必須同一個維度**，一個講小級一個講大階的話，
  條滿了字還說「還差 90 分」，那看起來就是壞的。
⚠ `next_tier` **要看全部的階**（含 `auto=false` 的大師熊）——
  客人爬到鑽石 I 之後仍然要看得到「大師熊」這個目標。

### 🎯 認領的分級（`claim_member_by_phone_tx`）

| 舊帳號的狀態 | 自助 | 回傳 |
|---|---|---|
| 已經綁在**你自己**的 LINE 上 | ✅ | `already_yours`（**排在驗證檢查之前** —— 見下） |
| 手機**驗過** | ✅ | `claimed` |
| 未驗 ＋ 沒訂單也沒餘額 | ✅ | `claimed` |
| 未驗 ＋ **有訂單或有餘額** | 🔴 | `staff_required` |
| 已綁**別的** LINE | 🔴 | `line_bound_elsewhere` |
| 你的 LINE 已經有別的會員 | 🔴 | `merge_required` |

🔴 **`already_yours` 與 `unchanged` 必須排在驗證檢查之前。**
  驗證碼**用過一次就消耗**，排在後面的話雙擊的第二次會拿到 `not_verified`
  —— 客人看到「成功的那一次顯示失敗」。
  **冪等不可以依賴一個會被用掉的東西。**
  ⚠ 那不是洩漏：它只認得出「這個帳號已經綁在你自己的 LINE 上」，
  而 `whoami` 開機時早就告訴他了。

✅ ~~沒有「改手機」的 RPC~~ → **`set_member_phone_tx` 已於 2026-08-30 建立**
  （待辦 36 的 D2）。舊號碼是什麼**不重要** —— 你證明的是「我控制這支新號碼」。
  驗不了（手機已經不在手上）才要找店員。

### POS 專用

```
pos_member_detail_tx / pos_search_members_tx / pos_add_member_note_tx
list_products_tx / list_fee_menu_tx / list_daypass_tx / list_stakes_tx / list_stake_levels_tx
list_stores_tx / get_store_detail_tx / get_order_tx
```

### 總部後台專用（★ 2026-09-08 新增四支）

```
admin_list_products_tx()                        STABLE   · authenticated ✅ anon ❌
admin_upsert_product_tx(p_id, p_sku, p_name, p_category, p_subcategory,
                        p_revenue_type, p_tracks_stock, p_unit_price,
                        p_unit_cost, p_stock_qty, p_is_active, p_is_available,
                        p_spec default null)          ★ 2026-09-10 加第 13 個參數
admin_set_product_active_tx(p_id, p_is_active)
admin_delete_product_tx(p_id)
admin_remove_avatar_tx(p_member_id, p_reason, p_block)   （既有）
```

🔴 **四支都帶 `can('product.write')`，而且 org 與操作者都不由呼叫端宣告**
（`current_org_id()` / `current_staff()`）。收 `p_staff_id` 的話，
登入的人可以填別人的 id —— **那比沒有稽核更糟**（它看起來有，而且指向錯的人）。

🎯 **這一批換到的是兩件看不到的事**：
- **稽核**：`created_by` / `updated_by` 由後端寫。在此之前 **9 筆商品全是 null**，
  改價格完全沒有紀錄，而且**不可回溯**。
- **`is_system` 保護**：在此之前那道牆**只存在於 `Products.jsx` 的一個 `if`**，
  資料庫端沒有觸發器也沒有約束。停用系統商品會讓開桌回 `product_not_found`，
  而**那個錯誤訊息不會指向後台**。
  ⇒ 系統商品：不可停用、不可刪除、不可改貨號；**品名與價格可以改**（調檯費是正當的）。

🔴 **`p_spec` 放在參數列最後而且給預設值，那兩件事都是刻意的**（2026-09-10）：
Postgres 要求有預設值的參數排在後面，而這樣也順便是 **expand-safe** ——
**那份 SQL 可以在前端部署之前先跑**，舊的前端不送它照樣能用。
⚠ 加參數 ＝ **改簽名** ⇒ 要 `DROP` ＋ 重建 ⇒ **GRANT 會被一起丟掉**（硬規則 2）。
那份檔案結尾補回 `authenticated, service_role`，驗證段第 ⑦ 格專門盯這件事：
**只驗「函式在」的話，一支沒人叫得動的函式也會讓其他格變綠，而後台會當場壞掉。**

⚠ **`admin_list_products_tx` 不是 `list_products_tx`** —— 後者是 **POS** 的清單：
濾掉停用與 `is_available`、排除 `SVC-TBL-%`。
兩個需求不同，所以是兩支，**不要加參數把它變成兩用**。
📌 **`list_products_tx` 2026-09-10 從 7 個鍵變 9 個**（`CREATE OR REPLACE`，簽名沒變）：
加了 **`spec`**（商品卡與購物車那一行）與 **`subcategory`**（結帳頁的商品分頁讀它）。
🔴 前端拿不到 `subcategory` 就分不了頁，而症狀是**所有商品掉進「其他」分頁**
（不報錯、點得到、也結得了帳）—— 所以那支 SQL 的驗證段有一格專門盯它。

⏳ **`products_org_write` 那條 ALL policy 還留著**（expand → migrate → contract
的中間態）。前端已切走，但要等部署驗證過才 contract。
✅ 已查證**沒有任何函式在寫 `products`**，所以日後拿掉是安全的。

### 主檔 / 身分 / 系統

```
list_member_tiers_tx()          無參數
list_product_taxonomy_tx()      無參數
list_topup_plans_tx(p_org_id, p_store_id)
current_org_id() / current_member_id() / current_staff()
migi_jwt_uuid()          STABLE · authenticated ✅ anon ❌ · 2026-09-04 新增
migi_jwt_line_id()       STABLE · authenticated ✅ anon ❌ · 2026-09-04 新增
  「這個 JWT 代表哪一個 LINE 帳號」。與 `migi_jwt_uuid()` 是**一對**，
  合起來就是**身分解析那一層** —— 三支身分函式都只透過它們讀 JWT。
  ① `app_metadata.line_user_id`（走 Supabase Auth 之後的形狀）
  ② `sub` 不是 uuid ⇒ 它本身就是 LINE id（今天的形狀）
  🔴 **一定要 `app_metadata` 不可以是 `user_metadata`** ——
    後者**客戶端自己就能改**（`supabase.auth.updateUser({ data: … })`），
    讀它等於「輸入任何 line_user_id 就能變成他」。
    ⚠ 兩者在 JWT 裡長得幾乎一樣，**而其中一個是完整的身分偽造**。
  ⚠ 用「不是 uuid」判斷而不是比對 `^U…` 的格式 ——
    格式寫死會在 LINE 改格式那天壞掉，而症狀是**所有人都登不進去**。
  🎯 為什麼現在就包：查出 Supabase 用 **ES256（非對稱）**
    ⇒ Edge Function 不能自簽 JWT ⇒ 只能走 Supabase Auth
    ⇒ **`sub` 一定會變成 uuid**。包了之後那個變動只要改這一支。
can(p_perm text)         DEFINER · authenticated ✅ anon ❌ · 2026-09-04 新增
has_store_access(p_store_id)   DEFINER · authenticated ✅ anon ❌
  🔴 2026-09-04 修：原本是 `cs.role = 'hq'`，**漏掉了 `owner`**
    （`staff_role_check` 允許 floor/manager/hq/owner）
    ⇒ 一個 role='owner'、store_id=null 的老闆**什麼店都進不去**。
  ✅ 修法不是「把 owner 也加進去」（那會是**第三份**「誰是最高權限」的定義），
    而是改呼叫 `can('store.all')` —— 從此只有一份。
  ⚠ 這條 **0 個 policy 在用**，所以改它零風險 ——
    **但那也正是它能錯這麼久沒被發現的原因。**
get_staff_by_line_tx(p_org_id, p_line_user_id)
  DEFINER · **只有 service_role**（anon/PUBLIC/authenticated 全收）· 2026-09-04 新增
  給 Edge Function 問「這個 LINE 是哪位店員」，形狀比照 `get_member_by_line_tx`。
  🔴 **不可以用 `current_staff()` 代替** —— 那支讀 `auth.jwt()`，
    而 Edge Function 手上只有驗過簽的 `sub`，沒有 JWT context。
  ⚠ 刻意**不回傳 `auth_uid`** —— 那是另一條登入路徑（Email）的憑據。
  🎯 授權收得夠緊的實證：用 MCP（`supabase_read_only_user`）呼叫它會拿到
    `permission denied` —— **連唯讀的 DB user 都叫不動**。
grant_staff_tx(p_member_id, p_store_id, p_role, p_name) / revoke_staff_tx(p_staff_id)
  🔴 **2026-09-05 加了 `p_name`，而且它是必填的**（不給回 `name_required`）。
    在此之前這支拿 `members.display_name`（LINE 暱稱）當預設值填進 `staff.name`
    ⇒ **POS 側邊欄顯示的是客人看到的暱稱，不是員工的真實姓名**。
  🔴 而且舊版是 `name = coalesce(name, v_name)`（已經有名字就不改）
    ⇒ **「改名」這個動作在這支函式裡做不到**。現在直接用傳進來的值。
  ⚠ **不給預設值是刻意的** —— 「店員叫什麼」不該有一個猜出來的答案。
list_staff_tx(p_org_id)   ← 2026-09-05 新增，`can('ops.read')`
  🎯 **存在的唯一理由是 `last_sign_in_at`** —— 它在 `auth.users`，
    不在 `public` schema，所以前端查不到。
    而那一欄是**抓殭屍帳號**（離職半年沒人記得收回）唯一會露馬腳的地方。
  📌 其餘欄位 migi-admin 本來就查得到（它有 Email Auth ＋ hq 身分）。
next_doc_no(p_org_id, p_store_id, p_doc_type)
log_app_event_tx(p_org_id, p_member_id, p_event, p_props, p_client_ts, p_store_id)
dev_reset_test_data_tx(p_reset_balance) / dev_set_test_balance_tx(p_display_name, p_balance)
migi_norm_nickname(p text)
migi_norm_phone(p text)   INVOKER · anon ✅ · 2026-08-28 新增
  去掉所有非數字 → `+886`／`886` 開頭補回 `0` → 必須符合 `^09\d{8}$`，否則回 null
  ⚠ **`register_member_tx` 在「查詢之前」與「寫入之前」都會正規化** ——
    所以客人填 `0912-345-678` 找得到用 `0912345678` 註冊的舊帳號。
    那正是情境 C（換 LINE 帳號）唯一的橋。
```

### 發票

```
create_invoice_draft_tx(p_order_id, p_idempotency_key)
mark_invoice_issued_tx(...) / mark_invoice_failed_tx(...) / void_invoice_tx(...)
```
🔴 全部存在但 **POS 原始碼裡 `invoice` 一次都沒出現**，`invoices` 表 0 筆（待辦 13）。

### 觸發器函式（不要直接呼叫）

```
set_updated_at / prevent_org_change / create_wallet_for_member / set_is_test_from_store
trg_orders_set_no / trg_topup_set_no / trg_coupon_set_code
trg_members_norm_display_name / trg_orders_touch_member_visit
app_events_no_mutate / payments_no_mutate / block_txn_mutation
```
