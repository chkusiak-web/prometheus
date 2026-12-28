// Renders the card, list and folder images from cards/cards.html, using the phone shots in <dir>/raw.
// Usage: node scripts/portfolio/render-cards.cjs <dir>   (after capture.cjs <dir>/raw)
const { chromium } = require('playwright')
const fs = require('fs'), path = require('path')
const dir = path.resolve(process.argv[2] || 'portfolio')
fs.mkdirSync(path.join(dir, 'cards'), { recursive: true })
fs.copyFileSync(path.join(__dirname, 'cards/cards.html'), path.join(dir, 'cards/cards.html'))
// The flame: frame 5 of the app's flame sheet (432 × 528 per frame).
;(async () => {
  const b = await chromium.launch(); const p = await b.newPage({ viewport: { width: 1600, height: 1300 } })
  await p.goto('file://' + path.join(dir, 'cards/cards.html'))
  await p.evaluate(src => new Promise(done => { const i = new Image(); i.onload = () => { const c = document.createElement('canvas'); c.width = 432; c.height = 528; c.getContext('2d').drawImage(i, -432 * 4, 0); document.querySelector('.flame').src = c.toDataURL(); done() }; i.src = src }),
    'data:image/png;base64,' + fs.readFileSync(path.join(__dirname, '../../public/flame-sheet.png')).toString('base64'))
  await p.evaluate(() => document.fonts.ready); await p.waitForTimeout(500)
  for (const id of ['list', 'folder']) await p.locator('#' + id).screenshot({ path: path.join(dir, 'cards', id + '.png') })
  // The card is the app icon's marks (cards/icon-card.html); the flame card in cards.html is kept as an alternate.
  await p.setViewportSize({ width: 1000, height: 1250 })
  await p.goto('file://' + path.join(__dirname, 'cards/icon-card.html'))
  await p.locator('#card').screenshot({ path: path.join(dir, 'cards', 'card.png') })
  await b.close()
})()
