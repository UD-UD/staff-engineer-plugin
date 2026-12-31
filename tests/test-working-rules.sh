#!/bin/bash
# Wording checks for the working rules ("discuss first, write once"): the flow
# in skills/plan/SKILL.md, the doc-update boundary in PRINCIPLES.md and the
# page rule in agents/explainer.md. Each description names its case id (C4.x).
set -u

here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/.." && pwd)"
plan="$root/skills/plan/SKILL.md"
principles="$root/PRINCIPLES.md"
explainer="$root/agents/explainer.md"

pass=0
fail=0

ok() { pass=$((pass + 1)); printf 'ok - %s\n' "$1"; }
notok() { fail=$((fail + 1)); printf 'not ok - %s\n' "$1"; }

# Text with line wraps folded into spaces, so a sentence matches however it wraps.
flat() { tr '\n' ' ' < "$1" | tr -s ' '; }

# The "### N." section of the plan skill, folded the same way.
section() {
  awk -v n="$1" '/^##+ / && !/^####/ { on = index($0, "### " n ". ") == 1 } on' "$plan" | tr '\n' ' ' | tr -s ' '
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

line_of() { grep -n "^$1" "$plan" | head -n 1 | cut -d: -f1; }

all=$(flat "$plan")

# --- C4.1 -------------------------------------------------------------------

has "C4.1 principles tell the session to discuss first and write docs once" \
  "$(flat "$principles")" "- Discuss first; write docs once concluded."
n=$(wc -c < "$principles" | tr -d ' ')
if [ "$n" -le 6400 ]; then ok "C4.1 principles within 6400 bytes ($n)"; else notok "C4.1 principles within 6400 bytes ($n)"; fi

# --- C4.2 -------------------------------------------------------------------

prev=0
for heading in \
  "### 1. The user gives the objective" \
  "### 2. Homework" \
  "### 3. Grill round" \
  "### 4. Findings and the proposed plan, in chat" \
  "### 5. Conclude, then write once" \
  "### 6. One page" \
  "### 7. Approval"; do
  at=$(line_of "$heading")
  if [ -n "$at" ] && [ "$at" -gt "$prev" ]; then
    ok "C4.2 flow order: $heading"
    prev=$at
  else
    notok "C4.2 flow order: $heading (line '${at:-none}', after $prev)"
  fi
done
has "C4.2 homework covers existing files, past decisions and research" "$(section 2)" "existing files, past decisions and research"
has "C4.2 homework looks up past decisions" "$(section 2)" 'scripts/se" decisions <words>'
has "C4.2 findings are in chat with no doc or page touched" "$(section 4)" "No doc or page is touched"
has "C4.2 session judges the discussion concluded" "$(section 5)" "none of your own questions is unanswered and the user's last message brought no new correction"
has "C4.2 a follow-up is answered in chat, naming the doc change" "$(section 5)" "answered in chat only, naming what would change in the doc"
has "C4.2 the doc is not edited per question" "$(section 5)" "Do not edit the doc per question"
has "C4.7 the user must have replied to the plan as it stands" "$(section 5)" "the user has replied to the plan as it now stands"
has "C4.7 never written in the turn that first shows the plan or a changed plan" "$(section 5)" "Never write in the turn that first shows the plan, or that shows a changed plan"
has "C4.2 the conclusion is written once, same turn, to the draft file" "$(section 5)" 'write the plan once, in the same turn, to `scratchpad/plan-draft-<name>.md`'
lacks "C12.14 no claim that every draft is listed by the board" "$(section 5)" 'so the board and `se plans` list it'
has "C12.14 a draft inside a worktree is not listed" "$(section 5)" "a draft written inside a worktree is not listed"
has "C4.2 the page is made once, ready for approval" "$(section 6)" "once, when the plan is nearly decided and ready for approval"
has "C4.2 approval stays a separate gate" "$(section 7)" "**Then stop.**"
has "C4.2 the flow covers every doc and plan" "$all" "every doc and plan under discussion, not only plan files"

# --- C4.3 -------------------------------------------------------------------

has "C4.3 grill is a fixed step" "$(section 3)" "This step is fixed: every plan gets it."
has "C4.3 grill step calls the grill skill" "$(section 3)" 'call the Skill tool with `"grill"`'
lacks "C4.3 grill is no longer only for unclear cases" "$all" "When anything is unclear"

# --- C4.4 -------------------------------------------------------------------

lacks "C4.4 no page when a plan is first presented" "$all" "Present it in **plain English**"
has "C4.4 no page at first presentation" "$(section 4)" "Do not make a page here"
early=$(for i in 1 2 3 4 5; do section "$i"; done)
lacks "C4.4 explainer is not called before the page step" "$early" '`explainer`'
has "C4.4 the page step delegates to the explainer" "$(section 6)" '`explainer`'

# --- C4.5 -------------------------------------------------------------------

g=$(section 3)
has "C4.5 topic: what done looks like" "$g" 'what "done" looks like'
has "C4.5 topic: what must not change" "$g" "what must not change"
has "C4.5 topic: what is out of scope" "$g" "what is out of scope"
has "C4.5 topic: what has gone wrong before" "$g" "what has gone wrong before in this area"
has "C4.5 findings first, in three or four lines" "$g" "three or four lines of what you found"
has "C4.5 few numbered questions with a recommended answer" "$g" "short list of numbered questions, each with a recommended answer"
has "C4.5 only decisions that change the plan are asked" "$g" "Ask only decisions that would change the plan"
has "C4.5 small calls are made and listed as decided" "$g" "make the small calls yourself (names, file locations, defaults) and list them as decided"

# --- C4.6 -------------------------------------------------------------------

e=$(flat "$explainer")
has "C4.6 a page is for something nearly decided or made to be looked at" "$e" "nearly decided, or made to be looked at"
has "C4.6 examples of things made to be looked at" "$e" "screens, user flows, approvals, code organisation"
has "C4.6 not for a point still under discussion" "$e" "not for a point still under discussion"
has "C4.6 says so in one line instead of publishing" "$e" "say so in one line instead of publishing"

# --- C15: one flow with the board -------------------------------------------

s1=$(section 1)
has "C15.1 a card's idea is the objective" "$s1" "the idea's text on the card is the objective"
has "C15.1 the grill round still runs for a card" "$s1" "The grill round in step 3 still runs"
has "C15.1 the grill round asks only what the idea leaves open" "$s1" "asks only what the idea leaves open"

s7=$(section 7)
has "C15.2 the plain-words opening is still named" "$s7" '`## In plain words`'
has "C15.2 the files section is still named" "$s7" 'keeps `## Files` and'
has "C15.2 the test plan section is still named" "$s7" '`## Test plan` as headings of their own'
has "C15.2 every wave still gets a title" "$s7" "Give each wave a short plain title"
has "C15.2 the cases file is still named" "$s7" '`docs/plan/<branch-name>.cases.md`'

lacks "C15.3 step 5 does not call the status view the board" "$(section 5)" 'the board and `se plans`'
has "C15.3 step 5 names the status view" "$(section 5)" 'the status view and `se plans` list it'
lacks "C15.3 step 7 does not call the status view the board" "$s7" 'its board and `se plans`'
has "C15.3 step 7 names the status view" "$s7" 'its status view and `se plans` list it'

# --- C13.15 -----------------------------------------------------------------

has "C13.15 the board skill says sync leaves the knowledge base here" "$(flat "$root/skills/board/SKILL.md")" \
  'The knowledge base (`.se/knowledge/`) is left out and stays on this machine.'

printf 'RESULT pass=%d fail=%d\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
