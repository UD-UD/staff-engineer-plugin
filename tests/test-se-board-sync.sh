#!/bin/bash
# Board sync checks: `se board sync` keeps .se/ on a se-board branch that two
# clones share through a bare repository in a temp folder.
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
    *) notok "$1 (missing: $3 / got: $2)" ;;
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
tmpdir=$(cd "$tmpdir" && pwd -P)
trap 'rm -rf "$tmpdir"' EXIT
export HOME="$tmpdir/home"
export SE_HOME="$tmpdir/se-home"
export SE_COLOR=never SE_NO_PROMPT=1 GIT_CONFIG_NOSYSTEM=1
mkdir -p "$HOME" "$tmpdir/fakebin"
printf '#!/bin/sh\nexit 1\n' > "$tmpdir/fakebin/gh"
cp "$tmpdir/fakebin/gh" "$tmpdir/fakebin/claude"
chmod +x "$tmpdir/fakebin/gh" "$tmpdir/fakebin/claude"
export PATH="$tmpdir/fakebin:$PATH"

identify() { # dir name
  git -C "$1" config user.name "$2"
  git -C "$1" config user.email "$2@example.com"
}

clone() { # world name
  git clone -q "$1/origin.git" "$1/$2" 2>/dev/null
  identify "$1/$2" "$2"
}

# A bare origin with one commit on main, and clones A and B.
world() { # name -> sets w, origin, A, B
  w="$tmpdir/$1"
  origin="$w/origin.git" A="$w/A" B="$w/B"
  mkdir -p "$w"
  git init -q --bare "$origin"
  git -C "$origin" symbolic-ref HEAD refs/heads/main
  git init -q "$w/seed"
  git -C "$w/seed" symbolic-ref HEAD refs/heads/main
  identify "$w/seed" seed
  printf '# fixture\n' > "$w/seed/README.md"
  printf 'scratchpad/\n.claude/\n' > "$w/seed/.gitignore"
  git -C "$w/seed" add -A
  git -C "$w/seed" commit -q -m init
  git -C "$w/seed" push -q "$origin" main
  clone "$w" A
  clone "$w" B
}

epic() { # repo file text...
  local f="$1/.se/$2"
  shift 2
  mkdir -p "${f%/*}"
  printf '%s\n' "$@" > "$f"
}

sync_in() { # dir -> sets out, err, rc
  out=$(cd "$1" && "$se" board sync 2>"$tmpdir/sync.err")
  rc=$?
  err=$(cat "$tmpdir/sync.err")
}

se_in() { (cd "$1" && shift && "$se" "$@" 2>&1); }
tip() { git -C "$1" rev-parse --verify -q "$2"; }
shared() { git -C "$origin" show "se-board:$1" 2>/dev/null; }
read_file() { cat "$1" 2>/dev/null; }

# --- a hand-made .se is never untracked work ---
world plain
epic "$A" epics/x.md '# X'
first_status=$(se_in "$A" status)
assert_not_contains "the status view does not report the main checkout as dirty" "$first_status" "dirty:"
assert_eq "and git status is clean after it" "" "$(git -C "$A" status --porcelain)"

# --- first sync of a plain folder ---
world first
epic "$A" epics/x.md '# X' '' 'the first idea'
status_before=$(se_in "$A" status)
records_before=$(se_in "$A" board --records)
sync_in "$A"
assert_eq "first sync exits 0" "0" "$rc"
assert_eq "and reports the push" "board synced: 1 epic file(s), pushed to origin/se-board" "$out"
assert_eq "origin's se-board holds the epic" $'# X\n\nthe first idea' "$(shared epics/x.md)"
assert_eq ".se is a checkout of se-board" "se-board" "$(git -C "$A/.se" symbolic-ref --short HEAD)"
assert_contains ".se is a linked worktree of A" "$(git -C "$A" worktree list --porcelain)" "worktree $A/.se"
assert_eq "A stays clean" "" "$(git -C "$A" status --porcelain)"
assert_eq ".se/ is excluded once" "1" "$(grep -cxF '.se/' "$A/.git/info/exclude")"
assert_eq "nothing is left set aside" "no" "$([ -e "$A/.se.local" ] && echo yes || echo no)"
assert_eq "the commit message is exactly board: sync" "board: sync" \
  "$(git -C "$origin" log -1 --format=%B se-board)"
assert_eq "no commit on the branch says anything else" "board: sync" \
  "$(git -C "$origin" log --format=%B se-board | grep . | sort -u)"
assert_eq "the author is git's own" "A@example.com" "$(git -C "$origin" log -1 --format=%ae se-board)"

status_after=$(se_in "$A" status)
assert_eq "the status view is unchanged by the sync" "$status_before" "$status_after"
assert_contains "it counts one checkout" "$status_after" "1 worktree(s)"
assert_not_contains "the status view never names .se" "$status_after" "/.se"
assert_not_contains "nor the se-board branch" "$status_after" "se-board"
records_after=$(se_in "$A" board --records)
assert_eq "the records are unchanged by the sync" "$records_before" "$records_after"
assert_not_contains "no card for .se" "$records_after" "se-board"
assert_eq "the common file holds one line for the repository" "$A" "$(grep -F "$w" "$SE_HOME/projects")"
se_in "$A/.se" board --records >/dev/null
assert_eq "also after a run from inside .se" "$A" "$(grep -F "$w" "$SE_HOME/projects")"
all=$(se_in "$A" board --all --records)
assert_contains "--all still reads the epic" "$all" "$(printf 'CARD\tidea\tx\t\tthe first idea')"

# --- nothing changed ---
before=$(tip "$A" se-board)
sync_in "$A"
assert_eq "a second sync exits 0" "0" "$rc"
assert_eq "and has nothing to do" "board synced: nothing new" "$out"
assert_eq "no new commit" "$before" "$(tip "$A" se-board)"

# --- a clone with no .se ---
sync_in "$B"
assert_eq "B's first sync exits 0" "0" "$rc"
assert_eq "B pulled, and says so" "board synced: 1 epic file(s), up to date with origin/se-board" "$out"
assert_eq "B has A's text" $'# X\n\nthe first idea' "$(read_file "$B/.se/epics/x.md")"
assert_eq "B stays clean" "" "$(git -C "$B" status --porcelain)"

# --- different epics both land ---
printf -- '- one: a task\n' >> "$A/.se/epics/x.md"
epic "$B" epics/y.md '# Y'
sync_in "$A"
assert_eq "A's edit syncs" "0" "$rc"
sync_in "$B"
assert_eq "B's new epic syncs" "0" "$rc"
assert_eq "and is reported as pushed" "board synced: 2 epic file(s), pushed to origin/se-board" "$out"
sync_in "$A"
assert_eq "A takes it in" "board synced: 2 epic file(s), up to date with origin/se-board" "$out"
want_x=$'# X\n\nthe first idea\n- one: a task'
for c in "$A" "$B"; do
  assert_eq "${c##*/} holds x" "$want_x" "$(read_file "$c/.se/epics/x.md")"
  assert_eq "${c##*/} holds y" "# Y" "$(read_file "$c/.se/epics/y.md")"
done
assert_eq "origin holds x" "$want_x" "$(shared epics/x.md)"
assert_eq "origin holds y" "# Y" "$(shared epics/y.md)"

# --- the same line edited twice ---
epic "$A" epics/x.md '# X from A'
epic "$B" epics/x.md '# X from B'
sync_in "$A"
assert_eq "A's version lands" "0" "$rc"
sync_in "$B"
assert_eq "B stops" "1" "$rc"
assert_eq "B's message names the file and the fix" \
  "se board sync: epics/x.md changed here and elsewhere. Yours is kept in .se and nothing was pushed. Fix it with: git -C $B/.se rebase origin/se-board" \
  "$err"
assert_eq "B's text is still there" "# X from B" "$(read_file "$B/.se/epics/x.md")"
assert_eq "origin still has A's" "# X from A" "$(shared epics/x.md)"
assert_eq "B's commit is still on its se-board" "# X from B" "$(git -C "$B" show se-board:epics/x.md)"
assert_eq ".se is back on the branch" "se-board" "$(git -C "$B/.se" symbolic-ref --short HEAD)"
gitdir=$(git -C "$B/.se" rev-parse --git-dir)
assert_eq "no rebase is left open" "no" \
  "$([ -e "$gitdir/rebase-merge" ] || [ -e "$gitdir/rebase-apply" ] && echo yes || echo no)"

# Fixing it by hand is mid-rebase: a sync then must not touch anything.
git -C "$B/.se" rebase origin/se-board >/dev/null 2>&1
sync_in "$B"
assert_eq "a sync during the manual rebase stops" "1" "$rc"
assert_contains "and says to finish it" "$err" "finish"
assert_eq "nothing was set aside" "no" "$([ -e "$B/.se.local" ] && echo yes || echo no)"
git -C "$B/.se" rebase --abort

# --- first sync where the local file differs from origin's ---
clone "$w" C
C="$w/C"
epic "$C" epics/x.md '# X from C'
epic "$C" epics/only-c.md '# only C'
epic "$C" epics/y.md '# Y'
sync_in "$C"
assert_eq "C's first sync exits 0" "0" "$rc"
assert_contains "C is told its copy was kept" "$out" \
  "kept your copy: .se.local/epics/x.md (the shared one differs)"
assert_not_contains "an identical file is not reported" "$out" ".se.local/epics/y.md"
assert_contains "and the push is reported" "$out" "board synced: 3 epic file(s), pushed to origin/se-board"
assert_eq ".se has the shared text" "# X from A" "$(read_file "$C/.se/epics/x.md")"
assert_eq ".se.local has C's" "# X from C" "$(read_file "$C/.se.local/epics/x.md")"
assert_eq "the identical file is not kept aside" "no" "$([ -e "$C/.se.local/epics/y.md" ] && echo yes || echo no)"
assert_eq "C's own file is in .se" "# only C" "$(read_file "$C/.se/epics/only-c.md")"
assert_eq "and pushed" "# only C" "$(shared epics/only-c.md)"
assert_eq "C stays clean" "" "$(git -C "$C" status --porcelain)"
sync_in "$C"
assert_eq "a kept copy does not block the next sync" "board synced: nothing new" "$out"

# --- a leftover .se.local ---
clone "$w" D
D="$w/D"
epic "$D" epics/mine.md '# mine'
mkdir -p "$D/.se.local"
sync_in "$D"
assert_eq "a leftover .se.local stops the sync" "1" "$rc"
assert_contains "and is named" "$err" "$D/.se.local"
assert_eq "the plain folder is where it was" "# mine" "$(read_file "$D/.se/epics/mine.md")"
assert_eq "and is not a checkout" "no" "$([ -e "$D/.se/.git" ] && echo yes || echo no)"
assert_eq "no branch was made" "" "$(tip "$D" refs/heads/se-board)"

# --- origin moves between the fetch and the push ---
world moved
epic "$A" epics/x.md '# X'
sync_in "$A"
sync_in "$B"
epic "$A" epics/a.md '# a'
sync_in "$A"
ahead=$(tip "$origin" se-board)
git -C "$origin" update-ref refs/heads/se-board "$ahead~1"
epic "$B" epics/b.md '# b'
# The hook stands in for the other machine pushing after B has fetched.
printf '#!/bin/sh\ngit -C "%s" update-ref refs/heads/se-board %s\n' "$origin" "$ahead" > "$B/.git/hooks/pre-push"
chmod +x "$B/.git/hooks/pre-push"
sync_in "$B"
rm "$B/.git/hooks/pre-push"
assert_eq "a rejected push exits 1" "1" "$rc"
assert_eq "and says to run it again" "se board sync: origin moved while syncing — run it again" "$err"
assert_eq "B's commit is still here" "# b" "$(git -C "$B" show se-board:epics/b.md)"
sync_in "$B"
assert_eq "running it again lands it" "0" "$rc"
assert_eq "origin has both" $'# a\n# b' "$(shared epics/a.md; shared epics/b.md)"

# The same, landing just before the push connects: git words that refusal differently.
epic "$A" epics/c.md '# c'
sync_in "$A"
ahead=$(tip "$origin" se-board)
git -C "$origin" update-ref refs/heads/se-board "$ahead~1"
epic "$B" epics/d.md '# d'
printf '#!/bin/sh\ngit -C "%s" update-ref refs/heads/se-board %s\nexec git-receive-pack "$@"\n' \
  "$origin" "$ahead" > "$w/late-receive"
chmod +x "$w/late-receive"
git -C "$B" config remote.origin.receivepack "$w/late-receive"
sync_in "$B"
git -C "$B" config --unset remote.origin.receivepack
assert_eq "a non-fast-forward push exits 1" "1" "$rc"
assert_eq "with the same words" "se board sync: origin moved while syncing — run it again" "$err"
sync_in "$B"
assert_eq "and lands on the next run" $'# c\n# d' "$(shared epics/c.md; shared epics/d.md)"

# --- no origin ---
world lone
git -C "$A" remote remove origin
epic "$A" epics/x.md '# X'
sync_in "$A"
assert_eq "without origin exits 0" "0" "$rc"
assert_eq "and says saved here only" "board synced: 1 epic file(s), saved here only (no origin remote)" "$out"
assert_eq "the local branch holds the epic" "# X" "$(git -C "$A" show se-board:epics/x.md)"
assert_eq ".se is its checkout" "se-board" "$(git -C "$A/.se" symbolic-ref --short HEAD)"
sync_in "$A"
assert_eq "again: nothing new" "board synced: nothing new" "$out"

# A deleted checkout is made again from the branch.
rm -rf "$A/.se"
sync_in "$A"
assert_eq "a deleted .se comes back" "# X" "$(read_file "$A/.se/epics/x.md")"

# --- origin unreachable ---
world away
git -C "$A" remote set-url origin "$w/missing.git"
epic "$A" epics/x.md '# X'
sync_in "$A"
assert_eq "unreachable origin exits 0" "0" "$rc"
assert_eq "and says so" "se board sync: could not reach origin — saved here only" "$out"
assert_eq "the commit exists locally" "# X" "$(git -C "$A" show se-board:epics/x.md)"
# Started offline, its branch shares no history with the one B made since.
epic "$B" epics/y.md '# Y'
sync_in "$B"
git -C "$A" remote set-url origin "$origin"
sync_in "$A"
assert_eq "back online it joins the branch made meanwhile" "0" "$rc"
assert_eq "origin has both epics" $'# X\n# Y' "$(shared epics/x.md; shared epics/y.md)"

# --- from a linked worktree ---
world linked
git -C "$A" worktree add -q "$A/.claude/worktrees/feat" -b worktree-feat
epic "$A" epics/x.md '# X'
sync_in "$A/.claude/worktrees/feat"
assert_eq "from a worktree exits 0" "0" "$rc"
assert_eq "the main checkout's .se is synced" "se-board" "$(git -C "$A/.se" symbolic-ref --short HEAD)"
assert_eq "and pushed" "# X" "$(shared epics/x.md)"
assert_eq "the worktree gets no .se" "no" "$([ -e "$A/.claude/worktrees/feat/.se" ] && echo yes || echo no)"

# --- teardown and anomalies with a merged worktree ---
identify "$A" A
printf 'code\n' > "$A/.claude/worktrees/feat/code.txt"
git -C "$A/.claude/worktrees/feat" add -A
git -C "$A/.claude/worktrees/feat" commit -q -m feat
git -C "$A" merge -q --no-ff -m merge worktree-feat
git -C "$A" push -q origin main
anomalies=$(se_in "$A" status | sed -n '/^Anomalies:/,/^Resume/p' | grep '!')
assert_contains "the merged worktree is flagged" "$anomalies" "se teardown feat"
assert_not_contains "no anomaly mentions .se" "$anomalies" ".se"
torn=$(se_in "$A" teardown feat)
assert_eq "teardown succeeds" "0" "$?"
assert_not_contains "and never mentions .se" "$torn" ".se"

# --- the cloud machine's identity ---
git -C "$A" config user.email noreply@anthropic.com
epic "$A" epics/z.md '# Z'
sync_in "$A"
assert_eq "a Claude-authored sync still succeeds" "0" "$rc"
assert_contains "and warns" "$out" "1 commit(s) authored as Claude"

# --- usage and help ---
(cd "$A" && "$se" board sync extra >/dev/null 2>&1)
assert_eq "an extra argument exits 2" "2" "$?"
assert_contains "help names sync" "$("$se" help)" "board sync"

printf 'RESULT pass=%d fail=%d\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
