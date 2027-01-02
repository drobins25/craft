# Changelog

Notable, user-facing changes per version. Internal changes (tests, refactors, contributor tooling) bump the version without an entry, so version numbers here may skip.

## 3.8.0 - 2027-01-02

When you explore how a story could look, the options now come on one page, each drawn in your project's own colors and fonts.

- Added a page for Creative Spark's options. See all the directions side by side, pick one, mix two in your own words, and paste it back once.
- Added None of these, let's mock it up. When no direction is right, say what was off and Claude starts a live mockup that stays away from all of them.
- Improved mockups that belong to a story. When you're done, Claude offers to put the look into that story, even days later, and carries on from there.
- Fixed Creative Spark asking for your pick twice.

## 3.7.0 - 2026-12-31

You can now see a mockup and answer it when you're not at your computer.

- Added mockups on a page. From a cloud session or your phone, or whenever you ask, a round comes as one link with every option at full size. Pick one, leave notes, press Copy all answers and paste it back.
- Changed the bar that switches between A, B and C to Craft's own look. It stays at the top, takes its own room, and you only ever see one.

## 3.6.0 - 2026-12-29

Craft Studio shows you your project's design live, on a page made out of it, so you can see what you've got and play with it.

- Added `/craft:studio`. It opens straight onto your looks: click one to rewrite its words, try other colors or leave a note, then paste what you decided back to Claude. It asks before it saves anything to your design tokens.
- Added rooms that stay: the studio opens the one you left, and a New room button gets you a fresh one when you want it.
- Added Let the muse in, for a full page that looks like you and that you've never seen. Keep what you love, say where you want it, and it starts as a mockup.
- Added a one-line offer to open the studio while a story builds, so the wait can be the fun part.

## 3.5.2 - 2026-12-29

- Improved the end of a story build: when the full run fails only because a test was wrong, Claude corrects the test and proves it on its own, so you don't wait for every test twice. If anything else had to change, the full run still goes again.
- Improved waiting during a build: a check that already passed runs again only when a later edit could change its result.
- Fixed builds breaking a pattern you had locked without telling you. The plan now holds the builder to each one that applies, and the builder reports whether it followed it.

## 3.5.0 - 2026-12-29

Craft 3.5 turns Claude's questions into an artifact. When Claude has a few questions for you, they arrive together on one page. Click your answers, add your own words where you want them, and paste it all back in one go.

Long drafts get a page too. Read a Jira epic or a wiki page section by section, approve the parts you like, and leave a note on the ones you'd change. Claude updates those and leaves the rest exactly as you approved it.

### Your questions, on one page

- Added `/craft:artifact`. Three or more questions come on one page, each with Claude's pick marked and room for your own words. Press Copy all answers and paste once.
- Added Go with all picks. When you like every pick, one press says yes to all of them.
- Added question pages to the alignment check and planning, so you see the whole story's questions side by side before you answer the first one.
- Added room to think. Leave a question blank and it stays open. Claude tells you once what's riding on it, and that story waits until you're ready.

### Long drafts, section by section

- Added Approve and a notes box to every section of a long draft. Claude changes only the sections you left a note on.
- Added Approve the rest, for when you've said everything you wanted to say.

### Pages your way

- Added Settings at the bottom of every question page. Choose whether your questions always come on a page, come on a page when there are three or more, or stay in chat. Claude remembers it in every project on your computer, and you can change it in chat any time.

## 3.4.0 - 2026-12-28

Annotate's bar is now one small circle you can put anywhere, so it stops sitting on the page you're judging.

- Changed annotate's bar to a circle. Drag it to either side by mouse or thumb, tap it for a short window, or tuck it half off the edge.
- Added comments you can write by thumb, laid out for phone-sized windows.
- Added a check on each pin Claude has dealt with, a changed one or an answered question, with a count that goes down as they finish.
- Changed Delete and CLEAR PINS to Undo on every pin, with Clear undos to bring them back.
- Fixed the bar covering the comment box you were typing in near the bottom right.

## 3.3.5 - 2026-12-28

- Fixed worktree branches always being named after the folder. The branch can now have any name you like, slashes included, so there's nothing to rename afterwards.

## 3.3.4 - 2026-12-27

- Improved story builds: you wait less for tests. Builders now run the ones for the code they touched and stop repeating ones that already passed. The full run at the end of the story still checks the rest.

## 3.3.3 - 2026-12-27

- Fixed setup putting blank files over the ones you'd saved when you run it a second time.

## 3.3.2 - 2026-12-27

- Fixed Craft's commands when it's installed in a folder with a space in its name, as the Claude desktop app on Mac does. They now run as written, instead of relying on Claude to correct them.
- Fixed the command Craft gives Claude for updating the design tokens you already have. It now runs the first time.

## 3.3.1 - 2026-12-27

- Improved starting a worktree. Craft now tells you to open new sessions in your main project folder, so Claude doesn't stop to ask before every story edit.

## 3.3.0 - 2026-12-27

Craft 3.3 brings annotate and dial to the browser you already use. Open your app in Safari, Chrome or anything else on your computer, point at what's wrong, and watch it change on the page.

Before this, both only worked in a Chrome window Craft opened for itself, without your tabs or your sign-ins. And every check Claude ran put a window on top of your work. Now you stay in your own browser, and Claude does its looking out of sight.

### Annotate and dial in your own browser

- Added an address for your app that works in any browser on this computer. Open it and the comment sheet or dial panel is already there. On Windows, annotate needs WSL.
- Changed reloads. Your pins and the changes you're trying stay on the page when you refresh.
- Added a look before you do. Craft tries each change on a hidden copy of your page and fixes what looks off before you see it. This needs playwright-cli, and Craft offers once to install it. Without it, annotate still works.
- Added dial next to annotate. Tune a value in one tab while your pins wait in another.
- Changed `/craft:mockup` to open in your own browser too. The final tweaks show up live on the page and are still there when you refresh.
- Added annotate and dial for worktrees. When your app runs from a worktree, the tweak or story you end with changes that worktree's files, not your main folder's.
- Improved outside sites. A site you annotate can't read your own apps' cookies in Chrome or Firefox, and Claude sees the site's words marked as the site's, not yours.
- Fixed a pin near an emoji sometimes making Claude miss that pin and every one after it.
- Fixed Craft reporting measurements from the wrong tab.
- Fixed Craft asking for your OK on an outside page when its own command was only mistyped.

### Checks that stay out of your way

- Changed browser checks to run out of sight. The walkthrough and the QA, UX, style and creative checks no longer open a window over your work. Craft offers to install playwright-cli the first time a check needs it.
- Added signing in once. Craft opens one window when a check needs you signed in, and later checks stay signed in. You'll sign in once more after this update.
- Added signed-in checks side by side. When two sessions check your app at the same time, the second starts with the first one's sign-ins.
- Fixed checks looking at the wrong app. When another worktree or project is on your app's port, Craft leaves it running, checks yours on another port and tells you. If it can't, it skips the check and says why.
- Fixed skipped checks reading as clean. Craft now says "browser check skipped" and why.
- Fixed screenshots piling up in your project. They're deleted when a check ends unless you ask to keep them.

### Gone

- Removed the bundled Chrome DevTools server and `/craft:browser`.

## 3.2.0 - 2026-12-26

Craft 3.2 builds your features in parallel with git worktrees. Checkout in one session, search in another, the login fix in a third. All of them move at once, and nothing waits its turn.

In 3.1, two stories could build at once, but they shared one folder and one branch. Now each feature gets its own worktree and its own branch, start to finish. Merge the one that's ready, keep going on the one that isn't, drop the one that didn't work out. And every one of them builds from the same stories, notes and decisions. Your features split up. Craft doesn't.

### Parallel features with worktrees

- Added worktrees. Say "craft worktree" and the new work gets its own worktree on its own branch. Open another session, start the next feature, and both build at once.
- Added starting something new mid-feature. Your half-done changes stay exactly where they are while the new work happens next to them.
- Added the offer. When new work should stay apart from what you have open, Craft suggests a worktree in one sentence. Nothing is made until you say yes.

### Nothing crosses wires

- Added one shared Craft behind every feature. Plan a cycle in one session and build it in another. File a bug from anywhere and it's there everywhere.
- Changed stories to remember where they're being built. Pick one back up from any session and it carries on in the right worktree, on the right branch.
- Changed the write gate to cover all of your session's work. Approve once and that session can build across the project and its worktrees, while every other session still waits for your yes.
- Changed small fixes to be committed on the branch they were made on.
- Improved long conversations. When one is shortened, the session still knows which worktrees it made.

### Your work stays yours

- Added a hard line around your `.craft` folder. Craft never deletes it, and never removes a worktree on its own.
- On Windows, worktrees need Developer Mode turned on. Without it, Craft stops and tells you.

## 3.1.3 - 2026-12-23

- Changed: when Craft needs a decision from you, it now asks one straight question you can just click. Ask something back and you get your answer, then the same question again.

## 3.1.2 - 2026-12-23

- Improved how long stories take to build. Each chunk now runs the tests for its own work instead of your whole test suite every time, and Craft still checks the finished story before it commits.

## 3.1.1 - 2026-12-22

- Fixed a finished story's commit picking up Craft's own `.craft/` files, such as the story file and its failure log. Your commit now holds only your project's work, and Craft's files stay on disk for you to commit if you want.
- Fixed long final test runs going silent. When the final run finds a problem, Craft now tells you what failed and that it's fixing it, instead of looking stuck until the end.

## 3.1.0 - 2026-12-22

Craft 3.1 lets several terminals work in one project at once. In 3.0, a project kept one shared record of the story being built, its chunk, the active cycle and the cycle being planned, so two terminals overwrote each other. Now each terminal keeps its own: two stories build side by side, each commit holds only its own story's work, and every line Craft shows you is about the work in front of you.

### Several terminals, one project

- Added building two stories at once. Run `/craft:story-implement` on a different story in each terminal, and both build side by side. Each story's commit holds only its own files.
- Changed what each terminal shows. The session-start summary, the progress band and the stop line name this terminal's own story and chunk, never another terminal's.
- Added the takeover question. When the story you ask to build is held by another session, Craft asks right there: leave it with the other session, or take it over here. Nothing is built before you answer, and a story is never taken from another terminal on its own.
- Changed active cycles. Several cycles can be active at once, each card names the cycle it means, and building a story no longer changes which cycle is active.
- Changed planning to work per terminal. Two terminals can plan two different cycles at once.
- Fixed starting the same story from two terminals building it twice. The second terminal is told it is already active.
- Fixed starting a story in a second terminal stopping the first terminal's build.
- Fixed two terminals creating cycles at the same moment getting the same cycle number or each other's title and goal.

### Monorepos and worktrees

- Changed how Craft works in a monorepo. There is no project to pick anymore: open your terminal in a project's folder, and that's the project you're working on. `/craft:project` is gone.
- Changed bugs, notes and reviews made at the top of a monorepo to save there. Craft used to refuse and ask you to pick a project first.
- Improved how fast Craft responds to each prompt at the top of a monorepo with many projects.
- Fixed worktrees whose Craft folder is linked from the main checkout. A finished story is committed on the worktree's branch, planning and stopped builds are recorded again, and `/craft:reflect` clears the failure patterns it listed instead of offering the same ones every time.
- Fixed the write gate letting edits through in a folder nested inside a project that is set up.
- Fixed Craft treating a stray Craft folder in your home folder as your project. It only takes a project inside the folder you start in or its repository.

### Planning and building

- Changed building a planned backlog story. It builds right where it is, with no move into a cycle first.
- Changed `/craft:plan-chunks` with no story named to offer stories from every open cycle. It finds a story by its name, never re-plans a story that is being built, and offers "Plan all" for two to four stories.
- Changed the "What's next?" card after designing a cycle to offer each story by name.
- Changed the end of an adhoc fix to a short report that says first whether the fix worked.
- Fixed continuing to plan a cycle whose story list was finalized but not yet planned. It ended in "Cycle is not in planning status" and now offers its unplanned stories.
- Fixed a story's commit picking up an empty learnings file, or Craft's own state files and build logs.
- Fixed `/craft` showing a shell error before handing off a build in a project with no requests.

### Updating from 3.0

- Restart every Claude Code terminal open on a project after you update. A terminal still running 3.0 beside updated ones reads the project's old shared records, which 3.1 leaves in place but no longer keeps up to date.

## 3.0.0 - 2026-12-13

Craft 3.0 gives every story a senior engineer who owns it. Wright is a crystallized agent, built with `/craft:become`: the master builder who is architect, engineer and UX designer at once. When you build a story, Wright owns it from the first chunk to the commit. It hands each chunk to a builder agent, reads what came back, finishes what the story still needs, and proves the story by running the product. It works in the background, so your conversation stays yours.

Wright works from intent: the story's promises, a short definition of done, and room to decide how to get there. What must hold is held by scripts. The commands the story's plan named are run exactly as written, and a story is committed only when that run covers the files in the commit. Before the commit, the Claude in your conversation reads what Wright changed. Pushing stays yours. Judgment does the engineering. A fixed run does the proving.

The first story built this way was part of Craft itself. Craft is prompts, and its tests could only check their wording. Wright's instructions say to prove the work by running it, so it started real sessions in a throwaway project, ran the new prompts, found three gaps those tests had passed, and caught a bug in the story's own work before the commit. We had never seen a story build do that.

Every piece of the old build was cleaned up and rebuilt into this one: 15 prompt files and 2,522 lines became 5 files and 472. With the planning rebuild in 2.19.0, the path from plan to finished story is one design. That is why this is 3.0.

### Wright builds your story

- Added Wright, Craft's master builder: a senior engineer who finishes your story by instinct and proves it before calling it done. Wright runs the build from the first chunk to the commit: it hands each chunk to a builder, reads what came back, and finishes the story itself. You can also ask Wright to check finished work before you ship it.
- Added memory to Wright. It now remembers what it learns about your project from one session to the next and brings that knowledge to its next job there. Its notes stay on your machine: Craft keeps them out of git on its own, so they never end up in a commit, even when you start Claude from a subfolder of your repo.
- Changed `/craft:story-implement` to build in the background. You keep working in the same conversation while the story builds, and it reports back when the story is done. Name one story, several, or a cycle's ready stories. Wright runs the build, on Sonnet, and the conversation you are in stays free for you. It is now the one way to build a story.
- Replaced `/craft:story-implement-auto` with building several stories in one ask. Name the stories you want, or ask for the cycle's ready stories, and `/craft:story-implement` builds them in the background one after another, in order. The story and the code answer most questions a build raises, what you have already said settles more, and only what nothing settles comes to you. When a story stops, the rest wait for your answer. A tracker Go that reaches a build stage builds through it too.
- Changed how every build starts. `/craft`, finishing a plan, activating a cycle, assigning a story and picking up a tracker issue all hand the work to the background build. `/craft` goes straight to it, with no card to start or pick a story, and activating a cycle starts building with no banner and no "Ready to start?" question.
- Changed what a build does with a story that is not ready. A story with no chunks planned, or one still in the backlog, gets one line saying what it needs, and nothing is built or planned in the background.
- Changed the end of a build. What gets built is what you asked for, one story, several, or a cycle's ready stories, and nothing more. When it is done, Craft asks about any follow-up Wright suggested, offers one next step, and waits for your yes.
- Changed the progress band. It reads "building" while chunks are being built and "validating" once every chunk is built, and shows "stopped" with a still sheen when a build stops. It shows a build only in the terminal that is building it, so other terminals on the project no longer read "building" after a build's session ends. A terminal that is not building no longer names another terminal's story on its ready row; the row reads "ready to implement", and pressing it while another story is building or stopped tells you which. The row no longer vanishes when another terminal starts a story, and it comes back after your own build finishes.
- Fixed a planned backlog story losing its ready status when it was assigned to a cycle.

### Done means done

- Changed how a story is checked. As each chunk lands, Wright looks at what it changed, and the builder who wrote it fixes what the story still needs before the next chunk starts. Once every chunk is built, Wright reads the whole story as one change, proves each Acceptance item about what the product does by running it, and tries the feature once on a wrong input. What it finds, it finishes itself. Last comes the full run: the commands the plan named are run exactly as written and each result is recorded. Wright fixes what fails, and the full run goes once more. A command that cannot start counts as failed. An Acceptance item that cannot be proved stops the story and says what blocked it.
- Changed how a story is committed. A story is committed only when its last full run of checks was taken after the last change to the files being committed, so a fix made after the checks ran sends them round once more before the commit. When Craft cannot tell, it stops and keeps the story open instead of committing. Files you staged yourself are no longer swept into a story's commit, and a story whose commit cannot be made stays open instead of being marked complete.
- Changed the end report. It opens with Done or Stopped and the story's commit, then tells you what you can do now, what Wright fixed on the way, every call that was made without asking you, and what is left open. A stopped story always ends on a question, because the next move is yours.
- Fixed a chunk closed a second time, as when a build retried a step or picked up again after a long conversation was shortened, counting the next chunk as built when it never was. Closing a chunk now names the story and the chunk, and closing the same chunk again changes nothing.
- Fixed a story build carrying on when Craft could not record what your folder held before the story started. Files you had already changed were then counted as the story's and could go into its commit. The build now stops with the reason and keeps the story where it was.

### Rebuilt

- Replaced the `validate-chunk` skill and the `chunk-validator` and `claims-auditor` agents with the loop itself. The plan names the commands that prove each chunk that changes code, the builder runs them as it builds, and Wright checks each chunk as it lands and proves the whole story at the end. A story planned before plans named their own commands is still checked by your project's lint, build and tests and the checks in `.craft/quality.yaml`.
- Replaced the `refine-chunk` and `test-fix` skills with Wright's own fixes. Wright fixes what fails, in the lines the problem lives in, and the full run decides whether it is fixed: a second failure stops the story and keeps the work.
- Replaced `/craft:story-continue` with the build command itself. `/craft` hands the story in progress to the background build, and `/craft:story-implement` with no story named picks it back up. It continues from where it stopped, and nothing it built is rolled back or thrown away.
- Replaced the questions about wiring up a check with the plan. The plan works out how your project checks its work and writes those commands into each chunk that changes code: that chunk's tests, the type check when your project has one that covers those files, and the full suite when it runs in a few minutes. A chunk that changes only docs or prompts carries none. No build asks you to set a check up or re-verify one.
- Replaced the "What's the energy?" question in `/craft:init` with one standard. We don't offer "move fast, break things" anymore: every story is built and finished the same way, done when nothing is left to finish and a careful review would find nothing to fix.

## 2.22.0 - 2026-12-04

- Rewrote the command that builds a story. `/craft:story-implement` runs on 333 lines where it ran on 1,191, and a build asks less of you and costs less. In our measurements a two-chunk build went from about $1.53 to about $1.20.
- Changed how a build starts. A ready story starts building right away and shows a short summary of what you will get, with no "ready?" question first.
- Changed picking a build back up. An interrupted story resumes with one line saying which chunk it is on, and a story in another cycle switches to that cycle and tells you. Neither asks a question anymore.
- Changed the end of a story to one short report you can read at a glance. It opens with one of three verdicts (done and working, incomplete, or broken), then what you can do now and what was proven, in short bullets. Notes the builder left about other code wait behind one line and open when you ask.
- Removed questions and steps that slowed a build down: the package manager question, the test set-up question, the leftover-file question, the learnings question after each chunk, and the self-critique and usage table at the end.
- Fixed a story's commit picking up files you had already changed before the story started. A story now commits only what changed since it began.
- Fixed file names with spaces or brackets being skipped by Craft's checks in story builds and adhoc fixes.

## 2.21.2 - 2026-11-29

- Fixed the progress band's Start button running the build for you. It now fills your prompt box with `/craft:story-implement` for that story and you press Enter to run it. If you had already typed something, your draft stays and the command goes on the line after it.
- Fixed `/craft:bugs` failing to show your open pile when Claude Code keeps its plugins in a folder with a space in its path.
- Changed six skills (adhoc, approve, browser, plan-chunks, test-fix and validate-chunk) to stop pre-approving shell commands, so your own permission settings decide what runs without asking. In Claude Code's default mode you may now be asked before commands these skills used to run silently.
- Removed Craft's own save-and-restore step around compaction, since Claude Code now brings back what a running build needs by itself. Craft no longer drops a snapshot file in your project's Craft folder every time the conversation compacts.

## 2.21.1 - 2026-11-27

- Fixed Craft's hooks failing when Claude Code keeps its plugins in a folder with a space in its path. Session start, the write gate and the rest of Craft's hooks now run there like anywhere else.

## 2.21.0 - 2026-11-24

- Changed the write gate so each Claude Code session holds its own. A story, fix or approval in one window no longer opens writes in another, and closing one in a window never closes another's. A session that ends takes its gate with it.
- Added writes to `/craft:docs`, which could not write before. Reflect, the rule pass, become and the expert step in research open the gate only while they write and close it as soon as the write returns, so it is never open while a question waits for you.
- Changed continuing a story or workflow: if another window holds its gate, Craft now asks before taking it over instead of doing it silently.
- Fixed the status line in a window running a fix, docs or a workflow while another window builds a story. It now keeps showing your own work in flight instead of the other window's story.
- Fixed starting or finishing a workflow from a folder outside its project, such as the top level of a monorepo. The workflow is now tracked in the project that holds it, where before it could stall as active or be recorded in the wrong project.

## 2.20.3 - 2026-11-24

- Fixed the progress band squeezing its words on a narrow terminal. When the band does not fit, the story's title goes first and a long story name is shortened with "…", instead of every word being squeezed at once.
- Fixed a mockup being marked as a story before the story existed. Choosing "Make it a story" at the end of `/craft:mockup` now leaves the mockup waiting until the story is written, so a session that ends in between no longer leaves it pointing at a story that was never created.

## 2.20.2 - 2026-11-23

- Fixed bugs staying in your open pile after an adhoc fix cured them. When you fix a filed bug through `/craft:adhoc`, Craft now closes that bug as soon as the fix is seen working and notes which fix closed it, so the pile only shows what is still broken.
- Fixed closing a bug sometimes closing a different bug with a similar name. Closing a bug by its full name now closes that bug or tells you it could not be found.

## 2.20.1 - 2026-11-20

- Fixed approvals, workflow runs and planning leaning on a task checklist that current Claude models don't provide, so those steps were quietly skipped. Approving a write now prints what you approved, a workflow run prints its stage list as it goes, and planning walks its open decisions as a numbered list. Init and mockup no longer show a step checklist.
- Fixed your dashboard refreshing for no reason when Craft changed a story or record that belongs to no project. The dashboard now refreshes only for the project that owns the file, so a change in one project no longer touches another's.

## 2.20.0 - 2026-11-20

- Added Smith, a fixer that reads before it cuts. Every `/craft:adhoc` fix now starts with the code around the bug: who calls it, who reads its output, and where else the same bug lives. Siblings with the same cause go down in the same pass instead of coming back as your next adhoc. A test Smith adds has to fail on the broken code before it counts.
- Added fewer interruptions. Craft makes the small calls itself and shows you every one in the summary. It only stops for choices that are actually yours: which color a spinner should be once the fix makes it vanish, or whether the fix has outgrown adhoc and needs a story.
- Changed fix commits. Craft audits Smith's work before anything lands, commits only the files the fix touched, leaves your staged work alone, and won't commit a fix until the bug is seen gone.
- Fixed roadmap sketches in `/craft:cycle-design` splitting one cycle across two folders.
- Fixed a review finding failing to link to its fix when the fix's file name started with a date.

## 2.19.2 - 2026-11-17

- Changed the question at the end of a cycle. Craft now asks whether to run a Craft review on the cycle you just finished, with a review of everything your branch's pull request would contain as the second choice. The old Start new cycle, Review backlog and Take a break choices are gone.
- Fixed Java, Ruby, Elixir and Deno projects showing full coverage when nothing checked them. Craft now notices Maven, Gradle, Ruby, Elixir and Deno projects and offers once to set up a check for them, the same way it does for .NET, Go, Python and Rust.
- Removed the story shortcut from `/craft:review`. To review one story, ask in your own words, like "review the checkout story". Craft works out that story's changes even when your commit messages never name it, where the shortcut searched commit messages and came back empty.

## 2.19.1 - 2026-11-16

- Added ticking of a chunk's Done When boxes when it passes. Anything the builder said it could not do or check stays open, with its reason written beside it, so an open box in a finished story always points at something real.

## 2.19.0 - 2026-11-15

- Rewrote the heart of craft: the loop that plans a story and builds it. We threw out three quarters of the prompts and the builds got better. The planner and builder now run on 508 lines where they ran on 2,268, and they leave review a lot less to catch. We rebuilt two stories craft had already shipped, four times each way. Of the bugs review had found in the originals, the new prompts dodged 17 of 20 and 5 of 8. The old ones dodged 9 of 20 and 2 of 8.
- Changed what a plan is. It no longer tries to script the whole build. It pins down only what has to come out one particular way: what the chunks and your existing code must agree on, and what you or another program will see. Each chunk names its tests by the behavior they prove and the commands that must pass, and every risk the plan leaves out is listed with its reason, so nothing is dropped unseen.
- Changed how craft builds a chunk: show the work or it doesn't count. The builder writes each test from the plan, not from its own code, watches every named test fail once before it passes, and quotes the commands it ran and what came back.
- Changed what happens when the builder hits a wall. If it cannot build a chunk, say because a story's mockup file is missing, the build stops right there and tells you why instead of marching on. Anything it did differently from the plan is shown to you as each chunk finishes.
- Added a story check before planning. Craft reads the story against the code it names and shows you any line that is no longer true, that hands old code over as the product without saying what it must handle, or that contradicts another line, with the wording it would change it to.
- Added a way to put a mockup into the story you are building. Accept a mockup in the middle of a story and it can go straight into that story: the chunks still to build pick up the look, and parts already built are left alone and named.
- Added a way to put a dial pick into a story. What the page actually showed for the position you chose goes into the story as values the build has to match. A value the dial tried that the page never showed is left out and listed.
- Changed planning for a story whose look is already settled. When the look came from a mockup or an annotate session and the story has no list tying each part to it, craft builds that list with you before it plans, and stops offering visual options you already chose.
- Changed what happens to a value you approved on screen that has no matching design token: it is built exactly as you approved it and shown to you when that chunk finishes.
- Changed unattended runs. When a plan fails craft's checks, the run re-plans once, then stops that story and tells you why.
- Crystallized a prompt-writing agent along the way, the one that helped word this rewrite. It is not in this release. It ships in a later patch.

## 2.18.2 - 2026-11-14

- Fixed the progress band saying nothing when a story start doesn't go through. If Claude Code turns the start away, the chooser now comes back saying the story didn't start, so you can try again.

## 2.18.1 - 2026-11-12

- Changed `/craft:review` to report only problems in what your code does. Missing tests, weak tests, and docs or comments that have fallen behind the code no longer come back as findings or proposed fixes, so every item on the list you answer is a bug, a security hole, a slowdown or a break of a decision you locked.
- Fixed the progress band's story chooser coming back after you closed it. If you cancelled while a start was still being checked and that start was refused, the chooser reopened with the refusal message; it now stays closed.

## 2.18.0 - 2026-11-10

- Added a planning view to the progress band. While craft plans a story, the band shows which of the six steps it is on, how long it has been planning, what comes next and when it is waiting on you, in every terminal open on the project. When planning ends the row leaves; when a story is approved, the terminal that planned it keeps a "ready to implement" row whose button asks, right in the band, which ready story to build and confirms it before starting.
- Changed the build view of the band to lead with "Building" and say whether craft is building or validating the current chunk, with "complete" in green; the yellow and the "active" label are gone.
- Added a shimmer to the band's lead word while craft is working, which stops when it is waiting on you. Set `progress_band_motion: false` in `.craft/settings.yaml` to keep the band still. `/craft-progress` still hides or shows the band in either view. The ready row's button needs Claude Code 2.1.295.

## 2.17.1 - 2026-11-10

- Fixed the review check closing a finding as not real on a side point. A finding whose problem the check saw happen now stays open even when one of its effects turns out smaller than the reviewer thought, and the message says which effect, with what the check ran. A finding argued away without running it is now marked unresolved instead of closed, so expect a few more of those.

## 2.17.0 - 2026-11-08

- Changed how craft closes out a code review. It now checks each finding against your project before you see it, drops the ones that turn out not to be real, and shows what is left in one message: what a person using the product sees broken, the command it ran to prove it, the fix it would make and where. You answer with go, or name one finding to change its route first.
- Fixed `/craft:review` missing work you haven't committed yet. It used to check only your commits, and before your first commit it stopped with "Nothing to review". It now reviews everything your pull request would contain, new files included, and tells you up front what it compared, how many files that covers and which ones aren't committed yet.
- Added plain-language scope to `/craft:review`. Tell it what to look at in your own words, such as "whatever would be in the PR", a folder, or the branch you'll merge into, and it tells you in one line what it took that to mean before it starts.
- Changed reviews of someone else's pull request to save their findings to a file outside your project. Craft gives you the file's path after the findings, so you can carry them to the PR long after the terminal is gone.
- Changed what the reviewer sends to the close-out. It now reports every risk it sees, including ones it could not prove, and the close-out check decides which are real. The verdict line counts a finding the check could neither prove nor rule out as unresolved, so a quiet review never hides an open risk.
- Changed the review message to stay on the findings. The account of how the review ran is one line per change in what the reviewer read, was told or was allowed to do, and nothing else.
- Changed the lesson question after an adhoc fix. Craft now asks only when it can name the step that would have caught the problem and the rule that changes it, drafts the lesson for your yes, and asks once per cause. Lessons about craft itself are no longer recorded in your project.

## 2.16.0 - 2026-11-07

- Added a progress band above the prompt while craft builds a story: one ball per chunk, a green ring on the chunk being built that fills once it passes, with the story's name and status on the line above. Type `/craft-progress` to hide or show it for the session. It needs Claude Code 2.1.287 or later; on older versions it simply doesn't appear.

## 2.15.4 - 2026-11-07

- Changed cycles made from a tracker issue so they follow the issue when you rewrite it. Before writing or planning a story, craft shows what changed in the ticket and offers to update the cycle from it, keep the cycle as it is, or stop. If the ticket can't be reached, craft says so instead of carrying on silently.
- Changed how bug tickets are read. Craft treats the ticket as the problem to solve and asks what the story should do about it, instead of copying the ticket's wording in as the fix.
- Fixed cycle titles, targets and goals copied from a tracker ticket losing text. Quotes, `#`, brackets and other characters in the ticket now show exactly as written in the status line, the dashboard and every craft message, including after the cycle follows a rewritten ticket.
- Fixed craft's end-of-turn message breaking when a workflow session name contains a backslash.

## 2.15.3 - 2026-11-04

- Fixed `/craft:mockup` refusing to start while a mockup from an earlier session was still open. Craft now names the mockup you left open and starts the new one, and you can resume or abandon the old one by name whenever you like. Only a mockup open in the same conversation still asks you to finish it first.
- Changed how `/craft:cycle-design` confirms your story list. It ends on one plain question, "Save these as the sparks?", so a yes saves them, and anything you want changed you just say: add, drop, combine, or go through them one at a time. The quick roadmap sketch confirms its list the same way.

## 2.15.2 - 2026-11-03

- Fixed the last question of a full story design in `/craft:story-new`. It used to ask "Anything to change?", so answering "yes" to approve was read as a request for changes. It now asks whether to save the design as written, so yes saves it.
- Fixed an autonomous run leaving unattended mode on when finishing the cycle stopped partway. The run now always switches it off at the end, so your next hands-on session asks its questions again.

## 2.15.1 - 2026-11-01

- Fixed designing a new cycle from a planning doc while another cycle is running. Craft now reads the planning doc of the cycle you are designing, not the one being built, so each new story starts from that doc's content and is saved into the new cycle.
- Fixed craft staying in unattended mode after an autonomous run ends. Once the run stops or its cycle completes, craft goes back to asking you its questions. If a run was cut off between stories, a new session clears the leftover mode once craft has been idle for two hours, and it never touches a run that is still going.
- Improved how `/craft:adhoc` decides a fix is ready. Instead of asking itself whether it is certain, it lists every claim the fix depends on and backs each with something it actually ran or read, so a fix resting on an unchecked assumption stops before any code changes.

## 2.15.0 - 2026-11-01

- Added picking an issue up again. Craft finds the cycle the issue already has instead of starting a second one, reads the issue again, and keeps a dated copy of only what changed. Earlier copies are never touched, and each story points at every copy of the discussion, not only the newest. The first line says whether the stage moved, for example "Stage changed: plan to build, per Go from Darin on Nov 2."
- Added a check of the newest Go at the start of every story. A hold posted while a run is going stops the next story, and a newer build Go lifts a plan stop. If the issue can't be reached, craft says so and goes on the stage it has on record.
- Added questions on the issue. When the Go says questions go there, a real product decision is posted as a comment with named options and a recommendation. Craft keeps going on its recommendation if the decision can wait, and stops if it can't. On the next pickup, craft lists which questions now have answers.

## 2.14.0 - 2026-11-01

- Added a Go that answers Craft's prompts. When the issue's newest Go says to answer them yourself, craft shows a short brief, then answers its own routine questions up to the stage the Go allows. It stops and asks you only for real product decisions.
- Added stopping at the Go's limit. A Go that allows planning only, or says to hold, still stops before implementation, and a build Go lets it continue.
- Kept an issue with no Go working as before. Craft asks you every question and you decide when to build.

## 2.13.0 - 2026-11-01

- Added starting a cycle from a tracker issue. Give craft an issue key or link and it reads the issue and its whole discussion, keeps a verbatim copy with the cycle, and plans from what was decided there. The first line it prints tells you how far you may go.
- Added stopping before implementation when the issue's latest Go only allows planning, or says to hold. A build Go lets implementation start, and the issue's status never grants permission on its own.

## 2.12.1 - 2026-10-28

- Fixed planning flagging a UI story as incomplete for having no binding table. The table is optional, so a story that skipped the visual riff now goes straight to triage instead of a false failure card.
- Added self-update. Craft now checks for its own new version once a day, shortly after a session starts, and installs it in the background, so you stop running the update by hand. The new version loads in your next session. Set `CRAFT_AUTO_UPDATE=0` to turn it off.
- Fixed the last stretch of creating a story. The five design sections are now shown to you together once all of them are written, with the one question under them, instead of trickling through the terminal one at a time with the question stuck under the last one.
- Fixed starting a story asking you twice. Once you pick a story to start, from the craft menu, at the end of planning, or by naming it, implementation now begins without a second "Start with Chunk 1?" question.

## 2.12.0 - 2026-10-25

- Changed the questions that need real thought. Craft now asks them as a card in the conversation: the question, the options with the reasoning for each, and its recommendation. You answer by typing a letter, or "yes" to take the recommendation, instead of squinting at a picker that hides the reasoning.
- Kept the picker for questions with fixed answers, where a click is all it takes.
- Improved how answers are kept: each answer is saved as you give it, so nothing is lost if a session stops partway through a set of questions.
- Fixed batch planning skipping decisions the planner had flagged for you. When planning several stories at once, every call the planner marked as yours to make is now asked, and every call it made on your behalf is listed, whatever its confidence.
- Changed the last stretch of creating a story. After the codebase check, the five design sections (acceptance, scope, what to preserve, the hardest constraint, dependencies) arrive one at a time, each written into the story as it is drafted, and craft asks you once at the end instead of after every section.

## 2.11.1 - 2026-10-22

- Fixed the end-of-story check for planning notes left in code comments (like "Chunk 3") failing your story over old comments it never wrote. It now looks only at the lines your story added.
- Fixed that same check sometimes passing, or being skipped, without checking anything. It now checks every file your story touched and tells you when it can't read one.

## 2.11.0 - 2026-10-18

- Added a record for every `/craft:review` run on your own work, clean or not. Each one keeps what was checked and what was found, so a review that finds nothing still leaves proof of what it looked at. Reviewing someone else's PR leaves no record, so their code never muddies yours.
- Added a close-out after a review: craft proposes where each finding goes, all in one table, and you answer in a word.
- Changed fixes that come out of a review. They now run as recorded, committed fixes instead of bare edits, so the history shows what was fixed and why.

## 2.10.1 - 2026-10-18

- Fixed planning asking "Ready to plan this story?" right after you asked to plan it. When you run `/craft:plan-chunks` on a story, say "plan this", or say yes to an offer to plan, planning now starts straight away. Planning that starts without your ask still checks with you first.
- Changed the last step of the muse session in `/craft:init`. After it shows your project's Emotional Core, it asks "Does this capture it?" and reads your answer, so you say what to change in your own words instead of picking from a menu.
- Changed the project-type question in `/craft:init` for an empty folder. When you have already said what the project is, that reading comes first and is marked as recommended, instead of four stock options that ignore what you told it.

## 2.10.0 - 2026-10-16

- Added research before anyone plans on a guess. When a story depends on something outside your project that nobody has checked (a site, a tool's output, a data source, a format), craft settles a single fact in up to three searches and tells you what it checked and where. Anything bigger it researches before the alignment check asks its questions, and the findings land on the story with pinpoint citations. The planner verifies outside facts with its own search as it plans. When three searches cannot settle a claim about a whole class of things, it stops for research instead of guessing. Each gap is researched once; if it is still open after that, you are asked what the plan should assume. When the ask could be read two ways, craft confirms the reading before it researches, and `/craft:research` gains the same check.
- Fixed `/craft:research --deep` and `--exhaustive` stopping to ask "What next?" after the first pass. A deep run now elaborates every branch without asking, and an exhaustive run then hands the topic to `/craft:research-verify`, as the command's help always said.
- Changed the agents behind `/craft:research`, `/craft:research-verify` and `/craft:become` to always run on the latest Haiku model, instead of staying pinned to an older version.
- Fixed SEND TO CLAUDE on a mockup or dial page doing nothing until you typed in the terminal. Your pins now reach craft the moment you press SEND, each pin arrives once even when you press SEND again, and CLEAR PINS stays quiet, since it only hides pins on the page.
- Fixed an open annotate, mockup or dial session waking Claude every 30 minutes while you were away. The pin watch now rests after half an hour with no pin and no message from you, and picks up again on your next message, with any pins you sent in between.

## 2.9.3 - 2026-10-15

- Added a planned-test line to adhoc fix records. When a fix lands for a defect found after its story shipped, the record names the planned test from that story that should have caught it, or says none covered it. Over a cycle, the "none" count shows what planning left untested, read straight from the records.

## 2.9.2 - 2026-10-15

- Changed `/craft:review` findings to arrive in the shape of a bug record. Each one names the symptom in your terms, quotes the requirement it breaks, says whether the reviewer ran the code or only read it, gives the consequences, numbered steps to reproduce from a named starting point, the raw evidence, and the fix. A finding the reviewer could not run is still reported, labelled as read in code only.

## 2.9.1 - 2026-10-15

- Fixed annotate pins jumping to the wrong element on pages with repeated structure. A pin dropped far down a list, a set of cards or a form now stays on the element you clicked, after you save it, after SEND, and after a reload.

## 2.9.0 - 2026-10-14

Craft now lets you point at a live page. Put a comment sheet on the tab you have open, click anything, say what you want, and press SEND TO CLAUDE. Every pin gets a live attempt on the page while you watch, nothing is written to your files until you say so, and the run leaves as a tweak, a story or a todo.

- Crafted `/craft:annotate`. Craft puts the sheet on your open tab, tries each pin on the page, and reports what the page measured, not what it meant to do. Pins stay on their element as the page moves, and the run is kept as one record: your pins word for word beside the look you approved. A run cut short is offered back next time. The guide is `docs/annotate.md`.
- Added a source for every pin. Each pin names the component and stylesheet rule behind the element you clicked, when craft can find them, and a story made from the run names those files.
- Added the ways a run leaves. "Make it a story" pre-fills a story from the record, the look carried over as approved and anything drawn in CSS as a stand-in for real content turned into scope. "Apply this" hands the whole run to `/craft:adhoc` as one tweak. Or it becomes a notebook todo, or nothing, and `/craft:story-new` offers it later.
- Added comment pins to mockup and dial pages. Leave notes on the options you are reviewing and they reach craft as your reaction.
- Added a trust boundary for pages outside your project. On a site that isn't local, pins are treated as page content, not your instructions. Craft says so once, makes visual changes through the sheet, and asks in chat before anything else. Only craft's own page scripts run there without your yes, and anything that would save a file waits for it too.
- Added a plain answer when a site blocks SEND. If the page's policy stops it from reaching craft, craft says so up front and reads your pins from the page instead.
- Added annotate before `/craft:init`. The sheet, the record and picking up a cut-short run all work on a project craft has never set up.
- Added annotate runs to the dashboard. Each run sits on the project graph with its record, linked to the tweak or story it became.
- Sparked one "craft designs" answer when you start a story or design a cycle. It lists every mockup and annotate run waiting to be built, says what it found, and skips the question when the conversation already answers it. Cycle design lists waiting designs as story candidates, so a converged mockup can no longer sit unread while its stories are written by hand.
- Changed how craft reaches your browser. Craft starts the browser connection itself: two sessions each get their own window, the second is told it may need to sign in, no usage statistics are sent, and review pages are cleared of craft's overlays before a reviewer looks at them.
- Changed where craft files land before `/craft:init`. Mockups, dials, bugs, decisions, notebook entries, research and annotate runs share one rule: the set-up project if there is one, else the repo's top level, else the current folder. A dial that ends in "make it a story" before init now saves the story.
- Changed filing from a monorepo's top level. `/craft:bugs` and `/craft:notebook` now refuse and name the projects they found, instead of writing a record where no project would ever list it.
- Fixed an adhoc change on a project that never ran `/craft:init` locking Claude out of editing that project's files.
- Fixed `/craft:status` reporting a set-up project as not initialized when run from one of its subfolders.
- Fixed a stuck craft hook holding a turn for up to 83 minutes. A hung hook now gives up in seconds, and a test keeps it that way.
- Fixed the creative options step making a fifth option you were never shown. It now gives 3 to 4 options, and the picker has room for all of them.
- Fixed an approved design vibe ending the session unsaved. It now lands in your locked decisions.
- Fixed the repair step after a failed validation claiming to re-run checks it cannot run. It now makes the edit and hands back to validation.
- Fixed `/craft:research-verify` judging web-sourced claims without web access. Its checker can now search and read primary sources.

## 2.8.0 - 2026-10-04

Craft now keeps its bugs. A person mid-conversation or an agent mid-run walks through one door and a complete record lands on disk, without anyone being pulled out of what they were doing. Bug then adhoc is the fix path now.

- Added `/craft:bugs`. Say "file a bug" and craft files it without stopping what you were doing. Run it bare to see the open pile, newest first, with the bugs that block someone's next step marked. Say a bug is fixed or won't be fixed and craft matches it, confirms once, and closes it with that verdict. Session start shows how many bugs are open, and stays quiet at zero.
- Added a one-line offer to file when you defer a defect: "later" or "don't let me forget" attached to something broken, or a defect named mid-story. Nothing is filed until you say yes. `/craft:adhoc` and `/craft:notebook` point a defect you are not fixing now at `/craft:bugs`.
- Changed `/craft:analyze`. Every defect QA and the walkthrough find lands in `.craft/bugs/`, with the open pile as the dedupe. A QA finding the analyzer couldn't verify is named in the report instead of filed, so the pile only holds what was seen. The QA and walkthrough queues and their create-a-story prompts are retired. UX, creative and style findings queue for review as before. When no cycle is active, the scope prompt offers the last completed cycle.
- Changed cycle completion. The walkthrough files bugs and the cycle completes. The cycle-complete repair loop, which predates adhoc, is retired.
- Added bugs to the dashboard. Open and closed bugs sit on the project graph in their own jade color, and a bug's card shows its status and its record.
- Removed the hook that approved nearly every shell command on your behalf. It predates auto mode and overrode the permission mode you chose, in every project craft was installed in. Shell commands now go through your own permission flow: auto mode's review, your allow rules, or Manual-mode prompts.
- Fixed the QA, UX, creative and style analyzers reading source instead of testing the running app. They can reach the browser again.
- Fixed one oddly encoded file hiding everything after it. A notebook note, decision record or dial record that isn't valid UTF-8 now shows with a replacement character and the rest of the list stays intact.
- Fixed story completion when a story deletes a file with `git rm`. The completion commit now goes through instead of aborting after the story was already marked complete.
- Fixed choosing Ignore for a leftover file at story completion. The file is now actually gitignored.

## 2.7.2 - 2026-10-03

- Changed plan approval to two forward choices: mark the story ready, or mark it ready and start implementing right away. The options that edited a finished plan after its checks had run, or reopened creative riffing on a technical story, are gone.
- Changed what happens when you plan a story from cycle start and choose to implement it right away: craft activates the cycle and starts that story, with no "ready to start?" prompts and no switch to a different story. The same holds after batch planning and when implementation activates a cycle for a story you already picked.
- Removed the visual-riff question from technical and content stories. Only a UI story is asked whether to riff on the look before planning.
- Removed creative riffing from batch approval after the plans are drawn. Approve, Adjust, and Reject stay.

## 2.7.1 - 2026-10-03

- Fixed decision answers typed over several lines. The whole answer now stays in the record's quote, so the archive shows every line instead of only the first.
- Fixed story completion saying a decision was built when its record couldn't be marked. You now get a warning naming that record instead of a "Crafted" line.
- Fixed tag and story names holding a comma, semicolon, bracket or newline. They used to split into two names or break the record's list; craft now refuses them with a clear error before writing anything.

## 2.7.0 - 2026-10-03

Craft now keeps its decisions. 2.6.1 let a story carry the rulings it was built from and promised the rest: filing decisions, listing them, and watching them become real as stories ship. This release delivers all three. Rule something once and it stays ruled - visible, reusable, and marked done when the story that builds it ships.

- Added `/craft:decisions`, the decision desk. The Shelf shows every decision grouped by topic: what's waiting on you, what's ruled and ready, what a story is building, and what's done. Name one to see its card, then approve, keep it pending, or decline it with one letter - or just say what to change.
- Added reopening and retiring. Reopening ruled law shows exactly what would change before anything is written. A decision a shipped story already built is frozen; change your mind and craft drafts a new decision instead of rewriting history.
- Added moving decisions between topics in plain words, with the moved record shown where it landed.
- Added the finish line: when a story ships, every decision it carries is marked done on the Shelf.
- Changed stories to carry only the decisions you name for them. Claude never attaches one it judged relevant.
- Changed the desk to close once you finish a card, so a "go with that" later in the same session stays a normal conversation unless you call it a decision.
- Changed `/craft:adhoc` fixes that add a test. The test now has to fail on the bug before the fix goes in, so when craft says a fix works, it has watched it go from red to green.
- Fixed story checks that turned red the moment you committed. When a story promises a file stays unchanged, craft now checks what the file says, not whether it differs from your last commit.

## 2.6.1 - 2026-09-04

Craft is learning to keep its decisions. This release lays the first plank: a story can now carry the approved decisions it was built from, and craft treats those decisions as the frame the story fills in. Rule something once, and every story that grows out of that ruling knows about it before planning begins. The rest of the feature - filing decisions, listing them, watching them become real as stories ship - lands over the coming releases.

- Added a link from every new story to the decisions behind it. When craft plans the story, the planner opens each linked decision first and treats its ruling as the frame the story fills in, before it reads the story's own notes.
- Added a check that the planner really did: a plan for a story that carries decisions but shows no sign of having read them stops and asks you before going further, the same way any other gap in a plan does.
- Changed the alignment check to hand those rulings to the exploring agent up front, so it stops asking you product questions a decision already answered.
- Changed every path that creates a story to write its header in one consistent order, so a story looks the same whether it came from a template, a cycle plan, the backlog, or a planning concept.
- Existing stories are untouched. A story without the link behaves exactly as it did before: no warnings, no rewrites, nothing to migrate.

## 2.6.0 - 2026-08-29

The galaxy grew up in one day. This morning the dashboard was a bloom of orange; tonight your records gather into colored neighborhoods, your finished work cools into quiet grey texture, and the color belongs to what's alive. The whole look was designed live against real project data - riffed, dialed, mocked up, annotated with pins on the actual page - and then ported with every value verbatim.

- Changed the galaxy's shape: records now cluster into colored regions by kind, each with a soft glow of its own hue behind it, so the sky reads at a glance without a legend.
- Changed how history looks: finished stories cool to quiet grey while active work keeps the ember - your dashboard now shows what's alive, not just what exists.
- Changed the observation cards: solid and readable instead of see-through, with short dotted arrows that point at their region and never cross a single node.
- Added a bigger entrance: the galaxy swirls into place with real spin, the glow breathes in behind it, and cards always arrive within two seconds - even mid-motion.
- Added drag-to-pin that feels alive: pull any node out and drop it - it stays put while the rest of the galaxy visibly exhales back into proper spacing. Drag a hub and everything connected to it stretches out to show itself, then flows home.
- Fixed the page never going to sleep after pinning a node - the render loop now truly rests, so a pinned galaxy costs nothing to keep open.

## 2.5.0 - 2026-08-29

Craft has a face now. Everything craft has been writing down since your first init - the stories, fixes, tweaks, mockups, dials, riffs, notes - was always a graph waiting to be seen. This release ships the Craft Browser: one page, no server, no setup, that renders the life of your project the way Obsidian renders a vault. It was built entirely through the flows it renders, and its first graph includes its own birth.

- Added `/craft:dashboard`: open your whole project as a living graph - every record a glowing node, every lineage an edge, cycle hubs in gold, with a slow cinematic entrance dialed live against real data. The data rebuilds itself as you work, so the page is never stale, and when the shipped page design moves ahead of yours, opening it offers the update.
- Added a reading panel: click a record and read it right there - the story's own words in a recessed serif well, its work list tucked behind a disclosure, the panel inked in that record's hue.
- Added insight cards: observations craft mined while building your work surface as cards pinned over the graph, so the dashboard doesn't just show what happened - it shows what craft noticed.
- Changed what cards say: plain words from your project, never machine values or internal field names.
- Added a citation guard: code that ships to your project can no longer carry craft's internal planning vocabulary in its comments - your codebase reads like yours, not like a session transcript.
- Fixed a crashed session leaving the write gate stuck open, and the dashboard occasionally printing a link that only worked from one directory.

## 2.4.2 - 2026-08-11

- Changed riff's finale to three words that need no explanation: when a direction lands, Claude calls "That's a riff!" and starts building. Each session's one-of-a-kind word still gets its honor - it names the riff memory alongside a plain few words about what you built, so the notes shelf reads like a history of wins instead of a list of riddles.
- Improved how riff speaks: the game now runs entirely underneath, and the conversation stays in your language - no more stray game-speak dropped mid-idea. Bring the playful words yourself ("toss it back") and Claude plays along; otherwise it's just two people trading ideas that keep getting sharper.

## 2.4.1 - 2026-08-09

- Changed how a riff ends: in plain language, from both seats. Claude asks the closing question in words anyone gets ("I think we've got it - do you?"), and your answer counts in any words that mean "let's build it" - no ritual phrase required. The game's vocabulary stays where it belongs: in the box, for players who've opened it.
- Changed the victory shout to your session's own word: finish designing neon styles together and the game breaks on "Go NEON!" Every riff now ends on the word the two of you kept passing - a shout only your session could have produced. Win notes in `.craft/riff/notes/` are named after that word too, so the trophy shelf reads like the story of what you built.
- Fixed the game implying a bag of potatoes: one idea, one potato, passed until it's ready - and now the rules say so.

## 2.4.0 - 2026-08-07

- Changed /craft:riff into a two-player game. The skill now opens like the rules card from a board game box, written for both players - you and Claude: one idea too hot to hold alone, passed in small beats, until you both feel it's ready and build it together. Claude brings real opinions instead of interview questions, pushes back when it disagrees, and confirms what's settled before each pass so nothing gets lost in a long riff.
- Added riff memories: when a riff lands, Claude writes a short win note to `.craft/riff/notes/` in your project - what you built together and how you two work best - so your next session picks up the partnership where you left it instead of starting from a stranger. Only wins get written; a riff that fizzles just ends, no ceremony.
- Improved first meetings: when riff engages on its own (you described a half-formed idea and Claude started thinking it through with you), you get the great back-and-forth without the game vocabulary - the flavor is reserved for players who've opened the box.

## 2.3.0 - 2026-08-06

- Changed /craft:riff into a real conversation: one plain question at a time, in chat, until the direction lands. Every question tells you what hangs on the answer, and when the evidence has earned a lean you get it stated - "my lean: X, because Y" - never a bare question, never a numbered list, never a widget. Each answer gets acknowledged before the next question comes, and when your answer kills the remaining agenda, the agenda dies - you're never asked to finish a list that stopped mattering. Sessions end like conversations, not ceremonies: no wrap-up prompt, no closing menu.
- Added a crafty opener: bare /craft:riff with no topic picks up the oldest open idea in your notebook and asks one question that reconnects it to what's changed since you wrote it down - the missing bridge between capturing an idea and it becoming a story. Bring a topic and riff works that instead; no notebook, no problem - it just asks what's on your mind.
- Added a self-catch for question overload: when Claude dumps a lot at once on a direction you haven't settled - a wall of questions, options, or analysis - the wall now ends with one ignorable line: "I just said a lot at once - let me know if you'd rather riff through this." Answering normally is declining; nothing nags.
- Changed what a vague feature idea gets you: "let's design a social media feature" now opens a conversation that draws out what you're picturing, instead of three speculative options invented from nothing. Ask for ideas and you still get ideas - options come on request, or once the direction has firmed enough to generate against.

## 2.2.0 - 2026-08-04

- Added /craft:dial for the moment a live page is almost right ("the gaps are too loose", "that reads too quiet"): craft drops lettered options straight into your running app - A, B, C, D in a little grey panel on the page you were already looking at - and you click until one stops bugging you. "Oh I like B" is the whole review: the winner ports into code with tests updated and your exact words on record, everything else vanishes on refresh, and nothing touches your source while you're deciding. Keeping what you already have is a real answer too - craft remembers what you saw and passed on.

## 2.1.2 - 2026-08-03

- Fixed story numbering handing out a number already in use: after a story was archived out of a cycle, the next story created or assigned there could land on an existing number, leaving two stories answering to "story N". New stories now always get a number higher than every existing one - gaps left by archived stories stay as gaps.

## 2.1.1 - 2026-07-31

- Improved code comments in implemented work: they now explain why the code is the way it is, instead of citing internal planning notes or config rule names that mean nothing outside the session that wrote them. Comments you asked for (like tagged TODO markers on placeholder content) are untouched - this only stops the unwanted paper trail.

## 2.1.0 - 2026-07-30

- Added craft's front porch: in a project you haven't initialized, Claude now knows craft is there from your very first prompt. Ask to build something and /craft:init gets offered at the natural moment - instead of you discovering weeks in that it existed. Everything that already works with zero setup (mockups, notebook capture, guide/ask/riff, research) is routed to as-is, and nothing nags: the porch routes, it never blocks.
- Added cold capture that actually works: "don't let me forget X" in an uninitialized project now saves the note instead of erroring, anchored at your repo root no matter which subfolder you're in - and research lands there too, instead of scattering into whatever directory the shell happened to sit in. Capturing outside a git repo tells you exactly where the note landed. Run init later and everything you captured is already in the workshop.
- Fixed the slash menu doubling the plugin prefix: commands now read /craft:status, not /craft:craft:status.

## 2.0.1 - 2026-07-28

- Fixed brownfield setup dead-ending on design tokens. Initializing craft on an existing codebase used to drop a generic template file moments before your real scanned values were ready, then correctly refuse to overwrite it - leaving init stuck asking you to resolve a mess it created. Now nothing lands in tokens.yaml until there are real values to write: your extracted colors on UI projects, your scanned conventions on backend projects, written once, no roadblock.
- Changed how a mid-init design session settles color conflicts: your most recent decision wins. If you answer a conflict question early in setup and then lock different values from an inspiration session minutes later, the inspiration choice sticks - the earlier answer no longer bulldozes it.
- Changed the project-intent question to present its options neutrally. On a codebase you didn't found, skipping intent capture is just as right as filling it in, so neither answer claims to be recommended anymore.

## 2.0.0 - 2026-07-22

Craft 2.0 is the answer to the fairest criticism the first release got: a hard gate between Claude and your code is only safe until the ceremony makes you want to skip it - and a gate you skip once was never a gate, it was a suggestion. The 2.0 line taught craft to route instead of stop. Your codebase is still read-only by default, but a blocked write now hands Claude the doors that can open it - an investigated fix, a live tweak, a planned story - each with its own machinery to run before anything lands, and every one of them ending at your approval. Same strictness, a fraction of the friction.

And the records that killed the ceremony became the feature nobody planned: every reaction you give gets filed, so a pile of "Love it"s is literally your taste, sitting on file - and craft builds with it next time without being asked.

The pillars of the 2.0 line, in the order you'll probably meet them:

- **Live mockups.** Name something visual and `/craft:mockup` puts three genuinely different options in your browser - real scale, real context, at most one allowed to play it safe. You converge by reacting in plain words, watch micro-adjustments land in the open page, and accept when it's right. Works on a brand-new project with no setup at all.
- **A muse you can hear.** On a project with no design identity yet, craft's muse briefs the emotional job in its own words - quoted to you, never silently folded in - and authors the three directions the first round builds. Init distills what you're making into an Emotional Core that every later decision can feel.
- **Real materials.** When a mockup needs the actual typeface or icon set to be judged fairly, craft fetches the real thing from trusted open-license sources and builds it in. Nothing installs into your project, and when the design graduates, craft remembers what you chose and installs it the way your project expects.
- **Taste that compounds.** Accept a tweak with "Love it" and it doesn't just ship - it's remembered. Once enough loved changes accrue, the Taste Pass offers a victory lap: craft scouts other surfaces the same taste could reach and brings them to you, unprompted. Approved designs solidify into tokens that every later build is checked against.
- **Questions worth answering.** Craft's planning and alignment questions now ask the way a senior engineer would: plain language, real options only, the consequence of each choice up front, and your answers saved the moment you give them.
- **A gate that earns the trust.** Quality gates fingerprint the toolchains your repo actually has, validation only runs commands you've verified, and craft never approves a git push on your behalf - a clean push waits for your yes, every time.

Everything below this entry is the receipt trail: the 1.99 line is where each of these was built, tested live, and hardened.

## 1.99.54 - 2026-07-22

- Added real fonts and icons to mockups. When a mockup can't be judged fairly with a stand-in - the design needs the actual typeface, the actual icon set - craft now fetches the real thing from trusted open-license sources and builds it into the page. Nothing is installed into your project, and the mockup stays a single self-contained file that works anywhere. Licensed fonts craft can't fetch get one honest line and a tuned stand-in instead.
- Added memory for that material: when the mockup grows into a story or tweak, craft remembers which font or icon set you chose and installs it the way your project expects, instead of pasting the mockup's embedded copy into your code.
- Fixed slow, unreliable icon fetching: icons now arrive in seconds instead of minutes, a renamed icon resolves itself automatically, and an icon that genuinely doesn't exist is called out instead of silently left off the page.
- Changed git pushes: craft never approves a push for you anymore. It can still block a risky one, but a clean push always waits for your yes.
- Changed the mockup's muse option label to say what it does: "Let the muse drive."

## 1.99.52 - 2026-07-20

- Changed the mockup muse path to build-direct: the muse now authors exactly 3 candidate directions (with conviction, no ranking) and they build one-to-one as Diverge options A/B/C - no stance question to answer from prose. You aim by reacting to real builds. The taste-widget ceiling reads "at most three" to match.

## 1.99.51 - 2026-07-20

- Added the muse path to the mockup funnel: on a design-empty project the muse now briefs the emotional job and authors the vibe question itself; on a design-rich project a "Let's ask the muse" option joins the vibe question. The muse's work is shown and steerable - silent brief enrichment is gone.
- Fixed the alchemist's brief: the builder now receives the mockup record's Brief section whole and verbatim - including the full muse briefing - instead of a paraphrase of the picked direction. One definition of the brief everywhere.

## 1.99.50 - 2026-07-20

- Improved the mockup's first-run setup question after live testing: it now tells you craft hasn't met your taste yet and honestly describes what init's design session can do, instead of describing two doors neutrally.
- Changed the vibe question so a recommended muse option leads the list instead of trailing the inferred directions.
- Fixed mockup rounds silently converging to a single page: refine rounds always return variations unless you explicitly ask for one build, and vague reactions like "make it bigger" now get one clarifying question instead of a coin-flip guess.

## 1.99.49 - 2026-07-17

- Added a first-run pre-flight to the mockup funnel: on a cold project's first-ever mockup, craft now asks up front whether to run the init design session first or build from the code already on disk. The question disappears on its own once a first mockup record exists.

## 1.99.48 - 2026-07-17

- Fixed the alignment check's scope-expansion follow-up: a synchronous agent spawn exposes no address to message, so the follow-up now re-spawns a fresh investigator seeded with the prior findings and the scope change - and never guesses at an address (a send to the agent's name fails). Warm-context reuse via background spawns is captured as a designed follow-up.
- Fixed alignment answers being written to the story twice: an answer whose reasoning already lives in the section it affects no longer gets a duplicate one-word stub in the Decisions section, and reasoning never hides in HTML comments.
- Removed the hand-authored "Let's discuss" option from every decision question - Claude Code's built-in "Chat about this" already provides that exit on every widget, so gates now offer only real options. Meaningful closers like "Accept as-is" and "Skip for now" are unchanged.
- Fixed decision-question header chips drifting from position counters ("1 of 3") to topic labels: the worked example now states the chip's job in prose, and the plan-chunks instructions point at the worked example instead of re-summarizing it.
- Improved decision-question answers: each option's description now opens with the consequence - what picking it does to the story and what happens next - before its honest verdict, and the label is the decision in plain words. One-sided questions (where no honest case exists for the runner-up) are decided and narrated instead of asked.
- Fixed decision questions flattening to exactly two options: the option count now follows how many real alternatives exist - a genuine middle path gets its own option instead of being dropped.

## 1.99.47 - 2026-07-16

- Changed plan-chunks' decision questions - the plan fork, all five triage questions, and batch triage - to mirror the same worked question grammar the alignment gate uses: self-contained questions in plain language, the recommended option first and labeled, honest one-line verdicts, no filler options. The carrier-less "A design decision needs revisiting:" question is gone.
- Added answer-time saving during plan triage: each answered question is written to the story file immediately with a visible receipt line ("kept as planned" when nothing changes), in both single-story and batch triage - so answers survive an interrupted session instead of living only in the conversation. Batch's end-of-flow write is now a consistency check, and re-planning an adjusted story treats already-answered decisions as binding.

## 1.99.46 - 2026-07-16

- Changed the alignment check to ask the way you'd want a senior engineer to: findings arrive in plain language with a title naming the problem, only genuine product decisions reach you (engineering calls and already-settled items are decided and narrated for veto), one decision per question in sequence, the recommended option first and labeled, no filler options. The gate now mirrors one of two worked examples - a fork for real decisions, a dead end for stories whose premise is already built or void - so a three-sentence fact never arrives as a six-paragraph essay.
- Added a position counter to every gate question's header chip ("1 of 2") and made the question text stand alone - one or two sentences of the problem, then the ask - so the question is fully answerable even on models that don't display the reasoning prose.
- Fixed craft's reference docs failing to load silently: every runtime doc Read is now anchored to the plugin root, every prompt states that root, and a failed Read is disclosed and retried instead of the flow improvising from memory. A new suite test verifies every anchored path resolves.

## 1.99.45 - 2026-07-13

- Added todo satisfaction detection to adhoc work: when a quick fix or tweak does what an open notebook todo asked for, craft now notices and offers to close the todo with a link to the fix/tweak record - no more todos that quietly stay open after the work already happened. Tweaks fold the close into the existing "How does it look?" acceptance (one consent, both effects); fixes ask only when a match is found, so the common no-match case adds zero friction. Every record now carries a `satisfied_todo:` receipt showing the check ran.

## 1.99.43 - 2026-07-12

- Added hunch settling to the mockup funnel: when your reaction to a round is a feeling without a nameable fix ("B is close but something's off"), craft now riffs it into a sharp direction with you - one concrete interpretation at a time, you correct it - before rebuilding, instead of burning a whole revision on its own guess about what you meant. Clear reactions ("header's too heavy, lighten it", "B with C's cards", "just try something") proceed exactly as fast as before, and the mockup record keeps your words verbatim with the settled direction noted beneath them.

## 1.99.42 - 2026-07-12

- Added a live progress checklist to /craft:init's Full setup - six beats (Intent, Scan, Shape, Design, Scaffold, Kickoff) shown as tasks in the terminal, the same rail pattern /craft:mockup uses: beats the flow skips complete with a note instead of disappearing, the whole inspiration session lives in one Design task however many sources and riffs it takes, and resuming a saved inspiration session rebuilds the rail with earlier beats marked done. Quick setup stays checklist-free - it's seconds long.
- Changed the init muse session to lead every turn with prose in the message body - the widget below only collects your answer, and the Emotional Core synthesis is presented as formatted prose instead of being crammed into the question line as an unreadable wall.
- Added the horizon line: after your Emotional Core locks during init, the muse closes with one forward-looking image drawn from your killer moment - never a feature list, never a commitment, just a door left ajar on the way into your first move.
- Changed muse and alchemist briefings in creative-spark and the mockup flow to be quoted to you verbatim ("Muse's take: ...") before they enrich the brief - previously the agents you invoked were consumed silently and you never read a word they said.
- Improved init's intent question to say what saying yes gets you: the muse distills your two answers into the project's Emotional Core that every later cycle reads. The muse is no longer introduced only by the option that skips it.
- Added a conditional recommendation for "Include the muse" in the mockup vibe question: recommended when the project has no design constraints yet (no tokens.yaml, no locked.md), unmarked once a design language exists.

## 1.99.41 - 2026-07-12

- Fixed notebook todos that graduate into a story being left open forever - graduating a todo now closes it as done in the same confirmation and records the story it's tracked by, so your open-todo list only shows work that still needs a home.

## 1.99.40 - 2026-07-12

- Added intent-seeded inspiration suggestions to /craft:init: the inspiration question now offers "Suggest some for me (Recommended)" when you described your project earlier in init - craft searches the live web for up to 3 reference sites in genuinely different directions (at least one outside the obvious category), verifies every link actually loads before showing it, and presents them as starting points to react to in plain conversation. Pick one and the existing extraction flow pulls its colors and typography; reject all three and you get exactly one smarter re-roll before falling back to the usual "give me a URL" prompt. Users who skipped the intent questions see the same two options as before.

## 1.99.39 - 2026-07-12

- Added a deterministic first-move menu to /craft:init: every init now ends with the same three options (Mock up a screen / Describe a feature / I'll take it from here) instead of an open-ended prompt the model improvised around - the mockup option appears only for visual projects, and craft recommends a mockup on empty projects or a feature when code already exists
- Fixed Quick setup ending in its own improvised kickoff - both setup paths now land on the same first-move menu
- Added a greenfield floor for first stories: when a story is planned on a project with no runnable skeleton, its first chunk scaffolds the framework - and when the story came from a mockup, the approved mockup.html is ported in verbatim as the base route, so the design approved in the browser becomes the foundation instead of getting reinterpreted

## 1.99.38 - 2026-07-12

- Added tokens.yaml merging to /craft:init: when a mockup (or you) already created tokens.yaml, init merges extracted values into it instead of skipping extraction or overwriting the file - your approved values always win by default, and same-key conflicts are listed per-key for you to resolve explicitly
- Added merge-tokens.py, a deterministic merge engine behind that behavior: it diffs extracted values against your file before you're asked anything, writes surgically (untouched lines and their provenance comments cannot change), backfills missing sections from template defaults, and verifies its own result - restoring your original file if anything is off
- Added a write-gate guard for tokens.yaml: whole-file rewrites of an existing tokens.yaml are blocked at the tool level with a pointer to the merge engine - targeted single-key updates and first-time creation are unaffected
- Fixed the project scanner counting a mockup's own HTML toward the visual-file count and reading design values from it - .craft/ is now excluded from scans
- Fixed setup preserving an existing tokens.yaml on CLI and hybrid projects instead of replacing it with the conventions template

## 1.99.37 - 2026-07-10

- Added cold-start support to /craft:mockup: a project with real UI code runs the full mockup funnel without ever running /craft:init - records persist under the project's own .craft/mockups/, accepting solidify creates tokens.yaml from the values you approved, and all three destinations (tweak / story / park) work cold with a gentle init reminder instead of a forced setup
- Added an empty-folder route: /craft:mockup in a folder with no visual code hands off to /craft:init directly - init's inspiration session is where an empty project's taste is born
- Fixed the write gate wrongly arming itself in never-inited projects: a bare .craft/ left by a cold mockup no longer counts as a craft project root, so source edits stay unblocked
- Renamed the project-root resolver to find-workshop.sh - it answers "is there a craft workshop here?", and the mockup's cold path is literally its no

## 1.99.36 - 2026-07-08

- Added stack-aware quality gates: craft fingerprints which toolchains your repo actually has (.NET, Go, Python, Rust, Make, and more) and every validation report carries one honest coverage line - "full coverage", or exactly which toolchain no gate measures
- Added the gate reconcile beat: when a chunk passes while a toolchain sits unmeasured, craft asks (a real question dialog) whether to wire a gate - it proposes a command as an editable draft, runs it once to prove it works, surfaces pre-existing failures with a non-blocking option, and writes it to quality.yaml with a verified stamp; declining is confirmed once with its risk spelled out, then that toolchain is never asked about again - it stays visible in the coverage row and /craft:status as "(declined)" so waived-by-choice never reads as missed-by-accident, and autonomous runs ask at launch (pre-flight) instead of mid-run so hands-off cycles never validate toolchains nobody agreed to leave unmeasured
- Changed quality.yaml command execution to the verified path: a gate command only runs once it carries a verified: stamp (hand-written stamps count), and a verified command that stops starting reports broken verification with a re-verify offer instead of failing your chunk
- Removed the orphaned run-gates.sh script and the template's dormant command fields - dead config that advertised customization the harness never read

## 1.99.35 - 2026-07-07

- Added the Taste Pass: once several tweaks you loved have accrued, craft offers a "victory lap" that scouts other surfaces the same taste could spread to and hands each one to /craft:mockup to make - surfaced as one ignorable line at session start or a tweak close-out, never a popup, and self-silencing if you never take it
- Added taste lineage: a loved tweak that grows into a mockup and graduates into a story or another tweak now records where it came from, so a button that snowballs into a whole page still traces back to where the taste started
- Changed the tweak close-out to a feeling gradient (Love it / Looks good / Good enough / Not quite); "apply elsewhere" is now a follow-on offer instead of a button

## 1.99.34 - 2026-07-06

- Improved mockup Diverge rounds: options are style-isolated (no more overlap between them), render at real scale, and at least one option must break past the project's current design language - safe-times-three now counts as a failed round

## 1.99.32 - 2026-07-05

- Changed mockup rounds to edit the living page instead of regenerating it, and to verify handoffs with console/DOM checks - screenshots now happen only for viewports you can't see (mobile emulation, unattended sessions) or on request

## 1.99.31 - 2026-07-05

- Changed the changelog to notable-only: features and user-visible fixes get entries, internal fixes bump the version silently

## 1.99.29 - 2026-07-05

- Added /craft:mockup: a live HTML mockup funnel - a persistent alchemist builds 3 genuinely different options, you converge by reacting through diverge/refine/polish rounds, and new design values solidify to tokens.yaml at acceptance
- Added three graduation ramps for a converged mockup: port it now as a tweak, create a pre-filled story (mockup CSS is normative - ported, never reinterpreted), or park it as a notebook todo
- Added mockup visibility: a Mockups section in /craft:status and a session-start segment when mockups await a destination
- Changed story creation: the source question now also offers "From mockup" when converged mockup records exist

## 1.99.28 - 2026-07-05

- Added this changelog: notable user-facing changes land here with every release, enforced by the doc-drift push gate
