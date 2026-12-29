#!/bin/bash
# Fixture-driven checks of `se deliverables`: every `deliverable: <path>` on a
# checklist line of the branch's plan is reported ok, missing, empty,
# uncommitted or bad. Each case builds a throwaway repo under mktemp, drives
# scripts/se against it, and removes it. Never modifies scripts/se.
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

tmpdir=$(mktemp -d)
trap 'rm -rf "$tmpdir"' EXIT
# Fixtures must not reach ~/.se when this file runs on its own.
export SE_HOME="$tmpdir/se-home"

n=0
repo=""
# new_repo: fresh repo on branch feature/x with one commit; sets $repo.
new_repo() {
  n=$((n + 1))
  repo="$tmpdir/r$n"
  mkdir -p "$repo"
  git -C "$repo" init -q -b feature/x
  git -C "$repo" config user.email test@example.com
  git -C "$repo" config user.name Test
  printf 'ignored.txt\n' > "$repo/.gitignore"
  printf '# fixture\n' > "$repo/README.md"
  git -C "$repo" add -A
  git -C "$repo" commit -q -m init
}

# plan <repo> <relative plan path> <lines...>: writes the plan under a TODO
# heading. Leaves it uncommitted; commit_all decides what is committed.
plan() {
  local r=$1 f=$2
  shift 2
  mkdir -p "$(dirname "$r/$f")"
  { printf '# Plan\n\n## TODO\n\n'; printf '%s\n' "$@"; } > "$r/$f"
}

commit_all() { # repo
  git -C "$1" add -A
  git -C "$1" commit -q -m work
}

run() { # repo -> sets out, rc
  out=$(cd "$1" && SE_COLOR=never bash "$se" deliverables 2>&1)
  rc=$?
}

P=docs/plan/feature-x.md

# --- ok / exit 0 ---------------------------------------------------------
new_repo
mkdir -p "$repo/handoff"; printf 'zip' > "$repo/handoff/pictures.zip"
plan "$repo" $P '- [ ] Ship pictures (deliverable: handoff/pictures.zip and more'
commit_all "$repo"; run "$repo"
assert_eq "committed non-empty file: ok line only" "ok          handoff/pictures.zip" "$out"
assert_eq "committed non-empty file: exit 0" 0 "$rc"

# --- missing -------------------------------------------------------------
new_repo
plan "$repo" $P '- [ ] Ship it deliverable: handoff/pictures.zip'
commit_all "$repo"; run "$repo"
assert_eq "missing: line and summary" "missing     handoff/pictures.zip
1 of 1 deliverables not ready" "$out"
assert_eq "missing: exit 1" 1 "$rc"

# --- empty file ----------------------------------------------------------
new_repo
mkdir -p "$repo/out"; : > "$repo/out/a.txt"
plan "$repo" $P '- [ ] A deliverable: out/a.txt'
commit_all "$repo"; run "$repo"
assert_eq "empty file: line and summary" "empty       out/a.txt
1 of 1 deliverables not ready" "$out"
assert_eq "empty file: exit 1" 1 "$rc"

# --- folders -------------------------------------------------------------
new_repo
mkdir -p "$repo/out/sub"
plan "$repo" $P '- [ ] A deliverable: out'
commit_all "$repo"; run "$repo"
assert_eq "empty folder: empty" "empty       out
1 of 1 deliverables not ready" "$out"
assert_eq "empty folder: exit 1" 1 "$rc"

new_repo
mkdir -p "$repo/out/sub"; printf 'x' > "$repo/out/sub/a.txt"
plan "$repo" $P '- [ ] A deliverable: out'
commit_all "$repo"; run "$repo"
assert_eq "folder with committed file: ok" "ok          out" "$out"
assert_eq "folder with committed file: exit 0" 0 "$rc"

new_repo
mkdir -p "$repo/out"; printf 'x' > "$repo/out/a.txt"
plan "$repo" $P '- [ ] A deliverable: out'
commit_all "$repo"; printf 'y' > "$repo/out/b.txt"; run "$repo"
assert_eq "folder with untracked extra: uncommitted" "uncommitted out
1 of 1 deliverables not ready" "$out"
assert_eq "folder with untracked extra: exit 1" 1 "$rc"

# --- uncommitted ---------------------------------------------------------
new_repo
plan "$repo" $P '- [ ] A deliverable: out.txt'
commit_all "$repo"; printf 'x' > "$repo/out.txt"; run "$repo"
assert_eq "untracked file: uncommitted" "uncommitted out.txt
1 of 1 deliverables not ready" "$out"
assert_eq "untracked file: exit 1" 1 "$rc"

new_repo
printf 'x' > "$repo/out.txt"
plan "$repo" $P '- [ ] A deliverable: out.txt'
commit_all "$repo"; printf 'changed' > "$repo/out.txt"; run "$repo"
assert_eq "modified after commit: uncommitted" "uncommitted out.txt
1 of 1 deliverables not ready" "$out"
assert_eq "modified after commit: exit 1" 1 "$rc"

new_repo
plan "$repo" $P '- [ ] A deliverable: ignored.txt'
commit_all "$repo"; printf 'x' > "$repo/ignored.txt"; run "$repo"
assert_eq "gitignored file: uncommitted" "uncommitted ignored.txt
1 of 1 deliverables not ready" "$out"
assert_eq "gitignored file: exit 1" 1 "$rc"

# --- two deliverables, ticked and unticked -------------------------------
new_repo
printf 'x' > "$repo/a.txt"
plan "$repo" $P '- [x] First deliverable: a.txt' '- [ ] Second deliverable: b.txt'
commit_all "$repo"; run "$repo"
assert_eq "two deliverables: plan order, ticked and unticked both read" "ok          a.txt
missing     b.txt
1 of 2 deliverables not ready" "$out"
assert_eq "two deliverables: exit 1" 1 "$rc"

# --- backtick path with a space ------------------------------------------
new_repo
mkdir -p "$repo/handoff"; printf 'x' > "$repo/handoff/my pictures.zip"
plan "$repo" $P '- [ ] Pictures deliverable: `handoff/my pictures.zip` then more'
commit_all "$repo"; run "$repo"
assert_eq "backtick path with a space read whole" "ok          handoff/my pictures.zip" "$out"
assert_eq "backtick path with a space: exit 0" 0 "$rc"

# --- not deliverables ----------------------------------------------------
new_repo
plan "$repo" $P '- [ ] `se deliverables` reports each `deliverable:` path of the plan'
commit_all "$repo"; run "$repo"
assert_eq "prose naming the token in backticks is not a deliverable" "No deliverables named in $P." "$out"
assert_eq "prose: exit 0" 0 "$rc"

new_repo
plan "$repo" $P 'deliverable: x' '' '## Notes' '' '- deliverable: x'
commit_all "$repo"; run "$repo"
assert_eq "non-checklist lines ignored" "No deliverables named in $P." "$out"
assert_eq "non-checklist lines: exit 0" 0 "$rc"

# --- bad paths -----------------------------------------------------------
new_repo
plan "$repo" $P '- [ ] A deliverable: /etc/hosts' '- [ ] B deliverable: ../x'
commit_all "$repo"; run "$repo"
assert_eq "absolute and .. paths are bad" "bad         /etc/hosts
bad         ../x
2 of 2 deliverables not ready" "$out"
assert_eq "bad: exit 1" 1 "$rc"

# --- glob characters are literal -----------------------------------------
new_repo
mkdir -p "$repo/out"; printf 'x' > "$repo/out/[draft].md"; printf 'x' > "$repo/out/d.md"
plan "$repo" $P '- [ ] A deliverable: out/[draft].md'
commit_all "$repo"; run "$repo"
assert_eq "glob char committed: ok" "ok          out/[draft].md" "$out"
git -C "$repo" rm -q --cached "out/[draft].md"
git -C "$repo" commit -q -m drop; run "$repo"
assert_eq "glob char: not matched by sibling out/d.md" "uncommitted out/[draft].md
1 of 1 deliverables not ready" "$out"
# Read as a glob, out/[draft].md also names out/d.md; a change there must
# not be blamed on the deliverable.
new_repo
mkdir -p "$repo/out"; printf 'x' > "$repo/out/[draft].md"; printf 'x' > "$repo/out/d.md"
plan "$repo" $P '- [ ] A deliverable: out/[draft].md'
commit_all "$repo"; printf 'changed' > "$repo/out/d.md"; run "$repo"
assert_eq "glob char: a changed sibling out/d.md is not its change" "ok          out/[draft].md" "$out"
assert_eq "glob char with changed sibling: exit 0" 0 "$rc"

# --- every shape of bad path, and a capital X tick -----------------------
new_repo
plan "$repo" $P '- [X] One deliverable: a/../../x' '- [X] Two deliverable: a/..' '- [X] Three deliverable: ..'
commit_all "$repo"; run "$repo"
assert_eq "[X] items read; every .. shape is bad" "bad         a/../../x
bad         a/..
bad         ..
3 of 3 deliverables not ready" "$out"

# --- the marker on a wrapped line of the item ----------------------------
new_repo
plan "$repo" $P '- [ ] 6. Handoff pictures for the client' \
  '      → deliverable: handoff/pictures.zip' '      → verify: the zip opens'
commit_all "$repo"; run "$repo"
assert_eq "marker on a continuation line is read" "missing     handoff/pictures.zip
1 of 1 deliverables not ready" "$out"
assert_eq "marker on a continuation line: exit 1" 1 "$rc"

new_repo
plan "$repo" $P '- [ ] 6. Handoff' '' '  - deliverable: a.zip' '  - deliverable: b.zip' \
  '* [ ] 7. Star bullet deliverable: c.zip' 'Not part of an item deliverable: d.zip' \
  '  indented, but the item ended above deliverable: e.zip'
commit_all "$repo"; run "$repo"
assert_eq "sub-bullets after a blank line and a star bullet read; text after the item is not" "missing     a.zip
missing     b.zip
missing     c.zip
3 of 3 deliverables not ready" "$out"

# --- other ways people write the marker ----------------------------------
new_repo
plan "$repo" $P '- [ ] A → Deliverable: handoff/pack.pdf' '- [ ] B → **deliverable:** docs/decisions.md' \
  '- [ ] C → `deliverable: handoff/p.pdf`'
commit_all "$repo"; run "$repo"
assert_eq "capital, bold and code-span markers are read" "missing     handoff/pack.pdf
missing     docs/decisions.md
missing     handoff/p.pdf
3 of 3 deliverables not ready" "$out"

# --- a folder is ok only when what is in it is in the commit -------------
new_repo
mkdir -p "$repo/handoff"; : > "$repo/handoff/.gitkeep"
plan "$repo" $P '- [ ] Pack deliverable: handoff'
commit_all "$repo"; run "$repo"
assert_eq "folder holding only an empty file: empty" "empty       handoff
1 of 1 deliverables not ready" "$out"

new_repo
mkdir -p "$repo/handoff"; printf 'read me' > "$repo/handoff/README.md"
plan "$repo" $P '- [ ] Pack deliverable: handoff'
commit_all "$repo"; printf 'zip' > "$repo/handoff/ignored.txt"; run "$repo"
assert_eq "folder whose payload git ignores: uncommitted" "uncommitted handoff
1 of 1 deliverables not ready" "$out"

# --- a link is not the file it points to ---------------------------------
new_repo
printf 'pdf' > "$tmpdir/outside.pdf"; ln -s "$tmpdir/outside.pdf" "$repo/report.pdf"
plan "$repo" $P '- [ ] Report deliverable: report.pdf'
commit_all "$repo"; run "$repo"
assert_eq "a committed symlink is bad, whatever it points at" "bad         report.pdf
1 of 1 deliverables not ready" "$out"

new_repo
mkdir -p "$repo/handoff"; printf 'read me' > "$repo/handoff/README.md"
ln -s "$tmpdir/outside.pdf" "$repo/handoff/report.pdf"
plan "$repo" $P '- [ ] Pack deliverable: handoff'
commit_all "$repo"; run "$repo"
assert_eq "a folder holding a committed symlink is bad" "bad         handoff
1 of 1 deliverables not ready" "$out"

# --- plan locations / names ----------------------------------------------
new_repo
printf 'x' > "$repo/a.txt"
plan "$repo" docs/plan/archive/feature-x.md '- [ ] A deliverable: a.txt'
commit_all "$repo"; run "$repo"
assert_eq "plan in archive still read" "ok          a.txt" "$out"

new_repo
git -C "$repo" checkout -q -b worktree-fix+thing
printf 'x' > "$repo/a.txt"
plan "$repo" docs/plan/worktree-fix-thing.md '- [ ] A deliverable: a.txt'
commit_all "$repo"; run "$repo"
assert_eq "flattened branch name finds its plan" "ok          a.txt" "$out"

# --- no plan / no deliverables / detached --------------------------------
new_repo
run "$repo"
assert_eq "no plan: message" "No plan file for feature/x." "$out"
assert_eq "no plan: exit 0" 0 "$rc"

new_repo
plan "$repo" $P '- [ ] Just code'
commit_all "$repo"; run "$repo"
assert_eq "no deliverables: message" "No deliverables named in $P." "$out"
assert_eq "no deliverables: exit 0" 0 "$rc"

new_repo
git -C "$repo" checkout -q --detach; run "$repo"
assert_eq "detached HEAD: message" "se deliverables: not on a branch" "$out"
assert_eq "detached HEAD: exit 0" 0 "$rc"

# --- repo with no commit yet ---------------------------------------------
n=$((n + 1)); repo="$tmpdir/r$n"; mkdir -p "$repo"
git -C "$repo" init -q -b feature/x
plan "$repo" $P '- [ ] A deliverable: a.txt'
printf 'x' > "$repo/a.txt"; run "$repo"
assert_eq "no commit yet: existing file is uncommitted" "uncommitted a.txt
1 of 1 deliverables not ready" "$out"
assert_eq "no commit yet: exit 1" 1 "$rc"

# --- linked worktree reads its own files ---------------------------------
new_repo
printf 'x' > "$repo/a.txt"
plan "$repo" $P '- [ ] Main deliverable: a.txt'
commit_all "$repo"
git -C "$repo" worktree add -q -b feature/y "$tmpdir/wt$n"
plan "$tmpdir/wt$n" docs/plan/feature-y.md '- [ ] Own deliverable: b.txt'
printf 'y' > "$tmpdir/wt$n/b.txt"
commit_all "$tmpdir/wt$n"; run "$tmpdir/wt$n"
assert_eq "linked worktree: its own plan and files" "ok          b.txt" "$out"
assert_eq "linked worktree: exit 0" 0 "$rc"

# --- a marker written in parentheses -------------------------------------
new_repo
mkdir -p "$repo/handoff"; printf 'zip' > "$repo/handoff/pictures.zip"
plan "$repo" $P '- [ ] Ship pictures (deliverable: handoff/pictures.zip)'
commit_all "$repo"; run "$repo"
assert_eq "parenthesized marker: closing bracket is not part of the path" "ok          handoff/pictures.zip" "$out"
assert_eq "parenthesized marker: exit 0" 0 "$rc"

# --- the owner's git settings must not hide an untracked file ------------
new_repo
git -C "$repo" config status.showUntrackedFiles no
mkdir -p "$repo/out"; printf 'a' > "$repo/out/a.md"
plan "$repo" $P '- [ ] Pack deliverable: out'
commit_all "$repo"
printf 'b' > "$repo/out/b.md"
run "$repo"
assert_eq "untracked extra seen with status.showUntrackedFiles=no" "uncommitted out
1 of 1 deliverables not ready" "$out"
assert_eq "untracked extra with showUntrackedFiles=no: exit 1" 1 "$rc"

# --- help and unknown verb ------------------------------------------------
helptext=$(SE_COLOR=never bash "$se" help 2>&1)
case "$helptext" in
  *"deliverables  "*) ok "help lists deliverables" ;;
  *) notok "help lists deliverables" ;;
esac
bash "$se" nosuchverb >/dev/null 2>&1; rc=$?
assert_eq "unknown verb still exits 2" 2 "$rc"

printf 'RESULT pass=%d fail=%d\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
