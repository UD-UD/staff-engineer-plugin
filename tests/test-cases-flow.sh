#!/bin/bash
# Wording checks for "cases before code": what already exists and the case
# lists in skills/plan/SKILL.md, the cases mode of agents/inquisitor.md and of
# skills/check-sins/SKILL.md. Each description names its case id (C7.x).
set -u

here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/.." && pwd)"
plan="$root/skills/plan/SKILL.md"
sins="$root/skills/check-sins/SKILL.md"
inq="$root/agents/inquisitor.md"

pass=0
fail=0

ok() { pass=$((pass + 1)); printf 'ok - %s\n' "$1"; }
notok() { fail=$((fail + 1)); printf 'not ok - %s\n' "$1"; }

# Text with line wraps folded into spaces, so a sentence matches however it wraps.
fold_lines() { tr '\n' ' ' | tr -s ' '; }

# The "### N." section of the plan skill.
section() {
  awk -v n="$1" '/^##+ / && !/^####/ { on = index($0, "### " n ". ") == 1 } on' "$plan" | fold_lines
}

# A "## <heading>..." section of a file, up to the next "## " heading outside a
# code fence.
part() { # file heading-prefix
  awk -v h="## $2" '/^```/ { fence = !fence } !fence && /^## / { on = index($0, h) == 1 } on' "$1" | fold_lines
}

has() { # description text needle
  case "$2" in
    *"$3"*) ok "$1" ;;
    *) notok "$1 (missing: $3)" ;;
  esac
}

lacks() { # description text needle
  case "$2" in
    *"$3"*) notok "$1 (still says: $3)" ;;
    *) ok "$1" ;;
  esac
}

before() { # description text first second
  case "$2" in
    *"$3"*"$4"*) ok "$1" ;;
    *) notok "$1 (want '$3' before '$4')" ;;
  esac
}

homework=$(section 2)
grill=$(section 3)
approval=$(section 7)
case $approval in
  *"Once approved"*) approved=${approval#*Once approved} ;;
  *) approved="" ;;
esac
pre_approval=${approval%%Once approved*}

# --- C7.1 -------------------------------------------------------------------

has "C7.1 homework runs facts about on the paths the change will touch" "$homework" \
  '"${CLAUDE_PLUGIN_ROOT}/scripts/facts" about <each path the change will touch>'
has "C7.1 each confirmed behaviour is what already exists" "$homework" \
  'Each confirmed behaviour it returns is "what already exists"'
has "C7.1 each one is marked" "$homework" "kept, changed or removed"
has "C7.1 the cases file lists them under What already exists" "$approved" \
  'a `## What already exists` section (one line per confirmed behaviour: its id, kept / changed / removed, and the claim)'

# --- C7.2 -------------------------------------------------------------------

has "C7.2 a behaviour marked changed or removed is a grill question" "$grill" \
  "Every behaviour marked changed or removed is one of the questions."

# --- C7.3 -------------------------------------------------------------------

has "C7.3 replacing something with no behaviour on record starts with an inventory" "$homework" \
  "replaces or restructures something and no behaviour is on record for it, take an inventory first"
has "C7.3 the inventory reads the code and its tests" "$homework" "read the code and its tests, list what it does today"
has "C7.3 proposed as candidate behaviours" "$homework" '"${CLAUDE_PLUGIN_ROOT}/scripts/facts" add --kind behaviour'
has "C7.3 at most 15 at a time" "$homework" "at most 15 at a time"
has "C7.3 never confirmed without the user's word" "$homework" 'Never run `facts confirm` without the user'"'"'s word.'

# --- C7.4 -------------------------------------------------------------------

has "C7.4 the cases file is written beside the plan, once approved" "$approved" \
  'Beside the plan file, write the cases file `docs/plan/<branch-name>.cases.md`'
lacks "C7.4 the cases file is not written before approval" "$pre_approval" ".cases.md"
has "C7.4 a list per step" "$approved" 'one `## Step <n>` section per TODO item with lines `- C<n>.<m> <text>`'
has "C7.4 source: confirmed pitfalls" "$approved" '(a) confirmed pitfalls from `facts about` for that step'"'"'s paths'
has "C7.4 source: a blind case hunt" "$approved" '(b) a blind case hunt: call the Skill tool with `"check-sins"` in cases mode'
has "C7.4 source: the grill answers" "$approved" "(c) the user's answers in the grill round"
has "C7.4 why a separate file" "$approved" "the staff reviewer reads the plan, and reviewers must not be steered"
has "C7.4 the user sees the lists before building" "$approved" "Show the user the case lists in chat, briefly, before building starts."

# --- C7.5 -------------------------------------------------------------------

has "C7.5 the case hunt gets the plan and repo only" "$approved" \
  "hands the inquisitor the plan and the repository only"
has "C7.5 the case hunt never gets pitfalls, the store or the grill answers" "$approved" \
  "Never pass it the recorded pitfalls, anything from the knowledge store or the grill answers"
has "C7.5 pitfalls are merged in after the hunt reports" "$approved" "merge those in after it reports"
has "C7.5 pitfalls stay out of the plan the hunt reads" "$homework" "Keep them out of the plan"

# --- C7.6 -------------------------------------------------------------------

front=$(awk '/^---$/ { n++; next } n == 1' "$inq" | fold_lines)
input=$(part "$inq" "Input")
mode=$(part "$inq" "Cases mode")
for m in plan change cases; do
  has "C7.6 the inquisitor's input names the $m mode" "$input" "\`$m\`"
done
has "C7.6 the description names the cases mode" "$front" "cases"
has "C7.6 input is the plan and the repository" "$mode" "the plan (text or path) and the repository, nothing else"
has "C7.6 per step, at most eight" "$mode" "per plan step, up to eight cases"
for k in "bad or odd inputs" "unusual states" "failure paths" "different environments"; do
  has "C7.6 covers $k" "$mode" "$k"
done
has "C7.6 one line each, grounded in what was read" "$mode" "One line each, each grounded in code or a plan line you read"
has "C7.6 each is cited" "$mode" 'cite `file:line` or the plan step'
has "C7.6 a step with nothing to add says so" "$mode" "A step with nothing to add says so."
has "C7.6 no verdict" "$mode" "No sins, no ranking, no verdict, no steelman section."

# --- C7.7 -------------------------------------------------------------------

c=$(part "$sins" "Cases mode")
has "C7.7 check-sins has a cases mode used by plan" "$c" 'used by the `plan` skill'
has "C7.7 it dispatches the inquisitor" "$c" "**inquisitor**"
has "C7.7 it passes only mode, plan and repo" "$c" "only: the mode (\`cases\`), the plan text or path, and the repo path."
has "C7.7 the list is returned as it is" "$c" "Return the inquisitor's list to the caller as it is"
has "C7.7 no page, no choice round, no Codex" "$c" \
  "No page from the explainer, no act / accept / reject round, no Codex half."

# --- C7.8 -------------------------------------------------------------------

build=${approved#*Execute with parallel builders}
[ "$build" = "$approved" ] && build=""
build=${build%%Record the key decisions*}
has "C7.8 a builder's dispatch carries its step's cases" "$build" "carries its step's cases (ids and text)"
has "C7.8 a step is ticked only after se cases exits 0" "$build" \
  'ticks a step only after `"${CLAUDE_PLUGIN_ROOT}/scripts/se" cases --step <n>` exits 0'

# --- C7.9 -------------------------------------------------------------------

rules=$(part "$inq" "Ground rules")
has "C7.9 the inquisitor never opens the knowledge folder or a cases file, in every mode" "$rules" \
  'Every mode: never open the knowledge folder (`.se/knowledge/`) or any `*.cases.md` file.'
before "C7.9 the rule sits with the ground rules, ahead of every mode" "$(fold_lines < "$inq")" \
  'never open the knowledge folder' '## Cases mode'

# --- review fixes -------------------------------------------------------------
sinsflat=$(fold_lines < "$sins")
inqflat=$(fold_lines < "$inq")
has "C12.13 check-sins change mode leaves the cases files out of the diff" "$sinsflat" "git diff <base>...HEAD -- . ':(exclude)*.cases.md'"
has "C12.13 check-sins never lists a cases file among the untracked paths" "$sinsflat" 'never a `*.cases.md` file'
has "C12.13 the inquisitor is given the exclude to use" "$inqflat" "-- . ':(exclude)*.cases.md'"

printf 'RESULT pass=%d fail=%d\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
