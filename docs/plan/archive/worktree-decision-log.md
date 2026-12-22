# Plan: a decision log that stays usable as a project grows

Status: approved by the owner on 2026-12-23, with a 40-line limit that stops the PR. All waves in one go.
Written 2026-12-23.

## Problem

`docs/decisions.md` is one file that every decision is appended to. Measured on 2026-12-23:

| | se plugin | fancy-chat |
|---|---|---|
| Size | 25 KB | 1.2 MB, 16,688 lines |
| Entries | 13 | 416 (125 of them dated December) |
| Median entry | 27 lines | 35 lines |
| Entries over 40 lines | 3 | 162 |

What this costs: an agent cannot read fancy-chat's file in one go; 228 of its 779 commits in the
last 90 days touched the one file, so parallel branches can conflict in it; and `/se:plan`'s step
"grep for Rejected" returns 280 lines there.

Why it grows:

1. **fancy-chat's own CLAUDE.md orders entries that are not decisions.** It asks for one on every
   seam change (lines 24-26, and rule 1) and says a bug's fix "belongs in `decisions.md`" (line 40).
   That overrides se's three gates (hard to reverse, surprising, a real trade-off).
2. se states the gates but nothing checks the length of an entry.
3. se's layout offers a single file and no way to look things up except grep.

**Done means:** an agent finds the relevant decisions in a 416-entry project with one command and
opens only those; two branches adding decisions do not touch the same file; an over-long new entry
is reported before a PR; no existing text is lost.

## Assumptions

- Decisions stay in git, next to the code, as Markdown.
- Existing entries start with `## YYYY-MM-DD — title`. Checked: true for all 429 entries in both
  repos, and no such heading sits inside a code block.

## Approach

### Chosen: one file per decision, plus a zero-LLM `se decisions` verb

- **Layout:** `docs/decisions/<date>-<short-title>.md`, one decision each, same three parts as today
  (Decided, Why, Rejected).
- **`se decisions [--all] [words]`:** newest first; every word must appear in the entry, in any case.
  Prints date, title, path, and the matching Rejected line when there is one. Title matches come
  first. Shows 20 and says how many more there are. No words: the 20 newest. It reads **both** the
  folder and an old single `decisions.md`, so it helps fancy-chat before anything there is moved.
- **File names:** the date, then the first 8 words of the title in lower case, with everything except
  letters a-z and digits turned into `-`. A second entry with the same name gets `-2`. A name is bad
  when it does not have that shape or its date differs from the date in the entry's title.
- **`se decisions check`:** reports four problems and exits 1 on any. The `pr` skill runs it.
  - An entry over 40 lines, only when the entry is new: its title line is not in the base branch's log
    (old file or folder). Moving an old entry, or adding `Replaced by:` to one, never counts as new.
  - A bad file name.
  - A `Replaced by:` that points to no file.
  - A new entry added to the old file after the folder exists. Old entries still there are fine, so a
    project that never runs `split` keeps passing.
  The file-name and `Replaced by:` problems are checked on files this branch adds or changes.
- **`se decisions split`:** moves each entry of `decisions.md` into its own file. Text is unchanged
  except relative links, which gain one `../`. Before the original is touched, it reads every new file
  back, undoes the link change, and compares it with the original entry, and checks that the count
  matches. Any mismatch: it stops, removes the files it wrote, and leaves the original as it was.
  Text above the first entry stays in `decisions.md`, followed by a short pointer to the folder. Safe
  to run again, which is how an entry merged in later from an older branch is moved.
  Entries are then listed by date; the order of entries from the same day is not kept.
- **Replaced decisions:** a `**Replaced by:** <file>` line under the title. Hidden from normal results,
  shown with `--all`. Nothing is deleted.
- **What belongs where**, stated in `plan` and `setup`: a choice between real alternatives goes in the
  decision log; test results and build notes go in the plan file; a bug fix goes in its commit and
  regression test; how the system works now goes in `docs/architecture/`.

### Alternatives considered

- **Archive by month or year.** Smallest change, but August alone in fancy-chat is 360 KB, branches
  still share the current file, and a search still has to cover every archive.
- **Keep one file and add only the search verb.** Solves finding, not conflicts or growth. It is step 1
  of the chosen approach, so stopping there stays possible.
- **A committed index file.** Every branch would edit it, which brings the conflicts back. The verb
  builds the list each time instead.
- **Have a model summarise old entries.** Costs money, and can lose the reason a choice was made.

## Files touched (se plugin)

- `scripts/se` — the `decisions` verb and its help text.
- `tests/test-se-decisions.sh` — new.
- `skills/plan/SKILL.md` — look up with the verb; what belongs in the log; one file per decision.
- `skills/setup/SKILL.md` — new layout, template, and an audit step: find project rules that order an
  entry for every fix, and propose a rewording.
- `skills/pr/SKILL.md` — run `se decisions check`.
- `skills/check-sins/SKILL.md`, `skills/handoff/SKILL.md`, `skills/review/SKILL.md`,
  `agents/inquisitor.md`, `agents/staff-reviewer.md`, `PRINCIPLES.md` — the new path. PRINCIPLES.md has
  43 bytes left in its budget, so there it is a like-for-like swap.
- `skills/setup/templates/context-budget.test.mjs` — a comment.
- `README.md`, `CHANGELOG.md`.
- `docs/decisions.md` → `docs/decisions/*.md` — this repo's 13 entries, moved by the verb.

## Non-goals

- Changing fancy-chat. That is a separate piece of work in its own repo, with its own approval.
- Rewriting or shortening existing entries.
- Tags, categories, a web page, or an `se decisions new` command.
- Deciding by script whether something deserves an entry. That stays a judgement.
- The release. It is a separate step after the merge.

## Risks

- **Losing text in the split.** Answer: the read-back check before the original is replaced, and
  git holds the old file.
- **Branches that still append to the old file.** After the split they conflict once. Keep the pointer
  plus the new entry, then run `split` again. fancy-chat has three such branches today, which is why it
  goes later.
- **Projects that never split.** Everything keeps working: the verb reads the old file.
- **`git blame` on moved entries** points at the move. The original history stays reachable through the
  old file.
- **40 lines may be the wrong limit.** I first suggested 25, but 8 of this repo's own 13 entries are
  longer than that, so 25 would mostly be noise. It is one number, easy to change.

## Steps

See TODO. Waves run in order; each waits for the owner's go-ahead.

## Later, in fancy-chat (not part of this plan)

1. Reword its CLAUDE.md so bug fixes and routine changes no longer require an entry. This is what slows
   the growth, and it can be done today without waiting for the new verb.
2. Use `se decisions` on the file as it is.
3. Split it when the three branches that touch the file have landed.

## Open questions for the owner

1. Is 40 lines the right limit? (Recommended: yes.)
2. Should an over-long entry stop the PR, or only warn? (Recommended: stop. It covers new entries only.)

## TODO

Wave 1:
- [x] 1. `se decisions` lists and searches entries from the folder and from a single file → verify: new
  tests cover both layouts, title-first order, the 20 limit, hidden replaced entries, and no match
Wave 2:
- [x] 2. `se decisions split` moves entries without losing text and can be run again → verify: tests cover
  the read-back check, text above the first entry, two entries with the same short title, rewritten links, a second run, and a refused
  mismatch that leaves the original unchanged; a run on a copy of fancy-chat's file yields 416 files
- [x] 3. `se decisions check` applies the length limit to new entries only → verify: tests show each of the
  four problems failing, and a long old entry passing when untouched, when moved by `split`, and when
  given a `Replaced by:` line
Wave 3 (parallel):
- [x] 4. Skills, agents and principles use the new layout and say what belongs in the log → verify: a grep
  finds no instruction to append to `docs/decisions.md`; `tests/test-manifest.sh` passes
- [x] 5. README and changelog describe the verb and layout → verify: `se help` and README list the same verbs
Wave 4:
- [x] 6. This repo's 13 entries are split → verify: 13 files, `se decisions check` exits 0, full suite passes
  on a Mac

Notes on what differed:
- Steps 1-3 share one parser in `scripts/se`, so the main session built them instead of separate builders.
- The read-back mismatch has no automated test: there is no way to cause one from outside. It was proven by
  hand with a copy of `se` that corrupts one entry (refused, nothing changed). The tested failure is a write
  that stops half way.
- Found by the review and fixed: git grep settings made old entries look new; `check` said ok when it had no
  base branch to compare with; `split` rewrote footnotes; a single-file project had no way to write
  `Replaced by:` (it may now name the new entry's title); `check` with an extra word ran a search.
- A new project gets `docs/decisions/README.md` holding the entry format; `se decisions` skips that file.
