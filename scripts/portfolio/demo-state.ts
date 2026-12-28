// Builds a demo profile for portfolio screenshots: six weeks of believable history ending on a Thursday.
// Nothing here comes from a real person's data. Run: npx tsx scripts/portfolio/demo-state.ts > demo.json
import './node-shim'
import { addDays, weekOf } from '../../src/date'
import { bodyPlanSession } from '../../src/BodyWeek'
import type { Block, CheckIn, FoodItem, Pillar, State, Workout } from '../../src/store'

export const TODAY = '2026-12-17' // Thursday
export const NOW = '2026-12-17T15:40:00' // local time used for every shot
const START = addDays(TODAY, -42) // Body plan day 1, so today is Upper A of week 7

let seed = 7
const rnd = () => ((seed = (seed * 16807) % 2147483647) - 1) / 2147483646
const pick = <T,>(a: T[]) => a[Math.floor(rnd() * a.length)]
let n = 0
const id = () => 'demo' + (n++).toString(36)
const at = (day: string, mins: number) => new Date(`${day}T00:00:00`).getTime() + mins * 60000
const hm = (s: string) => { const [h, m] = s.split(':').map(Number); return h * 60 + m }

type B = [string, string, Pillar, number, { area?: string; trait?: string }?]
const blk = (day: string, [t, name, pillar, len, extra]: B, done: boolean): Block =>
  ({ id: id(), name, pillar, start: hm(t), len, done, doneAt: done ? at(day, hm(t) + len) : undefined, ...extra })

// Rotating pieces for past days.
const MIND: [string, string, number][] = [
  ['Meditation', 'Meditate', 15], ['Reading', 'Read 20 pages', 30], ['Narrative', 'Write 500 words', 30],
  ['Language', 'Anki review', 15], ['Music', 'Practice bass', 30], ['Tracking', 'Morning pages', 15],
  ['Research', 'Watch a lecture or talk', 60], ['Design', 'Sketch', 30], ['Stability', '3 gratitudes', 15],
  ['Drive', '10 min of sunlight', 15], ['Social', 'Tell a story well', 30], ['Stress', 'Slow breathing, 6 breaths a minute', 15],
]
const SOUL: [string, string][] = [
  ['Connection', 'Call (not text) someone you care about'], ['Presence', 'Take a walk with no phone or headphones'],
  ['Order', 'Clear one cluttered space (desk, car, closet)'], ['Learning', 'Read for 30 minutes on a subject new to you'],
  ['Discipline', 'Go to bed on time tonight'], ['Creativity', 'Make something with no goal of being good'],
  ['Blessing others', 'Tell someone specifically what they did well'], ['Mastery', '60 minutes of deliberate practice at your craft'],
  ['Courage', 'Share a piece of your writing with someone'], ['Self-awareness', 'Log a dream within 10 minutes of waking'],
]
const TODO = ['Groceries', 'Laundry', 'Answer email', 'Pay bills', 'Meal prep', 'Clean the kitchen', 'Errands']
const TRI = ['Discipline', 'Connection', 'Presence', 'Learning', 'Order', 'Creativity', 'Purpose', 'Courage']

const FOODS: Record<string, [string, number, number, number, number][]> = {
  Breakfast: [['Greek yogurt, plain, nonfat', 150, 25, 9, 1], ['Oatmeal with blueberries', 310, 10, 54, 6], ['Eggs, scrambled (2)', 182, 12, 2, 14], ['Coffee with milk', 40, 2, 3, 2], ['Banana', 105, 1, 27, 0]],
  Lunch: [['Chicken burrito bowl', 640, 42, 68, 18], ['Turkey sandwich on whole wheat', 420, 28, 44, 12], ['Lentil soup', 320, 18, 48, 6], ['Caesar salad with chicken', 470, 36, 16, 28], ['Apple', 95, 0, 25, 0]],
  Dinner: [['Salmon, baked', 412, 40, 0, 26], ['Brown rice, cooked', 218, 5, 46, 2], ['Roasted broccoli', 90, 4, 10, 5], ['Chicken stir-fry', 540, 38, 42, 20], ['Spaghetti with meat sauce', 610, 30, 78, 18]],
  Snack: [['Almonds, 1 oz', 164, 6, 6, 14], ['Protein shake', 160, 30, 4, 2], ['String cheese', 80, 7, 1, 6], ['Dark chocolate, 2 squares', 120, 2, 9, 9]],
}

export function demoState(): State {
  const s: State = { v: 1, days: {}, since: START, weights: {}, steps: {}, food: {}, workouts: [], checkins: [], hero: {}, goals: [] }
  s.plan = { goal: 175, pace: 1, workouts: 5, maint: 2650, floor: 1600, small: 'New paperback', big: '$25 to the gear fund',
    wh: ['15 pushups', '20-minute walk', '50 squats', 'Do the dishes', '10-minute stretch', 'Put away the laundry'] }
  s.bodyWeek = Array.from({ length: 365 }, (_, i) => addDays(START, i))

  // Body plan workouts: every lift session up to yesterday, about one in eight skipped.
  for (let i = 0; i < 42; i++) {
    const day = addDays(START, i), ses = bodyPlanSession(i)
    if (!ses || !('lifts' in ses) || (rnd() < 0.12 && i < 35)) continue
    const start = at(day, hm('07:10'))
    const w: Workout = { id: id(), name: ses.name, day, startedAt: start, endedAt: start + 48 * 60000, bodySession: i, cur: 0,
      ex: ses.lifts.map(([name, sets, min, max, perSide, timed]) => {
        const base = name.includes('press') ? 40 : name.includes('row') ? 45 : name.includes('Romanian') || name.includes('squat') ? 50 : timed || name === 'Push-up' || name === 'Dead bug' ? 0 : 25
        const wgt = base ? base + Math.floor(i / 10) * 5 : 0
        return { name, perSide, targetRange: [min, max] as [number, number], restSeconds: sets >= 3 ? 90 : 60,
          sets: Array.from({ length: sets }, (_, k) => ({ w: wgt, r: Math.max(min, max - 1 - k), done: true })) }
      }) }
    s.workouts!.push(w)
  }

  // Weight: 6 weeks drifting from 193.6 to about 186.5, with day-to-day noise. One missed weigh-in now and then.
  for (let i = 0; i <= 42; i++) {
    const day = addDays(START, i)
    if (day !== TODAY && rnd() < 0.08) continue
    s.weights![day] = Math.round((193.6 - i * 0.165 + (rnd() - 0.5) * 1.4) * 10) / 10
    s.steps![day] = Math.round(6500 + rnd() * 5500)
  }

  // Past days.
  for (let i = 0; i < 42; i++) {
    const day = addDays(START, i)
    const blocks: Block[] = []
    const m1 = MIND[(i * 5) % MIND.length], m2 = MIND[(i * 7 + 3) % MIND.length], m3 = MIND[(i * 3 + 1) % MIND.length]
    const so = SOUL[(i * 3) % SOUL.length], so2 = SOUL[(i * 7 + 2) % SOUL.length]
    const good = i >= 39 || rnd() > 0.25 // this week is all won so far
    blocks.push(blk(day, ['06:45', m1[1], 'mind', m1[2], { area: m1[0] }], true))
    const lift = s.workouts!.find(w => w.day === day)
    if (lift) blocks.push(blk(day, ['07:10', lift.name, 'body', 45], true))
    else blocks.push(blk(day, ['07:15', '20-minute walk', 'body', 30], good))
    blocks.push(blk(day, ['09:00', 'Deep work', 'todo', 120], true))
    blocks.push(blk(day, ['12:30', m2[1], 'mind', m2[2], { area: m2[0] }], good || rnd() > 0.5))
    blocks.push(blk(day, ['17:30', pick(TODO), 'todo', 45], rnd() > 0.2))
    blocks.push(blk(day, ['19:00', so[1], 'soul', 30, { trait: so[0] }], good))
    if (i % 2 || i >= 35) blocks.push(blk(day, ['20:00', so2[1], 'soul', 30, { trait: so2[0] }], i >= 35 || (good && rnd() > 0.3)))
    blocks.push(blk(day, ['21:30', m3[1], 'mind', m3[2], { area: m3[0] }], rnd() > 0.35))
    const tri = [pick(TRI), pick(TRI), pick(TRI)].filter((t, k, a) => a.indexOf(t) === k)
    s.days[day] = { blocks: blocks.sort((a, b) => a.start - b.start), water: good ? 8 : 5 + Math.floor(rnd() * 3),
      sleep: { bed: hm('23:00') + Math.floor(rnd() * 5) * 10, wake: hm('06:30') + Math.floor(rnd() * 4) * 10, quality: 3 + Math.floor(rnd() * 3) },
      rating: good ? 4 + Math.round(rnd()) : 3, triangle: tri, closedAt: at(day, hm('22:30')) }
    // Food: three meals and usually a snack, close to the 2,150 kcal target.
    const items: FoodItem[] = []
    for (const meal of ['Breakfast', 'Lunch', 'Dinner', 'Snack'] as const) {
      if (meal === 'Snack' && rnd() < 0.4) continue
      const opts = FOODS[meal], k = meal === 'Dinner' ? 3 : meal === 'Snack' ? 1 : 2
      for (let j = 0; j < k; j++) { const [name, kcal, p, c, f] = opts[(i + j * 2) % opts.length]; items.push({ id: id(), meal, name, kcal, p, c, f }) }
    }
    s.food![day] = items
  }

  // Today, at 3:40 PM: a full plan, the morning checked off, Soul still open so the day can be won on camera.
  const today: B[] = [
    ['06:45', 'Morning pages', 'mind', 15, { area: 'Tracking' }],
    ['07:10', 'Meditate', 'mind', 15, { area: 'Meditation' }],
    ['07:30', '20-minute walk', 'body', 30],
    ['09:00', 'Deep work: case study draft', 'todo', 120],
    ['11:30', 'Read 20 pages', 'mind', 30, { area: 'Reading' }],
    ['12:30', 'Lunch with Sam', 'todo', 60],
    ['14:00', 'Practice bass', 'mind', 45, { area: 'Music' }],
    ['15:00', 'Write 500 words', 'mind', 30, { area: 'Narrative' }],
    ['16:00', 'Call (not text) someone you care about', 'soul', 30, { trait: 'Connection' }],
    ['16:45', 'Upper A', 'body', 45],
    ['18:00', 'Cook dinner', 'todo', 60],
    ['19:30', 'Make something with no goal of being good', 'soul', 30, { trait: 'Creativity' }],
    ['21:00', 'Plan tomorrow', 'mind', 15, { area: 'Tracking' }],
    ['21:30', 'Read before bed', 'mind', 30, { area: 'Reading' }],
  ]
  s.days[TODAY] = { blocks: today.map(b => blk(TODAY, b, hm(b[0]) + b[3] <= hm('15:35'))), water: 5,
    sleep: { bed: hm('23:10'), wake: hm('06:35'), quality: 4 } }
  s.food![TODAY] = [
    ['Breakfast', 'Greek yogurt, plain, nonfat', 150, 25, 9, 1], ['Breakfast', 'Oatmeal with blueberries', 310, 10, 54, 6], ['Breakfast', 'Coffee with milk', 40, 2, 3, 2],
    ['Lunch', 'Chicken burrito bowl', 640, 42, 68, 18], ['Snack', 'Apple', 95, 0, 25, 0],
  ].map(([meal, name, kcal, p, c, f]) => ({ id: id(), meal: meal as FoodItem['meal'], name: name as string, kcal: kcal as number, p: p as number, c: c as number, f: f as number }))

  // Feelings check-ins: mostly Bright and Easy, a few Wired.
  const corners: [string, string][] = [['Bright', 'Focused'], ['Easy', 'Calm'], ['Bright', 'Hopeful'], ['Wired', 'Restless'], ['Easy', 'Content'], ['Spent', 'Tired'], ['Bright', 'Energized']]
  for (let i = 0; i < 42; i += 2) {
    const day = addDays(START, i), [corner, word] = corners[i % corners.length]
    s.checkins!.push({ ts: at(day, hm('13:00')), day, corner, word, stress: 2 + Math.floor(rnd() * 2), drive: 3 + Math.floor(rnd() * 2) })
  }
  const ci = (t: string, corner: string, word: string, stress: number, drive: number): CheckIn => ({ ts: at(TODAY, hm(t)), day: TODAY, corner, word, stress, drive })
  s.checkins!.push(ci('07:05', 'Easy', 'Rested', 2, 3), ci('12:10', 'Bright', 'Focused', 2, 4))

  // Hero: a weekly quest for each past week, this week three of seven so far.
  for (const [k, name] of ['Sleep 7h+ every night', '10,000 steps every day', 'No phone after 9 pm, all week', 'Finish a book this week', 'Train 60 minutes every day', 'Call a different person every day'].entries()) {
    const mon = weekOf(addDays(START, k * 7))[0]
    s.hero![mon] = { name, spoil: ['Dinner out / takeaway', 'A concert or comedy show', 'Buy a book', 'Brunch out'][k % 4], done: Array.from({ length: 7 }, () => rnd() > 0.3), swaps: 0 }
  }
  s.hero![weekOf(TODAY)[0]] = { name: 'Sleep 7h+ every night', spoil: 'Brunch out', done: [true, true, true, false, false, false, false], swaps: 0 }
  s.goals = [
    { id: 'g1', name: 'Finish the short film script', pillar: 'mind', len: 60, freq: 3 },
    { id: 'g2', name: 'Run a 10K in spring', pillar: 'body', len: 45, freq: 3 },
    { id: 'g3', name: 'Host a monthly dinner', pillar: 'soul', len: 120, freq: 1 },
  ]
  return s
}

if (process.argv[1]?.endsWith('demo-state.ts')) process.stdout.write(JSON.stringify(demoState()))
