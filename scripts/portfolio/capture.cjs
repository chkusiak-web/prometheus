// Portfolio screenshots of the home-screen web app at native iPhone size (390 × 844 pt at 3x = 1170 × 2532 px).
// Usage: npm run dev (port 5173), then: node scripts/portfolio/capture.cjs <out-dir> [only-shot]
// Needs Playwright with Chromium, and tsx (npx) to build the demo profile from demo-state.ts.
const { chromium } = require('playwright')
const { execFileSync } = require('child_process')
const fs = require('fs'), path = require('path')

const URL = process.env.APP_URL || 'http://localhost:5173/'
const out = process.argv[2] || 'portfolio-raw'
const only = process.argv[3]
fs.mkdirSync(out, { recursive: true })
const demo = JSON.parse(execFileSync('npx', ['tsx', path.join(__dirname, 'demo-state.ts')], { cwd: path.join(__dirname, '../..'), maxBuffer: 1e8 }).toString())
const NOW = new Date('2026-12-17T15:40:00-05:00') // matches demo-state.ts, America/New_York
const TIME = '3:40'

// iPhone status bar as the installed app shows it (black-translucent): drawn on top, since a browser has none.
const statusBar = dark => `
<div id="sb" style="position:fixed;top:0;left:0;right:0;height:47px;z-index:2147483647;pointer-events:none;color:${dark ? '#fff' : '#000'};font:600 17px/1 -apple-system,'SF Pro Text',Archivo,sans-serif;font-stretch:100%">
 <span style="position:absolute;left:0;width:118px;top:16px;text-align:center;letter-spacing:-.2px">${TIME}</span>
 <svg style="position:absolute;right:26px;top:18px" width="78" height="13" viewBox="0 0 78 13" fill="currentColor">
  <rect x="0" y="8" width="3.2" height="4.5" rx=".8"/><rect x="4.8" y="5.8" width="3.2" height="6.7" rx=".8"/><rect x="9.6" y="3.4" width="3.2" height="9.1" rx=".8"/><rect x="14.4" y="1" width="3.2" height="11.5" rx=".8"/>
  <path d="M30 3.1a10.6 10.6 0 0 1 7.6 3.1l1.2-1.2A12.3 12.3 0 0 0 30 1.4a12.3 12.3 0 0 0-8.8 3.6l1.2 1.2A10.6 10.6 0 0 1 30 3.1Zm0 3.6a6.9 6.9 0 0 1 5 2l1.2-1.2A8.6 8.6 0 0 0 30 5a8.6 8.6 0 0 0-6.2 2.5L25 8.7a6.9 6.9 0 0 1 5-2Zm0 3.6c.8 0 1.6.3 2.2.9L30 13.4l-2.2-2.2c.6-.6 1.4-.9 2.2-.9Z"/>
  <rect x="47.5" y=".5" width="24" height="12" rx="3.6" fill="none" stroke="currentColor" stroke-opacity=".4"/><rect x="49.5" y="2.5" width="17" height="8" rx="2"/><path d="M73 4.4v4.2c.8-.3 1.4-1.1 1.4-2.1s-.6-1.8-1.4-2.1Z" fill-opacity=".45"/>
 </svg>
</div>`

const SHOTS = {
  // 1 Today: planned blocks, morning checked off, Soul up next.
  today: { tab: 'Today' },
  // 2 Mind: wheel of skills filling toward weekly goals, and the feelings check-in ring.
  mind: { tab: 'Mind' },
  // 3 Body: weight plan sheet with chart and pace.
  plan: { tab: 'Body', act: async p => { await p.click('button[aria-label="Weight plan"]') } },
  // 4 Body: guided workout mid-run.
  workout: { tab: 'Today', dark: true, state: s => ({ ...s, run: midRun(s) }) },
  // 5 Body: food search.
  food: { tab: 'Body', act: async p => {
    await p.click('.body-quick-actions >> text=Log food'); await p.waitForTimeout(600)
    const q = p.locator('input[type="search"], input[placeholder*="earch"]').first(); await q.fill('salmon'); await p.waitForTimeout(1200)
    await p.evaluate(() => { const i = document.activeElement; i.blur(); i.closest('.row, form, div').scrollIntoView({ block: 'start' }) })
  } },
  // 6 Body: water and sleep logs.
  logs: { tab: 'Body', act: async p => { await p.click('text=More logs') } },
  // 7 Soul: quest open over the sky of twelve traits.
  soul: { tab: 'Soul' },
  // 8 The day is won.
  won: { tab: 'Today', dark: true, act: async p => { await p.click('.un-check'); await p.waitForTimeout(900) } },
}

function midRun(s) {
  const startedAt = NOW.getTime() - 26 * 60000
  const lifts = [
    ['Dumbbell floor press', 4, 6, 10, 55, [10, 9, 9]], ['Single-arm row', 4, 8, 12, 60, [12, 11]],
    ['Standing dumbbell press', 3, 8, 12, 35, []], ['Face pull', 3, 12, 20, 40, []],
  ]
  return { id: 'demo-run', name: 'Upper A', day: '2026-12-17', startedAt, bodySession: 42, cur: 1,
    ex: lifts.map(([name, n, lo, hi, w, done]) => ({ name, perSide: name.startsWith('Single'), targetRange: [lo, hi], restSeconds: n >= 3 ? 90 : 60,
      sets: Array.from({ length: n }, (_, k) => ({ w, r: done[k] ?? (done.at(-1) ?? lo), done: k < done.length })) })) }
}

;(async () => {
  const browser = await chromium.launch()
  for (const [name, shot] of Object.entries(SHOTS)) {
    if (only && only !== name) continue
    const ctx = await browser.newContext({ viewport: { width: 390, height: 844 }, deviceScaleFactor: 3, isMobile: true, hasTouch: true,
      timezoneId: 'America/New_York', locale: 'en-US', reducedMotion: 'reduce', serviceWorkers: 'block',
      userAgent: 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_2 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148' })
    const p = await ctx.newPage()
    p.on('pageerror', e => console.log(name, 'ERR', e.message))
    await p.clock.setFixedTime(NOW)
    const st = JSON.stringify(shot.state ? shot.state(demo) : demo)
    await p.addInitScript(s => { localStorage.clear(); localStorage.setItem('prometheus:v1', s) }, st)
    await p.goto(URL); await p.waitForSelector('nav.tabs'); await p.evaluate(() => document.fonts.ready)
    // Safe areas of an iPhone 14 running the installed app.
    await p.addStyleTag({ content: ':root{--st:47px!important;--sb:34px!important}' })
    if (shot.tab !== 'Today') await p.click(`nav.tabs button[aria-label="${shot.tab}"]`)
    await p.waitForTimeout(500)
    if (shot.act) await shot.act(p)
    await p.waitForTimeout(700)
    await p.evaluate(html => document.body.insertAdjacentHTML('beforeend', html), statusBar(!!shot.dark))
    await p.screenshot({ path: path.join(out, name + '.png') })
    await ctx.close()
    console.log('shot', name)
  }
  await browser.close()
})()
