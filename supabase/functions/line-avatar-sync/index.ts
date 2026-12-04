/* ============================================================
   line-avatar-sync —— 替很久沒開 App 的會員更新 LINE 大頭貼網址
   2026-12-04 建立 · MIGI 咪吉麻將

   為什麼要有它：
   · 頭像用「LINE 大頭貼」的會員，資料庫存的是 LINE 給的圖片網址。
     本人在 LINE 換照片之後，舊網址就失效（404）。
   · 會員自己開 App 時會順手更新（migi-web 的 autoSyncLineAvatar，一天一次）——
     但很久沒開 App 的人永遠不會更新，而他們會出現在排行榜上，
     每一位打開成績頁的客人都會載不到那幾張圖（2026-12-04 查到 5 位、近兩週 20 位客人碰到）。
   ⇒ 這支每天由排程叫一次，用官方帳號查「這位好友現在的大頭貼」，有變就更新。

   誰會叫它：pg_cron `line-avatar-sync`（每天一次，經 _line_avatar_kick 用 pg_net 打過來）
   header 帶 `x-migi-worker-key`，取名單與回報時資料庫自己比對 vault 那一份（同 line-push）
   ⇒ 這支**不用開 Verify JWT**；鑰匙不對只會拿到空名單，什麼都不會改。

   每一位的流程：
   ① GET /v2/bot/profile/{userId}（取得好友個人資料，免費、不吃推播則數）
      200 ⇒ 有 pictureUrl 回 ok（資料庫比對有變才更新）；沒有 pictureUrl 回 no_picture
      404 ⇒ not_friend（沒加官方帳號好友或封鎖了，查不到，維持原樣）
   ② line_avatar_report_tx 回報；網址檢查（只收 LINE 自己的 CDN）在資料庫做（set_line_avatar_tx）

   ── 部署 ────────────────────────────────────────────
   Supabase Dashboard → Edge Functions → 新增 `line-avatar-sync` → 貼上 → **Verify JWT 關掉** → Deploy
   Secrets：沿用 line-push 的 LINE_MESSAGING_TOKEN（不用新增）
   ⚠ SUPABASE_URL / SUPABASE_SERVICE_ROLE_KEY 由平台自動注入。
   ============================================================ */

const SUPABASE_URL = Deno.env.get('SUPABASE_URL')!
const SERVICE_KEY = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!
const LINE_TOKEN = Deno.env.get('LINE_MESSAGING_TOKEN') ?? ''

const BUDGET_MS = 50_000   // 一次最多跑 50 秒；沒查完的明天接著查（名單會先給最久沒查的）
const BATCH = 50

const json = (b: unknown, s = 200) =>
  new Response(JSON.stringify(b), { status: s, headers: { 'Content-Type': 'application/json' } })

const rpc = async (fn: string, args: Record<string, unknown>) => {
  const r = await fetch(`${SUPABASE_URL}/rest/v1/rpc/${fn}`, {
    method: 'POST',
    headers: {
      apikey: SERVICE_KEY,
      Authorization: `Bearer ${SERVICE_KEY}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify(args),
  })
  const body = await r.json().catch(() => null)
  if (!r.ok) throw new Error(`${fn} ${r.status} ${JSON.stringify(body)}`)
  return body
}

type Cand = { member_id: string; line_user_id: string }
type Result = { result: 'ok' | 'no_picture' | 'not_friend' | 'error'; url?: string; detail?: string; stop?: boolean }

async function lookup(c: Cand): Promise<Result> {
  let res: Response
  try {
    res = await fetch(`https://api.line.me/v2/bot/profile/${encodeURIComponent(c.line_user_id)}`, {
      headers: { Authorization: `Bearer ${LINE_TOKEN}` },
    })
  } catch (e) {
    return { result: 'error', detail: 'network: ' + String(e) }
  }
  if (res.status === 404) return { result: 'not_friend' }
  if (res.status === 401 || res.status === 403) {
    // token 錯了或被撤銷 —— 每一位都會一樣，這一輪直接停
    return { result: 'error', detail: 'bad_token ' + res.status, stop: true }
  }
  if (res.status === 429 || res.status >= 500) {
    return { result: 'error', detail: 'line_busy ' + res.status, stop: true }
  }
  if (!res.ok) return { result: 'error', detail: 'http ' + res.status + ' ' + (await res.text()).slice(0, 200) }
  const body = await res.json().catch(() => null) as { pictureUrl?: string } | null
  const url = body?.pictureUrl
  if (!url) return { result: 'no_picture' }
  return { result: 'ok', url }
}

Deno.serve(async (req) => {
  if (req.method !== 'POST') return json({ ok: false, reason: 'method_not_allowed' }, 405)
  const key = req.headers.get('x-migi-worker-key') ?? ''
  if (!key) return json({ ok: false, reason: 'no_key' }, 401)
  if (!LINE_TOKEN) {
    console.error('[line-avatar-sync] 沒有設 LINE_MESSAGING_TOKEN')
    return json({ ok: false, reason: 'no_line_token' }, 500)
  }

  const started = Date.now()
  const tally: Record<string, number> = { changed: 0 }
  try {
    outer: while (Date.now() - started < BUDGET_MS) {
      // 鑰匙不對時資料庫回空陣列 ⇒ 迴圈直接結束；回報過的人 20 小時內不會再出現在名單上
      const list = (await rpc('line_avatar_claim_tx', { p_key: key, p_limit: BATCH })) as Cand[]
      if (!Array.isArray(list) || list.length === 0) break
      for (const c of list) {
        const r = await lookup(c)
        tally[r.result] = (tally[r.result] ?? 0) + 1
        const back = await rpc('line_avatar_report_tx', {
          p_key: key, p_member_id: c.member_id, p_result: r.result,
          p_url: r.url ?? null, p_detail: r.detail ?? null,
        }) as { changed?: boolean } | null
        if (back?.changed) tally.changed++
        if (r.stop) { console.error('[line-avatar-sync] 停止這一輪：', r.detail); break outer }
        if (Date.now() - started >= BUDGET_MS) break outer
      }
    }
  } catch (e) {
    console.error('[line-avatar-sync] 中斷', e)
    return json({ ok: false, reason: 'aborted', tally }, 500)
  }
  console.log('[line-avatar-sync]', JSON.stringify(tally))
  return json({ ok: true, tally })
})
