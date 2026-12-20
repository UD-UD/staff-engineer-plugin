# Decisions

Newest first. Each entry: what was decided, what was rejected, and why.

## 2026-12-20 — Shared-environment commands ask the owner; they are not blocked

**Decided.** A project lists the commands that touch a shared environment under `confirm` in
`docs/architecture/guards.json`. A hook (`confirm-guard.sh`) answers a matching Bash command
with `permissionDecision: "ask"`, so Claude Code shows its own permission prompt naming the
environment. The same answer is used when `gh pr create` runs in a plugin repo whose plugin
files changed since the last tag with the version left alone. A `guards.json` that cannot be
read makes `confirm-guard` warn and let the command through, while the commit rule that
reads the same file (`placeholders`) refuses the commit. A worktree with no file of its own
uses the main checkout's for `confirm`, because a deploy from any branch touches the same
environment; `placeholders` follows each branch's own file, whose paths are that branch's.

**Why.** "Throw away the phone change" started a redeploy of dev although a principle line
already said to name the target first. A prompt is answered by the owner; anything the agent
types can become a reflex. Auto mode still shows a prompt a hook asked for, so the check
holds in the mode where it matters most. The version check asks instead of failing because a
release here is often several pull requests and only the last one bumps.

**Rejected.** An `SE_ENV=dev` prefix the agent adds to show it asked (the 14 Dec design): the
agent supplies its own proof. Blocking with exit 2 and an escape-hatch variable, as rule 4
does for commits on main: the same weakness, and the owner sees nothing. Asking on every
command while `guards.json` is broken: it freezes the session, so the cheap case (a commit)
fails closed and the constant case fails open with a warning. A version check in the test
suite: every work-in-progress branch would be red until the release commit. Placeholder
patterns on by default: they block hex fixtures and masks in projects that never asked.

## 2026-12-20 — Teardown deletes two things it used to leave to the caller

**Decided.** `se teardown` now does two things itself that it used to refuse or leave to git:
- It deletes the branch with `git branch -D`, after proving with
  `git merge-base --is-ancestor` that the branch is contained in the same base ref the merge
  gate judged against (`origin/<base>`, fetched first). The proof is a refusal gate that runs
  before anything is removed, and it is taken on the branch's tip commit: if the tip has moved
  by the time the `preDelete` hooks finish, teardown refuses, and it checks once more before
  the delete.
- It removes gitignored files that exist only in the worktree, when the repo's
  `worktree.json` lists them under `backup` and a verified copy has been written to
  `<backupDir>/<name>-<date>-<time>/`. Everything not listed still refuses, with the old
  message.

**Why.** Worktree cleanup was the most frequent request in the usage report for 2026-10-10 to
2026-12-13 (5 of 20 sessions). Each one needed a `git pull` on main first, because
`git branch -d` compares against whatever the main checkout has checked out, and each one
stopped while a local database and a settings file were copied by hand. Both steps are
mechanical, so they belong in the script. The rule "teardown never deletes your files for
you" becomes "teardown deletes only what you declared, after it has checked the copy".

**Rejected.** Fast-forwarding the main checkout's `main` so `-d` would pass: it changes files
in a checkout the owner may be working in. A fixed backup folder inside `.git`: nobody would
find the copies. Backing up every unique ignored file without a list: a worktree's build
output and caches would be copied on every cleanup. A `--force`: the plugin has never had one.

## 2026-12-05 — A branch's plan is only one named for it

**Decided.** `se` finds a branch's plan only by its name: exact, then flattened, in
`docs/plan/` and then `docs/plan/archive/`. The "there is exactly one plan here" fallback
(recorded under 2026-08-30, and kept for the board's display when the teardown gate dropped
it) is removed. A branch without its own plan gets the board's "no plan file" line.

**Why.** Since 0.4.0 the pr step files finished plans into `docs/plan/archive/`, so `main`
usually holds a single leftover plan, and every fresh branch showed it as its own. A cloud
session on a new branch read that plan's last step off the board and offered to tear down
`ponytail-adoptions`.

**Rejected.** Keeping the fallback but skipping a plan the base branch already carries: more
code, and it needs the base ref, which a cloud clone may not have. A plan named differently
from its branch now shows "no plan file"; renaming it fixes that, and `se handoff` and the
teardown gate already required the branch's name.

## 2026-12-04 — Hand work to a cloud session through the plan file

**Decided.** When the workstation goes off mid-feature (the owner's case), the work moves to a
Claude cloud session and back through two things the cloud can see: the pushed branch, and a
dated `### Handoff → cloud|local, <date>` note at the end of the branch's plan. The note
stands in for the conversation, which cannot move: the CLI cannot push a live session to the
cloud, and the cloud gets nothing from `~/.claude`. The mechanics are two `se` verbs:
- `se handoff` refuses on the base branch, with uncommitted work, or without a plan, an
  origin, or today's note pointing the right way; then it pushes, never forced.
- `se pickup` fast-forwards only, and refuses uncommitted work and diverged histories.

The `handoff` skill writes the note and commits open work after the owner sees it.
`claude --cloud` needs an interactive terminal (tried: exit 1 without one), so `se` prints
the command and the claude.ai route rather than starting the session. Cloud commits carry a
`Claude-Session:` trailer unless the committed `.claude/settings.json` sets
`attribution.sessionUrl` (with `commit` and `pr`) off: `setup` now writes it, and
`se handoff` warns without it.

**Rejected.**
- **Docs only:** a forgotten push or an unwritten "where I stopped" is found from the phone,
  too late.
- **A WIP commit squashed later:** it rewrites pushed history.
- **A bundle upload (`CCR_FORCE_BUNDLE`):** its push-back path is undocumented.
- **Faking a terminal so se can run `claude --cloud`:** that attaches a full-screen interface
  no session can drive.
- **A cloud SessionStart hook, scheduled check-ins, teleport wrappers:** the prompt already
  names the note.
- **Remote Control support:** it only helps while the machine stays on, so it gets one README
  line.

**Live round trip, the same day.** The first live run worked end to end. Its cloud commit
carried no trailer, but its author was `Claude <noreply@anthropic.com>`, the VM's git identity.
The owner chose to set `GIT_AUTHOR_*` / `GIT_COMMITTER_*` in the claude.ai environment, with
`se` warning on both sides. **Rejected:** having `se handoff` write the owner's name and email
into the prompt, which would put the email into prompt text; and refusing to push
Claude-authored commits in the cloud, which would strand the work while the owner is away.

## 2026-12-04 — Keep project knowledge from drifting; make se work in cloud sessions

**Decided.** After fancy-chat needed a four-commit clean-up (root `CLAUDE.md` at 122 KB,
stale memory notes, 34 finished plans beside live ones, docs describing removed features,
Codex offered after the owner chose Claude-only reviews), se measures and tidies instead of
only stating rules: a new `se context` verb and board line report what loads at session start
against Claude Code's own budgets (CLAUDE.md 200 lines; memory index 200 lines / 25 KB) and
memory-index integrity; `setup` ships a generic context-budget test for the project's own CI;
the `pr` step files `docs/plan/<branch>.md` (and other finished plans) into
`docs/plan/archive/` on the branch, and `se` reads archived plans too; `se teardown` lists the
memory notes naming the branch; review checks living docs for leftovers of what the diff
removes or renames; `SE_CODEX=off|ask` (default `ask`) silences every Codex offer through
`se codex`; `PRINCIPLES.md` drops procedure the skills already hold (every rule and number
kept) with size budgets in the manifest test. The trim reached 6.1 KB, not the 5.0 KB
estimated at planning: the named procedure was ~1.3 KB, and going further would cut rules,
which the 2026-09-21 decision forbids — the budgets (6,400 / 1,550 bytes) are set at what it
reached. The plans to file are listed by a small read-only verb, `se plans`, so the `pr`
step reads a list rather than parsing the board. The owner also asked that se be installable in
Claude cloud sessions: the suite runs on Linux in CI, `se`'s `stat` call works on GNU, the
PATH hint stays quiet in cloud sessions, and the README documents the claude.ai account route.
`claude plugin validate --strict` showed claude.ai refuses a plugin with files in `bin/`, so
`bin/se` moved to `scripts/se` and a SessionStart hook (`se-on-path.sh`) puts `scripts/` on the
session PATH through `CLAUDE_ENV_FILE`; plain `se` and the skills' full path were both checked
in live headless sessions, local and with `CLAUDE_CODE_REMOTE=true` (owner: "keep both").

**Rejected — command guards and owner-only baseline commands (ideas 1 and 2).** Not chosen by
the owner.

**Rejected — teardown filing the plan.** It would be a commit on main.

**Rejected — an `se drift` verb.** What hurt fancy-chat was mostly meaning, which no grep
finds; dead paths are covered by the template test in CI.

**Rejected — an `always` value for `SE_CODEX`.** Codex was only ever an extra opinion; the
Claude reviewers always run.

**Rejected — `setup` writing `extraKnownMarketplaces` into project settings, or a setup-script
install, for cloud sessions.** Anthropic-hosted cloud sessions never show the trust dialog
those settings need, and the docs do not say `claude` is on PATH at setup time.

**Rejected — keeping `bin/se` as a symlink to `scripts/se`.** Tried: validate still refuses
the plugin. **Rejected — a second, `bin/`-free plugin for the cloud.** It would duplicate the
whole tree.

## 2026-10-06 — Optional Codex second opinion via the CLI, detected by `se codex`

**Decided.** When the Codex CLI is installed and logged in (`se codex`:
`command -v codex`, then `codex login status`), `plan`, `pr`, `review` and
`debug` offer it in one line as a second model; nothing changes when it is
not. `plan` and `pr` combine the offer with check-sins (`pr` once, not in its self-review too); `review` offers it only for
uncommitted work and the current branch against its base (the two scopes
`codex review` reviews identically); `debug` offers a read-only diagnosis
once every hypothesis is dead, from a redacted note. Each offer says Codex can read any file in the repo (a read-only sandbox stops writes, not reads). Plan and debug runs get a
snapshot as input, review holds edits until Codex is collected, and every run writes a fresh result file; a failure is reported, never
read as "no findings". The plan for this was itself checked by both the
inquisitor and Codex: they overlapped on 2 points and each caught issues
the other missed.

**Rejected — calling the Codex plugin's `/codex:review` or
`/codex:adversarial-review`.** Both are `disable-model-invocation: true`,
so a skill cannot call them, and it would tie `se` to another plugin's file
layout.

**Rejected — detecting with `command -v codex` alone.** A logged-out Codex
would fail mid-review; the login check costs ~0.05s.

**Rejected — Codex writing the debug fix.** It would bypass
regression-test-first and edit the tree outside the session's control.

**Rejected — Codex on commit ranges or PRs.** `codex review` only takes
uncommitted, a base branch, or one commit; anything else reviews a
different diff from the one the staff reviewer saw.

## 2026-10-06 — Adversarial review as `check-sins` + `inquisitor`, offered not forced

**Decided.** A new skill `check-sins` delegates a plan or a branch change to
a new read-only `inquisitor` agent that assumes the target is broken and
tries to prove how. Ideas taken from a survey of eight existing tools
(Codex `adversarial-review`, gstack, Anthropic `/code-review` and
`/security-review`, superpowers, bug-hunter, `/premortem`, `the-fool`):
fresh context with no author reasoning, steelman before attack, every sin
cited with what would disprove it, a built-in skeptic step, at most 5
sins, a Clean list as proof of coverage, a forced verdict line naming its
finding, and a 3-round cap. `plan` offers it before approval; `pr` offers
it before the description. The user decides each sin; nothing is fixed or
dismissed by the session. A dismissed sin is logged as `Dismissed sin —`,
never `Rejected —`: `plan` and the inquisitor read `Rejected —` as "idea
not adopted", so a later fix for that sin would look like reopening it. Category names are our own (Mortal / Venial /
Unconfessed / Clean; DAMNED / PENANCE / ABSOLVED), defined only in the
agent.

**Rejected — a mode on `review` / `staff-reviewer`.** Opposite stance:
review assumes a competent author and is diff-only; mixing the two blurs
both reports.

**Rejected — running inline in the main session.** The session that wrote
the plan is the worst one to attack it.

**Rejected — always-on, or a stop-hook gate.** The user asked to be
prompted; a gate on every plan and turn is noisy and costly.

**Rejected — a Codex pass inside check-sins.** User's call; not wanted.
Codex is offered beside check-sins in `plan`, not inside it (see the
Codex entry above).

**Rejected — a separate skeptic or validator agent per finding.** Token
cost; the skeptic is a step inside the inquisitor. Revisit if false alarms
get through.

## 2026-09-21 — Adopt select ideas from the mattpocock/skills review, reject the rest

**Decided.** Extend what already exists rather than restructure, and add
three small skills for the ideas with no existing home. The interview
technique lands as `grill` (model-invoked, called by `plan` and `setup`);
the six-phase debugging loop lands as `debug`, backed by a new git-guard
rule that refuses a commit while a `[DEBUG-xxxx]` tag survives in the
tree; a user-invoked `retro` skill proposes deterministic outlets (a
guard rule, an `se` verb, or a test) over prose. `plan` gains a `grill`
call, a `docs/decisions.md`/glossary lookup, and expand → migrate →
contract for wide refactors; `test` gains three named anti-patterns
(tautological, side-channel verification, horizontal slicing); `review`
and `staff-reviewer` gain a separate plan-conformance block; `setup` gains
a `docs/architecture/glossary.md` template and becomes user-invoked;
`worktree`, `commit`, `pr`, and `status` each gain a "Done when" line per
step; `PRINCIPLES.md` prohibitions are paired with their positive target
where one was missing. `tests/test-manifest.sh` checks the plugin
manifest and frontmatter invariants mechanically instead of running
`claude plugin validate` in CI.

**Rejected — one large "method" skill holding grilling, debugging, and
test rules.** Fewer files, but it would be always-loaded as one
description and fire for the wrong moments; Pocock's own two-loads
argument applies — split by the trigger word actually used.

**Rejected — inlining the interview into `plan` only.** Cheaper, but
`setup`'s adoption audit needs the same rounds, and a 25-line primitive is
the right size to share.

**Rejected — running `claude plugin validate` in CI.** Needs the CLI
installed on the runner and the marketplace manifest moved aside (a known
quirk). A bash manifest test in the existing suite checks the same
invariants with no new dependency, and can assert it fails on a broken
fixture.

**Rejected — a `se debug` verb listing tags.** The guard's refusal message
already names the files; nothing to add.

**Rejected — rewriting `PRINCIPLES.md` wholesale for positive phrasing.**
The file is load-bearing and injected every session; pair each
prohibition with its positive target where one is missing, leave the
rest.

**Rejected — out of scope for this branch.** An issue-tracker
abstraction, spec/ticket skills, or a wayfinder skill; any change to the
`se` CLI verbs, `safe_to_teardown`, or an existing guard rule; a
same-session review step or an auto-commit anywhere; a Fowler smell list
in the reviewer; any CI change beyond what the new test file adds through
the existing glob; a rewrite of `PRINCIPLES.md`'s structure or numbering;
a glossary written for this repo (the template lives in `setup`; this
repo gets one only if a later change needs it).

All three gates hold: hard to reverse (a new skill surface and guard rule
ship to every consumer of the plugin), surprising without context (a
merged "method" skill or a CI-based `validate` check looks simpler until
you hit always-loaded cost and runner dependencies), and a real trade-off
(fewer files vs. firing on the wrong trigger; CI enforcement vs. a
portable bash test).

## 2026-09-20 — The board flags a merged branch whose plan has unticked items

**Decided.** `se status` adds a red anomaly line, "MERGED with N unticked
plan item(s)", when a branch is merged and its plan still has open
checkboxes. The existing teardown recommendation stays beside it, and no
teardown gate changes. The line exists because the board's NEXT STEP column
was confidently pointing at work that had already shipped: a merged branch
with a lying checklist looked exactly like one with a finished plan.

**Rejected — withholding the teardown recommendation until the plan is
ticked.** Cleaner to read, but the board would then refuse to recommend what
`se teardown` accepts, and PR #12 settled that the two never disagree. The
fix for a lying checklist is to tick it.

**Rejected — making `se teardown` refuse on unticked items.** That changes
the safety contract of a gate that was just settled, for a problem that is
about the record being truthful, not about losing files.

## 2026-09-20 — The plugin repo runs its own baseline

**Decided.** `docs/architecture/worktree.json` exists here with one
baseline entry, `bash tests/run.sh`. The worktree skill requires a baseline
the moment a worktree is created, and this repo had nothing for
`se baseline` to run, so every worktree on the plugin itself started with
"no baseline entries" and the rule was being honoured by hand.

**Rejected — leaving it out because the suite is fast to run manually.**
The point of the baseline is the recorded count to compare against, not
the time saved; a rule the plugin enforces on other repos should hold on
its own.

## 2026-08-30 — Sessions are filed under the worktree they worked in

**Decided.** `se status` attributes a session to a checkout by reading the
`worktree-state` records Claude Code writes into the transcript, taking the
last non-null one. The resume list groups sessions under the checkout they
belong to, three per checkout, and joining a row runs
`claude --resume <id>` in that checkout's directory.

**Rejected — deciding from which project folder stores the transcript.** This
was the previous behaviour and the previous fix. Claude Code writes a
transcript into the folder for the directory the session was launched from and
never moves or copies it, so the folder says where a session started, not
where it worked.

**Rejected — detecting a move by finding one session id in two project
folders** (commit `b9de258`). The duplicate it looked for does not exist: 0 of
49 transcripts on this machine appear in more than one folder. Its tests
created the duplicate by hand and so passed against a world that does not
exist. Removed.

**Rejected — reading only the session's final state.** Measured: 9 of 10
worktree sessions leave the worktree before ending, so the final record is
null and would file the session back under the checkout it started in — the
original bug, reached by a new route.

**Rejected — one row per checkout with a "was in <worktree>" note.** Smaller,
but leaves the session under the base checkout and resumes onto it. Labels the
confusion instead of removing it.

**Rejected — a flat, time-ordered list of sessions.** Puts sessions in the
right place but sorts purely by time. Measured on a real repo, 5 of the 7 top
rows were the base checkout and 4 were untitled, burying the worktrees on a
board whose purpose is keeping worktrees visible.

**Rejected — a `SessionEnd` hook writing session id and worktree path to a
local file.** There is no worktree-enter hook, so exit is the only write
point, and most sessions have already left the worktree by then. It would only
work going forward, would not fire on crash or reboot — breaking se's "correct
after a reboot" contract — and would duplicate a fact Claude Code already
writes at both enter and leave.

**Rejected — printing `claude --worktree <name> --resume <id>` instead of
`cd <path> && claude --resume <id>`.** The flag does work, and does more:
tested, it reuses an existing worktree rather than creating a second one, even
when the branch breaks the `worktree-<name>` convention, and it registers
worktree-session state so `/exit` offers to keep or remove the worktree.
`cd` only puts you in the directory.

It was still rejected, because `se` has to print one command that works for
every row. The flag takes a *name*, not a path, so se would have to invent the
path→name mapping — the checkout directory `fix+mobile-keyboard-and-touch`
against a recorded worktreeName of `fix/mobile-keyboard-and-touch` — and it
has nothing to say for the base checkout or for worktrees outside
`.claude/worktrees/`. It must also be run from the main checkout. `cd <path>`
is exact for all of them, and was verified to land the resumed session in that
directory.

The probe also produced, unplanned, the exact case this change exists for:
resuming with `--worktree odd` moved the session into the `odd` worktree but
kept appending to the project folder of the worktree it previously lived in.
se filed it under `odd`, marked "started from probe", from the worktree-state
record alone.

**Constants, from measurement.** 8 newest transcripts read per project folder
(~57ms) rather than all of them (~620ms); 3 sessions shown per checkout. A
session older than a folder's 8 newest is not offered.

**Verified, not assumed.** `claude --resume <id>` resolves a session filed
under a different project folder, and the resumed session adopts the directory
it is launched in rather than re-rooting to where it started. Both were
checked by probe before the design relied on them.

**Also.** The transcript count left the last table column: with sessions moving
between groups a folder-based count contradicts the list beside it, and a count
bounded by the read depth would understate. `--continue` left every printed
command, because a row's session is not necessarily the newest transcript in
the directory it launches in.

## 2026-08-30 — `se env` creates the scratchpad sandbox

**Decided.** `se env` creates `scratchpad/` before it looks for
`worktree.json`, and warns when the directory is not gitignored.

**Why.** `scratchpad/` is gitignored, so git never carries it into a new
worktree, and nothing created it deliberately: `se:setup` does it once per
repo, and `se baseline` only as a side effect of writing its report. A
worktree that never ran a baseline had no in-tree sandbox, so agents wrote
intermediate files to `/tmp` instead — which is what happened while building
this branch. `se env` already runs for every new worktree and means "set up
this checkout", so it is the natural home.

**Rejected — telling the worktree skill to create it.** Creating a directory
is mechanical, and mechanical work belongs in the script, where it always
happens, rather than in prose an agent may or may not follow.

**Also.** The help text now derives its own end instead of using a hardcoded
line range, which truncated the output twice while writing this branch —
silently, because it simply prints fewer lines.

## 2026-08-30 — Plan filenames flatten the branch name

**Decided.** The plan file is `docs/plan/<branch>.md` with every character
outside `[A-Za-z0-9._-]` replaced by `-`. `se` looks for the exact branch name
first and the flattened form second, then falls back to "there is exactly one
plan here".

**Why.** Claude Code's own worktrees turn `fix/mobile-keyboard-and-touch` into
branch `worktree-fix+mobile-keyboard-and-touch`, and the plan was written with
the `+` flattened. Looking only for the exact name reported "no plan file" for
a worktree whose plan was sitting right there, with blank TODO progress and a
false anomaly. The rule is now stated in the plan and worktree skills so the
writer and the reader agree.
