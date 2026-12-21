/* ============================================================
   order-bot —— 「叫貨小幫手」（另一個 LINE 官方帳號，不是客人用的 MIGI 咪吉麻將）
   2026-12-15 建立 · MIGI 咪吉麻將

   使用者：「我開一個官方帳號，名稱：叫貨小幫手」→ 邀進跟廠商的 LINE 群組，採購單按「傳到叫貨群組」就替人把叫貨內容傳進去。
   則數算在叫貨小幫手自己的額度（傳到群組：群組有幾個人就算幾則），不吃客人成桌通知的額度。

   這一支做三件事，看請求是誰打來的：

   ① LINE 打來的（帶 X-Line-Signature）
      · join   叫貨小幫手被邀進群組 → 問 LINE 這個群組叫什麼 → 記進資料庫（order_bot_group_tx）→ 在群組裡回一句（回覆不扣則數）
      · leave  被請出群組 → 標成已離開
      其餘事件一律不理（群組裡的對話內容不讀、不存）。
      🔴 每一個請求先驗簽名（用叫貨小幫手那個頻道的 Channel secret）；簽名不對直接 401。

   ② 管理後台打來的（帶登入的 Authorization）：{ po_id }
      用「按的人自己的登入」叫 admin_inv_po_send_info_tx ——
      這張單他能不能看、能不能傳（等執行長核准與已取消的不行）、傳什麼字、傳到哪個群組，**全部由資料庫決定**，
      這裡只收一個採購單的 id，不收文字也不收群組。傳成功才記一筆（order_bot_sent_tx）。

   ③ 管理後台打開供應商頁：{ refresh_store } → 問 LINE 每個群組現在叫什麼，改過名的更新（群組改名 LINE 不會通知）。

   ── 部署 ────────────────────────────────────────────
   先跑 sql/applied/2026-12-15_叫貨小幫手_群組叫貨.sql
   Supabase Dashboard → Edge Functions → 新增 `order-bot` → 貼上 → **Verify JWT 關掉**（LINE 不會帶登入憑證；後台那條路這支自己驗）→ Deploy
   Secrets（叫貨小幫手那個頻道的，LINE Developers → Messaging API 頻道）：
     LINE_ORDER_SECRET = Basic settings 的 Channel secret
     LINE_ORDER_TOKEN  = Messaging API 分頁最下面的 Channel access token（long-lived，按 Issue）
     🔴 不是 LINE_MESSAGING_SECRET／LINE_MESSAGING_TOKEN（那兩個是客人用的官方帳號），也不是 LINE_CHANNEL_SECRET（店員登入）
   LINE Developers → 叫貨小幫手 → Messaging API 分頁：
     Webhook URL 填 https://roksgepxxmcewlkshtzn.supabase.co/functions/v1/order-bot → Verify → 打開 Use webhook
     Allow bot to join group chats → Enabled（預設是關的，不開就邀不進群組）
   LINE Official Account Manager → 回應設定：自動回應訊息、加入好友的歡迎訊息都關掉（不然它會在廠商群組裡亂回話）
   🔴 secret 與 token 只放 Secrets，不要貼進程式碼、SQL 或對話。
   ============================================================ */

const SUPABASE_URL = Deno.env.get('SUPABASE_URL')!
const SERVICE_KEY = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!
const ANON_KEY = Deno.env.get('SUPABASE_ANON_KEY')!
const CHANNEL_SECRET = Deno.env.get('LINE_ORDER_SECRET') ?? ''
const LINE_TOKEN = Deno.env.get('LINE_ORDER_TOKEN') ?? ''

const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
}
const json = (b: unknown, s = 200) =>
  new Response(JSON.stringify(b), { status: s, headers: { ...CORS, 'Content-Type': 'application/json' } })

const callRpc = async (key: string, bearer: string, fn: string, args: Record<string, unknown>) => {
  const r = await fetch(`${SUPABASE_URL}/rest/v1/rpc/${fn}`, {
    method: 'POST',
    headers: { apikey: key, Authorization: `Bearer ${bearer}`, 'Content-Type': 'application/json' },
    body: JSON.stringify(args),
  })
  const body = await r.json().catch(() => null)
  if (!r.ok) throw new Error(`${fn} ${r.status} ${JSON.stringify(body)}`)
  return body
}
const asService = (fn: string, args: Record<string, unknown>) => callRpc(SERVICE_KEY, SERVICE_KEY, fn, args)
// 用「按的人自己的登入」叫（權限要以他的身分問）
const asUser = (token: string, fn: string, args: Record<string, unknown>) => callRpc(ANON_KEY, token, fn, args)

const line = (path: string, init: RequestInit = {}) =>
  fetch(`https://api.line.me${path}`, {
    ...init,
    headers: { Authorization: `Bearer ${LINE_TOKEN}`, ...(init.headers ?? {}) },
  })

// 簽名：base64(HMAC-SHA256(channel secret, 原始 body))；逐字比對用固定時間
async function signatureOk(raw: string, sig: string | null): Promise<boolean> {
  if (!sig || !CHANNEL_SECRET) return false
  const key = await crypto.subtle.importKey(
    'raw', new TextEncoder().encode(CHANNEL_SECRET), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign'])
  const mac = new Uint8Array(await crypto.subtle.sign('HMAC', key, new TextEncoder().encode(raw)))
  const want = btoa(String.fromCharCode(...mac))
  if (want.length !== sig.length) return false
  let diff = 0
  for (let i = 0; i < want.length; i++) diff |= want.charCodeAt(i) ^ sig.charCodeAt(i)
  return diff === 0
}

// 這個群組現在叫什麼（問名稱不算訊息則數）；問不到回 null
async function groupNameOf(groupId: string): Promise<string | null> {
  try {
    const r = await line(`/v2/bot/group/${encodeURIComponent(groupId)}/summary`)
    return r.ok ? ((await r.json()) as { groupName?: string }).groupName ?? null : null
  } catch { return null }
}
/* 群組改名 LINE 不會通知 ⇒ 在「會看到名字的時候」更新（12-15 使用者問多久更新一次）：打開供應商頁、傳叫貨單。
   只改名字那一欄（不走 join，不動加入時間）。回傳最新的名字；問不到或寫不進去就沿用舊的 */
async function syncName(groupId: string, old: string | null): Promise<{ name: string | null; changed: boolean }> {
  const name = (await groupNameOf(groupId))?.trim().slice(0, 120) || null
  if (!name || name === old) return { name: old, changed: false }
  const r = await fetch(`${SUPABASE_URL}/rest/v1/line_bot_groups?group_id=eq.${encodeURIComponent(groupId)}`, {
    method: 'PATCH',
    headers: { apikey: SERVICE_KEY, Authorization: `Bearer ${SERVICE_KEY}`, 'Content-Type': 'application/json', Prefer: 'return=minimal' },
    body: JSON.stringify({ name, updated_at: new Date().toISOString() }),
  })
  if (!r.ok) console.error('[order-bot] 群組名稱寫不進去', r.status, await r.text())
  return { name, changed: r.ok }
}

type LineEvent = { type: string; replyToken?: string; source?: { type?: string; groupId?: string } }

// ① LINE 打來的
async function onLineEvent(ev: LineEvent) {
  const groupId = ev.source?.type === 'group' ? ev.source.groupId : undefined
  if (!groupId) return                       // 一對一聊天、多人聊天室都不理：叫貨只傳群組
  if (ev.type === 'join') {
    const name = await groupNameOf(groupId)   // 拿不到照樣記，後台會顯示「沒有名稱的群組」
    await asService('order_bot_group_tx', { p_group: groupId, p_name: name, p_event: 'join' })
    if (ev.replyToken) {
      // 回覆訊息不扣則數。一句話讓群組裡的人知道它是做什麼的
      const r = await line('/v2/bot/message/reply', {
        method: 'POST', headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ replyToken: ev.replyToken, messages: [{ type: 'text', text: '大家好，我是 MIGI 叫貨小幫手。之後的叫貨單會由我傳到這個群組。' }] }),
      })
      if (!r.ok) console.error('[order-bot] 加入群組後回覆失敗', r.status, await r.text())
    }
  } else if (ev.type === 'leave') {
    await asService('order_bot_group_tx', { p_group: groupId, p_name: null, p_event: 'leave' })
  }
}

/* 🆕 2026-12-22 問 LINE 叫貨小幫手這個月的上限與已用則數（兩個介面都免費、不吃則數），回報進資料庫 ⇒ 後台「串接服務」看得到。
   傳完叫貨單、打開供應商頁時各問一次；問不到只記下原因，不影響叫貨 */
async function reportQuota() {
  try {
    const [q, u] = await Promise.all([line('/v2/bot/message/quota'), line('/v2/bot/message/quota/consumption')])
    if (!q.ok || !u.ok) {
      await asService('order_bot_quota_report_tx', { p_type: null, p_cap: null, p_used: null, p_error: `quota ${q.status}・consumption ${u.status}` })
      return
    }
    const quota = await q.json() as { type: string; value?: number }
    const usage = await u.json() as { totalUsage: number }
    await asService('order_bot_quota_report_tx', { p_type: quota.type, p_cap: quota.value ?? null, p_used: usage.totalUsage, p_error: null })
  } catch (e) {
    console.warn('[order-bot] 問不到推播額度', e)
  }
}

// ② 管理後台打來的
async function sendPo(token: string, poId: string) {
  let info: Record<string, unknown> | null = null
  try { info = await asUser(token, 'admin_inv_po_send_info_tx', { p_id: poId }) } catch (e) {
    console.error('[order-bot] 讀採購單失敗', e)
    return json({ ok: false, reason: 'forbidden', message: '請重新登入後再試' }, 200)
  }
  if (!info || info.ok !== true) return json(info ?? { ok: false, reason: 'load_failed', message: '讀不到這張採購單' })
  if (info.can_send !== true) return json({ ok: false, reason: 'bad_status', message: '等執行長核准或已取消的採購單不能叫貨' })
  const group = info.group as { id?: string; name?: string } | null
  if (!group?.id) return json({ ok: false, reason: 'no_group', message: '這家供應商還沒有設定叫貨群組' })
  const text = String(info.text ?? '')
  if (!text) return json({ ok: false, reason: 'no_text', message: '這張採購單沒有內容可以傳' })
  if (!LINE_TOKEN) return json({ ok: false, reason: 'not_ready', message: '叫貨小幫手還沒設定好（缺少金鑰）' })

  const r = await line('/v2/bot/message/push', {
    method: 'POST', headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ to: group.id, messages: [{ type: 'text', text }] }),
  })
  if (!r.ok) {
    const detail = await r.text()
    console.error('[order-bot] 傳到群組失敗', r.status, detail)
    // 429：這個月的則數用完了。400／403：通常是它已經不在群組裡
    if (r.status === 429) await reportQuota()
    const message = r.status === 429 ? '叫貨小幫手這個月的免費則數用完了，請改用「複製給廠商」'
      : `傳不進「${group.name ?? '群組'}」，叫貨小幫手可能已經不在群組裡了`
    return json({ ok: false, reason: r.status === 429 ? 'quota' : 'push_failed', message })
  }
  let sentAt: unknown = null
  try {
    const done = await asService('order_bot_sent_tx', { p_po: poId, p_staff: info.staff_id ?? null })
    sentAt = done?.sent_at ?? null
  } catch (e) { console.error('[order-bot] 已經傳出去，但紀錄沒寫進去', e) }
  const [name] = await Promise.all([
    syncName(group.id, group.name ?? null).then((x) => x.name).catch(() => group.name ?? null),
    reportQuota(),
  ])
  return json({ ok: true, group: name, sent_at: sentAt })
}

// ③ 管理後台打開供應商頁：更新這個機構每個群組的名字，回幾個變了。能綁定群組的人（總部、執行長）才做
async function refreshNames(token: string, store: string) {
  let b: { ok?: boolean; can_bind?: boolean; groups?: { id: string; name: string }[] } | null = null
  try { b = await asUser(token, 'admin_order_bot_tx', { p_store: store }) } catch { /* 下面一起擋 */ }
  if (!b || b.ok !== true || b.can_bind !== true) return json({ ok: false, reason: 'forbidden' })
  const [done] = await Promise.all([
    Promise.all((b.groups ?? []).slice(0, 50).map((g) => syncName(g.id, g.name).catch(() => ({ changed: false })))),
    reportQuota(),
  ])
  return json({ ok: true, changed: done.filter((x) => x.changed).length })
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS })
  if (req.method !== 'POST') return json({ ok: false, reason: 'method_not_allowed' }, 405)
  const raw = await req.text()

  // ① LINE 打來的：一定帶簽名
  const sig = req.headers.get('x-line-signature')
  if (sig) {
    if (!(await signatureOk(raw, sig))) return json({ ok: false, reason: 'bad_signature' }, 401)
    let events: LineEvent[] = []
    try { events = (JSON.parse(raw).events ?? []) as LineEvent[] } catch { /* 不是 JSON 就當沒有事件 */ }
    // 一個事件出錯不影響其他事件；一律回 200（不然 LINE 會一直重送同一批）
    for (const ev of events) {
      try { await onLineEvent(ev) } catch (e) { console.error('[order-bot] 事件處理失敗', ev.type, e) }
    }
    return json({ ok: true, n: events.length })
  }

  // ② 管理後台打來的
  const token = (req.headers.get('authorization') ?? '').replace(/^Bearer\s+/i, '')
  let poId = ''
  let store = ''
  try { const b = JSON.parse(raw); poId = String(b.po_id ?? ''); store = String(b.refresh_store ?? '') } catch { /* 下面一起擋 */ }
  if (token && /^[0-9a-f-]{36}$/i.test(store)) return await refreshNames(token, store)
  if (!token || !/^[0-9a-f-]{36}$/i.test(poId)) return json({ ok: false, reason: 'bad_request', message: '少了採購單' }, 400)
  return await sendPo(token, poId)
})
