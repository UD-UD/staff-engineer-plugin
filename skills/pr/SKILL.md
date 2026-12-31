---
name: pr
description: Pull request - "open a PR", the branch is "ready for review", or any PR preparation. Self-reviews the full branch diff first, then writes a why-focused description with verification steps, risk callouts, and reviewer guidance.
---

# Pull Request Preparation

A PR is a request for a colleague's time. The author's job is to make review
fast: explain why, surface the risk, and arrive pre-reviewed.

## Process

### 1. Self-review first

Review the **full branch diff against the base branch**
(`git diff <base>...HEAD -- . ':(exclude)*.cases.md'`, which keeps the case
lists away from the reviewer), not just the last commit — use the plugin's
`review` skill / staff-reviewer agent for this, without its Codex offer —
step 3 makes one combined offer instead. Never pass the reviewer the
session's reasoning or why the author believes it works. Fix blockers before
opening the PR. A PR opened with known defects wastes the reviewer's pass.

Once the reviewer's report is in hand, capture what was learned. Propose
each should-fix finding as a pitfall, and each new behaviour, with the test
that guards it, as a behaviour. Write them as candidates:

```
"${CLAUDE_PLUGIN_ROOT}/scripts/facts" add --kind pitfall|behaviour --id <id> \
  --about <path glob> --evidence <finding or commit> [--guards <test path::text>] "<claim>"
```

Show them to the user in chat, at most 15 at a time, and run
`facts confirm <id>` only for the ones the user says yes to. Nothing from
this is ever passed to a reviewer.

**Done when:** the reviewer's report is in hand, every Blocker is fixed, and
what was learned has been put to the user.

### 2. Sanity-check the branch

- All tests pass locally; state which suite you ran.
- No leftover debug output, commented-out code, or unrelated formatting churn
  in the diff.
- Commits tell a readable story; squash pure fixup noise if the project's
  workflow allows it.
- Every file the plan promised is in the branch: run
  `"${CLAUDE_PLUGIN_ROOT}/scripts/se" deliverables`. It reads the
  `deliverable: <path>` on the plan's checklist lines and exits 1 when one
  is `missing`, `empty`, `uncommitted` or `bad`. Produce or commit what it
  names, or take it to the user; never open the PR around it.
- The decisions this branch records are in shape: run
  `"${CLAUDE_PLUGIN_ROOT}/scripts/se" decisions check`. It exits 1 on a new
  entry over 40 lines, a bad file name, a `Replaced by:` that points nowhere,
  or a new entry in `docs/decisions.md` once `docs/decisions/` exists. Shorten
  an entry by moving test results and build notes to the plan file, never by
  dropping the why.
- Every case has a test: run `"${CLAUDE_PLUGIN_ROOT}/scripts/se" cases`. It
  exits 1 on a case id that no line the branch added to a test file names, and 2 on a malformed cases
  file. Write the missing test or fix the file, and open no pull request while
  either exits non-zero: this check or the next one.
- No confirmed behaviour lost its test: run
  `"${CLAUDE_PLUGIN_ROOT}/scripts/facts" check`. Exit 2 is a broken store
  file, or a knowledge folder the check cannot take as the user's own
  (tracked files beside the user's own items, or a `HEAD` file that came
  with the repository): fix the file it names, or show the user its line
  and stop. Exit 1
  means the branch removed a test that guards a confirmed behaviour. For
  each entry in `removed_guards`
  (`"${CLAUDE_PLUGIN_ROOT}/scripts/facts" check --json`), dispatch a new
  `peer` agent, never the agent that reviewed the branch, with exactly four
  inputs: the behaviour (its id and claim), its evidence, the removed guard
  (and whether the file or the text is gone), and the diff command. The
  evidence is that item's in `facts list --json`; the diff command is
  `git diff <base>...HEAD -- . ':(exclude)docs/plan'` run from the repository
  root, which leaves the
  plan files out. Never pass it the session's reasoning, the plan or the
  review. A ruling with no cited `file:line`, or with neither verdict as its
  first line, counts as `REMOVAL DOES NOT MAKE SENSE`.
  `not_on_branch` entries are guards this branch never had: they stop
  nothing and need no ruling.
  `lost_on_base` entries are guards that were on the base branch and were
  removed there, past this step. This branch did not remove them, so no
  peer is asked: show the user each one with its commit. The ways forward
  are theirs: restore the test, point the behaviour at another test
  (`facts guard <id> --keep --guards ...`), or close it (`facts close`).
  When a test of that name was written again in a worktree that has not
  merged yet, merging that one clears it.
  If the check says nothing could be compared, run it again with
  `--base <base>`, and give `facts guard --keep` the same `--base`.
  - On `REMOVAL MAKES SENSE` (for every removed guard of that behaviour),
    carry the ruling into the PR's Risk section, and:
    - if the ruling has `STILL GUARDED BY:` lines, the behaviour stays and
      only its guard changes: run
      `"${CLAUDE_PLUGIN_ROOT}/scripts/facts" guard <id> --keep --guards "<path>::<text>" --by peer --why "<its line for the owner>"`,
      with one `--guards` flag per `STILL GUARDED BY:` line;
      `--keep` leaves the guards that are still there in place;
    - otherwise the behaviour is gone on purpose: run
      `"${CLAUDE_PLUGIN_ROOT}/scripts/facts" close <id> --by peer --why "<its line for the owner>"`.
  - On `REMOVAL DOES NOT MAKE SENSE` the pull request stays stopped: show the
    user the ruling. The ways forward are to restore the test, or the user's
    own decision to close the behaviour (`facts close <id> --by owner
    --why "<their reason>"`). Never open the PR around it.

**Done when:** tests pass, the diff is clean, the commit history reads
well, and `se deliverables`, `se decisions check`, `se cases` and
`facts check` exit 0.

### 3. Offer a sin check (+ Codex)

Offer an adversarial pass in one line: "Want me to check this branch for
sins before the PR?" When `"${CLAUDE_PLUGIN_ROOT}/scripts/se" codex` prints
`codex: ready` and `git status --porcelain` is empty, make it the one
combined offer instead: "Check this branch for sins? (+ Codex second
opinion — Codex/OpenAI gets the diff and can read any file in this repo,
including gitignored ones like `.env`)". The user may take either, both, or
neither; otherwise say nothing about Codex.

- **Codex half:** start it first, in the background, as the `review`
  skill's "Codex second opinion" section runs it for the current branch
  against its base (`--base <base>`, same run contract). Make no edits
  until it is collected.
- **Check-sins half:** call the Skill tool with `"check-sins"` in change
  mode, passing the Codex result path when both were taken, so its points
  join the sins' act / accept / reject round. When only Codex was taken,
  verify its points as `review` does and run that round yourself.

Items the user chooses to act on are fixed (back to step 1 for the new
commits); items accepted as risk are carried into the Risk section —
including any already in the plan file's `## Accepted risks` from an
earlier run. Any plan-file edit this step makes is committed before moving
on, so step 2's clean-diff check still holds.

**Done when:** the user has skipped it, or every sin and `[codex]` point
has the user's decision.

### 4. Write the description

Title: conventional-commit style, imperative, specific.

Body structure:

```
## What
One paragraph: the change at the level a reviewer needs.

## Why
The problem or goal driving it. Link the issue/ticket if one exists.

## How to verify
Exact steps or commands a reviewer can run to see it working.

## Risk
What could break, what to watch after merge, any rollback note.
Migrations, config changes, and compat concerns go here explicitly.
Sins accepted as risk (step 3, or the plan file's `## Accepted risks`) are
named here.
Behaviours closed by a peer ruling (step 2) are named here with the reason,
and how to overrule: `facts reopen <id> --why "…"`.
```

Include screenshots or before/after output for anything user-visible.

When the project uses the board (`.se/epics` exists in the main checkout) and
the branch is one of its cards
(`"${CLAUDE_PLUGIN_ROOT}/scripts/se" board card <worktree name>` prints it),
name the card's id in the description. For follow-ups left out of this PR, offer
in one line to put them on the board; on the user's yes run
`"${CLAUDE_PLUGIN_ROOT}/scripts/se" board add --details "Found while working on
<id>: <what and why>" -- "<the follow-up>"`.

**No AI attribution anywhere in the PR**: no "Generated with Claude Code"
footers, no session links, no co-author credits — even when tool defaults
append them. The PR is authored by the user alone.

**Done when:** the body has What, Why, How to verify, and Risk, with no AI
attribution.

### 5. Guide the reviewer

Name the one or two files where the real decision lives and what kind of
scrutiny you want ("the retry logic in `sync.ts` is the risky part"). If a
change is large but mechanical, say which parts are mechanical so the
reviewer can skim them.

**Done when:** the reviewer knows where to look first and what to skim.

### 6. File the plans, then open it

Opening a PR is outward-facing and is its own stage gate: show the title,
the body, and the plans this PR will file (below), and **wait for the user's
go-ahead** before creating it. Then:

1. **File the plans** in the branch's last commit, so `docs/plan/` keeps
   only live plans and nothing is ever committed to main for it. Move the
   branch's own plan (`docs/plan/<branch>.md`, the name the `plan` skill
   gave it) and every `file` line of `"${CLAUDE_PLUGIN_ROOT}/scripts/se"
   plans` — finished plans whose branch merged or is gone — into
   `docs/plan/archive/` with `git mv` (create the folder first). For each
   plan, its cases file (`docs/plan/<branch>.cases.md`), when there is one,
   moves with it. Commit
   them alone: `docs: file finished plans into docs/plan/archive/`. An
   `ask` line (a plan left with open items) is shown to the user, never
   moved. Plans are filed, never deleted, and stay editable in the archive;
   the board, the teardown gate and reviewers read them there.
2. Push, and open the PR with the `gh` CLI when available. Target the
   project's default base branch unless told otherwise. Open as a draft
   when the work is explicitly work-in-progress; otherwise
   ready-for-review.

   In a Claude Code plugin's own repo the git guard makes `gh pr create`
   ask the user first when files an installed copy runs changed since the
   last `v*` tag and `plugin.json` still carries that tag's version:
   installed copies update only when the version changes. Say which case
   this is before running it — one part of a release that bumps later (the
   user approves the prompt), or a forgotten bump (bump it and commit
   first). A marketplace entry whose version differs from `plugin.json` is
   refused outright; make them the same.

**Done when:** the user has said go, the plans are filed in the branch's
last commit, and `gh pr view` shows the PR.
