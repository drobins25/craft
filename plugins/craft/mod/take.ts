import type { EngineInterface } from 'claude-code'

import type { Choice, PlanStage, ProgressChunk, ProgressSnapshot } from '../types'

// The six engine calls this file makes. register.tsx builds one from the engine
// object, so the engine object itself never leaves that file.
export type Disk = {
  fs: {
    text(path: string): Promise<string>
    entries(path: string): ReturnType<EngineInterface['fs']['list']>
    has(path: string): ReturnType<EngineInterface['fs']['exists']>
  }
  // The CRAFT_PROJECT_ROOT variable; the engine wants the variable's name written out at the call.
  projectRoot(): ReturnType<EngineInterface['env']['get']>
  // The HOME variable, read the same way: the home folder is never a project.
  home(): ReturnType<EngineInterface['env']['get']>
  session: {
    root(): ReturnType<EngineInterface['session']['root']>
    id(): ReturnType<EngineInterface['session']['id']>
  }
}

const MAX_CHUNKS = 99

// What a story file says about the build it is part of.
export type BuildingFacts = {
  path: string
  label: string
  title: string
  storyStatus: string
  chunks: ProgressChunk[]
  error: string
}

export type StagedStory = { path: string; label: string; title: string; stage: PlanStage }

// Everything one sweep reads from disk. `compose` turns it, with the session's
// flags, into the snapshot the band draws.
export type DiskFacts = {
  root: string
  own: StagedStory[]
  building: BuildingFacts | null
  heldComplete: BuildingFacts | null
  heldReady: { path: string; label: string; title: string } | null
  // Story implement stopped this session's build: the story carries build_stopped: true.
  stopped: boolean
  motion: boolean
}

// What the session knows that no file says: how many question cards are open.
export type SessionFlags = { waiting: number }

function trimSlashes(path: string): string {
  return path.replace(/\/+$/, '')
}

// The leading `---` block of a story or registry file; empty when there is none.
export function frontmatter(text: string): string {
  return text.match(/^---\r?\n([\s\S]*?)\r?\n---/)?.[1] ?? ''
}

// Drawn text never carries a control character (C0, DEL or C1): the engine
// refuses a Text holding one, and the whole band would then draw nothing.
function clean(value: string): string {
  return value.replace(/[\u0000-\u001f\u007f-\u009f]/g, '')
}

export function field(block: string, name: string): string {
  const m = block.match(new RegExp(`^${name}:[ \\t]*(.*)$`, 'm'))
  return clean(m?.[1] ?? '').trim().replace(/^["']|["']$/g, '')
}

// Craft's state files are shell assignments, KEY="value", one per line.
export function stateField(text: string, name: string): string {
  const m = text.match(new RegExp(`^${name}="?([^"\\n]*)"?\\s*$`, 'm'))
  return clean(m?.[1] ?? '').trim()
}

// The sheen is on unless the project's settings file says `progress_band_motion: false`;
// a missing file or key, or any other value, leaves it on. A trailing ` # comment`
// is not part of the value, and quotes around the value are stripped after it goes.
export function motionOn(settings: string): boolean {
  return field(settings, 'progress_band_motion').replace(/\s+#.*$/, '').replace(/^["']|["']$/g, '') !== 'false'
}

async function readOr(disk: Disk, path: string): Promise<string> {
  try {
    return await disk.fs.text(path)
  } catch {
    return ''
  }
}

async function listOr(disk: Disk, path: string): Promise<string[]> {
  try {
    return (await disk.fs.entries(path)).map(entry => entry.name)
  } catch {
    return []
  }
}

export const STAGES: readonly PlanStage[] = ['content-check', 'alignment-check', 'direction', 'planner', 'plan-check', 'triage']

// A story's planning step is its `planning_stage` field when that is one of the
// six steps; nothing else on the story says where planning stands.
export function stageOf(text: string): PlanStage | null {
  const value = field(frontmatter(text), 'planning_stage')
  return STAGES.find(stage => stage === value) ?? null
}

// The paths the planning-stage script named in its output, split by what it did.
export function parseStageLines(stdout: string): { set: string[]; cleared: string[] } {
  const found = { set: [] as string[], cleared: [] as string[] }
  for (const line of stdout.split(/\r?\n/)) {
    const m = line.match(/^Planning stage (set to [a-z-]+|cleared): (\/.+)$/)
    if (!m?.[2]) continue
    if (m[1] === 'cleared') found.cleared.push(m[2])
    else found.set.push(m[2])
  }
  return found
}

const parentOf = (dir: string): string => dir.slice(0, dir.lastIndexOf('/'))

// The folder holding craft's state for `start`, the way find-workshop.sh finds
// it: `start` itself when its .craft folder holds stories (cycles or backlog),
// set up or not; else the
// nearest folder up with an initialized project, then one with a project
// description, climbing no further than the repository's top (the nearest
// folder up holding .git). The home folder and the folders above it never count.
async function nearestCraftFolder(disk: Disk, start: string): Promise<string> {
  const home = trimSlashes((await disk.home()) ?? '')
  const allowed = (dir: string): boolean =>
    dir !== '' && dir !== '/' && dir !== home && !`${home}/`.startsWith(`${dir}/`)
  if (!allowed(start)) return ''
  if ((await disk.fs.has(`${start}/.craft/cycles`)) || (await disk.fs.has(`${start}/.craft/backlog`))) return start
  let top = ''
  for (let dir = start; allowed(dir); dir = parentOf(dir)) {
    if (await disk.fs.has(`${dir}/.git`)) {
      top = dir
      break
    }
  }
  for (const marker of ['/.craft/.global-state', '/.craft/project.md']) {
    for (let dir = start; allowed(dir); dir = parentOf(dir)) {
      if (await disk.fs.has(dir + marker)) return dir
      if (dir === top) break
    }
  }
  return ''
}

// Where the project lives, found the way craft's own scripts find it: the
// project-root setting, else the nearest folder up from the session with craft's
// state. At a monorepo top with registered sub-projects, the pinned project,
// else the one sub-project with an active cycle, else the top itself. Craft
// also requires that top to be the repository root; a registry stands for it here.
export async function findRoot(disk: Disk): Promise<string> {
  const fromEnv = trimSlashes((await disk.projectRoot()) ?? '')
  if (fromEnv && (await disk.fs.has(`${fromEnv}/.craft`))) return fromEnv

  const top = await nearestCraftFolder(disk, trimSlashes(await disk.session.root()))
  if (!top) return ''

  const subProjects: string[] = []
  for (const name of await listOr(disk,`${top}/.craft/projects`)) {
    if (!name.endsWith('.md')) continue
    const relative = trimSlashes(field(frontmatter(await readOr(disk,`${top}/.craft/projects/${name}`)), 'path'))
    if (relative && (await disk.fs.has(`${top}/${relative}/.craft`))) subProjects.push(`${top}/${relative}`)
  }
  if (subProjects.length === 0) return top

  const pinned = trimSlashes(((await readOr(disk,`${top}/.craft/.pinned-project`)).split('\n')[0] ?? '').trim())
  if (pinned && (await disk.fs.has(`${pinned}/.craft`))) return pinned

  const active: string[] = []
  for (const sub of subProjects) {
    if (stateField(await readOr(disk,`${sub}/.craft/.global-state`), 'ACTIVE_CYCLE')) active.push(sub)
  }
  return active.length === 1 ? (active[0] ?? top) : top
}

// Chunk n is done once its story is complete or craft has moved past it, building
// while it is the active story's current chunk, and waiting otherwise.
function chunkStates(storyStatus: string, count: number, chunksComplete: number): ProgressChunk[] {
  return Array.from({ length: count }, (_, i) => {
    const n = i + 1
    let state: ProgressChunk['state'] = 'waiting'
    if (storyStatus === 'complete' || n <= chunksComplete) state = 'done'
    else if (storyStatus === 'active' && n === chunksComplete + 1) state = 'building'
    return { n, state }
  })
}

// `meta` is the story's frontmatter, parsed once by the caller.
function describeStory(path: string, text: string, meta: string): BuildingFacts {
  const storyStatus = field(meta, 'status')
  const number = field(meta, 'story_number')
  const headings = (text.match(/^### Chunk \d+:/gm) ?? []).length
  // A story's chunk count is bounded so a bad frontmatter value cannot make
  // every refresh allocate and draw an unbounded row of balls.
  const total = Math.min(parseInt(field(meta, 'chunks_total'), 10) || headings, MAX_CHUNKS)
  const chunksComplete = parseInt(field(meta, 'chunks_complete'), 10) || 0
  const basename = clean((path.split('/').pop() ?? '').replace(/\.md$/, ''))

  return {
    path,
    label: number ? `Story ${number}` : basename,
    title: field(meta, 'title'),
    storyStatus,
    chunks: chunkStates(storyStatus, total, chunksComplete),
    error: '',
  }
}

function describeStaged(path: string, text: string, stage: PlanStage): StagedStory {
  const meta = frontmatter(text)
  const number = field(meta, 'story_number')
  const basename = clean((path.split('/').pop() ?? '').replace(/\.md$/, ''))
  return { path, label: number ? `Story ${number}` : basename, title: field(meta, 'title'), stage }
}

const fileName = (path: string): string => path.split('/').pop() ?? ''
const byFileName = (a: { path: string }, b: { path: string }): number => {
  const [x, y] = [fileName(a.path), fileName(b.path)]
  return x < y ? -1 : x > y ? 1 : 0
}

// The session's own stories that still carry a stage. A path whose file lost its
// field or cannot be read is left out; the session's own set forgets it only
// when the planning-stage script says so.
async function readOwn(disk: Disk, paths: readonly string[]): Promise<StagedStory[]> {
  const stories: StagedStory[] = []
  for (const path of new Set(paths)) {
    const text = await readOr(disk,path)
    const stage = text ? stageOf(text) : null
    if (stage) stories.push(describeStaged(path, text, stage))
  }
  return stories.sort(byFileName)
}

// The ready row follows the stories this session planned and nothing else: a
// story on its list is a row while its file carries no stage and reads ready,
// and stops being one when the file stops reading ready (the build began). With
// several, the one the chooser lists first: the lowest story number, else the
// file name.
async function readOwnReady(disk: Disk, own: readonly string[]): Promise<DiskFacts['heldReady']> {
  let best: { path: string; label: string; title: string; number: number } | null = null
  for (const path of new Set(own)) {
    const text = await readOr(disk,path)
    if (!text || !readyToStart(text)) continue
    const row = describeChoice(path, text)
    const number = sortNumber(row)
    if (!best || number < best.number || (number === best.number && byFileName(row, best) < 0)) {
      best = { path, label: row.label, title: row.title, number }
    }
  }
  return best ? { path: best.path, label: best.label, title: best.title } : null
}

// Once this session builds nothing, a story that was finished keeps its complete
// row; anything else, or a file that cannot be read, draws nothing.
async function holdFinished(
  disk: Disk,
  root: string,
  held: ProgressSnapshot | null,
): Promise<BuildingFacts | null> {
  if (!held || held.view !== 'building' || !held.path.startsWith(`${root}/`)) return null
  const text = await readOr(disk,held.path)
  const meta = frontmatter(text)
  if (field(meta, 'status') !== 'complete') return null
  return describeStory(held.path, text, meta)
}

// The story this session's own write gate holds: its gate file, named by the
// session id, has the story file's absolute path on its first or second line.
// Where the story is built comes from its own path, by story-cycle.sh's rule: a
// file in cycles/<cycle>/stories/ is in that cycle, and a file whose own folder
// is backlog is a backlog story, built where it is. `.craft` is not part of the
// check, so a project reached through a symlinked folder still matches; the
// story is then read under the project's own .craft. Returns the story's folder
// under .craft and its file name, or null when there is no session id or gate
// file, it cannot be read, or it names no story in a cycle or the backlog.
async function ownGateStory(disk: Disk, root: string): Promise<{ dir: string; file: string } | null> {
  try {
    const id = await disk.session.id()
    if (!id || id.includes('/')) return null
    const lines = (await disk.fs.text(`${root}/.craft/.gate/${id}`)).split('\n').slice(0, 2)
    for (const raw of lines) {
      const line = raw.trimEnd()
      if (!line.startsWith('/') || !line.endsWith('.md')) continue
      const parts = line.split('/').filter(part => part !== '')
      const file = parts[parts.length - 1]
      const folder = parts[parts.length - 2]
      if (!file) continue
      if (folder === 'stories' && parts[parts.length - 4] === 'cycles') {
        const cycle = parts[parts.length - 3]
        if (cycle && cycle !== '.' && cycle !== '..') return { dir: `.craft/cycles/${cycle}/stories`, file }
      }
      if (folder === 'backlog') return { dir: '.craft/backlog', file }
    }
  } catch {
    // An unreadable gate file is no gate.
  }
  return null
}

// Ready means the triage flip has happened: status `ready` and no planning stage.
export function readyToStart(text: string): boolean {
  const meta = frontmatter(text)
  return field(meta, 'status') === 'ready' && field(meta, 'planning_stage') === ''
}

export function describeChoice(path: string, text: string): Choice {
  const meta = frontmatter(text)
  const number = field(meta, 'story_number')
  const basename = clean(fileName(path).replace(/\.md$/, ''))
  return { path, label: number ? `Story ${number}` : basename, title: field(meta, 'title') }
}

// The number a story sorts by: its story number, else its file name's leading digits.
function sortNumber(choice: Choice): number {
  const digits = choice.label.match(/^Story (\d+)$/)?.[1] ?? fileName(choice.path).match(/^\d+/)?.[0]
  return digits === undefined ? Infinity : Number(digits)
}

// The row's own story first, then the rest by story number; unnumbered stories
// come after every numbered one, by file name.
export function orderChoices(own: Choice | null, others: Choice[]): Choice[] {
  const rest = others
    .filter(choice => choice.path !== own?.path)
    .sort((a, b) => {
      const [x, y] = [sortNumber(a), sortNumber(b)]
      return x === y ? byFileName(a, b) : x < y ? -1 : 1
    })
  return own ? [own, ...rest] : rest
}

async function activeCycle(disk: Disk, root: string): Promise<string> {
  return stateField(await readOr(disk,`${root}/.craft/.global-state`), 'ACTIVE_CYCLE')
}

async function cycleStoriesDir(disk: Disk, root: string): Promise<string> {
  const cycle = await activeCycle(disk,root)
  return cycle ? `${root}/.craft/cycles/${cycle}/stories` : ''
}

// The stories the chooser offers: the row's own story when it still reads ready,
// then every ready story in the active cycle. Read only when the person asks.
export async function readChoices(disk: Disk, root: string, ownPath: string): Promise<Choice[]> {
  const ownText = await readOr(disk,ownPath)
  const own = ownText && readyToStart(ownText) ? describeChoice(ownPath, ownText) : null
  const dir = await cycleStoriesDir(disk,root)
  const others: Choice[] = []
  if (dir) {
    const listing = await disk.fs.entries(dir).catch(() => [])
    for (const entry of listing) {
      if (entry.kind !== 'file' || !entry.name.endsWith('.md')) continue
      const path = `${dir}/${entry.name}`
      const text = await readOr(disk,path)
      if (text && readyToStart(text)) others.push(describeChoice(path, text))
    }
  }
  return orderChoices(own, others)
}

// Why a chosen story cannot start now; '' when it can: first the cycle (the
// row's own story may live outside it), then readiness. Another story being
// built is never a reason.
export function blockReason(
  choice: Choice,
  text: string,
  ownPath: string,
  cycleStories: string,
): string {
  if (choice.path !== ownPath && (!cycleStories || !choice.path.startsWith(`${cycleStories}/`) || !text)) {
    return `${choice.label} isn't in the active cycle anymore`
  }
  if (!text || !readyToStart(text)) return `${choice.label} isn't ready anymore`
  return ''
}

export async function whyNotStart(disk: Disk, root: string, ownPath: string, choice: Choice): Promise<string> {
  const cycleStories = await cycleStoriesDir(disk,root)
  const text = await readOr(disk,choice.path)
  return blockReason(choice, text, ownPath, cycleStories)
}

// What the project's files say about this terminal's own work, read lazily in
// precedence order: the stories this session is planning, then the story its own
// gate builds, then its held rows (the ready row, else the story it finished). A
// tier is not read once a higher one is found. Another terminal's planning or
// build is never read, and no tier needs the active cycle, so a story planned
// from the backlog or built in another cycle still draws. Only a gate's story
// whose file cannot be read draws an error.
export async function take(
  disk: Disk,
  input: { held: ProgressSnapshot | null; own: readonly string[] },
): Promise<DiskFacts | null> {
  const root = await findRoot(disk)
  if (!root) return null

  const motion = motionOn(await readOr(disk,`${root}/.craft/settings.yaml`))
  const facts: DiskFacts = {
    root,
    own: [],
    building: null,
    heldComplete: null,
    heldReady: null,
    stopped: false,
    motion,
  }

  facts.own = await readOwn(disk,input.own.filter(path => path.startsWith(`${root}/.craft/`)))
  if (facts.own.length > 0) return facts

  facts.heldReady = await readOwnReady(disk, input.own.filter(path => path.startsWith(`${root}/.craft/`)))

  // The build draws the story this session's own gate file names, in that
  // story's own cycle or the backlog, at the chunk its own count says; a session
  // whose gate names no story shows what it would with no build running.
  const own = await ownGateStory(disk, root)
  if (own) {
    const path = `${root}/${own.dir}/${own.file}`
    const text = await readOr(disk, path)
    const meta = frontmatter(text)
    facts.stopped = field(meta, 'build_stopped') === 'true'
    facts.building = text
      ? describeStory(path, text, meta)
      : { path: '', label: '', title: '', storyStatus: '', chunks: [], error: `Can't read story file ${own.file}` }
    return facts
  }

  // With no ready row, the story this session finished keeps its row.
  if (!facts.heldReady) facts.heldComplete = await holdFinished(disk, root, input.held)
  return facts
}

// The story the clock belongs to: a planning view's story, or the group of
// several. The building view has no clock.
function clockSubject(snap: ProgressSnapshot | null): string | null {
  if (!snap) return null
  if (snap.view === 'planning') return snap.path
  return snap.view === 'planning-many' ? 'many' : null
}

// The one place the view is chosen: from what the disk says and what the
// session knows. Pure, so every precedence row is tested without an engine.
export function compose(
  facts: DiskFacts | null,
  flags: SessionFlags,
  held: ProgressSnapshot | null,
  now: number,
): ProgressSnapshot | null {
  if (!facts) return null

  const common = {
    validating: false,
    stopped: false,
    waitingOnUser: flags.waiting > 0,
    motion: facts.motion,
    error: '',
  }
  // The minutes since this story's planning first showed; the clock starts over
  // whenever the story shown is not the one the last snapshot showed.
  const clock = (subject: string) => {
    const since = clockSubject(held) === subject && held ? held.since : now
    return { since, minutes: Math.floor((now - since) / 60000) }
  }
  const planning = (list: StagedStory[]): ProgressSnapshot => {
    const stories = [...list].sort(byFileName)
    const [only] = stories
    if (only && stories.length === 1) {
      return {
        ...common,
        view: 'planning',
        path: only.path,
        label: only.label,
        title: only.title,
        storyStatus: '',
        chunks: [],
        stage: only.stage,
        stages: [only.stage],
        ...clock(only.path),
      }
    }
    return {
      ...common,
      view: 'planning-many',
      path: '',
      label: `${stories.length} stories`,
      title: '',
      storyStatus: '',
      chunks: [],
      stage: '',
      stages: stories.map(story => story.stage),
      ...clock('many'),
    }
  }
  const ready = (row: NonNullable<DiskFacts['heldReady']>): ProgressSnapshot => ({
    ...common,
    view: 'planning',
    path: row.path,
    label: row.label,
    title: row.title,
    storyStatus: '',
    chunks: [],
    stage: 'ready',
    stages: [],
    ...clock(row.path),
  })
  // Validating is read from the story file: every chunk built and the story not
  // complete. A stopped build is neither building nor validating.
  const building = (shown: BuildingFacts, stopped: boolean): ProgressSnapshot => ({
    ...common,
    view: 'building',
    ...shown,
    stopped: stopped && shown.storyStatus !== 'complete',
    validating:
      !stopped &&
      shown.storyStatus !== 'complete' &&
      shown.chunks.length > 0 &&
      shown.chunks.every(c => c.state === 'done'),
    stage: '',
    stages: [],
    since: 0,
    minutes: 0,
  })

  if (facts.own.length > 0) return planning(facts.own)

  // The terminal that is building shows its build; the ready row for the next
  // story comes back once that build is finished.
  if (facts.building) return building(facts.building, facts.stopped)
  if (facts.heldReady) return ready(facts.heldReady)
  if (facts.heldComplete) return building(facts.heldComplete, false)
  return null
}
