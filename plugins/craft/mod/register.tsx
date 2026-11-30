import { atom, read, update } from 'claude-code'
import type { EngineInterface, Register, Timer } from 'claude-code'

import type { Chooser } from '../types'

import { draw, drawChooser, FRAME_MS, FRAMES, moves } from './draw'
import type { ChooserActions } from './draw'
import { compose, findRoot, parseStageLines, readChoices, take, whyNotStart } from './take'
import type { Disk, DiskFacts, ScanEntry } from './take'

// The band's session-only values: whether the user hid it, the snapshot it
// draws, the planning stories this session owns, and the sheen's frame. Nothing
// here is written to disk. The shape tag changes whenever the snapshot does, so
// a value an older version left reads as absent and the band redraws from disk.
export const progressHidden = atom({ plugin: 'craft', key: 'progressHidden' } as const, false)
export const progress = atom({ plugin: 'craft', key: 'progress' } as const, null, {
  shape: 'progress-2',
})
export const ownPlanning = atom({ plugin: 'craft', key: 'ownPlanning' } as const, [] as string[], {
  shape: 'progress-2',
})
export const progressFrame = atom({ plugin: 'craft', key: 'progressFrame' } as const, 0)

// The story chooser the ready row opens: the stories it lists, the page, the
// pick, and why the last start was refused. Session memory only, so a stored
// value an older version left reads as absent.
const CLOSED: Chooser = { mode: '', own: '', choices: [], picked: 0, start: 0, earlier: [], reason: '' }
export const chooser = atom({ plugin: 'craft', key: 'chooser' } as const, CLOSED, { shape: 'chooser-1' })

const REFRESH_MS = 3000
// A timer that has not ticked in this many periods is taken for dead and restarted.
const STALE_PERIODS = 3
const VALIDATORS = /(^|:)(chunk-validator|claims-auditor)$/

// A repeating timer and when it last ticked. `generation` lets a restart that
// began first lose to one that began later.
type Ticker = { timer: Timer | null; lastTickAt: number; generation: number }

const cache = new Map<string, ScanEntry>()
const refreshTicker: Ticker = { timer: null, lastTickAt: 0, generation: 0 }
const frameTicker: Ticker = { timer: null, lastTickAt: 0, generation: 0 }

// Whether this session has a surface to draw on; a -p run or the SDK has none,
// so every hook below only forwards.
let live = false
let waiting = 0
const validators = new Set<string>()
// Subagents whose first turn started before the engine listed them: their type
// is unknown, so the refresh tick looks them up again.
const unlisted = new Set<string>()
let lastFacts: DiskFacts | null = null
// Set while start checks the story and the slot and fills the prompt box, cleared
// only when the start handler returns: a redraw or a turn end during the file
// reads must not let a second start through.
let starting = false
// Counts session starts, so a start that began in an earlier session leaves this one's chooser alone.
let session = 0

let inFlight: Promise<void> | null = null
let readsBegan = false
let again = false
let publishing: Promise<void> = Promise.resolve()

// The engine calls take.ts makes, each written as a plain $.noun.method(...) here,
// so take.ts gets these five and never the engine object.
function disk($: EngineInterface): Disk {
  return {
    fs: {
      text: path => $.fs.read(path),
      entries: path => $.fs.list(path),
      has: path => $.fs.exists(path),
    },
    projectRoot: () => $.env.get('CRAFT_PROJECT_ROOT'),
    session: { root: () => $.session.root() },
  }
}

// Stores the composed snapshot only when it changed, since every write redraws
// the band. Publishes queue, so the last one always carries the latest flags.
async function publishNow($: EngineInterface): Promise<void> {
  try {
    const held = await read($, progress)
    const next = compose(
      lastFacts,
      { waiting, validating: validators.size > 0 },
      held,
      await $.clock.now(),
    )
    if (JSON.stringify(next) !== JSON.stringify(held)) {
      await update($, progress, () => next)
    }
  } catch {
    // A failed write leaves the band as it was; the next event or tick publishes again.
  }
}

function publish($: EngineInterface): Promise<void> {
  publishing = publishing.then(() => publishNow($))
  return publishing
}

// One read sweep: the only disk access besides the planning-stage wrap. Never throws.
async function readOnce($: EngineInterface): Promise<void> {
  try {
    const held = await read($, progress)
    const own = await read($, ownPlanning)
    readsBegan = true
    lastFacts = await take(disk($), { held, own, cache })
    await publish($)
  } catch {
    // A failed read leaves the band as it was; the next tick tries again.
  }
}

// Requests that arrive before a sweep has read anything join it; one that
// arrives later asks for exactly one more sweep. Two sweeps never run at once.
function requestRefresh($: EngineInterface): Promise<void> {
  if (inFlight) {
    if (readsBegan) again = true
    return inFlight
  }
  const run = (async () => {
    do {
      again = false
      readsBegan = false
      await readOnce($)
    } while (again)
  })()
  inFlight = run.finally(() => {
    inFlight = null
  })
  return inFlight
}

async function runTicker($: EngineInterface, ticker: Ticker, ms: number, tick: () => Promise<void>): Promise<void> {
  ticker.timer?.cancel()
  ticker.timer = null
  const generation = (ticker.generation += 1)
  const at = await $.clock.now()
  if (generation !== ticker.generation) return
  ticker.lastTickAt = at
  ticker.timer = $.clock.every(ms, () => {
    void (async () => {
      try {
        ticker.lastTickAt = await $.clock.now()
        await tick()
      } catch {
        // A failed tick is skipped; the next period tries again.
      }
    })()
  })
}

function stop(ticker: Ticker): void {
  ticker.generation += 1
  ticker.timer?.cancel()
  ticker.timer = null
}

// A validator the engine no longer lists as running ended without its turn
// reaching this module, so it must not hold the band on `validating`.
async function dropEndedValidators($: EngineInterface): Promise<void> {
  if (validators.size === 0) return
  try {
    const running = new Set(
      (await $.agent.list()).filter(a => a.status === 'pending' || a.status === 'running').map(a => a.id),
    )
    const before = validators.size
    for (const id of [...validators]) if (!running.has(id)) validators.delete(id)
    if (validators.size !== before) await publish($)
  } catch {
    // No agent list here: a validator's own turn end still clears it.
  }
}

// A subagent's first turn names it: when the engine lists it as a validator,
// the band holds on `validating` until its turn ends. An id the engine does not
// list yet is kept in `unlisted` and looked up again on the refresh tick.
async function adoptValidator($: EngineInterface, id: string): Promise<void> {
  try {
    const mine = (await $.agent.list()).find(a => a.id === id)
    if (!mine) {
      unlisted.add(id)
      return
    }
    unlisted.delete(id)
    if (!VALIDATORS.test(mine.type) || (mine.status !== 'pending' && mine.status !== 'running')) return
    validators.add(id)
    await publish($)
  } catch {
    // No agent list here: the band stays as it was.
  }
}

async function adoptUnlisted($: EngineInterface): Promise<void> {
  for (const id of [...unlisted]) await adoptValidator($, id)
}

// The ready row's control: turns the band into the story chooser, listing the
// row's own story first and then the active cycle's ready stories. It runs
// nothing; the list is read here, on the press, never on the band's refresh.
async function openChooser($: EngineInterface): Promise<void> {
  try {
    const snap = await read($, progress)
    if (!snap || snap.stage !== 'ready' || snap.slotHolder !== '') return
    const root = lastFacts?.root || (await findRoot(disk($)))
    if (!root) return
    const choices = await readChoices(disk($), root, snap.path)
    if (choices.length === 0) return
    await update($, chooser, (): Chooser => ({ mode: 'list', own: snap.path, choices, picked: 0, start: 0, earlier: [], reason: '' }))
  } catch {
    // A failed read leaves the ready row as it was.
  }
}

// The chooser's start: checks the picked story and the slot against the disk
// once more, then puts /craft:story-implement for the story's project-relative
// path in the prompt box, so the command opens that story and no other once the
// user presses Enter. The band runs nothing itself. The command is appended, so
// what the user already typed stays and the command follows it on its own line;
// Claude reads a slash command anywhere in the message. A chooser the user
// closed during the check, or one a new session replaced, gets nothing in the
// box. A fill the box refuses reopens the list saying the story didn't start,
// unless a new session began.
async function startChosen($: EngineInterface): Promise<void> {
  if (starting) return
  starting = true
  const began = session
  try {
    const held = await read($, chooser)
    const choice = held.mode === 'confirm' ? held.choices[held.picked] : undefined
    const root = lastFacts?.root || (await findRoot(disk($)))
    if (!choice || !root || !choice.path.startsWith(`${root}/`)) return
    const reason = await whyNotStart(disk($), root, held.own, choice)
    if (reason) {
      // Nothing runs: the list is read again from page one so it shows what is startable now.
      // A chooser the user closed during the check stays closed.
      const choices = await readChoices(disk($), root, held.own)
      await update($, chooser, (v): Chooser =>
        v.mode === '' ? v : { mode: 'list', own: held.own, choices, picked: 0, start: 0, earlier: [], reason },
      )
      return
    }
    // A chooser the user closed during the check gets nothing in the box, and a new session's is left as it is.
    if ((await read($, chooser)).mode === '' || began !== session) return
    await update($, chooser, () => CLOSED)
    const command = `/craft:story-implement ${choice.path.slice(root.length + 1)}`
    let filled = false
    try {
      // Read just before the fill to pick the separator and to skip a command already waiting there;
      // append never replaces a draft, even one typed since.
      const draft = (await $.prompt.read()).text
      filled =
        draft.split('\n').some(line => line.trim() === command) ||
        (await $.prompt.fill({ text: draft.trim() === '' ? command : `\n${command}`, mode: 'append' })).isFilled
    } catch {
      // A failed fill is a refused one.
    }
    if (!filled) {
      // A refused fill reopens the list, read again, with line 1 saying so, and start is pressable again.
      // A new session's chooser is left as it is.
      if (began !== session) return
      const choices = await readChoices(disk($), root, held.own)
      const reason = `${choice.label} didn't start, try again`
      await update($, chooser, (v): Chooser =>
        v.mode !== '' ? v : { mode: 'list', own: held.own, choices, picked: 0, start: 0, earlier: [], reason },
      )
    }
  } catch {
    // A failed read or write leaves start pressable again.
  } finally {
    starting = false
  }
}

function chooserActions($: EngineInterface): ChooserActions {
  return {
    pick: index => void update($, chooser, (v): Chooser => ({ ...v, mode: 'confirm', picked: index, reason: '' })),
    page: start => void update($, chooser, (v): Chooser => ({ ...v, start, earlier: [...v.earlier, v.start] })),
    earlier: () =>
      void update($, chooser, (v): Chooser => ({ ...v, start: v.earlier[v.earlier.length - 1] ?? 0, earlier: v.earlier.slice(0, -1) })),
    cancel: () => void update($, chooser, () => CLOSED),
    back: () => void update($, chooser, (v): Chooser => ({ ...v, mode: 'list', reason: '' })),
    start: () => void startChosen($),
  }
}

// Remembers the stories the planning-stage script names, so the band knows which
// are this session's. The set is written only when it changes.
async function rememberOwn($: EngineInterface, stdout: string): Promise<void> {
  const { set, cleared } = parseStageLines(stdout)
  const root = lastFacts?.root || (await findRoot(disk($)))
  if (!root) return
  const inProject = (path: string) => path.startsWith(`${root}/.craft/`)
  const was = await read($, ownPlanning)
  const now = [...was.filter(path => !cleared.includes(path)), ...set.filter(path => inProject(path) && !was.includes(path))]
  if (now.length === was.length && now.every((path, i) => path === was[i])) return
  await update($, ownPlanning, () => now)
  await requestRefresh($)
}

function refreshTick($: EngineInterface): () => Promise<void> {
  return async () => {
    await adoptUnlisted($)
    await dropEndedValidators($)
    await requestRefresh($)
  }
}

function frameTick($: EngineInterface): () => Promise<void> {
  return async () => {
    const snap = await read($, progress)
    if (!snap || !moves(snap) || (await read($, progressHidden))) return
    await update($, progressFrame, n => (n + 1) % FRAMES)
  }
}

function startRefresh($: EngineInterface): Promise<void> {
  const tick = refreshTick($)
  return runTicker($, refreshTicker, REFRESH_MS, tick)
}

function startFrames($: EngineInterface): Promise<void> {
  const tick = frameTick($)
  return runTicker($, frameTicker, FRAME_MS, tick)
}

// Called first by every event hook: a timer the engine refused a period of has
// ended for good, and a session that goes on has to bring it back.
async function revive($: EngineInterface): Promise<void> {
  const now = await $.clock.now()
  if (refreshTicker.timer && now - refreshTicker.lastTickAt > STALE_PERIODS * REFRESH_MS) await startRefresh($)
  if (frameTicker.timer && now - frameTicker.lastTickAt > STALE_PERIODS * FRAME_MS) await startFrames($)
}

export const register: Register = on => {
  on('session.start', async ($, e, next) => {
    await $.command.register({
      name: 'craft-progress',
      description: "Show or hide craft's progress band above the prompt",
    })
    waiting = 0
    validators.clear()
    unlisted.clear()
    lastFacts = null
    starting = false
    session += 1
    stop(refreshTicker)
    stop(frameTicker)
    live = e.surface !== null
    if (live) {
      await Promise.all([startRefresh($), startFrames($)])
      await requestRefresh($)
    }
    await update($, chooser, () => CLOSED)

    return next(e)
  })

  on('command.run', { command: 'craft-progress' }, async $ => {
    const hidden = await update($, progressHidden, was => !was)

    return { text: hidden ? 'Craft progress hidden.' : 'Craft progress shown.' }
  })

  on('turn.start', async ($, e, next) => {
    if (!live) return next(e)
    await revive($)
    if (e.agentId === undefined) {
      // A new main-loop turn means no card from an earlier one is still open.
      waiting = 0
      await publish($)
    } else {
      await adoptValidator($, e.agentId)
    }
    return next(e)
  })

  on('turn.complete', async ($, e, next) => {
    if (!live) return next(e)
    await revive($)
    if (e.agentId === undefined) return next(e)
    validators.delete(e.agentId)
    unlisted.delete(e.agentId)
    await publish($)
    return next(e)
  })

  on('tool.call', { tool: 'AskUserQuestion' }, async ($, e, next) => {
    if (!live) return next(e)
    await revive($)
    waiting += 1
    await publish($)
    try {
      return await next(e)
    } finally {
      waiting = Math.max(0, waiting - 1)
      await publish($)
    }
  }).catch(($, e, next) => next(e))

  on('tool.call', { tool: 'Bash' }, async ($, e, next) => {
    if (!e.command.includes('planning-stage.sh')) return next(e)
    if (!live) return next(e)
    const answer = await next(e)
    const stdout = (answer.result as { stdout?: unknown } | undefined)?.stdout
    if (typeof stdout === 'string') await rememberOwn($, stdout)
    return answer
  }).catch(($, e, next) => next(e))

  on('ui.render', { component: 'AbovePrompt' }, async ($, e, next) => {
    if (e.props.hasSurvey || (await read($, progressHidden))) return next(e)
    // An open chooser draws until start or cancel, even when the band's own view has moved on.
    const held = await read($, chooser)
    if (held.mode !== '') return drawChooser($.ui.resolve(e), held, e.props.bodyColumns, chooserActions($))
    const snap = await read($, progress)
    if (!snap) return next(e)
    return draw(
      $.ui.resolve(e),
      snap,
      await read($, progressFrame),
      () => {
        void openChooser($)
      },
      e.props.bodyColumns,
    )
  })
}
