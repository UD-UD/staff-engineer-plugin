#!/bin/bash
# Wording checks for the removed-guard-test ruling: the peer agent in
# agents/peer.md and the pull request step in skills/pr/SKILL.md. Each
# description names its case id (C10.x).
set -u

here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/.." && pwd)"
pr="$root/skills/pr/SKILL.md"
peer="$root/agents/peer.md"

pass=0
fail=0

ok() { pass=$((pass + 1)); printf 'ok - %s\n' "$1"; }
notok() { fail=$((fail + 1)); printf 'not ok - %s\n' "$1"; }

# Text with line wraps folded into spaces, so a sentence matches however it wraps.
flat() { tr '\n' ' ' < "$1" 2>/dev/null | tr -s ' '; }

# The "### N." section of the pr skill, folded the same way. A "## " line
# inside a fenced block (the description template) does not end the section.
section() {
  awk -v n="$1" '/^```/ { fence = !fence } !fence && /^##+ / && !/^####/ { on = index($0, "### " n ". ") == 1 } on' "$pr" | tr '\n' ' ' | tr -s ' '
}

has() { # description text needle
  case "$2" in
    *"$3"*) ok "$1" ;;
    *) notok "$1 (missing: $3)" ;;
  esac
}

before() { # description text first second
  case "$2" in
    *"$3"*"$4"*) ok "$1" ;;
    *) notok "$1 (not in this order: $3 ... $4)" ;;
  esac
}

# A frontmatter line of the peer agent.
front() { awk -v k="$1:" '/^---$/ { n++; next } n == 1 && index($0, k) == 1' "$peer" 2>/dev/null; }

s1=$(section 1)
s2=$(section 2)
s4=$(section 4)
p=$(flat "$peer")

# --- C10.1 ------------------------------------------------------------------

has "C10.1 the pr step runs se cases" "$s2" '"${CLAUDE_PLUGIN_ROOT}/scripts/se" cases'
has "C10.1 the pr step runs facts check" "$s2" '"${CLAUDE_PLUGIN_ROOT}/scripts/facts" check'
before "C10.1 se cases follows the decisions check" "$s2" 'decisions check' 'scripts/se" cases'
before "C10.1 facts check follows se cases" "$s2" 'scripts/se" cases' 'scripts/facts" check'
has "C10.1 no pull request while either exits non-zero" "$s2" "open no pull request while either exits non-zero"
has "C10.1 done-when includes both checks" "$s2" '`se decisions check`, `se cases` and `facts check` exit 0'
has "C10.1 exit 2 is a broken store file to fix" "$s2" "Exit 2 is a broken store file"
has "C10.1 exit 1 is a removed guard test" "$s2" "Exit 1 means the branch removed a test that guards a confirmed behaviour"

# --- C10.2 ------------------------------------------------------------------

has "C10.2 one dispatch per removed guard" "$s2" 'For each entry in `removed_guards`'
has "C10.2 the entries come from facts check --json" "$s2" 'facts" check --json'
has "C10.2 the peer is given exactly four inputs" "$s2" "exactly four inputs"
before "C10.2 the four inputs in the pr step" "$s2" "exactly four inputs" "the behaviour (its id and claim), its evidence, the removed guard (and whether the file or the text is gone), and the diff command"
has "C10.2 never the reasoning, plan or review" "$s2" "Never pass it the session's reasoning, the plan or the review"
has "C10.2 the diff command leaves the plan files out" "$s2" "git diff <base>...HEAD -- . ':(exclude)docs/plan'\` run from the repository root"
has "C10.2 the peer names its four inputs" "$p" "exactly four things"
has "C10.2 peer input: the behaviour" "$p" "**The behaviour**: its id and one-line claim"
has "C10.2 peer input: its evidence" "$p" "**Its evidence**"
has "C10.2 peer input: the removed guard" "$p" "**The removed guard**"
has "C10.2 peer input: the diff command" "$p" "**The diff command**"
has "C10.2 the peer ignores anything more and says so" "$p" "ignore it and say so in one line"

# --- C10.3 ------------------------------------------------------------------

has "C10.3 the peer is named peer" "$(front name)" "name: peer"
has "C10.3 the peer runs on Fable" "$(front model)" "model: fable"
tools=$(front tools)
if [ "$tools" = "tools: Read, Grep, Glob, Bash" ]; then ok "C10.3 the peer tool list holds no Edit or Write"; else notok "C10.3 the peer tool list holds no Edit or Write (got: $tools)"; fi
has "C10.3 the peer is read-only" "$p" "**Read-only.** You never edit files, never fix, never spawn other agents."
has "C10.3 only the pr skill dispatches it" "$(front description)" "dispatched only by the pr skill"
has "C10.3 the peer is never the reviewer of the branch" "$s2" "never the agent that reviewed the branch"

# --- C10.4 ------------------------------------------------------------------

for verdict in "REMOVAL MAKES SENSE" "REMOVAL DOES NOT MAKE SENSE"; do
  if grep -qx "$verdict" "$peer" 2>/dev/null; then ok "C10.4 verdict line: $verdict"; else notok "C10.4 verdict line: $verdict"; fi
done
has "C10.4 the first line is exactly a verdict" "$p" "The first line is exactly one of"
has "C10.4 one to five facts citing file:line it read" "$p" 'one to five facts, each citing a `file:line` you read'
has "C10.4 one line for the owner" "$p" "one line for the owner: what happened to the behaviour"
has "C10.4 the peer: no cited fact means does not make sense" "$p" 'cannot support with at least one cited fact is `REMOVAL DOES NOT MAKE SENSE`'
has "C10.4 the pr step: no cited fact means does not make sense" "$s2" 'A ruling with no cited `file:line`, or with neither verdict as its first line, counts as `REMOVAL DOES NOT MAKE SENSE`'
has "C10.4 the peer leans neither way" "$p" "Lean neither way"
has "C10.4 what it takes to make sense" "$p" "removed or changed on purpose in this change, or that another test you name still guards it"

# --- C10.5 ------------------------------------------------------------------

has "C10.5 the behaviour is closed by the peer with its reason" "$s2" 'facts" close <id> --by peer --why "<its line for the owner>"'
has "C10.5 the ruling goes to the Risk section" "$s2" "carry the ruling into the PR's Risk section"
risk=${s4#*## Risk}
has "C10.5 Risk lists behaviours closed by a peer ruling" "$risk" "Behaviours closed by a peer ruling"
has "C10.5 Risk says how to overrule" "$risk" 'facts reopen <id> --why "…"'

# --- C10.6 ------------------------------------------------------------------

has "C10.6 the pull request stays stopped" "$s2" 'On `REMOVAL DOES NOT MAKE SENSE` the pull request stays stopped'
has "C10.6 the ruling goes to the user" "$s2" "show the user the ruling"
has "C10.6 ways forward: restore the test or the user's decision" "$s2" 'restore the test, or the user'\''s own decision to close the behaviour (`facts close <id> --by owner'
has "C10.6 never open the PR around it" "${s2#*REMOVAL DOES NOT MAKE SENSE\` the pull request}" "Never open the PR around it"

# --- C10.7 ------------------------------------------------------------------

before "C10.7 capture happens once the report is in hand" "$s1" "Once the reviewer's report is in hand" "what was learned"
has "C10.7 each should-fix is proposed as a pitfall" "$s1" "each should-fix finding as a pitfall"
has "C10.7 each new behaviour with its guard test" "$s1" "each new behaviour, with the test that guards it, as a behaviour"
has "C10.7 written as candidates with facts add" "$s1" 'facts" add'
has "C10.7 shown in chat, at most 15 at a time" "$s1" "in chat, at most 15 at a time"
has "C10.7 only what the user says yes to is confirmed" "$s1" "only for the ones the user says yes to"
has "C10.7 nothing from this reaches a reviewer" "$s1" "Nothing from this is ever passed to a reviewer"

# --- C10.8 ------------------------------------------------------------------
s2=$(section 2)
peerflat=$(flat "$peer")
has "C10.8 the peer names each test that still guards the behaviour" "$peerflat" "STILL GUARDED BY: <test path>::<text that names the test>"
has "C10.8 the peer says the behaviour is kept and only its guard changes" "$peerflat" "the behaviour is kept and only its guard changes"
has "C10.8 the pr step replaces the guard with facts guard" "$s2" 'facts" guard <id> --keep --guards "<path>::<text>" --by peer'
has "C12.28 the guards that are still there are kept" "$s2" '`--keep` leaves the guards that are still there in place'
has "C12.12 one --guards flag per STILL GUARDED BY line" "$s2" 'one `--guards` flag per `STILL GUARDED BY:` line'
before "C10.8 the guard is replaced when still guarded, closed only otherwise" "$s2" "the behaviour stays and only its guard changes" "otherwise the behaviour is gone on purpose"

# --- review fixes -------------------------------------------------------------
s6=$(section 6)
has "C12.11 the cases file is filed into the archive with its plan" "$s6" 'its cases file (`docs/plan/<branch>.cases.md`), when there is one, moves with it'
has "C12.13 the pr step's review diff leaves the cases files out" "$s1" "git diff <base>...HEAD -- . ':(exclude)*.cases.md'"
has "C12.17 with no base to compare with, the check is run again with --base" "$s2" 'says nothing could be compared, run it again with `--base <base>`'
has "C12.1 a guard the branch never had is a note, not a stop" "$s2" '`not_on_branch` entries are guards this branch never had: they stop nothing'
has "C12.27 a guard lost on the base branch stops the pull request" "$s2" '`lost_on_base` entries are guards that were on the base branch and were removed there'
has "C12.27 it goes to the user, not to a peer" "$s2" 'This branch did not remove them, so no peer is asked: show the user each one with its commit'

printf 'RESULT pass=%d fail=%d\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
