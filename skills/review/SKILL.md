---
name: review
description: Review - "review this", "check my changes", "look at this diff", before committing, or before opening a PR. Staff-engineer review of the working diff or a commit range - correctness, error handling, silent failures, security, naming, needless complexity - verified, ranked findings plus plan conformance.
---

# Staff-Engineer Code Review

Review code the way a staff engineer reviews a teammate's PR: assume the author
is competent, hunt for what actually breaks, and stay quiet about what a
formatter or linter would catch.

## Scope

1. Default scope is the uncommitted work: `git diff` plus `git diff --staged`,
   and any untracked files that belong to the change (`git status`).
2. If the user names a branch, commit range, or PR, review that instead
   (`git diff <base>...HEAD`, or `gh pr diff <number>`).
3. If the diff is empty, say so and ask what to review — do not review the
   whole repository unprompted.

## Fresh eyes

If you wrote the code under review in this session, delegate the review to the
**staff-reviewer** agent bundled with this plugin, passing it the exact scope
(diff command or range). Never pass the session's reasoning, the conversation,
or why the author believes it works. A one-line statement of what was asked
for is fine; why it works is not. Reviewing your own code in the same context
inherits your own blind spots. If the agent is unavailable, review inline but
re-read each changed file from disk rather than trusting your memory of it.
Also pass the reviewer nothing from the knowledge store (no `facts` output),
no case list, and no findings from an earlier review.

## What to look for, in priority order

1. **Correctness** — logic errors, off-by-ones, broken edge cases (empty,
   null, zero, huge, concurrent), wrong assumptions about inputs.
2. **Silent failures** — swallowed exceptions, ignored return values, fallback
   values that mask real errors, catch blocks that log-and-continue where the
   operation cannot actually continue.
3. **Error handling** — missing handling on IO/network/parse boundaries;
   errors surfaced with enough context to debug.
4. **Security** — injection, unvalidated input crossing a trust boundary,
   secrets in code or logs, unsafe deserialization.
5. **Contract breaks** — changed behavior that existing callers or tests
   depend on; API/schema changes without migration.
6. **Docs drift** — the diff removes or renames something the living docs
   still name. List what it removes or renames: files
   (`git diff --name-status -M` over the same scope), commands (package
   scripts, CLI verbs and flags, make targets), settings and environment
   variables. Grep the living docs — README, `CLAUDE.md`, `.claude/rules/`,
   `docs/architecture/`; never `docs/plan/` or the decision log
   (`docs/decisions/`, `docs/decisions.md`), which record history — for each,
   and report every leftover as `doc:line`. For a doc the diff itself edits,
   check every command it names exists. When the diff touches `CLAUDE.md`,
   `CLAUDE.local.md` or `.claude/rules/`, run
   `"${CLAUDE_PLUGIN_ROOT}/scripts/se" context` and report what it flags.
7. **SOLID violations** — a class/module taking on a second responsibility,
   substitution-breaking subtypes, high-level code newly depending on
   concretions. Flag clear violations that will hurt maintenance, not
   textbook purity; note that intentional, user-approved deviations are fine.
8. **Weak or weakened tests** — tests in the diff that can't meaningfully
   fail (no real assertions, over-mocked to the point of testing the mock),
   and any existing test the diff loosened, skipped, or deleted to get green.
9. **Over-engineering** — abstractions with a single caller, speculative
   "flexibility" or configurability nobody asked for, error handling for
   impossible scenarios, 200 lines where 50 would do. Simplicity test: would
   a senior engineer call this overcomplicated?
10. **Non-surgical changes** — changed lines that don't trace to the change's
    stated intent: drive-by reformatting, "improved" adjacent code or comments,
    refactors of things that weren't broken. Also the reverse: orphans the
    change created (imports, variables, functions it made unused) but left
    behind.
11. **Naming and clarity** — only when a name is misleading, not merely
    imperfect. Code should be respected by its next reader, human or agent:
    if it needs a comment to explain *what* it does, that's a finding.

## Verification before reporting

Every finding must survive this test: *can you state concrete inputs or state
that produce the wrong outcome?* Read the surrounding code — callers, callees,
existing guards — before claiming a bug. Drop anything speculative. A short
list of real problems beats a long list of maybes.

## Report format

Rank findings by severity:

- **Blocker** — will break in realistic use; must fix before commit.
- **Should fix** — real defect or debt, but not release-blocking.
- **Consider** — simplification or clarity improvement; at most a few.

Each finding: `file:line`, one-sentence defect statement, the concrete failure
scenario, and a suggested fix. Compact, not narrated:

❌ "This function might have an issue with how it handles empty inputs — it
could potentially be worth considering whether a guard clause would make
this more robust."
✅ `sync.ts:142 — empty batch skips the flush guard — a consumer polling an
empty queue never commits its offset — add the length check before
early-return.`

If nothing survives verification, the entire report is one line: "No
findings survived verification. Riskiest area: <area> — <why>." An empty
review should still tell the user where you looked.

Report first; apply fixes only when the user asks.

For findings the user chooses to leave for later, offer in one line to put them
on the board; on the user's yes run `"${CLAUDE_PLUGIN_ROOT}/scripts/se" board
add --details "Found while working on <id>: <what and why>" --
"<the follow-up>"`.

## Plan conformance

Separately from severity-ranked findings, check the diff against the plan
for the branch under review: locate `docs/plan/<branch>.md` (branch with
`/` replaced by `-`, falling back to the fully flattened form — every
character outside `[A-Za-z0-9._-]` replaced by `-`; the same names under
`docs/plan/archive/` once the PR step has filed it), or the plan path the
caller named directly. If found, report which TODO items are unfinished,
which diff changes no TODO item asked for (checked against the plan's
Non-goals), and which ticked items don't actually do what the step says.
When the branch under review is the one checked out, also run
`"${CLAUDE_PLUGIN_ROOT}/scripts/se" deliverables` and list its `missing`,
`empty` and `bad` lines as unfinished. An `uncommitted` line is unfinished
only when the review is of a commit range or a whole branch; in a review
of uncommitted work it is expected. Pass the output along when delegating. If
no plan file exists, say so in one line — "No plan file for <branch>;
conformance not checked." — rather than inventing requirements from the
code. This never gets merged into or ranked against Blocker / Should fix /
Consider; see `agents/staff-reviewer.md` for the full procedure and report
shape.

When the report has substance (any blocker or should-fix), also delegate to
the `explainer` agent to publish it as a plain-English artifact page — each
finding stated in simple words with its real-world consequence — and share
the link. Include the Plan conformance block in the hand-off when it has
content. The terminal keeps the compact `file:line` version; the artifact is
the one a human reads end to end.

## Codex second opinion

Only when `"${CLAUDE_PLUGIN_ROOT}/scripts/se" codex` prints `codex: ready (...)`
and exits 0 — the plugin's own copy, because `se` on PATH can be an older
checkout with no `codex` verb, which would silently hide the offer. When the
`pr` skill is the caller, skip this offer: `pr` makes one combined offer at
its step 3. Otherwise say
nothing about Codex.

Once the first review is done — delegated to staff-reviewer or done inline —
present that report as above but mark its verdict line *provisional*, then
offer in one line, naming what leaves the machine: "Also get a Codex second
opinion? (Codex/OpenAI gets the diff and can read any file in this repo,
including gitignored ones like `.env`)". Never automatic; declining is the
off switch, and the verdict then stands as given.

Codex can review only two scopes: uncommitted work (`--uncommitted`) and the
current branch against its base (`--base <base>`) — the latter only when
`git status --porcelain` is empty, because with a dirty tree a `--base`
review also reads the uncommitted edits and
reviews a different diff from `git diff <base>...HEAD`. For a commit range,
another branch, a PR, or a branch review on a dirty tree, make no offer —
say in one line which of those it is and why.

Run contract:

1. Remove any old result file first, so a stale one is never read.
2. Run it in the background through `codex exec review`, which saves only
   Codex's final answer (plain `codex review` prints its whole working log):
   `codex exec review -c sandbox_mode='"read-only"' --uncommitted -o
   scratchpad/codex-review.md` (or `--base <base>` in place of
   `--uncommitted`).
3. Collect the task and check its exit status. Read the result only if this
   run wrote it.
4. Any failure is reported as `Codex failed: <reason>` — never as "no
   findings".
5. Codex reads the live tree, so make no edits to it — fixes for the first
   report included — until the run is collected; otherwise its findings cite
   lines that no longer exist.

Codex findings arrive as an addendum to the first report, not a rewrite of it.
Each one must pass "Verification before reporting" like any other finding and
is tagged `[codex]`. A finding that duplicates one already reported is noted
"both models found it" instead of repeated. If nothing survives, say "Codex:
no findings survived verification." Re-publish the explainer page with the
addendum included, or publish one now if the first report had none and the
addendum has a finding.

If the user accepted the second opinion, end with the final one-line verdict
after the addendum, restating or overturning the provisional one.
