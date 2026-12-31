#!/bin/bash
# What the README, the status page, the changelog, `se help` and the decision
# log must say about handing work to the cloud. Each description names its case
# id (C7.x). Expected sentences and numbers are literals, copied by hand.
set -u

here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/.." && pwd)"
se="$root/scripts/se"
readme="$root/README.md"
page="$root/docs/status-and-limitations.md"
changelog="$root/CHANGELOG.md"
old_name=2026-12-04-hand-work-to-a-cloud-session-through-the.md
new_name=2026-12-31-se-starts-the-cloud-session-itself.md
old="$root/docs/decisions/$old_name"
new="$root/docs/decisions/$new_name"

pass=0
fail=0

ok() { pass=$((pass + 1)); printf 'ok - %s\n' "$1"; }
notok() { fail=$((fail + 1)); printf 'not ok - %s\n' "$1"; }

# Text with line wraps folded into spaces, so a sentence matches however it wraps.
flat() { tr '\n' ' ' 2>/dev/null | tr -s ' '; }

has() { # description text needle
  case "$2" in
    *"$3"*) ok "$1" ;;
    *) notok "$1 (missing: $3)" ;;
  esac
}

lacks() { # description text needle; an empty text proves nothing
  case "$2" in
    "") notok "$1 (nothing to read)" ;;
    *"$3"*) notok "$1 (still says: $3)" ;;
    *) ok "$1" ;;
  esac
}

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export SE_HOME="$tmp/se-home" SE_COLOR=never
unset CLAUDE_CODE_REMOTE

readme_text=$(flat < "$readme")
desk=$(awk '/^##+ / { on = ($0 == "### Leaving your desk") } on' "$readme" | flat)
short=$(awk '/^## / { on = ($0 == "## Status & known limitations") } on' "$readme" | flat)
page_text=$( [ -f "$page" ] && flat < "$page")
help=$("$se" help)
skill=$(flat < "$root/skills/handoff/SKILL.md")

# --- C7.1 -------------------------------------------------------------------

has "C7.1 the 2026-12-04 entry says what replaced it right under its title" \
  "$(sed -n '2,3p' "$old" | grep -v '^$' | head -n 1)" "**Replaced by:** $new_name"
listed=$(cd "$root" && "$se" decisions cloud)
lacks "C7.1 se decisions cloud no longer lists the replaced entry" "$listed" "$old_name"
has "C7.1 se decisions cloud lists the new entry" "$listed" "$new_name"
has "C7.1 se decisions --all cloud still lists the replaced entry" \
  "$(cd "$root" && "$se" decisions --all cloud)" "$old_name"

# --- C7.2 -------------------------------------------------------------------

new_text=$( [ -f "$new" ] && flat < "$new")
has "C7.2 the new entry has its title line" \
  "$( [ -f "$new" ] && head -n 1 "$new")" "## 2026-12-31 — se starts the cloud session itself"
lines=$( [ -f "$new" ] && wc -l < "$new" | tr -d ' ')
if [ -n "$lines" ] && [ "$lines" -le 40 ]; then
  ok "C7.2 the new entry is 40 lines or fewer ($lines)"
else
  notok "C7.2 the new entry is 40 lines or fewer (${lines:-missing})"
fi
rejected=${new_text#*\*\*Rejected}
[ "$rejected" != "$new_text" ] || rejected=""
has "C7.2 the new entry rejects a Rex tab as the starter" "$rejected" "Rex tab"
has "C7.2 the new entry rejects finding the cloud's branch by name" "$rejected" "branch by name"
has "C7.2 the new entry rejects the link saved in the plan file" "$rejected" "in the plan file"
has "C7.2 the new entry carries what still stands: never forced" "$new_text" "never forced"
has "C7.2 the new entry carries what still stands: fast-forward only" "$new_text" "fast-forward"

# A repository of its own, so the check does not depend on how this one was
# cloned: the old entry is on main, the new one and the marker are the branch's.
repo="$tmp/repo"
git init -q -b main "$repo"
git -C "$repo" config user.name t
git -C "$repo" config user.email t@example.com
mkdir -p "$repo/docs/decisions"
grep -v '^\*\*Replaced by:' "$old" > "$repo/docs/decisions/$old_name"
git -C "$repo" add -A
git -C "$repo" commit -qm base
git -C "$repo" checkout -q -b feat
cp "$old" "$repo/docs/decisions/$old_name"
[ ! -f "$new" ] || cp "$new" "$repo/docs/decisions/$new_name"
checked=$(cd "$repo" && "$se" decisions check 2>&1); rc=$?
if [ "$rc" -eq 0 ] && [ -f "$new" ] && grep -q '^\*\*Replaced by:' "$old"; then
  ok "C7.2 se decisions check passes on the new entry and the marker"
else
  notok "C7.2 se decisions check passes on the new entry and the marker (exit $rc: $checked)"
fi

# --- C7.3 -------------------------------------------------------------------

lacks "C7.3 the README no longer has the owner paste the claude --cloud line" \
  "$readme_text" 'Run the `claude --cloud "…"` line it prints'
has "C7.3 the README says se starts the cloud session" "$desk" 'se handoff --start'
lacks "C7.3 se help no longer says handoff only prints the command" \
  "$(printf '%s' "$help" | flat)" 'Then it pushes, never forced, and prints the `claude --cloud` command'
lacks "C7.3 the hand-off skill no longer says the command cannot run from this session" \
  "$skill" "cannot run from this session"
has "C7.3 the replaced entry's own text is not edited" "$(flat < "$old")" \
  '`claude --cloud` needs an interactive terminal (tried: exit 1 without one), so `se` prints the command'
has "C7.3 the archived plan is not edited" \
  "$(flat < "$root/docs/plan/archive/worktree-context-hygiene.md")" \
  '`--cloud` needs an interactive terminal (exit 1), so se prints the command'

# --- C7.4 -------------------------------------------------------------------

has "C7.4 se help names --start" "$help" "--start"
has "C7.4 se help names --again" "$help" "--again"
has "C7.4 se help names SE_CLOUD_WAIT" "$help" "SE_CLOUD_WAIT"
has "C7.4 se help names SE_GITHUB_HTTPS" "$help" "SE_GITHUB_HTTPS"
has "C7.4 se help says pickup also looks at the claude/ branches" "$help" "claude/"
has "C7.4 se help still ends at its last verb" \
  "$(printf '%s\n' "$help" | tail -n 1)" "help              this text"
lacks "C7.4 se help prints no script text" "$help" "set -u"

# --- C7.5 -------------------------------------------------------------------

# Everything above the last release at the time of this change.
unreleased=$(awk '/^## \[0\.7\.0\]/ { exit } /^## \[Unreleased\]/ { on = 1 } on' "$changelog" | flat)
has "C7.5 the changelog, above 0.7.0, has se handoff --start" "$unreleased" 'se handoff --start'
has "C7.5 the changelog, above 0.7.0, has the cloud's own branch" "$unreleased" 'claude/'
has "C7.5 the changelog, above 0.7.0, has the https fallback" "$unreleased" 'https'
has "C7.5 the changelog, above 0.7.0, has the status board's link" "$unreleased" 'handed to the cloud'
has "C7.5 the changelog, above 0.7.0, has the git guard fix" "$unreleased" 'git guard'
has "C7.5 the changelog, above 0.7.0, has the skill's one yes" "$unreleased" 'one yes'
has "C7.5 the changelog, above 0.7.0, has the status page move" "$unreleased" 'docs/status-and-limitations.md'
sum=$(awk '/^## \[/ { on = index($0, "## [0.7.0]") == 1 } on' "$changelog" | cksum)
if [ "$sum" = "4009153552 6566" ]; then
  ok "C7.5 the 0.7.0 section is unchanged"
else
  notok "C7.5 the 0.7.0 section is unchanged (cksum $sum)"
fi
# No version bump: plugin.json still carries the newest released heading, and
# marketplace.json still names no version of its own.
released=$(sed -n 's/^## \[\([0-9][0-9.]*\)\].*/\1/p' "$changelog" | head -n 1)
has "C7.5 plugin.json carries the last released version, no bump" \
  "$(cat "$root/.claude-plugin/plugin.json")" "\"version\": \"$released\""
lacks "C7.5 marketplace.json still names no version" \
  "$(cat "$root/.claude-plugin/marketplace.json")" '"version"'

# --- C7.6 -------------------------------------------------------------------

has "C7.6 the README says the https fallback is for GitHub only" "$desk" "for GitHub only"
has "C7.6 the README says whose credential https uses" "$desk" "whatever credential the machine has saved"
has "C7.6 the README says how often the desk checks" "$desk" "every 30 minutes"
has "C7.6 the README says the checks stop with the window" "$desk" "stop when the Claude window closes"

# --- C7.7 -------------------------------------------------------------------

has "C7.7 the page has its title" "$page_text" "# Status and known limitations"
for sentence in \
  'First draft, evolving fast. Honest edges:' \
  'The guard and `se` need `python3` on PATH.' \
  'The `confirm` prompt matches text in Bash commands.' \
  "The main-branch rule resolves the branch from the session's working directory; a command that \`cd\`s elsewhere first can evade it." \
  'and a full `git clean -x` deletes it.' \
  "It takes someone who knows the item's name." \
  'One folder is shared by every worktree, so an item confirmed during unfinished work is seen by every branch at once.' \
  '"Discuss first, write once" is wording: no script can tell when a discussion has concluded.' \
  'Nothing blocks building a card that is not ready.' \
  'Builder file-scope discipline is instruction-enforced, not mechanical.' \
  "So are the stage gates (principle 4): a hook can't tell approval from silence, so they live in the principles and skills, not in a script."; do
  has "C7.7 the page keeps: ${sentence:0:40}" "$page_text" "$sentence"
  lacks "C7.7 the README no longer holds: ${sentence:0:40}" "$readme_text" "$sentence"
done
# The README section had 28 top-level points when it was moved.
points=$(grep -c '^- ' "$page" 2>/dev/null)
if [ "${points:-0}" -ge 28 ]; then
  ok "C7.7 the page has at least the section's 28 points ($points)"
else
  notok "C7.7 the page has at least the section's 28 points (${points:-0})"
fi
has "C7.7 the README keeps a section that links to the page" "$short" "](docs/status-and-limitations.md)"

# --- C7.8 -------------------------------------------------------------------

guard=$(awk '/^- / { n++ } n == 1' "$page" 2>/dev/null | flat)
lacks "C7.8 the guard point no longer says the whole command string is scanned" \
  "$guard" "scan the whole command string"
has "C7.8 the guard point says flags are judged per command" "$guard" "per command"
has "C7.8 the guard point says what gets the whole-line check" "$guard" "whole-line check"
for needle in 'unbalanced quotes' 'backtick' '`$(`' '`<(`' 'here-document' '+refspec'; do
  has "C7.8 the guard point names $needle" "$guard" "$needle"
done


# --- C11.5 ------------------------------------------------------------------

has "C11.5 the page says a new folder gets the trust question first" "$page_text" \
  "A folder Claude Code has not been used in gets Claude's own \"trust this folder\" question first."
has "C11.5 the page says se does not answer it and what the owner does" "$page_text" \
  "\`se\` does not answer it, so the first hand-off from a fresh clone needs you to open Claude there once."

# --- C13.5 ------------------------------------------------------------------

has "C13.5 the README says two claude/ branches leave the first fast-forward standing" "$desk" \
  "Two such branches are refused too; a fast-forward to \`origin/<branch>\` already made stands."
lacks "C13.5 the README no longer says pickup moves nothing for two such branches" "$desk" \
  "or two such branches hand back"

printf 'RESULT pass=%d fail=%d\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
