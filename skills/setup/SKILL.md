---
name: setup
description: Scaffold the se layout (scratchpad/, docs/architecture/, docs/decisions/, docs/plan/, thin CLAUDE.md) in a new project, or adopt se in an existing repo with a cleanup pass - worktree triage, CLAUDE.md migration, plan backfill, main baseline. Run once per repo.
disable-model-invocation: true
---

# Standard Project Layout

Every project is self-contained in its directory:

```
<project>/
├── CLAUDE.md              # thin shim: summary + pointers into docs/ (≤ 200 lines)
├── .claude/rules/         # area notes, each loaded only when its paths: match
├── scratchpad/            # gitignored agent sandbox
├── .se/knowledge/         # confirmed pitfalls and behaviours (git-ignored, made on first use)
├── docs/
│   ├── architecture/      # complete overview: data flow, control flow, mappings
│   │   └── glossary.md    # project vocabulary: term, meaning, avoid-list (created lazily)
│   ├── decisions/         # decision log, one file per decision
│   └── plan/              # implementation plans, exactly one per worktree
└── <source, tests, config...>
```

## What each piece is for

- **`CLAUDE.md`** — loaded whole at the start of every session, so it holds
  only what every session needs: a summary, pointers, ground rules. Claude
  Code warns past 200 lines; nothing else pushes back, which is how one se
  project's grew to 1,500.
- **`.claude/rules/<area>.md`** — knowledge needed only when working in one
  area (a service, the database, the UI). Claude Code loads a note when a file
  matching its `paths:` list is read or edited, and a note with no `paths:`
  loads in every session. Write the frontmatter in this one shape — the
  context-budget test trusts no other:

  ```markdown
  ---
  paths:
    - "src/db/**"
    - "migrations/**"
  ---
  ```
- **`scratchpad/`** — the sandbox for agents: intermediate files, throwaway
  scripts, captured baselines, analysis output, and generated artifact pages
  (`scratchpad/artifacts/` — where the `explainer` agent writes the HTML it
  publishes). Always gitignored, safe to delete wholesale. Use it instead of
  littering the source tree or `/tmp`.
- **`.se/knowledge/`** — the project's knowledge base: one small file per
  confirmed pitfall (what went wrong before in these files) or behaviour
  (what these files already promise, and the test that guards it). The
  `facts` script reads and writes it; nothing here is confirmed without the
  owner's word. It sits in the main checkout, shared by every worktree, and
  is git-ignored: `facts` makes the folder and its ignore entry on first
  use, so setup scaffolds nothing. Being ignored, it is missing from cloud
  sessions and other clones, and a full `git clean -x` deletes it.
- **`docs/architecture/`** — everything an agent or human needs for the
  *complete* project picture: data flow, control flow, module/architecture
  mappings, `dev-environment.md` (how to run dev/test envs, including
  per-worktree isolation knobs), and `worktree.json` (machine-readable
  worktree setup: `copy`/`symlink`/`postCreate`/`preDelete`/`baseline`/`backup`
  entries, each annotated with why it's there — the worktree skill creates
  and maintains it). If understanding the project requires reading source
  cold, this folder is incomplete.
- **`docs/architecture/guards.json`** — the fences this project switches on,
  read by the plugin's hooks. `confirm` lists the commands that touch a
  shared environment (deploy, migrate, seed), each with the `env` it
  touches: a match makes Claude Code ask the owner before the command runs.
  `placeholders` lists filler text that must not be committed, each a
  `pattern` with the `paths` it applies to. There is no file by default, and
  each check stays off until the project lists entries for it.
- **`docs/architecture/glossary.md`** — this project's vocabulary: one line
  per term, its meaning, and an `Avoid:` list of synonyms not to use.
  Project-specific terms only, never general programming concepts. Created
  lazily, not scaffolded up front: `/se:plan` and the `explainer` agent read
  it when it's present, and it gains a term the first time a fuzzy word gets
  settled. Example:

  ```markdown
  **Worktree**: a checkout of one feature branch under `.claude/worktrees/`.
  _Avoid_: branch folder, sandbox

  **Board**: the `se status` table of worktrees, sessions, and anomalies.
  _Avoid_: dashboard, report
  ```
- **`docs/decisions/`** — choices between real alternatives, one file each
  (template below), written when the decision is made. `se decisions <words>`
  finds them. Bug fixes, test results and build notes do not go here: one
  project that logged every fix reached 416 entries and 1.2 MB.
- **`docs/plan/`** — implementation plans only, one file per worktree, named
  after the branch (`docs/plan/feature-sync.md`). Nothing else lives here.
  Each PR's last commit files its finished plan into `docs/plan/archive/`
  (`pr` skill), so `docs/plan/` holds live plans only.

## Scaffolding steps

Be surgical: create what's missing, never reorganize existing docs or code
without asking.

1. Create the folders above; add `scratchpad/` to `.gitignore`. Git doesn't
   track empty dirs, so drop a one-line `README.md` in `docs/architecture/`
   and `docs/plan/` stating their purpose. Worktrees live inside the repo at
   `.claude/worktrees/`, so make sure it's ignored: if
   `git check-ignore -q .claude/worktrees` fails, append `.claude/worktrees/`
   to `.git/info/exclude`. If `.claude/` is ignored as a whole — by
   `.gitignore`, or by a global excludes file (`git check-ignore -v .claude`
   names the source) — make `.gitignore` say, in this order: `!/.claude/`,
   `.claude/*`, `!.claude/rules/`, `!.claude/settings.json` (replacing any
   `.claude/` line). Git cannot re-include a file under an ignored directory,
   so without the first line the area notes and the project settings would
   never be committed.
   Done when: the four directories exist, `git check-ignore -q scratchpad`
   and `git check-ignore -q .claude/worktrees` both succeed, and
   `git check-ignore -q .claude/rules/x.md` and
   `git check-ignore -q .claude/settings.json` both fail.
2. Start `docs/decisions/README.md` with the entry format:

   ```markdown
   # Decision log
   One file per decision: `<date>-<first words of the title>.md`, 40 lines at
   most. Find them with `se decisions <words>`. Write one only when the
   decision is hard to reverse, surprising to a future reader without the
   context, and the result of a real trade-off. Test results and build notes
   stay in the plan file; a bug fix stays in its commit and regression test.
   A decision that is overturned gets `**Replaced by:** <new file>` under its
   title and is kept.

   Each file:

   ## YYYY-MM-DD — <decision title>
   **Decision:** what was decided.
   **Why:** the driving constraint or goal.
   **Rejected:** alternatives considered and why they lost.
   ```

   Done when: `docs/decisions/README.md` exists with the rules and entry format
   above, ready for its first entry.

3. Write the `CLAUDE.md` thin shim (or trim an existing fat one — with the
   user's approval, moving its content into `docs/`):

   ```markdown
   # <Project name>

   <One-paragraph summary: what this project is and does.>

   ## Where things live
   - Architecture & complete overview: `docs/architecture/`
   - Project vocabulary (when present): `docs/architecture/glossary.md`
   - Decision log, one file each: `docs/decisions/` (`se decisions <words>`)
   - Implementation plans (one per worktree): `docs/plan/`
   - Agent sandbox (gitignored): `scratchpad/`
   - Dev environment & worktree isolation: `docs/architecture/dev-environment.md`

   ## Area notes, loaded on demand
   Each loads when a file matching its `paths:` is read or edited.
   - `.claude/rules/<area>.md` — <what it covers>

   ## Ground rules (agents: follow without being asked)
   This project runs on the `se` plugin workflow. Invoke these skills at the
   right moment — don't wait for the user to type them:
   - `se` (terminal) or `/se:status` when picking work back up — every
     worktree and the session to resume
   - `/se:worktree` when starting any feature or significant change
   - `/se:plan` before implementing anything non-trivial
   - `/se:test` whenever behavior changes or tests fail
   - `/se:debug` when something is broken, throwing, flaky, or slow (build
     the feedback loop before any theory)
   - `/se:review` before every commit; `/se:commit` to commit; `/se:pr` for PRs

   Also:
   - New features start in a worktree off main; never commit to main.
   - Record a choice between real alternatives in `docs/decisions/` when it is
     made; not bug fixes, test results or build notes.
   - Present plans, reviews, and explanations in plain English (the
     `explainer` agent publishes them as artifact pages).
   - Keep this file a thin shim under 200 lines — details belong in
     `docs/`, area knowledge in `.claude/rules/<area>.md`.
   ```

   Done when: `CLAUDE.md` at the project root matches the shim template,
   with every pointer resolving to a real file.

4. Put the context budget under the project's own tests, so CI catches the
   drift no reviewer is watching for. Copy
   `${CLAUDE_PLUGIN_ROOT}/skills/setup/templates/context-budget.test.mjs`
   next to the project's other tests and add it to the suite CI runs (it is
   plain `node --test`, no dependencies, Node ≥ 22.2). It fails when the
   root `CLAUDE.md` passes 200 lines or @-imports anything, when a rule note
   has no valid `paths:` or a glob matching no file, when the root does not
   list a rule note, and when a living doc (README, `CLAUDE.md`, rule notes,
   `docs/architecture/`) links to a path that does not exist. A project
   without Node writes the same checks in its own test runner.
   Done when: the project's suite runs the check and it passes — or fails
   only on a fat `CLAUDE.md`, which adoption step 4 slims.

5. Keep attribution out of cloud sessions. A Claude cloud session reads only
   the committed `.claude/settings.json`, and unless told otherwise it adds a
   `Claude-Session:` trailer to every commit. Merge
   `"attribution": {"commit": "", "pr": "", "sessionUrl": false}` into that
   file, keeping its other keys, and commit it. Step 1's `.gitignore` lines
   let it be committed.
   Done when: `git ls-files .claude/settings.json` lists it and its
   `attribution` holds those three values.

6. For an existing project, run the full adoption pass below instead of
   just scaffolding.
   Done when: the adoption pass (steps 1-7 below) has been run to
   completion, or the user has explicitly deferred it.

## Adopting an existing repo

Adoption is **audit, then act**: nothing destructive happens until the user
has seen the list and approved it. The order matters.

### 1. Audit — touch nothing yet

- Run `se` for the worktree and session picture; `git worktree list`,
  `git status`.
- Inventory: `"${CLAUDE_PLUGIN_ROOT}/scripts/se" context` for what loads at
  every session start (CLAUDE.md, imports, unscoped rule notes, the memory
  index) and what is over a limit; then CLAUDE.md content, what `docs/` already holds,
  `.gitignore`, and how dev/test actually runs (package.json scripts,
  Makefile, compose files).
- When the repo has a `docs/decisions.md`: its size and entry count, and every
  line in CLAUDE.md, `.claude/rules/` and `docs/` that orders an entry for
  each bug fix or routine change. Those lines are what makes a log unusable.
  Propose a rewording for each, and offer
  `"${CLAUDE_PLUGIN_ROOT}/scripts/se" decisions split`, best run when no open
  branch still adds to the file.
- Present the findings in three groups: worktrees to triage, layout gaps,
  CLAUDE.md state. Then call the Skill tool with "grill" to work through the
  decisions the audit raises (which worktrees to keep, where fat CLAUDE.md
  content should go) — rounds with recommended answers, not a wall of
  questions. Then act group by group, on approval.

Done when: the three groups have been presented and the grilling round has
settled the audit's open decisions.

### 2. Worktree triage — the cleanup

Propose exactly one verdict per existing worktree:

- **Tear down** — branch merged and tree clean → worktree skill, step 5.
- **Preserve, then tear down** — abandoned but dirty → WIP-commit or stash
  to its branch first; uncommitted work is never discarded.
- **Adopt** — still active → keep it, and backfill
  `docs/plan/<branch>.md` (goal, current state, remaining TODO derived
  from its diff) so the board tracks it from now on.
- **Ask** — detached HEAD or unclear purpose → the user decides.

Sibling-directory worktrees (`../<repo>-<feature>`) get the same triage as
ones under `.claude/worktrees/`. Never relocate a surviving worktree — the
`.claude/worktrees/` convention applies to *new* worktrees only.

Done when: every worktree from step 1's inventory has one of the four
verdicts, and torn-down worktrees are gone from `git worktree list`.

### 3. Scaffold the layout

Same pieces as a new project (`scratchpad/` + gitignore entry,
`docs/architecture/`, `docs/decisions/`, `docs/plan/`). If `docs/`
already has content, fold — don't duplicate: leave existing docs where they
are and index them from `docs/architecture/README.md`. Seed
the decision log with its first entry: adopting the se workflow, plus
every triage verdict from step 2.

Done when: the standard layout exists (folded with any pre-existing docs,
not duplicated) and the decision log has its first entry.

### 4. Slim the CLAUDE.md

A fat CLAUDE.md (over 200 lines) migrates. Each section goes to one home:
knowledge needed only when working in one area → `.claude/rules/<area>.md`
with a `paths:` list naming that area's files; the project-wide picture →
`docs/architecture/`; anything every session truly needs stays in the shim.
Then replace the file with the thin shim (template above), listing every
area note. Links copied into a rule note were written for the repo root —
rewrite them relative to `.claude/rules/`. Show the mapping — old section →
new file — and get approval before moving. Content is **moved, never
dropped**.

Done when: `CLAUDE.md` matches the thin shim template, every section of the
old fat file has a named new home, and the context-budget test passes.

### 5. Seed the machine-readable setup

- `docs/architecture/worktree.json` from what the repo shows: env files to
  `copy`, the install command for `postCreate`, services to stop in
  `preDelete`, local databases and other files made in a worktree that must
  outlive it in `backup` — annotate each entry with why it's there.
- `docs/architecture/dev-environment.md`: how to run dev and tests, and
  which hardcoded ports/DB paths must become env-configurable before
  worktrees can run in parallel — propose those as separate small changes.
- `docs/architecture/guards.json`, when the repo deploys anywhere shared.
  Ask the user which environments exist (dev, test, staging, prod) rather
  than guessing, then list every command that deploys to one, migrates its
  database or otherwise changes it as a `confirm` entry:

  ```json
  {
    "confirm": [
      {"match": "pnpm deploy:dev", "env": "dev", "why": "Deploys the worker testers use"},
      {"match": "wrangler deploy*--env production", "env": "prod"}
    ]
  }
  ```

  `match` is text from the command, `*` standing for anything in between,
  and it only counts as a whole word (`deploy:dev` is not `deploy:devel`).
  Look in `package.json` scripts, `Makefile` targets, CI workflow steps and
  wrapper scripts: an entry point left out is not guarded, and the guard
  sees only Bash commands. Add `placeholders` (a `pattern`, the `paths` it
  applies to, a `why`) only when the user names filler text that has slipped
  into a commit before; `paths` are existing folders or files, never globs.

Done when: `docs/architecture/worktree.json` and `dev-environment.md` both
exist and describe how this repo actually runs, not a generic template, and
every shared-environment command the user named is a `confirm` entry.

### 6. Baseline main

Run the test suite once on main; record results in
`scratchpad/baseline-main.md`. From adoption day forward those failures
belong to main — no feature inherits blame for them.

Done when: `scratchpad/baseline-main.md` exists with the recorded pass/fail
counts from the run on main.

### 7. Verify and land

Run `se` again: remaining anomalies should be only what the user chose to
keep. Then land the adoption like any other change — a feature branch
(e.g. `chore/adopt-se`) and a PR, never a direct commit to main. The
guardrails apply from day one, including to the adoption itself.

Done when: `se` shows no anomalies beyond what the user chose to keep, and
the adoption itself has landed as a merged PR from its own branch.

## Keeping it alive

Whenever structure, data flow, or dev-environment behavior changes, update
the affected `docs/architecture/` file or area note and, if pointers
changed, the `CLAUDE.md` shim — in the same change, not "later". The board's
`context:` line and `se context` show the start-up load as it drifts.
