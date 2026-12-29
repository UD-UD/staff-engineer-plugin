#!/bin/bash
# Board checks: one line per finished worktree, and plan drafts stay findable.
set -u
unset CLAUDE_CODE_REMOTE SE_CODEX \
  GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL

here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/.." && pwd)"
se="$root/scripts/se"

pass=0
fail=0

ok() { pass=$((pass + 1)); printf 'ok - %s\n' "$1"; }
notok() { fail=$((fail + 1)); printf 'not ok - %s\n' "$1"; }

assert_contains() { # desc haystack needle
  case "$2" in
    *"$3"*) ok "$1" ;;
    *) notok "$1 (missing: $3)" ;;
  esac
}

assert_not_contains() { # desc haystack needle
  case "$2" in
    *"$3"*) notok "$1 (unexpectedly present: $3)" ;;
    *) ok "$1" ;;
  esac
}

tmpdir=$(mktemp -d)
trap 'rm -rf "$tmpdir"' EXIT
# Fixtures must not reach ~/.se when this file runs on its own.
export SE_HOME="$tmpdir/se-home"
emptyhome="$tmpdir/home"
mkdir -p "$emptyhome"

main="$tmpdir/main"
mkdir -p "$main"
git -C "$main" init -q -b main
git -C "$main" config user.email test@example.com
git -C "$main" config user.name Test
printf '# fixture\n' > "$main/README.md"
printf 'scratchpad/\n' > "$main/.gitignore"
git -C "$main" add -A
git -C "$main" commit -q -m init
mkdir -p "$main/.claude/worktrees"

old="2020-01-01T00:00:00"
board() { (cd "$main" && HOME="$emptyhome" SE_COLOR=never SE_NO_PROMPT=1 "$se" 2>&1); }

# merged, clean, plan-less, old: a real --no-ff merge
git -C "$main" worktree add -q -b done-old "$main/.claude/worktrees/done-old" main
echo a > "$main/.claude/worktrees/done-old/a.txt"
git -C "$main/.claude/worktrees/done-old" add a.txt
GIT_AUTHOR_DATE=$old GIT_COMMITTER_DATE=$old git -C "$main/.claude/worktrees/done-old" commit -q -m a
git -C "$main" merge -q --no-ff -m "merge done-old" done-old

# merged + dirty
git -C "$main" worktree add -q -b done-dirty "$main/.claude/worktrees/done-dirty" main
echo b > "$main/.claude/worktrees/done-dirty/b.txt"
git -C "$main/.claude/worktrees/done-dirty" add b.txt
GIT_AUTHOR_DATE=$old GIT_COMMITTER_DATE=$old git -C "$main/.claude/worktrees/done-dirty" commit -q -m b
git -C "$main" merge -q --no-ff -m "merge done-dirty" done-dirty
echo junk > "$main/.claude/worktrees/done-dirty/junk.txt"

# not merged, plan-less, old
git -C "$main" worktree add -q -b open-old "$main/.claude/worktrees/open-old" main
echo c > "$main/.claude/worktrees/open-old/c.txt"
git -C "$main/.claude/worktrees/open-old" add c.txt
GIT_AUTHOR_DATE=$old GIT_COMMITTER_DATE=$old git -C "$main/.claude/worktrees/open-old" commit -q -m c

out=$(board)
assert_contains "merged worktree gets its teardown line" "$out" "done-old — merged into main but worktree still exists → run \`se teardown done-old\`"
donelines=$(printf '%s\n' "$out" | grep -c -F "done-old — ")
if [ "$donelines" = 1 ]; then ok "merged worktree gets exactly one anomaly line"; else notok "merged worktree gets exactly one anomaly line (got $donelines)"; fi
assert_contains "unmerged old worktree still gets 'no plan file'" "$out" "open-old — no plan file in docs/plan/ → start one with /se:plan"
assert_contains "unmerged old worktree still gets stale" "$out" "open-old — stale: no commits or sessions in 7+ days — abandoned?"
assert_contains "merged + dirty still gets the uncommitted line" "$out" "done-dirty — MERGED but worktree has 1 uncommitted file(s)"
assert_not_contains "no drafts: board has no draft line" "$out" "plan draft"

plans=$(cd "$main" && HOME="$emptyhome" SE_COLOR=never "$se" plans)
assert_contains "no drafts: se plans prints today's line" "$plans" "No finished plans waiting"

mkdir -p "$main/scratchpad/sub"
echo x > "$main/scratchpad/plan-draft-foo.md"
echo x > "$main/scratchpad/sub/plan-draft-nested.md"
echo x > "$main/scratchpad/notes.md"
plans=$(cd "$main" && HOME="$emptyhome" SE_COLOR=never "$se" plans)
assert_contains "se plans lists the draft" "$plans" "draft scratchpad/plan-draft-foo.md"
assert_contains "se plans gives the reason" "$plans" "(waiting to be built)"
assert_not_contains "se plans drops the empty line when drafts exist" "$plans" "No finished plans waiting"
assert_not_contains "se plans does not recurse" "$plans" "nested"
assert_contains "board counts one draft" "$(board)" "1 plan draft(s) waiting in scratchpad/ → \`se plans\` lists them"

echo x > "$main/scratchpad/plan-draft-bar.md"
assert_contains "board counts two drafts" "$(board)" "2 plan draft(s)"

printf 'RESULT pass=%d fail=%d\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
