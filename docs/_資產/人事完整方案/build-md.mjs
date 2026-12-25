/* 把 data.js 轉成 docs/07-營運商業/人事系統規劃.md 裡「完整方案」那一段（兩個記號之間整段換掉）。
   跑法（在母資料夾）：node "docs/_資產/人事完整方案/build-md.mjs" */
import { readFileSync, writeFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
import { dirname, join } from 'node:path'

const here = dirname(fileURLToPath(import.meta.url))
await import('./data.js')
const D = globalThis.HR
const esc = (s) => String(s).replace(/\|/g, '／')
const out = []
let total = 0
const cnt = {}
for (const g of D.groups) for (const s of g.subs) for (const it of s.i) { total++; cnt[it.s] = (cnt[it.s] || 0) + 1 }

out.push(`共 ${total} 項：` + Object.keys(D.states).filter((k) => cnt[k]).map((k) => `${D.states[k]} ${cnt[k]}`).join('、') + '。')
out.push('', '### 模組對照（十家官方頁）', '', '| 模組 | 讀到有這項的系統 | MIGI 現在 | 還缺 |', '|---|---|---|---|')
for (const c of D.compare) out.push(`| ${c.map(esc).join(' | ')} |`)
out.push('', '### 分十批', '', '| 批 | 做什麼 | 要先有 | 要使用者做的 |', '|---|---|---|---|')
for (const b of D.batches) out.push(`| 第 ${b.n} 批　${b.t} | ${esc(b.what)} | ${esc(b.need)} | ${esc(b.you)} |`)

D.groups.forEach((g, i) => {
  out.push('', `### ${i + 1}. ${g.t}`, '', `> ${g.side}`, '', g.why, '', '| 項目 | 做什麼 | 狀態 | 批 | 依據 |', '|---|---|---|---|---|')
  for (const s of g.subs) for (const it of s.i) {
    out.push(`| ${s.t ? s.t + '：' : ''}**${esc(it.n)}**${it.x ? '（新補）' : ''} | ${esc(it.d)} | ${D.states[it.s]} | ${it.b || '—'} | ${esc(it.law || '')} |`)
  }
})

out.push('', '### 要使用者先回答的', '', '| 問題 | 說明 | 影響 |', '|---|---|---|')
for (const a of D.asks) out.push(`| ${a.map(esc).join(' | ')} |`)
out.push('', '### 只有使用者能做的', '', '| 事情 | 說明 |', '|---|---|')
for (const a of D.yours) out.push(`| ${a.map(esc).join(' | ')} |`)

const file = join(here, '..', '..', '07-營運商業', '人事系統規劃.md')
const A = '<!-- 完整方案：由 docs/_資產/人事完整方案/build-md.mjs 產生，不要手改 -->'
const B = '<!-- 完整方案結束 -->'
let md = readFileSync(file, 'utf8')
const block = `${A}\n${out.join('\n')}\n${B}`
if (md.includes(A) && md.includes(B)) md = md.slice(0, md.indexOf(A)) + block + md.slice(md.indexOf(B) + B.length)
else throw new Error('人事系統規劃.md 裡找不到那兩個記號')
writeFileSync(file, md, 'utf8')
console.log(`寫好了：${total} 項`, cnt)
