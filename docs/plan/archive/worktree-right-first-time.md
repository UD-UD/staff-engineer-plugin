# Right the first time (working rules, cases, knowledge base)

## In plain words

Builders used to hand back a feature with two or three problems that took two or three more
rounds to fix, often because nobody remembered how an earlier feature worked. Now a plan is
talked through with you before anything is written down, and it lists the awkward cases each
step must handle before any code exists. The project keeps a small record of past pitfalls and
of behaviours that must keep working, and shows the right ones to an agent when it opens a
file. Reviewers are shown none of this, so they judge the work cold, and a pull request that
removes a test guarding a recorded behaviour stops for a second opinion. We will know it works
when the next three features each come back from their first review with at most one real
problem.

## Status and inputs

Status: approved by the owner on 2026-12-29 ("Yes - approved - start building").
Baseline before any change: `bash tests/run.sh` PASS.

Inputs: `scratchpad/context-module/research/landscape.md`, se's archived plans,
fancy-chat's `docs/decisions.md`, the manager plugin clone under
`scratchpad/context-module/`.

## Problem

1. **Builders miss cases.** Almost every feature comes back with 2-3 issues and
   needs 2-3 more rounds. On four se branches, reviews found about 37 problems
   after builders reported done (my classification from the archived plans; a
   count can shift by one or two):

   | Kind | Count |
   |---|---|
   | Odd or bad input | 14 |
   | A state the happy path did not have | 11 |
   | A different environment | 5 |
   | Loose matching | 3 |
   | Failure handling | 2 |
   | Speed at real size | 1 |
   | Docs not updated | 1 |
   | Did not know an existing feature | 0 |

2. **Lessons and features are forgotten.** The same kinds of miss came back on
   three of the four branches. In fancy-chat a rebuild cut about 25 behaviours
   (`80265d14`) and three live rules nearly lost their only tests (`07854072`);
   4 of 14 sampled review findings there were "did not know what exists".

3. **Docs are rewritten mid-discussion.** The session writes a plan and a page
   before the owner has reacted, then rewrites both after every correction.
   Cause in se: `skills/plan/SKILL.md` says to make a page when presenting a
   plan, calls `grill` only "when anything is unclear", and the stage gates in
   `PRINCIPLES.md` do not cover "answer → doc update".

## Objectives

| # | Objective | How it is checked |
|---|---|---|
| 1 | Discuss first, write once | A follow-up question on a plan under discussion gets a chat answer and no file change. Headless trial run. |
| 2 | Pages only when nearly decided | A plan gets one page, at the approval point. |
| 3 | Work passes review the first time | At most one should-fix at first review and one round, over the next three features. A target, not a promise. |
| 4 | No mistake is made twice | No later review finds a problem matching a confirmed pitfall for that file. |
| 5 | No feature dropped without the owner's word | Every plan marks each confirmed behaviour kept, changed or removed. |
| 6 | No live rule loses its test quietly | `facts check` exits 1 when a guard test of a confirmed behaviour is removed; a peer agent then rules. |
| 7 | Reviewers are not steered, for or against | Reviewer input is unchanged; nothing from the store or the case lists is passed. |
| 8 | The owner confirms what goes in | Agents only propose pitfalls and behaviours. One exception, chosen by the owner: the peer ruling in 6. |
| 9 | Sessions stay as light as today | `se context` totals unchanged. |
| 10 | A measured answer | Written result after three features: findings, rounds, time, tokens. |

## Approach

One build: one worktree, one plan, one pull request, built in waves.

### Part 1. Working rules ("discuss first, write once")

The flow for any plan:

1. The owner gives the objective.
2. Homework: existing files, past decisions, research.
3. Grill round (fixed step): three or four lines of what was found, then a
   short list of numbered questions, each with a recommended answer. Every
   round covers what "done" looks like, what must not change, what is out of
   scope, and what has gone wrong before in the area. Only decisions that
   change the plan are asked; small calls are made and listed as decided.
4. Findings and the proposed plan, in chat.
5. The session judges when the discussion is concluded: no question of its own
   is unanswered and the owner's last message brought no new correction. It
   states the conclusion in a few lines and updates the doc in the same turn.
6. The page is made once, when the plan is nearly decided and ready for
   approval. Pages are for things nearly decided or made to be looked at:
   screens, user flows, approvals, code organisation.
7. Approving the plan stays a separate, explicit gate.

Covers every doc and plan. Lives in the plan skill; `PRINCIPLES.md` gains a few
words in its list of stage boundaries (45 bytes free of 6,400).

### Part 2. Cases before code

- Each plan step has a case list: the bad inputs, unusual states, failures and
  environments that must hold, one line and one id each.
- Case lists live in their own file beside the plan, not inside it, because
  the staff reviewer reads the plan.
- Sources: confirmed pitfalls for the files the step touches; one blind
  cases-only pass by the inquisitor (plan and repo only); the grill round.
- The builder writes one failing test per case first and reports case → test.
- `se cases` (zero LLM) fails when a case id has no test naming it. Run before
  a step is ticked and by `/se:pr`.

### Part 3. Knowledge base, in se only

- One small file per item; kinds `pitfall` and `behaviour`; flat `key: value`
  header (`id`, `kind`, `status`, `about`, `guards`, `evidence`, `since`,
  `until`, `replaced_by`), then the one-line claim. Field names follow the
  manager plugin's store.
- Rules: no item without evidence; the owner confirms; closed, never deleted.
- **Where:** a git-ignored folder in the project's repo, `.se/knowledge/`, in
  the main checkout. Every worktree reads and writes that one folder. "For
  now", by the owner's choice.
- **Script:** `scripts/facts` (Python 3 standard library, zero LLM): `about`,
  `add`, `confirm`, `close`, `check`. No call into `scripts/se`.
- **Delivery:** at plan time (`facts about` feeds the "what already exists"
  section and seeds case lists); at edit time (a `PreToolUse` hook shows a
  file's confirmed items once per file per session; silent otherwise); at pull
  request time (`facts check`).
- **Capture:** after a review, each should-fix is proposed as a pitfall; new
  behaviours from the plan's checklist are proposed too. The owner confirms.

### Part 4. Reviewers are not steered, and the peer ruling

- `staff-reviewer` and `inquisitor` (change mode) are passed nothing from the
  store, no case list, no earlier findings. One line each tells them not to
  open the cases file or `.se/knowledge/`. Their existing stances stay.
- Scripts compare afterwards: `se cases`, `facts check`, and a match of
  findings against case lists for the trial's numbers.
- A fact is a claim with evidence. `facts check` lists facts whose evidence
  cites a decision carrying `Replaced by:`.
- **Removed guard test:** `facts check` stops the pull request. A fresh peer
  agent on Fable, which has seen nothing of the branch and is never its
  reviewer, gets the behaviour, its evidence, the removed test and the diff.
  It decides whether the removal makes sense and backs the decision with
  facts (file and line). Yes → the behaviour is closed with the ruling
  recorded, and the pull request report lists it so the owner can overrule.
  No → the pull request stays stopped. (The report line and the overrule are
  my derivation of the owner's answer.)

### Alternatives considered

- Knowledge base alone: would have prevented about 6 or 7 of the 37.
- More review rounds: finds the same misses later, at higher cost.
- A stronger builder model: not tried; the cheaper fix is measured first.
- Knowledge base tracked in git and reviewed by pull request: my first
  proposal; the owner chose a git-ignored folder for now.
- A separate plugin repo now, or lifting the manager plugin's store: the
  owner chose se first, refactor when satisfied.

## Files touched

`PRINCIPLES.md`, `skills/plan/SKILL.md`, `agents/explainer.md`,
`agents/builder.md`, `agents/inquisitor.md` (cases-only mode),
`agents/staff-reviewer.md` and `skills/review/SKILL.md` (one line each),
`agents/peer.md` (new), `skills/pr/SKILL.md`, `skills/check-sins/SKILL.md`
(cases mode), `skills/setup/SKILL.md` (where the folder lives; `facts` makes
it and its ignore entry), `scripts/se` (`cases`), `scripts/facts` (new; the
hook is its `hook` verb, so there is no separate hook script),
`hooks/hooks.json`, `tests/`, `README.md`, `CHANGELOG.md`, `docs/decisions/`.

## Test plan

- A plan is discussed in chat first, and the document is written once, after you have replied.
  - how: wording tests on the plan skill and the principles file; one three-turn headless run.
- Every awkward case a step must handle is named in a test before the step counts as done.
  - how: `se cases` on fixture repositories, exit 1 then 0; integration level.
- A recorded pitfall or behaviour can be added, confirmed, closed and found again by file.
  - how: `facts` on fixture repositories with a fixed date; integration level.
- An agent is shown what is on record for a file the first time it opens it, and only once.
  - how: the hook fed tool-call JSON by hand; one live run with the plugin loaded.
- A reviewer is refused the record and the case lists.
  - how: the hook fed a reviewer's reads and shell commands; denied and allowed lists.
- A branch that removes a test guarding a recorded behaviour is stopped before its pull request.
  - how: `facts check` on a fixture branch, exit 1, then 0 once the behaviour is closed.
- Nothing is shown from a record that came with a repository instead of from you.
  - how: clones, a submodule, other spellings of the folder, git's pathspec settings.
- Saving the board to GitHub leaves the record on this machine, and a record that arrives from
  GitHub is not shown to agents.
  - how: `se board sync` between two clones through a bare repository.
- Everything passes together with the project board.
  - how: the whole suite after merging main.

## Non-goals

- No change to the manager plugin; no separate repo.
- No embeddings, database or MCP server; nothing added to session start.
- No bulk import of old plans or findings.
- No change to the builder's model; no change to the two review stances.
- Review, check-sins and retro keep their pages; only the plan flow changes.

## Risks and unknowns

- **The working rules rest on wording.** No script can tell when a discussion
  has concluded.
- **A git-ignored store** is absent from cloud sessions and other clones, has
  no history beyond its own files, and is removed by `git clean -x`.
- **One shared folder:** an item confirmed during unmerged work is visible to
  every branch at once.
- **The peer can be wrong.** Its ruling cites facts and is listed for the
  owner; a wrongly closed behaviour can be reopened.
- **Case lists become filler or slow the build.** The trial counts both.
- **Reviewers can open any file.** Unknown whether a hook can block one agent
  type; wave 1 finds out.
- **Unknown: does edit-time hook text reach a builder subagent?** Wave 1.
- **Unknown: does an agent definition accept the Fable model?** Wave 1.
- **`se plans` may list the cases file as a plan.** Handled in wave 2.
- **Empty store at the start.** Its share grows branch by branch.

## Steps

Waves run in order; the owner approves each. Steps inside a wave are
independent.

Wave 1 (try-out, no shipped code):
1. Edit-time text reaches a builder → verify: headless transcript shows it, or
   the fallback (orchestrator pastes it into the dispatch) is chosen.
2. A hook can keep a reviewer out of a path → verify: transcript shows the
   refusal, or the one-line instruction is accepted as the limit.
3. An agent definition on Fable loads → verify: `claude plugin validate`.

Wave 2 (parallel):
4. Working rules in the principles and the plan skill, explainer wording
   → verify: wording tests green; `PRINCIPLES.md` within 6,400 bytes.
5. `scripts/facts` with its verbs → verify: its tests green; `check` exits 1
   on a fixture that removes a guard test.
6. `se cases` → verify: exits 1 for a case with no test, 0 when each has one;
   `se plans` does not list the cases file.

Wave 3:
7. Plan skill wiring: what-exists section, case lists, blind case hunt
   → verify: fixture plan touching a path with items lists them.
8. Builder: one failing test per case, case → test report → verify: wording
   tests; fixture run.
9. Edit-time hook and setup scaffold → verify: hook tests; `se context`
   totals unchanged.
10. Peer agent and the pull request step → verify: fixture branch that removes
    a guard test is stopped and the peer is dispatched with only the four
    inputs.
11. Reviewer one-liners → verify: reviewer dispatch text unchanged otherwise.

Wave 4:
12. README, CHANGELOG, decision entries, full suite, blind staff review
    → verify: suite green; findings fixed or put to the owner.

After the merge: measured trial on the next three features (objective 10).

## Decided by the owner (2026-12-29)

Manager plugin untouched, se first. Reviewers not biased for or against;
existing stances stay. Discuss first, write once, with the grill as the fixed
second step; the session derives the conclusion. Pages for things nearly
decided. Plan skill only; every doc and plan. A few words in the principles.
One build. Knowledge base in a git-ignored folder in the project repo, one
shared folder. Target of one should-fix at first review. Script named `facts`.
A removed guard test is stopped and ruled on by a peer agent on Fable, with
facts. Few questions, no mundane ones.

## Interfaces (fixed before wave 2; small calls made by the session)

**Store.** `<main checkout>/.se/knowledge/<id>.md`, one item per file. The main
checkout is the parent of `git rev-parse --path-format=absolute
--git-common-dir`. `FACTS_DIR` overrides the folder and `FACTS_TODAY` the date
(tests). An id is `[a-z0-9][a-z0-9-]*`. File format:

```
---
id: backup-entry-is-a-link
kind: pitfall
status: candidate
about: ["scripts/se", "hooks/**"]
guards: ["tests/test-se.sh::backup entry is a symlink"]
evidence: ["commit 8a2005f", "owner 2026-12-20"]
since: 2026-12-29
until:
replaced_by:
closed_why:
closed_by:
---
A backup entry can be a linked file. Copy what it points to.
```

`kind` is `pitfall` or `behaviour`; `status` is `candidate`, `confirmed` or
`closed`. A list is a JSON array of strings, so an entry may hold a comma, a
bracket or a space (`app/[id]/page.ts`). `about` holds repo-relative path
globs: only `*` and `**` are special (`**` crosses folders).
A guard is `path` or `path::text` (the text must occur in the file).

**`scripts/facts`** (Python 3 standard library, no call into `scripts/se`).
Exit 0 ok, 1 a check failed, 2 usage or a broken store.

- `facts about <path-or-word>... [--all] [--json]`: confirmed items whose
  `about` matches a path, or whose id or claim holds the word as a whole word.
  `--all` adds candidates and closed items.
- `facts list [--status s] [--json]`: every item, one line each.
- `facts add --kind k --id i --about a [--about b] --evidence e [--evidence f]
  [--guards g] "<claim>"`: writes a candidate. Each flag value is one entry,
  kept verbatim.
- `facts confirm <id>`; `facts close <id> --why "<reason>" [--replaced-by id]
  [--by owner|peer]`: a closed file stays, with `until` set.
- `facts check [--base <ref>] [--json]`: exit 1 when a confirmed behaviour has
  a guard whose file is gone or whose `::text` is gone. Also lists, without
  failing: confirmed items in paths the branch changed, items whose `about`
  matches no file, items whose evidence names a decision file carrying
  `**Replaced by:**`, behaviours with no guard.
- `facts hook`: reads a `PreToolUse` JSON on stdin (wave 3).

**Cases.** `docs/plan/<branch>.cases.md` beside the plan (same name
flattening). Format: `## Step <n>` headings, then `- C<n>.<m> <text>` lines.
`se cases [--step <n>]` exits 1 when a case id is not named, as a whole token,
in a file the branch added or changed against its base (committed or not,
untracked included, ignored files and `docs/` excluded); 0 otherwise; 2 for a
malformed cases file.

**Wave 3 additions (small calls made by the session).**

- `facts hook` reads one `PreToolUse` JSON on stdin (`tool_name`,
  `tool_input`, `cwd`, `session_id`, and for a subagent `agent_id` and
  `agent_type`, which looks like `se:builder`). It always exits 0.
  - Delivery: on Read, Edit or Write of a file with confirmed items it prints
    `{"hookSpecificOutput": {"hookEventName": "PreToolUse",
    "additionalContext": "…"}}`, once per file per session per agent
    (seen-state under `<store>/.seen/`, pruned after seven days), capped at
    2,000 characters. Read is included because wave 1 showed text given at
    Edit arrives after the edit is composed.
  - Blind reviewers: when `agent_type` ends in `staff-reviewer` or
    `inquisitor`, nothing is delivered, and a Read, Grep, Glob or Bash aimed
    at the store or at a `*.cases.md` file is denied
    (`"permissionDecision": "deny"` with a reason).
- `facts reopen <id> --why "<reason>"`: a closed item becomes confirmed again
  (the owner overruling a peer ruling); `until` is cleared and the earlier
  closing reason is kept in a `history` line.
- `facts guard <id> --guards <g> [--guards <h>] --why "<reason>" [--by
  owner|peer]`: replaces a confirmed behaviour's guards (each must exist) and
  keeps the old ones in `history`. Added after the step-10 builder pointed out
  that closing a behaviour another test still guards drops something that
  still exists. The peer names such a test on a `STILL GUARDED BY:` line.
- The hook lets a reviewer's Bash command through when it names cases files
  only inside an exclude pathspec (`':(exclude)*.cases.md'`): the cases file
  is part of the branch, so reviewers are told to keep it out of their diff.
- The hook finds a file's checkout from the file itself, not from the
  session's folder, so a session standing in the main checkout that edits a
  file inside a worktree is shown that file's items.
- After the blind review: `facts check` counts a guard as removed only when
  it was there at the branch's base, or in any commit the branch made, and is
  gone now; with no base to compare with it exits 1 and names `--base`; one
  the branch never had is listed under `not_on_branch` and stops nothing (the store is shared, so
  another worktree's new guard is missing here). `confirm` refuses a
  behaviour whose guard is not there. `reopen` restores the status the item
  had before closing (`closed_from`). `about` takes a folder. `se cases`
  counts a case id only in a test file (test or spec in its path) and exits
  2 on any line under a step that holds a case id and is not a case line;
  an id counts only on a line the branch added. With no `--base`, `check` compares with
  the branch `origin/HEAD` names, then `origin/main`, `main`,
  `origin/master`, `master`. Inside a submodule the store is the
  submodule's own; a bare repository is refused.
- Later rounds: the hook also speaks on a shell command that names a file
  (a live run showed a builder appending with `echo >>` and seeing nothing);
  an absolute path is stored relative to the checkout its file is in, or
  refused; an unexpected error exits 2; more spellings of "leave the cases
  files out" are let through for reviewers; `se cases` follows renames and
  ignores whitespace-only changes.
- After an automated security check: the hook never prunes or writes
  through a link. A seen-state folder that is a link is left alone, only
  files the hook made are pruned, and a store reached through a link that
  leaves the checkout is ignored by the hook and refused by the commands
  (`FACTS_DIR` still names a store anywhere).
- After two more findings: the hook shows nothing from a store that git
  tracks, since a cloned repository could ship one and have its items read
  as the owner's word, and it writes no seen-state there. The two reviewer
  agent types are also refused a shell command that runs `facts` or
  `se cases`, by any path, behind `env`, a shell or an interpreter, and
  inside `$( )`, backticks or a subshell.
- Six smaller findings after that: `facts check` fails on a guard that the
  base branch once had and lost (JSON key `lost_on_base`, with the commit),
  and the pr step takes it to the owner, not to a peer; `facts guard --keep`
  leaves intact guards in place, and the pr step uses it; `se cases` runs
  `python3 -I`, stops on any list line under a step that is not a case, and
  never counts a file in a build service's folder; a relative `--about` or
  `--guards` path is read from the current folder, as `facts about` reads
  it; the wired hook does nothing when there is no `python3`.
- A round on those fixes: the tracked-store test matches any case of the
  folder's name; `guard --keep` judges each guard as `check` does, from the
  checkout it runs in, so it works from a linked worktree; the reviewer rule
  knows wrappers with their options (`env -u`, `timeout 5`, `dash -c`, any
  `python*`) and no longer reads quoted text as a command; a guard the base
  branch has again is a note, not a loss.
- One more round: the tracked-store test asks git about `.se` itself, so a
  store shipped as a submodule counts, and it no longer depends on git's
  pathspec settings; the reviewer rule also knows `eval`, shell keywords,
  `-euo` clusters and a second command inside `$( )`; a test file the base
  branch dropped before the item was recorded is not a lost guard (taken out again in step 19);
  `guard --keep` says what it dropped and refuses to guess with no base
  branch; three tests that could not fail now can.
- Creating the store adds `.se/` to the main checkout's `.git/info/exclude`
  when `.se` is not already ignored, so no commit is needed.
- The cases file also carries a `## What already exists` section (one line
  per confirmed behaviour: kept, changed or removed). It lives there, not in
  the plan, because the staff reviewer reads the plan.
- The peer agent is `agents/peer.md`, model `fable`, read-only. Its ruling
  starts with `REMOVAL MAKES SENSE` or `REMOVAL DOES NOT MAKE SENSE`.

## Fit with the project board (2026-12-30)

Main gained the project board (pull request 29) while this branch was open. The owner asked
how this work adds to it, was shown the findings in chat, and decided on 2026-12-30
("Recommendatiosn looks good on all 3", "work inn this worktree"):

1. The knowledge base does not travel with `se board sync`. It stays on this machine.
2. The owner will confirm knowledge items on the board page (the second pull request).
3. "Engineering ready" will also need the case list, as a reason the board prints, not a block
   (the second pull request).

**Why step 13 is needed.** Both features keep their files in `.se/`. Tried together in a
throwaway repository: `se board sync` ran `git add -A` in `.se/`, so a knowledge item and the
hook's "already shown" records reached the `se-board` branch on the remote. After a sync the
folder is a checkout of that branch, so an item pushed there from anywhere arrives in
`.se/knowledge/` and the hook showed it as "confirmed by the owner". The check that stops a
tracked knowledge folder looked only at the main checkout's own index, which never holds `.se`.

**This pull request** (steps 13 to 16): main merged in, the sync overlap closed, the plan skill
one flow, this plan readable on its own card.

**The second pull request** (not in this branch's steps): the card shows what is on record for
its files, how many cases have a test, whether a guard test was removed, and what the work
taught that waits for the owner's yes; the two decisions above; reviewers refused the card
view once it shows knowledge.

Merge of main (`b54a491`): four files conflicted (`scripts/se`, `skills/plan/SKILL.md`,
`README.md`, `CHANGELOG.md`). Both sides are kept everywhere. In the plan skill the board's
bullet about a card's idea stays in step 1 and the old grill bullet is gone, because this
branch made the grill round a step of its own.

## TODO

Wave 1 (try-out, no shipped code): Three unknowns tried first
- [x] 1. Text added by a hook at edit time reaches a builder subagent → verify: a headless run's transcript shows the subagent acting on it, or the fallback is recorded here
  - Yes (Claude Code 2.1.358, 2026-12-29). The builder subagent added the marker line and named the fact in its report. The text arrived with its first Edit, after that edit was composed, so it needed a second edit. Wave 3: deliver on the first Read of a file as well as on Edit and Write.
- [x] 2. A hook can refuse one agent type a path → verify: transcript shows the reviewer refused and the main session not, or the limit is recorded here
  - Yes for Read. Hook input carries `agent_type` (`<plugin>:<agent>`; absent in the main session) and `agent_id`. The reviewer's Read was refused with the hook's reason; the main session read the same file. Limit: for Bash the hook sees only the command text, so `cat secret-cases.md` is refused but `cat secret*` is not. The one-line instruction stays as well.
- [x] 3. A plugin agent set to run on Fable loads and runs on it → verify: plugin validation passes and the run's transcript names the model
  - Yes. `claude plugin validate` passed with `model: fable`; the run's usage lists `claude-fable-5-2` for the subagent.
  - Evidence for 1-3: `scratchpad/tryout/out/` in this worktree (not committed).

Wave 2 (parallel): Working rules, the record and the case check
- [x] 4. The plan flow is objective, homework, grill, findings, conclusion, one write, one page; the stage boundaries name the doc update → verify: wording tests green; the principles file within its byte budget
  - Done. 38 wording tests. The principles file gained its own line, "Discuss first; write docs once concluded.", instead of an entry in the list of boundaries that wait for an explicit go-ahead: the owner decided the session judges the conclusion itself. File is 6,399 of 6,400 bytes.
  - A three-turn trial run (Sonnet) first wrote the plan in the turn that first showed it. The skill now also requires that the owner has replied to the plan as it stands. Rerun: questions, then the plan in chat with nothing written, then one write after "looks right", then a stop for approval. Evidence: `scratchpad/e2e/out/` (not committed).
- [x] 5. `facts` finds, adds, confirms, closes and checks items in the shared ignored folder → verify: its tests green; `check` exits 1 on a fixture that removes a guard test and 0 once the behaviour is closed
  - Done. 188 tests. Lists are stored as JSON arrays so a path may hold a bracket or a comma. On a live fixture, `check` exited 0 on main and 1 on a branch that dropped the guarding test.
- [x] 6. `se cases` fails a step whose case has no test → verify: exits 1 then 0 on a fixture; `se plans` does not list a cases file
  - Done. 56 tests. With no base branch to compare against it exits 1 and says nothing was checked. A cases file in the archive is found like a filed plan.

Wave 3: Plans, builders and the hook use them
- [x] 7. A plan lists what already exists in the paths it touches and carries a case list per step from a blind case hunt → verify: fixture plan run
  - Done as wording: 45 tests. The plan skill asks `facts about` for each path, keeps pitfalls out of the plan, writes the cases file and runs the case hunt blind. The inquisitor and check-sins gained a cases mode.
  - Live: in a trial plan run on a fixture with one confirmed behaviour, the homework named that behaviour and said it would be kept. The case hunt itself was not run live.
- [x] 8. A builder writes one failing test per case first and reports case to test → verify: wording tests; fixture run
  - Done as wording: part of 19 tests. A case the builder cannot make hold is reported as blocked, never dropped or reworded.
  - Live: a builder given three cases wrote one test per case with the case id in it and reported the case-to-test list. Its test run was refused by the trial's own permission list, so "failing first" was not observed; the tests pass when run by hand.
- [x] 9. An agent's first edit of a file with confirmed items shows them once; setup makes the ignored folder → verify: hook tests; `se context` totals unchanged
  - Done. 198 hook tests and 4 wiring tests. Live, with this plugin loaded: a builder was shown the item for a file on its first Read and applied it. `se context` still reports nothing loaded at session start. Setup scaffolds nothing: `facts` makes the folder and its ignore entry on first use. The hook costs about 50 ms a call.
- [x] 10. A pull request that removes a guard test is stopped and a fresh peer agent rules with cited facts → verify: fixture branch stopped; the peer's dispatch carries only the four inputs
  - Done. 54 wording tests. Live: the peer ran on Fable, given the four inputs only, and ruled `REMOVAL DOES NOT MAKE SENSE` with four cited lines on a branch that dropped a test and left the code alone. Its diff command was simplified after that run tripped on the first form. The pr step itself (stop, dispatch, close) is wording and was not run end to end.
- [x] 11. Reviewers are passed nothing from the store or the case lists → verify: dispatch text test
  - Done. The staff reviewer also keeps `*.cases.md` out of the diffs it runs: the file is part of the branch, so a plain diff would have shown it.

Wave 4: Docs and blind review
- [x] 12. README, CHANGELOG and decision entries match what was built; full suite; blind staff review → verify: suite green with no new failure against the baseline; findings fixed or put to the owner
  - Done. Suite: 1,933 pass, 0 fail (1,004 before the build; 14 more are skipped where there is no terminal). `claude plugin validate` passes. Three decision entries.
  - Three blind review rounds, none given the store or the case lists. Round 1: 1 blocker (the removed-guard check also stopped branches that never had the test) and 10 should-fix. Round 2: 0 blockers, 5 should-fix. Round 3: 0 blockers, 2 should-fix, "safe to commit". All fixed test-first, as step 12 cases. That is well over the target of one real problem at first review; this build's case lists were written by the session without the blind case hunt.
  - Left as limits, in the README: a reviewer's search of the whole repository can still show case-list lines; a renamed and heavily rewritten test file counts every line; tests inside source files are not seen as tests.

Wave 5 (parallel): Fit with the project board
- [x] 13. Saving the board to GitHub leaves the knowledge base and the hook's records on this machine, and a knowledge item that arrives from the `se-board` branch is not shown to agents → verify: sync tests and hook tests green; `se cases --step 13` exits 0
  - Done by one builder in four passes, 19 cases. Sync stages everything and then takes a knowledge folder back out, its name folded the way the file system folds it (a capital K, the Kelvin sign), whatever git's pathspec settings say. The hook, `facts about` and `facts check` do nothing with a knowledge folder the board's checkout tracks, as with one the project tracks. Sync says in one line when the branch carries such a folder.
  - Beyond the step as first written: `facts about` and `facts check` go quiet on any tracked store (the plan skill's homework and the pr step run them, so a planted item reached an agent that way); sync needs python3; sync stops, pushing nothing, when a file the branch carried was changed here and the branch moved on, or when the branch brings a file under the name of one of the owner's own.
  - A first version stashed a changed carried file around the rebase. The review showed a stash that cannot be put back reported as a clean sync, with conflict markers left behind. It was replaced by the plain stop.
- [x] 14. A test file run by itself never writes to the real list of projects → verify: `se cases --step 14` exits 0
  - Done by the session, not a builder (one line and one test). Each of this branch's nine test files was run alone with a throwaway home folder: only `tests/test-se-cases.sh` wrote a list there. It now sets `SE_HOME` as main's test files do. The case was narrowed to that file; no script can tell in general which test files run `se` inside a repository.
- [x] 15. The plan skill is one flow with the board: a card's idea is the objective and the grill round still runs → verify: wording tests green; `se cases --step 15` exits 0
  - Done. Three sentences changed: a card's idea is the objective and the grill round still runs; two places that called the status view "the board" now say "the status view". 12 wording tests.
- [x] 16. This plan opens in plain words, has a plain test plan and a title on every wave → verify: `se board card right-first-time` prints them

Wave 6: Docs and blind review of the fit
- [x] 17. README, CHANGELOG and one decision entry say that the knowledge base stays on this machine; full suite; blind staff review → verify: suite green; findings fixed or put to the owner
  - Done. Two blind review rounds by the staff reviewer, given the change and this plan, not the case lists or the knowledge base. Round 1: no blocker, 3 should-fix (the stash above; `facts check` still read a carried store; the Kelvin-sign folder was matched on the read side only) and 3 consider. All fixed, tests first. Round 2: no blocker, no should-fix, 3 consider (two git pathspec settings broke the unstage step; three behaviours had no test that fails without them; one README sentence). All closed; each of the three new tests was shown to fail with its protection removed. The fixes of round 2 were checked by the suite, not by a third review.
  - Left as it is, outside this change: on main, `se board sync` prints one raw git line under `GIT_LITERAL_PATHSPECS=1` and still works; some test starts the real `claude` program with the caller's home folder (seen by the reviewer, not traced).

Wave 7: Findings from the review of the pushed branch
- [x] 18. A knowledge folder tracked under a name that only folds to `.se` is not shown; `facts check` stops with exit 2 when tracked files and the owner's own items are mixed; a reviewer's `bash -c 'X=1 facts list'` is refused → verify: `se cases --step 18` exits 0; suite green
  - Done. Findings pasted by the owner on 2026-12-30, each reproduced first. Tracked names are folded before they are compared with `.se`; `facts check` exits 2 on a store that mixes tracked files with the owner's own items; a reviewer's shell line that opens with an assignment, or has no space between its commands, is refused. Not done here: a guard removed on the base branch by a commit dated before the item still passes (the owner's call on how), and the other reviewer-block gaps of that round, whose list this session was not given.
  - A blind review of that fix found no blocker and seven gaps around it, all closed test-first (cases C18.13 to C18.19): a knowledge folder that is its own git checkout; the exit 2 line now names the tracked path; git runs without the caller's four pathspec settings; an assignment from a command substitution; unusual space characters; items staged but never committed stay the owner's; a test for each failed git listing. Left as documented limits: a pulled file under an item's exact name replaces it, and a reviewer line built to get round the block (`X=$(a; b) facts list`) still can. The second round's fixes were checked by tests and by undoing each one, not by another review.
- [x] 19. `facts check` fails on a guard the base branch once had and no longer has, whatever the date of the commit that removed it → verify: `se cases --step 19` exits 0; suite green
  - Done. The owner's decision of 2026-12-31: the date rule is out. A guard the base branch once had and no longer has fails, whenever the commit that removed it was made. The accepted cost: a test the base branch dropped long ago, written again under the same name in one worktree, fails on other branches until that worktree merges. A blind review added one gap, closed: a guard reached through a linked folder is followed as the link stood at the fork. Left as a limit: a link the base branch removed together with the test.
- [x] 20. `facts check` runs nothing that a folder shipped inside `.se` names in a git config → verify: `se cases --step 20` exits 0; suite green
  - Done. Not in the owner's list: an automatic security check on the pushed commit of step 18 flagged it, and it was reproduced first. Files shipped inside `.se` that give it the shape of a git repository got a command from their `config` run by `facts check`. Now git is not asked from inside a folder that holds a `HEAD` entry, every git call refuses a repository found that way, and facts asks git from the nearest folder that holds a `.git` entry.
  - A blind review of the first fix found one regression and three gaps, all closed test-first: a setting that stopped git fetching made a lost text guard pass in a partial clone (taken out again); the same shape shipped in an ordinary folder hid the owner's items from the hook for files under it; the exit 2 line said the folder held the owner's items when it could not tell; an old git could still be made to run a command from such a folder. One more from the builder's notes: a repository named by `GIT_DIR` is still found. The second round was checked by tests, by undoing each fix and by the full suite (3,150 pass), not by another review.
- [x] 21. Findings of the whole-branch review before the pull request → verify: `se cases --step 21` exits 0; suite green
  - Done by the session, not a builder (three small changes, tests first). No blocker. The board counted a cases file filed in the archive as an earlier finished plan: it no longer does. The README's way out of the exit 2 stop left a shipped item in the folder as the owner's word: it now says to read each tracked file and delete the ones you did not write. One line in the link-walking code had no test that fails without it: it has one now (C19.5). The README also says that the Codex second opinion reads the case lists and the knowledge folder.
  - Put to the owner, not changed: reviewers are refused the whole `.se/` folder, epics included, where the plan names the knowledge folder and the case lists; `facts add` and `facts confirm` say nothing when the project tracks something under `.se/`, so the first word is the exit 2 at the pull request step.
- [x] 22. Board reads that meet a lock left by a dead run give every card one id → verify: `se cases --step 22` exits 0; the `test` check passes on Linux
  - Done by the session at the owner's word, after this pull request's first Linux run failed two checks that `main` fails too. Not this branch's code: the board's id lock let a waiter move a new owner's lock aside for a moment, and a third took it in that gap, so two handed out ids at once. Reproduced here with eight reads at once (8 bad rounds of 15). Now one waiter at a time removes a stale lock and looks again once it is alone (0 bad rounds of 55).
