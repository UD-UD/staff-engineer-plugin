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
(`git diff <base>...HEAD`), not just the last commit — use the plugin's
`review` skill / staff-reviewer agent for this, without its Codex offer —
step 3 makes one combined offer instead. Never pass the reviewer the
session's reasoning or why the author believes it works. Fix blockers before
opening the PR. A PR opened with known defects wastes the reviewer's pass.

**Done when:** the reviewer's report is in hand and every Blocker is fixed.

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

**Done when:** tests pass, the diff is clean, the commit history reads
well, and `se deliverables` and `se decisions check` exit 0.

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
   `docs/plan/archive/` with `git mv` (create the folder first), and commit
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
