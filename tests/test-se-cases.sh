#!/bin/bash
# Fixture-driven checks of `se cases`: every case id in the branch's
# docs/plan/<branch>.cases.md must be named, as a whole token, on a line the
# branch added to a test file. Each case builds a throwaway repo under mktemp and
# drives scripts/se against it. Fixture ids use steps 91 and up, so that this
# file never names a case of a real branch by accident.
set -u
unset CLAUDE_CODE_REMOTE SE_CODEX \
  GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL

here="$(cd "$(dirname "$0")" && pwd)"
se="$(cd "$here/.." && pwd)/scripts/se"

pass=0
fail=0
ok() { pass=$((pass + 1)); printf 'ok - %s\n' "$1"; }
notok() { fail=$((fail + 1)); printf 'not ok - %s\n' "$1"; }

assert_eq() { # desc expected actual
  if [ "$2" = "$3" ]; then ok "$1"; else notok "$1 (expected [$2], got [$3])"; fi
}
assert_contains() { # desc haystack needle
  case "$2" in
    *"$3"*) ok "$1" ;;
    *) notok "$1 (missing: $3 in: $2)" ;;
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
emptyhome="$tmpdir/home"
mkdir -p "$emptyhome"
# Any `se` run in a repository lists it in SE_HOME; keep that inside this file's folder.
export SE_HOME="$tmpdir/se-home"

put() { # relative path, lines... : write a file in $repo
  local f=$1
  shift
  mkdir -p "$(dirname "$repo/$f")"
  printf '%s\n' "$@" > "$repo/$f"
}

commit_all() {
  git -C "$repo" add -A
  git -C "$repo" commit -q -m work
}

n=0
repo=""
# new_repo: main with one commit (old_test.sh names C91.1), then branch feature/x.
new_repo() {
  n=$((n + 1))
  repo="$tmpdir/r$n"
  mkdir -p "$repo"
  git -C "$repo" init -q -b main
  git -C "$repo" config user.email test@example.com
  git -C "$repo" config user.name Test
  put .gitignore 'ignored_test.txt'
  put old_test.sh '# C91.1 named before the branch existed'
  commit_all
  git -C "$repo" switch -q -c feature/x
}

CF=docs/plan/feature-x.cases.md
two_cases() {
  put "$CF" '# Cases' '' 'Prose is ignored.' '' '## Step 91' \
    '- C91.1 empty input is refused' '- C91.2 a second run changes nothing'
}

run() { # se cases args... -> sets out, rc
  out=$(cd "$repo" && HOME="$emptyhome" SE_COLOR=never bash "$se" cases "$@" 2>&1)
  rc=$?
}

# --- no cases file --------------------------------------------------------
new_repo
run
assert_eq "C6.1 no cases file: one line saying so" \
  "No cases file for feature/x (docs/plan/feature-x.cases.md)." "$out"
assert_eq "C6.1 no cases file: exit 0" 0 "$rc"

# --- uncovered, then covered ----------------------------------------------
new_repo
two_cases
put t_test.sh 'ok "C91.1 empty input"'
commit_all
run
assert_eq "C6.2 a case named in no changed file: id, text and summary" \
  "C91.2 a second run changes nothing
1 of 2 cases have no test" "$out"
assert_eq "C6.2 a case named in no changed file: exit 1" 1 "$rc"

put t_test.sh 'ok "C91.1 empty input"' 'ok "second run (C91.2)."'
run
assert_eq "C6.3 every case named: one line" "All 2 cases are named in a test." "$out"
assert_eq "C6.3 every case named: exit 0" 0 "$rc"

# --- unchanged files ------------------------------------------------------
new_repo
two_cases
put t_test.sh '# C91.2'
commit_all
run
assert_contains "C6.4 an id only in a file unchanged since the base does not count" \
  "$out" "C91.1 empty input is refused"
assert_eq "C6.4 unchanged file: exit 1" 1 "$rc"
touch -t 203001010000 "$repo/old_test.sh"
run
assert_eq "C6.4 a touched but unchanged file does not count" 1 "$rc"
# The base moves on and edits old_test.sh: the branch still did not change it.
git -C "$repo" switch -q main
put old_test.sh '# C91.1 named before the branch existed' '# base moved'
commit_all
git -C "$repo" switch -q feature/x
run
assert_eq "C6.4 a file only the base changed since the fork does not count" 1 "$rc"
# A committed change the working tree has put back is no change either.
put old_test.sh '# C91.1 named before the branch existed' '# branch edit'
commit_all
put old_test.sh '# C91.1 named before the branch existed'
run
assert_eq "C6.4 a change put back to the base's content does not count" 1 "$rc"
put old_test.sh '# C91.1 named before the branch existed' '# modified, not committed: C91.1'
run
assert_eq "C6.3 a modified, uncommitted file counts" 0 "$rc"
git -C "$repo" add old_test.sh
run
assert_eq "C6.3 a staged file counts" 0 "$rc"

# --- docs/ -----------------------------------------------------------------
new_repo
two_cases
put docs/plan/feature-x.md '- [ ] do C91.1 and C91.2'
put docs/tests/notes.md 'C91.1 C91.2'
commit_all
put docs/tests/untracked.md 'C91.1 C91.2'
run
assert_contains "C6.5 ids only in the cases file, the plan and docs/ do not count" \
  "$out" "2 of 2 cases have no test"
assert_eq "C6.5 docs only: exit 1" 1 "$rc"

# --- whole token ------------------------------------------------------------
new_repo
two_cases
put t_test.sh 'C91.10 C91.1x XC91.1 C91.1_b C91.1.2 v2.C91.1 C91x1' 'C91.2'
run
assert_eq "C6.6 a longer token does not satisfy a shorter id" \
  "C91.1 empty input is refused
1 of 2 cases have no test" "$out"
put t_test.sh 'covers C91.1.' 'C91.2,'
run
assert_eq "C6.6 a full stop or comma after the id is fine" 0 "$rc"
put t_test.sh '[C91.1-C91.2]'
run
assert_eq "C6.6 brackets and a dash around ids are fine" 0 "$rc"

# --- untracked and ignored ---------------------------------------------------
new_repo
two_cases
put sub/new_test.sh 'C91.1'
put ignored_test.txt 'C91.2'
run
assert_eq "C6.7 an untracked test counts; an ignored file does not" \
  "C91.2 a second run changes nothing
1 of 2 cases have no test" "$out"
out=$(cd "$repo/sub" && SE_COLOR=never bash "$se" cases 2>&1)
assert_contains "C6.7 the same from a subfolder" "$out" "1 of 2 cases have no test"
if ln -s ../docs/plan/feature-x.cases.md "$repo/sub/link_test" 2>/dev/null; then
  run
  assert_contains "C6.5 a link into docs/ does not count" "$out" "1 of 2 cases have no test"
fi

# --- --step ------------------------------------------------------------------
new_repo
put "$CF" '## Step 91' '- C91.1 one' '' '## Step 92: the other' '- C92.1 two' '' '## Step 93' 'none yet'
put t_test.sh 'C91.1'
run --step 91
assert_eq "C6.8 --step limits the check: covered step" "All 1 cases are named in a test." "$out"
assert_eq "C6.8 --step covered: exit 0" 0 "$rc"
run --step 92
assert_eq "C6.8 --step limits the check: uncovered step" "C92.1 two
1 of 1 cases have no test" "$out"
assert_eq "C6.8 --step uncovered: exit 1" 1 "$rc"
run --step 93
assert_eq "C6.8 a step with no cases says so" "Step 93 has no cases in $CF." "$out"
assert_eq "C6.8 a step with no cases: exit 0" 0 "$rc"
run --step
assert_eq "C6.8 --step without a number: exit 2" 2 "$rc"
run --step two
assert_eq "C6.8 --step with a word: exit 2" 2 "$rc"
run --stpe 91
assert_eq "C6.8 an unknown option: exit 2" 2 "$rc"

# --- malformed ----------------------------------------------------------------
new_repo
put "$CF" '## Step 91' '- C91.1 one' '## Step 92' '- C92.1 two' '- C92.1 again'
run
assert_contains "C6.9 a duplicate id names the line" "$out" "line 5"
assert_contains "C6.9 a duplicate id is named" "$out" "C92.1"
assert_eq "C6.9 duplicate id: exit 2" 2 "$rc"
run --step 91
assert_eq "C6.9 duplicate in another step is still exit 2" 2 "$rc"
put "$CF" '## Step 91' '- C91.1 one' '- C92.1 wrong step'
run
assert_contains "C6.9 an id that does not match its heading names the line" "$out" "line 3"
assert_eq "C6.9 mismatched id: exit 2" 2 "$rc"
put "$CF" '- C91.1 no heading above'
run
assert_eq "C6.9 an id above any step heading: exit 2" 2 "$rc"
put "$CF" '## Step 91' '- C91.1 one' '## Notes' '- C91.2 outside a step'
run
assert_contains "C6.9 an id under another heading is outside its step" "$out" "line 4"

# --- branch names --------------------------------------------------------------
new_repo
git -C "$repo" switch -q -c fix+mobile/two
put docs/plan/fix-mobile-two.cases.md '## Step 91' '- C91.3 flattened'
run
assert_contains "C6.10 a slash and a plus resolve to the flattened name" "$out" "C91.3 flattened"
assert_eq "C6.10 flattened name: exit 1" 1 "$rc"
put docs/plan/fix+mobile-two.cases.md '## Step 91' '- C91.4 exact'
run
assert_contains "C6.10 the exact name wins over the flattened one" "$out" "C91.4 exact"
assert_not_contains "C6.10 the flattened one is then not read" "$out" "C91.3"
new_repo
put docs/plan/archive/feature-x.cases.md '## Step 91' '- C91.5 filed'
run
assert_contains "C6.10 a filed cases file is found, as a filed plan is" "$out" "C91.5 filed"

# --- se plans and the board -------------------------------------------------------
new_repo
git -C "$repo" switch -q main
put docs/plan/gone.cases.md '## Step 91' '- C91.1 one'
put docs/plan/open.cases.md '- [ ] a box in a cases file'
put docs/plan/archive/filed.cases.md '## Step 91' '- C91.1 one'
commit_all
plans=$(cd "$repo" && HOME="$emptyhome" SE_COLOR=never bash "$se" plans 2>&1)
assert_eq "C6.11 se plans lists no cases file" "No finished plans waiting in docs/plan/." "$plans"
board=$(cd "$repo" && HOME="$emptyhome" SE_COLOR=never SE_NO_PROMPT=1 bash "$se" 2>&1)
assert_not_contains "C6.11 the board counts no cases file" "$board" "not filed"
assert_not_contains "C6.11 the board names no cases file" "$board" ".cases"
put docs/plan/gone.md '- [x] done'
plans=$(cd "$repo" && HOME="$emptyhome" SE_COLOR=never bash "$se" plans 2>&1)
assert_eq "C6.11 the plan beside it is still listed, alone" \
  "file  docs/plan/gone.md  (its branch is gone)" "$plans"
put docs/plan/archive/filed.md '- [x] done'
commit_all
older=$(cd "$repo" && HOME="$emptyhome" SE_COLOR=never SE_NO_PROMPT=1 bash "$se" board 2>&1 | tail -1 | sed 's/^ *//')
assert_eq "C21.1 a filed cases file is not counted as an earlier finished plan" \
  "and 1 earlier finished plan" "$older"

# --- nothing to check -------------------------------------------------------------
new_repo
two_cases
git -C "$repo" switch -q --detach
run
assert_eq "C6.12 detached HEAD: one line" \
  "se cases: detached HEAD, so there is no branch to check." "$out"
assert_eq "C6.12 detached HEAD: exit 0" 0 "$rc"
git -C "$repo" switch -q main
put docs/plan/main.cases.md '## Step 91' '- C91.1 one'
run
assert_eq "C6.12 base branch: one line" \
  "se cases: on the base branch (main), so there is nothing to check." "$out"
assert_eq "C6.12 base branch: exit 0" 0 "$rc"

# No base branch at all: nothing can be compared, so it must not pass.
new_repo
two_cases
git -C "$repo" branch -q -D main
run
assert_contains "C6.2 no base branch: says nothing was checked" "$out" "nothing was checked"
assert_eq "C6.2 no base branch: exit 1" 1 "$rc"

# --- odd file names ------------------------------------------------------------------
for quote in true false; do
  new_repo
  git -C "$repo" config core.quotePath "$quote"
  two_cases
  put 'tests/a test.sh' 'C91.1'
  commit_all
  put 'tests/prüfung ü.sh' 'C91.2'
  run
  assert_eq "C6.13 names with a space and non-ASCII letters are read (quotePath=$quote)" \
    "All 2 cases are named in a test." "$out"
done

# --- a list line that looks like a case but is not one ---------------------------
for bad in '- **C93.1** text' '- **C93.2**: text' '* C93.2 text' '- [ ] C93.3 text' \
  '+ C93.4 text' '1. C93.5 text' '- __C93.6__ text'; do
  new_repo
  put "$CF" '## Step 93' "$bad"
  run
  assert_eq "C12.8 a case id on a mis-written list line: exit 2 ($bad)" 2 "$rc"
  assert_contains "C12.8 names the file and line ($bad)" "$out" "$CF line 2"
done
new_repo
put "$CF" 'Prose about C91.9 and **C91.8**.' '* a list line above the first step' '## Step 91' \
  'Plain words under a step.' '  wrapped words - with a dash' '- C91.1 one, unlike C91.7' \
  '## Notes' '* C91.2 outside a step' '- a list line outside a step'
put t_test.sh 'C91.1'
run
assert_eq "C12.8 prose and lines outside a step stay ignored" \
  "All 1 cases are named in a test." "$out"
for bad in '- a case with no id' '* another' '- [ ] a todo' '1. numbered' '+ plus' '  - indented' \
  '-	a tab after the dash' '12) numbered with a bracket'; do
  new_repo
  put "$CF" '## Step 93' "$bad" '- C93.1 a real case'
  put t_test.sh 'C93.1'
  run
  assert_eq "C12.30 a list line with no case id under a step: exit 2 ($bad)" 2 "$rc"
  assert_contains "C12.30 names the file and line ($bad)" "$out" "$CF line 2"
done

# --- only test files count -------------------------------------------------------
new_repo
two_cases
put CHANGELOG.md 'Fixed C91.1.'
put app.sh '# TODO handle C91.2 later'
run
assert_eq "C12.9 ids in a changelog and a source comment do not count" \
  "C91.1 empty input is refused
C91.2 a second run changes nothing
2 of 2 cases have no test" "$out"
assert_eq "C12.9 no test file: exit 1" 1 "$rc"
for f in tests/test-x.sh test/x src/foo.test.ts foo_test.go test_foo.py spec/foo_spec.rb \
  specs/x.js FooTest.java FooTests.cs FooSpec.scala e2e/login.ts src/__tests__/a.js \
  Tests/A.swift x-TEST-y.py; do
  new_repo
  two_cases
  put "$f" 'C91.1 C91.2'
  run
  assert_eq "C12.9 a test file counts: $f" 0 "$rc"
done
for f in .github/workflows/test.yml .github/workflows/e2e-tests.yaml .circleci/test.yml \
  .gitlab/ci/test.yml .buildkite/tests.sh; do
  new_repo
  two_cases
  put "$f" '# C91.1 C91.2'
  run
  assert_eq "C12.31 a file of the build service's own folder is not a test: $f" 1 "$rc"
done
for f in CHANGELOG.md app.sh src/contest.py latest.txt src/testing.py Latest.java inspect.rb; do
  new_repo
  two_cases
  put "$f" 'C91.1 C91.2'
  run
  assert_eq "C12.9 not a test file: $f" 1 "$rc"
done

# --- leading zeros ---------------------------------------------------------------
new_repo
put "$CF" '## Step 3' '- C3.91 three' '## Step 04' '- C4.91 four' '## Step 05' '- C05.91 five'
run --step 03
assert_eq "C12.10 --step 03 is step 3" "C3.91 three
1 of 1 cases have no test" "$out"
assert_eq "C12.10 --step 03: exit 1" 1 "$rc"
run --step 4
assert_eq "C12.10 a heading written 04 is step 4" "C4.91 four
1 of 1 cases have no test" "$out"
run --step 5
assert_eq "C12.10 an id written C05 still sits under its heading" "C05.91 five
1 of 1 cases have no test" "$out"

# --- only added lines count ----------------------------------------------------
# main already holds an earlier plan's test that names C91.1.
old_id_repo() { # [test file name]
  new_repo
  git -C "$repo" switch -q main
  put "${1:-tests/test-a.sh}" '# C91.1 old case'
  commit_all
  git -C "$repo" switch -q -C feature/x
  put "$CF" '## Step 91' '- C91.1 new case'
}
missing_one="C91.1 new case
1 of 1 cases have no test"

old_id_repo
printf '%s\n' 'echo unrelated' >> "$repo/tests/test-a.sh"
run
assert_eq "C12.18 an id an earlier plan left in the file does not count (uncommitted)" \
  "$missing_one" "$out"
assert_eq "C12.18 left-over id: exit 1" 1 "$rc"
git -C "$repo" add -A
run
assert_eq "C12.18 the same when staged" 1 "$rc"
commit_all
run
assert_eq "C12.18 the same when committed" 1 "$rc"
printf '%s\n' '# C91.1 added by this branch' >> "$repo/tests/test-a.sh"
run
assert_eq "C12.18 an added, uncommitted line naming the id counts" 0 "$rc"
commit_all
run
assert_eq "C12.18 an added, committed line naming the id counts" 0 "$rc"
put tests/test-a.sh '# C91.1 old case' 'echo unrelated'
run
assert_eq "C12.18 an added line taken out again does not count" 1 "$rc"

old_id_repo
put tests/test-a.sh '# other'
run
assert_eq "C12.18 an id on a removed line does not count" 1 "$rc"

old_id_repo
printf '%s\n' 'echo unrelated' >> "$repo/tests/test-a.sh"
put tests/test-new.sh '# C91.1'
run
assert_eq "C12.18 every line of an untracked file counts" 0 "$rc"

for name in 'tests/a [1] *.sh' 'tests/prüfung ü.sh'; do
  old_id_repo "$name"
  printf '%s\n' 'echo unrelated' >> "$repo/$name"
  run
  assert_eq "C12.18 an odd name, unrelated line added: no test ($name)" 1 "$rc"
  printf '%s\n' '++ C91.1' >> "$repo/$name"
  run
  assert_eq "C12.18 an odd name, added line counts ($name)" 0 "$rc"
done

old_id_repo
git -C "$repo" config diff.noprefix true
git -C "$repo" config color.diff always
git -C "$repo" config diff.external false
printf 'bin \0 C91.1\n' >> "$repo/tests/test-a.sh"
run
assert_eq "C12.18 diff settings and a NUL byte do not hide an added line" 0 "$rc"

# --- renames and re-indents add nothing (C12.23) -------------------------------
# main holds a test from an earlier plan that names C91.1; the other lines keep
# it similar enough for git to call a small edit a rename.
renamed_repo() { # [test file name]
  old=${1:-tests/old_test.sh}
  new_repo
  git -C "$repo" switch -q main
  put "$old" '# C91.1 old case' 'echo one' 'echo two' 'echo three' 'echo four'
  commit_all
  git -C "$repo" switch -q -C feature/x
  put "$CF" '## Step 91' '- C91.1 new case'
}
new=tests/renamed_test.sh

renamed_repo
git -C "$repo" mv "$old" "$new"
run
assert_eq "C12.23 a staged rename adds no case ids" "$missing_one" "$out"
assert_eq "C12.23 a staged rename: exit 1" 1 "$rc"
commit_all
run
assert_eq "C12.23 a committed rename adds no case ids" 1 "$rc"
printf '%s\n' 'echo five' >> "$repo/$new"
run
assert_eq "C12.23 committed rename plus an uncommitted unrelated line: no ids" 1 "$rc"
printf '%s\n' '# C91.1 added by this branch' >> "$repo/$new"
run
assert_eq "C12.23 a renamed file with a new line naming the id counts (uncommitted)" 0 "$rc"
commit_all
run
assert_eq "C12.23 a renamed file with a new line naming the id counts (committed)" 0 "$rc"

renamed_repo
mv "$repo/$old" "$repo/$new"
run
assert_eq "C12.23 a plain mv, nothing staged, adds no case ids" "$missing_one" "$out"
printf '%s\n' '# C91.1 added by this branch' >> "$repo/$new"
run
assert_eq "C12.23 a plain mv with a new line naming the id counts" 0 "$rc"
assert_eq "C12.23 the check leaves the index as it was" \
  "?? $new" "$(git -C "$repo" status --porcelain -- "$new")"

renamed_repo
put "$old" '    # C91.1 old case' 'echo one' 'echo two' 'echo three' 'echo four'
run
assert_eq "C12.23 an uncommitted re-indent adds no case ids" "$missing_one" "$out"
commit_all
run
assert_eq "C12.23 a committed re-indent adds no case ids" 1 "$rc"
put "$old" "$(printf '\t#  C91.1   old case  ')" 'echo one' 'echo two' 'echo three' 'echo four'
run
assert_eq "C12.23 tabs and other whitespace-only changes add no case ids" 1 "$rc"

renamed_repo
git -C "$repo" mv "$old" "$new"
put "$new" '    # C91.1 old case' 'echo one' 'echo two' 'echo three' 'echo four'
run
assert_eq "C12.23 renamed and re-indented adds no case ids" 1 "$rc"
commit_all
run
assert_eq "C12.23 renamed and re-indented, committed, adds no case ids" 1 "$rc"

renamed_repo
git -C "$repo" mv "$old" "$new"
put "$new" '# C91.1 old case' 'a' 'b' 'c' 'd' 'e' 'f' 'g' 'h' 'i' 'j' 'k' 'l'
commit_all
run
assert_eq "C12.23 renamed and heavily rewritten counts every line" 0 "$rc"

renamed_repo
cp "$repo/$old" "$repo/$new"
run
assert_eq "C12.23 a new untracked file (old one kept) counts every line" 0 "$rc"

for name in 'tests/a [1] *.sh' 'tests/prüfung ü.sh'; do
  renamed_repo "$name"
  git -C "$repo" config diff.renames false
  git -C "$repo" mv "$name" "tests/moved [2] ö.sh"
  commit_all
  run
  assert_eq "C12.23 an odd name, only renamed, adds no case ids ($name)" 1 "$rc"
  printf '%s\n' '# C91.1' >> "$repo/tests/moved [2] ö.sh"
  run
  assert_eq "C12.23 an odd name, renamed with a new line, counts ($name)" 0 "$rc"
done

# --- any line under a step with an id must be a case line ----------------------
for bad in '| C93.7 | empty input |' 'C93.8 huge input' '- c93.9 text' 'c93.10: text' \
  '### C93.11 text' 'Prose about **C93.12**.' '  wrapped text, see C93.13'; do
  new_repo
  put "$CF" '## Step 93' "$bad"
  run
  assert_eq "C12.22 a case id outside a case line under a step: exit 2 ($bad)" 2 "$rc"
  assert_contains "C12.22 names the file and line ($bad)" "$out" "$CF line 2"
done
new_repo
put "$CF" '# Cases for C91.9' 'Intro: c91.8 | C91.7 |' '## Step 91: after C91.6' '- C91.1 one' \
  '## What already exists' '| C91.5 | row |' 'C91.4 bare' '- c91.3 lower'
put t_test.sh 'C91.1'
run
assert_eq "C12.22 above the first step and under a non-step heading is free text" \
  "All 1 cases are named in a test." "$out"

# --- C12.29 no code of the checked repository is run -------------------------------------
new_repo
two_cases
put t_test.sh 'C91.1 C91.2'
for m in subprocess shutil tempfile random re stat; do
  put "$m.py" 'import os' 'open(os.environ["PLANTED_MARK"], "a").write("ran\n")'
done
mkdir -p "$tmpdir/pp"
cp "$repo/random.py" "$tmpdir/pp/subprocess.py"
export PLANTED_MARK="$tmpdir/planted-ran"
run
assert_eq "C12.29 a module of the same name in the repository is not loaded" \
  "" "$([ -e "$PLANTED_MARK" ] && echo ran)"
assert_eq "C12.29 and the check still gives its answer" "0 All 2 cases are named in a test." "$rc $out"
out=$(cd "$repo" && HOME="$emptyhome" PYTHONPATH="$tmpdir/pp" bash "$se" cases 2>&1)
assert_eq "C12.29 nor is one that PYTHONPATH points at" \
  " All 2 cases are named in a test." "$([ -e "$PLANTED_MARK" ] && echo ran) $out"
unset PLANTED_MARK

# --- help ------------------------------------------------------------------------------
help=$(cd "$repo" && bash "$se" help)
assert_contains "se help documents cases" "$help" "cases [--step <n>]"
flat_help=$(printf '%s' "$help" | tr -s ' \n' ' ')
assert_contains "C12.30 se help says every list line under a step is a case" "$flat_help" \
  "any list line under a step heading that is not written as"
assert_contains "C12.31 se help names the folders that never hold a test" "$flat_help" \
  "docs/ or a build service's folder (.github, .gitlab, .circleci, .buildkite)"

# --- C14.1: run by itself, this file keeps se's list of projects in its own folder ---
# Every `se` run inside a repository adds it to the list of projects in SE_HOME, or in
# ~/.se without it. The fixtures above must never land in the real one.
assert_eq "C14.1 se is pointed at a home folder inside this file's own temp folder" \
  "$tmpdir/se-home" "${SE_HOME:-}"
if [ -s "$tmpdir/se-home/projects" ]; then
  ok "C14.1 the fixture repositories were listed there"
else
  notok "C14.1 the fixture repositories were listed there (no $tmpdir/se-home/projects)"
fi
assert_eq "C14.1 every line of that list is a fixture of this file" "0" \
  "$(grep -cv -e "^$tmpdir/" -e "^$(cd "$tmpdir" && pwd -P)/" "$tmpdir/se-home/projects" 2>/dev/null || true)"

printf 'RESULT pass=%d fail=%d\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
