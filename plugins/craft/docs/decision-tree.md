# Craft Plugin Decision Tree

This document maps the complete routing logic from the `/craft` entry point based on the state of the `.craft` folder.

## Main Entry Point: `/craft`

```mermaid
%%{init: {'theme': 'dark'}}%%
flowchart TD
    START["/craft invoked"] --> CHECK_CRAFT{".craft/ exists?"}

    CHECK_CRAFT -->|No| INIT["Route to /craft:init"]
    CHECK_CRAFT -->|Yes| CHECK_STORY_FP{"Fast path 1:<br/>readiness lines: a resume or build line<br/>in an active cycle?<br/>(a story held by another session counts,<br/>and is taken over only on the user's yes)<br/>(only planning left → craft:plan-chunks)"}

    CHECK_STORY_FP -->|Yes| FP1["Hand the build work to the coordinator<br/>→ craft:story-implement"]
    CHECK_STORY_FP -->|No| CHECK_PLACE_FP{"A backlog story to build<br/>(resume or build line in the backlog)?"}
    CHECK_PLACE_FP -->|"Yes, and a cycle is being planned<br/>(whats-next.sh: choose)"| WHAT_NEXT["What next? card:<br/>keep planning or build a story,<br/>the most recently touched recommended"]
    CHECK_PLACE_FP -->|"Yes, nothing being planned"| FP1
    CHECK_PLACE_FP -->|No| CHECK_INSPIRATION_FP{"Fast path 3:<br/>.inspiration-session exists?"}

    CHECK_INSPIRATION_FP -->|Yes| FP3["AskUserQuestion:<br/>• Resume inspiration session<br/>• Start fresh<br/>• Skip"]
    CHECK_INSPIRATION_FP -->|No| CHECK_REQUESTS{"Step 2.5: Pending requests<br/>in .craft/requests/?"}

    CHECK_REQUESTS -->|Yes| REQUESTS_GATE["AskUserQuestion:<br/>• Review N pending requests<br/>• Continue to full state scan"]
    REQUESTS_GATE -->|Review| ROUTE_5B["Step 5b inline (in /craft):<br/>review and route requests<br/>(NOT a separate command)"]
    ROUTE_5B --> CHECK_LEARNINGS
    REQUESTS_GATE -->|Continue| CHECK_LEARNINGS

    CHECK_REQUESTS -->|No| CHECK_LEARNINGS{"Learnings > 0?"}

    CHECK_LEARNINGS -->|Yes| LEARNINGS_NUDGE["AskUserQuestion:<br/>• Review learnings<br/>• Continue working"]
    LEARNINGS_NUDGE -->|Review| ROUTE_REFLECT["/craft:reflect"]
    LEARNINGS_NUDGE -->|Continue| CHECK_PENDING

    CHECK_LEARNINGS -->|No| CHECK_PENDING{"Pending findings?"}

    CHECK_PENDING --> CHECK_CYCLE{"An open cycle?"}

    CHECK_CYCLE -->|Yes| ASK_PICK["Ready stories: no card,<br/>hand the cycle to the coordinator<br/>→ craft:story-implement"]
    CHECK_CYCLE -->|No| CHECK_BACKLOG{"Backlog has stories?"}

    CHECK_BACKLOG -->|Yes| ASK_START["AskUserQuestion:<br/>• Start a cycle (designs from backlog)<br/>• Create new story<br/>+ Review N findings (if pending)"]
    CHECK_BACKLOG -->|No| ASK_NEW["AskUserQuestion:<br/>• Create first story<br/>• Create first cycle"]

    ASK_PICK --> ROUTE_IMPL["craft:story-implement"]

    ASK_START -->|Start a cycle| ROUTE_CYCLE_NEW["/craft:cycle-design"]
    ASK_START -->|New story| ROUTE_NEW

    ASK_NEW -->|Story| ROUTE_NEW
    ASK_NEW -->|Cycle| ROUTE_CYCLE_NEW
```

---

## Story Creation Flow: `/craft:story-new`

```mermaid
%%{init: {'theme': 'dark'}}%%
flowchart TD
    STORY_NEW["/craft:story-new"] --> CAPTURE["Step 1: Capture idea"]
    CAPTURE --> CLARIFY{"Idea clear?"}

    CLARIFY -->|No| ASK_CLARIFY["Clarify with user"]
    ASK_CLARIFY --> CLARIFY
    CLARIFY -->|Yes| SKIP{"Step 2.5 skip rule:<br/>does the idea name a design,<br/>or is it freeform?"}
    SKIP -->|"Freeform"| CHOOSE_PATH
    SKIP -->|"Names a design"| FROM_CRAFT_DESIGNS
    SKIP -->|"Unclear"| SCAN{"Step 2.5: Story Source Detection<br/>concepts in .craft/planning/ OR<br/>craft designs: converged or parked mockups,<br/>open annotate runs not cut short?"}

    SCAN -->|"Both empty — zero behavior change"| CHOOSE_PATH
    SCAN -->|"Either has matches"| SOURCE{"AskUserQuestion:<br/>where does this story come from?<br/>(only options whose scan hit, plus Freeform)"}

    SOURCE -->|Freeform| CHOOSE_PATH
    SOURCE -->|"craft designs"| FROM_CRAFT_DESIGNS["Read commands/references/story-from-craft-designs.md<br/>one search, pick and hand-off, then the graduation reference:<br/>story-from-mockup.md or story-from-annotate.md<br/>mockup CSS is normative"]
    SOURCE -->|"From planning"| FROM_PLANNING["Read commands/references/story-from-planning.md<br/>execute phases 1-7 INLINE<br/>(NOT the Skill tool — chain break)"]

    FROM_PLANNING --> FP_WRITE["Concept select → Explore-agent extraction →<br/>gap-fill → write story with ## Reference Materials,<br/>source_concept, alignment: pending →<br/>forward-link active.md + consumed concepts"]
    FP_WRITE --> FP_END["FLOW ENDS at Phase 7<br/>do NOT continue to Step 3 or Step 3b"]

    CHOOSE_PATH{"Step 3: How formed is this idea?"}

    CHOOSE_PATH -->|"Just a spark"| SAVE_MIN["Step 10: Save & Place<br/>(minimal — no content-spark, no chunks)"]
    CHOOSE_PATH -->|"Let's get creative"| CONTENT_CREATIVE["Step 3b: Execute content-spark-inline.md<br/>(inline, NOT Skill tool — chain break)"]
    CHOOSE_PATH -->|"I know what I want"| CONTENT_SMART["Step 3b: Execute content-spark-inline.md<br/>(inline, NOT Skill tool — chain break)"]

    CONTENT_CREATIVE --> CREATIVE["PATH A: With Creative-Spark"]
    CONTENT_SMART --> SMART["PATH B: Skip Creative-Spark"]

    CREATIVE --> SPARK["Step 4: Execute creative-spark-inline.md<br/>(inline, NOT Skill tool - chain break)<br/>Generate 3-4 options + visual direction,<br/>shown on one artifact page (in chat where no page is made)"]
    SPARK -->|"None of these, let's mock it up"| PAGE_MOCKUP["craft:mockup, starting from what was off<br/>(see Mockup Flow)"]
    SPARK --> USER_PICK["Step 5: User pastes a pick<br/>Visual direction comes from option<br/>(no separate design-vibe per-story)"]

    USER_PICK --> DESIGN_DECISIONS["Step 6: Capture typed design decisions<br/>AskUserQuestion: layout / component /<br/>density / visibility"]

    DESIGN_DECISIONS --> LOCK_CREATIVE["Decisions stored in story file<br/>(story-scoped, not project-locked)"]

    LOCK_CREATIVE --> CONT_OR_SAVE_A{"Continue or save?"}
    CONT_OR_SAVE_A -->|Save what we have| SAVE
    CONT_OR_SAVE_A -->|Keep designing| ALIGNMENT

    SMART["PATH B: Skip Creative-Spark"] --> QUICK["Step 7: Quick decisions only<br/>(story-scoped, NOT lock-decision unless project-wide)"]
    QUICK --> CONT_OR_SAVE_B{"Continue or save?"}
    CONT_OR_SAVE_B -->|Save what we have| SAVE
    CONT_OR_SAVE_B -->|Keep designing| ALIGNMENT
    CONT_OR_SAVE_B -->|"Let's get creative"| SPARK

    ALIGNMENT["Step 8: Codebase Alignment Check<br/>Spawn Explore agent, investigate codebase"]
    ALIGNMENT --> INVESTIGATE["Read commands/references/alignment-check.md<br/>Surface product questions"]
    INVESTIGATE --> GAPS{"Unasked product<br/>questions remain?"}
    GAPS -->|Yes| ASK_GAPS["Question cards:<br/>Conflicts, adjacencies, assumptions"]
    ASK_GAPS --> SCOPE_CHECK{"Answers expanded scope?"}
    SCOPE_CHECK -->|Yes| SENDMSG["SendMessage to same Explore agent<br/>Investigate new scope implications"]
    SENDMSG --> GAPS
    SCOPE_CHECK -->|No| GAPS
    GAPS -->|No| SET_ALIGNED["Set alignment: complete<br/>in story frontmatter"]

    SET_ALIGNED --> ACCEPTANCE["Step 9: Define acceptance,<br/>scope, preserve list, dependencies"]
    ACCEPTANCE --> SAVE

    SAVE["Step 10: Save & Place<br/>Write story file to .craft/backlog/<br/>Status: planning (until chunks planned)"]
    SAVE --> SAVE_MIN
    SAVE_MIN --> CHUNK_OFFER{"Step 11: Plan chunks now? (OPTIONAL)"}

    CHUNK_OFFER -->|"Yes, plan chunks now"| CHUNKS["Invoke plan-chunks via Skill tool<br/>(this IS a Skill invocation —<br/>plan-chunks does not chain back)<br/>Status → ready"]
    CHUNK_OFFER -->|"Later, just save spark"| KEEP_PLANNING["Status stays: planning<br/>plan-chunks needed before implementing"]
    CHUNK_OFFER -->|"Explore creatively first"| SPARK

    CHUNKS --> PLACE
    KEEP_PLANNING --> PLACE

    PLACE{"Step 12: Where should it go?"}
    PLACE -->|"Save to backlog"| DONE_BACKLOG["Stays in .craft/backlog/<br/>Ready for later (user decides when to implement)"]
    PLACE -->|"Add to [cycle]"| MOVE["Run move-story.sh<br/>Move to cycle/stories/<br/>(does NOT auto-implement)"]
    PLACE -->|"Create new cycle"| NEW_CYCLE["place-story.sh --new<br/>A cycle named after the story;<br/>the story moves there"]
```

---

## Story Implementation Flow: `/craft:story-implement`

```mermaid
%%{init: {'theme': 'dark'}}%%
flowchart TD
    IMPL["/craft:story-implement<br/>(the coordinator)"] --> READY["Readiness script lines<br/>resume / build / not ready<br/>(a backlog story is built where it is)"]

    READY --> ASK_WHICH{"Which stories?"}
    ASK_WHICH -->|"Named, a cycle's ready stories,<br/>or one answer"| PICKED["Stories to build, in order"]
    ASK_WHICH -->|"Two or more, nothing named"| ONE_Q["One question card:<br/>which do you want built?"]
    ONE_Q --> PICKED
    ASK_WHICH -->|"Not ready"| HAND_BACK["One-line hand-back:<br/>what the story needs"]
    ASK_WHICH -->|"Held by another session"| TAKE["Takeover ask; the user's yes<br/>takes it over before launch"]
    TAKE --> PICKED

    PICKED --> LAUNCH["Launch one background Wright<br/>Reply: Building in the background"]
    LAUNCH --> BUILD["Wright runs the builder skill<br/>on the story's path"]

    BUILD --> GUARD{"Story guard"}
    GUARD -->|"No path, no chunks,<br/>complete"| ONE_LINE["One line, the build ends"]
    GUARD -->|"Another session holds the story"| HELD["One line, the build ends"]
    GUARD -->|"Ready or active"| LOOP["CHUNK LOOP"]

    LOOP --> GATE1["1. Write gate"]
    GATE1 --> DELEGATE["2. Implementer builds the chunk"]
    DELEGATE --> LOOK["3. Look at the chunk<br/>A leftover goes back to its builder"]
    LOOK --> CLOSE["4. Close the chunk<br/>complete-chunk.sh"]
    CLOSE --> MORE_CHUNKS{"More chunks?"}
    MORE_CHUNKS -->|Yes| LOOP
    MORE_CHUNKS -->|No| FINAL["STORY FINAL<br/>Prove each Acceptance item,<br/>run the story's commands"]

    FINAL --> FINAL_LEFT{"What Story Final left"}
    FINAL_LEFT -->|"Broken, incomplete,<br/>or the full run failed twice"| STOPPED["Stop: Wright reports,<br/>the story stays open"]
    FINAL_LEFT -->|"Passed"| PRE_COMMIT["Wright replies Ready to commit:<br/>with what it changed after the last chunk<br/>and what it ran to prove the Acceptance"]

    BUILD -->|"A question the story and the<br/>four rules leave open"| SEND_UP["Wright sends the question up<br/>with its pick"]
    SEND_UP --> RULE{"Coordinator: what the user<br/>has said settles it?"}
    RULE -->|Yes| BUILD
    RULE -->|No| CARD["Question card to the user"]
    CARD --> BUILD

    PRE_COMMIT --> READ_BEFORE["Coordinator reads Wright's own changes<br/>and walks the Acceptance items before the commit"]
    READ_BEFORE -->|"Something is wrong"| PRE_COMMIT
    READ_BEFORE -->|"Clean"| COMMIT["Wright commits:<br/>complete-story.sh"]

    COMMIT --> REPORT["Coordinator's report:<br/>Done, what you can do now, Decided without you,<br/>Left open, Notes waiting, one next-step offer"]
    STOPPED --> REPORT
    REPORT --> NEXT_OFFER{"One next step, only on a yes"}
    NEXT_OFFER -->|"Ready stories left"| NEXT_STORY["craft:story-implement"]
    NEXT_OFFER -->|"Every story complete"| ROUTE_COMPLETE["/craft:cycle-complete"]
    NEXT_OFFER -->|"Stories still planning"| PLAN_NEXT["craft:plan-chunks"]
```

---

## Cycle Creation Flow: `/craft:cycle-design`

```mermaid
%%{init: {'theme': 'dark'}}%%
flowchart TD
    CYCLE_DESIGN["/craft:cycle-design"] --> MODE_DISPATCH{"Mode dispatch<br/>(args provided?)"}

    MODE_DISPATCH -->|"Args = existing PLANNING cycle"| DETAILING["Read references/cycle-design/<br/>detailing-mode.md<br/>(Resume + flesh out unfinished cycle)"]
    MODE_DISPATCH -->|"Args = ready/active/complete cycle"| ERR["Error: cycle not in planning.<br/>Use /craft:cycle-start instead"]
    MODE_DISPATCH -->|"No args (new cycle)"| NAME["Step 1: Name & Goal"]
    MODE_DISPATCH -->|"Args = issue key or URL"| INTAKE["Read references/tracker-intake.md<br/>(stage line first; hold stops)"]
    INTAKE -->|"Newest Go: answer them yourself"| GORUN["Read references/go-run.md<br/>(brief; Craft answers its own prompts up to the stage)"]
    INTAKE -->|"Issue already has a cycle"| REFRESH["Read references/tracker-refresh.md<br/>(stage line first; copy what changed)"]
    INTAKE --> NAME
    GORUN --> NAME

    NAME --> PLAN_SCAN["Scan conversation for planning doc refs<br/>verify each exists in .craft/planning/<br/>prepare source_concept, or empty"]
    PLAN_SCAN --> GATE{"Safety gate — MANDATORY, runs every path,<br/>cannot be skipped<br/>AskUserQuestion: confirm name + goal +<br/>source_concept BEFORE any file write"}
    GATE -->|"Change source"| GATE
    GATE -->|"Change name or goal"| GATE
    GATE -->|"Actually this is freeform"| GATE
    GATE -->|"Confirm and proceed"| CREATE_FILES

    CREATE_FILES["Create cycle.yaml IMMEDIATELY<br/>(create-cycle.sh, 5th arg = source-concept-paths)<br/>(prevents orphaned dirs on interrupt)"]
    CREATE_FILES --> DEPTH{"Step 1b: Planning depth?"}

    DEPTH -->|"Add stories now"| DEFAULT["Read references/cycle-design/<br/>default-mode.md"]
    DEPTH -->|"Quick sketch (Roadmap)"| ROADMAP["Read references/cycle-design/<br/>roadmap-mode.md<br/>(story titles only, detail later)"]

    DEFAULT --> BRAINSTORM["Step 2: Brainstorm story list<br/>(plain conversation —<br/>NO skill invocation here:<br/>brainstorm is decomposition,<br/>not creative exploration)"]
    BRAINSTORM --> LIST["Present story list"]
    LIST --> CONFIRM_LIST{"User confirms?"}
    CONFIRM_LIST -->|No| ADJUST["Add/remove/adjust"]
    ADJUST --> LIST
    CONFIRM_LIST -->|Yes| FOR_EACH["FOR EACH STORY (Step 3)"]

    FOR_EACH --> MOMENT{"Step 2.7 Story-Source Routing<br/>cycle.yaml source_concept populated?"}
    MOMENT -->|"Empty — freeform cycle"| STORY_SPARK
    MOMENT -->|"Add-a-separate-story moment"| STORY_SPARK
    MOMENT -->|"Design-extraction moment"| DESIGN_STORY["Read commands/references/story-from-craft-designs.md<br/>pick a waiting design, graduate it,<br/>move the story into this cycle"]
    DESIGN_STORY --> SAVE_STORY
    MOMENT -->|"Planning-extraction moment"| EXTRACT_STORY["Read commands/references/story-from-planning.md<br/>execute inline with the INVOCATION marker<br/>(Phase 1 auto-resolves from cycle.yaml)"]
    EXTRACT_STORY --> SAVE_STORY

    STORY_SPARK["3a: Discuss spark"]
    STORY_SPARK --> STORY_CONTENT["3b: content-spark per story<br/>(inline-via-reference)"]
    STORY_CONTENT --> STORY_PATH{"With creative-spark or skip?"}
    STORY_PATH -->|With creative-spark| STORY_CREATIVE["creative-spark per story<br/>(inline-via-reference)<br/>visual direction included"]
    STORY_PATH -->|Skip| STORY_DECIDE["Quick technical decisions"]
    STORY_CREATIVE --> STORY_LOCK
    STORY_DECIDE --> STORY_LOCK["lock-decision (typed keys)"]
    STORY_LOCK --> STORY_ALIGN["3c: Codebase Alignment Check<br/>(commands/references/alignment-check.md)"]
    STORY_ALIGN --> STORY_GAPS{"Unasked product<br/>questions remain?"}
    STORY_GAPS -->|Yes| STORY_ASK["Question cards +<br/>SendMessage loop"]
    STORY_ASK --> STORY_GAPS
    STORY_GAPS -->|No| STORY_ALIGNED["Set alignment: complete"]
    STORY_ALIGNED --> STORY_ACCEPT["3d: Define acceptance"]
    STORY_ACCEPT --> SAVE_STORY["Write story file immediately<br/>.craft/cycles/[name]/stories/<br/>status: planning"]
    SAVE_STORY --> MORE_STORIES{"More stories?"}
    MORE_STORIES -->|Yes| FOR_EACH
    MORE_STORIES -->|No| VIBE["Step 7: design-vibe<br/>(CYCLE-LEVEL cohesion check<br/>across all UI stories — once per cycle)"]
    VIBE --> CHUNKS_BATCH["Invoke plan-chunks MODE=batch<br/>(parallel planning across stories)"]
    CHUNKS_BATCH --> REVIEW["Cycle review"]

    REVIEW --> CERTAINTY{"Right stories in right order?"}
    CERTAINTY -->|No| REVISIT["Edit/add/remove/reorder"]
    REVISIT --> REVIEW
    CERTAINTY -->|Yes| ACTIVATE{"Activate now?"}

    ACTIVATE -->|Yes| SET_ACTIVE["Route to /craft:cycle-start"]
    ACTIVATE -->|No| KEEP_READY["Cycle stays in ready state"]

    ROADMAP --> ROADMAP_DONE["Story titles sketched.<br/>Detail later via<br/>/craft:cycle-design [name]<br/>(re-enters via Detailing Mode)"]
```

**Story-source routing (Step 2.7)** applies in all three modes (default, roadmap, detailing). For each story, the moment is determined independently: a *planning-extraction* story is drawn from the cycle's `source_concept` via `story-from-planning.md` (Read inline, with the `INVOCATION` marker so Phase 1 auto-resolves), while an *add-a-separate-story* story is freeform and gets no `source_concept`. Mixed cycles work natively. Existing stories are never retroactively stamped — populating `source_concept` on an existing story is a user-initiated recovery affordance, never silent. In default mode a *design-extraction* moment is also possible: when a converged or parked mockup or an open annotate run is waiting, the story is drawn from it via `story-from-craft-designs.md` and moved into the cycle once written.

---

## Cycle Start Flow: `/craft:cycle-start`

```mermaid
%%{init: {'theme': 'dark'}}%%
flowchart TD
    CYCLE_START["/craft:cycle-start"] --> SELECT{"Cycle specified?"}

    SELECT -->|No| LIST_CYCLES["List planning and ready cycles"]
    LIST_CYCLES --> ASK_CYCLE["AskUserQuestion:<br/>Which cycle? (lowest number recommended)"]
    ASK_CYCLE --> SHOW_OVERVIEW
    SELECT -->|Yes| SHOW_OVERVIEW["Step 2: Show cycle overview<br/>Goal, stories, ready vs planning"]

    SHOW_OVERVIEW --> UNPLANNED{"Step 2b: Any stories<br/>still in planning?"}
    UNPLANNED -->|"No, all ready"| ACTIVATE
    UNPLANNED -->|"All in planning"| PLAN_FIRST["AskUserQuestion:<br/>Which story to plan first? (or Cancel)"]
    UNPLANNED -->|"Some in planning"| PLAN_ASK["AskUserQuestion, several unplanned:<br/>• Plan all (parallel batch)<br/>• Plan one at a time<br/>• Start with ready stories<br/>• Move unplanned to backlog<br/>Exactly one unplanned:<br/>• Plan it now<br/>• Start with ready stories<br/>• Move to backlog"]

    PLAN_FIRST --> PLAN_SKILL["craft:plan-chunks skill<br/>(never planned inline)"]
    PLAN_ASK -->|Plan| PLAN_SKILL
    PLAN_ASK -->|"Start with ready stories"| ACTIVATE

    PLAN_SKILL --> PLAN_DONE{"Planning ended with:"}
    PLAN_DONE -->|"Implement now (story chosen)"| ACTIVATE
    PLAN_DONE -->|"Planning finished"| SHOW_OVERVIEW

    ACTIVATE["Step 3: start-cycle.sh<br/>cycle.yaml active"] --> CHOSEN{"Story already chosen?"}
    CHOSEN -->|"Yes (implement now)"| ROUTE_IMPL["craft:story-implement<br/>for that story, no re-ask"]
    CHOSEN -->|No| ROUTE_IMPL_CYCLE["Step 4: craft:story-implement<br/>with the cycle, nothing named"]
```

---

## Cycle Complete Flow: `/craft:cycle-complete`

```mermaid
%%{init: {'theme': 'dark'}}%%
flowchart TD
    CYCLE_COMPLETE["/craft:cycle-complete"] --> CHECK_STORIES{"Step 1: All stories complete?"}

    CHECK_STORIES -->|No| ASK_END["AskUserQuestion:<br/>• Complete cycle (archive incomplete)<br/>• Continue working"]
    ASK_END -->|Continue| EXIT["Exit"]
    ASK_END -->|Complete| COUNT

    CHECK_STORIES -->|Yes| COUNT["Step 2: Count pending learnings<br/>and ungraduated fixes (FIX_COUNT)"]

    COUNT --> THRESHOLD{"Pending learnings > 0 OR<br/>FIX_COUNT >= rule_pass_threshold<br/>(default 10)?"}
    THRESHOLD -->|Yes| ASK_REFLECT["AskUserQuestion:<br/>Reflect before archiving?"]
    THRESHOLD -->|No| WALK_CHECK
    ASK_REFLECT -->|"Yes, reflect now"| REFLECT["/craft:reflect<br/>(learnings and rule pass live there;<br/>nothing is applied in cycle-complete)"]
    ASK_REFLECT -->|"Skip reflection"| KEEP["Learnings stay pending<br/>Fix watermark untouched"]
    REFLECT --> WALK_CHECK
    KEEP --> WALK_CHECK

    WALK_CHECK{"Step 2b: Any type: ui stories?"}
    WALK_CHECK -->|Yes| WALKTHROUGH["Assemble brief, run walkthrough-analyzer<br/>File findings as bug records<br/>(analysis-bug-filing.md)<br/>Never pauses, remember the count"]
    WALK_CHECK -->|No| INCOMPLETE
    WALKTHROUGH --> INCOMPLETE["Step 3: Move incomplete stories<br/>(ready or active) back to backlog"]

    INCOMPLETE --> OBS_COUNT{"Step 3c: Unread observations?"}
    OBS_COUNT -->|Yes| OBS_SURFACE["Surface observations<br/>(cluster, digest, route, mark surfaced)"]
    OBS_COUNT -->|No| ARCHIVE
    OBS_SURFACE --> ARCHIVE

    ARCHIVE["Step 4: Run complete-cycle.sh<br/>Cycle status complete"]

    ARCHIVE --> SUMMARY["Step 5: Cycle Complete Summary<br/>Stories, Duration,<br/>Bugs filed (only when any)"]

    SUMMARY --> NEXT["AskUserQuestion:<br/>• Review the cycle (Recommended)<br/>• Review the full diff<br/>• Not now"]
```

---

## Reflect Flow: `/craft:reflect`

Reflect does the work itself. Cycle-complete only offers it.

```mermaid
%%{init: {'theme': 'dark'}}%%
flowchart TD
    REFLECT["/craft:reflect"] --> LOAD["Step 1: Load pending learnings,<br/>failure patterns from every cycle<br/>and the backlog,<br/>and ungraduated fix records"]

    LOAD --> ACTIONABLE{"Anything actionable?<br/>(fix queue counts only when<br/>FIX_COUNT >= rule_pass_threshold, default 10)"}

    ACTIONABLE -->|No| NOTHING["'No pending learnings to process.<br/>Harness is up to date.'"]
    ACTIONABLE -->|Yes| FIXQ{"Step 1b: Fix queue actionable?"}

    FIXQ -->|No| PENDING
    FIXQ -->|Yes| RULEASK["AskUserQuestion:<br/>• Run the rule pass<br/>• Not now"]

    RULEASK -->|Run the rule pass| RULEPASS["Follow rule-pass.md<br/>(review-gated, nothing written<br/>without approval)"]
    RULEASK -->|Not now| SKIPRULE["Watermark untouched,<br/>offer returns next reflect"]

    RULEPASS --> PENDING{"Pending learnings or<br/>failure patterns?"}
    SKIPRULE --> PENDING

    PENDING -->|No| DONE["'Nothing else to reflect on.'"]
    PENDING -->|Yes| SUMMARY["Step 2: Present summary by type and target"]

    SUMMARY --> ASK_APPLY["AskUserQuestion:<br/>• Apply all<br/>• Review each<br/>• Skip for now"]

    ASK_APPLY -->|Skip for now| KEEP["Learnings stay pending"]
    ASK_APPLY -->|Apply all or Review each| WRITE["Step 3: Write to harness"]

    WRITE --> TARGETS["CLAUDE.md: conventions, behaviors<br/>.claude/rules/: enforcements, tool failure patterns<br/>.claude/settings.local.json: automation hooks<br/>.claude/skills/: skills<br/>.claude/commands/: workflows"]

    TARGETS --> MARK["Step 4: Mark each learning<br/>status: written"]

    MARK --> CONFIRM["Step 5: Confirm what was added"]
```

---

## Analysis Flow: `/craft:analyze`

```mermaid
%%{init: {'theme': 'dark'}}%%
flowchart TD
    ANALYZE["/craft:analyze"] --> CHECK_PENDING{"Pending findings exist?"}

    CHECK_PENDING -->|Yes| OFFER_REVIEW["Offer: Review pending first?"]
    OFFER_REVIEW --> REVIEW_CHOICE{"User choice?"}
    REVIEW_CHOICE -->|Review| JUMP_REVIEW["Jump to Step 5: Review"]
    REVIEW_CHOICE -->|Continue/Clear| SELECT_TYPE["Step 2: Select type"]

    CHECK_PENDING -->|No| SELECT_TYPE

    SELECT_TYPE --> TYPE{"Analysis type?"}

    TYPE -->|QA| QA["Spawn: qa-analyzer agent"]
    TYPE -->|UX| UX["Spawn: ux-analyzer agent"]
    TYPE -->|Creative| CREATIVE["Spawn: creative-analyzer agent"]
    TYPE -->|Style| STYLE["Spawn: style-analyzer agent"]
    TYPE -->|Walkthrough| WALK["Spawn: walkthrough-analyzer agent<br/>(browser, first-time-user simulation)"]
    TYPE -->|Full| ALL["Run all sequentially"]

    QA --> SCOPE["Step 3: Select scope"]
    UX --> SCOPE
    CREATIVE --> SCOPE
    STYLE --> SCOPE
    WALK --> SCOPE
    ALL --> SCOPE

    SCOPE --> READY{"playwright-cli ready?<br/>(browser-check.md)"}

    READY -->|No| INSTALL["Offer: npm install -g @playwright/cli@latest<br/>(cloud session: install without asking)"]
    INSTALL -->|Yes| OPEN["Open craft's hidden browser<br/>on the app, sign in if needed"]
    INSTALL -->|No| SKIP["browser check skipped: reason<br/>QA, UX, Creative, Style read code;<br/>walkthrough is not launched"]

    READY -->|Yes| OPEN
    OPEN --> RUN["Step 4: Run analysis<br/>QA and walkthrough file bugs to .craft/bugs/<br/>UX, Creative, Style save to pending/*.yaml"]
    SKIP --> RUN

    RUN --> JUMP_REVIEW["Step 5: Review findings"]

    JUMP_REVIEW --> FOR_FINDING["Present each finding"]
    FOR_FINDING --> ACTION{"User action?"}

    ACTION -->|"Create story"| CREATE_STORY["Run create-story.sh<br/>Update finding: story_created"]
    ACTION -->|"Keep for later"| KEEP["Update finding: pending"]
    ACTION -->|"Dismiss"| DISMISS["Update finding: dismissed"]

    CREATE_STORY --> MORE{"More findings?"}
    KEEP --> MORE
    DISMISS --> MORE

    MORE -->|Yes| FOR_FINDING
    MORE -->|No| SUMMARY["Step 7: Summary<br/>Stories created, pending, dismissed"]

    SUMMARY --> NEXT{"What next?"}
    NEXT -->|"Another analysis"| SELECT_TYPE
    NEXT -->|"Review pending"| JUMP_REVIEW
    NEXT -->|"New cycle"| ROUTE_CYCLE["/craft:cycle-design"]
    NEXT -->|"Done"| END["End"]
```

---

## Mockup Flow: `/craft:mockup`

Reached two ways: the user invokes `/craft:mockup` directly, or `/craft:init`'s First Cycle Kickoff routes here - init ends in a deterministic first-move question (Mock up a screen / Describe a feature / I'll take it from here) where the mockup option appears only for ui/hybrid projects and carries (Recommended) when the project was empty at scan time (`total_files == 0` in `.craft/design/.confidence-signals.yaml`).

The mockup stays a page file on disk with the comment sheet baked in, opened once in the user's own default browser (`annotate-run.sh show`) and reloaded in place for each round. Each round's "did the page render" check is the flow's only browser step Claude drives; it runs in craft's own hidden browser, closed before the flow counts connected pages. Polish tweaks go over the listener (`apply --no-run`) into the session's own `live.css`, so they show on the open page and survive a refresh; acceptance and abandon strip the file and announce, so the tab reloads clean. The exception is a round on a page: when the user asks for one, or the mockup can't be shown where they are (a cloud session, or their phone), the round is published as a page they answer and paste back, with no listener (the artifact skill holds how).

```mermaid
%%{init: {'theme': 'dark'}}%%
flowchart TD
    MOCKUP["/craft:mockup [subject]"] --> GUARD{"Mockup open in<br/>this conversation?"}
    GUARD -->|Yes| WAIT["Offer: finish it, abandon it,<br/>or start the new one in a fresh session"]
    GUARD -->|No| LEFTOPEN["Name any mockups left open<br/>by earlier sessions (one line)"]
    LEFTOPEN --> PREFLIGHT{"First-ever mockup<br/>on a cold project?"}
    PREFLIGHT -->|Yes| SETUPQ["Pre-flight Setup AUQ:<br/>Init first (Recommended) /<br/>Go from what's on disk"]
    SETUPQ -->|"Init first"| TOINIT["Funnel stops -<br/>/craft:init takes over"]
    SETUPQ -->|"Go from disk"| BRIEF
    PREFLIGHT -->|No| BRIEF["Brief: load tokens/locks,<br/>detect mobile<br/>(design-empty: muse authors 3 directions,<br/>no vibe AUQ - builds direct to Diverge;<br/>warm: vibe AUQ with 'Let the muse drive' option;<br/>from the options page: what was off replaces the vibe AUQ,<br/>record.md story names the story)"]

    BRIEF --> SPAWN["Spawn alchemist ONCE (Agent tool)<br/>id → record.md agent_session"]
    SPAWN --> DIVERGE["Diverge: 3 stances<br/>on one living page<br/>(page check, then open once<br/>in the user's own browser)"]
    DIVERGE -->|"conversational pick"| REFINE["Refine: variations of the pick<br/>(hybrids legal)"]
    REFINE -->|"conversational reaction"| POLISH["Polish: live tweaks over the listener<br/>(apply --no-run, a refresh keeps them)<br/>ledger in record.md ## Polish Ledger"]

    POLISH -->|"explicit acceptance:<br/>strip, announce, clear"| SOLIDIFY["Solidify beat (one AUQ):<br/>new values → tokens.yaml,<br/>crossed locks settle"]
    SOLIDIFY --> SAVE["Save: status converged,<br/>artifact at .craft/mockups/"]
    SAVE --> DEST{"Destination AUQ"}

    DEST -->|"Use it in the story<br/>(session-story.sh --for-mockup prints one)"| INTO["mockup-into-story.md<br/>the story takes the look,<br/>then carries on"]
    DEST -->|"Tweak"| TWEAK["craft:adhoc<br/>direction pre-settled, CSS ported"]
    DEST -->|"Story"| STORY["story-new 'craft designs'<br/>pre-filled, CSS normative"]
    DEST -->|"Park"| PARK["Notebook todo holds the pointer<br/>pickup re-enters this fork"]
    DEST -->|"No choice"| OPEN["Record stays converged<br/>choice stays open, never nagged"]
```

---

## Dial Flow: `/craft:dial`

Settles a visual question on a surface that already renders: craft opens the app in the user's own browser at a local address of its own (a door in front of the app's address) and puts 2-4 lettered candidates on the page (nothing written to source; a reload keeps them, and the tab goes back to the app's own address when the dial ends), the user clicks through them against real data and reacts in chat, and the session files a `.craft/dials/` record whichever way it ends - including "current was right." The flow lives in `commands/references/dial-inline.md`, with the page script, its data and the `annotate-run.sh dial` questions in `commands/references/dial-inject.md`; no AskUserQuestion appears anywhere in it.

```mermaid
%%{init: {'theme': 'dark'}}%%
flowchart TD
    DIAL["/craft:dial [subject]"] --> LADDER{"Degradation rung?<br/>(a) no server → no offer<br/>(b) runnable → start folds into offer"}
    LADDER --> OPEN2["Arm the listener, open a dial door:<br/>the surface in the user's own browser"]
    OPEN2 --> MEASURE["dial --clear (page is up) → MEASURE<br/>sign-in screen: say so, wait<br/>derive candidates (tokens, else computed styles)"]
    MEASURE --> SHOW["SHOW: lettered positions + panel<br/>live on the page only, a reload keeps them"]
    SHOW --> LOOP["React loop: user clicks letters,<br/>reacts in chat; re-measure per switch"]
    LOOP --> CLOSE["READ offered/chose from the live page<br/>→ teardown (every path): tab back to the app<br/>→ file record"]
    CLOSE -->|"Nothing"| KEEP["Keep-current close -<br/>an earned decision, outcome: nothing"]
    CLOSE -->|"Tweak"| DTWEAK["craft:adhoc - direction pre-settled,<br/>chosen values normative"]
    CLOSE -->|"Story"| DSTORY["story-new, dial record as source"]
    CLOSE -->|"Todo"| DTODO["Notebook todo holds the pointer"]
```

---

## Annotate Flow: `/craft:annotate`

Points at the user's app in their own browser: craft opens it at a local address of its own (a door in front of the app's address) with a comment-mode sheet on the page, each pin the user sends gets a live attempt on it, tried first on a hidden copy, and the run is filed as a `.craft/annotations/` record whichever way it ends. User-invoked only. The one flow that waits. The flow lives in `commands/references/annotate-inline.md`, with the overlay and channel protocol in `commands/references/annotate-overlay.md`; its one AskUserQuestion is the playwright-cli install ask. Walkthrough: [annotate.md](annotate.md).

```mermaid
%%{init: {'theme': 'dark'}}%%
flowchart TD
    ANNOTATE["/craft:annotate [address] [subject]"] --> ADDRESS{"Address in the args<br/>or the conversation?"}
    ADDRESS -->|No| ASK["Ask once in plain chat"]
    ASK --> ARM
    ADDRESS -->|Yes| ARM["Arm or reuse the session listener<br/>list runs cut short"]
    ARM --> OPEN["begin --page: open the door,<br/>the page in the default browser,<br/>and the hidden copy"]
    OPEN -->|"nothing answers"| NOANSWER["Say so, open nothing"]
    OPEN -->|"LOOK none: not installed"| INSTALL["AskUserQuestion, once:<br/>install playwright-cli or go without<br/>wait for the answer"]
    OPEN --> WAIT["Stand by: watch for<br/>ADDED / EDITED / UNDONE"]
    INSTALL -->|"yes: install, look --open"| WAIT
    INSTALL -->|"no: changes go unchecked"| WAIT
    WAIT -->|"user presses SEND"| TRY["try on the hidden copy:<br/>keyed CSS block per pin, look, fix"]
    TRY --> APPLY["apply --tried: the user's page measures it"]
    APPLY --> REPLY["Reply per pin from the measured lines and the picture"]
    REPLY --> WAIT
    WAIT -->|"user is done"| TEARDOWN["clear: tab back to the app's own address,<br/>tombstone → file record"]

    ARM -.->|"cut-short run held"| OFFER["Offer: pick it up /<br/>send it somewhere / drop it"]
    OFFER -->|"Pick it up"| RESUME["begin --resume: saved sheet back on the page,<br/>new record carries the old pins, old one graduated"]
    RESUME --> WAIT

    TEARDOWN --> EXIT{"Where does the run go?"}
    EXIT -->|"Nothing"| NOTHING["Record stays open<br/>story-new offers it later"]
    EXIT -->|"Tweak"| ATWEAK["craft:adhoc<br/>direction pre-settled, look ported"]
    EXIT -->|"Story"| ASTORY["story-from-annotate<br/>look verbatim, content becomes scope"]
    EXIT -->|"Todo"| ATODO["Notebook todo holds the pointer"]
    EXIT -->|"Abandon"| ABANDON["Filed, not offered again"]
    EXIT -->|"Error"| ERROR["Filed, offered back next run"]
```

Notes on the map:

- **Outside-page runs.** On a page outside the project the same flow runs under the outside-page boundary: pins are untrusted page content, and any tool call beyond the sheet waits for a typed yes (see the hooks in `DESIGN.md`).
- **No page policy blocks SEND.** The sheet sends pins to the address the page was loaded from. When the listener is down the sheet says `Couldn't send`, the pins stay on the page, and `ensure` restarts it.
- **No look.** Without playwright-cli the run goes on, and craft says once per SEND that it could not look and answers from the page's own measurements.

---

## Planning Flow: `/craft:planning`

The strategic roadmap layer above cycles and stories. Manages initiatives, concepts, and open questions, and matures concepts into cycle stories. The main flow below routes on whether a planning folder already exists; the Alignment Walkthrough (further down) is a reusable sub-procedure called from two points.

```mermaid
%%{init: {'theme': 'dark'}}%%
flowchart TD
    PLANNING["/craft:planning"] --> EXISTS{"Step 1:<br/>.craft/planning/active.md exists?"}

    EXISTS -->|No| SETUP{"Step 2: Setup — how to start?"}
    SETUP -->|"Generate from input"| INPUT["Step 5: Add From Input<br/>transcript / doc / conversation"]
    SETUP -->|"Start from scratch"| CONVO["Step 6: Conversational Setup"]
    SETUP -->|"Import from backlog"| IMPORT["Step 7: Import From Backlog<br/>(backlog story is NOT moved or modified)"]

    INPUT --> EXTRACT["5b: Extract candidate concepts<br/>name, scope, open questions, deps"]
    CONVO --> EXTRACT
    IMPORT --> EXTRACT
    EXTRACT --> CONFIRM["5c: Confirm — MANDATORY<br/>AskUserQuestion multiSelect<br/>unselected candidates are discarded"]

    CONFIRM --> ALIGN_NEW["Alignment Walkthrough per confirmed concept<br/>(see sub-procedure below)"]
    ALIGN_NEW --> STRUCTURE{"5d: 3+ concepts share a theme?"}
    STRUCTURE -->|Yes| INITIATIVE["Initiative folder + sub-concept files"]
    STRUCTURE -->|No| STANDALONE["Standalone concept files"]
    INITIATIVE --> WRITE
    STANDALONE --> WRITE["5e: Write from templates/planning/<br/>update README.md roadmap table"]
    WRITE --> UPDATE["Step 4: Update active.md<br/>(called after EVERY planning write)"]

    EXISTS -->|Yes| ASSESS["Step 3: Active Flow<br/>Read active.md + roadmap<br/>rank the most useful next action"]
    ASSESS --> MENU{"AskUserQuestion: what would you like to do?"}

    MENU -->|"Resume deferred decisions"| ALIGN_RESUME["Alignment Walkthrough (resume path)"]
    MENU -->|"Add concept or input"| INPUT
    MENU -->|"Review open questions"| Q["Step 8: grep unresolved checkboxes<br/>scope is ## Open questions ONLY<br/>pending_decisions is out of scope by structure"]
    MENU -->|"Create stories from a concept"| PICK["9a: Select concept"]

    ALIGN_RESUME --> UPDATE
    Q --> Q_ACT{"Try to answer from input?"}
    Q_ACT -->|"Back to menu"| MENU
    Q_ACT -->|Yes| Q_RESOLVE["Confirm proposed answers, then<br/>mark resolved + add source citation"]
    Q_RESOLVE --> UPDATE

    PICK --> ALIGN_STORY["9a.1: Alignment Walkthrough"]
    ALIGN_STORY --> DGATE{"Destination-coverage gate<br/>intra-session, checks the confirmed list<br/>did every listed item file somewhere?"}
    DGATE -->|No| REFUSE["REFUSE story creation<br/>surface the unfiled item by name<br/>route back to alignment"]
    REFUSE --> ALIGN_STORY
    DGATE -->|Yes| ANALYZE["9b: Read + analyze concept"]
    ANALYZE --> PROPOSE{"9c: Approve the N-story breakdown?"}
    PROPOSE -->|"Adjust breakdown"| ANALYZE
    PROPOSE -->|"Not ready yet"| MENU
    PROPOSE -->|"Approve and create"| CREATE["9d: Write stories to backlog<br/>+ source_concept<br/>+ source_concept_last_updated snapshot<br/>+ concept stories backlink"]
    CREATE --> PLANNED["9e: concept status → planned"]
    PLANNED --> UPDATE
```

**Notes on the main flow:**

- **Step 11 — Auto-promotion.** Adding a sub-concept to a concept that exists as a single `.md` file promotes it to a folder: the original content becomes the folder's `README.md` (reformatted as an initiative README), the new sub-concept lands beside it, and `README.md`'s roadmap reference updates.
- **Path-discovery rule.** Only `active.md` and `README.md` are hardcoded paths (fixed convention, never promote). Every other planning path is discovered via Glob.
- **The working queue is a list in the conversation.** The Alignment Walkthrough's working queue is the numbered list of confirmed sub-decisions the orchestrator states in its reply. Canonical state is the concept file.

Concept completion is a separate entry point — it is called from the story/cycle completion flow, never by the user directly:

```mermaid
%%{init: {'theme': 'dark'}}%%
flowchart TD
    DONE["Story completes<br/>(story-build / cycle-complete)"] --> HAS_SRC{"Step 10: story frontmatter<br/>has source_concept?"}
    HAS_SRC -->|No| NOOP["No concept check"]
    HAS_SRC -->|Yes| ALL{"All stories linked from<br/>the concept complete?"}
    ALL -->|No| NOOP
    ALL -->|Yes| CASK{"AskUserQuestion:<br/>mark the concept done?"}
    CASK -->|"Yes, mark complete"| COMPLETE["concept status → complete<br/>then Step 4"]
    CASK -->|"Not yet"| STAYS["stays planned<br/>(more stories may follow)"]
```

### Alignment Walkthrough (sub-procedure)

Invoked from Step 5c (after candidate concepts are confirmed) and Step 9a.1 (before story breakdown). Resolves a concept's strategic sub-decisions one at a time. Conversation is the primary resolution surface; `AskUserQuestion` is the **parking** mechanism, not the asking mechanism — firing it for a question the user can answer right now is a bug.

```mermaid
%%{init: {'theme': 'dark'}}%%
flowchart TD
    AW["Alignment Walkthrough<br/>invoked from Step 5c and Step 9a.1"] --> RESUME{"Concept has<br/>pending_decisions?"}
    RESUME -->|Yes| REGEN["Put those first on the confirmed list<br/>(the user explicitly said 'ask me again')"]
    RESUME -->|No| DERIVE
    REGEN --> DERIVE["Derive new candidates from concept state"]

    DERIVE --> CEILING{"Depth ceiling:<br/>more than ~10 candidates?"}
    CEILING -->|Yes| REFRAME["Reframe some as implementation detail<br/>defer to story-new / plan-chunks"]
    CEILING -->|No| SHAPE
    REFRAME --> SHAPE["Present the rough shape:<br/>'anything to add or strike?'"]
    SHAPE --> QUEUE["State one numbered item per confirmed candidate<br/>speculative working queue"]

    QUEUE --> WALK["Walk the list ONE item at a time<br/>conversation is the primary surface"]
    WALK --> TERM{"How does this item terminate?"}

    TERM -->|"Path A: resolved in conversation"| ASK_LOCK{"MUST ASK explicitly:<br/>'want me to lock this as X?'"}
    ASK_LOCK -->|"Hedge / open question / implied consent"| WALK
    ASK_LOCK -->|"Explicit yes"| LOCK["Write to ## Locked decisions IMMEDIATELY<br/>never batched to concept end"]

    TERM -->|"Path B/C: user cannot resolve now"| PARK["AskUserQuestion<br/>the PARKING mechanism, not the asking mechanism"]
    PARK -->|"Skip - ask me next session"| DEFER["Write to pending_decisions frontmatter<br/>RETURNS to the list on resume"]
    PARK -->|"Blocked - waiting on someone"| OWNER["Ask conversationally: who's blocking?"]
    OWNER --> BLOCKED["Write to ## Open questions with owner<br/>does NOT regenerate<br/>surfaces only via Step 8"]

    LOCK --> NEXT{"More items?"}
    DEFER --> NEXT
    BLOCKED --> NEXT
    NEXT -->|Yes| WALK
    NEXT -->|No| FIN["Walkthrough complete"]

    WALK -.->|"user explicitly says 'drill in'"| DRILL["Opt-in drill-down: same queue pattern<br/>orchestrator NEVER proposes this itself"]
    DRILL -.-> WALK
```

**The three-destination invariant.** Every strategic sub-decision terminates in exactly one of: `## Locked decisions` (Path A, explicit lock only), `pending_decisions[]` frontmatter (Path B, regenerates on resume), or `## Open questions` with an owner annotation (Path C, does not regenerate). The concept file is canonical state and survives sessions because resolutions hit disk the moment they resolve; the confirmed list in the conversation is session-scoped working memory and is allowed to die.

---

## Complete State Machine

```mermaid
%%{init: {'theme': 'dark'}}%%
stateDiagram-v2
    [*] --> NO_CRAFT: No .craft folder

    NO_CRAFT --> INITIALIZED: /craft:init

    INITIALIZED --> HAS_BACKLOG: /craft:story-new
    INITIALIZED --> CYCLE_PLANNING: /craft:cycle-design

    HAS_BACKLOG --> CYCLE_PLANNING: /craft:cycle-design
    HAS_BACKLOG --> HAS_BACKLOG: /craft:story-new (more stories)

    CYCLE_PLANNING --> CYCLE_READY: 95% alignment + create files

    CYCLE_READY --> CYCLE_ACTIVE: /craft:cycle-start

    CYCLE_ACTIVE --> STORY_ACTIVE: Pick story to implement
    CYCLE_ACTIVE --> CYCLE_ACTIVE: /craft:reflect (convert learnings to harness updates)

    STORY_ACTIVE --> STORY_ACTIVE: Chunk loop (learnings accumulate)
    STORY_ACTIVE --> STORY_COMPLETE: All chunks done

    STORY_COMPLETE --> CYCLE_ACTIVE: More stories
    STORY_COMPLETE --> CYCLE_COMPLETE: All stories done → /craft:cycle-complete

    CYCLE_COMPLETE --> HARNESS_UPDATED: Optional /craft:reflect converts learnings → CLAUDE.md, rules, hooks, skills, commands
    HARNESS_UPDATED --> ANALYZING: /craft:analyze
    HARNESS_UPDATED --> HAS_BACKLOG: Create stories from analysis
    HARNESS_UPDATED --> CYCLE_PLANNING: /craft:cycle-design

    ANALYZING --> HAS_BACKLOG: Create stories from findings
    ANALYZING --> HARNESS_UPDATED: Done analyzing

    note right of NO_CRAFT: .craft/ doesn't exist
    note right of INITIALIZED: .craft/ exists, empty
    note right of HAS_BACKLOG: Stories in .craft/backlog/
    note right of CYCLE_PLANNING: the design flow keeps its own cycle folder
    note right of CYCLE_READY: Cycle files created, not active
    note right of CYCLE_ACTIVE: cycle.yaml status: active
    note right of STORY_ACTIVE: story status active, its builder's write gate names it
    note right of CYCLE_COMPLETE: All stories done, reflect offered when due, bugs filed if a UI walkthrough finds any
    note right of HARNESS_UPDATED: Written by the reflect command (CLAUDE.md, rules, hooks, skills, commands), not cycle-complete
```

---

## Learnings Flow

```mermaid
%%{init: {'theme': 'dark'}}%%
flowchart LR
    subgraph During_Work["During Work"]
        CORRECT["User corrections"]
        OBSERVE["Pattern observations"]
    end

    subgraph Accumulate["Accumulation"]
        MEMORY["Not captured during<br/>a build today"]
        FILE[".craft/.learnings.yaml"]
    end

    subgraph Process["At Cycle-Complete"]
        COUNT["Count pending learnings<br/>and ungraduated fixes"]
        OFFER["Offer /craft:reflect<br/>(learnings pending, or fixes at<br/>rule_pass_threshold)"]
    end

    subgraph Reflect["In /craft:reflect"]
        CATEGORIZE["Categorize by target"]
        APPLY["Apply harness updates"]
    end

    subgraph Harness["Harness Outputs"]
        CLAUDE[".claude/CLAUDE.md"]
        RULES[".claude/rules/*.md"]
        HOOKS["settings.local.json"]
        SKILLS[".claude/skills/*/SKILL.md"]
        COMMANDS[".claude/commands/*.md"]
    end

    CORRECT --> MEMORY
    OBSERVE --> MEMORY

    MEMORY --> FILE

    FILE --> COUNT
    COUNT --> OFFER
    OFFER -->|"Yes, reflect now"| CATEGORIZE
    CATEGORIZE --> APPLY

    APPLY --> CLAUDE
    APPLY --> RULES
    APPLY --> HOOKS
    APPLY --> SKILLS
    APPLY --> COMMANDS
```

---

## Commands Reference

| Command | Purpose |
|---------|---------|
| `/craft` | Main entry point — routes based on context |
| `/craft:init` | One-time setup for new projects |
| `/craft:status` | Rich dashboard (cycles, stories, backlog) |
| `/craft:dashboard` | Open the project graph page - cycles, stories, records, and how they connect |
| `/craft:story-new` | Create story → backlog (with alignment check) |
| `/craft:story-implement` | Build a story in the background (Wright runs the chunk loop and Story Final), or pick up the one in progress |
| `/craft:story-archive` | Move story back to backlog |
| `/craft:story-delete` | Delete a story |
| `/craft:cycle-design` | Create cycle with planned stories (95% alignment) |
| `/craft:cycle-start` | Activate cycle and start implementation |
| `/craft:cycle-assign` | Move story from backlog to cycle |
| `/craft:cycle-complete` | Offer reflection, walk through UI work and file bugs, archive the cycle |
| `/craft:reflect` | Convert captured learnings into harness updates anytime |
| `/craft:analyze` | Post-cycle QA, UX, Creative, Style, Walkthrough analysis |
| `/craft:review` | PR-style code review — branch, story, or project audit. `--maze` flag for perpendicular review |
| `/craft:update-docs` | Re-scan project, update project.md and locked.md |
| `/craft:docs` | Generate or update docs using the crystallized doc-writer agent |
| `/craft:become` | Crystallize a tool, role, or person into a portable 9-section agent |
| `/craft:ask` | Consult a workshop agent — routes to the best available mind |
| `/craft:guide` | Read-only help agent for using craft itself - explains and diagnoses, never changes anything |
| `/craft:workflow` | Workflow router — dashboard, status, and dispatch to workflow-run or workflow-design |
| `/craft:workflow-run` | Run a workflow session — start, continue, next, run-all, batch-create, mark ready |
| `/craft:workflow-design` | Author workflow definitions — create new, edit existing, archive unused |
| `/craft:research` | Ad-hoc research — discover, elaborate, synthesize with ranked branches |
| `/craft:research-verify` | Verify existing research findings against independent primary sources |
| `/craft:adhoc` | Adhoc fix or tweak without story ceremony. Bugs record to `.craft/fixes/`, tweaks to `.craft/tweaks/` |
| `/craft:notebook` | Low-ceremony capture for ideas, todos, and notes (durable project facts) before they harden into stories |
| `/craft:decisions` | The Shelf - what waits on you, what's ruled, what's claimed, what became real. Rule on a card, or graduate a selection into a cycle |
| `/craft:bugs` | File a bug without fixing it, from a person or an agent, and close it with a verdict. Opens with the live open pile |
| `/craft:artifact` | Puts three or more questions, or a long draft, on one page the user answers and pastes back |
| `/craft:mockup` | Live HTML mockup funnel - 3 options, converge by reacting, graduate to tweak/story/todo |
| `/craft:studio` | See the project's looks live in a room made of its own design, and take what you decide back to the saved tokens |
| `/craft:dial` | Live value calibration - 2-4 lettered candidates on the running app in the user's own browser, chosen by eye against real data |
| `/craft:annotate` | Point at anything on your app's page, in any browser - each pin you send gets a live attempt on the page, the run is kept as a record, and it leaves as a tweak, story or todo. User-invoked only. See [Annotate Flow](#annotate-flow-craftannotate) |
| `/craft:riff` | Two-player thinking game in the main loop - pass an idea in small beats until it's ready to build; bare invocation opens from the oldest open notebook idea |
| `/craft:planning` | Feature roadmap and planning - initiatives, concepts, open questions |

<!-- skill-commands: adhoc, story-implement, artifact -->
<!-- Commands Reference contract: this table lists every command file (commands/craft.md as /craft, plus commands/craft-*.md as /craft:<name>) PLUS skills invoked as /craft: commands (the skill-commands marker above: adhoc, story-implement, artifact). The doc-integrity check (Story 26) parses the marker to treat those three as skill-backed entry points, not command files. -->

## Skills Reference

| Skill | Invoked During | Purpose |
|-------|----------------|---------|
| `content-spark` | story-new, cycle-design | Surface content assumptions before creative/planning |
| `creative-spark` | story-new, cycle-design | Generate options, brainstorm. Step 1.5 invokes muse/alchemist interrogators |
| `design-vibe` | story-new, cycle-design (if UI) | Visual direction, aesthetics |
| `lock-decision` | story-new, cycle-design | Formalize approved decisions (typed keys) |
| `plan-chunks` | story-new, cycle-design | Break story into implementable pieces. Batch mode requires Dependencies section |
| `adhoc` | /craft:adhoc | Adhoc fix or tweak without story ceremony |
| `approve` | any (write gate) | Request scoped write permission from the user |
| `worktree` | new work that should stay apart from what's in the folder, parallel work, or the user's ask | Sets up a separate git worktree and branch with the project's `.craft` linked in |
| `story-implement` | the user's ask | Builds stories in the background while the conversation stays free, and reports when each is done. |
| `story-build` | Wright, launched by story-implement | The builder's own flow, hidden from the slash menu. Runs a story's chunks and Story Final. |
| `artifact` | three or more questions, a big draft to check, or the user's ask for a page | Puts it on one page the user answers and pastes back |

## Agents Reference

See `docs/agent-catalog.md` for full descriptions, model assignments, and usage guidance.

**Core Workflow**

| Agent | Invoked During | Purpose |
|-------|----------------|---------|
| `implementer` | story-build | Builds one chunk |
| `tester` | the user's ask | Unit, integration and edge case tests |
| `smith` | adhoc (fix) | Takes one adhoc fix end to end, reading the code around the problem first |
| `plan-chunks-agent` | plan-chunks (batch) | Autonomous chunk planning per story |
| `project-scanner` | update-docs | Full project analysis for documentation updates |
| `wright` | story-implement | Wright, the master builder: the one person on a small team who is architect, engineer and UX designer at once, and who carries a whole product end to end in any language or stack. |

**Analysis**

| Agent | Invoked During | Purpose |
|-------|----------------|---------|
| `qa-analyzer` | analyze (QA) | Find bugs, errors, edge cases |
| `ux-analyzer` | analyze (UX) | Find friction, accessibility issues |
| `creative-analyzer` | analyze (Creative) | Find delight opportunities |
| `style-analyzer` | analyze (Style) | Find token violations, pattern drift |
| `walkthrough-analyzer` | analyze (Walkthrough) | First-time user simulation, clicks everything |

**Review and Research**

| Agent | Invoked During | Purpose |
|-------|----------------|---------|
| `pr-reviewer-expert` | /craft:review | PR review crystallized from CodeRabbit |
| `maze-architect` | /craft:review --maze | Perpendicular review questions from diff (haiku) |
| `researcher` | /craft:research | Investigates one sub-question, writes branch file |
| `research-synthesizer` | /craft:research | Reads all branch files, writes _plan.md + _sources.md |
| `verifier` | /craft:research-verify | Adversarial claim checker |
| `practitioner-reviewer` | /craft:research-verify | Challenges verified claims from experience |

**Crystallized Experts** (consult via `/craft:ask`)

| Agent | Purpose |
|-------|---------|
| `muse` | Emotional job translator - interrogator for creative-spark Step 1.5; on the mockup funnel's muse path, authors 3 directions that build directly (no vibe widget) |
| `riff` | Creative collaboration partner - a thinking companion, not an instructor |
| `alchemist` | CSS interaction physicist — interrogator for creative-spark Step 1.5 |
| `conductor` | AI orchestration architect |
| `doc-writer` | Documentation diagnostician |
| `product-anthropologist` | Human-truth layer — diagnoses real-problem fit |
| `crystallizer` | Psychological synthesizer, distills research into agent personas (opus) |
| `become-researcher` | Psychological material collector for `/craft:become` |

**Guide**

| Agent | Purpose |
|-------|---------|
| `guide` | Read-only craft help agent - explains how craft works, diagnoses your `.craft/` state; auto-triggers or via `/craft:guide` |

## State Files Reference

| File | Purpose | Key Fields |
|------|---------|------------|
| `.craft/.global-state` | Global config | VOCAB_GATE |
| `.craft/.gate/<session id>` | One session's write gate, written only by `write-gate.sh` and removed by the SessionEnd hook | line 1 the holder; line 2 only under a story, the holder it replaced |
| `.craft/settings.yaml` | User preferences | rule_pass_threshold, taste_pass_enabled, taste_pass_threshold, map (enabled, token_budget), dev_mode (true lets writes past the write gate) |
| `.craft/requests/*.md` | Pending requests surfaced at the `/craft` entry (Step 2.5) | request files |
| `.craft/cycles/[N]-[name]/.learnings.yaml` | Accumulated learnings | errors, corrections, patterns, conventions, automations |
| `.craft/cycles/[N]-[name]/cycle.yaml` | Cycle metadata | status, goals, target, focus (no stories array) |
| `.craft/cycles/[N]-[name]/stories/[N]-[name].md` | Story details | status, chunks, decisions (typed), acceptance |
| `.craft/backlog/[name].md` | Backlog stories | status: ready, priority |
| `.craft/analysis/pending/*.yaml` | Pending findings | UX, Creative, and Style queues (QA and walkthrough file bugs to `.craft/bugs/`) |
| `.craft/fixes/[name].md` | Adhoc fix records | Created by /craft:adhoc (bug path) |
| `.craft/tweaks/tweak-[slug].md` | Tweak records, open until the user accepts | Created by /craft:adhoc (tweak path) |
| `.craft/workflows/` | Workflow session state | per-session state dirs |
| `.craft/notebook/` | Low-ceremony captured ideas and todos | idea / todo entries |
| `.craft/bugs/` | Bug records from /craft:bugs, the QA analyzer, and the walkthrough. Closed ones move to `closed/` | status, verdict, hits |
| `.craft/dials/` | Dial session records from /craft:dial (born closed) | record per session |
| `.craft/artifacts/` | Pages from /craft:artifact | `YYYY-MM-DD-<topic>.html` |
| `.craft/decisions/` | Decision records from /craft:decisions: pending at the top, `approved/` for ruled, `archive/` for declined or retired | status, created, source, tags (the Shelf groups by tag) |
| `.craft/research/` | Research and become branch files | `{slug}/_plan.md`, `NN-branch.md` |
| `.craft/annotations/[date]-[slug]/` | Annotate records from /craft:annotate: `record.md` (pins, pin data, sheet) with `session.css` beside it. Live session folders sit beside them and are swept | status, outcome, graduated_to, pin_count |
| `.craft/mockups/[date]-[slug]/record.md` | Mockup records - status is the ledger, open until graduated/abandoned | status, agent_session, muse_session, solidify_outcome, graduated_to, story |

## Directory Structure Check Points

```
.craft/                          ← EXISTS? → If no, route to /craft:init
├── .global-state                ← global config (VOCAB_GATE)
├── settings.yaml                ← READ for rule_pass_threshold, taste_pass_*, map, dev_mode
├── backlog/                     ← COUNT stories here
│   └── *.md                     ← Each is a ready story
├── cycles/                      ← LIST available cycles
│   └── [N]-[name]/
│       ├── cycle.yaml           ← READ status (ready/active/complete)
│       ├── .learnings.yaml      ← READ/WRITE during cycle for learnings
│       └── stories/
│           └── *.md             ← READ status, chunks
├── fixes/                       ← Adhoc fix records (permanent log)
├── tweaks/                      ← Tweak records (permanent log, open until user accepts)
├── requests/                    ← Pending requests checked at /craft entry (Step 2.5)
├── notebook/                    ← Low-ceremony idea/todo capture
├── bugs/                        ← Bug records (closed/ holds fixed and won't-fix)
├── dials/                       ← Dial session records
├── artifacts/                   ← Pages from /craft:artifact
├── decisions/                   ← Decision records (approved/, archive/)
├── research/                    ← Research + become branch files
├── annotations/                 ← Annotate records: [date]-[slug]/ (record.md, session.css)
├── mockups/                     ← Mockup artifacts: [date]-[slug]/ (mockup.html, record.md, rounds/)
├── artifacts/studio/            ← Saved studio rooms and muse pages, one dated page each
├── workflows/                   ← Workflow session state
├── analysis/
│   └── pending/
│       ├── ux.yaml              ← CHECK for pending findings
│       ├── creative.yaml
│       └── style.yaml
└── design/
    └── locked.md                ← READ locked patterns for validation
```

---

## Resolved Design Decisions

| Decision | Resolution |
|----------|------------|
| Status transitions | **Gate at command level** — status guards in story-build and cycle-assign |
| Backlog vs cycle handling | **Smart inference with AskUserQuestion** — contextual options based on state |
| Pending findings check | **Include as AskUserQuestion option** — shown when pending > 0 |
| State corruption recovery | **Hybrid reconstruct + ask** — scan files, rebuild, ask if ambiguous |
| Parallel stories | **Bulletproof file conflict detection** — extract files from chunks, block overlaps |
| Reflect vs cycle-complete | **Reflect owns learnings and harness updates, cycle-complete only offers it** - separation of concerns |
| Learnings ownership | **AskUserQuestion for corrections** |
| 95% alignment check | **Codebase investigation loop before plan-chunks.** Orchestrator spawns Explore agent, surfaces product questions (conflicts, adjacencies, assumptions), loops via SendMessage until zero unasked questions remain. Gate measures user intent capture, not solution confidence. `alignment` frontmatter field (`pending`/`complete`) ensures no story skips the check. See `commands/references/alignment-check.md`. |
| Design decisions | **Typed keys (layout/component/density/visibility)** — structured for Tokens Studio |
| Harness freshness | **Superseded** - cycle-complete no longer checks for Claude Code updates or applies harness changes |
| Harness updates | **Applied by reflect** - cycle-complete counts learnings and fixes, offers /craft:reflect, and applies nothing itself |
| Context safety | **Save stories immediately when confirmed** — survives context compaction mid-planning |
