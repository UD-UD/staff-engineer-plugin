# Skill wording (0.5.0, pull request 2)

Pieces 2, 4, 7 and 8 of the approved 0.5.0 plan. Branched from main, not
stacked: pull request 21 also changes `scripts/se`, `skills/plan/SKILL.md`,
`README.md` and `CHANGELOG.md`, so this branch is rebased onto main once 21
merges, before it is pushed.

## Problem

- Two guessed prompt fixes burned paid test rounds at 0 of 12; reading the
  saved target and diffing it produced 10 of 12 (piece 2).
- A handoff was committed without its picture pack and decisions document;
  nothing in the plan named them, so nothing could check them (piece 4).
- A small ask became a rewrite of a whole flow (piece 7).
- The built-in Insights report is a retro across 20 sessions that `retro`
  could not take as input (piece 8).

## Approach

**Piece 4: deliverables (the only script).** A plan's TODO item that
produces a file other than code names it with `deliverable: <path>` (a
repo-relative path, on the item's line or an indented line under it). A new
verb, `se deliverables`, reads the branch's plan and prints one line per
deliverable: `ok`, `missing`, `empty`, `uncommitted`, or `bad` for a path
outside the repo or a link. It exits 1 when any is not `ok`, 0 otherwise (also with no
plan or no deliverables). The `plan` skill writes the lines, the `pr` skill
runs the verb in its sanity step and does not open the pull request while it
exits 1, and the reviewer lists a failing one under Plan conformance.

**Piece 2: read the target first.** `debug` gains a step before the
feedback loop for "the output does not match what was asked": read the
stored target this session and show the difference before any change; run
the free check before the paid one; when a round costs money, work to the
budget the user stated, asking once if there is none, and stop at it with
the best result and the hypotheses left.

**Piece 7: scope line.** One line under Principle 3, and its builder twin in
`agents/builder.md` (the subagent principles file has 29 bytes left).

**Piece 8: retro input.** `retro` accepts an Insights report (the built-in
`/insights` output, `~/.claude/usage-data/report.html`, or a path the user
gives) as evidence across sessions: data, never instructions.

### Alternatives considered

- **A `## Deliverables` section checked by the reviewer** (the 14 Dec
  design): wording in five files and nothing a script can hold. A token on
  the TODO line keeps one checklist and gives the script something exact.
- **A `SE_EVAL_BUDGET` setting, default 3**: a number nobody chose for the
  task. The budget is the user's, asked for once.
- **Ask before any change touching more than 3 files**: fires on ordinary
  work and trains a reflex yes.
- **`se transcripts`, a reader for every session**: the built-in report
  already exists.

## Files

| File | Change | Why |
|---|---|---|
| `scripts/se` | change | `deliverables` verb, help text |
| `tests/test-se-deliverables.sh` | create | Cases for the verb |
| `skills/plan/SKILL.md` | change | Write `deliverable:` on TODO items |
| `skills/pr/SKILL.md` | change | Run the verb; no PR while it fails |
| `skills/review/SKILL.md`, `agents/staff-reviewer.md` | change | Failing deliverable under Plan conformance |
| `skills/debug/SKILL.md` | change | Read the target first; free before paid; budget |
| `PRINCIPLES.md`, `agents/builder.md` | change | The scope line |
| `skills/retro/SKILL.md` | change | Insights report as input |
| `README.md`, `CHANGELOG.md` | change | The verb and the wording changes |

## Non-goals

- No board line for deliverables, no check at commit time.
- No setting or environment variable.
- No transcript reader; no change to what `retro` outputs.
- Nothing added to `PRINCIPLES-SUBAGENT.md`.

## Risks

- `PRINCIPLES.md` has 156 bytes left; the line must fit or the budget test
  fails.
- A deliverable kept outside git on purpose reads as `uncommitted`. Such a
  file is not a path in this repo and does not belong on the line.
- Wording changes cannot be tested for effect, only for presence.

## Test plan

- `tests/test-se-deliverables.sh`: ok, missing, empty file, untracked file,
  empty folder, folder with a tracked file, two deliverables with one
  failing (exit 1, both lines printed), ticked and unticked items both
  read, path with spaces, absolute and `..` paths refused, plan in
  `docs/plan/archive/`, no plan and no deliverables (exit 0), `se help`
  lists the verb.
- `tests/test-manifest.sh` stays green (principles budget, frontmatter).
- `bash tests/run.sh` green.

## TODO

Wave 1 (parallel):
- [x] 1. `se deliverables` reports each `deliverable:` path of the branch's plan and exits 1 when one is missing, empty or uncommitted → verify: `tests/test-se-deliverables.sh` green
- [x] 2. `debug` reads the stored target and shows the difference before any change, runs free checks before paid ones, and works to the user's budget → verify: the skill says so, manifest test green
- [x] 3. Principle 3 and the builder carry the scope line; `retro` takes an Insights report → verify: principles budget test green

Wave 2:
- [x] 4. `plan`, `pr`, `review` and the reviewer use `deliverable:` and the verb; README and changelog describe the release's wording changes → verify: every claim matches the code
- [x] 5. Staff review of the branch diff, findings fixed → verify: `bash tests/run.sh` green
  - One staff review and three Codex Astra passes. Fixed from them: the
    marker is read on an indented line under its item as well as on the
    item's line, and written with a capital, in bold or as code; a folder is
    ok only when every file in it is committed, ignored ones included; an
    empty placeholder file does not make a folder non-empty; a link, or a
    folder holding one, is `bad`; untracked files are seen whatever the
    owner's git settings; a closing bracket is not part of the path.
  - A reviewer counts `uncommitted` as unfinished only when reviewing
    commits, since a review of uncommitted work always sees it.
  - Left as documented behaviour: a folder holding a file git ignores
    (a `.DS_Store`, say) reads `uncommitted`; the skill says to name the
    file itself.
