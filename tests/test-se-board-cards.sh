#!/bin/bash
# Board card checks: every card has a short id that never changes, an idea's
# card follows its worktree, Prioritised is ordered by hand, a plan's waves
# show as sub-cards, and `se board card` and `se board next` read all of it.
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

t=$'\t'
tmpdir=$(mktemp -d)
trap 'rm -rf "$tmpdir"' EXIT
home="$tmpdir/home"
mkdir -p "$home"
# No run here may add a fixture to the real common file.
export SE_HOME="$tmpdir/se-home"

# A fake gh: the pull-request list is the file FAKE_GH_OUT names, and one pull
# request's files are the file FAKE_GH_FILES names. With neither it fails, so
# no run here ever asks the real one.
fakebin="$tmpdir/fakebin"
mkdir -p "$fakebin"
cat > "$fakebin/gh" <<'GHEOF'
#!/bin/sh
case "$*" in
  *"pr view"*) [ -n "${FAKE_GH_FILES:-}" ] || exit 1; cat "$FAKE_GH_FILES" ;;
  *) [ -n "${FAKE_GH_OUT:-}" ] || exit 1; cat "$FAKE_GH_OUT" ;;
esac
GHEOF
chmod +x "$fakebin/gh"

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

run() { # dir args -> output of se board, with the fake gh
  local d=$1
  shift
  (cd "$d" && HOME="$home" PATH="$fakebin:$PATH" SE_COLOR=never "$se" board "$@" 2>&1)
}

status_of() { # dir args -> exit status of se board
  local d=$1
  shift
  (cd "$d" && HOME="$home" PATH="$fakebin:$PATH" SE_COLOR=never "$se" board "$@" >/dev/null 2>&1)
  echo $?
}

section() { # output heading -> the lines under that heading
  printf '%s\n' "$1" | awk -v h="$2" 'index($0, h) == 1 { on = 1; next } /^[A-Z]/ { on = 0 } on && NF'
}

cards_in() { # records column -> the ids in that column, in order, on one line
  printf '%s\n' "$1" | awk -F'\t' -v c="$2" '$1 == "CARD" && $2 == c { printf "%s%s", sep, $6; sep = " " }'
}

add_wt() { # repo name -> a worktree named after a card, off main
  git -C "$1" worktree add -q -b "worktree-$2" "$1/.claude/worktrees/$2" main
}

commit_file() { # checkout path content
  mkdir -p "$1/$(dirname "$2")"
  printf '%s\n' "$3" > "$1/$2"
  git -C "$1" add -- "$2"
  git -C "$1" commit -q -m "add $2"
}

plan_with() { # checklist -> a plan with both sections the board asks for
  printf '# Plan\n\n## Files\n\n- src/app.js: change\n\n## Test plan\n\n- through the command line\n\n## TODO\n\n%s\n' "$1"
}

two_steps='- [ ] 1. one -> verify: a
- [ ] 2. two -> verify: b'

three_waves='Wave 1 (parallel):
- [x] 1. lay the ground -> verify: a
- [x] 2. write the tests -> verify: b

Wave 2:
- [x] 3. build the thing -> verify: c
- [ ] 4. wire it in -> verify: d

Wave 3:
- [ ] 5. write it up -> verify: e'

# --- every card has an id ----------------------------------------------------------

gs="$tmpdir/garden-shed"
new_repo "$gs"
gsreal=$(git -C "$gs" rev-parse --show-toplevel)
mkdir -p "$gs/.se/epics"
printf '# Alpha idea\n' > "$gs/.se/epics/a.md"
printf '# Beta\n\nSecond.\n\n## Tasks\n- one: first thing\n- two: second thing\n' > "$gs/.se/epics/b.md"
add_wt "$gs" stray

out=$(run "$gs" --records)
assert_eq "each card carries an id, who set its column, and its next step" "META${t}garden-shed${t}${gsreal}${t}2${t}2
CARD${t}idea${t}a${t}${t}Alpha idea${t}GS-001${t}hand
NEXT${t}GS-001${t}wait${t}nothing until it is prioritised
CARD${t}prioritised${t}b${t}one${t}first thing${t}GS-003${t}work
NEXT${t}GS-003${t}plan${t}start its worktree and plan it
CARD${t}prioritised${t}b${t}two${t}second thing${t}GS-004${t}work
NEXT${t}GS-004${t}plan${t}start its worktree and plan it
CARD${t}prioritised${t}${t}stray${t}${t}GS-005${t}work
NEXT${t}GS-005${t}plan${t}plan it" "$out"
assert_eq "the ids are kept in one file, epics and tasks alike" \
  "1${t}epic${t}a
2${t}epic${t}b
3${t}task${t}one
4${t}task${t}two
5${t}task${t}stray" "$(cat "$gs/.se/ids")"
assert_eq "a second read gives the same ids" "$out" "$(run "$gs" --records)"

view=$(run "$gs")
assert_contains "the terminal view shows the id beside the name" "$(section "$view" IDEA)" "GS-001  a"
assert_contains "and beside a task" "$(section "$view" PRIORITISED)" "GS-003  b / one"
assert_contains "and beside a worktree no epic lists" "$(section "$view" "NO EPIC")" "GS-005  stray"

run "$gs" prioritise a >/dev/null
assert_contains "a card keeps its id when it moves" "$(run "$gs" --records)" "CARD${t}prioritised${t}a${t}${t}Alpha idea${t}GS-001${t}hand"

rm "$gs/.se/epics/a.md"
run "$gs" add Gamma ray >/dev/null
out=$(run "$gs" --records)
assert_contains "a new idea gets the next number, never one used before" "$out" "CARD${t}idea${t}gamma-ray${t}${t}Gamma ray${t}GS-006${t}hand"
assert_not_contains "and the card that went is gone" "$out" "GS-001"

assert_eq "the letters are the project's initials" "GS" "$(run "$gs" prefix)"
assert_eq "se board prefix sets them" "ids here now start SE-" "$(run "$gs" prefix se)"
assert_contains "and every id follows" "$(run "$gs" --records)" "${t}SE-006${t}hand"
assert_eq "the letters are kept in one small file" "SE" "$(cat "$gs/.se/prefix")"
assert_eq "letters that are not a prefix are refused" \
  "se board prefix: 'S!' is not a prefix (a letter, then up to five letters or digits)" "$(run "$gs" prefix 'S!')"
assert_eq "with a usage status" "2" "$(status_of "$gs" prefix 'S!')"
assert_eq "and the old letters stand" "SE" "$(run "$gs" prefix)"

# Six reads at once of a project with no ids yet must agree on them.
race="$tmpdir/race"
new_repo "$race"
mkdir -p "$race/.se/epics"
for n in 1 2 3 4 5 6 7 8; do printf '# Idea %s\n' "$n" > "$race/.se/epics/idea-$n.md"; done
for n in 1 2 3 4 5 6; do run "$race" --records > "$tmpdir/race.$n" & done
wait
assert_eq "reads at the same moment give each card one id" "8" "$(grep -c . "$race/.se/ids")"
assert_eq "no number is given twice" "" "$(cut -f1 "$race/.se/ids" | sort | uniq -d)"
assert_eq "no card is given two numbers" "" "$(cut -f2,3 "$race/.se/ids" | sort | uniq -d)"
assert_eq "and the lock is gone afterwards" "" "$(ls -d "$race/.se/"*.lock 2>/dev/null)"

# A project that never asked for a board still gets ids for its worktrees, in a
# folder git does not show.
plain="$tmpdir/plain"
new_repo "$plain"
add_wt "$plain" side
assert_contains "a worktree in a project with no epics has an id" "$(run "$plain" --records)" "CARD${t}prioritised${t}${t}side${t}${t}P-001${t}work"
assert_eq "and the project's git status stays clean" "" "$(git -C "$plain" status --porcelain)"

cloud="$tmpdir/cloud"
new_repo "$cloud"
mkdir -p "$cloud/.se/epics"
printf '# Far away\n' > "$cloud/.se/epics/far.md"
out=$(cd "$cloud" && CLAUDE_CODE_REMOTE=true HOME="$home" PATH="$fakebin:$PATH" SE_COLOR=never "$se" board --records 2>&1)
assert_contains "a cloud session reads the board without giving out ids" "$out" "CARD${t}idea${t}far${t}${t}Far away${t}${t}hand"
assert_eq "so two machines cannot give one number to two cards" "no" "$([ -e "$cloud/.se/ids" ] && echo yes || echo no)"

# --- an idea is one card, and its worktree is that card ----------------------------------

fw="$tmpdir/follow"
new_repo "$fw"
mkdir -p "$fw/.se/epics"
printf '# Solo work\n\nDo the thing.\n' > "$fw/.se/epics/solo.md"
assert_contains "an idea with no worktree is an idea" "$(run "$fw" --records)" "CARD${t}idea${t}solo${t}${t}Do the thing.${t}F-001${t}hand"

add_wt "$fw" solo
wt="$fw/.claude/worktrees/solo"
out=$(run "$fw" --records)
assert_contains "its worktree makes it Prioritised: planning has started" "$out" "CARD${t}prioritised${t}solo${t}${t}Do the thing.${t}F-001${t}work"
assert_contains "and the next step is its plan" "$out" "NEXT${t}F-001${t}plan${t}plan it"
assert_eq "the worktree is not a second card" "1" "$(printf '%s\n' "$out" | grep -c '^CARD')"
assert_eq "and has no second id" "1${t}epic${t}solo" "$(cat "$fw/.se/ids")"

mkdir -p "$wt/docs/plan"
printf '# Plan\n\n## Files\n\n- src/app.js: change\n\n## TODO\n\n%s\n' "$two_steps" > "$wt/docs/plan/worktree-solo.md"
out=$(run "$fw" --records)
assert_contains "a plan that is not ready keeps it in Prioritised, with the reason" "$out" "CARD${t}prioritised${t}solo${t}${t}plan started. Not ready: no test plan${t}F-001${t}work"
assert_contains "and the next step is to finish the plan" "$out" "NEXT${t}F-001${t}plan${t}finish the plan: no test plan"

plan_with "$two_steps" > "$wt/docs/plan/worktree-solo.md"
out=$(run "$fw" --records)
assert_contains "a complete plan moves the same card to Engineering ready" "$out" "CARD${t}ready${t}solo${t}${t}2 steps, test plan, files listed${t}F-001${t}work"
assert_contains "and the next step is to build it" "$out" "NEXT${t}F-001${t}build${t}build it"

mkdir -p "$wt/src"
printf 'code\n' > "$wt/src/app.js"
out=$(run "$fw" --records)
assert_contains "code moves it to In progress" "$out" "CARD${t}progress${t}solo${t}${t}0 of 2 steps done${t}F-001${t}work"
assert_contains "and the next step is the next open one" "$out" "NEXT${t}F-001${t}build${t}carry on with the next open step"
assert_contains "the terminal view shows the idea's card there" "$(section "$(run "$fw")" "IN PROGRESS")" "F-001  solo"

assert_eq "an idea whose work has started is not moved by hand" \
  "se board deprioritise: work on 'solo' has started; its plan decides the column" "$(run "$fw" deprioritise solo)"
assert_eq "with a failure status" "1" "$(status_of "$fw" deprioritise solo)"

# --- Prioritised is ordered by hand ------------------------------------------------------

rk="$tmpdir/ranked"
new_repo "$rk"
mkdir -p "$rk/.se/epics"
for n in ant bee cat dog; do printf '# The %s\n' "$n" > "$rk/.se/epics/$n.md"; done
run "$rk" --records >/dev/null
run "$rk" prioritise bee >/dev/null
run "$rk" prioritise R-003 >/dev/null
run "$rk" prioritise ant >/dev/null
assert_eq "a card is prioritised by its id too" "Prioritised:" "$(sed -n 's/^\(Prioritised:\).*/\1/p' "$rk/.se/epics/cat.md")"
assert_eq "a newly prioritised card goes to the bottom" "R-002 R-003 R-001" "$(cards_in "$(run "$rk" --records)" prioritised)"
assert_eq "the order is kept in one file, top first" "2
3
1" "$(cat "$rk/.se/order")"

assert_eq "se board rank moves a card to a place" "R-001 is now 1 of 3 in Prioritised" "$(run "$rk" rank R-001 1)"
assert_eq "and the column follows" "R-001 R-002 R-003" "$(cards_in "$(run "$rk" --records)" prioritised)"
assert_eq "a card is ranked by its name too" "R-003 is now 1 of 3 in Prioritised" "$(run "$rk" rank cat 1)"
assert_eq "and the others keep their order" "R-003 R-001 R-002" "$(cards_in "$(run "$rk" --records)" prioritised)"
assert_eq "a place past the end is the end" "R-003 is now 3 of 3 in Prioritised" "$(run "$rk" rank r-003 99)"
assert_eq "so the card is last" "R-001 R-002 R-003" "$(cards_in "$(run "$rk" --records)" prioritised)"
assert_contains "the terminal view lists Prioritised in that order" \
  "$(section "$(run "$rk")" PRIORITISED | tr -s ' \n' ' ')" "R-001 ant The ant R-002 bee The bee R-003 cat The cat"

assert_eq "only Prioritised is ordered" "se board rank: R-004 is under Idea; only Prioritised is ordered" "$(run "$rk" rank R-004 1)"
assert_eq "with a failure status" "1" "$(status_of "$rk" rank R-004 1)"
assert_eq "a card that is not there is named" "se board rank: no card R-099 here (se board lists them)" "$(run "$rk" rank R-099 1)"
assert_eq "another project's id is refused in words" "se board rank: no card XX-001 here: ids in this project start R-" "$(run "$rk" rank XX-001 1)"
for bad in "R-001 0" "R-001 x" "R-001" ""; do
  # shellcheck disable=SC2086
  assert_eq "rank refuses '$bad'" "se board rank: give a card and a place (se board rank <id> <place>)" "$(run "$rk" rank $bad)"
  # shellcheck disable=SC2086
  assert_eq "with a usage status" "2" "$(status_of "$rk" rank $bad)"
done
assert_eq "a refused rank changes nothing" "1
2
3" "$(cat "$rk/.se/order")"

run "$rk" deprioritise bee >/dev/null
assert_eq "a card sent back to ideas leaves the order" "1
3" "$(cat "$rk/.se/order")"

# An epic broken into tasks: the tasks stand where the epic stood.
printf '# The ant\n\nPrioritised: 2026-01-01\n\n## Tasks\n- t1: first\n- t2: second\n' > "$rk/.se/epics/ant.md"
assert_eq "tasks take their epic's place in the order" "R-005 R-006 R-003" "$(cards_in "$(run "$rk" --records)" prioritised)"
run "$rk" rank R-003 1 >/dev/null
assert_eq "and are ranked among the rest after that" "R-003 R-005 R-006" "$(cards_in "$(run "$rk" --records)" prioritised)"
run "$rk" rank R-006 1 >/dev/null
assert_eq "one task can go ahead of its sibling" "R-006 R-003 R-005" "$(cards_in "$(run "$rk" --records)" prioritised)"

printf 'not a number\n\n3\n3\n999\n' > "$rk/.se/order"
assert_eq "an order file edited badly still gives every card once" "R-003 R-005 R-006" "$(cards_in "$(run "$rk" --records)" prioritised)"

# --- a plan's waves are sub-cards ------------------------------------------------------------

wv="$tmpdir/waves"
new_repo "$wv"
git -C "$wv" remote add origin git@github.com:o/r.git
mkdir -p "$wv/.se/epics"
printf '# A job in waves\n\nDo the job in three goes.\n\nIt matters because of reasons.\n' > "$wv/.se/epics/job.md"
add_wt "$wv" job
job="$wv/.claude/worktrees/job"
jobreal=$(git -C "$job" rev-parse --show-toplevel)
commit_file "$job" docs/plan/worktree-job.md "$(plan_with "$three_waves")"
commit_file "$job" src/a.js "code"
commit_file "$job" tests/test-a.sh "a test"
commit_file "$job" docs/architecture/flow.md "# Flow"
commit_file "$job" docs/decisions/2026-01-02-use-x.md "## 2026-01-02 — Use X

Because Y was slower."

out=$(run "$wv" --records)
assert_contains "the card counts its steps" "$out" "CARD${t}progress${t}job${t}${t}3 of 5 steps done${t}W-001${t}work"
assert_contains "the next step names the wave" "$out" "NEXT${t}W-001${t}build${t}carry on with wave 2"
assert_contains "each wave is a sub-card with its own count" "$out" "WAVE${t}W-001${t}1${t}2${t}2
WAVE${t}W-001${t}2${t}1${t}2
WAVE${t}W-001${t}3${t}0${t}1"
view=$(section "$(run "$wv")" "IN PROGRESS")
assert_contains "the terminal view shows a finished wave under its card" "$view" "W-001.1  wave 1  done  2 of 2"
assert_contains "and one under way" "$view" "W-001.2  wave 2  in progress  1 of 2"
assert_contains "and one not started" "$view" "W-001.3  wave 3  waiting  0 of 1"

printf '# Prepared\n' > "$wv/.se/epics/prep.md"
add_wt "$wv" prep
commit_file "$wv/.claude/worktrees/prep" docs/plan/worktree-prep.md "$(plan_with 'Wave 1:
- [ ] 1. first -> verify: a

Wave 2:
- [ ] 2. second -> verify: b
- [ ] 3. third -> verify: c')"
out=$(run "$wv" --records)
assert_contains "a ready card says how many waves it has" "$out" "CARD${t}ready${t}prep${t}${t}2 waves, 3 steps, test plan, files listed${t}W-002${t}work"
assert_contains "and its next step is the first wave" "$out" "NEXT${t}W-002${t}build${t}build wave 1"

printf '# Finished building\n' > "$wv/.se/epics/fin.md"
add_wt "$wv" fin
commit_file "$wv/.claude/worktrees/fin" docs/plan/worktree-fin.md "$(plan_with '- [x] 1. only -> verify: a')"
commit_file "$wv/.claude/worktrees/fin" src/f.js "code"
out=$(run "$wv" --records)
assert_contains "a card with every step ticked asks for its pull request" "$out" "NEXT${t}W-003${t}pr${t}open the pull request"
assert_not_contains "a plan with no waves has no sub-cards" "$out" "WAVE${t}W-003"

# --- se board card: everything about one card ------------------------------------------------

card=$(run "$wv" card W-001)
assert_contains "card names the card and its column" "$card" "W-001 · job · In progress"
assert_contains "and its title" "$card" "A job in waves"
assert_contains "and why it is there" "$card" "3 of 5 steps done"
assert_contains "and the next step" "$card" "next: carry on with wave 2"
assert_contains "and the words that start it" "$card" "in a session: work on W-001"
assert_contains "the idea is shown whole" "$(section "$card" IDEA)" "It matters because of reasons."
waves=$(section "$card" WAVES)
assert_contains "each wave is listed" "$waves" "W-001.2  wave 2  in progress  1 of 2"
assert_contains "with its finished steps" "$waves" "[x] 3. build the thing -> verify: c"
assert_contains "and its open ones" "$waves" "[ ] 4. wire it in -> verify: d"
assert_contains "the plan's files are listed" "$(section "$card" "FILES IN THE PLAN")" "- src/app.js: change"
assert_contains "and its test plan" "$(section "$card" "TEST PLAN")" "- through the command line"
decisions=$(section "$card" DECISIONS)
assert_contains "a decision the work added shows by title" "$decisions" "Use X"
assert_contains "and in full" "$decisions" "Because Y was slower."
assert_contains "an architecture doc the work added is listed" "$(section "$card" "ARCHITECTURE DOCS")" "docs/architecture/flow.md"
assert_contains "and the tests it added" "$(section "$card" TESTS)" "tests/test-a.sh"
assert_not_contains "code is not listed as a test" "$(section "$card" TESTS)" "src/a.js"
assert_contains "with no pull request it says so" "$(section "$card" "PULL REQUEST")" "none yet"
assert_eq "a wave's id opens its card" "$card" "$(run "$wv" card W-001.2)"
assert_eq "and so does the card's name" "$card" "$(run "$wv" card job)"

rec=$(run "$wv" card --records W-001)
assert_contains "card --records starts with the card" "$rec" "CARD${t}progress${t}job${t}${t}3 of 5 steps done${t}W-001${t}work"
assert_contains "and gives the title" "$rec" "TITLE${t}A job in waves"
assert_contains "and each line of the idea" "$rec" "IDEA${t}Do the job in three goes.
IDEA${t}
IDEA${t}It matters because of reasons."
assert_contains "and each step under its wave" "$rec" "STEP${t}2${t}x${t}3. build the thing -> verify: c
STEP${t}2${t}-${t}4. wire it in -> verify: d"
assert_contains "and the plan's files" "$rec" "FILES${t}- src/app.js: change"
assert_contains "and its test plan" "$rec" "TEST${t}- through the command line"
assert_contains "and a decision with its text" "$rec" "DECISION${t}docs/decisions/2026-01-02-use-x.md${t}Use X
DTEXT${t}docs/decisions/2026-01-02-use-x.md${t}Because Y was slower."
assert_contains "and the docs" "$rec" "DOC${t}docs/architecture/flow.md"
assert_contains "and the tests" "$rec" "TESTFILE${t}tests/test-a.sh"
assert_not_contains "a branch that is not pushed gives no links" "$rec" "LINK${t}"

# The same card once pushed and in review.
tip=$(git -C "$wv" rev-parse refs/heads/worktree-job)
git -C "$wv" update-ref refs/remotes/origin/worktree-job "$tip"
printf '7\tworktree-job\tOPEN\t%s\n' "$tip" > "$tmpdir/job.prs"
rec=$(FAKE_GH_OUT="$tmpdir/job.prs" run "$wv" card --records W-001)
assert_contains "an open pull request moves the card to In review" "$rec" "CARD${t}review${t}job${t}${t}pull request 7${t}W-001${t}work"
assert_contains "and the next step is the review" "$rec" "NEXT${t}W-001${t}review${t}review pull request 7; the merge is yours"
assert_contains "the pull request is linked" "$rec" "PR${t}7${t}OPEN${t}https://github.com/o/r/pull/7"
assert_contains "and so are the files of a pushed branch" "$rec" "LINK${t}https://github.com/o/r/blob/worktree-job/"
assert_contains "the text view shows the pull request" "$(section "$(FAKE_GH_OUT="$tmpdir/job.prs" run "$wv" card W-001)" "PULL REQUEST")" "7, open  https://github.com/o/r/pull/7"

# A card whose branch is gone: the archived plan and the merged pull request remember it.
dn="$tmpdir/done"
new_repo "$dn"
commit_file "$dn" docs/plan/archive/worktree-old.md "$(plan_with 'Wave 1:
- [x] 1. the old thing -> verify: a')"
commit_file "$dn" docs/decisions/2026-01-03-keep-y.md "## 2026-01-03 — Keep Y

It was good enough."
mkdir -p "$dn/.se/epics"
printf '# The old work\n\nLong finished.\n' > "$dn/.se/epics/old.md"
printf '9\tworktree-old\tMERGED\tabc\n' > "$tmpdir/old.prs"
printf 'docs/decisions/2026-01-03-keep-y.md\ntests/test-old.sh\nsrc/old.js\n' > "$tmpdir/old.files"
card=$(FAKE_GH_OUT="$tmpdir/old.prs" FAKE_GH_FILES="$tmpdir/old.files" run "$dn" card D-001)
assert_contains "a finished card is Done" "$card" "D-001 · old · Done"
assert_contains "with nothing left to do" "$card" "next: finished"
assert_contains "its steps come from the filed plan" "$(section "$card" WAVES)" "[x] 1. the old thing -> verify: a"
assert_contains "its decisions from the merged pull request" "$(section "$card" DECISIONS)" "It was good enough."
assert_contains "and its tests" "$(section "$card" TESTS)" "tests/test-old.sh"
assert_contains "and the pull request itself" "$(section "$card" "PULL REQUEST")" "9, merged"

card=$(run "$gs" card SE-002)
assert_contains "an epic with tasks opens as the epic" "$card" "SE-002 · b"
assert_contains "listing each task and its column" "$(section "$card" TASKS)" "SE-003  one  prioritised"
assert_contains "its next step is its first open task's" "$card" "next: SE-003: start its worktree and plan it"

assert_eq "a card that is not there is named" "se board card: no card W-099 here (se board lists them)" "$(run "$wv" card W-099)"
assert_eq "with a failure status" "1" "$(status_of "$wv" card W-099)"
assert_eq "card with no card is a usage error" "se board card: name a card (se board card <id>)" "$(run "$wv" card)"
assert_eq "with a usage status" "2" "$(status_of "$wv" card)"
assert_eq "a name that is a path is refused" "se board card: no card ../../x here (se board lists them)" "$(run "$wv" card ../../x)"

# The last session in a card's worktree, so the work can be picked up again.
sessions="$home/.claude/projects/$(printf '%s' "$jobreal" | tr '/.' '--')"
mkdir -p "$sessions"
printf '{"type":"summary","aiTitle":"Build the job","cwd":"%s"}\n' "$jobreal" > "$sessions/older-111.jsonl"
touch -t 202601010101 "$sessions/older-111.jsonl"
printf '{"type":"summary","aiTitle":"Carry on","cwd":"%s"}\n' "$jobreal" > "$sessions/newer-222.jsonl"
out=$(run "$wv" --records)
assert_contains "a card with a worktree names its last session" "$out" "SESSION${t}W-001${t}newer-222${t}${jobreal}"
assert_not_contains "and only the last one" "$out" "older-111"
assert_contains "card gives the command that resumes it" "$(run "$wv" card W-001)" "resume: cd ${jobreal} && claude --resume newer-222"
assert_not_contains "a card with no session has no such line" "$(run "$wv" card W-002)" "resume:"

# The resume line is pasted into a shell: a folder with a space in it is quoted.
sp="$tmpdir/my shed"
new_repo "$sp"
run "$sp" add -- "Fix it" >/dev/null
add_wt "$sp" fix-it
spreal=$(cd "$sp/.claude/worktrees/fix-it" && pwd -P)
sessions="$home/.claude/projects/$(printf '%s' "$spreal" | sed 's/[^A-Za-z0-9]/-/g')"
mkdir -p "$sessions"
printf '{"type":"summary","aiTitle":"Fix","cwd":"%s"}\n' "$spreal" > "$sessions/spaced-333.jsonl"
assert_contains "a path with a space is quoted in the resume command" "$(run "$sp" card MS-001)" "resume: cd '${spreal}' && claude --resume spaced-333"

# An apostrophe ends a quoted word, so it has to be written outside the quotes.
ap="$tmpdir/o'k shed"
new_repo "$ap"
run "$ap" add -- "Fix it" >/dev/null
add_wt "$ap" fix-it
apreal=$(cd "$ap/.claude/worktrees/fix-it" && pwd -P)
sessions="$home/.claude/projects/$(printf '%s' "$apreal" | sed 's/[^A-Za-z0-9]/-/g')"
mkdir -p "$sessions"
printf '{"type":"summary","aiTitle":"Fix","cwd":"%s"}\n' "$apreal" > "$sessions/apos-444.jsonl"
line=$(run "$ap" card OKS-001 | grep '^resume: ')
assert_eq "a path with an apostrophe is quoted for the shell" \
  "resume: cd '$(cd "$tmpdir" && pwd -P)/o'\\''k shed/.claude/worktrees/fix-it' && claude --resume apos-444" "$line"
printf '%s\n' "${line#resume: }" | bash -n 2>/dev/null
assert_eq "and the shell can read that command" "0" "$?"

# --- an idea may not take a name a pull request already owns -----------------------------------

pn="$tmpdir/pr-names"
new_repo "$pn"
run "$pn" add -- "First" >/dev/null
printf '7\tdocs\tMERGED\taaa\n9\tfeature/search\tOPEN\tbbb\n11\tworktree-export\tOPEN\tccc\n12\tretired\tCLOSED\tddd\n' > "$tmpdir/names.prs"
for word in Docs Search Export; do
  name=$(printf '%s' "$word" | tr '[:upper:]' '[:lower:]')
  assert_eq "add refuses '$name', which a pull request owns" \
    "se board add: '$name' is already the name of other work here; word the idea differently" \
    "$(FAKE_GH_OUT="$tmpdir/names.prs" run "$pn" add -- "$word")"
  assert_eq "with a failure status for '$name'" "1" "$(FAKE_GH_OUT="$tmpdir/names.prs" status_of "$pn" add -- "$word")"
  assert_eq "and no epic file for '$name'" "no" "$([ -e "$pn/.se/epics/$name.md" ] && echo yes || echo no)"
done
assert_eq "a refused idea takes no id" "1${t}epic${t}first" "$(cat "$pn/.se/ids")"
assert_eq "a closed pull request does not hold its name" "added idea: retired (.se/epics/retired.md)" \
  "$(FAKE_GH_OUT="$tmpdir/names.prs" run "$pn" add -- "Retired")"

nogh="$tmpdir/nogh"
mkdir -p "$nogh"
for tool in bash sh env git sed cat grep awk date stat tr head tail basename dirname mkdir rmdir rm wc sort cut mv sleep; do
  tp=$(command -v "$tool" 2>/dev/null) && [ -x "$tp" ] && ln -sf "$tp" "$nogh/$tool"
done
assert_eq "with no gh a fresh name is still added" "added idea: fresh (.se/epics/fresh.md)" \
  "$(cd "$pn" && HOME="$home" PATH="$nogh" SE_COLOR=never "$se" board add -- "Fresh" 2>&1)"

# Ideas are numbered as they are written down, not in the order of their file names.
ord="$tmpdir/ordered"
new_repo "$ord"
run "$ord" add -- "Zebra first" >/dev/null
run "$ord" add -- "Apple second" >/dev/null
assert_eq "ids follow the order ideas were added" "1${t}epic${t}zebra-first
2${t}epic${t}apple-second" "$(cat "$ord/.se/ids")"

# --- se board next: what has a step waiting ---------------------------------------------------

for n in maybe late soon; do printf '# %s\n' "$n" > "$wv/.se/epics/$n.md"; done
run "$wv" prioritise soon >/dev/null
run "$wv" prioritise late >/dev/null
next=$(FAKE_GH_OUT="$tmpdir/job.prs" run "$wv" next)
assert_eq "next lists started work first, then Prioritised in its order" "W-001 W-003 W-002 W-006 W-004" \
  "$(printf '%s\n' "$next" | awk '{ printf "%s%s", sep, $1; sep = " " }')"
assert_contains "each line says the step" "$next" "W-001  in review          review pull request 7; the merge is yours"
assert_contains "and names the card" "$next" "build wave 1  (prep)"
assert_not_contains "an idea not prioritised is not waiting" "$next" "maybe"
assert_eq "with nothing waiting it says so" "nothing is waiting: prioritise an idea (se board prioritise <id>)" "$(run "$cloud" next)"
assert_eq "next takes no argument" "2" "$(status_of "$wv" next soon)"

# --- the status view names each worktree's card ---------------------------------------

status_view() { # dir -> the plain status view
  (cd "$1" && HOME="$home" PATH="$fakebin:$PATH" SE_COLOR=never SE_NO_PROMPT=1 "$se" 2>&1)
}
view=$(status_view "$wv")
assert_contains "the status view names an idea's card under its worktree" "$view" "  card W-001 · job"
assert_contains "and a worktree no epic lists" "$(status_view "$gs")" "  card SE-005 · stray"
add_wt "$gs" one
assert_contains "and a task with its epic" "$(status_view "$gs")" "  card SE-003 · b / one"

bare="$tmpdir/unnumbered"
new_repo "$bare"
add_wt "$bare" loose
view=$(status_view "$bare")
assert_not_contains "a worktree with no id yet shows no card line" "$view" "  card "
assert_eq "and the status view gives out no ids" "no" "$([ -e "$bare/.se" ] && echo yes || echo no)"

help=$(cd "$wv" && "$se" help 2>&1)
for verb in "board card <id>" "board next" "board rank <id> <place>" "board prefix"; do
  assert_contains "se help lists $verb" "$help" "$verb"
done

# --- a new idea may not take the name of other work ----------------------------------

tk="$tmpdir/taken"
new_repo "$tk"
commit_file "$tk" docs/plan/archive/worktree-fix-login.md "$(plan_with "$two_steps")"
git -C "$tk" branch release
assert_eq "an idea named like a finished plan is refused" \
  "se board add: 'fix-login' is already the name of other work here; word the idea differently" "$(run "$tk" add Fix login)"
assert_eq "with a failure status" "1" "$(status_of "$tk" add Fix login)"
assert_eq "an idea named like a branch is refused" \
  "se board add: 'release' is already the name of other work here; word the idea differently" "$(run "$tk" add Release)"
assert_eq "with a failure status too" "1" "$(status_of "$tk" add Release)"
assert_eq "and nothing is written" "no" "$([ -e "$tk/.se" ] && echo yes || echo no)"

# --- what is a wave header -------------------------------------------------------------

waved() { # repo checklist -> a repository whose one card, w, has that plan
  new_repo "$1"
  add_wt "$1" w
  commit_file "$1/.claude/worktrees/w" docs/plan/worktree-w.md "$(plan_with "$2")"
}
kinds() { # records kind -> the lines of that kind
  printf '%s\n' "$1" | awk -F'\t' -v k="$2" '$1 == k'
}

waved "$tmpdir/prose" "wave 2's verification.

$two_steps"
assert_eq "prose that begins with a wave is not a header" "" "$(kinds "$(run "$tmpdir/prose" card --records w)" WAVE)"

waved "$tmpdir/wrapped" 'Wave 1:
- [ ] 1. one -> verify: a, and then
  wave 2 can start
- [ ] 2. two -> verify: b

Wave 2:
- [ ] 3. three -> verify: c'
assert_eq "a wrapped step line is not a header" "WAVE${t}W-001${t}1${t}0${t}2
WAVE${t}W-001${t}2${t}0${t}1" "$(kinds "$(run "$tmpdir/wrapped" --records)" WAVE)"

waved "$tmpdir/nought" 'Wave 0:
- [x] 1. clear the ground -> verify: a

**Wave 1** (parallel):
- [ ] 2. build -> verify: b'
rec=$(run "$tmpdir/nought" card --records w)
assert_eq "wave 0 is a wave" "WAVE${t}N-001${t}0${t}1${t}1
WAVE${t}N-001${t}1${t}0${t}1" "$(kinds "$rec" WAVE)"
assert_eq "and its step is under it" "STEP${t}0${t}x${t}1. clear the ground -> verify: a
STEP${t}1${t}-${t}2. build -> verify: b" "$(kinds "$rec" STEP)"
view=$(run "$tmpdir/nought" card w)
assert_contains "the card view shows wave 0 and its step" "$(section "$view" WAVES)" "N-001.0  wave 0  done  1 of 1
    [x] 1. clear the ground"
assert_not_contains "and no step is left loose" "$view" "
STEPS
"

waved "$tmpdir/headed" '## Wave 1

- [x] 1. one -> verify: a

## Wave 2 (parallel)

- [ ] 2. two -> verify: b

## Later

- [ ] 3. three -> verify: c'
want="WAVE${t}H-001${t}1${t}1${t}1
WAVE${t}H-001${t}2${t}0${t}1"
assert_eq "waves written as headings are counted" "$want" "$(kinds "$(run "$tmpdir/headed" --records)" WAVE)"
rec=$(run "$tmpdir/headed" card --records w)
assert_eq "card gives the same counts" "$want" "$(kinds "$rec" WAVE)"
assert_eq "and puts each step under its heading" "STEP${t}1${t}x${t}1. one -> verify: a
STEP${t}2${t}-${t}2. two -> verify: b
STEP${t}${t}-${t}3. three -> verify: c" "$(kinds "$rec" STEP)"
assert_eq "a step under another heading is in no wave" "  [ ] 3. three -> verify: c" \
  "$(section "$(run "$tmpdir/headed" card w)" STEPS)"

waved "$tmpdir/summary" 'Wave 2: the last part
Wave 1: the first part

Wave 1:
- [ ] 1. one -> verify: a

Wave 2:
- [ ] 2. two -> verify: b'
assert_eq "waves come in the order of the checklist" "WAVE${t}S-001${t}1${t}0${t}1
WAVE${t}S-001${t}2${t}0${t}1" "$(kinds "$(run "$tmpdir/summary" --records)" WAVE)"

# --- a wave's title ------------------------------------------------------------------

waved "$tmpdir/titled" 'Wave 1: Sort the Prioritised column
- [x] 1. one -> verify: a

Wave 2 (needs a yes, then `push`): The board in the terminal
- [ ] 2. two -> verify: b

**Wave 3: Ship it**
- [ ] 3. three -> verify: c

## Wave 4: As a heading

- [ ] 4. four -> verify: d

Wave 5:
- [ ] 5. five -> verify: e

Wave 6 (parallel)
- [ ] 6. six -> verify: f

Wave 7: abcdefghijabcdefghijabcdefghijabcdefghijabcdefghijabcdefghijabcdefghijabcdefghijabcdefghij
- [ ] 7. seven -> verify: g

**Wave 8:** Bold up to the colon
- [ ] 8. eight -> verify: h

**Wave 9** (parallel): Bold number, then a note
- [ ] 9. nine -> verify: i'
want="WAVE${t}T-001${t}1${t}1${t}1${t}Sort the Prioritised column
WAVE${t}T-001${t}2${t}0${t}1${t}The board in the terminal
WAVE${t}T-001${t}3${t}0${t}1${t}Ship it
WAVE${t}T-001${t}4${t}0${t}1${t}As a heading
WAVE${t}T-001${t}5${t}0${t}1
WAVE${t}T-001${t}6${t}0${t}1
WAVE${t}T-001${t}7${t}0${t}1${t}abcdefghijabcdefghijabcdefghijabcdefghijabcdefghijabcdefghijabcdefghijabcdefghij
WAVE${t}T-001${t}8${t}0${t}1${t}Bold up to the colon
WAVE${t}T-001${t}9${t}0${t}1${t}Bold number, then a note"
assert_eq "a wave's title follows its records" "$want" "$(kinds "$(run "$tmpdir/titled" --records)" WAVE)"
assert_eq "and card's records" "$want" "$(kinds "$(run "$tmpdir/titled" card --records w)" WAVE)"
# Only a card being built lists its waves in the terminal.
commit_file "$tmpdir/titled/.claude/worktrees/w" src/t.js "code"
view=$(run "$tmpdir/titled")
assert_contains "the terminal view ends a wave's line with its title" "$view" "
      T-001.1  wave 1  done  1 of 1  Sort the Prioritised column
      T-001.2  wave 2  waiting  0 of 1  The board in the terminal
"
assert_contains "and leaves a wave with none as it was" "$view" "
      T-001.5  wave 5  waiting  0 of 1
      T-001.6  wave 6  waiting  0 of 1
"
waves=$(section "$(run "$tmpdir/titled" card w)" WAVES)
assert_contains "the card view does the same" "$waves" "  T-001.4  wave 4  waiting  0 of 1  As a heading
    [ ] 4. four -> verify: d
  T-001.5  wave 5  waiting  0 of 1
    [ ] 5. five -> verify: e"

# --- card keeps where paragraphs end ------------------------------------------------

pa="$tmpdir/paragraphs"
new_repo "$pa"
mkdir -p "$pa/.se/epics"
printf '# Paragraphs\n\nidea one\nidea wrapped\n\n\nidea two\n\n' > "$pa/.se/epics/w.md"
add_wt "$pa" w
paw="$pa/.claude/worktrees/w"
commit_file "$paw" docs/plan/worktree-w.md '# Plan

## Files

| Path | Why |

- a.sh

## Test plan

first paragraph
wrapped on



second paragraph

## TODO

- [ ] 1. one -> verify: a'
commit_file "$paw" docs/decisions/2026-01-02-gap.md '## 2026-01-02 — Gap

**Decided.** this.

**Why.** that.
'
rec=$(run "$pa" card --records w)
assert_eq "a blank between idea paragraphs is one empty record" "IDEA${t}idea one
IDEA${t}idea wrapped
IDEA${t}
IDEA${t}idea two" "$(kinds "$rec" IDEA)"
assert_eq "and between the files" "FILES${t}| Path | Why |
FILES${t}
FILES${t}- a.sh" "$(kinds "$rec" FILES)"
assert_eq "and between test plan paragraphs" "TEST${t}first paragraph
TEST${t}wrapped on
TEST${t}
TEST${t}second paragraph" "$(kinds "$rec" TEST)"
dg="DTEXT${t}docs/decisions/2026-01-02-gap.md${t}"
assert_eq "and inside a decision" "$dg**Decided.** this.
$dg
$dg**Why.** that." "$(kinds "$rec" DTEXT)"
view=$(run "$pa" card w)
assert_contains "the text view has no empty line in the idea" "$view" "IDEA
  idea one
  idea wrapped
  idea two
"
assert_contains "nor in the files or the test plan" "$view" "FILES IN THE PLAN
  | Path | Why |
  - a.sh

TEST PLAN
  first paragraph
  wrapped on
  second paragraph
"
assert_contains "nor in a decision" "$view" "  Gap  (docs/decisions/2026-01-02-gap.md)
    **Decided.** this.
    **Why.** that."

many=$(for n in $(seq 125); do printf 'point %s\n\n' "$n"; done)
waved "$tmpdir/capped" "## Test plan

$many"
rec=$(run "$tmpdir/capped" card --records w)
# A plain check carries its how-to on a second line, so the cap leaves room for sixty checks.
# plan_with's own test plan line is the first of the hundred and twenty.
assert_eq "the cap counts lines with words only" "120" "$(kinds "$rec" TEST | grep -c "${t}.")"
assert_eq "and no empty record ends the section" "TEST${t}point 119" "$(kinds "$rec" TEST | tail -1)"

# --- a plan's plain words ------------------------------------------------------------

pw="$tmpdir/plainwords"
new_repo "$pw"
mkdir -p "$pw/.se/epics"
printf '# Words\n\nThe idea itself.\n' > "$pw/.se/epics/w.md"
add_wt "$pw" w
commit_file "$pw/.claude/worktrees/w" docs/plan/worktree-w.md '# Plan

## In Plain Words  

You will see the sentences.
Nothing else changes.


We will know when the card shows them.

## Test plan

- An idea is still there after a restart.
  - how: through the command line

## TODO

- [ ] 1. one -> verify: a'
rec=$(run "$pw" card --records w)
assert_eq "the plain words come out, a blank between paragraphs as one record" "PLAIN${t}You will see the sentences.
PLAIN${t}Nothing else changes.
PLAIN${t}
PLAIN${t}We will know when the card shows them." "$(kinds "$rec" PLAIN)"
assert_eq "an indented line of the test plan keeps its spaces" "TEST${t}- An idea is still there after a restart.
TEST${t}  - how: through the command line" "$(kinds "$rec" TEST)"
view=$(run "$pw" card w)
assert_contains "the text view prints them before the idea" "$view" "
IN PLAIN WORDS
  You will see the sentences.
  Nothing else changes.
  We will know when the card shows them.

IDEA
  The idea itself."
assert_eq "a plan without the section has no plain records" "" "$(kinds "$(run "$pa" card --records w)" PLAIN)"
assert_not_contains "nor the heading in the view" "$(run "$pa" card w)" "IN PLAIN WORDS"

waved "$tmpdir/wordy" "## In plain words

$(for n in $(seq 15); do printf 'sentence %s\n\n' "$n"; done)"
assert_eq "at most twelve lines of plain words" "PLAIN${t}sentence 12" "$(kinds "$(run "$tmpdir/wordy" card --records w)" PLAIN | tail -1)"

# --- a lock left behind is taken over safely -----------------------------------------

stale_lock() { # repo -> an id lock from a run that died long ago
  mkdir -p "$1/.se/ids.lock"
  touch "$1/.se/ids.lock/left"
  touch -t 202601010101 "$1/.se/ids.lock"
}

stuck="$tmpdir/stuck"
new_repo "$stuck"
mkdir -p "$stuck/.se/epics"
printf '# Waiting\n' > "$stuck/.se/epics/waiting.md"
stale_lock "$stuck"
# exec, so that the process to kill is se itself.
(cd "$stuck" && HOME="$home" PATH="$fakebin:$PATH" SE_COLOR=never exec "$se" board --records >/dev/null 2>&1) &
reader=$!
for ((n = 0; n < 100; n++)); do
  kill -0 "$reader" 2>/dev/null || break
  sleep 0.1
done
if kill -0 "$reader" 2>/dev/null; then
  kill "$reader"
  notok "a stale lock holding a file does not hang a read"
else
  ok "a stale lock holding a file does not hang a read"
fi
wait "$reader" 2>/dev/null
assert_eq "and the card gets its id" "1${t}epic${t}waiting" "$(cat "$stuck/.se/ids" 2>/dev/null)"

taken="$tmpdir/takeover"
new_repo "$taken"
mkdir -p "$taken/.se/epics"
for n in 1 2 3 4 5 6 7 8; do printf '# Idea %s\n' "$n" > "$taken/.se/epics/idea-$n.md"; done
mkdir "$taken/.se/ids.lock"
touch -t 202601010101 "$taken/.se/ids.lock"
for n in 1 2 3 4 5 6 7 8; do run "$taken" --records > "$tmpdir/takeover.$n" & done
wait
assert_eq "reads that find a stale lock leave one line per card" "8" "$(grep -c . "$taken/.se/ids")"
assert_eq "and no card has two numbers" "" "$(cut -f2,3 "$taken/.se/ids" | sort | uniq -d)"
assert_eq "and no lock is left" "" "$(ls -d "$taken/.se/"ids.lock* 2>/dev/null)"

# One round can pass by luck of timing; five rarely do.
twice=""
for round in 1 2 3 4 5; do
  again="$tmpdir/takeover-$round"
  new_repo "$again"
  mkdir -p "$again/.se/epics"
  for n in 1 2 3 4 5 6 7 8; do printf '# Idea %s\n' "$n" > "$again/.se/epics/idea-$n.md"; done
  mkdir "$again/.se/ids.lock"
  touch -t 202601010101 "$again/.se/ids.lock"
  for n in 1 2 3 4 5 6 7 8; do run "$again" --records > /dev/null & done
  wait
  twice="$twice$(grep -c . "$again/.se/ids") "
done
assert_eq "C22.1 five rounds of eight reads at a stale lock each leave one line per card" "8 8 8 8 8 " "$twice"

# A waiter that died while it was removing a stale lock leaves its own folder behind.
dead="$tmpdir/dead-breaker"
new_repo "$dead"
mkdir -p "$dead/.se/epics"
printf '# Waiting\n' > "$dead/.se/epics/waiting.md"
mkdir "$dead/.se/ids.lock" "$dead/.se/ids.lock.breaking"
touch -t 202601010101 "$dead/.se/ids.lock" "$dead/.se/ids.lock.breaking"
run "$dead" --records > /dev/null
assert_eq "C22.2 a read still gives the card its id past a folder a dead waiter left" \
  "1${t}epic${t}waiting" "$(cat "$dead/.se/ids" 2>/dev/null)"
assert_eq "C22.2 and no lock folder is left" "" "$(ls -d "$dead/.se/"ids.lock* 2>/dev/null)"

# --- an ids file with no final newline -------------------------------------------------

nl="$tmpdir/newline"
new_repo "$nl"
mkdir -p "$nl/.se/epics"
printf '# First\n' > "$nl/.se/epics/aa.md"
printf '# Second\n' > "$nl/.se/epics/bb.md"
printf '1\tepic\taa' > "$nl/.se/ids"
want="CARD${t}idea${t}aa${t}${t}First${t}N-001${t}hand
CARD${t}idea${t}bb${t}${t}Second${t}N-002${t}hand"
assert_eq "an ids file with no final newline keeps its ids" "$want" "$(kinds "$(run "$nl" --records)" CARD)"
assert_eq "on the next read too" "$want" "$(kinds "$(run "$nl" --records)" CARD)"

# --- a name is looked up among the cards on the board ----------------------------------

fd="$tmpdir/found"
new_repo "$fd"
mkdir -p "$fd/.se/epics"
printf '# Pay people\n\nPrioritised: 2026-01-01\n' > "$fd/.se/epics/pay.md"
printf '2\ttask\tpay\n4\tepic\tpay\n' > "$fd/.se/ids"
assert_contains "card finds the live card, past an id no card has" "$(run "$fd" card pay)" "F-004 · pay · Prioritised"
assert_eq "and so does rank" "F-004 is now 1 of 1 in Prioritised" "$(run "$fd" rank pay 1)"
printf '# Money\n\n## Tasks\n- pay: move it\n' > "$fd/.se/epics/money.md"
assert_contains "an epic is preferred to a task of the same name" "$(run "$fd" card pay)" "F-004 · pay · Prioritised"

# --- an order that cannot be written ---------------------------------------------------

ro="$tmpdir/unwritable"
new_repo "$ro"
mkdir -p "$ro/.se/epics"
printf '# The ant\n' > "$ro/.se/epics/ant.md"
printf '# The bee\n' > "$ro/.se/epics/bee.md"
run "$ro" prioritise ant >/dev/null
rm -f "$ro/.se/order"
mkdir "$ro/.se/order"
assert_eq "rank says when the order could not be written" "se board rank: could not write .se/order" "$(run "$ro" rank ant 1)"
assert_eq "with a failure status" "1" "$(status_of "$ro" rank ant 1)"
assert_eq "so does prioritise" "se board prioritise: could not write .se/order" "$(run "$ro" prioritise bee)"
assert_eq "no half-written order is left behind" "" "$(ls -A "$ro/.se/order"; ls "$ro/.se/" | grep '^order\.')"
rmdir "$ro/.se/order" 2>/dev/null || rm -rf "$ro/.se/order"

echo
echo "RESULT pass=$pass fail=$fail"
[ "$fail" -eq 0 ]
