#!/bin/bash
# Project board checks: `se board` puts each task in the column its plan,
# branch and pull request say, and `--records` prints the same cards.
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

assert_eq() { # desc expected actual
  if [ "$2" = "$3" ]; then ok "$1"; else notok "$1 (expected: $2 / got: $3)"; fi
}

tmpdir=$(mktemp -d)
trap 'rm -rf "$tmpdir"' EXIT
emptyhome="$tmpdir/home"
mkdir -p "$emptyhome"
# No run here may add a fixture to the real common file.
export SE_HOME="$tmpdir/se-home"

# A fake gh: prints the file FAKE_GH_OUT names, and fails when there is none, so
# no run here ever asks the real one.
fakebin="$tmpdir/fakebin"
mkdir -p "$fakebin"
ghlog="$tmpdir/gh.log"
cat > "$fakebin/gh" <<GHEOF
#!/bin/sh
echo "\$*" >> "$ghlog"
[ -n "\${FAKE_GH_OUT:-}" ] || exit 1
cat "\$FAKE_GH_OUT"
GHEOF
chmod +x "$fakebin/gh"

# The same machine with no gh at all.
essbin="$tmpdir/essbin"
mkdir -p "$essbin"
for tool in bash sh env git sed cat grep awk date stat tr head tail basename dirname mkdir rmdir wc sort cut mv sleep; do
  tp=$(command -v "$tool" 2>/dev/null) && [ -x "$tp" ] && ln -sf "$tp" "$essbin/$tool"
done

new_repo() { # dir
  mkdir -p "$1"
  git -C "$1" init -q -b main
  git -C "$1" config user.email test@example.com
  git -C "$1" config user.name Test
  printf '# fixture\n' > "$1/README.md"
  printf 'scratchpad/\n.claude/\n' > "$1/.gitignore"
  git -C "$1" add -A
  git -C "$1" commit -q -m init
}

board() { # dir [args] -> output of se board, with the fake gh
  local d=$1
  shift
  (cd "$d" && HOME="$emptyhome" PATH="$fakebin:$PATH" SE_COLOR=never "$se" board "$@" 2>&1) | no_ids
  return "${PIPESTATUS[0]}"
}

# The text view puts each card's id in a column of its own in front of the row.
# The checks here are about columns and notes, so they read the rows without it;
# tests/test-se-board-cards.sh checks the ids.
no_ids() { sed -E 's/^  [A-Z][A-Z0-9]*-[0-9]+  /  /'; }

section() { # output heading -> the lines under that heading
  printf '%s\n' "$1" | awk -v h="$2 (" 'index($0, h) == 1 { on = 1; next } /^[A-Z]/ { on = 0 } on && NF'
}

add_wt() { # repo branch dirname -> creates a worktree off main
  git -C "$1" worktree add -q -b "$2" "$1/.claude/worktrees/$3" main
}

commit_file() { # checkout path content
  mkdir -p "$1/$(dirname "$2")"
  printf '%s\n' "$3" > "$1/$2"
  git -C "$1" add -- "$2"
  git -C "$1" commit -q -m "add $2"
}

ready_plan='# Plan

## Files

- src/app.js: change

## Test plan

- through the command line

## TODO

- [ ] 1. one -> verify: a
- [ ] 2. two
      verify: b'

main="$tmpdir/main"
new_repo "$main"
mkdir -p "$main/docs/plan/archive"
for n in worktree-board-plan-fallback old-one old-two; do
  printf '# %s\n' "$n" > "$main/docs/plan/archive/$n.md"
done
git -C "$main" add -A
git -C "$main" commit -q -m "archived plans"

mkdir -p "$main/.se/epics"
printf '# Ship\n\n## Why\n\npromote a merged change through each environment\nsecond line\n' > "$main/.se/epics/ship.md"
printf '# Environments\n\nKnow the pipelines.\n\n## Tasks\n\n- env-scan: read the pipelines of this repo\n- not a task line\n' > "$main/.se/epics/environments.md"
printf '# Project board\n\nOne board.\n\n## Tasks\n- board-view: the terminal view\n\n## Notes\n- not-a-task\n' > "$main/.se/epics/project-board.md"
cat > "$main/.se/epics/release.md" <<'EOF'
# Release

Ship safely.

## Tasks

- skill-wording: word the skills
- no-files
- no-checklist
- checks-and-prompts
- untracked-code
- tests-only
- cleanup-in-one-go
- pushed-and-ticked
- board-plan-fallback
- teardown-gate
EOF

# ready, plan read from the branch tip: no worktree has it checked out
add_wt "$main" feature/board-view board-view
wt="$main/.claude/worktrees/board-view"
commit_file "$wt" docs/plan/feature-board-view.md "$ready_plan"
git -C "$main" worktree remove "$wt"

# planned: two reasons
add_wt "$main" worktree-skill-wording skill-wording
wt="$main/.claude/worktrees/skill-wording"
mkdir -p "$wt/docs/plan"
printf '# P\n\n## Files\n\n- a\n\n## TODO\n\n- [ ] 1. a\n- [ ] 2. b\n' > "$wt/docs/plan/worktree-skill-wording.md"

# planned: no files list, one step without verify; bare branch name
add_wt "$main" no-files no-files
wt="$main/.claude/worktrees/no-files"
mkdir -p "$wt/docs/plan"
printf '# P\n\n## Files\n\n## Test plan\n\nx\n\n## TODO\n\n- [ ] 1. a -> verify: y\n- [ ] 2. b\n' > "$wt/docs/plan/no-files.md"

# planned: no checklist
add_wt "$main" worktree-no-checklist no-checklist
wt="$main/.claude/worktrees/no-checklist"
mkdir -p "$wt/docs/plan"
printf '# P\n\n## Files touched\n\n- a\n\n## Test plan\n\nx\n' > "$wt/docs/plan/worktree-no-checklist.md"

# in progress: committed code, 3 of 6 ticked
add_wt "$main" worktree-checks-and-prompts checks
wt="$main/.claude/worktrees/checks"
commit_file "$wt" docs/plan/worktree-checks-and-prompts.md '# P

- [x] a
- [x] b
- [x] c
- [ ] d
- [ ] e
- [ ] f'
commit_file "$wt" src/check.sh 'echo'

# in progress: nothing committed, one untracked non-test file
add_wt "$main" worktree-untracked-code untracked
wt="$main/.claude/worktrees/untracked"
mkdir -p "$wt/src"
echo x > "$wt/src/app.js"

# tests only, committed and not: still ready
add_wt "$main" worktree-tests-only tests-only
wt="$main/.claude/worktrees/tests-only"
commit_file "$wt" docs/plan/worktree-tests-only.md "$ready_plan"
commit_file "$wt" tests/test-x.sh 'echo'
commit_file "$wt" pkg/__tests__/a.js 'x'
mkdir -p "$wt/lib/test" "$wt/web"
echo x > "$wt/lib/test/helper.js"
echo x > "$wt/web/a.test.js"
echo x > "$wt/web/a.spec.ts"
echo x > "$wt/web/test_a.py"
echo x > "$wt/web/a_test.go"

# review through gh: a committed change, no worktree
add_wt "$main" worktree-cleanup-in-one-go cleanup
wt="$main/.claude/worktrees/cleanup"
commit_file "$wt" src/clean.sh 'echo'
git -C "$main" worktree remove "$wt"

# review by the local rule: pushed, all ticked, plan already filed on the branch
add_wt "$main" feature/pushed-and-ticked pushed
wt="$main/.claude/worktrees/pushed"
commit_file "$wt" docs/plan/archive/feature-pushed-and-ticked.md '# P

- [x] a'
commit_file "$wt" src/pushed.sh 'echo'
git -C "$main" worktree remove "$wt"
git -C "$main" update-ref refs/remotes/origin/feature/pushed-and-ticked feature/pushed-and-ticked

# done: merged by a real merge commit, branch still there
add_wt "$main" worktree-teardown-gate teardown
wt="$main/.claude/worktrees/teardown"
commit_file "$wt" src/gate.sh 'echo'
git -C "$main" worktree remove "$wt"
git -C "$main" merge -q --no-ff -m "merge teardown-gate" worktree-teardown-gate

# done: its plan is archived on base and the branch is gone
add_wt "$main" worktree-board-plan-fallback fallback
git -C "$main" worktree remove "$main/.claude/worktrees/fallback"
git -C "$main" branch -q -D worktree-board-plan-fallback

# no epic lists these two; a detached worktree is no card
add_wt "$main" worktree-context-hygiene context
wt="$main/.claude/worktrees/context"
commit_file "$wt" docs/plan/worktree-context-hygiene.md '# P

- [x] a
- [x] b
- [ ] c
- [ ] d
- [ ] e'
commit_file "$wt" src/context.sh 'echo'
add_wt "$main" feature/spare spare
git -C "$main" worktree add -q --detach "$main/.claude/worktrees/loose" main

printf '21\tworktree-cleanup-in-one-go\tOPEN\t1111111111111111111111111111111111111111\n' > "$tmpdir/prs"
rm -f "$ghlog"
out=$(FAKE_GH_OUT="$tmpdir/prs" board "$main"); rc=$?
assert_eq "se board exits 0" 0 "$rc"
assert_contains "header counts epics and tasks" "$out" "se board · main · 4 epic(s) · 12 task(s)"
assert_eq "gh is asked once per run" 1 "$(grep -c . "$ghlog")"
assert_contains "gh is asked for pull requests of every state" "$(cat "$ghlog")" \
  "pr list --state all --limit 200 --json number,headRefName,state,headRefOid"

idea=$(section "$out" "IDEA")
planned=$(section "$out" "PRIORITISED")
ready=$(section "$out" "ENGINEERING READY")
progress=$(section "$out" "IN PROGRESS")
review=$(section "$out" "IN REVIEW")
finished=$(section "$out" "DONE")
noepic=$(section "$out" "NO EPIC")

assert_contains "idea heading" "$out" "IDEA (1)"
assert_eq "idea card with the epic's intent" \
  "  ship                                 promote a merged change through each environment" "$idea"

assert_contains "planned heading" "$out" "PRIORITISED (4)"
assert_contains "planned without a plan shows the epic's line" "$planned" "  environments / env-scan              read the pipelines of this repo"
assert_contains "not ready: no test plan, steps without verify" "$planned" "release / skill-wording              plan started. Not ready: no test plan, 2 steps without verify"
assert_contains "not ready: no files list, one step" "$planned" "release / no-files                   plan started. Not ready: no files list, 1 step without verify"
assert_contains "not ready: no checklist" "$planned" "release / no-checklist               plan started. Not ready: no checklist"

assert_contains "ready heading" "$out" "ENGINEERING READY (2)"
assert_contains "ready, plan read from the branch tip" "$ready" "project-board / board-view           2 steps, test plan, files listed"
assert_contains "a tests-only change stays ready" "$ready" "release / tests-only                 2 steps, test plan, files listed"

assert_contains "progress heading" "$out" "IN PROGRESS (3)"
assert_contains "gh answering: pushed without a pull request is not in review" "$progress" "release / pushed-and-ticked"
assert_contains "progress counts steps" "$progress" "release / checks-and-prompts         3 of 6 steps done"
assert_contains "an uncommitted non-test file is progress" "$progress" "release / untracked-code             no plan"

assert_contains "review heading" "$out" "IN REVIEW (1)"
assert_contains "review through gh" "$review" "release / cleanup-in-one-go          pull request 21"

assert_contains "done heading" "$out" "DONE (2)"
assert_contains "done survives a deleted branch" "$finished" "release / board-plan-fallback"
assert_contains "done when merged" "$finished" "release / teardown-gate"
assert_contains "older archived plans are one line" "$finished" "and 2 earlier finished plans"

assert_contains "no-epic heading" "$out" "NO EPIC (2)"
assert_contains "no-epic card carries its column" "$noepic" "context-hygiene                      in progress, 2 of 5 steps done"
assert_contains "no-epic card with nothing yet is planned" "$noepic" "  spare                                prioritised"
assert_not_contains "a detached worktree is no card" "$noepic" "loose"
assert_not_contains "lines outside ## Tasks are no tasks" "$out" "not-a-task"

# gh that fails, and no gh at all: both fall back to the local rule
out=$(board "$main")
assert_contains "gh failing: local rule" "$(section "$out" "IN REVIEW")" "release / pushed-and-ticked          pushed, all steps ticked"
assert_contains "gh failing: the open pull request is unknown" "$(section "$out" "IN PROGRESS")" "release / cleanup-in-one-go"
out=$(cd "$main" && HOME="$emptyhome" PATH="$essbin" SE_COLOR=never "$se" board 2>&1); rc=$?
assert_eq "no gh: exits 0" 0 "$rc"
assert_contains "no gh: local rule" "$(section "$out" "IN REVIEW")" "release / pushed-and-ticked          pushed, all steps ticked"

# run from a linked worktree: same board
out=$(board "$main/.claude/worktrees/context")
assert_contains "a worktree sees the main checkout's epics" "$out" "se board · main · 4 epic(s) · 12 task(s)"

# the status view is left alone
out=$(cd "$main" && HOME="$emptyhome" PATH="$fakebin:$PATH" SE_COLOR=never SE_NO_PROMPT=1 "$se" 2>&1)
assert_not_contains "plain se prints no board" "$out" "IDEA"

help=$(cd "$main" && "$se" help)
assert_contains "se help shows the verb" "$help" "board [--records]"

# --records, line for line
small="$tmpdir/small"
new_repo "$small"
small=$(cd "$small" && pwd -P)
commit_file "$small" docs/plan/archive/long-ago.md '# old'
mkdir -p "$small/.se/epics"
printf '# A\n\ndream\tbig\n' > "$small/.se/epics/a.md"
printf '# B\n\n## Tasks\n\n- one: first thing\n' > "$small/.se/epics/b.md"
add_wt "$small" worktree-stray stray

t=$'\t'
want="META${t}small${t}${small}${t}2${t}1
CARD${t}idea${t}a${t}${t}dream big${t}S-001${t}hand
NEXT${t}S-001${t}wait${t}nothing until it is prioritised
CARD${t}prioritised${t}b${t}one${t}first thing${t}S-003${t}work
NEXT${t}S-003${t}plan${t}start its worktree and plan it
CARD${t}prioritised${t}${t}stray${t}${t}S-004${t}work
NEXT${t}S-004${t}plan${t}plan it
OLDER${t}1"
assert_eq "--records prints exactly these lines" "$want" "$(board "$small" --records)"
assert_contains "one older plan is singular" "$(board "$small")" "and 1 earlier finished plan"
assert_not_contains "one older plan is singular (no s)" "$(board "$small")" "finished plans"

# .se never shows in git status, and is excluded once
board "$small" >/dev/null
assert_eq ".se/ is excluded once" 1 "$(grep -cxF '.se/' "$small/.git/info/exclude")"
assert_eq ".se does not show in git status" "" "$(git -C "$small" status --porcelain)"

# no epics
bare="$tmpdir/noepics"
new_repo "$bare"
out=$(board "$bare"); rc=$?
assert_eq "no epics: exits 0" 0 "$rc"
assert_contains "no epics: says how to add one" "$out" "no epics yet: add one with se board add <text>"
assert_contains "no epics: headings still print" "$out" "IDEA (0)"
assert_contains "no epics: all six" "$out" "DONE (0)"
assert_not_contains "no epics: no NO EPIC heading without cards" "$out" "NO EPIC"
assert_eq "se board does not create .se" "no" "$([ -e "$bare/.se" ] && echo yes || echo no)"

out=$(board "$bare" --nope); rc=$?
assert_eq "unknown argument exits 2" 2 "$rc"
assert_eq "unknown argument: one line" "se board: unknown argument '--nope' (try: se help)" "$out"

# --- the common file and every project at once -------------------------------

run_se() { # se-home dir [args] -> se, stdout and stderr together
  local h=$1 d=$2
  shift 2
  (cd "$d" && SE_HOME="$h" HOME="$emptyhome" PATH="$fakebin:$PATH" SE_COLOR=never SE_NO_PROMPT=1 "$se" "$@" 2>&1) | no_ids
  return "${PIPESTATUS[0]}"
}
listed() { cat "$1/projects" 2>/dev/null; } # se-home -> the common file

real=$(cd "$tmpdir" && pwd -P)
alpha="$real/alpha"
beta="$real/beta"
gamma="$real/gamma"
new_repo "$alpha"
new_repo "$beta"
new_repo "$gamma"
add_wt "$alpha" worktree-stray stray
add_wt "$alpha" worktree-other other
git -C "$alpha" worktree remove "$alpha/.claude/worktrees/other"
git -C "$alpha" branch -q -D worktree-other
add_wt "$gamma" worktree-w1 w1
add_wt "$gamma" worktree-w2 w2
plain="$real/plain"
mkdir -p "$plain"

h="$tmpdir/h-register"
run_se "$h" "$gamma" >/dev/null
run_se "$h" "$gamma/.claude/worktrees/w1" >/dev/null
run_se "$h" "$gamma/.claude/worktrees/w2" >/dev/null
assert_eq "a checkout and two worktrees are one line" "$real/gamma" "$(listed "$h")"
run_se "$h" "$beta" >/dev/null
assert_eq "a second repository adds a second line" "$real/gamma
$real/beta" "$(listed "$h")"
assert_eq "no temp file is left" "projects" "$(/bin/ls -A "$h")"
mv "$beta" "$real/beta.away"
run_se "$h" "$gamma" >/dev/null
assert_eq "a deleted repository's line goes at the next write" "$real/gamma" "$(listed "$h")"
mv "$real/beta.away" "$beta"
CLAUDE_CODE_REMOTE=true run_se "$h" "$beta" >/dev/null
assert_eq "nothing is written in a cloud session" "$real/gamma" "$(listed "$h")"

d="$tmpdir/h-default"
(cd "$beta" && env -u SE_HOME HOME="$d" SE_COLOR=never SE_NO_PROMPT=1 "$se" >/dev/null 2>&1)
assert_eq "without SE_HOME the file is ~/.se/projects" "$real/beta" "$(cat "$d/.se/projects" 2>/dev/null)"

: > "$tmpdir/afile"
run_se "$tmpdir/afile/sub" "$gamma" > "$tmpdir/status.nowrite"; rc_nowrite=$?
run_se "$tmpdir/h-fresh" "$gamma" > "$tmpdir/status.write"; rc_write=$?
assert_eq "a home that cannot be made: same exit status" "$rc_write" "$rc_nowrite"
assert_eq "the working run wrote the file" "$real/gamma" "$(listed "$tmpdir/h-fresh")"
assert_eq "status output is the same byte for byte" same \
  "$(cmp -s "$tmpdir/status.write" "$tmpdir/status.nowrite" && echo same || echo differs)"

# --all: one project with cards, one with nothing
commit_file "$alpha" docs/plan/archive/long-ago.md '# old'
mkdir -p "$alpha/.se/epics"
printf '# A\n\ndream\n' > "$alpha/.se/epics/a.md"
printf '# B\n\n## Tasks\n\n- one: first thing\n' > "$alpha/.se/epics/b.md"

h="$tmpdir/h-all"
mkdir -p "$h"
printf '%s\n!%s\n%s\n%s\n' "$alpha" "$gamma" "$real/nowhere" "$beta" > "$h/projects"
want="se board · alpha · 2 epic(s) · 1 task(s)

IDEA (1)
  a                                    dream

PRIORITISED (1)
  b / one                              first thing

DONE (0)
  and 1 earlier finished plan

NO EPIC (1)
  stray                                prioritised

se board · beta · nothing on the board"
out=$(run_se "$h" "$plain" board --all); rc=$?
assert_eq "--all works outside a repository" 0 "$rc"
assert_eq "--all prints exactly this" "$want" "$out"

want="META${t}alpha${t}${alpha}${t}2${t}1
CARD${t}idea${t}a${t}${t}dream${t}A-001${t}hand
NEXT${t}A-001${t}wait${t}nothing until it is prioritised
CARD${t}prioritised${t}b${t}one${t}first thing${t}A-003${t}work
NEXT${t}A-003${t}plan${t}start its worktree and plan it
CARD${t}prioritised${t}${t}stray${t}${t}A-004${t}work
NEXT${t}A-004${t}plan${t}plan it
OLDER${t}1
META${t}beta${t}${beta}${t}0${t}0"
assert_eq "--all --records: every project in file order" "$want" "$(run_se "$h" "$plain" board --all --records)"
assert_contains "--all works inside a repository too" "$(run_se "$h" "$beta" board --all)" "se board · alpha · 2 epic(s)"
assert_eq "a relative path to se works" "se board · beta · nothing on the board" \
  "$(printf '%s\n!%s\n' "$beta" "$(git -C "$root" worktree list --porcelain | sed -n '1s/^worktree //p')" > "$tmpdir/h-fresh/projects"; cd "$root" && SE_HOME="$tmpdir/h-fresh" SE_COLOR=never PATH="$fakebin:$PATH" scripts/se board --all 2>&1)"

printf '%s\n%s\n' "$plain" "$beta" > "$h/projects"
out=$(run_se "$h" "$plain" board --all); rc=$?
assert_eq "an unreadable project: exit 0" 0 "$rc"
assert_eq "an unreadable project is one line" "se board · plain · could not be read: se: not inside a git repository

se board · beta · nothing on the board" "$out"
assert_eq "an unreadable project is one ERROR record" "ERROR${t}${plain}${t}se: not inside a git repository
META${t}beta${t}${beta}${t}0${t}0" "$(run_se "$h" "$plain" board --all --records)"

out=$(run_se "$tmpdir/h-none" "$plain" board --all); rc=$?
assert_eq "no common file: exit 0" 0 "$rc"
assert_eq "no common file: says so" "no projects yet: run se inside a repository to add it" "$out"

out=$(run_se "$tmpdir/h-first" "$gamma/.claude/worktrees/w1" board --all)
assert_eq "--all from a repository nobody listed adds it" "$real/gamma" "$(listed "$tmpdir/h-first")"
assert_contains "and shows it" "$out" "se board · gamma"
CLAUDE_CODE_REMOTE=true run_se "$tmpdir/h-first-cloud" "$gamma" board --all >/dev/null
assert_eq "but not in a cloud session" "" "$(listed "$tmpdir/h-first-cloud")"
printf '!%s\n' "$real/gamma" > "$tmpdir/h-first/projects"
run_se "$tmpdir/h-first" "$gamma" board --all >/dev/null
assert_eq "and a forgotten project stays forgotten" "!$real/gamma" "$(listed "$tmpdir/h-first")"
run_se "$tmpdir/h-records" "$gamma" board --all --records >/dev/null
assert_eq "--all --records adds nothing: it is the page's own read, run from the home folder" \
  "" "$(listed "$tmpdir/h-records")"

# A bare clone with a linked worktree: the worktree is the project, as plain se has it.
git clone -q --bare "$beta" "$real/bare.git"
git -C "$real/bare.git" worktree add -q "$real/bare-wt" main
run_se "$tmpdir/h-bare" "$real/bare-wt" >/dev/null
assert_eq "plain se in a bare clone's worktree lists the worktree" "$real/bare-wt" "$(listed "$tmpdir/h-bare")"
run_se "$tmpdir/h-bare-all" "$real/bare-wt" board --all >/dev/null
assert_eq "and so does --all there" "$real/bare-wt" "$(listed "$tmpdir/h-bare-all")"

out=$(run_se "$h" "$plain" board --all --nope); rc=$?
assert_eq "--all with an unknown argument exits 2" 2 "$rc"

# forget
mkdir -p "$real/elsewhere"
beta2="$real/elsewhere/beta"
new_repo "$beta2"
h="$tmpdir/h-forget"
run_se "$h" "$alpha" >/dev/null
run_se "$h" "$beta" >/dev/null
run_se "$h" "$beta2" >/dev/null

out=$(run_se "$h" "$plain" board forget nosuch); rc=$?
assert_eq "forget an unknown name: exit 1" 1 "$rc"
assert_eq "forget an unknown name: says so" "se board forget: no project named 'nosuch' (se board --all lists them)" "$out"
out=$(run_se "$h" "$plain" board forget beta); rc=$?
assert_eq "forget a shared basename: exit 1" 1 "$rc"
assert_contains "shared basename: first path" "$out" "$beta"
assert_contains "shared basename: second path" "$out" "$beta2"
assert_contains "shared basename: asks for the path" "$out" "give the full path"
out=$(run_se "$h" "$plain" board forget); rc=$?
assert_eq "forget with no name: exit 2" 2 "$rc"
assert_contains "forget with no name: usage" "$out" "usage: se board forget <name>"
assert_eq "none of those changed the file" "$alpha
$beta
$beta2" "$(listed "$h")"

out=$(run_se "$h" "$plain" board forget "$beta2"); rc=$?
assert_eq "forget by full path: exit 0" 0 "$rc"
assert_eq "forget by full path: says what it did" "forgot $beta2: it stays off the board until its ! line is removed from $h/projects" "$out"
out=$(run_se "$h" "$plain" board forget alpha); rc=$?
assert_eq "forget by basename: exit 0" 0 "$rc"
assert_eq "forgotten lines are marked in place" "!$alpha
$beta
!$beta2" "$(listed "$h")"
run_se "$h" "$alpha" >/dev/null
assert_eq "running se there does not bring it back" "!$alpha
$beta
!$beta2" "$(listed "$h")"
assert_eq "--all no longer shows it" "se board · beta · nothing on the board" "$(run_se "$h" "$plain" board --all)"

# a cloud session keeps no project list
out=$(CLAUDE_CODE_REMOTE=true run_se "$tmpdir/h-cloud" "$plain" board --all); rc=$?
assert_eq "--all in a cloud session: exit 0" 0 "$rc"
assert_eq "--all in a cloud session: says what to run" \
  "se board --all: a cloud session keeps no project list; se board prints this project's board" "$out"

# --- merged pull requests, decision files and reused task names ---------------

late="$tmpdir/late"
new_repo "$late"
commit_file "$late" docs/plan/archive/worktree-alpha.md '# old alpha'
commit_file "$late" docs/plan/archive/worktree-alpha-tip.md '# old alpha-tip'
commit_file "$late" docs/plan/archive/worktree-gone.md '# old gone'
mkdir -p "$late/.se/epics"
printf '# E\n\n## Tasks\n\n- merged: m\n- moved-on: m\n- reopened: r\n- shut: s\n- torn-down: t\n- decided: d\n- alpha: a\n- alpha-tip: a\n- gone: g\n' > "$late/.se/epics/e.md"
for n in merged reopened shut; do
  add_wt "$late" "worktree-$n" "$n"
  commit_file "$late/.claude/worktrees/$n" src/a.sh 'echo'
done
add_wt "$late" worktree-moved-on moved-on
mkdir -p "$late/.claude/worktrees/moved-on/src"
echo x > "$late/.claude/worktrees/moved-on/src/new.sh"
add_wt "$late" worktree-decided decided
commit_file "$late/.claude/worktrees/decided" docs/plan/worktree-decided.md "$ready_plan"
add_wt "$late" worktree-alpha alpha
mkdir -p "$late/.claude/worktrees/alpha/docs/plan" "$late/.claude/worktrees/alpha/src"
printf '%s\n' "$ready_plan" > "$late/.claude/worktrees/alpha/docs/plan/worktree-alpha.md"
echo x > "$late/.claude/worktrees/alpha/src/a.sh"
# the live plan read from the branch tip, no checkout
add_wt "$late" worktree-alpha-tip alpha-tip
commit_file "$late/.claude/worktrees/alpha-tip" docs/plan/worktree-alpha-tip.md "$ready_plan"
git -C "$late" worktree remove "$late/.claude/worktrees/alpha-tip"

oid() { git -C "$late" rev-parse "refs/heads/$1"; }
old=2222222222222222222222222222222222222222
{
  printf '1\tworktree-merged\tMERGED\t%s\n' "$(oid worktree-merged)"
  printf '2\tworktree-moved-on\tMERGED\t%s\n' "$old"
  printf '3\tworktree-reopened\tMERGED\t%s\n' "$(oid worktree-reopened)"
  printf '4\tworktree-reopened\tOPEN\t%s\n' "$(oid worktree-reopened)"
  printf '5\tworktree-shut\tCLOSED\t%s\n' "$(oid worktree-shut)"
  printf '6\tworktree-torn-down\tMERGED\t%s\n' "$old"
} > "$tmpdir/late.prs"
card() { # task -> "column|note"
  FAKE_GH_OUT="$tmpdir/late.prs" board "$late" --records | awk -F'\t' -v t="$1" '$1 == "CARD" && $4 == t { print $2 "|" $5 }'
}
assert_eq "merged on GitHub at this tip is done" "done|" "$(card merged)"
assert_eq "merged at an older tip, newer work: progress" "progress|no plan" "$(card moved-on)"
assert_eq "an open pull request wins over a merged one" "review|pull request 4" "$(card reopened)"
assert_eq "a closed pull request counts for nothing" "progress|no plan" "$(card shut)"
assert_eq "merged and the local branch is gone: done" "done|" "$(card torn-down)"

assert_eq "a planned task is ready" "ready|2 steps, test plan, files listed" "$(card decided)"
dwt="$late/.claude/worktrees/decided"
mkdir -p "$dwt/docs/decisions" "$dwt/src"
echo x > "$dwt/docs/decisions/2026-01-01-x.md"
echo x > "$dwt/docs/decisions.md"
assert_eq "decision files are not code" "ready|2 steps, test plan, files listed" "$(card decided)"
echo x > "$dwt/src/a.sh"
assert_eq "code beside them is progress" "progress|0 of 2 steps done" "$(card decided)"

assert_eq "a reused name with a live plan is not done" "progress|0 of 2 steps done" "$(card alpha)"
assert_eq "a live plan at the branch tip counts too" "ready|2 steps, test plan, files listed" "$(card alpha-tip)"
assert_eq "an archived plan and no branch stays done" "done|" "$(card gone)"

help=$(run_se "$h" "$plain" help)
assert_contains "se help shows --all" "$help" "--all"
assert_contains "se help shows forget" "$help" "forget <name>"
assert_contains "se help shows SE_HOME" "$help" "SE_HOME"
assert_contains "se help shows add" "$help" "board add <text>"
assert_contains "se help shows prioritise" "$help" "board prioritise <name>"
assert_contains "se help shows deprioritise" "$help" "board deprioritise <name>"

# --- ideas written down and moved by hand --------------------------------------
ideas="$real/ideas"
new_repo "$ideas"
today=$(date +%F)
text="Promote a merged change, through each environment safely!"
name=promote-a-merged-change-through-each
epic="$ideas/.se/epics/$name.md"

out=$(run_se "$h" "$ideas" board add "Promote a merged change," "through each environment safely!"); rc=$?
assert_eq "add exits 0" 0 "$rc"
assert_eq "add says the name it gave" "added idea: $name (.se/epics/$name.md)" "$out"
assert_eq "the file holds the idea as its title" "# $text" "$(cat "$epic" 2>&1)"
assert_eq "the new folder stays out of git status" "" "$(git -C "$ideas" status --porcelain)"
assert_eq "an idea with no paragraph shows its title" "META${t}ideas${t}${ideas}${t}1${t}0
CARD${t}idea${t}${name}${t}${t}${text}${t}I-001${t}hand
NEXT${t}I-001${t}wait${t}nothing until it is prioritised" "$(run_se "$h" "$ideas" board --records)"

out=$(run_se "$h" "$ideas" board add "promote a merged change through each"); rc=$?
assert_eq "add with a taken name exits 1" 1 "$rc"
assert_eq "add with a taken name says so" "se board add: an epic named '$name' already exists" "$out"
assert_eq "and leaves the first file alone" "# $text" "$(cat "$epic" 2>&1)"
out=$(run_se "$h" "$ideas" board add); rc=$?
assert_eq "add with no text exits 2" 2 "$rc"
assert_eq "add with no text says what to type" "se board add: say what the idea is (se board add <text>)" "$out"
out=$(run_se "$h" "$ideas" board add "?! ..."); rc=$?
assert_eq "add with no letter or digit exits 2" 2 "$rc"
out=$(run_se "$h" "$ideas" board add "日本語のアイデア"); rc=$?
assert_eq "an idea in another script is added under a dated name" \
  "0|added idea: idea-$today (.se/epics/idea-$today.md)" "$rc|$out"
assert_eq "and keeps its words as the title" "# 日本語のアイデア" "$(cat "$ideas/.se/epics/idea-$today.md" 2>&1)"
out=$(run_se "$h" "$ideas" board add "Идея на русском"); rc=$?
assert_eq "a second one the same day gets the next name" \
  "0|added idea: idea-$today-2 (.se/epics/idea-$today-2.md)" "$rc|$out"
rm -f "$ideas/.se/epics/idea-$today.md" "$ideas/.se/epics/idea-$today-2.md"
out=$(run_se "$h" "$ideas" board add --details "
Soft greens.
Rounded cards.

" -- "Calm colours"); rc=$?
assert_eq "add with details exits 0" "0|added idea: calm-colours (.se/epics/calm-colours.md)" "$rc|$out"
assert_eq "the details are the paragraph under the title" "# Calm colours

Soft greens.
Rounded cards." "$(cat "$ideas/.se/epics/calm-colours.md" 2>&1)"
assert_contains "and the card shows their first line" "$(run_se "$h" "$ideas" board --records)" \
  "CARD${t}idea${t}calm-colours${t}${t}Soft greens."
run_se "$h" "$ideas" board add --details "" -- "--details" >/dev/null
assert_eq "empty details add nothing, and after -- any words are the idea" "# --details" \
  "$(cat "$ideas/.se/epics/details.md" 2>&1)"
out=$(run_se "$h" "$ideas" board add --details "only details"); rc=$?
assert_eq "details without an idea exit 2" 2 "$rc"
out=$(run_se "$h" "$ideas" board add --details); rc=$?
assert_eq "--details without its text exits 2" 2 "$rc"
rm -f "$ideas/.se/epics/calm-colours.md" "$ideas/.se/epics/details.md"
run_se "$h" "$ideas" board add "tabs	and
newlines" >/dev/null
assert_eq "tabs and newlines become spaces" "# tabs and newlines" "$(cat "$ideas/.se/epics/tabs-and-newlines.md" 2>&1)"
add_wt "$ideas" worktree-side side
run_se "$h" "$ideas/.claude/worktrees/side" board add "From a worktree" >/dev/null
assert_eq "an idea added in a worktree lands in the main checkout" "# From a worktree" \
  "$(cat "$ideas/.se/epics/from-a-worktree.md" 2>&1)"
rm "$ideas/.se/epics/tabs-and-newlines.md" "$ideas/.se/epics/from-a-worktree.md"
git -C "$ideas" worktree remove "$ideas/.claude/worktrees/side"
git -C "$ideas" branch -q -D worktree-side

out=$(run_se "$h" "$ideas" board prioritise "$name"); rc=$?
assert_eq "prioritise exits 0" 0 "$rc"
assert_eq "prioritise says so" "prioritised: $name" "$out"
assert_eq "the file gains one line" "# $text

Prioritised: $today" "$(cat "$epic")"
assert_eq "and the card moves to Prioritised" "META${t}ideas${t}${ideas}${t}1${t}0
CARD${t}prioritised${t}${name}${t}${t}${text}${t}I-001${t}hand
NEXT${t}I-001${t}plan${t}start its worktree and plan it" "$(run_se "$h" "$ideas" board --records)"
assert_contains "the text view shows it there" "$(section "$(run_se "$h" "$ideas" board)" "PRIORITISED")" "  $name"
out=$(run_se "$h" "$ideas" board prioritise "$name"); rc=$?
assert_eq "prioritise again exits 0" 0 "$rc"
assert_eq "prioritise again says it already is" "$name is already prioritised" "$out"
assert_eq "prioritise again adds no second line" 1 "$(grep -c '^Prioritised:' "$epic")"

out=$(run_se "$h" "$ideas" board deprioritise "$name"); rc=$?
assert_eq "deprioritise exits 0" 0 "$rc"
assert_eq "deprioritise says so" "back to idea: $name" "$out"
assert_eq "the file is as it was" "# $text" "$(cat "$epic")"
assert_contains "and the card is an idea again" "$(run_se "$h" "$ideas" board --records)" "CARD${t}idea${t}${name}${t}"
out=$(run_se "$h" "$ideas" board deprioritise "$name"); rc=$?
assert_eq "deprioritise again exits 0" 0 "$rc"
assert_eq "deprioritise again says it already is" "$name is already an idea" "$out"

printf '# Ship\n\nGo live safely.\n\n## Notes\n\nmore\n' > "$ideas/.se/epics/ship.md"
cp "$ideas/.se/epics/ship.md" "$tmpdir/ship.orig"
out=$(run_se "$h" "$ideas" board prioritize ship)
assert_eq "the other spelling works" "prioritised: ship" "$out"
assert_eq "the line goes under the title" "# Ship

Prioritised: $today

Go live safely.

## Notes

more" "$(cat "$ideas/.se/epics/ship.md")"
assert_contains "the line is not taken for the idea's paragraph" "$(run_se "$h" "$ideas" board --records)" \
  "CARD${t}prioritised${t}ship${t}${t}Go live safely."
run_se "$h" "$ideas" board deprioritize ship >/dev/null
assert_eq "moving back leaves the file byte for byte" same \
  "$(cmp -s "$ideas/.se/epics/ship.md" "$tmpdir/ship.orig" && echo same || echo differs)"

printf '# Hand\n\nprioritized: yes\n\nwritten by hand\n' > "$ideas/.se/epics/hand.md"
assert_contains "a line written by hand counts" "$(run_se "$h" "$ideas" board --records)" \
  "CARD${t}prioritised${t}hand${t}${t}written by hand"
printf '# Split\n\n## Tasks\n\n- one: first thing\n' > "$ideas/.se/epics/split.md"
out=$(run_se "$h" "$ideas" board prioritise split); rc=$?
assert_eq "an epic with tasks: exits 1" 1 "$rc"
assert_eq "an epic with tasks: says why" "se board prioritise: 'split' has tasks already; their plans decide the column" "$out"
out=$(run_se "$h" "$ideas" board deprioritise split); rc=$?
assert_eq "an epic with tasks cannot go back either" "1|se board deprioritise: 'split' has tasks already; their plans decide the column" "$rc|$out"

out=$(run_se "$h" "$ideas" board prioritise nosuch); rc=$?
assert_eq "an unknown epic: exits 1" 1 "$rc"
assert_eq "an unknown epic: says so" "se board prioritise: no epic named 'nosuch' (se board lists them)" "$out"
# .se/epics/../outside.md is this file: an epic in every way but its place.
printf '# Outside\n' > "$ideas/.se/outside.md"
for bad in ../outside .hidden "a b" ""; do
  out=$(run_se "$h" "$ideas" board prioritise "$bad"); rc=$?
  assert_eq "'$bad' is no epic name: exits 2" 2 "$rc"
done
assert_eq "a path is never followed out of the epics folder" "# Outside" "$(cat "$ideas/.se/outside.md")"
assert_eq "the refusal names the rule" \
  "se board prioritise: 'a b' is not an epic name (letters, digits, dots, dashes and underscores)" \
  "$(run_se "$h" "$ideas" board prioritise "a b")"
out=$(run_se "$h" "$ideas" board prioritise); rc=$?
assert_eq "prioritise with no name exits 2" "2|se board prioritise: name the epic (se board prioritise <name>)" "$rc|$out"
out=$(run_se "$h" "$ideas" board prioritise ship extra); rc=$?
assert_eq "prioritise with two names exits 2" 2 "$rc"

printf 'RESULT pass=%d fail=%d\n' "$pass" "$fail"
[ "$fail" = 0 ]
