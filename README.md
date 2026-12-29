<div align="center">

<img src="assets/banner.svg" alt="se — Staff Engineer: a Claude Code plugin" width="100%">

<br><br>

![version](https://img.shields.io/badge/version-0.6.0-1D6FA5)
![Claude Code](https://img.shields.io/badge/Claude%20Code-plugin-1C2733)
![skills](https://img.shields.io/badge/skills-13-8CC8F0)
![agents](https://img.shields.io/badge/agents-5-A78BD4)
![zero LLM CLI](https://img.shields.io/badge/se%20CLI-zero%20LLM-2C7A52)
[![tests](https://img.shields.io/github/actions/workflow/status/UD-UD/staff-engineer-plugin/test.yml?branch=main&label=tests)](https://github.com/UD-UD/staff-engineer-plugin/actions/workflows/test.yml)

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
| **Agents** | Parallel **Sonnet builders** implement independent plan steps; a read-only **staff-reviewer** hunts verified bugs with no memory of writing the code; a read-only **inquisitor** assumes a plan or change is broken and tries to prove how; a plain-English **explainer** publishes plans and reviews as readable artifact pages; a read-only **peer** on Fable rules on a pull request that removes the test guarding a recorded behaviour |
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
   questions, anything that lived only in the chat), commits your open work
   once you have seen the messages, and runs `se handoff`, which refuses
   until all of that is true, then pushes.
2. **Start the cloud session.** Run the `claude --cloud "…"` line it prints
   in a terminal on this machine, or open claude.ai/code on your phone and
   pick the repo, the branch and the printed prompt. The prompt tells the
   cloud to read the note first and to leave one back before it stops.
3. **Back at the desk:** `se pickup` in the branch's worktree fast-forwards
   to the cloud's commits and prints its note. It refuses, moving nothing,
   when you have uncommitted work or both sides moved on. Meanwhile the
   board marks the branch "handed to the cloud".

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
5. **`/se:review`** — the read-only staff-reviewer examines the diff with
   fresh eyes; only findings that survive verification get reported — one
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
`se codex` (whether the Codex CLI is ready, or switched off).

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
| `/se:review` | Verified-findings-only review of the working diff plus a plan-conformance check (delegates to staff-reviewer) |
| `/se:test` | Testing discipline: regression-test-first, right level, never weaken a test, three named anti-patterns to avoid |
| `/se:debug` | Six-phase debugging loop: the stored target read first when the complaint is a mismatch, then a deterministic red command, minimise, 3–5 falsifiable hypotheses, one variable at a time, regression test, cleanup |
| `/se:commit` | Atomic conventional commits; secret/debug-tag scan; no attribution, no bypasses |
| `/se:pr` | Self-reviewed PR with why-focused description and risk callouts |
| `/se:status` | Runs `se` and helps act on its anomalies |
| `/se:handoff` | Leaving your desk: writes the plan's Handoff note, commits open work you have seen, runs `se handoff` to push and print the cloud route; in the cloud, hands back the same way |
| `/se:retro` | User-invoked look-back at the session/branch; classifies each finding as mechanical (a guard rule, `se` verb, or test) or judgement (a principle or skill edit) |
| `se` *(terminal)* | The deterministic status board — works with or without Claude running. `se env` / `se baseline` / `se teardown <name> [<name> …]` run the worktree skill's mechanical steps (config-driven env setup, baseline capture, safe removal of one or several worktrees — no pull needed first, with a checked backup of the files `worktree.json` lists under `backup`); `se debt` ledgers `se-debt:` markers; `se context` measures what every session loads at start (CLAUDE.md, imports, unscoped rule notes, the memory index) against Claude Code's limits; `se plans` lists finished plans waiting to be filed and plan drafts waiting to be built; `se deliverables` checks that the files a plan promises are committed; `se decisions` finds past decisions, checks new ones and splits an old single-file log; `se handoff` / `se pickup` push a branch to a cloud session and fast-forward its work back, refusing anything unsafe; `se codex` reports whether the Codex CLI is installed and logged in — all zero LLM tokens |
| `se cases` *(terminal)* | Is every case in the branch's cases file named on a line the branch added to a test file? Exit 1 lists the ones that are not |
| `facts` *(terminal)* | The knowledge base: `about` · `list` · `add` · `confirm` · `close` · `reopen` · `guard` · `check` |

**Optional Codex second opinion.** When the Codex CLI is installed and
logged in (`se codex` says `ready`), `/se:plan`, `/se:pr`, `/se:review` and
`/se:debug` each offer it in one line — a second model on the plan, on the
diff (uncommitted work or the current branch against its base), or on a
debug that has run out of hypotheses (read-only, redacted note). Each offer says Codex can also read any file in the repo. Without
Codex nothing changes and nothing is said. To turn every offer off, set
`SE_CODEX` to `off` in your user or project settings:

```json
{ "env": { "SE_CODEX": "off" } }
```

`se codex` then answers `codex: off` without looking, and no skill offers
it. Unset or `ask` is the default; any other value is refused, so a typo
never re-enables it. The Claude reviewers run either way.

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
├── scripts/se               # workflow CLI: status · env · baseline · teardown · debt · context · plans · deliverables · cases · decisions · handoff · pickup · codex
├── scripts/facts            # knowledge base CLI: about · list · add · confirm · close · reopen · guard · check · hook
├── skills/                  # setup · worktree · grill · plan · check-sins · review · test · debug · commit · pr · status · handoff · retro
├── agents/                  # builder (sonnet) · staff-reviewer · inquisitor · explainer (sonnet) · peer (fable)
├── hooks/                   # SessionStart + SubagentStart injections, se-on-path.sh, PreToolUse → git-guard.sh · confirm-guard.sh · scratchpad-guard.sh · facts hook
├── tests/                   # 283-assertion suite for the guards, the manifest, and every se verb
├── .github/workflows/       # the same suite on every push and PR (Ubuntu 24.04; on macOS, run it locally)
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
- **Tests**: `bash tests/run.sh` before a PR — the same 48 checks CI runs.
- **Color**: `SE_COLOR=auto|always|never` (default `auto`: color only on a
  tty); `NO_COLOR` is respected.

## Credits

Config-driven worktree setup (`worktree.json` sync + lifecycle hooks) is
adapted from [opencode-worktree](https://github.com/kdcokenny/opencode-worktree) (MIT).
The simplicity ladder, the debt-marker convention, and the review-output
style are adapted from [ponytail](https://github.com/DietrichGebert/ponytail) (MIT).

## Status & known limitations

First draft, evolving fast. Honest edges:

- git-guard regexes scan the whole command string, so a flag inside a quoted
  string can false-positive; `git commit -F file` messages aren't scanned.
- The guard and `se` need `python3` on PATH.
- The `confirm` prompt matches text in Bash commands. A deploy reached
  through a wrapper script or alias the project did not list is not caught,
  nor is one made through a tool other than Bash; a command that only
  mentions the text (`grep "pnpm deploy:dev" README.md`) prompts too. A
  `guards.json` that cannot be read switches the prompt off with a warning,
  and refuses commits until it is fixed. The file is read from the repo of
  the session's working directory, so a command that `cd`s into another
  repo first is judged by the wrong file.
- The `placeholders` check reads the working tree, as the debug-tag rule
  does. A file moved with plain `mv` reads as a new file until the move is
  staged, and the rule follows each branch's own `guards.json`.
- The main-branch rule resolves the branch from the session's working
  directory; a command that `cd`s elsewhere first can evade it.
- `se` can't see sessions started from a *subdirectory* of a worktree
  (different encoded path); `~/.claude/history.jsonl` is the fallback index.
- `se teardown` and the board's merged detection need a real merge commit —
  a squashed or fast-forwarded branch reads as unmerged and is refused; use
  manual `git worktree remove` + `git branch -d` for those.
- The knowledge base is git-ignored, so it is missing from cloud sessions
  and other clones, and a full `git clean -x` deletes it. Its only history
  is what each item's own file keeps.
- A knowledge folder that git tracks is never shown to agents: it came with
  the repository, so its items are not your word. Committing anything under
  `.se/`, or adding it as a submodule, therefore turns the hook off for that
  project. The
  `facts` commands still read such a folder when you run them yourself.
- One folder is shared by every worktree, so an item confirmed during
  unfinished work is seen by every branch at once.
- Reviewers are kept away from the knowledge base and the case lists by a
  hook that refuses the read, and refuses `facts` and `se cases`, plus an
  instruction. The hook sees only a shell command's text, so a broad
  command (`cat docs/plan/*.md`, a search of the whole repo) can still
  reach a case list, and so can a script that runs `facts` for them. A
  reviewer of se itself cannot run `facts` by hand; it runs the tests.
- `se cases` never counts a file under `docs/` or in a build service's own
  folder (`.github/`, `.gitlab/`, `.circleci/`, `.buildkite/`). Otherwise it
  takes a test file to be one with `test` or `spec` in its path
  (`tests/x.sh`, `x.test.ts`, `x_test.go`, `XTest.java`). A project that
  names its tests another way, or keeps them inside its source files, gets
  every case reported as untested.
- Every case is named in a test, and a reviewer reads the tests. What is
  kept from reviewers is the list as a checklist, not the tests themselves.
- "Discuss first, write once" is wording: no script can tell when a
  discussion has concluded.
- The `facts` hook runs on every read, edit, search and shell call and adds
  30 to 75 ms to each.
- Builder file-scope discipline is instruction-enforced, not mechanical.
- So are the stage gates (principle 4): a hook can't tell approval from
  silence, so they live in the principles and skills, not in a script.
