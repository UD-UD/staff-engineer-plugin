<div align="center">

<img src="assets/banner.svg" alt="se — Staff Engineer: a Claude Code plugin" width="100%">

<br><br>

![version](https://img.shields.io/badge/version-0.9.0-1D6FA5)
![Claude Code](https://img.shields.io/badge/Claude%20Code-plugin-1C2733)
![skills](https://img.shields.io/badge/skills-14-8CC8F0)
![agents](https://img.shields.io/badge/agents-5-A78BD4)
![zero LLM CLI](https://img.shields.io/badge/se%20CLI-zero%20LLM-2C7A52)

**Plan before coding. Build in parallel waves. Review with fresh eyes.<br>
Ship through worktrees — main is never touched directly.**

</div>

---

## What is this?

`se` tunes Claude Code to work like a staff engineer. It bakes a complete
development workflow into five layers — always-on principles, on-demand
skills, delegated agents, deterministic git guardrails, and a token-free
status CLI — so every feature follows the same disciplined path from idea to
merged PR, and nothing (not even the AI's own habits) can shortcut it.

<img src="assets/layers.svg" alt="Five layers: principles (always on), skills (on demand), agents (delegated), hooks (deterministic), CLI (zero LLM)" width="100%">

| Layer | What it does |
|---|---|
| **Principles** | 10 rules injected into context at every session start, resume, and compaction: think before coding, simplicity first, surgical changes, goal-driven execution (every stage boundary waits for your approval), SOLID by default, tests are the holy grail, no agent authorship in commits, project organization, respected code, quiet execution |
| **Skills** | The workflow verbs, invoked as `/se:<name>` or auto-triggered when the moment matches |
| **Agents** | Parallel **Sonnet builders** implement independent plan steps; a read-only **staff-reviewer** hunts verified bugs with no memory of writing the code (when Amp is ready, Amp gives the first review instead); a read-only **inquisitor** assumes a plan or change is broken and tries to prove how; a plain-English **explainer** publishes plans and reviews as readable artifact pages; a read-only **peer** on Fable rules on a pull request that removes the test guarding a recorded behaviour |
| **Hooks** | Shell guardrails on every git command — they cannot be argued with |
| **CLI** | `se` — the deterministic workflow CLI: the status board plus `env` / `baseline` / `teardown` / `debt` / `cases`, all built from durable on-disk state; zero tokens, correct right after a reboot. Beside it, `facts`: the project's knowledge base, also zero tokens |

## Install

**Requirements:** macOS or Linux, `git`, and `python3` on PATH (both the git
guard and `se` parse JSON with it). `gh` only if you use `/se:pr`.

**Try it for one session:**

```bash
claude --plugin-dir /path/to/staff-engineer-plugin
```

**Install persistently** (the repo doubles as a one-plugin marketplace) — inside Claude Code:

```
/plugin marketplace add UD-UD/staff-engineer-plugin
/plugin install se@ujjal-plugins
```

`marketplace add` has to be able to reach the repo: use `owner/repo` for a
public GitHub repo, a full URL for other hosts, or a path to a local clone —
a private repo works only for someone whose `gh`/git credentials can read it.

### The `se` command in your terminal

A session-start hook puts the plugin's `scripts/` on PATH **inside Claude Code
sessions**. A plain terminal never sees that, and the status board is most
useful with no session running — so link it into a directory already on your
PATH:

```bash
ln -s /path/to/staff-engineer-plugin/scripts/se ~/.local/bin/se   # any PATH dir
rehash                                                            # zsh: refresh open shells
```

Point the link at a git clone and `git pull` keeps the command current. (An
`alias se=...` in your shell rc also works, but won't resolve inside scripts
or non-interactive shells.) Installed from GitHub via `/plugin install`
there's no local clone to point at — so the first session prints the exact
`ln -s` command for wherever the plugin actually landed.

`se` used to live in `bin/se`. A link made to that path breaks once you update;
re-point it with `ln -sf …/scripts/se ~/.local/bin/se`. (It moved because
claude.ai refuses a plugin with anything in `bin/`, and claude.ai is how a
plugin reaches cloud sessions.)

### Cloud sessions

A cloud session (Claude Code on the web) starts on a fresh Ubuntu machine with
none of your own `~/.claude`. A repo's `.claude/settings.json` does not install
plugins there: marketplace and plugin settings in a repo wait for the
workspace-trust prompt, which a cloud session never shows. Add the plugin to
your claude.ai account instead, once:

1. Open claude.ai/customize/plugins → **Add** → **Add marketplace**.
2. Enter `UD-UD/staff-engineer-plugin`.
3. Install `se`. Account plugins download at the start of every cloud session.

A `/plugin install` on your own machine does not add it to your account. In a
cloud session `/se:status` and a plain `se` both work; the terminal link above
is for your own machine only, so the PATH hint stays quiet in the cloud.

After editing the plugin: `claude plugin validate .` and `/reload-plugins`.

### Leaving your desk

When the machine goes off mid-feature, the work can carry on in a cloud
session and come back. A cloud session clones only what is **pushed** and
none of the conversation, so the branch's plan carries the work: a dated
Handoff note in it stands in for the conversation.

1. **`/se:handoff`** before you leave. It writes the note (done, next, open
   questions, anything that lived only in the chat), shows you the files and
   commit messages, and asks once. On your yes it commits and runs
   `se handoff --start`, which refuses until all of that is true, pushes, and
   starts the cloud session. The prompt tells the cloud to read the note
   first and to leave one back before it stops.
2. **Nothing to paste.** The session's link is kept with the branch (local
   git config, never pushed), and a second start is refused while it is kept,
   unless you add `--again`. When `se` cannot start the session, it prints
   the `claude --cloud` command and the claude.ai/code route for your phone,
   as plain `se handoff` does.
3. **While you are away,** a desk session that can read cloud sessions checks
   on it every 30 minutes and runs `se pickup` when it has finished. These
   checks stop when the Claude window closes.
4. **Back at the desk:** `se pickup` in the branch's worktree fast-forwards to
   the cloud's commits, also from a `claude/…` branch of the cloud's own, and
   prints its note. It refuses, moving nothing, when you have uncommitted work
   or both sides moved on. Two such branches are refused too; a fast-forward
   to `origin/<branch>` already made stands. Meanwhile the board marks the
   branch "handed to the cloud" and shows the link.

If SSH to github.com is refused, `se` tries once more over https. This is
for GitHub only and uses whatever credential the machine has saved.

Once per repo:
- Install the Claude GitHub App on the repo, or run `/web-setup`.
- Add se on claude.ai (above).
- Commit `"attribution": {"commit": "", "pr": "", "sessionUrl": false}` in
  `.claude/settings.json` (`/se:setup` does it). Without it, cloud commits
  carry a `Claude-Session:` trailer.
- In your claude.ai cloud environment's variables, set `GIT_AUTHOR_NAME`,
  `GIT_AUTHOR_EMAIL`, `GIT_COMMITTER_NAME` and `GIT_COMMITTER_EMAIL` to your
  own. The cloud machine otherwise commits as
  `Claude <noreply@anthropic.com>`. `se handoff` (in the cloud) and
  `se pickup` warn about any commit made that way.
- Protect the base branch on GitHub, because a cloud session may push to any
  branch.

If the machine stays on, Remote Control (`/remote-control`) is simpler: you
keep driving the same local session from your phone.

## Usage — one feature, start to finish

```mermaid
gitGraph
   commit id: "…"
   commit id: "baseline"
   branch worktree-rate-limit
   checkout worktree-rate-limit
   commit id: "plan + TODO"
   commit id: "wave 1: tests ∥ docs"
   commit id: "wave 2: middleware"
   commit id: "review fixes"
   checkout main
   merge worktree-rate-limit id: "PR merge"
```

1. **`/se:setup`** *(once per project)* — scaffolds the self-contained layout:
   `scratchpad/` (gitignored agent sandbox), `docs/architecture/` (complete
   project overview + `worktree.json` setup config), `docs/decisions/`
   (the decision log, one file per decision), `docs/plan/` (one plan per
   worktree), a thin `CLAUDE.md` shim that routes agents into all of it,
   `.claude/rules/<area>.md` notes that load only when their area is
   touched, and a context-budget test in the project's own suite so CI
   catches a `CLAUDE.md` that grows past 200 lines or a doc link that died.
2. **`/se:worktree`** — every feature starts here: worktree off fresh main,
   inside the repo at `.claude/worktrees/<name>` via Claude Code's native
   mechanism (`claude --worktree <name>`, or the `EnterWorktree` tool
   mid-session). Then two zero-token script runs: `se env` sets up the
   environment from `worktree.json` (copy env files, symlink heavy dirs,
   post-create hooks — **exclusive** ports/DBs so five worktrees run in
   parallel without fighting), and `se baseline` captures the test baseline
   before any code changes.
3. **`/se:plan`** — discuss first, write once. You give the objective; it
   does its homework (the code, past decisions, what `facts` has on record
   for the files), then asks you a short round of numbered questions, each
   with a recommended answer. Findings and the plan come in chat: 2–3
   approaches weighed, non-goals listed, nothing speculative. The plan is
   written once, when the discussion is concluded, and gets its
   plain-English page once, when it is ready for your approval. Approved
   plans land in `docs/plan/<branch>.md` ending in a **wave-grouped TODO
   checklist** that gates implementation, beside a **cases file**: a short
   list per step of the awkward cases that must hold. Decisions go to
   `docs/decisions/`.
4. **Build in waves** — each step of the current wave dispatches to its own
   **Sonnet builder** agent in parallel (disjoint file scopes, test-first,
   red → green). A `SubagentStart` hook hands every delegated agent a
   principles digest, and reports come back capped at ten lines. Each
   builder gets its step's cases and writes a failing test for every one
   before the code; `se cases` refuses to call a step done while a case has
   no test. The first time an agent reads or edits a file, a hook shows it
   what is on record for that file. The main session orchestrates: verifies each
   report, ticks the TODO, launches the next wave.
5. **`/se:review`** — Amp examines the diff when it is ready, otherwise the
   read-only staff-reviewer does, both with fresh eyes; only findings that survive verification get reported — one
   line each (`file:line` — defect — failure scenario — fix), ranked
   blocker / should-fix / consider. It also greps the living docs for
   anything the diff removes or renames, so a README never outlives the
   feature it describes. It is handed nothing from the knowledge base or the
   case lists, so it is not steered for or against the work.
6. **Mark the debt** — a deliberate shortcut or an approved SOLID exception
   leaves a `se-debt: <ceiling>, <upgrade trigger>` comment in the code;
   `se debt` greps them into a ledger and flags any with no trigger as rot
   risks.
7. **`/se:commit`** and **`/se:pr`** — atomic conventional commits (the diff
   is scanned for secrets and debug leftovers first) and a self-reviewed PR
   whose description leads with *why*. Its last commit files the branch's
   plan — and any other finished plan (`se plans`) — into
   `docs/plan/archive/`, so `docs/plan/` only ever holds live work. Before
   the PR, `se cases` and `facts check` must pass. A branch that removes the
   test guarding a recorded behaviour is stopped, and a fresh **peer** agent
   rules, with cited facts, whether the removal makes sense. What the review
   found is offered to you as pitfalls to confirm, so the next plan starts
   with them.
8. **`se teardown <name>`** — after the merge, one command: refuses if the
   branch isn't merged or anything is unsaved, runs the pre-delete hooks,
   then removes worktree and branch. No force flag exists. It then names the
   memory notes that still mention the branch, so none keeps saying "in
   flight" for work that shipped.

### Pause tonight, resume tomorrow

Sessions persist on disk per directory, so shutting down costs nothing. Next
morning, one deterministic command shows every worktree, its TODO progress,
and the exact command to resume each Claude Code session:

<img src="assets/se-board.svg" alt="The se status board: worktrees with git state, TODO progress, next step, last session, anomalies, and copy-paste resume commands" width="100%">

Copy a resume line — that worktree's session continues with its full context.
Inside a session, `/se:status` runs the same command and helps act on the
anomaly lines.

### The other four verbs

Status is only `se`'s default. The mechanical steps around a feature —
environment setup, baseline capture, safe teardown, the debt ledger — are
verbs of the same CLI. **Claude runs them itself at the right workflow
moments** (the worktree skill invokes `se env`, `se baseline`, and
`se teardown` directly); you can also run any of them from a plain terminal:

<img src="assets/se-verbs.svg" alt="The other four se verbs: se env copies files and runs post-create hooks, se baseline records PASS/FAIL, se teardown refuses a dirty worktree then removes it cleanly after merge, se debt lists debt markers" width="100%">

Three read-only checks sit beside them: `se context` (what every session
loads at start, against Claude Code's limits — the board shows a one-line
summary of it), `se plans` (finished plans waiting to be filed, and plan
drafts waiting to be built), and
`se consult` (whether Amp and Codex are ready, or switched off).

A fourth, `se deliverables`, covers what a plan promises besides code. A
checklist line that must produce a picture pack, a zip or a document names
it (`… → deliverable: handoff/pictures.zip`), and the verb reports each one
`ok`, `missing`, `empty`, `uncommitted` or `bad` (a path outside the repo,
or a link). It exits 1 when one is not `ok`, and `/se:pr` runs it before a
pull request. A folder is `ok` only when every file in it is committed,
files git ignores included, so name the file itself where you can.

A fifth, `se decisions`, keeps the decision log usable as it grows. Each
decision is its own file in `docs/decisions/`, so branches do not fight over
one document and an agent opens only what it needs:

- `se decisions <words>` lists the entries holding every word, title matches
  first, with the matching rejected idea. It also reads a single
  `docs/decisions.md`.
- `se decisions check` exits 1 when this branch adds an entry over 40 lines
  or one that is misnamed or misplaced. `/se:pr` runs it.
- `se decisions split` moves an existing `docs/decisions.md` into the folder.
  Every entry is read back and compared before the old file becomes a
  pointer. An entry replaced by a later one is marked, never deleted.

### The project board

`se` shows worktrees. `se board` shows the work, as cards in six columns.

```text
se board · staff-engineer · 6 epic(s) · 4 task(s)

IDEA (1)
  SE-008  ship                                 promote a merged change through each environment

PRIORITISED (3)
  SE-007  teach-se-what-dev-test-and           Teach se what dev, test and staging are
  SE-005  environments / env-scan              plan started. Not ready: no test plan, 2 steps without verify
  SE-004  quieter-status-view                  Show less for worktrees that are idle

ENGINEERING READY (1)
  SE-009  environments / agent-slices          3 waves, 7 steps, test plan, files listed

IN PROGRESS (1)
  SE-002  search-past-decisions                3 of 6 steps done
      SE-002.1  wave 1  done  2 of 2  Find the decision files
      SE-002.2  wave 2  in progress  1 of 2  Search them by word
      SE-002.3  wave 3  waiting  0 of 2  Show the matches

IN REVIEW (1)
  SE-010  release / cleanup-in-one-go          pull request 21

DONE (1)
  SE-011  release / teardown-gate
  and 8 earlier finished plans
```

You write an idea down, say when it is prioritised, and put the prioritised
ones in order. Every other column is worked out, and nobody sets a status.

```bash
se board add "Teach se what dev, test and staging are"   # a new idea
se board prioritise teach-se-what-dev-test-and            # Idea -> Prioritised
se board deprioritise teach-se-what-dev-test-and          # and back
se board rank SE-004 1       # to the top: "SE-004 is now 1 of 3 in Prioritised"
se board next                # the cards with a step waiting
se board card SE-002         # everything about one card
se board prefix SE           # the letters ids start with
```

**Ids.** Every card has a short id that is never used again. The letters are
the project's initials (`fancy-chat` gives `FC`) until you set your own.
`prioritise` and `deprioritise` take an id as well as a name, and a card's
name works wherever an id does. A cloud session reads the board but gives out
no new ids.

**Order.** The order of Prioritised is yours. A newly prioritised card goes to
the bottom, and a task you have not ranked stands where its epic stood.

**What is next.** `se board next` lists work already started first (in review,
in progress, engineering ready), then Prioritised in your order. Each line
gives the id, the column, the step and the name:

```text
SE-010  in review          review pull request 21; the merge is yours  (release / cleanup-in-one-go)
SE-002  in progress        carry on with wave 2  (search-past-decisions)
SE-009  engineering ready  build wave 1  (environments / agent-slices)
```

**One card.** `se board card SE-002` prints its column and why, the next step
and the words that start it (`work on SE-002`), the command that resumes its
last Claude session (`cd <worktree> && claude --resume <session id>`), the
idea's text, the waves and their steps, the plan's files and test plan, the
decisions, architecture docs and tests the work changed, and the pull request.
A finished card whose branch is gone is read from its filed plan and merged
pull request.

**Waves.** While a card is In progress, each `Wave N:` group in its plan's
`## TODO` shows under it with its own count. Nobody types them in. A wave
line may carry a short title after the colon (`Wave 2: Search them by word`);
the plan skill writes one, and the board shows it in place of "Wave 2".

**In a session.** Say "work on SE-002" and `/se:board` does the one step the
card's column calls for, through the skill that owns it, with every approval
gate kept. Planning starts from the idea's text. A follow-up found mid-work is
offered to the board as a new idea, added only on your yes. Plain `se` marks a
worktree that is a card with one dim line, `card SE-002 · <name>`.

An idea is an epic file, `.se/epics/<name>.md` in the main checkout (git
ignores the folder): a title and a paragraph of intent. Prioritising adds one
`Prioritised:` line to it. The idea stays one card all the way to Done: name
its worktree exactly after it (branch `worktree-<name>`). It is planned while
it sits in Prioritised. Once that branch exists, `prioritise` and
`deprioritise` refuse, because the plan decides the column.

An idea too big for one pull request can list tasks instead. Each task is then
a card with its own worktree of the same name.

```markdown
# Environments

Teach se what dev, test and staging are in each project.

## Tasks
- env-scan: read the pipelines of this repo
- agent-slices: give each agent the part it needs
```

The script checks these rules from the top and the first that fits wins:

| Column | A card lands here when |
|---|---|
| Done | its finished plan is filed on the base branch, its branch is merged, or its pull request is merged on GitHub |
| In review | it has an open pull request (without `gh`: the branch is pushed and every plan step is ticked) |
| In progress | its branch or worktree changes a file that is not a test, a plan or a decision record |
| Engineering ready | its plan has a filled `## Test plan`, a filled `## Files`, and `verify:` on every step |
| Prioritised | nothing above fits, and it is a task, an idea you prioritised or an idea with a worktree (a plan that is not ready says what is missing) |
| Idea | the idea has no task list and no worktree, and you have not prioritised it |

Engineering ready only reports. Nothing stops a builder from starting early.
A ready card says how many waves it has.

**One board for everything.** Any repository where `se` runs is added to
`~/.se/projects`, so `se board --all` prints every project on the machine and
`se board open` shows them on one local page:

<img src="assets/board-page.png" alt="The board page for a made-up shop project: six columns, Idea, Prioritised, Engineering ready, In progress, In review and Done. Each card shows its id and a line about where it stands; the card in progress shows its three waves with their step counts." width="100%">

- One server ever runs. It holds one port (7373, or `SE_BOARD_PORT`), and a
  second one cannot start.
- `se board open` opens a tab in your default browser only when none is open.
  Otherwise it says the board is already open and prints the address. Run it
  from five sessions and you still have one tab.
- Nothing opens by itself. Claude opens the board only when you ask
  (`/se:board`).
- On the page you can add an idea (the plus in the Idea column opens a box
  for its title and details), drag an idea between Idea and Prioritised (or
  use the button on its card), and sort Prioritised by dragging a card or with
  its up and down buttons. An idea dragged into Prioritised lands where you
  drop it. Nothing else can be changed there.
- Cards show their ids, and an In progress card shows its waves as small cards
  inside it, plus its session id with a button that copies the resume command.
  A card whose branch was handed to the cloud links to that session, on the
  machine that started it.
- Click a card's title for a side panel about that card. It is written to be
  read by you, not by a builder: the plan's `## In plain words` section shows
  as "What this does", each check of its test plan shows as one plain
  sentence, and its files show as names marked new or changed. Waves, files
  and decisions open and close. A plan written before this has no plain
  section, so its test plan sits in a closed row. You cannot edit from the
  panel or start a session from the page.
- The page never leaves your machine, and its server takes a change only from
  its own page.

`se board stop` ends the server, and `se board forget <name>` takes a project
off the board.

**Other machines and cloud sessions.** `.se/` is a plain ignored folder until
you run `se board sync` in a project. That saves the folder to a `se-board`
branch of the project's repository and pushes it; a cloud session or another
machine runs the same command and gets the same epics, ids and order. It never
forces a push. If two machines changed the same line it stops, keeps yours and pushes
nothing. The branch shows in the repository's branch list. The knowledge base
(`.se/knowledge/`, below) is left out of the sync and stays on this machine.

### One idea, from the board to a merge

The board, the plan, the case list and the knowledge base are one flow. You
decide at each line; `se` does the rest and waits for you at the next one.

| | You | What happens |
|---|---|---|
| 1 | Write the idea down: `se board add "Show where a parcel is"` | A card in **Idea**, with an id that is never used again. |
| 2 | `se board prioritise order-tracking`, and drag it to its place | **Prioritised**, in your order. |
| 3 | Say "work on SH-006" in a session | A worktree named after the card. The plan starts from the idea's text: homework first (the code, past decisions, what `facts` has on record for the files), then a short round of questions, then the plan in chat. |
| 4 | Approve the plan | The plan and its case list are written once. With a test plan, a file list and a check on every step, the card reads **Engineering ready**. |
| 5 | Say go, one wave at a time | Each builder gets its step's cases and writes a failing test for every one. A hook shows it what is on record for each file it opens. The card is **In progress** and shows its waves. |
| 6 | Read the review | A reviewer that was handed nothing from the case lists or the knowledge base. `se cases` and `facts check` must both pass. |
| 7 | Approve the pull request | **In review**. If the branch removed a test that guards a recorded behaviour, a peer agent rules on it first. What the review found is offered to you as pitfalls to confirm, so the next plan starts with them. |
| 8 | Merge, then `se teardown` | **Done**. The worktree and its branch are removed; nothing is forced. |

### What the project remembers

Two things make a builder's work come back with the awkward cases already
handled. The **case list** names them before the code is written. The
**knowledge base** carries them from one feature to the next.

The knowledge base is one small file per item in `.se/knowledge/`, a
git-ignored folder in the main checkout that every worktree shares:

```text
---
id: backup-entry-is-a-link
kind: pitfall
status: confirmed
about: ["scripts/se"]
guards: []
evidence: ["commit 8a2005f", "owner 2026-12-20"]
since: 2026-12-20
---
A backup entry can be a linked file. Copy what it points to.
```

A **pitfall** is something that went wrong before in those files. A
**behaviour** is something they already promise, with the test that guards
it. Three rules: no item without evidence; agents only propose and you
confirm; an item that stops being true is closed, never deleted.

| `facts` verb | What it does |
|---|---|
| `about <path or word>` | The confirmed items for a file, or holding a word |
| `list` | Every item, one line each |
| `add` | Writes a proposed item (a candidate); refuses one without evidence |
| `confirm <id>` / `close <id>` / `reopen <id>` | Your word, recorded |
| `guard <id>` | Points a behaviour at the test that guards it now; `--keep` leaves the guards that are still there in place |
| `check` | Exit 1 when the branch removed the test that guards a confirmed behaviour, or the base branch already lost it; a guard neither ever had is only listed |

Nothing from it loads at session start. Agents get an item when they plan a
change to its files and the first time they read or edit one of them, with
the edit tools or a shell command that names the file.

### The guardrails in action

<details>
<summary>Real <code>git-guard.sh</code> output — click to expand</summary>

<br>

Every one of these is a `PreToolUse` hook blocking the command before git
ever runs (captured from real hook executions):

```text
$ git commit -m "feat: x"                      # while on main
Blocked: direct commits to 'main' are not allowed — features start in a
worktree (see /se:worktree). If the user explicitly approved committing to
main, prefix the command with STAFF_ENGINEER_ALLOW_MAIN=1.

$ git commit -m "feat: x
  Co-Authored-By: Claude <noreply@anthropic.com>"
Blocked: no agent authorship in commits. Rewrite the commit message without
Co-Authored-By: Claude, Claude-Session, or 'Generated with Claude Code'
attribution — the user authors their own history.

$ git commit --no-verify -m "x"
Blocked: 'git commit --no-verify' bypasses commit hooks. Fix whatever the
hook is failing on instead of skipping it.

$ git push --force origin feature/x
Blocked: plain force-push can destroy remote history. Use 'git push
--force-with-lease' if a rewrite is truly needed, and never against a
shared branch.

$ git worktree remove --force .claude/worktrees/rate-limit
Blocked: 'git worktree remove --force' discards uncommitted work
unrecoverably. Check 'git status' in the worktree, save what matters, then
remove without --force.
```

Human co-author trailers, `--force-with-lease`, and normal commits all pass.

</details>

### Fences a project switches on

Two more checks stay off until a project lists entries for them in
`docs/architecture/guards.json` (`/se:setup` asks for them when it adopts a
repo):

```json
{
  "confirm": [
    {"match": "pnpm deploy:dev", "env": "dev", "why": "Deploys the worker testers use"},
    {"match": "wrangler deploy*--env production", "env": "prod"}
  ],
  "placeholders": [
    {"pattern": "x{6,}", "paths": ["src/"], "why": "Filler left in a screen"}
  ]
}
```

- **`confirm`: you are asked before a command touches a shared
  environment.** When a Bash command contains an entry's `match`, Claude
  Code shows its own permission prompt, auto mode included: `se: this
  command touches DEV. Matched "pnpm deploy:dev": Deploys the worker
  testers use. Run it?` You answer it; the agent cannot.
  `match` is text from the command, `*` stands for anything in between, and
  it only counts as a whole word, so `deploy:dev` is not `deploy:devel`.
  A worktree whose branch has no `guards.json` yet uses the main checkout's.
- **`placeholders`: filler text does not get committed.** `git commit` is
  refused when a line that is new since the last commit, in one of the
  entry's `paths`, matches its `pattern` (a regular expression, any letter
  case). Staged changes, unstaged changes and brand-new files are all read,
  so filler in a file you were not about to commit is named too. `paths`
  are folders or files as written, not globs, and one that does not exist
  is refused. The message names each file and line; text already in the
  last commit is left alone.

One more check needs no setup. In a Claude Code plugin's own repo,
`gh pr create` asks first when plugin files changed since the last `v*` tag
and `plugin.json` still carries that tag's version, because installed copies
update only when the version changes.

## Commands

| Command | What it does |
|---|---|
| `/se:setup` | Scaffold the standard layout + thin `CLAUDE.md` shim; adopts existing repos via a cleanup pass (worktree triage, CLAUDE.md migration, plan backfill, main baseline) |
| `/se:worktree` | Start a feature: worktree, isolated env, baseline, plan; safe teardown after merge |
| `/se:grill` | Interview the user in numbered rounds, each question with a recommended answer, until nothing about the design is left silently assumed; called by `plan` and `setup` |
| `/se:plan` | Objective, homework, a short grill round, then the plan in chat; written once when the discussion is concluded → `docs/plan/<branch>.md` with wave-grouped TODO and a cases file |
| `/se:check-sins` | Adversarial pass: the read-only inquisitor assumes a plan or branch change is broken and reports at most 5 cited sins (Mortal / Venial / Unconfessed), what held, and a verdict; offered by `plan` and `pr` |
| `/se:review` | Verified-findings-only review of the working diff plus a plan-conformance check (Amp when it is ready, else staff-reviewer) |
| `/se:test` | Testing discipline: regression-test-first, right level, never weaken a test, three named anti-patterns to avoid |
| `/se:debug` | Six-phase debugging loop: the stored target read first when the complaint is a mismatch, then a deterministic red command, minimise, 3–5 falsifiable hypotheses, one variable at a time, regression test, cleanup |
| `/se:commit` | Atomic conventional commits; secret/debug-tag scan; no attribution, no bypasses |
| `/se:pr` | Self-reviewed PR with why-focused description and risk callouts |
| `/se:status` | Runs `se` and helps act on its anomalies |
| `/se:board` | The project board: writes down an idea as an epic, breaks an epic into tasks, does a card's next step on "work on SE-002", and opens or reads the one board when you ask, never by itself |
| `/se:handoff` | Leaving your desk: writes the plan's Handoff note, asks once, then commits, pushes and starts the cloud session (`se handoff --start`); in the cloud, hands back with `se handoff` |
| `/se:retro` | User-invoked look-back at the session/branch; classifies each finding as mechanical (a guard rule, `se` verb, or test) or judgement (a principle or skill edit) |
| `se` *(terminal)* | The deterministic status board — works with or without Claude running. `se env` / `se baseline` / `se teardown <name> [<name> …]` run the worktree skill's mechanical steps (config-driven env setup, baseline capture, safe removal of one or several worktrees — no pull needed first, with a checked backup of the files `worktree.json` lists under `backup`); `se debt` ledgers `se-debt:` markers; `se context` measures what every session loads at start (CLAUDE.md, imports, unscoped rule notes, the memory index) against Claude Code's limits; `se plans` lists finished plans waiting to be filed and plan drafts waiting to be built; `se deliverables` checks that the files a plan promises are committed; `se decisions` finds past decisions, checks new ones and splits an old single-file log; `se handoff` / `se pickup` push a branch to a cloud session (`--start` starts it) and fast-forward its work back, refusing anything unsafe; `se consult` reports whether Amp and Codex are ready; `se board` shows cards in six computed columns (`next`, `card`, `rank`, `prefix`), for one project, for all (`--all`), or on one local page (`open`) — all zero LLM tokens |
| `se cases` *(terminal)* | Is every case in the branch's cases file named on a line the branch added to a test file? Exit 1 lists the ones that are not |
| `facts` *(terminal)* | The knowledge base: `about` · `list` · `add` · `confirm` · `close` · `reopen` · `guard` · `check` |

**Consulting Amp, an outside reviewer.** When Amp is installed and logged in,
`/se:review` gets its first review from Amp, asked to use its oracle, and
`/se:plan` and `/se:debug` offer a second opinion or a diagnosis from it.
`/se:pr` reviews through `/se:review` and offers only the sin check. Without
Amp, or when an Amp run fails, the Claude `staff-reviewer` agent reviews. The
sin check and the `peer` agent stay on Claude. `se consult` says whether Amp
and Codex are ready.

Amp works in a throwaway copy outside the repository, or in one that is kept
for a re-review or for Amp's window (both below). It holds the tracked
files, and for uncommitted work or a diagnosis also untracked files that are
not ignored; a plan or debugging note you consult on is added to it.
Git-ignored files, `.se/`, `.amp/` and the case lists are left out. What Amp
reads goes to Amp's servers as a private thread and uses Amp credits. A plugin
in the copy refuses edits and any command off a short read-only list. No model
is chosen or reported unless you name one.

**Re-reviews.** In the same Claude session, a second review of a branch goes on
in the Amp thread of the first: Amp says what is fixed and then reviews the
whole change again. A second opinion on the same plan does the same. Another
branch, another plan or another session starts a new thread, and so does a
diagnosis, every time. A thread that cannot be continued is replaced by a new
one, said in one line. Claude still passes nothing of an earlier review on; Amp
remembers only what was said in its own thread.

**Amp's own window.** With `SE_CONSULT_WINDOW` set to the path of a small
script, Amp works in its own window beside Claude Code: you watch the review
live and can type your own thoughts into it, and Amp can read the copy there
for as long as the window is open. When the window cannot be used, or is closed
half way, the run goes on without it. When you stop Amp in it, the run stops.
When Amp ends its turn while the oracle still works in the background, the run
waits for the oracle's report and takes the answer that follows it. When the
oracle ends and no report comes, the run fails and says so.
Without the setting Amp runs out of sight, as before. The script is yours,
because every terminal opens a window in its own way. It is called as

- `ask <thread> <folder> <line> <command...>`: show the thread, by running the
  command in the folder unless it is shown already, type the line and press
  Enter;
- `look <thread>`: exit 0 when it is shown and Amp is at work, 3 when Amp is
  waiting for input, anything else when it is not shown;
- `stop <thread>`: interrupt Amp.

`ask` and `stop` exit 0 when done. Two consults can run at once, each in its own
thread, so `ask` can come for a second thread while the first is at work. The
process that calls `ask` lives until its consult has the answer, which tells a
script whose window is still needed. One for the Rex terminal is
[`claude/amp-window.sh`](https://github.com/UD-UD/dotfilesv2/blob/master/claude/amp-window.sh)
in the author's dotfiles.

Kept copies are in `~/.se/consult`, readable by you only. One is deleted a week
after its last consult, or as soon as no thread and no window needs it. That
happens when the next consult starts.

Codex runs only when you ask for it by name, in a throwaway copy. Its
sandbox stops writes, not reads, so it can also read files outside the copy;
what it reads goes to OpenAI. The settings go in `env` in your user or project
settings:

```json
{ "env": { "SE_CONSULT": "off" } }
```

`SE_CONSULT=off` turns both off; `SE_CODEX=off` turns only Codex off.
`SE_CONSULT_WAIT` is the number of seconds a run may take, 900 by default.

## You know it is working when

- **`/se:setup`** — `docs/decisions/`, `docs/plan/`, and a thin `CLAUDE.md`
  shim exist in the repo root.
- **`/se:worktree`** — `.claude/worktrees/<name>` exists and
  `docs/architecture/worktree.json` has a fresh baseline entry.
- **`/se:grill`** — the round ends with the frontier empty: a shared
  understanding restated back, not a fresh open question.
- **`/se:plan`** — `docs/plan/<branch>.md` exists, ending in a
  wave-grouped TODO checklist (in `docs/plan/archive/` once its PR opened).
- **`/se:check-sins`** — the report ends on one line, `Verdict: DAMNED |
  PENANCE | ABSOLVED because <a specific finding>`, and every sin cites a
  `file:line` or plan line.
- **`/se:review`** — findings come back as `file:line` — defect — scenario
  — fix, ranked blocker / should-fix / consider.
- **`/se:test`** — a regression test is red before the fix and green after.
- **`/se:debug`** — a `[DEBUG-xxxx]` tag appears in logs while diagnosing,
  and `git grep -nE '\[DEBUG-[0-9a-fA-F]{4}\]'` returns nothing by the time
  you commit.
- **`/se:commit`** — `git log -1` shows a conventional commit with no
  `Co-Authored-By` trailer.
- **`/se:pr`** — the PR description opens with why, not a restated diff.
- **`/se:status`** — the board prints every worktree with its TODO progress
  and a copy-paste resume command.
- **`/se:retro`** — every mechanical finding in the output names a guard
  rule, `se` verb, or test — never a paragraph.

## The layout it gives your projects

```text
your-project/
├── CLAUDE.md              # thin shim: summary + pointers, kept up to date
├── .claude/worktrees/     # feature worktrees live inside the repo (ignored via info/exclude)
├── scratchpad/            # gitignored agent sandbox (baselines, artifacts, scripts)
├── docs/
│   ├── architecture/      # complete overview: data flow, control flow,
│   │                      # dev-environment.md, worktree.json (copy/symlink/postCreate/preDelete/baseline/backup)
│   │   └── glossary.md    # project vocabulary: term, meaning, Avoid: synonyms (created lazily)
│   ├── decisions/         # decision log, one file per decision
│   └── plan/              # one implementation plan per worktree
└── src/ …
```

## Repo layout

```text
staff-engineer-plugin/
├── .claude-plugin/          # plugin.json + marketplace.json
├── PRINCIPLES.md            # always-on principles (SessionStart hook cats this)
├── PRINCIPLES-SUBAGENT.md   # digest injected into every delegated agent
├── scripts/se               # workflow CLI: status · env · baseline · teardown · debt · context · plans · deliverables · cases · decisions · handoff · pickup · consult · board
├── scripts/facts            # knowledge base CLI: about · list · add · confirm · close · reopen · guard · check · hook
├── scripts/consult          # runs Amp or Codex in a copy, Amp in its own window if you like: review · plan · diagnose
├── scripts/consult-read-only.js  # the plugin placed in Amp's copy: no edits, read-only commands
├── skills/                  # setup · worktree · grill · plan · check-sins · review · test · debug · commit · pr · status · board · handoff · retro
├── board/                   # the one local board page: server.py (standard-library Python) · index.html · app.js · style.css
├── agents/                  # builder (sonnet) · staff-reviewer · inquisitor · explainer (sonnet) · peer (fable)
├── hooks/                   # SessionStart + SubagentStart injections, se-on-path.sh, PreToolUse → git-guard.sh · confirm-guard.sh · scratchpad-guard.sh · facts hook
├── tests/                   # 283-assertion suite for the guards, the manifest, and every se verb
├── .github/workflows/       # the same suite on Ubuntu 24.04, started by hand only; it is run locally
└── assets/                  # README art
```

## Tuning

- **Principles**: edit `PRINCIPLES.md` (main session) and
  `PRINCIPLES-SUBAGENT.md` (delegated agents) — injected verbatim, so keep
  them short; every word costs context.
- **Skills**: each `SKILL.md` body is plain instructions; the `description`
  frontmatter controls auto-invocation.
- **Guardrails**: extend `hooks/scripts/git-guard.sh` (exit `2` + stderr
  blocks the tool call).
- **Agents**: `model:` and `tools:` live in each agent's frontmatter —
  builders and the explainer run Sonnet; flip to Haiku for cheaper runs.
- **Tests**: `bash tests/run.sh` before a PR. The suite is run locally; CI
  does not run it by itself.
- **Color**: `SE_COLOR=auto|always|never` (default `auto`: color only on a
  tty); `NO_COLOR` is respected.

## Credits

Config-driven worktree setup (`worktree.json` sync + lifecycle hooks) is
adapted from [opencode-worktree](https://github.com/kdcokenny/opencode-worktree) (MIT).
The simplicity ladder, the debt-marker convention, and the review-output
style are adapted from [ponytail](https://github.com/DietrichGebert/ponytail) (MIT).

## Status & known limitations

First draft, evolving fast. What the guard, `se`, the knowledge base and the
board miss or cannot do is listed on its own page:
[Status and known limitations](docs/status-and-limitations.md).
