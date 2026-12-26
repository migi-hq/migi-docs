# LINE 官方帳號開通步驟

> 2026-09-04 建。**照著做的順序**，不是說明文件。
>
> 🔴 為什麼獨立一份：CLAUDE.md 待辦 38 有完整的脈絡與理由，
> 但那是**一段長文** —— 實際操作時會漏掉其中一兩格，
> 而漏掉的通常是**第 5 步**（`Add friend option`）。
>
> 🎯 **為什麼優先做這一項**：它是四件待辦裡**唯一會被「等」卡住**的 ——
> 門市 QR 要印刷，而 QR 上的加好友 URL 需要官方帳號 ID。
> 其他三項的速度都由你控制。

---

## 🔴 截圖前先看一眼（2026-09-05 真的發生了）

LINE Developers 的 **Basic settings** 頁面下方有兩樣東西：

```
Channel secret          ← 🔴 拿到它就能簽發 access token
Channel access token    ← 🔴 拿到它就能用你的官方帳號發訊息
```

⚠ 2026-09-05 截圖問問題時**把 Channel secret 拍進去了**。
🎯 補救很簡單（那一行右邊有 `Issue` 重新簽發，舊的立刻失效），
而且**當下按零成本** —— 那個 channel 還沒有任何東西在用它。
🔴 但如果是**已經接上 webhook 之後**才發現，換 secret 就要同步改設定，
而漏改的症狀是「webhook 驗簽失敗」——**訊息安靜地不會進來**。

→ **截圖那幾頁時先往上捲，或只框上半部。**

---

## 🔴 開始之前：一個硬條件

**Messaging API channel 必須建在同一個 Provider（`咪吉有限公司`）底下。**

LINE 的 `userId` 是 **per-Provider 不是 per-channel** ——
同 Provider 的所有 channel，同一個人拿到同一個 `userId`；
**不同 Provider 會是兩個不同的值**。

而 `members.line_user_id` 只有一欄 ⇒ 分成兩個 Provider 的話，
同一個人在會員 App 與官方帳號會變成兩個 id，
**而且不會報錯，只是接不起來**。

---

## 步驟

### 1️⃣ 建立官方帳號（🔴 2026-09-05 更正：流程跟這份文件原本寫的不一樣）

🔴 **不能再從 LINE Developers Console 直接建 Messaging API channel。**
實際點下去看到的是：

> It's no longer possible to create Messaging API channels directly from
> the LINE Developers Console. To create a Messaging API channel, create a
> LINE Official Account using the Create a LINE Official Account button below,
> and then enable the use of the Messaging API on the LINE Official Account Manager.

⚠ 這份文件原本寫「`Create a new channel` → `Channel type: Messaging API`」——
**那是舊流程**，照著做會走進死路。
📌 順帶說明它為什麼會錯：那一段是 2026-09-04 憑對 LINE 後台的印象寫的，
**沒有實際點過**。同硬規則 3：猜錯的成本遠高於多問一次。

### 新的順序

```
① developers.line.biz → 咪吉有限公司 → Create a new channel → Messaging API
   → 會看到上面那段說明 → 按綠色的「Create a LINE Official Account」
② 跳到 LINE Official Account Manager（外部網站）→ 建立官方帳號
③ 回到 LINE Official Account Manager → 設定 → Messaging API → **啟用**
④ 啟用完，channel 才會出現在 LINE Developers Console 裡
```

### 🔴 第 ③ 步會問你要掛在哪個 Provider —— **一定要選「咪吉有限公司」**

**這是整份文件最關鍵的一格。**
LINE 的 `userId` 是 **per-Provider 不是 per-channel**：

```
同一個 Provider  → 同一個人在所有 channel 拿到同一個 userId
不同 Provider    → 同一個人會是兩個不同的值
```

而 `members.line_user_id` **只有一欄** ⇒ 選錯（或順手建了新的 Provider）的話，
同一個客人在會員 App 與官方帳號會是兩個 id，
**而且不會報錯，只是接不起來** —— 症狀是「推播永遠找不到人」。

⚠ 那一步**沒有「之後再改」這個選項**：Provider 綁定後不能搬。

### ⚠ 建立官方帳號時要填的（客人看得到的是這個）

| 欄位 | 建議 | 為什麼 |
|---|---|---|
| **帳號名稱** | `MIGI 咪吉麻將` | 🔴 **客人在 LINE 聊天列表看到的就是這個**，跟 channel 名稱不同 |
| 類別 | 娛樂／休閒 之類 | 影響 LINE 內部的分類，不影響功能 |
| 地區 | 台灣 | |

🔴 **帳號名稱不可含「LINE」或近似字串**（跟 channel 同一條規則）。

### 2️⃣ 記下官方帳號 ID

建立後在 channel 的基本設定裡會看到 `@` 開頭的 ID（例如 `@123abcde`）。

**加好友 URL 就是**：
```
https://line.me/R/ti/p/@官方帳號ID
```

📌 這個 URL **永遠不會失效**（官方帳號 ID 穩定），
不像 LIFF app 刪掉就讓所有印出去的 QR 全部作廢。
⇒ **門市 QR 要印的就是它。**

### 3️⃣ 決定回應模式

```
LINE Official Account Manager → 設定 → 回應設定
```

⚠ **有人要顧聊天室嗎？** 沒有的話：
- 聊天 → **關閉**
- 自動回應訊息 → 開（設一則「本帳號不提供文字客服，請洽門市」）
- Webhook → 現在不用開

🔴 硬規則 5.5：**需要有人每天維護的東西，先確認那個人存在。**
開著聊天而沒有人回，比關掉更傷。

### 4️⃣ 🔴 回到 LIFF 設定改 `Add friend option`

```
developers.line.biz → 咪吉有限公司 → MIGI 咪吉麻將
  → LIFF → 「MIGI 咪吉麻將」（會員端那個）
  → Add friend option：Off → **On (Normal)**
```

🔴 **這一格最容易漏，而漏了的後果最大。**
它讓「LINE 授權」與「加好友」**一步完成** ——
沒開的話，客人註冊完卻沒加好友，
⇒ **你有他的 id，但通知送不到他。**

⚠ **不要選 `On (Aggressive)`** —— 它會在同意畫面**之後**再開一個獨立畫面
強迫加好友，客人的第一印象變成被推銷。

✅ 已查證：**已經是好友的人不會多一步**（官方文件明寫，
只顯示「已加為好友」的狀態）⇒ 這一格開著對走「先加好友」
那條路的客人**完全沒有摩擦**。

⚠ POS 那個 LIFF（`MIGI POS`）**保持 Off** —— 店員不需要加官方帳號好友。

### 5️⃣ 設定加入好友的歡迎訊息

```
LINE Official Account Manager → 加入好友的歡迎訊息
```

🔴 **第一句就要給 LIFF 連結**，不要只寫「感謝加入」。

```
https://liff.line.me/2011312117-Zuul0Ndo
```

⚠ 那是**會員端**的 LIFF ID（不是 POS 那個）。

### 6️⃣ 圖文選單（Rich Menu）

🆕 2026-12-25 定稿（使用者：我要配桌、登入會員、開啟計分板、查看點數；六格、極簡線條圖示，第六格線上麻將）。
圖檔：`docs/_資產/MIGI客人_LINE/圖文選單.png`（2500×1686，由同資料夾的 `圖文選單.html` 產生）。

⚠ **會員 App 要先更新**（`?go=points`、`?go=me` 是 12-25 才加的），沒更新之前這兩格會停在成績頁。

LINE Official Account Manager（選 @254blful）→ 聊天室相關 → 圖文選單 → 建立：
版型選「**大型・六格**」，六格的動作都選「連結」（A、B、C 是上排由左到右，D、E、F 是下排）。

| 格 | 畫面 | 連結 |
|---|---|---|
| A | 我要配桌 | `https://liff.line.me/2011312117-Zuul0Ndo?tab=match&from=menu` |
| B | 開啟計分板 | `https://liff.line.me/2011312117-Zuul0Ndo?go=scoreboard&from=menu` |
| C | 我的成績 | `https://liff.line.me/2011312117-Zuul0Ndo?tab=stats&from=menu` |
| D | 查看點數 | `https://liff.line.me/2011312117-Zuul0Ndo?go=points&from=menu` |
| E | 登入會員 | `https://liff.line.me/2011312117-Zuul0Ndo?go=me&from=menu` |
| F | 線上麻將 | `https://liff.line.me/2011312117-Zuul0Ndo?go=friendly&from=menu`（好友練習賽頁，開一場時選「線上開打」） |

選單列文字「MIGI 選單」、預設顯示方式「顯示」、使用期間結束日填遠一點（到期選單會消失）。

· 連結**不要**再加 `src=line_oa`：手機上只記最後一次來源，會把店員推薦 QR 帶來的客人蓋成「官方帳號」。
· 電腦版 LINE 看不到圖文選單（LINE 本身的限制），要用手機看。
· 點圖文選單不吃推播則數。
· **點擊統計**（2026-12-25 使用者）：LINE 後台自己有顯示次數與點擊率；網址的 `&from=menu` 讓 App 記一筆 `app_events` 的 `menu_open`
  （`props.item` ＝ 哪一格：match／scoreboard／stats／points／me／friendly，`props.registered` ＝ 點的人是不是會員）。只算有打開 App 的，一分鐘內同一格重開不重複算。
  統計時排除 `is_test`。在後台「CRM › App 使用分析」看。

所有連結都走 **LIFF URL**（不是 `app.migi.tw`）。

🎯 走 LIFF URL 客人才會**自動登入**（在 LINE 內免授權畫面）。
連 `app.migi.tw` 的話會變成外部瀏覽器，每次都要重新授權。

---

## 🔴 三個入口指向不同的網址（不要搞混）

```
門市 QR       → 加好友 URL（https://line.me/R/ti/p/@官方帳號ID）
                 → 歡迎訊息（含 LIFF 連結）→ 註冊
圖文選單      → LIFF URL（常駐入口，客人之後都從這裡回來）
朋友分享／廣告 → LIFF URL → 靠 Add friend option 補上加好友
```

🔴 **門市 QR 指的是「加好友」不是 LIFF。**
理由：**先加好友才保證推播送得到**，而配桌湊滿的通知是 MIGI 的核心。
QR 直接指 LIFF 的話，客人註冊完卻沒加好友 —— 你有他的 id 但通知不到他。
⚠ 代價是多一步 → 用**歡迎訊息第一句給 LIFF 連結**把它壓成零摩擦。

---

## 為什麼「是會員」不等於「能通知他」

| | |
|---|---|
| 客人用 LINE 登入 | ✅ 拿到 `line_user_id`，他是會員 |
| 你要推播給他 | 🔴 **他必須先加官方帳號好友**，否則送不到 |

對 MIGI 這件事很具體：配桌最關鍵的一則訊息是
**「你的牌局湊滿了 · 今晚 21:00 · 3 號桌」**。

App 內通知（`app_notifications`）要他打開 App 才看得到 ——
**而人不會沒事打開 App。**
⇒ 「湊滿了但當事人不知道」會直接讓配桌的價值垮掉。

---

## ⏳ 做完之後才輪到的

- **推播的程式碼**（Messaging API push）—— 那是另一批，要等
  `app_notifications` 決定哪些事件要推
- **官方帳號的認證**（藍勾）—— 要送審，而且可能要對得上公司登記名稱

---

## 7️⃣ 聊天室配桌（2026-12-26 做好，等啟用）

客人在一對一聊天按「我要配桌」⇒ 官方帳號回卡片，配桌、報名、自己開一桌、取消都在聊天室完成。
可以按的預覽：`docs/_資產/MIGI客人_LINE/聊天室開桌_互動預覽.html`。

```
啟用順序  ① ✅ 卡片用的圖 public/line-card/ 已上線（migi-web e3e0e9f）② ✅ 跑 SQL 官方帳號聊天室配桌（12-26）
          ③ ✅ 重新部署 line-webhook（Verify JWT 照舊關）；LINE 後台「自動回應訊息」關掉、Webhook 維持開
          ④ 自己在聊天室「打字」我要配桌（12-26 試過會回卡片；卡片按鈕會不會自己收起選單還沒確認）
          ⑤ 圖文選單 A 格「我要配桌」接到聊天室 —— 現在還是「連結」，直接打開 App
```

- 🔴 自動回應訊息沒關的話，會先跳一句「本帳號無法個別回覆」再跳卡片。
- 圖文選單打開時佔半個螢幕，會蓋住卡片上半部。卡片按鈕帶 `closeRichMenu`（LINE 12.6 以上）按了會收起；
  後台設定的「文字」動作沒有這個功能，所以 A 格要收得起來得改由程式建立圖文選單（圖與六格不變），等 ④ 確認有效再做。

- 卡片長相與規則全在資料庫 `line_chat_tx`；改字、改版面跑 SQL 就好，不用重新部署。報名、開桌、退出叫的是 App 那幾支函式，規則只有一份。
- 都是「回覆訊息」，不吃每月則數。最後一位在聊天室報名湊滿時直接給成桌卡片，他那一則推播就不送（省一則）；沒傳成功會放回去改用推播。
- 門市：有設預設的用預設 → 沒設但打過的用最近打的 → 都沒有列自由店。還沒人報名的桌寫「開放報名」。
- 送出去的卡片不會自己變：標題右上角寫「HH:MM 更新」，按「看目前人數」回一張最新的（免費）。中途有人加入不通知，湊滿才通知。
- LINE 內建的快捷按鈕（輸入框上方那排）顏色不能改，所以積分、時間放在自己的小卡片裡。
- LINE 卡片只收 JPG、PNG：上傳的照片是 webp 的會員顯示小熊。
- 點擊統計：`menu_open` 改由資料庫記（props.via = chat），後台「App 使用分析」照樣看得到；報名記 `match_join`、開桌記 `table_open`。
