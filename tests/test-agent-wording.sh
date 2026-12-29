#!/bin/bash
# Wording checks for cases before code (agents/builder.md) and unsteered
# reviewers (agents/staff-reviewer.md, "Fresh eyes" in skills/review/SKILL.md).
# Each description names its case id (C8.x, C11.x).
set -u

here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/.." && pwd)"
builder="$root/agents/builder.md"
reviewer="$root/agents/staff-reviewer.md"
review="$root/skills/review/SKILL.md"

pass=0
fail=0

ok() { pass=$((pass + 1)); printf 'ok - %s\n' "$1"; }
notok() { fail=$((fail + 1)); printf 'not ok - %s\n' "$1"; }

# Text with line wraps folded into spaces, so a sentence matches however it wraps.
flat() { tr '\n' ' ' < "$1" | tr -s ' '; }

# One "## <name>" section of a file, folded the same way.
section() { # file name
  awk -v h="## $2" '/^## / { on = $0 == h } on' "$1" | tr '\n' ' ' | tr -s ' '
}

has() { # description text needle
  case "$2" in
    *"$3"*) ok "$1" ;;
    *) notok "$1 (missing: $3)" ;;
  esac
}

# --- C8.1 -------------------------------------------------------------------

has "C8.1 the assignment may carry cases with an id and one line" \
  "$(section "$builder" "Your assignment")" 'each with an id like `C5.3` and one line of text'
work=$(section "$builder" "How you work")
has "C8.1 one failing test per case, before the code" "$work" "write one failing test per case BEFORE the code"
has "C8.1 the case id is in the test name or description" "$work" "put the case id in that test's name or description"
has "C8.1 each test is seen to fail for the right reason" "$work" "Watch each one fail for the right reason"

# --- C8.2 -------------------------------------------------------------------

back=$(section "$builder" "Report back")
has "C8.2 the report maps each case id to its test" "$back" "case-to-test list: each case id, then the test that proves it"
has "C8.2 the case-to-test list is outside the cap" "$back" "outside the ten-line cap"

# --- C8.3 -------------------------------------------------------------------

has "C8.3 a case that cannot hold is reported as blocked, with why" "$work" "report it as blocked, with why"
has "C8.3 a case is never dropped, reworded or marked done" "$work" "Never drop it, never reword it, never mark it done"

# --- C8.4 -------------------------------------------------------------------

has "C8.4 hook knowledge is a claim with evidence" "$work" '"Project knowledge on record for …") is a claim with evidence'
has "C8.4 the builder follows it" "$work" "Follow it"
has "C8.4 a conflict with the code is reported, not decided" "$work" "report the conflict instead of deciding which is right"

# --- C11.1 ------------------------------------------------------------------

rules=$(section "$reviewer" "Ground rules")
has "C11.1 the reviewer never opens the knowledge folder or a cases file" \
  "$rules" 'Never open the knowledge folder (`.se/knowledge/`) or any `*.cases.md` file'
has "C11.1 the reviewer keeps cases files out of its diffs" "$rules" "':(exclude)*.cases.md'"

# --- C11.2 ------------------------------------------------------------------

eyes=$(section "$review" "Fresh eyes")
has "C11.2 nothing from the knowledge store is passed" "$eyes" 'nothing from the knowledge store (no `facts` output)'
has "C11.2 no case list is passed" "$eyes" "no case list"
has "C11.2 no earlier findings are passed" "$eyes" "no findings from an earlier review"

# --- C11.3 ------------------------------------------------------------------

has "C11.3 the reviewer still has the no-author-reasoning rule" "$rules" \
  "- **No author reasoning.** Judge the code, the repo and the plan file, not the author's case for them. If the caller passes the session's reasoning or why the author believes the change works, do not rely on it, and do not ask for it."
has "C11.3 the reviewer still runs the diff command itself" "$(section "$reviewer" "Process")" \
  "Run the git command yourself; do not trust a pasted summary of the diff."
has "C11.3 the review skill still passes no author reasoning" "$eyes" \
  "Never pass the session's reasoning, the conversation, or why the author believes it works."

printf 'RESULT pass=%d fail=%d\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
