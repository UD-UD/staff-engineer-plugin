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

# --- the knowledge base stays on this machine ---
know() { # repo [folder] -> an item and an already-shown record
  local f=${2:-knowledge}
  epic "$1" "$f/item.md" 'an item'
  epic "$1" "$f/.seen/0123456789abcdef0123456789abcdef" '"scripts/se"'
}
on_branch() { git -C "$origin" ls-tree -r --name-only se-board; }
only_shared=$'epics/x.md\nids'
carries="se board sync: se-board carries a knowledge folder; it is not shown to agents"
# as another machine or anything else with push access would
push_to_board() { # world path text
  [ -d "$1/other" ] || { clone "$1" other; git -C "$1/other" checkout -q se-board; }
  git -C "$1/other" pull -q origin se-board
  mkdir -p "$(dirname "$1/other/$2")"
  printf '%s\n' "$3" > "$1/other/$2"
  git -C "$1/other" add -A
  git -C "$1/other" commit -q -m other
  git -C "$1/other" push -q origin se-board
}

world know
epic "$A" epics/x.md '# X'
epic "$A" ids 'x 1'
know "$A"
sync_in "$A"
assert_eq "C13.1 the first sync exits 0" "0" "$rc"
assert_eq "C13.1 origin's se-board holds the epic and the ids file, no item and no shown record" \
  "$only_shared" "$(on_branch)"
assert_eq "C13.1 the item is still here" "an item" "$(read_file "$A/.se/knowledge/item.md")"
assert_eq "C13.1 so is the shown record" '"scripts/se"' \
  "$(read_file "$A/.se/knowledge/.seen/0123456789abcdef0123456789abcdef")"

epic "$A" knowledge/later.md 'a later item'
sync_in "$A"
assert_eq "C13.2 an item added after .se became the checkout: nothing new to sync" \
  "0 board synced: nothing new" "$rc $out"
assert_eq "C13.2 and it stays off the branch" "$only_shared" "$(on_branch)"
assert_eq "C13.2 the local se-board holds none either" "$only_shared" \
  "$(git -C "$A" ls-tree -r --name-only se-board)"

epic "$A" epics/y.md '# Y'
export GIT_LITERAL_PATHSPECS=1
sync_in "$A"
unset GIT_LITERAL_PATHSPECS
assert_eq "C13.3 with GIT_LITERAL_PATHSPECS=1 sync exits 0" "0" "$rc"
assert_eq "C13.3 the epics are saved and the knowledge folder is left out" \
  $'epics/x.md\nepics/y.md\nids' "$(on_branch)"

sync_in "$B"
assert_eq "C13.9 a second machine syncs" "0" "$rc"
assert_eq "C13.9 it gets the epics" $'# X\n# Y' "$(read_file "$B/.se/epics/x.md"; read_file "$B/.se/epics/y.md")"
assert_eq "C13.9 and no knowledge folder" "no" "$([ -e "$B/.se/knowledge" ] && echo yes || echo no)"
assert_not_contains "C13.9 and is told nothing about one" "$out" "knowledge"

world spelt
epic "$A" epics/x.md '# X'
epic "$A" ids 'x 1'
know "$A" Knowledge
sync_in "$A"
assert_eq "C13.4 a folder spelt Knowledge: sync exits 0" "0" "$rc"
assert_eq "C13.4 and it is left out as well" "$only_shared" "$(on_branch)"

# A user's own ignore rule for the name must not stop the sync.
world ignored
epic "$A" epics/x.md '# X'
epic "$A" ids 'x 1'
know "$A"
printf 'knowledge/\n' >> "$A/.git/info/exclude"
sync_in "$A"
assert_eq "C13.1 with knowledge/ ignored by the user sync still exits 0" "0" "$rc"
assert_eq "C13.1 and saves the same" "$only_shared" "$(on_branch)"

world knowlinked
git -C "$A" worktree add -q "$A/.claude/worktrees/feat" -b worktree-feat
epic "$A" epics/x.md '# X'
epic "$A" ids 'x 1'
know "$A"
sync_in "$A/.claude/worktrees/feat"
assert_eq "C13.8 sync from a linked worktree exits 0" "0" "$rc"
assert_eq "C13.8 and leaves the knowledge folder out" "$only_shared" "$(on_branch)"

world carried
epic "$A" epics/x.md '# X'
sync_in "$A"
assert_not_contains "C13.7 no line while the branch has no knowledge folder" "$out" "knowledge"
push_to_board "$w" knowledge/far.md 'from afar'
push_to_board "$w" knowledge/.seen/aaaa 'seen afar'
sync_in "$A"
assert_eq "C13.7 sync of a branch with a knowledge folder exits 0, saying so in one line" \
  "0 $carries"$'\n'"board synced: 1 epic file(s), up to date with origin/se-board" "$rc $out"
assert_eq "C13.7 the branch keeps what it carried" $'epics/x.md\nknowledge/.seen/aaaa\nknowledge/far.md' \
  "$(on_branch | grep -v '^ids$')"
# A branch saved before the fix holds records, and someone edits one by hand.
record="$A/.se/knowledge/.seen/aaaa"
printf 'more\n' >> "$record"
printf 'seen afar\nmore\n' > "$w/want"
epic "$A" knowledge/mine.md 'mine'
epic "$A" epics/near.md '# near'
sync_in "$A"
assert_eq "C13.13 with the branch not moved, sync with a changed carried file goes through" "0" "$rc"
assert_eq "C13.13 and the change stays here" "same" "$(cmp -s "$w/want" "$record" && echo same || echo differs)"
assert_eq "C13.13 and is not pushed" "seen afar" "$(shared knowledge/.seen/aaaa)"
assert_eq "C13.13 nor is a new local item" "" "$(shared knowledge/mine.md)"
assert_eq "C13.13 while the epic is" "# near" "$(shared epics/near.md)"

push_to_board "$w" epics/far.md '# far'
epic "$A" epics/near2.md '# near2'
before=$(tip "$origin" se-board)
sync_in "$A"
assert_eq "C13.13 with the branch moved on, sync stops" "1" "$rc"
assert_eq "C13.13 naming the file and the two ways out" \
  "se board sync: knowledge/.seen/aaaa changed here and the branch carries it, so nothing was pushed. Put the file back as the branch has it, or take the folder off the branch (see the README)" \
  "$err"
assert_eq "C13.13 nothing is pushed" "$before" "$(tip "$origin" se-board)"
assert_eq "C13.13 the changed file is as it was" "same" "$(cmp -s "$w/want" "$record" && echo same || echo differs)"
assert_eq "C13.13 no stash entry is added" "" "$(git -C "$A" stash list)"
assert_eq "C13.13 the epics of this run are committed here" "# near2" "$(git -C "$A" show se-board:epics/near2.md)"
rm "$record"
sync_in "$A"
assert_eq "C13.13 a deleted carried file stops it too" "1" "$rc"
assert_contains "C13.13 and is named" "$err" "knowledge/.seen/aaaa changed here"
git -C "$A/.se" checkout -q -- knowledge/.seen/aaaa
sync_in "$A"
assert_eq "C13.13 put back, the sync goes through" "0" "$rc"
assert_eq "C13.13 and pushes" "# near2" "$(shared epics/near2.md)"

push_to_board "$w" epics/x.md '# X from afar'
epic "$A" epics/x.md '# X from here'
sync_in "$A"
assert_eq "C13.7 a sync that stops on a conflict still exits 1" "1" "$rc"
assert_eq "C13.7 and still says the line once" "$carries" "$out"

world kelvin
kf="$(printf '\342\204\252nowledge')"
epic "$A" epics/x.md '# X'
epic "$A" ids 'x 1'
sync_in "$A"
push_to_board "$w" "$kf/far.md" 'from afar'
sync_in "$A"
assert_eq "C13.12 a folder spelt with the Kelvin sign: sync exits 0" "0" "$rc"
assert_contains "C13.12 and says the branch carries one" "$out" "$carries"
epic "$A" knowledge/mine.md 'mine'
epic "$A" "$kf/mine2.md" 'mine too'
sync_in "$A"
assert_eq "C13.12 the sync after a local item exits 0" "0" "$rc"
assert_eq "C13.12 and no local item is saved" "epics/x.md
ids
$kf/far.md" "$(git -C "$origin" -c core.quotePath=false ls-tree -r --name-only se-board)"
assert_eq "C13.12 nor committed here" "epics/x.md
ids
$kf/far.md" "$(git -C "$A" -c core.quotePath=false ls-tree -r --name-only se-board)"

world clash
epic "$A" epics/x.md '# X'
sync_in "$A"
epic "$A" knowledge/mine.md 'my own'
push_to_board "$w" knowledge/mine.md 'theirs'
before=$(tip "$origin" se-board)
clash="se board sync: the se-board branch brings knowledge/mine.md, which is also a file of your own, so nothing was pushed. Move yours aside, or take the folder off the branch (see the README)"
sync_in "$A"
assert_eq "C13.14 a file of your own under the branch's name stops sync" "1" "$rc"
assert_eq "C13.14 with a plain line naming it" "$clash" "$err"
assert_eq "C13.14 your file is untouched" "my own" "$(read_file "$A/.se/knowledge/mine.md")"
assert_eq "C13.14 nothing is pushed" "$before" "$(tip "$origin" se-board)"
# the first sync of a plain folder must not swap yours for theirs either
clone "$w" C
epic "$w/C" knowledge/mine.md 'C own'
sync_in "$w/C"
assert_eq "C13.14 on a first sync too" "1" "$rc"
assert_eq "C13.14 with the same line" "$clash" "$err"
assert_eq "C13.14 and the file stays where it was" "C own" "$(read_file "$w/C/.se/knowledge/mine.md")"
assert_eq "C13.14 with nothing set aside" "no" "$([ -e "$w/C/.se.local" ] && echo yes || echo no)"

for var in GIT_ICASE_PATHSPECS GIT_GLOB_PATHSPECS; do
  world "set-$var"
  epic "$A" epics/x.md '# X'
  epic "$A" ids 'x 1'
  know "$A"
  export "$var=1"
  sync_in "$A"
  unset "$var"
  assert_eq "C13.16 with $var=1 sync exits 0" "0" "$rc"
  assert_eq "C13.16 with $var=1 the epics are saved and no knowledge file" "$only_shared" "$(on_branch)"
done

# With the name ignored git itself overwrites the file on a rebase, so only the check stops it.
world clashignored
epic "$A" epics/x.md '# X'
sync_in "$A"
printf 'knowledge/\n' >> "$A/.git/info/exclude"
epic "$A" knowledge/mine.md 'my own'
push_to_board "$w" knowledge/mine.md 'theirs'
sync_in "$A"
assert_eq "C13.17 with knowledge/ ignored, a later sync bringing your file's name stops" "1" "$rc"
assert_contains "C13.17 naming it" "$err" "the se-board branch brings knowledge/mine.md"
assert_eq "C13.17 and your file keeps its content" "my own" "$(read_file "$A/.se/knowledge/mine.md")"

world same
epic "$A" epics/x.md '# X'
sync_in "$A"
push_to_board "$w" knowledge/mine.md 'the same'
epic "$B" knowledge/mine.md 'the same'
sync_in "$B"
assert_eq "C13.18 a first sync with a file byte for byte the branch's goes through" "0" "$rc"
assert_eq "C13.18 and the file is there" "the same" "$(read_file "$B/.se/knowledge/mine.md")"

# Every tool of this machine but python.
nopy="$tmpdir/nopython"
mkdir "$nopy"
for f in /bin/* /usr/bin/* "$(command -v git)"; do
  case "${f##*/}" in python*) ;; *) ln -sf "$f" "$nopy/${f##*/}" ;; esac
done
snapshot() { # repo
  git -C "$1/.se" ls-files -s
  git -C "$1/.se" status --porcelain -uall
  tip "$1" se-board
  tip "$origin" se-board
  (cd "$1/.se" && find . -type f ! -name .git -exec cksum {} + | sort)
}
world nopy
epic "$A" epics/x.md '# X'
sync_in "$A"
epic "$A" epics/y.md '# Y'
know "$A"
before=$(snapshot "$A")
PATH="$tmpdir/fakebin:$nopy" sync_in "$A"
assert_eq "C13.19 without python3 sync stops with one line saying it needs it" \
  "1 se board sync: needs python3" "$rc $err$out"
assert_eq "C13.19 and changes nothing: index, branch and .se" "$before" "$(snapshot "$A")"
epic "$B" epics/z.md '# Z'
rm -rf "$B/.se/knowledge"
PATH="$tmpdir/fakebin:$nopy" sync_in "$B"
assert_eq "C13.19 a plain folder stays plain" "1 no # Z" \
  "$rc $([ -e "$B/.se/.git" ] && echo yes || echo no) $(read_file "$B/.se/epics/z.md")"

# --- usage and help ---
(cd "$A" && "$se" board sync extra >/dev/null 2>&1)
assert_eq "an extra argument exits 2" "2" "$?"
assert_contains "help names sync" "$("$se" help)" "board sync"
assert_contains "C13.15 se help says sync leaves the knowledge base here" \
  "$("$se" help | tr '\n' ' ' | tr -s ' ')" "The knowledge base (.se/knowledge/) is left out and stays on this machine."

printf 'RESULT pass=%d fail=%d\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
