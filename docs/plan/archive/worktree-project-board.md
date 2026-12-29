# Project board: one board for every project and session

Approved by the owner on 2026-12-29 ("Build it using se workflow"). It replaces the 2026-12-20
draft (terminal only, one project) after the owner's message "There should be only one board
across multiple session and projects - I dont want 5 boards poping up for 5 sessions" and four
answers the same day.

The five points put to the owner with the plan were not answered one by one, so each stands at
the lean stated with it until the owner says otherwise: the reading of "hybrid" below; sync
built last and decided then; the board's own Chrome window when Chrome is installed; the column
rules inside `scripts/se`; one pull request.

Baseline before any change: `bash tests/run.sh` → `Total: pass=1004 fail=0`.

## In plain words

One board shows all your work, across every project, in a single browser tab that opens only
when you ask for it. You write ideas down and choose which are prioritised and in what order;
every other column follows the work by itself, so nobody sets a status. Each card has a short
id, shows the waves of its plan, and opens to show everything about that piece of work. In a
session you can say "work on SE-002" and se does the next step for that card, stopping for your
approval as before. We know it works when the automated checks pass, the page behaves in a real
browser, and you agree that each card sits in the right column.

## Problem

`se` shows worktrees, not work, and only for the repository it is run in. There is no place to
put an idea before it is a worktree, no view of an epic and its tasks, and nothing that shows
all of the owner's projects together. The owner wants Epics and Tasks in six stages (Idea,
Planned, Engineering ready, In progress, In review, Done) on **one** board: one page, one
window, shared by every session and every project on the machine.

Done means: with five sessions running in three projects, there is one board process and one
board window, and it shows the cards of all three projects.

Owner's answers (2026-12-29):
- Form: a local page in one window, like their Managers Board. The terminal prints the same data.
- Projects join automatically: any repository where `se` runs.
- Storage: "Hybrid of two - repo wise board linked to a common file".
- First version is read only.

Assumptions (each is a question if wrong):
- "Hybrid" means: every repository keeps its own board folder (`.se/`), and one common file in
  the home folder lists the repositories. The page reads the common file, then each folder.
- The board never opens by itself. It opens when the owner runs `se board open` or asks Claude
  for it. No hook opens it at session start.
- The common file belongs to one machine. A cloud session has no page; it gets the terminal view.
- A task is one worktree: task `x` is branch `worktree-x` (or `feature/x`), plan
  `docs/plan/<branch>.md`.
- A plan file in `docs/plan/` was approved by the owner (the plan skill saves it only after
  approval), so the board does not track approval.
- "Engineering ready" reports what is missing and blocks nothing (owner's choice, 2026-12-20).
- "Test file" means: under `tests/`, `test/` or `__tests__/`, or named `*.test.*`, `*.spec.*`,
  `test_*`, `*_test.*` (the unanswered question 4 of the old page; my lean taken).

Naming: `se` with no verb is already called "the board" in the README and tests. In this plan
that stays the **status view**; the new thing is the **project board**, verb `se board`.

## Approach

**Chosen: no stored status; a board folder per repository; one common file; one local page
server that every session shares.**

1. *Board folder per repository.* `.se/epics/<epic>.md` in the main checkout: a title, a
   paragraph of intent and, once planned, a `## Tasks` list (`- <task-name>: one line`). Nothing
   else is stored. `se` adds `.se/` to `.git/info/exclude` when it creates the folder, so no
   tracked file changes in any project.
2. *Columns are computed.* For each task the first rule that fits wins:

   | Column | Rule |
   |---|---|
   | Done | The base ref holds `docs/plan/archive/<branch>.md`, or the branch is merged (`is_branch_merged`) |
   | In review | An open pull request has this head branch (one `gh pr list` call per project). Without `gh` or network: the branch is pushed and its plan has no open items |
   | In progress | The branch changes a file that is neither a test file nor under `docs/plan/`. Uncommitted and untracked files in its worktree count, because in this workflow code is committed late |
   | Engineering ready | The branch's plan has a non-empty `## Test plan`, a non-empty `## Files` (or `## Files touched`), and `verify:` on every TODO item |
   | Planned | Listed under an epic's `## Tasks`, none of the above |
   | Idea | An epic with no `## Tasks` |

   A task whose plan fails the ready check stays in Planned with the reasons printed ("no test
   plan", "2 steps without verify"). A worktree no epic lists shows under "no epic". Done lists
   epic tasks, then one count line for older archived plans.
3. *The common file.* `~/.se/projects`: one main-checkout path per line. Any `se` run inside a
   repository adds that repository's main checkout if it is missing (five worktrees and five
   sessions are still one line). Paths that no longer exist are dropped the next time the file
   is written. `se board forget <name>` removes one. Not written in a cloud session
   (`CLAUDE_CODE_REMOTE=true`). The folder is `SE_HOME` when set, so the test suite never
   touches the real one.
4. *Terminal.* `se board` prints this project's six columns; `se board --all` prints every
   project in the common file; `se board --records` prints one tab-separated record per card
   (the form `se context` already uses between its Python and shell halves).
5. *The page.* One Python standard-library server, `board/server.py`, bound to the loopback
   address on one fixed port. `GET /` is one self-contained page; `GET /data` runs
   `se board --records` in every listed project and returns JSON; `GET /events` is a held-open
   stream the page keeps while it is open. Read only: no other method is served. Host header
   checked, no outside requests (the pattern of the owner's Managers Board server).
6. *One board, one window.* `se board open` is the only way the window opens, and it is safe to
   run any number of times from any session:
   - The port is the lock: a second server cannot bind, so there is never a second one.
   - `open` first asks `/ping`. No answer → start the server in the background (log in
     `~/.se/board.log`). An answer from something that is not the board → refuse and say what
     holds the port. An answer from an older plugin version → stop it and start this one.
   - `/ping` says whether a page holds `/events` right now. If one does, `open` prints "the
     board is already open" with the address and opens nothing. Otherwise it opens one window
     (its own Chrome window when Chrome is installed, else the default browser).
   - `se board stop` ends the server.
7. *Plan files that can be ready.* The plan skill's saved plan gains two required sections:
   `## Files` (each path, create or change, and why) and `## Test plan` (what proves each
   behaviour, at which level).
8. *Sync, last.* `se board sync` makes `.se/` a checkout of a `se-board` branch of the same
   repository (created empty on first use, or taken from `origin/se-board`), commits local
   changes, rebases on the remote and pushes. A cloud session runs the same verb. This is the
   one piece that creates something on GitHub; it is its own wave and can be left out.
9. *One skill.* `/se:board`: write down an idea, break an epic into tasks (through `grill` and
   `plan`), open or read the board. It opens the board only when asked.

**Alternatives considered**

- *A board per session or per project, each with its own page.* What the owner ruled out.
- *Terminal only* (the first draft). Rejected by the owner's answer: they want a window.
- *One claude.ai page that sessions republish.* Reachable from any device, but it refreshes
  only when a Claude session updates it, and that is an LLM doing a script's job.
- *No server: `se board open` writes a static HTML file and opens it.* Smallest build, but a
  file cannot refresh itself and cannot tell whether a window is already open, so every call
  opens another tab. That is the exact complaint.
- *A lock file with a process id instead of the port as the lock.* A stale file after a crash
  needs its own cleanup rules; a bound port is released by the system.
- *The page polls and the server remembers the last poll.* Browsers slow timers in background
  tabs to once a minute, so "is a window open" would lag by a minute or more after closing it.
  A held-open stream is exact within a couple of seconds.
- *One folder in the home directory holding every project's epics.* Simpler, but cloud sessions
  and other machines could never see or add ideas. The owner chose the hybrid.
- *A stored status per task.* Rejected on 2026-12-20: Backlog.md's open issues and the "tickets
  never marked done" complaints all come from it.
- *GitHub Issues as the store.* Rejected on 2026-12-20: network on every read, tied to GitHub.
- *Node for the server.* Python is already required by `se decisions` and `se env`; Node is not.

Past decisions checked (`se decisions board`, `tracker`): the 2026-09-21 entry put "an
issue-tracker abstraction" out of scope for that branch only. Nothing rejects this.

SOLID: one deliberate deviation to approve. The board's column rules go into `scripts/se`
(already 2,296 lines) beside the helpers they reuse (`is_branch_merged`, `plan_file_named`),
not into a new file, because those helpers cannot be loaded from outside the script. The server
and page are separate files with one job each. Splitting `scripts/se` is a separate follow-up.

## Files

| Path | Create / change | Why |
|---|---|---|
| `scripts/se` | change | `board` verb: view, `--all`, `--records`, `open`, `stop`, `forget`, `sync`; epic reader and column rules; writes the common file; leaves `.se` out of the worktree list; one pointer line on the status view when epics exist; usage text |
| `board/server.py` | create | The one server: page, data, events, ping. A pure `handle()` function so the rules are testable without a socket |
| `board/index.html`, `board/app.js`, `board/style.css` | create | The page: six columns, a chip per project, read time, which projects could not be read. Inline style and script, no outside requests |
| `tests/test-se-project-board.sh` | create | Fixture repos: one task per column, the ready reasons, no-epic worktrees, `gh` absent and faked, the common file, `--all`, `forget`, sync between two clones |
| `tests/test-se-board-page.sh` | create | The server on a spare port with a fake home: one process after two starts, one window after two opens, refusal on a foreign port holder, data from two projects, non-GET refused |
| `tests/run.sh` | change | Point `SE_HOME` at a throwaway folder for the whole suite |
| `skills/board/SKILL.md` | create | The judgment half: ideas, breaking an epic into tasks, when to open and sync |
| `skills/plan/SKILL.md` | change | Saved plans carry `## Files` (with why) and `## Test plan` |
| `skills/worktree/SKILL.md` | change | Name the worktree after the task so the board can match it |
| `skills/status/SKILL.md` | change | Point at `se board` for "what is planned / what is ready" |
| `README.md`, `CHANGELOG.md` | change | Describe the project board; keep "status board" for the old view |
| `docs/decisions/2026-12-29-*.md` | create (3) | No stored status; one board per machine through a common file and one server; board data on a side branch |
| `tests/test-manifest.sh` | change, if needed | Keep the manifest check true with one more skill and a new top-level folder |

## Test plan

Each check is one plain sentence; the line under it says how it is tested. All through the
command line or the page's server in throwaway fixture repos, expected values written as
literals, at integration level: there is no unit below the script.

- Every piece of work shows under the right heading, from Idea to Done.
  - how: one fixture task for each of the six columns, asserting the heading it prints under.
- A plan that is not complete says what is missing and does not show as ready to build.
  - how: a plan missing each required part prints that reason and stays in Prioritised.
- Work in review is found with GitHub's tool and without it.
  - how: a fake `gh` on PATH, and the local rule when `gh` is not on PATH.
- Finished work stays under Done after its branch is gone.
  - how: branch deleted, archived plan on base, still Done.
- Work that no idea lists still shows on the board.
  - how: a worktree no epic lists appears under "no epic".
- Every project where se has run is on the board once, and a deleted project drops off.
  - how: `se` run in the main checkout and in two of its worktrees leaves one line in the common
    file; a second repository adds a second; a deleted repository's line goes at the next write;
    `forget` removes one; nothing is written with `CLAUDE_CODE_REMOTE=true`.
- One project that cannot be read does not hide the others.
  - how: `se board --all` shows both fixture projects and names the one it cannot read.
- Starting the board twice leaves one board running.
  - how: start the server twice: one process, the second exits saying it is running.
- Opening the board twice leaves one tab.
  - how: a fake `open` on PATH logs its calls; with a client holding `/events`, `se board open`
    logs nothing and prints "already open"; after the client ends it opens again.
- When another program holds the board's port, se says so and opens nothing.
  - how: a different program on the port: `se board open` exits 1 and names the port.
- The page shows every project's cards, and only the board's own page can change anything.
  - how: `/data` holds both projects' cards; a wrong Host gets 403; a change from another
    Origin, or one that is not JSON, is refused.
- An idea can be added, and moved between Idea and Prioritised, from the terminal and the page.
  - how: `se board add`, `prioritise` and `deprioritise` change one epic file and the card's
    column; the same through `POST /add` and `POST /move`.
- Two machines that change different ideas both keep their changes, and nothing is lost when
  they change the same line.
  - how: sync between two clones; the same line edited twice stops with a message.
- The status view is not changed by the board's folder.
  - how: the status view does not list `.se` as a worktree.
- Every card has a short id that never changes, even when two sessions read at once.
  - how: ids after a move, a removed card, a stale lock, eight reads at once, a hand-edited file.
- An idea stays one card all the way from Idea to Done.
  - how: an idea whose worktree has a ready plan shows under Engineering ready as the same card.
- The order you give the Prioritised column is kept.
  - how: `se board rank` and `POST /rank`; a task takes its epic's place; a bad order file.
- A plan's waves show inside its card, each with its title and the right count.
  - how: plans with three waves, headings, bold lines, a missing title, prose that says "wave".
- Opening a card shows its idea, waves, checks, files, decisions, tests and pull request.
  - how: `se board card` on fixtures, and `GET /card` against a fake `se`.
- Asking what is next lists started work first, then Prioritised in your order.
  - how: `se board next` on a fixture with a card in each column.
- In a session, "work on" a card does the one step it needs and stops for your approval.
  - how: two real headless sessions in a sample project, reported as seen.
- The page reads well in a real browser, in light and in dark.
  - how: a headless browser against sample projects at 1440 by 900: drag, arrows, the panel.
- Everything passes on a Mac and on Linux.
  - how: the whole suite, on macOS (bash 3.2) and Ubuntu.

Proof by use (wave 6): the owner's ideas go in as epics here and in one more project; the board
is opened from two sessions and read against what is true.

## Non-goals

- No writing from the page: no add, edit, drag or mark-done. Read only (owner's answer).
- No stored status, no dependencies between tasks, no claiming, no sprints.
- No blocking: nothing refuses to start a builder on a task that is not ready.
- Nothing opens at session start, and nothing is added to `PRINCIPLES.md`.
- No page in cloud sessions; no sync of the common file between machines.
- No login item or launchd job: after a restart of the Mac, `se board open` starts it again.
- No TestBuilder agent and no triage agent (owner's decision, 2026-12-20).
- No split of `scripts/se` into several files.
- No version bump or release in this branch; that is its own step after the merge.

## Risks

- **A `se-board` branch appears in each project on GitHub** once `se board sync` is run there.
  Never asked for outright; it needs the owner's yes, or wave 5 is dropped.
- **A stale server after a plugin update.** Covered by the version in `/ping`; if that check is
  wrong, the page shows old rules until `se board stop`.
- **Sleep and wake.** After the Mac wakes, the page's stream may take a few seconds to
  reconnect; `se board open` in that gap opens a second window. Accepted, stated in the README.
- **`gh` cost.** One `gh pr list` per project per refresh. The server keeps each project's
  result for 60 seconds, so ten projects do not mean ten calls every refresh.
- **Common file fills with junk.** A test or a throwaway clone that runs `se` gets listed.
  Covered by `SE_HOME` in the suite, pruning of missing paths, and `forget`.
- **Linked worktree side effects.** `.se` shows in `git worktree list`; `se` filters it, other
  tools will list it. Only after `sync`.
- **Editing from a worktree session.** Claude's edit tools cannot write to the main checkout
  from inside a worktree session, so epics are edited from a session in the main checkout.
- **"Test file" is a guess.** Marked `se-debt` with the trigger "a project where this misfiles
  a task".
- **Engineering ready may invite boilerplate.** A filled heading is a weak signal. That is why
  it only reports.
- **Size.** About 600 new lines of shell and Python plus two test files, in one branch. Waves 1
  to 3 give a working board; waves 4 and 5 can become a second pull request if the owner wants
  the first one smaller.

## Steps

Wave 1 (parallel):
1. Epic reader, column rules, `se board` and `--records` for one project. → verify: the six
   column tests and the ready-reason tests are green; suite green.
2. Plan skill: `## Files` with why, `## Test plan`. → verify: the skill names both sections;
   this plan file passes the ready check.

Wave 2:
3. The common file: registration on every `se` run, `se board --all`, `forget`, pruning,
   `SE_HOME`. → verify: common-file tests green; the real `~/.se` is untouched by the suite.

Wave 3:
4. `board/server.py`, `board/page.html`, `se board open` and `stop`, the one-server and
   one-window rules. → verify: page tests green; the page is opened in a real browser with two
   fixture projects and shows their cards.

Wave 4 (parallel):
5. `/se:board` skill; worktree and status skill wording. → verify: manifest test green.
6. README, CHANGELOG, three decision files, pointer line on the status view. → verify:
   `se help` shows the verb; `se decisions check` passes; suite green.

Wave 5 (needs the owner's yes to the `se-board` branch):
7. `se board sync`, `.se` left out of the worktree list. → verify: sync tests green between
   two clones; status view unchanged by the new folder.

Wave 6:
8. Enter the owner's ideas as epics in this repository and one more; open the board from two
   sessions with the owner. → verify: one window; the owner agrees each card is in the right
   column, or the rule is corrected.
9. Staff review of the whole branch; fix findings. → verify: no open findings.

## Where the build differs from the plan above

Recorded 2026-12-29 after the staff review; the text above is the plan as approved.

- The page is three files (`index.html`, `app.js`, `style.css`) served separately, not one
  file with inline style and script: the content-security header then needs no inline
  exception.
- `SE_BOARD_PORT` moves the port, and `SE_BOARD_CACHE_SECONDS` shortens the server's cache.
  Both exist so the tests never use the real port or wait out the cache.
- `forget` keeps the project as a `!` line in the common file instead of removing it, or the
  next `se` run there would add it back.
- Sync tests are their own file, `tests/test-se-board-sync.sh`.
- The board opens as a tab in the default browser, not in a Chrome window of its own: the
  owner asked for a normal tab when they first opened it (2026-12-29).
- `se board open` and `se board --all` add the repository they are run in to the common file.
  They run before the repository is looked up, so the first `open` showed an empty board.
- The page got a calmer look at the owner's request: soft panels per column, one muted colour
  dot per stage, rounder cards.
- "Planned" is now "Prioritised", and the page is no longer read only (owner, 2026-12-29, on
  first use: "Rename Planned to prioritised and I should be able to move chips from idea to
  prioritised", then "Yes build it, and add the Add idea box"). This reverses two non-goals
  above. `se board add <text>` writes an idea, `se board prioritise <name>` and
  `deprioritise <name>` set the one stored status (a `Prioritised:` line in the epic file),
  and the page does the same through `POST /add` and `POST /move`. The server takes a change
  only from its own page (`Origin` check, JSON only, no preflight answered) and only for a
  project on its list. The owner then replaced the one-line Add idea box ("useless") with a
  plus in the Idea column that opens a dialog for a title and details, and the page's heading
  became "Board"; `se board add --details <text> -- <text>` carries the details. That last
  change was checked by tests and in a headless browser, after the staff review, not by it.
  The decision record was rewritten to match:
  `docs/decisions/2026-12-29-the-project-board-works-out-every-column-but.md`.
- The server keeps one read of all projects for 60 seconds, not one per project.
- Teardown's non-prompting fetch settings moved into a helper, `git_unprompted`, that sync
  shares; teardown's tests are unchanged and pass.
- A pull request merged on GitHub also reads as Done, and decision records do not count as
  code (review findings 1 and 2).
- Not verified here: Ubuntu (CI runs on the pull request), a real cloud session pushing
  `se-board`, and what a browser does to the page's stream when it discards a sleeping tab.

## Part two: se works from the board

Approved by the owner on 2026-12-29 ("2nd part is how does se leverage this board", "build part
2 here only", then, after a mock, "looks great" and "Yes build it end to end"). Part one made the
work show on the board. Part two makes `se` work from it.

**The owner's flow.** "Prioritis when we move to plan and once plan is ready we move to Eng
Ready - Now manytimes/ always a work would be done waves - each waves for a sub card in the main
card and they go into the In progress". So one card follows the work through every column:
planning happens in Prioritised, and a plan's waves show as sub-cards inside the card.

**What is built.**

- Short ids ("short ids like SE-002"): every card has one, kept in `.se/ids`, never reused. The
  letters are the project's initials, or the word in `.se/prefix` (`se board prefix <LETTERS>`).
- An idea with no task list is one card. A worktree named after it is that card, so the card
  moves through every column. An epic with a task list still gives one card per task.
- Rank ("the order of cards in the prioritise column the priority/rank"): `.se/order` lists ids
  from top to bottom, `se board rank <id> <position>` sets it, and the page sorts by drag or by
  the arrows on a card. A task with no rank of its own takes its epic's place.
- Waves: read from the plan's checklist, never typed in. `SE-002.2` is wave 2 of `SE-002`.
- `se board card <id>` prints everything about one card ("a sigle place to see all decisions we
  took, architecturecal docs , tests added etc"): column and why, the next step, the idea, the
  waves and their steps, the plan's files and test plan, the decisions, architecture docs and
  tests the work added, and the pull request. The page shows the same when a card is clicked.
- `se board next` lists the cards with a step waiting: work already started first, then
  Prioritised in rank order.
- Skills: "work on SE-002" in a session does the step the card's column calls for, with every
  approval gate kept; planning a card starts from the idea's text; a follow-up found mid-work
  is offered to the board as a new idea; the status view shows each worktree's card.
- The session on a card, asked for mid-build ("Once in progress - the card should have session
  id also so that we can resume"): a card whose worktree has a saved session carries its last
  session id. `se board card` prints the resume command, and an In progress card on the page
  shows the id with a button that copies the command.

**Where the build of part two differs.** An idea dragged from Idea into a place in Prioritised
lands at that place, so `/move` takes a place too. `se board add` numbers the idea at once, so
ids run in the order ideas were written down, and it refuses a name that a branch or a finished
plan already has. `prioritise` and `deprioritise` refuse once the idea has a branch.

**Asked for by the owner on first look at the card panel, 2026-12-29.** "The table in the side
car is broken , make the wave imformation collapsible and content should be in bulleted format",
"Decision taken format is wrong and illegible", and of a step's build note and check, "I dont
think it usefull for me". So the panel joins wrapped lines back into paragraphs, shows a plan's
table rows and list items as bullets, keeps waves and decisions closed until opened, and shows
only a step's own sentence. Then "Yes, show a short plain-English title for each wave": a wave
line may read `Wave 2: <title>`, the plan skill writes one, and the board shows it. Checked in a
headless browser on this branch's own card at 1440 by 900: the panel went from about 10,700px
to 3,500px and nothing scrolls sideways. Then, of the files and test plan text, "very codifiend
and not human": a plan may open with `## In plain words`, which the panel shows as "What this
does"; in such a plan each top-level item of the test plan is one plain check with the
builder's how-to in an indented item under it, and the panel shows only the plain checks; files
show as names with new or changed in one closed row. An older plan keeps its test plan text in
a closed row. This plan's own summary and test plan were rewritten that way.

**Stored by hand now:** ids, which ideas are prioritised, and their order. Every other column
is still worked out.

**Not built:** starting a session from the page, editing from the card panel, blocking a build
of a card that is not ready.

**Files.** `scripts/se` (change: ids, rank, waves, `card`, `next`, `prefix`, status view),
`board/server.py` (change: ids and waves in the data, `/card`, `/rank`), `board/app.js`,
`board/index.html`, `board/style.css` (change: ids, sorting, sub-cards, the card panel),
`tests/test-se-board-cards.sh` (create), `tests/test-se-project-board.sh` and
`tests/test-se-board-page.sh` (change), `skills/board`, `plan`, `worktree`, `review`, `pr`,
`status`, `handoff` (change), `README.md`, `CHANGELOG.md`, one decision file (create).

**Test plan.** Script tests with fixture repositories for ids (stable after a move, never
reused, safe when two runs assign at once), the idea card following its worktree, rank, waves,
`card` and `next`. Server tests against a fake `se` for `/card` and `/rank`. The page in a
headless browser with sample projects. The skill steps tried once in a real headless Claude
session, reported as seen.

## TODO

Wave 1 (parallel): The board in the terminal
- [x] 1. (built 2026-12-29, suite 1004 → 1053; beyond the spec: a plan read from a branch tip also looks in `docs/plan/archive/`, `verify:` may sit on a wrapped line under its step, a linked worktree on the base branch is not a card) `se board` prints one project's six columns from its epic files, plans, branches and pull requests, and `se board --records` prints one tab-separated record per card → verify: a fixture task lands under each of the six headings, each "not ready" reason prints, a worktree no epic lists shows under "no epic", Done survives a deleted branch; suite green
- [x] 2. The plan skill requires `## Files` (with why) and `## Test plan` in a saved plan → verify: the skill names both sections and says what each holds; manifest test green

Wave 2: One list of every project
- [x] 3. (built 2026-12-29, suite 1158 with the server tests; a forgotten project stays in the file as a `!` line so it is not added again) One common file lists every repository where `se` ran; `se board --all` prints them all; `se board forget <name>` removes one → verify: main checkout plus two worktrees leave one line, a second repository adds a second, a deleted repository's line goes at the next write, nothing is written in a cloud session, the suite leaves the real `~/.se` untouched

Wave 3: One page, one server, one tab
- [x] 4. (built 2026-12-29, suite 1216; the page was loaded in a headless browser with sample data: six equal columns, chips filter, light and dark contrast above 6:1, no console errors; an `opening` lock folder covers two sessions opening at the same moment) One local read-only page shows every listed project; `se board open` starts at most one server and opens at most one window; `se board stop` ends it → verify: two starts leave one process, an open page means `open` opens nothing and says so, a foreign program on the port is refused, non-GET gets 405, wrong Host gets 403; the page shows two fixture projects in a real browser

Wave 4 (parallel): The board skill and the docs
- [x] 5. `/se:board` skill, and the worktree and status skills point at the board → verify: manifest test green; the skill opens the board only when asked
- [x] 6. README, CHANGELOG, three decision files, one pointer line on the status view when epics exist → verify: `se help` shows the verb, `se decisions check` passes, suite green

Wave 5 (needs the owner's yes to a `se-board` branch on GitHub): Sharing the board across machines
- [x] 7. (built 2026-12-29, suite 1314; the owner's "Complete all waves" covered building it, no real repository has been synced; beyond the spec: the sync commit skips the project's commit hooks, and sync refuses a tracked `.se/`, a symlink, or a `.se` checkout not on `se-board`) `se board sync` keeps `.se/` on a `se-board` branch and the status view leaves `.se` out of its worktree list → verify: two clones editing different epics both land, the same line edited twice stops with nothing lost, status view unchanged by the folder

Wave 6: Tried with real ideas, then reviewed
- [ ] 8. (started 2026-12-29: the owner opened the board in this project; that first use led to item 10) The owner's ideas entered as epics here and in one more project; the board opened from two sessions with the owner → verify: one tab; the owner agrees each card's column, or the rule is corrected
- [x] 9. (2026-12-29: one staff review, no blockers, four should-fix and two consider findings, all fixed with tests, suite 1338; the fixes were checked by the suite and by hand, not by a second review) Staff review of the whole branch, findings fixed → verify: no open findings

Wave 7 (asked for by the owner on first use, 2026-12-29): Add ideas and prioritise them by hand
- [x] 10. (built 2026-12-29, suite 1443 after one staff review of this slice: no blockers, the write path held against cross-site posts, rebinding, path traversal and argument injection; four should-fix and three consider findings all fixed with tests, and the fixes themselves were not reviewed again. The page was driven in a headless browser against two sample projects: the button and a drag both moved an idea and wrote the line, a drop on a worked-out column was refused, an added idea became a file in the chosen project, a repeated idea was refused in words. Found on the way: `open` did not add the project it ran in, and bash 3.2 brace-expands JSON written inside `"$( )"`, which made a test pass for the wrong reason until it was rewritten) "Planned" is "Prioritised"; the board opens as a browser tab; the page looks calmer; an idea can be added, and moved between Idea and Prioritised, from the terminal and from the page → verify: `se board add`, `prioritise` and `deprioritise` change one epic file and the card's column; the server takes a change only from its own page and only for a listed project; suite green

Wave 8 (part two): Card ids, and one card per idea
- [x] 11. (built 2026-12-29; `se board add` numbers the idea at once, so ids run in the order ideas were written; an ids file with no final newline and a stale lock are both covered by tests) Every card has a short id that never changes, and an idea with no task list is one card that follows its worktree through every column → verify: an id survives a move and a rename of nothing else, two runs at once give no duplicate, `.se/prefix` sets the letters; an idea whose worktree has a ready plan shows under Engineering ready as the same card; suite green

Wave 9: Ranking, waves and the card view
- [x] 12. (built 2026-12-29; a wave header is a line that reads `Wave <n>` and then ends, or goes on with `:`, ` (` or `**`, so prose starting "wave 2" opens nothing; `Wave 0` is a wave; a failed write of the order says so) `se board rank`, waves read from the plan, `se board card <id>` and `se board next` → verify: rank reorders Prioritised and survives in `.se/order`, a task takes its epic's place, a plan with three waves gives three sub-cards with the right counts, `card` prints the idea, waves, files, test plan, decisions, docs, tests and pull request of a fixture, `next` lists started work first then Prioritised by rank; suite green

Wave 10: The page works from cards
- [x] 13. (built 2026-12-29, server tests 185 → 235. Driven in a headless browser against two sample projects on a spare port: the arrows and a drag both reordered Prioritised and wrote `.se/order`, an idea dropped into Prioritised landed where it was dropped, a worked-out card would not drag, the panel showed waves with ticks, files, test plan, a decision and a test, Escape closed it, the session line copied the resume command, light and dark contrast above 5:1, no console errors) The page shows ids, sorts Prioritised by drag or arrows, shows waves inside an In progress card and opens a panel with everything about a card → verify: server tests for `/card` and `/rank` (own page only, listed project only), and a headless browser run against sample projects

Wave 11: Skills work from the board
- [x] 14. (built 2026-12-29. Two real headless sessions in a sample project. Told "work on G-002", the first loaded the board skill, started a worktree named after the card, planned from the idea's text and stopped for plan approval; it could not run `se board card` because a headless run has nobody to approve the command, and read `.se/` instead. The second, allowed that one command, ran `se board next` and `se board card G-002`, saw the card already had a worktree elsewhere, and gave the resume command instead of working from the wrong checkout) The status view shows each worktree's card, and the board, plan, worktree, review, pr, status and handoff skills use the board → verify: status test green; manifest test green; one real headless session told to work on a card, reported as seen

Wave 12: Docs and review
- [x] 15. (2026-12-29: one staff review given only the change and this plan: no blockers, five should-fix and three consider findings. All five and two of the three fixed with tests first, suite 1692; the fixes were checked by the suite, not by a second review. Left as it is: the server still accepts an older record with no `by` field. Known limit kept: two desks numbering before a sync can clash) README, CHANGELOG, decision record, staff review of part two with findings fixed → verify: `se decisions check` passes, suite green, no open findings
