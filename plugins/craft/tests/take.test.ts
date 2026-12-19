import { expect, test } from 'claude-code/testing'
import {
  blockReason,
  compose,
  describeChoice,
  field,
  findRoot,
  frontmatter,
  motionOn,
  orderChoices,
  parseStageLines,
  readChoices,
  readyToStart,
  stageOf,
  take,
  whyNotStart,
} from '../mod/take'
import type { BuildingFacts, DiskFacts, SessionFlags, StagedStory } from '../mod/take'
import type { Choice, ProgressSnapshot } from '../types'
import { CLEARED_LINE, SET_LINE } from './fixtures/planning-stage-stdout'

const IDLE: SessionFlags = { waiting: 0 }

const building = (over: Partial<BuildingFacts> = {}): BuildingFacts => ({
  path: '/work/p/.craft/cycles/c/stories/s.md',
  label: 'Story 5',
  title: 'First title',
  storyStatus: 'active',
  chunks: [
    { n: 1, state: 'building' },
    { n: 2, state: 'waiting' },
  ],
  error: '',
  ...over,
})

const facts = (over: Partial<DiskFacts> = {}): DiskFacts => ({
  root: '/work/p',
  own: [],
  building: null,
  heldComplete: null,
  heldReady: null,
  stopped: false,
  motion: true,
  ...over,
})

test('a sibling module loads', () => {
  expect(typeof compose).toBe('function')
  expect(typeof take).toBe('function')
})

test('compose: no facts draws nothing', () => {
  expect(compose(null, IDLE, null, 0)).toBeNull()
})

test('compose: a project with nothing running draws nothing', () => {
  expect(compose(facts(), IDLE, null, 0)).toBeNull()
})

test('compose: the building view carries the story and the session flags', () => {
  const snap = compose(
    facts({ building: building(), motion: false }),
    { waiting: 2 },
    null,
    0,
  )

  expect(snap).toEqual({
    view: 'building',
    path: '/work/p/.craft/cycles/c/stories/s.md',
    label: 'Story 5',
    title: 'First title',
    storyStatus: 'active',
    chunks: [
      { n: 1, state: 'building' },
      { n: 2, state: 'waiting' },
    ],
    stage: '',
    stages: [],
    validating: false,
    stopped: false,
    waitingOnUser: true,
    motion: false,
    since: 0,
    minutes: 0,
    error: '',
  })
})

const built = (n: number, done: number): BuildingFacts['chunks'] =>
  Array.from({ length: n }, (_, i) => ({ n: i + 1, state: i < done ? ('done' as const) : ('waiting' as const) }))

test('compose sets validating only when every chunk is done and the story is not complete', () => {
  const validating = (shown: Partial<BuildingFacts>, over: Partial<DiskFacts> = {}) =>
    compose(facts({ building: building(shown), ...over }), IDLE, null, 0)?.validating

  expect(validating({ chunks: built(3, 3) })).toBe(true)
  expect(validating({ chunks: built(3, 2) })).toBe(false)
  expect(validating({ chunks: built(3, 3), storyStatus: 'complete' })).toBe(false)
  expect(validating({ chunks: [] })).toBe(false)
  expect(validating({ chunks: built(3, 3) }, { stopped: true })).toBe(false)
  // The planning views never read validating.
  const staged: StagedStory = { path: T_PATH, label: 'Story 6', title: 'T', stage: 'planner' }
  expect(compose(facts({ own: [staged] }), IDLE, null, 0)?.validating).toBe(false)
  expect(compose(facts({ heldReady: { path: T_PATH, label: 'Story 6', title: 'T' } }), IDLE, null, 0)?.validating).toBe(false)
})

test('compose sets stopped only in the building view of a story that is not complete', () => {
  const stopped = (shown: Partial<BuildingFacts>) =>
    compose(facts({ building: building(shown), stopped: true }), IDLE, null, 0)?.stopped

  expect(stopped({})).toBe(true)
  expect(stopped({ chunks: built(3, 3) })).toBe(true)
  expect(stopped({ storyStatus: 'complete', chunks: built(3, 3) })).toBe(false)
  expect(compose(facts({ building: building() }), IDLE, null, 0)?.stopped).toBe(false)
  const staged: StagedStory = { path: T_PATH, label: 'Story 6', title: 'T', stage: 'planner' }
  expect(compose(facts({ own: [staged], stopped: true }), IDLE, null, 0)?.stopped).toBe(false)
  const finished = building({ storyStatus: 'complete', chunks: built(3, 3) })
  expect(compose(facts({ heldComplete: finished, stopped: true }), IDLE, null, 0)?.stopped).toBe(false)
})

test('compose: waiting counts cards, so zero is not waiting', () => {
  const snap = compose(facts({ building: building() }), { ...IDLE, waiting: 0 }, null, 0)

  expect(snap?.waitingOnUser).toBe(false)
})

test('compose: a read error draws the error line and nothing else', () => {
  const snap = compose(
    facts({ building: building({ path: '', label: '', title: '', storyStatus: '', chunks: [], error: "Can't read story file x.md" }) }),
    IDLE,
    null,
    0,
  )

  expect(snap?.error).toBe("Can't read story file x.md")
  expect(snap?.chunks).toEqual([])
})

test('compose: with no story built here, the finished story keeps its complete row', () => {
  const done = building({ storyStatus: 'complete', chunks: [{ n: 1, state: 'done' }] })

  const snap = compose(facts({ heldComplete: done }), IDLE, null, 0)

  expect(snap?.view).toBe('building')
  expect(snap?.storyStatus).toBe('complete')
})

test('compose: the ready row wins over the finished row', () => {
  const done = building({ storyStatus: 'complete', chunks: [{ n: 1, state: 'done' }] })

  expect(compose(facts({ heldReady: readyRow, heldComplete: done }), IDLE, null, 0)).toMatchObject({ stage: 'ready' })
})

test('compose: a story that is running wins over a held complete row', () => {
  const snap = compose(
    facts({ building: building(), heldComplete: building({ label: 'Story 4', storyStatus: 'complete' }) }),
    IDLE,
    null,
    0,
  )

  expect(snap?.label).toBe('Story 5')
})

test('compose is pure: the same inputs give equal snapshots', () => {
  const input = facts({ building: building() })

  expect(compose(input, IDLE, null, 5)).toEqual(compose(input, IDLE, null, 5))
})

test('frontmatter reads the leading block only', () => {
  expect(frontmatter('---\na: 1\n---\nbody\n---\nb: 2\n---')).toBe('a: 1')
  expect(frontmatter('no block here')).toBe('')
})

test('field strips quotes and control characters', () => {
  expect(field('title: "Hello\u001b there"', 'title')).toBe('Hello there')
  expect(field('title: x', 'missing')).toBe('')
})

test('motionOn: only a first key of exactly false turns motion off', () => {
  expect(motionOn('')).toBe(true)
  expect(motionOn('progress_band_motion: false\n')).toBe(false)
  expect(motionOn("progress_band_motion: 'false'\n")).toBe(false)
  expect(motionOn('progress_band_motion: true\n')).toBe(true)
  expect(motionOn('progress_band_motion: False\n')).toBe(true)
  expect(motionOn('progress_band_motion: false\nprogress_band_motion: true\n')).toBe(false)
  expect(motionOn('progress_band_motion: true\nprogress_band_motion: false\n')).toBe(true)
  expect(motionOn('  progress_band_motion: false\n')).toBe(true)
  expect(motionOn('# progress_band_motion: false\n')).toBe(true)
  expect(motionOn('progress_band_motion: false  # keep still\n')).toBe(false)
  expect(motionOn('progress_band_motion: true # on\n')).toBe(true)
  expect(motionOn('progress_band_motion: "false" # keep still\n')).toBe(false)
  expect(motionOn("progress_band_motion: 'false'  # keep still\n")).toBe(false)
  expect(motionOn('progress_band_motion: "true" # on\n')).toBe(true)
})

const T_PATH = '/work/p/.craft/cycles/c/stories/t.md'
const staged = (name: string, stage: StagedStory['stage'] = 'planner'): StagedStory => ({
  path: `/work/p/.craft/cycles/c/stories/${name}.md`,
  label: `Story ${name}`,
  title: `Title ${name}`,
  stage,
})
const readyRow = { path: T_PATH, label: 'Story 6', title: 'Ready title' }

// The snapshot the band last drew: a planning view of this session's own story.
const heldOwn = (over: Partial<ProgressSnapshot> = {}): ProgressSnapshot => ({
  view: 'planning',
  path: T_PATH,
  label: 'Story 6',
  title: 'Ready title',
  storyStatus: '',
  chunks: [],
  stage: 'triage',
  stages: ['triage'],
  validating: false,
  stopped: false,
  waitingOnUser: false,
  motion: true,
  since: 100,
  minutes: 0,
  error: '',
  ...over,
})

test('the parser reads the script\'s real lines', () => {
  expect(parseStageLines(`noise\n${SET_LINE}\nmore`)).toEqual({
    set: ['/work/p/.craft/cycles/c/stories/t.md'],
    cleared: [],
  })
  expect(parseStageLines(CLEARED_LINE)).toEqual({ set: [], cleared: ['/work/p/.craft/cycles/c/stories/t.md'] })
  expect(parseStageLines(`${SET_LINE}\r\n${CLEARED_LINE}\r\n`)).toEqual({
    set: ['/work/p/.craft/cycles/c/stories/t.md'],
    cleared: ['/work/p/.craft/cycles/c/stories/t.md'],
  })
})

test('the parser ignores lines that only look like the script\'s', () => {
  expect(parseStageLines('Planning stage set to Planner: /a.md')).toEqual({ set: [], cleared: [] })
  expect(parseStageLines('echo Planning stage cleared: /a.md')).toEqual({ set: [], cleared: [] })
  expect(parseStageLines('')).toEqual({ set: [], cleared: [] })
})

test('stageOf: only the six stage values are a stage', () => {
  expect(stageOf('---\nplanning_stage: triage\n---\n')).toBe('triage')
  expect(stageOf('---\nplanning_stage: "plan-check"\n---\n')).toBe('plan-check')
  expect(stageOf('---\nplanning_stage: bogus\n---\n')).toBeNull()
  expect(stageOf('---\nplanning_stage: ready\n---\n')).toBeNull()
  expect(stageOf('---\nstatus: ready\n---\nplanning_stage: planner\n')).toBeNull()
  expect(stageOf('---\nstatus: ready\n---\n')).toBeNull()
})

test('compose: one own story draws its planning view', () => {
  const snap = compose(facts({ own: [staged('t', 'triage')] }), IDLE, null, 500)

  expect(snap).toMatchObject({
    view: 'planning',
    path: staged('t').path,
    label: 'Story t',
    title: 'Title t',
    stage: 'triage',
    stages: ['triage'],
    chunks: [],
    since: 500,
    minutes: 0,
  })
})

test('compose: several own stories draw the many view over them, in file order', () => {
  const snap = compose(facts({ own: [staged('b', 'triage'), staged('a')] }), IDLE, null, 0)

  expect(snap).toMatchObject({
    view: 'planning-many',
    label: '2 stories',
    title: '',
    path: '',
    stage: '',
    stages: ['planner', 'triage'],
  })
})

test('compose: this session\'s story wins over the build', () => {
  const snap = compose(facts({ own: [staged('t')], building: building() }), IDLE, null, 0)

  expect(snap?.view).toBe('planning')
})

test('compose: the clock restarts when the story shown changes and carries when it does not', () => {
  const first = compose(facts({ own: [staged('t')] }), IDLE, null, 1000)
  const sameStory = compose(facts({ own: [staged('t', 'triage')] }), IDLE, first, 1000 + 5 * 60000 + 59999)
  const otherStory = compose(facts({ own: [staged('u')] }), IDLE, sameStory, 1000 + 5 * 60000 + 59999)

  expect(first).toMatchObject({ since: 1000, minutes: 0 })
  expect(sameStory).toMatchObject({ since: 1000, minutes: 5 })
  expect(otherStory).toMatchObject({ since: 1000 + 5 * 60000 + 59999, minutes: 0 })
})

test('compose: the many view keys its clock on the group, not a story', () => {
  const first = compose(facts({ own: [staged('a'), staged('b')] }), IDLE, null, 1000)
  const again = compose(facts({ own: [staged('a'), staged('c')] }), IDLE, first, 61000)

  expect(again).toMatchObject({ view: 'planning-many', since: 1000, minutes: 1 })
})

test('compose: the building view starts no clock', () => {
  const snap = compose(facts({ building: building() }), IDLE, heldOwn(), 999)

  expect(snap).toMatchObject({ view: 'building', since: 0, minutes: 0 })
})

test('compose: the held ready row, from a live own step, with nothing built here', () => {
  const snap = compose(facts({ heldReady: readyRow }), IDLE, heldOwn(), 900)

  expect(snap).toMatchObject({
    view: 'planning',
    stage: 'ready',
    path: T_PATH,
    label: 'Story 6',
    title: 'Ready title',
    chunks: [],
    since: 100,
  })
})

test('compose: the building terminal shows its build over the ready row, and the row returns after', () => {
  const running = compose(facts({ heldReady: readyRow, building: building() }), IDLE, heldOwn(), 0)
  expect(running?.view).toBe('building')

  const finished = compose(facts({ heldReady: readyRow }), IDLE, running, 0)
  expect(finished).toMatchObject({ view: 'planning', stage: 'ready' })
})

test('compose: the ready row stays while another story is current and nothing here builds it', () => {
  const snap = compose(facts({ heldReady: readyRow }), IDLE, null, 0)

  expect(snap).toMatchObject({ view: 'planning', stage: 'ready', path: T_PATH })
})

test('compose: an own story that plans again wins over its ready row', () => {
  const snap = compose(
    facts({ heldReady: readyRow, own: [staged('t')] }),
    IDLE,
    heldOwn({ stage: 'ready', stages: [] }),
    0,
  )

  expect(snap).toMatchObject({ stage: 'planner' })
})

const story = (status: string, extra = ''): string => `---\nstatus: ${status}\n${extra}---\nbody\n`
const choice = (file: string, number = '', dir = '/work/p/.craft/cycles/c/stories'): Choice => ({
  path: `${dir}/${file}`,
  label: number ? `Story ${number}` : file.replace(/\.md$/, ''),
  title: '',
})
const labels = (list: Choice[]): string[] => list.map(c => c.label)

test('orderChoices puts the row\'s own story first, then by story number', () => {
  const own = choice('6-own.md', '6')
  const list = orderChoices(own, [choice('9-b.md', '9'), choice('2-a.md', '2')])
  expect(labels(list)).toEqual(['Story 6', 'Story 2', 'Story 9'])
})

test('orderChoices lists the own story once when it is also in the cycle', () => {
  const own = choice('6-own.md', '6')
  const list = orderChoices(own, [choice('2-a.md', '2'), choice('6-own.md', '6')])
  expect(labels(list)).toEqual(['Story 6', 'Story 2'])
})

test('orderChoices puts unnumbered stories last, by file name', () => {
  const list = orderChoices(null, [choice('zeta.md'), choice('10-x.md', '10'), choice('alpha.md'), choice('3-y.md', '3')])
  expect(labels(list)).toEqual(['Story 3', 'Story 10', 'alpha', 'zeta'])
})

test('orderChoices falls back to the file name\'s leading digits', () => {
  const list = orderChoices(null, [choice('12-b.md'), choice('4-a.md')])
  expect(labels(list)).toEqual(['4-a', '12-b'])
})

test('orderChoices with no own story starts at the lowest number', () => {
  const list = orderChoices(null, [choice('5-e.md', '5'), choice('1-a.md', '1')])
  expect(list[0]?.label).toBe('Story 1')
})

test('readyToStart: ready with no stage is true; planning, active, or ready with a stage is false', () => {
  expect(readyToStart(story('ready'))).toBe(true)
  expect(readyToStart(story('ready', 'planning_stage:\n'))).toBe(true)
  expect(readyToStart(story('planning'))).toBe(false)
  expect(readyToStart(story('active'))).toBe(false)
  expect(readyToStart(story('ready', 'planning_stage: triage\n'))).toBe(false)
  expect(readyToStart('')).toBe(false)
})

test('describeChoice falls back to the file name as label', () => {
  const plain = describeChoice('/work/p/.craft/backlog/idea.md', story('ready', 'title: "An idea"\n'))
  expect(plain).toEqual({ path: '/work/p/.craft/backlog/idea.md', label: 'idea', title: 'An idea' })
  const numbered = describeChoice('/work/p/x/2-a.md', story('ready', 'story_number: 2\ntitle: T\x1b[31m\n'))
  expect(numbered.label).toBe('Story 2')
  expect(numbered.title).toBe('T[31m')
})

const CYCLE = '/work/p/.craft/cycles/c/stories'

test('blockReason: a story no longer beside the row\'s own, or unreadable, isn\'t there anymore', () => {
  const moved = choice('2-a.md', '2', '/work/p/.craft/cycles/d/stories')
  expect(blockReason(moved, story('ready'), '/other', CYCLE)).toBe('Story 2 isn\'t there anymore')
  const gone = choice('2-a.md', '2')
  expect(blockReason(gone, '', '/other', CYCLE)).toBe('Story 2 isn\'t there anymore')
  expect(blockReason(gone, story('ready'), '/other', '')).toBe('Story 2 isn\'t there anymore')
})

test('blockReason: the row\'s own story is exempt from the cycle check', () => {
  const own = choice('x.md', '', '/work/p/.craft/backlog')
  expect(blockReason(own, story('ready'), own.path, '')).toBe('')
  expect(blockReason(own, story('ready'), own.path, CYCLE)).toBe('')
})

test('blockReason: not ready', () => {
  const c = choice('2-a.md', '2')
  expect(blockReason(c, story('active'), '/other', CYCLE)).toBe('Story 2 isn\'t ready anymore')
  expect(blockReason(c, story('ready'), '/other', CYCLE)).toBe('')
})


// A disk whose folders list the files directly under them.
const listingDisk = (files: Record<string, string>) => ({
  fs: {
    text: async (path: string) => {
      if (!(path in files)) throw new Error(`no file ${path}`)
      return files[path] ?? ''
    },
    entries: async (dir: string) => Object.keys(files)
      .filter(f => f.startsWith(`${dir}/`) && !f.slice(dir.length + 1).includes('/'))
      .map(f => ({ name: f.slice(dir.length + 1), kind: 'file' as const })),
  },
})

test('readChoices: a backlog row offers its own story, then the ready stories beside it in the backlog', async () => {
  const B = '/work/p/.craft/backlog'
  const disk = listingDisk({
    '/work/p/.craft/.global-state': 'ACTIVE_CYCLE="1-c"\n',
    [`${B}/own.md`]: story('ready', 'title: Own\n'),
    [`${B}/next.md`]: story('ready', 'title: Next\n'),
    [`${B}/later.md`]: story('planning', 'title: Later\n'),
    '/work/p/.craft/cycles/1-c/stories/1-x.md': story('ready', 'story_number: 1\n'),
  })
  const choices = await readChoices(disk as never, '/work/p', `${B}/own.md`)
  expect(choices.map(c => c.path)).toEqual([`${B}/own.md`, `${B}/next.md`])
})

test('readChoices: a cycle row offers its own cycle only, never the cycle an old ACTIVE_CYCLE names', async () => {
  const MINE = '/work/p/.craft/cycles/2-d/stories'
  const disk = listingDisk({
    '/work/p/.craft/.global-state': 'ACTIVE_CYCLE="1-c"\n',
    [`${MINE}/1-a.md`]: story('ready', 'story_number: 1\n'),
    [`${MINE}/2-b.md`]: story('ready', 'story_number: 2\n'),
    '/work/p/.craft/cycles/1-c/stories/1-x.md': story('ready', 'story_number: 1\n'),
  })
  const choices = await readChoices(disk as never, '/work/p', `${MINE}/1-a.md`)
  expect(choices.map(c => c.path)).toEqual([`${MINE}/1-a.md`, `${MINE}/2-b.md`])
  expect(await whyNotStart(disk as never, '/work/p', `${MINE}/1-a.md`, choices[1]!)).toBe('')
  const elsewhere = describeChoice('/work/p/.craft/cycles/1-c/stories/1-x.md', story('ready', 'story_number: 1\n'))
  expect(await whyNotStart(disk as never, '/work/p', `${MINE}/1-a.md`, elsewhere)).toBe('Story 1 isn\'t there anymore')
})

// A disk that holds only the files given; a folder exists when a file sits under it.
const fakeDisk = (files: Record<string, string>, sessionId = 'sessL', root = '/work/p') => ({
  fs: {
    text: async (path: string) => {
      if (!(path in files)) throw new Error(`no file ${path}`)
      return files[path] ?? ''
    },
    entries: async () => [],
    has: async (path: string) => Object.keys(files).some(f => f === path || f.startsWith(`${path}/`)),
  },
  projectRoot: async () => root,
  home: async () => '/home/u',
  session: { root: async () => root, id: async () => sessionId },
})
const LATER = '---\nstatus: active\nchunks_total: 2\nchunks_complete: 1\ntitle: Later\n---\n### Chunk 1: a\n### Chunk 2: b\n'

test('take: a session building a backlog story draws that story, where it is', async () => {
  const disk = fakeDisk({
    '/work/p/.craft/.global-state': 'ACTIVE_CYCLE="1-c"\n',
    '/work/p/.craft/backlog/later.md': LATER,
    '/work/p/.craft/.gate/sessL': '/work/p/.craft/backlog/later.md\n',
  })
  const facts = await take(disk as never, { held: null, own: [] })
  expect(facts?.building?.path).toBe('/work/p/.craft/backlog/later.md')
  expect(facts?.building?.label).toBe('later')
  expect(facts?.building?.chunks.map(c => c.state)).toEqual(['done', 'building'])
  expect(facts?.building?.error).toBe('')
})

test('take: a backlog story named through a linked .craft (no .craft in the gate line) is read under the project', async () => {
  const disk = fakeDisk({
    '/work/p/.craft/.global-state': '',
    '/work/p/.craft/backlog/later.md': LATER,
    '/work/p/.craft/.gate/sessL': '/store/backlog/later.md\n',
  })
  const facts = await take(disk as never, { held: null, own: [] })
  expect(facts?.building?.path).toBe('/work/p/.craft/backlog/later.md')
})

test('take: a cycle story named through a linked .craft is still read in its cycle', async () => {
  const disk = fakeDisk({
    '/work/p/.craft/.global-state': '',
    '/work/p/.craft/cycles/2-d/stories/3-x.md': LATER,
    '/work/p/.craft/.gate/sessL': '/store/cycles/2-d/stories/3-x.md\n',
  })
  const facts = await take(disk as never, { held: null, own: [] })
  expect(facts?.building?.path).toBe('/work/p/.craft/cycles/2-d/stories/3-x.md')
})

test('take: a gate naming a file in no story folder draws no build', async () => {
  const disk = fakeDisk({
    '/work/p/.craft/.global-state': '',
    '/work/p/docs/later.md': LATER,
    '/work/p/.craft/.gate/sessL': '/work/p/docs/later.md\n',
  })
  const facts = await take(disk as never, { held: null, own: [] })
  expect(facts?.building).toBe(null)
})

// A monorepo top: /work/mono registers sub-projects a and b. Sub-project a's
// state names a cycle, which once made it the pick when nobody had picked.
const monoDisk = (extra: Record<string, string>, sessionId: string) => {
  const files: Record<string, string> = {
    '/work/mono/.git/HEAD': 'ref: refs/heads/main\n',
    '/work/mono/.craft/.global-state': 'PLANNING_CYCLE=""\n',
    '/work/mono/.craft/projects/a.md': '---\nname: a\npath: apps/a\n---\n',
    '/work/mono/.craft/projects/b.md': '---\nname: b\npath: apps/b\n---\n',
    '/work/mono/apps/a/.craft/.global-state': 'ACTIVE_CYCLE="1-c"\n',
    '/work/mono/apps/b/.craft/.global-state': 'PLANNING_CYCLE=""\n',
    ...extra,
  }
  return {
    fs: {
      text: async (path: string) => {
        if (!(path in files)) throw new Error(`no file ${path}`)
        return files[path] ?? ''
      },
      entries: async (path: string) =>
        Object.keys(files)
          .filter(f => f.startsWith(`${path}/`) && !f.slice(path.length + 1).includes('/'))
          .map(f => ({ name: f.slice(path.length + 1) })),
      has: async (path: string) => Object.keys(files).some(f => f === path || f.startsWith(`${path}/`)),
    },
    projectRoot: async () => '',
    home: async () => '/home/u',
    session: { root: async () => '/work/mono', id: async () => sessionId },
  }
}
const PICK_B = { '/work/mono/.craft/.session/sess-1/pinned-project': '/work/mono/apps/b\nb\n' }

test('findRoot: at a monorepo top, this terminal\'s own pick', async () => {
  expect(await findRoot(monoDisk(PICK_B, 'sess-1') as never)).toBe('/work/mono/apps/b')
})

test('findRoot: another terminal\'s pick is ignored', async () => {
  expect(await findRoot(monoDisk(PICK_B, 'sess-2') as never)).toBe('/work/mono')
})

test('findRoot: no pick is the top, even with one sub-project naming a cycle', async () => {
  expect(await findRoot(monoDisk({}, 'sess-1') as never)).toBe('/work/mono')
})

test('findRoot: an id that is not a session id never reaches a file, and the old shared pin is not read', async () => {
  const stray = {
    '/work/mono/.craft/x/pinned-project': '/work/mono/apps/b\nb\n',
    '/work/mono/.craft/.pinned-project': '/work/mono/apps/b\nb\n',
  }
  expect(await findRoot(monoDisk(stray, '../x') as never)).toBe('/work/mono')
  expect(await findRoot(monoDisk(stray, '') as never)).toBe('/work/mono')
})

// The layouts tests/test-project-lookups.sh runs through find-workshop.sh and
// check-write-permission.py: the band's lookup gives the same project.
const layoutDisk = (paths: string[], start: string, home = '/home/u') => {
  const files: Record<string, string> = Object.fromEntries(paths.map(p => [p, '']))
  return {
    fs: {
      text: async (path: string) => {
        if (!(path in files)) throw new Error(`no file ${path}`)
        return files[path] ?? ''
      },
      entries: async (path: string) =>
        Object.keys(files)
          .filter(f => f.startsWith(`${path}/`) && !f.slice(path.length + 1).includes('/'))
          .map(f => ({ name: f.slice(path.length + 1) })),
      has: async (path: string) => Object.keys(files).some(f => f === path || f.startsWith(`${path}/`)),
    },
    projectRoot: async () => '',
    home: async () => home,
    session: { root: async () => start, id: async () => 'sess-1' },
  }
}

test('findRoot: a sub-folder whose .craft holds stories, inside a set-up repository: the set-up project wins', async () => {
  const disk = layoutDisk(['/r/.git/HEAD', '/r/.craft/.global-state', '/r/.craft/project.md', '/r/pkg/.craft/cycles/1-x/stories/.keep'], '/r/pkg')
  expect(await findRoot(disk as never)).toBe('/r')
})

test('findRoot: a registered sub-project with stories but no markers: the top with no pick, the sub-project once picked', async () => {
  const paths = ['/m/.git/HEAD', '/m/.craft/.global-state', '/m/w/.craft/cycles/1-c/stories/.keep']
  const withRegistry = (extra: Record<string, string>) => {
    const disk = layoutDisk(paths, '/m/w')
    const base = disk.fs.text
    const files: Record<string, string> = { '/m/.craft/projects/w.md': '---\nname: w\npath: w\n---\n', ...extra }
    return {
      ...disk,
      fs: {
        text: async (p: string) => (p in files ? files[p] ?? '' : base(p)),
        entries: async (p: string) => [
          ...(await disk.fs.entries(p)),
          ...Object.keys(files).filter(f => f.startsWith(`${p}/`) && !f.slice(p.length + 1).includes('/')).map(f => ({ name: f.slice(p.length + 1) })),
        ],
        has: async (p: string) => (await disk.fs.has(p)) || Object.keys(files).some(f => f === p || f.startsWith(`${p}/`)),
      },
    }
  }
  expect(await findRoot(withRegistry({}) as never)).toBe('/m')
  expect(await findRoot(withRegistry({ '/m/.craft/.session/sess-1/pinned-project': '/m/w\nw\n' }) as never)).toBe('/m/w')
})

test('findRoot: a set-up project, entered from a sub-folder; and one described by project.md only', async () => {
  expect(await findRoot(layoutDisk(['/p/.git/HEAD', '/p/.craft/.global-state', '/p/src/.keep'], '/p/src') as never)).toBe('/p')
  expect(await findRoot(layoutDisk(['/q/.git/HEAD', '/q/.craft/project.md'], '/q') as never)).toBe('/q')
})

test('findRoot: a repository whose .craft holds stories but was never set up', async () => {
  expect(await findRoot(layoutDisk(['/s/.git/HEAD', '/s/.craft/backlog/.keep'], '/s') as never)).toBe('/s')
})

test('findRoot: a stray .craft in the home folder, and no .craft at all, are no project', async () => {
  expect(await findRoot(layoutDisk(['/home/u/.craft/.global-state', '/home/u/.craft/cycles/.keep', '/home/u/work/.keep'], '/home/u/work') as never)).toBe('')
  expect(await findRoot(layoutDisk(['/n/.git/HEAD'], '/n') as never)).toBe('')
})
