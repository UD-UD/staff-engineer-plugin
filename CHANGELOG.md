# Changelog

All notable changes to this project are documented in this file, in
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) style. Newest
release first.

## [Unreleased]

## [0.9.1] - 2027-01-02

### Fixed

- A consult in Amp's window no longer comes back with "waiting for the oracle".
  Amp can send its oracle off to work in the background and end its turn; the
  run now waits for the oracle's report and takes the answer after it. When no
  report comes, the run fails and says so.
- The skills say that Claude Code adds `[exited with code 0]` below the
  answer's path in the output file of a background run, so that it is not taken
  for the path.

## [0.9.0] - 2027-01-01

### Added

- Amp can work in its own window beside Claude Code: set `SE_CONSULT_WINDOW` to
  a script that shows it. You watch the review live, can type into it, and Amp
  can read the code there afterwards. Two consults at once each get a window.
  Without the setting, or when the window cannot be used, Amp runs out of sight
  as before.
- `consult plan --name <plan name>` says which plan is being judged.

### Changed

- A second review of a branch in the same Claude session goes on in the Amp
  thread of the first, and so does a second opinion on the same plan. Amp says
  what is fixed and then looks at the whole again. Another branch, plan or
  session, and every diagnosis, starts a new thread.
- For that the copy Amp works in is kept in `~/.se/consult`, until a week after
  its last use. It was thrown away after each run before, and still is when
  there is no session to go on in.
- When you stop Amp in its window, `/se:review` asks before the Claude reviewer
  takes over.

## [0.8.0] - 2026-12-31

### Added

- `se handoff --start` pushes and then starts the cloud session itself,
  waiting at most `SE_CLOUD_WAIT` seconds (default 60) for its address. The
  link is kept with the branch, and a second start is refused while it is
  kept, unless given `--again`. When the session cannot be started, the
  command and the phone route are printed as before. Plain `se handoff` still
  only prints the command, and `--start` is refused in a cloud session.
- The status board's "handed to the cloud" line shows the session's link.
- A project board card whose branch was handed to the cloud shows the
  session's link, in `se board` and on the board page.
- When Amp is installed and logged in, `/se:review` gets its first review from
  Amp, working in a throwaway copy of the repository's tracked files. Without
  Amp, or when a run fails, the Claude `staff-reviewer` agent reviews. What
  Amp reads goes to Amp's servers as a private thread and uses Amp credits.
- `se consult` says whether Amp and Codex are ready, and
  `scripts/consult review | plan | diagnose` runs one of them in the copy.
- `SE_CONSULT=off` turns both off, `SE_CODEX=off` still turns Codex off, and
  `SE_CONSULT_WAIT` (default 900) is the seconds a run may take.

### Changed

- The `handoff` skill needs one yes: it runs `se handoff --start`, checks on
  the cloud session every 30 minutes while the Claude window is open (when it
  has a tool that reads cloud sessions), and runs `se pickup` when the
  session has finished.
- `se pickup` also looks at origin's `claude/*` branches, where a cloud
  session may work. It fast-forwards to the one whose copy of the plan
  carries a new hand-back note and holds this commit, stops when there are
  two, and names one without a new note and leaves it alone. It prints the
  kept link and removes it once the plan's last note points to local.
- The README's "Status & known limitations" section moved to its own page,
  `docs/status-and-limitations.md`; the README links to it.
- The test suite no longer runs in CI on every push and pull request. It is
  run locally with `bash tests/run.sh`; the workflow stays, started by hand
  only.
- The `plan` and `debug` skills offer Amp where they offered Codex, and the
  `pr` skill offers only the sin check. Codex runs only when you ask for it by
  name, in a throwaway copy instead of the live folder. Its sandbox stops
  writes, not reads, so it can also read files outside the copy.

### Removed

- `se codex`. Use `se consult`, or `se consult codex` to ask about Codex
  alone.

### Fixed

- When the SSH connection to github.com is refused or unreachable,
  `se handoff`, `se pickup` and `se teardown` try once more over https, with
  the address rewritten for that one command (`SE_GITHUB_HTTPS` names another
  base). GitHub only, with whatever credential the machine has saved. A
  rejected push is never tried again, and nothing is saved to git config.
- The git guard judges the hook-skipping and forcing flags per command: a
  flag on a neighbouring command or inside a commit's quoted message no
  longer blocks, and one inside a group of short options is now caught. Shell
  text given to `bash -c`, `sh -c`, `zsh -c` and `eval` is judged too. Where
  the text cannot be split with certainty, the old whole-line check runs.

## [0.7.0] - 2026-12-31

### Added

- Project board: `se board` shows a project's epics and tasks in six columns
  (Idea, Prioritised, Engineering ready, In progress, In review, Done). An
  epic is a small file, `.se/epics/<name>.md` in the main checkout, and each
  card's column is worked out from the task's plan, branch and pull request.
  Worktrees no epic lists show under "No epic".
- `se board add <text>` writes an idea down as a new epic file
  (`--details <text>` adds a paragraph under its title).
  `se board prioritise <name>` moves an idea to Prioritised and
  `se board deprioritise <name>` moves it back: one `Prioritised:` line in
  the epic file.
- One board for every project: any repository where `se` runs is listed in
  `~/.se/projects`. `se board --all` prints them all, and
  `se board forget <name>` takes one off.
- One board page: `se board open` shows every project on a local page. It can
  be run from any session any number of times: one server ever runs, and a
  browser tab opens only when none is open. `se board stop` ends the server.
  Nothing opens by itself. On the page you can add an idea (title and
  details, from the plus in the Idea column) and drag an idea
  between Idea and Prioritised; the other columns follow the work.
- `se board sync` saves a project's `.se/` folder to a `se-board` branch of
  its repository, so cloud sessions and other machines see the same epics.
  It never forces a push, and when two machines changed the same line it
  stops with nothing lost. Until it is run in a project, nothing leaves the
  machine. The knowledge base in `.se/knowledge/` is left out of the sync.
- `/se:board`: write down an idea, break an epic into tasks, and open or
  read the board when asked.
- Every card has a short id such as `SE-002` that is never used again. The
  letters are the project's initials; `se board prefix <letters>` sets them.
- One card follows the work: a worktree named after an idea is that idea's
  card, from Idea through to Done. It is planned while in Prioritised.
- `se board rank <id> <place>` sets the order of Prioritised. On the page,
  drag a card or use its up and down buttons.
- A plan's waves show as sub-cards, each with its own count, inside a card
  that is In progress. A wave line in the plan may carry a short title
  (`Wave 2: Sort the Prioritised column`), which the board shows; the plan
  skill writes one for every wave.
- A plan may open with `## In plain words`, a few plain sentences that the
  card panel shows as "What this does". In such a plan each check of the test
  plan is one plain sentence, with the builder's how-to indented under it; the
  panel shows the plain sentences. The plan skill writes plans this way.
- `se board card <id>` shows everything about one card: why it is where it
  is, the next step, the command that resumes its last session, the idea, the
  waves and steps, the plan's files and test plan, the decisions, docs and
  tests the work changed, and the pull request. On the page, click a card's
  title.
- `se board next` lists the cards with a step waiting, started work first.
- A card with a saved Claude session shows it; an In progress card on the
  page has a button that copies the resume command.
- Say "work on SE-002" in a session and it does that card's next step, with
  every approval gate kept. A follow-up found mid-work is offered as a new
  idea.
- `facts`, a knowledge base for each project: one small file per confirmed
  pitfall or behaviour in `.se/knowledge/`, a git-ignored folder in the main
  checkout that every worktree shares. Verbs: `about`, `list`, `add`,
  `confirm`, `close`, `reopen`, `guard`, `check`. `check` fails for a
  guarding test the branch itself removed, or one the base branch had and
  lost; a test that only another worktree has is a note. `guard --keep`
  leaves in place the guards `check` does not fail. A relative path is read
  from the current folder. No item without evidence; agents only propose; a
  closed item stays on file.
- A hook shows an agent what is on record for a file the first time it reads
  or edits it, with the edit tools or a shell command that names the file,
  once per file. Nothing is added to session start, and nothing is shown
  from a knowledge folder that git tracks, in the project or on the board's
  `se-board` branch: it came with the repository. `facts about` prints
  nothing from such a folder either, and `facts check` compares nothing,
  or stops with exit 2 when the folder also holds items of your own.
- `se cases`: exits 1 when a case in `docs/plan/<branch>.cases.md` is not
  named on a line the branch added to a test file, and 2 on a list line
  under a step that is not a case. A file under `docs/` or a build service's
  folder (`.github/` and the like) never counts as a test.
- Case lists. A plan gets a cases file beside it: a short list per step of
  the bad inputs, unusual states, failures and environments that must hold.
  A builder writes a failing test for each before the code.
- The `peer` agent, on Fable. `/se:pr` stops a branch that removes the test
  guarding a confirmed behaviour, and the peer rules, with cited facts,
  whether the removal makes sense. If another test still guards the
  behaviour, only its guard is replaced.
- The inquisitor has a cases mode: a blind hunt for the cases a plan's steps
  must hold under.

### Changed

- `/se:plan` saves plans with a `## Files` section (each file and why) and a
  `## Test plan` section. The board reads both to tell whether a task is
  ready for a builder.
- The status view prints one line pointing at `se board` when the project
  has epics, and one line under each worktree that is a card.
- `/se:plan` is "discuss first, write once": objective, homework, a short
  grill round as a fixed step, findings and the plan in chat, then one write
  when the discussion is concluded and one page when the plan is ready for
  approval. It used to make a page as soon as it had a plan to show.
- Principle 4 gains one line: "Discuss first; write docs once concluded."
- `/se:pr` runs `se cases` and `facts check` before a pull request, and
  offers what the review found as pitfalls for the owner to confirm.
- Reviewers are told to leave the knowledge base and the case lists
  unopened, and a hook refuses them the read and the `facts` and `se cases`
  commands, so a review is not steered for or against the work.
- The explainer agent says when a page is right: for something nearly
  decided or made to be looked at, not for a point still under discussion.

## [0.6.0] - 2026-12-23

### Added

- `se decisions <words>` finds past decisions: every word must appear, title
  matches come first, and the matching rejected idea is shown. It reads
  `docs/decisions/` and a single `docs/decisions.md` alike.
- `se decisions check`, run by `/se:pr`: exits 1 when a branch adds an entry
  over 40 lines, a misnamed file, a `Replaced by:` that points nowhere, or an
  entry in the old file once the folder exists. Old entries are not judged.
- `se decisions split` moves an existing `docs/decisions.md` into one file per
  decision. Each is read back and compared first; on any mismatch nothing
  changes.

### Changed

- The decision log is a folder, `docs/decisions/`, with one file per decision.
  Projects with a single `docs/decisions.md` keep working as they are.
- `/se:plan` and `/se:setup` say what does not belong in the log: bug fixes,
  test results and build notes. Adopting a repo also looks for project rules
  that order an entry for every fix.

### Fixed

- `se teardown` no longer deletes tracked source files. Clearing an ignored
  folder such as `packages/core/dist` removed all of `packages/`, after which
  git refused the removal and left a damaged worktree. Only ignored files are
  cleared now, and when one cannot be deleted teardown stops while the
  worktree is still intact.
- `se teardown` refuses a locked worktree, or one with a checked-out
  submodule, before it clears anything. git refuses both, but only after the
  ignored files (a local `.env`, `node_modules`) were already gone.

## [0.5.1] - 2026-12-23

### Changed

- The staff-reviewer judges the code without the author's reasoning, as the
  inquisitor already did: the agent does not rely on it, and `/se:review`
  and `/se:pr` no longer pass it along.

## [0.5.0] - 2026-12-20

### Added

- Cleanup in one go: `se teardown <a> <b> …` takes several worktrees. Each
  goes through the same refusals as before, one refusal does not stop the
  rest, and a summary says what was removed and what was refused.
- `backup` in `worktree.json`: files and folders with no git history that
  must outlive a worktree (a local database, a drifted settings file, the
  scratch folder). At teardown `se` copies each one that differs from the
  main checkout's copy to `<backupDir>/<name>-<date>-<time>/`, checks the
  copy, and only then removes the worktree. `backupDir` defaults to
  `scratchpad/worktree-backups`. Anything not listed still makes teardown
  refuse.
- Plan drafts stay findable: a plan written for this repository from a
  session elsewhere is saved as `scratchpad/plan-draft-<name>.md`. The
  board counts the drafts and `se plans` lists them.
- You are asked before a command touches a shared environment. A project
  lists its deploy and migrate commands under `confirm` in
  `docs/architecture/guards.json`, each with the environment it touches. A
  matching Bash command gets Claude Code's own permission prompt naming
  that environment, auto mode included. `/se:setup` asks for the entries
  when it adopts a repo.
- Filler text a project lists is kept out of commits. Under `placeholders`
  in the same file, each entry is a pattern and the folders it applies to;
  `git commit` is refused when a line that is new since the last commit
  matches, staged or not, and the message names the file and line. Off
  until a project lists entries.
- In a Claude Code plugin's own repo, `gh pr create` asks first when plugin
  files changed since the last `v*` tag and `plugin.json` still carries
  that tag's version. A marketplace entry whose version differs from
  `plugin.json` is refused.
- `se deliverables`: files a plan promises besides code are checked by a
  script. A checklist line names the file (`deliverable: <path>`), and the
  verb reports each one `ok`, `missing`, `empty`, `uncommitted` or `bad`,
  exiting 1 when one is not `ok`. `/se:plan` writes the lines, `/se:pr`
  runs the verb before a pull request, and the reviewer lists a failing one
  under Plan conformance.

### Changed

- `se teardown` no longer needs `git pull` on main first. It fetches the
  base branch from `origin` before judging "merged". The fetch never asks
  for a password: it works with an ssh key or agent and with a credential
  helper, and when it cannot fetch it says so and judges against what is
  already local. It deletes the branch on its own proof that the branch is
  contained in the base, so a stale local `main` no longer makes the delete
  fail halfway.
- The board prints one line for a finished worktree. A worktree it tells
  you to tear down no longer also gets "no plan file" and "stale …
  abandoned?".
- `/se:debug` reads the stored target first when the complaint is "it does
  not match" (a saved wording, a spec, a golden file) and shows the
  difference before any change. When a run costs money it tries the free
  check first and works to the budget you give for the task, asking once if
  you gave none.
- Principle 3 gains one line: removing a page or component, or
  restructuring a flow, that the request did not name is said in one line
  first. The builder agent stops and reports the same.
- `/se:retro` takes Claude Code's Insights report as input for a look
  across many sessions.

## [0.4.1] - 2026-12-05

### Fixed

- The status board no longer shows another branch's plan as yours. A branch
  without a plan of its own took the one plan file left in `docs/plan/` as
  its own. Since 0.4.0 files finished plans away, that leftover is usually
  on `main`, so every new branch, including a cloud session's, showed its
  progress and next step. A branch without its own plan now gets the
  board's "no plan file" line.

## [0.4.0] - 2026-12-04

### Added

- Leaving your desk: `/se:handoff`, `se handoff` and `se pickup` move a
  branch to a Claude cloud session and back when the machine goes off. The
  plan's dated Handoff note carries what the conversation knew.
  - `se handoff` refuses until the work is committed and the note is
    today's, then pushes (never forced) and prints the `claude --cloud`
    command and the claude.ai route.
  - `se pickup` fast-forwards only, and moves nothing when there is
    uncommitted work or the two sides have diverged.
  - The board marks a branch "handed to the cloud". In a cloud session the
    `worktree` skill declines, and work goes back through the same note.
- `setup` commits `attribution` switches in `.claude/settings.json`, so
  cloud commits carry no `Claude-Session:` trailer. This repo carries them
  too.
- `se handoff` (in the cloud) and `se pickup` warn about commits authored as
  `Claude <noreply@anthropic.com>`, the cloud machine's own git identity. The
  fix is `GIT_AUTHOR_*` / `GIT_COMMITTER_*` in the claude.ai environment.
- `tests/run.sh` shows how many sections skipped (no pty, old Node), so
  totals that differ between machines explain themselves.

- `se context`: what a session in this repo loads before any work — root
  `CLAUDE.md` and its `@imports`, `CLAUDE.local.md`, rule notes with no
  `paths:`, the memory index — against Claude Code's own limits (CLAUDE.md
  200 lines; MEMORY.md 200 lines / 25 KB, past which notes silently never
  load), plus index lines naming missing notes and notes the index omits.
  Honours `autoMemoryDirectory`. The board shows a `context:` line and the
  same findings as anomalies.
- `se plans` and a board count of finished plans still in `docs/plan/`;
  `/se:pr` files the branch's plan and those into `docs/plan/archive/` in
  the branch's last commit. Plans with open items are listed for the owner,
  never moved. The board, the teardown gate and reviewers read archived
  plans.
- `se teardown` names the memory notes that mention the branch; the
  `worktree` skill marks them finished.
- `SE_CODEX=off` (settings `env`) turns every Codex offer off; `ask` or
  unset is the default, anything else is refused.
- Review checks docs drift: what the diff removes or renames, grepped in
  README, `CLAUDE.md`, `.claude/rules/` and `docs/architecture/`, reported
  as `doc:line`; `se context` runs when the diff touches instructions.
- `setup` ships `templates/context-budget.test.mjs` for the project's own
  CI (root ≤ 200 lines, no imports, every rule note scoped by `paths:` that
  match real files, every living-doc link resolves); the shim gains an
  "Area notes, loaded on demand" section and the slim step moves area
  sections into `.claude/rules/<area>.md`. `retro` routes navigation
  findings to area notes.
- Cloud sessions: README "Cloud sessions" section (the claude.ai account
  route); CI runs the suite on Ubuntu 24.04 as well as macOS.

### Changed

- **`bin/se` moved to `scripts/se`.** claude.ai refuses a plugin with
  anything in `bin/`, and claude.ai is the only route into cloud sessions.
  A new SessionStart hook, `se-on-path.sh`, puts `scripts/` on the session
  PATH, so a plain `se` still works in every session. A terminal link to
  the old `bin/se` must be re-pointed at `scripts/se`.
- `PRINCIPLES.md` drops procedure the skills already hold (7.3 → 6.1 KB,
  every rule and section number kept); the manifest test holds it and the
  subagent digest to byte budgets.

### Fixed

- The suite passes inside a Claude cloud session. It no longer inherits
  `CLAUDE_CODE_REMOTE=true`, which had sent every local-mode case down the
  cloud path (42 failures in the first live run).
- `setup`'s `.gitignore` lines now lead with `!/.claude/`. A global excludes
  file that ignores `.claude` (common) otherwise hid the directory, and git
  cannot re-include files under an ignored directory, so area notes and
  project settings were never committed.
- `se`'s session ages on Linux: GNU `stat` read BSD's `-f %m` as a file
  system query, so the board's age column got garbage.
- The PATH hint no longer prints in cloud sessions, where there is no
  terminal of the user's and it would repeat at every start.

## [0.3.1] - 2026-11-26

### Added

- MIT `LICENSE`, also declared as `"license": "MIT"` in `plugin.json`.
  Without one, `claude plugin validate` refuses the plugin for the plugin
  directory, and claude.ai rejected the marketplace with "1 plugin failed
  validation", which kept the plugin out of cloud sessions.

### Fixed

- The `git-guard` and `scratchpad-guard` hook commands now quote
  `${CLAUDE_PLUGIN_ROOT}`, so a plugin root containing a space no longer
  splits the command and fails the hook.
- `test-manifest.sh` checks both, each with a negative fixture.

## [0.3.0] - 2026-10-10

### Added

- `check-sins` skill and read-only `inquisitor` agent: an adversarial pass
  that assumes a plan or branch change is broken and tries to prove how —
  steelman first, every sin cited with what would disprove it, a built-in
  skeptic step, at most 5 sins (Mortal / Venial / Unconfessed), a Clean
  list of angles that held, and a DAMNED / PENANCE / ABSOLVED verdict.
  `plan` offers it before approval; `pr` offers it before the description,
  and sins accepted as risk land in the PR's Risk section.
- Optional Codex second opinion: `se codex` reports whether the Codex CLI
  is installed and logged in. When it is, `plan` offers a Codex review of
  the plan combined with the check-sins offer, `pr` makes the same single
  combined offer for the branch (its self-review skips review's own Codex
  offer, so a PR asks once), `review` offers `codex
  review` for uncommitted work or the current branch against its base (as
  a verified `[codex]` addendum), and `debug` offers a read-only Codex
  diagnosis on a redacted note once every hypothesis is dead. Every offer says Codex can read any file in the repo. Every run gets
  a snapshot input and a fresh result; a failure is reported, never read as
  "no findings".
- `debug` step 4 now says what to do when a hypothesis dies, and when all
  of them have.

## [0.2.0] - 2026-09-21

Adopts the items marked "adopt" in the mattpocock/skills review (see
`docs/decisions.md`).

### Added

- `grill` skill: a round-based interview primitive — a numbered question
  per round, each with a recommended answer, called by `plan` and `setup`
  to resolve a fuzzy design before acting.
- `debug` skill: a six-phase debugging loop — build a red, deterministic
  feedback loop before any theory, minimise, rank 3-5 falsifiable
  hypotheses, instrument one variable at a time, fix with a regression
  test, then clean up.
- Git-guard Rule 6: refuse a commit while a `[DEBUG-xxxx]` tag survives
  anywhere in the tree - hex in either case, scanned from the repo root, so
  the rule holds whichever directory the commit is typed in.
- `tests/test-manifest.sh`: asserts `plugin.json` and `hooks.json` parse,
  every skill and agent frontmatter is complete, every hook path resolves,
  and no debug-tag literal survives — with a negative fixture proving the
  checks can fail.
- `retro` skill (user-invoked): looks back at the session and branch, and
  classifies each finding as mechanical (a guard rule, `se` verb, or test)
  or judgement (a principle or skill edit).
- A "Plan conformance" block in `staff-reviewer` and `/se:review`: checks
  the diff against its plan's TODO and Non-goals, separate from the
  severity ranking.
- Three named test anti-patterns (tautological, side-channel verification,
  horizontal slicing) in `/se:test`, and the pre-agreed-seam rule.
- `hooks/scripts/scratchpad-guard.sh`: refuses a Write or Edit aimed at the
  harness temp scratchpad, and a Bash command that writes there (a
  redirection, or `mkdir`/`cp`/`mv`/`tee`/`touch`/`rsync`/`install`/`ln`/`dd`);
  reading or removing that directory is left alone. Creates the project's own
  `scratchpad/` and ignores it via `info/exclude` if nothing does yet,
  appending the entry at most once.

### Changed

- `/se:plan`: step 1 now calls `grill`; step 2 reads
  `docs/architecture/glossary.md` and checks `docs/decisions.md` for prior
  rejections; step 4 adds expand -> migrate -> contract for wide mechanical
  refactors; decisions append only when all three gates hold (hard to
  reverse, surprising without context, a real trade-off).
- `/se:setup`: made user-invoked (`disable-model-invocation: true`); gains
  the `docs/architecture/glossary.md` template, the three-gate rule in the
  decisions.md template header, and a "Done when" line per scaffolding
  step.
- `/se:worktree`, `/se:commit`, `/se:pr`, `/se:status`: every numbered step
  now ends with a "Done when" line; `/se:commit`'s scan names
  `[DEBUG-xxxx]` tags and points at the guard; `/se:status` gains the
  continue / compact / fresh-session bullet at a stage gate.
- `PRINCIPLES.md`: prohibitions in §3, §6, §7, and §10 are paired with
  their positive target where one was missing; §6 gains the tautological
  test rule.

## [0.1.0] - 2026-09-20

- Initial release of the se plugin, with a visual README (banner, layers
  diagram, board render). (#1)
- `/se:setup` gains an adoption pass for existing repos: worktree triage,
  CLAUDE.md migration, plan backfill, main baseline. (#2)
- Extend the no-agent-authorship rule from commits to pull requests. (#3)
- Adopt Claude Code's native worktrees, inside the repo. (#4)
- Add deterministic `env` / `baseline` / `teardown` subcommands and quiet
  execution to the `se` CLI. (#5)
- Adopt ponytail patterns: the simplicity ladder, the debt-marker ledger,
  the subagent principles digest, and a CI test suite. (#6)
- Add an annotated, flat `worktree.json` schema, an interactive resume
  picker, and the every-stage-boundary-waits-for-approval principle. (#7)
- Fix session lookup for a flattened worktree path, and name worktrees in
  the resume picker. (#8)
- Add semantic color to CLI output, off whenever output isn't a
  terminal. (#9)
- Fix moved-session duplication (one session in two places is one row) and
  clear disposable local state before removing a worktree. (#10)
- File sessions under the worktree they actually worked in, with a
  grouped resume list. (#11)
- Stop the status board recommending a teardown that `se teardown`
  itself refuses. (#12)
- Flag a merged branch on the board whose plan still has unticked
  items. (#13)
