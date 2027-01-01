#!/bin/bash
# What the README, the limits page, the changelog, `se help` and the decision
# log must say about consulting an outside reviewer. Each description names its
# case id (C7.x). Expected sentences and numbers are literals, copied by hand.
set -u

unset CLAUDE_CODE_REMOTE SE_CODEX SE_CONSULT SE_CONSULT_WAIT AMP_API_KEY \
  GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL \
  GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE

here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/.." && pwd)"
se="$root/scripts/se"
readme="$root/README.md"
page="$root/docs/status-and-limitations.md"
changelog="$root/CHANGELOG.md"
old_name=2026-10-06-optional-codex-second-opinion-via-the-cli-detected.md
new_name=2026-12-31-consult-an-outside-reviewer-amp-by-default.md
kept_name=2026-12-04-keep-project-knowledge-from-drifting-make-se-work.md
old="$root/docs/decisions/$old_name"
new="$root/docs/decisions/$new_name"
kept="$root/docs/decisions/$kept_name"
# The commit this change started from.
base=808a87f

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

readme_text=$(flat < "$readme")
consult=$(awk '/^\*\*Consulting Amp/ { on = 1 } /^## / { on = 0 } on' "$readme" | flat)
page_text=$(flat < "$page")
help=$("$se" help | flat)
release=$(awk '/^## \[/ { on = index($0, "## [0.8.0]") == 1 } on' "$changelog")
removed=$(printf '%s\n' "$release" | awk '/^### / { on = ($0 == "### Removed") } on' | flat)
not_removed=$(printf '%s\n' "$release" | awk '/^### / { off = ($0 == "### Removed") } !off' | flat)

# --- C7.1 -------------------------------------------------------------------

lacks "C7.1 the README does not name se codex" "$readme_text" 'se codex'
lacks "C7.1 the limits page does not name se codex" "$page_text" 'se codex'
lacks "C7.1 se help does not name se codex" "$help" 'se codex'
lacks "C7.1 se help lists no codex verb" "$help" 'codex is the Codex CLI usable?'
lacks "C7.1 the changelog names se codex only as removed" "$not_removed" 'se codex'
for doc in "$root"/CLAUDE.md "$root"/docs/architecture/*.md; do
  [ -f "$doc" ] || continue
  lacks "C7.1 ${doc#"$root"/} does not name se codex" "$(flat < "$doc")" 'se codex'
done

# A later entry may mark an old one replaced; that line is the only change allowed.
unmarked() { grep -v '^\*\*Replaced by:' "$1"; }
if git -C "$root" cat-file -e "$base^{commit}" 2>/dev/null; then
  git -C "$root" show "$base:CHANGELOG.md" | awk '/^## \[0\.7\.0\]/ { on = 1 } on' > "$tmp/then"
  awk '/^## \[0\.7\.0\]/ { on = 1 } on' "$changelog" > "$tmp/now"
  if [ -s "$tmp/then" ] && cmp -s "$tmp/then" "$tmp/now"; then
    ok "C7.1 the released changelog sections are unchanged"
  else
    notok "C7.1 the released changelog sections are unchanged"
  fi
  changed="" count=0
  for f in $(git -C "$root" ls-tree -r --name-only "$base" docs/plan/archive docs/decisions); do
    count=$((count + 1))
    git -C "$root" show "$base:$f" > "$tmp/then"
    case $f in
      docs/decisions/*)
        unmarked "$tmp/then" > "$tmp/a"
        unmarked "$root/$f" > "$tmp/b" 2>/dev/null
        cmp -s "$tmp/a" "$tmp/b" || changed="$changed $f" ;;
      *) cmp -s "$tmp/then" "$root/$f" || changed="$changed $f" ;;
    esac
  done
  if [ "$count" -gt 0 ] && [ -z "$changed" ]; then
    ok "C7.1 archived plans and old decisions are unchanged ($count files)"
  else
    notok "C7.1 archived plans and old decisions are unchanged ($count files:$changed)"
  fi
else
  echo "SKIP - C7.1 released sections, archived plans and old decisions: commit $base is not here"
fi

# --- C7.2 -------------------------------------------------------------------

has "C7.2 the README says Amp reviews first when it is ready" "$consult" \
  'When Amp is installed and logged in, `/se:review` gets its first review from Amp'
has "C7.2 the README says Claude reviews without Amp or after a failed run" "$consult" \
  'Without Amp, or when an Amp run fails, the Claude `staff-reviewer` agent reviews'
has "C7.2 the README says Amp works in a throwaway copy" "$consult" 'throwaway copy outside the repository'
has "C7.2 the README says untracked files can be sent" "$consult" \
  'for uncommitted work or a diagnosis also untracked files that are not ignored'
has "C7.2 the README says what is left out" "$consult" \
  'Git-ignored files, `.se/`, `.amp/` and the case lists are left out'
has "C7.2 the README says where what Amp reads goes" "$consult" \
  "goes to Amp's servers as a private thread and uses Amp credits"
has "C7.2 the README says how to ask for Codex" "$consult" 'Codex runs only when you ask for it by name'
has "C7.2 the README says Codex can read outside its copy" "$consult" \
  'Its sandbox stops writes, not reads, so it can also read files outside the copy; what it reads goes to OpenAI.'
has "C7.2 the README shows the settings example" "$consult" '{ "env": { "SE_CONSULT": "off" } }'
has "C7.2 the README says what SE_CONSULT does" "$consult" '`SE_CONSULT=off` turns both off'
has "C7.2 the README says what SE_CODEX does" "$consult" '`SE_CODEX=off` turns only Codex off'
has "C7.2 the README says what SE_CONSULT_WAIT does" "$consult" \
  '`SE_CONSULT_WAIT` is the number of seconds a run may take, 900 by default'

# --- C7.3 -------------------------------------------------------------------

lacks "C7.3 the README no longer says the Claude reviewers run either way" \
  "$readme_text" 'Claude reviewers run either way'
lacks "C7.3 the README no longer offers a Codex second opinion" "$readme_text" 'Codex second opinion'
has "C7.3 the review step says who reviews" "$readme_text" \
  '**`/se:review`** — Amp examines the diff when it is ready, otherwise the read-only staff-reviewer does'
has "C7.3 the review row says who reviews" "$readme_text" '(Amp when it is ready, else staff-reviewer)'
has "C7.3 the layout names the runner" "$readme_text" '├── scripts/consult '
has "C7.3 the layout names the plugin" "$readme_text" '├── scripts/consult-read-only.js '
has "C7.3 the layout's verb list names consult" "$readme_text" 'handoff · pickup · consult · board'
has "C7.3 the read-only checks name consult" "$readme_text" '`se consult` (whether Amp and Codex are ready'
has "C7.3 the se row names consult" "$readme_text" '`se consult` reports whether Amp and Codex are ready'

# --- C7.4 -------------------------------------------------------------------

has "C7.4 the page says the plugin is a filter and not a wall" "$page_text" \
  "Amp's read-only plugin is a filter and not a wall"
has "C7.4 the page says what the run still has" "$page_text" 'the run still has your account and your network'
has "C7.4 the page says each run of Amp leaves a private thread and uses credits" "$page_text" \
  'Each run of Amp leaves a private thread in your Amp account holding what Amp read, and uses Amp credits. A Codex run sends what it reads to OpenAI.'
has "C7.4 the page says Amp's output shape is not a promised interface" "$page_text" \
  "Amp's output shape is not a promised interface"
has "C7.4 the page says what happens when it changes" "$page_text" 'the run fails and Claude reviews instead'
has "C7.4 the page says Amp cannot run the tests" "$page_text" 'Amp cannot run the tests'

# --- C7.5 -------------------------------------------------------------------

lacks "C7.5 the page no longer says Codex reads the whole repository" "$page_text" 'Codex reads the whole'
lacks "C7.5 the page no longer says the case lists are included" "$page_text" \
  'the case lists and the knowledge folder included'
# One literal per point the page had, so that none is dropped on the way.
while IFS= read -r point; do
  has "C7.5 the page keeps: ${point:0:45}" "$page_text" "- $point"
done <<'EOF'
The git guard judges the hook-skipping
The fallback to https is for GitHub only
`claude --cloud` is not a documented interface
A folder Claude Code has not been used in
The desk's checks on a cloud session
`se pickup` recognises the cloud's own branch
The guard and `se` need `python3` on PATH.
The `confirm` prompt matches text in Bash
The `placeholders` check reads the working tree
The main-branch rule resolves the branch
`se` can't see sessions started from
`se teardown` and the board's merged detection
The knowledge base is git-ignored
A knowledge folder that git tracks
Once such a folder also holds an item
A commit you pull that tracks a file
The same holds when the `se-board` branch
`facts check` fails on any guarding test
A cloned repository can ship a `HEAD` file
A guard reached through a linked folder
One folder is shared by every worktree
Reviewers are kept away from the knowledge base
`se cases` never counts a file under `docs/`
Every case is named in a test
"Discuss first, write once" is wording
The `facts` hook runs on every read
The board page: right after the machine wakes
The board's "test file" rule knows common names
Two machines that each give out ids
Nothing blocks building a card
Builder file-scope discipline is instruction-enforced
So are the stage gates
EOF

# --- C7.6 -------------------------------------------------------------------

has "C7.6 the changelog says se codex is gone" "$removed" '`se codex`'
has "C7.6 the changelog says what replaces it" "$removed" '`se consult codex`'

# --- C7.7 -------------------------------------------------------------------

new_text=$( [ -f "$new" ] && flat < "$new")
has "C7.7 the new entry has its title line" "$( [ -f "$new" ] && head -n 1 "$new")" \
  '## 2026-12-31 — Consult an outside reviewer: Amp by default, Codex on request'
lines=$( [ -f "$new" ] && wc -l < "$new" | tr -d ' ')
if [ -n "$lines" ] && [ "$lines" -le 40 ]; then
  ok "C7.7 the new entry is 40 lines or fewer ($lines)"
else
  notok "C7.7 the new entry is 40 lines or fewer (${lines:-missing})"
fi
has "C7.7 the new entry says which entry it replaces" "$new_text" "$old_name"
has "C7.7 the new entry names the entry it overturns a sentence of" "$new_text" "$kept_name"
has "C7.7 the new entry quotes the overturned sentence" "$new_text" '"the Claude reviewers always run"'
has "C7.7 the 2026-10-06 entry points to the new one under its title" \
  "$(sed -n '2p' "$old")" "**Replaced by:** $new_name"
lacks "C7.7 the 2026-12-04 entry is not marked replaced" "$(flat < "$kept")" '**Replaced by:**'
current=$(cd "$root" && "$se" decisions codex)
has "C7.7 se decisions lists the 2026-12-04 entry as current" "$current" "$kept_name"
has "C7.7 se decisions lists the new entry" "$current" "$new_name"
lacks "C7.7 se decisions no longer lists the replaced entry" "$current" "$old_name"

# --- C5.14, C5.15, C5.16: Amp's window and the kept copies --------------------

has "C5.14 the README says where copies are kept and who can read them" "$consult" \
  'Kept copies are in `~/.se/consult`, readable by you only.'
has "C5.14 and for how long" "$consult" \
  "One is deleted a week after its last consult, or as soon as no thread and no window needs it."
has "C5.14 without the setting nothing changes" "$consult" "Without the setting Amp runs out of sight, as before."
for verb in '`ask <thread> <folder> <line> <command...>`' '`look <thread>`' '`stop <thread>`'; do
  has "C5.14 the README describes $verb" "$consult" "$verb"
done
has "C5.14 and the exit codes of look" "$consult" \
  "exit 0 when it is shown and Amp is at work, 3 when Amp is waiting for input, anything else when it is not shown"
has "C5.15 the limits page says that a re-review is not a fresh look" "$page_text" "it is not a look with fresh eyes"
has "C5.15 that copies stay on the disk" "$page_text" 'A kept copy of the code stays in `~/.se/consult` for a week after its last use'
has "C5.15 that typing can change the answer" "$page_text" "joins that run and can change its answer"
lacks "C5.15 and no longer that every copy is thrown away" "$page_text" "throwaway copy"
window="$root/docs/decisions/2027-01-01-amp-works-in-the-owner-s-own-window.md"
lines=$( [ -f "$window" ] && wc -l < "$window" | tr -d ' ')
if [ -n "$lines" ] && [ "$lines" -le 40 ]; then
  ok "C5.16 the window's entry is 40 lines or fewer ($lines)"
else
  notok "C5.16 the window's entry is 40 lines or fewer (${lines:-missing})"
fi
has "C5.16 it names the entry it changes" "$(flat < "$window")" "$new_name"
has "C5.16 the decision log passes its own check" "$(cd "$root" && "$se" decisions check)" "Decision log ok."

printf 'RESULT pass=%d fail=%d\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
