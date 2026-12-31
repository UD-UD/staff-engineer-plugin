#!/bin/bash
# Exercises hooks/scripts/git-guard.sh: feed it the same JSON shape Claude
# Code's PreToolUse hook sends on stdin, assert the exit code. 2 = blocked,
# 0 = allowed. Never modifies git-guard.sh; only ever pipes into it.
set -u

here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/.." && pwd)"
guard="$root/hooks/scripts/git-guard.sh"

pass=0
fail=0

ok() { pass=$((pass + 1)); printf 'ok - %s\n' "$1"; }
notok() { fail=$((fail + 1)); printf 'not ok - %s\n' "$1"; }

assert_exit() { # desc expected actual
  if [ "$2" = "$3" ]; then ok "$1"; else notok "$1 (expected exit $2, got $3)"; fi
}

# Runs git-guard.sh with {"tool_input":{"command":cmd}[,"cwd":cwd]} on
# stdin; prints the exit code (json-encoded via python3 so quotes/newlines
# in the command never break the payload).
guard_rc() { # cmd [cwd]
  python3 - "$1" "${2:-}" <<'PY' | /bin/bash "$guard" >/dev/null 2>/dev/null
import json, sys
cmd, cwd = sys.argv[1], sys.argv[2]
d = {"tool_input": {"command": cmd}}
if cwd:
    d["cwd"] = cwd
print(json.dumps(d))
PY
  echo $?
}

tmpdir=$(mktemp -d)
trap 'rm -rf "$tmpdir"' EXIT

# Like guard_rc but keeps the output: sets g_rc, g_out (stdout), g_err (stderr).
guard_run() { # cmd [cwd]
  python3 - "$1" "${2:-}" <<'PY' | /bin/bash "$guard" >"$tmpdir/g.out" 2>"$tmpdir/g.err"
import json, sys
cmd, cwd = sys.argv[1], sys.argv[2]
d = {"tool_input": {"command": cmd}}
if cwd:
    d["cwd"] = cwd
print(json.dumps(d))
PY
  g_rc=$?
  g_out=$(cat "$tmpdir/g.out")
  g_err=$(cat "$tmpdir/g.err")
}

assert_has() { # desc haystack needle
  case "$2" in *"$3"*) ok "$1" ;; *) notok "$1 (missing: $3; got: $2)" ;; esac
}

assert_eq() { # desc expected actual
  if [ "$2" = "$3" ]; then ok "$1"; else notok "$1 (expected: $2; got: $3)"; fi
}

# cwd-dependent fixtures: one repo on main, one on a feature branch. No
# commits needed — `git branch --show-current` works right after init.
mainrepo="$tmpdir/mainrepo"
mkdir -p "$mainrepo"
git -C "$mainrepo" init -q -b main

featrepo="$tmpdir/featrepo"
mkdir -p "$featrepo"
git -C "$featrepo" init -q -b feature/x

# --- Rule 1: no bypassing commit hooks --------------------------------------
rc=$(guard_rc 'git commit --no-verify -m "fix"')
assert_exit "git commit --no-verify blocked" 2 "$rc"

# --- Rule 2: no agent authorship in commits ---------------------------------
rc=$(guard_rc 'git commit -m "fix: bug. Co-Authored-By: Claude <noreply@anthropic.com>"')
assert_exit "commit with Co-Authored-By: Claude blocked" 2 "$rc"

rc=$(guard_rc 'git commit -m "fix: bug. Claude-Session: https://claude.ai/code/session_x"')
assert_exit "commit with Claude-Session: blocked" 2 "$rc"

rc=$(guard_rc 'git commit -m "fix: bug. Co-Authored-By: Jane <jane@x.dev>"' "$featrepo")
assert_exit "commit with human co-author trailer allowed" 0 "$rc"

# --- Rule 2b: no agent authorship in PRs ------------------------------------
rc=$(guard_rc 'gh pr create --title "feat: x" --body "Nice feature. Generated with Claude Code"')
assert_exit "gh pr create with Generated with Claude Code blocked" 2 "$rc"

rc=$(guard_rc 'gh pr edit 5 --body "See session https://claude.ai/code/session_xyz"')
assert_exit "gh pr edit with claude.ai/code link blocked" 2 "$rc"

# --- Rule 3: no plain force-push --------------------------------------------
rc=$(guard_rc 'git push --force origin feature/x')
assert_exit "git push --force blocked" 2 "$rc"

rc=$(guard_rc 'git push --force-with-lease origin feature/x')
assert_exit "git push --force-with-lease allowed" 0 "$rc"

# --- Rule 4: main is untouched -----------------------------------------------
rc=$(guard_rc 'git commit -m "fix"' "$featrepo")
assert_exit "plain commit on feature branch allowed" 0 "$rc"

rc=$(guard_rc 'git commit -m "fix"' "$mainrepo")
assert_exit "plain commit on main branch blocked" 2 "$rc"

# --- Rule 5: no forced worktree removal -------------------------------------
rc=$(guard_rc 'git worktree remove --force x')
assert_exit "git worktree remove --force blocked" 2 "$rc"

# --- Rule 6: no debug tags in the working tree ------------------------------
# Tag built via printf so this file never contains the literal debug-tag
# spelling (guarded by the self-check assertion further down).
debugrepo="$tmpdir/debugrepo"
mkdir -p "$debugrepo"
git -C "$debugrepo" init -q -b feature/debug
tag=$(printf '[DEBUG-%s]' a4f2)

printf 'before\n%s\nafter\n' "$tag" > "$debugrepo/tracked.txt"
git -C "$debugrepo" add tracked.txt

rc=$(guard_rc 'git commit -m x' "$debugrepo")
assert_exit "commit blocked: debug tag in tracked file" 2 "$rc"

printf 'before\nafter\n' > "$debugrepo/tracked.txt"
git -C "$debugrepo" add tracked.txt
printf '%s\n' "$tag" > "$debugrepo/untracked.txt"

rc=$(guard_rc 'git commit -m x' "$debugrepo")
assert_exit "commit blocked: debug tag in untracked file (proves --untracked)" 2 "$rc"

rm -f "$debugrepo/untracked.txt"

rc=$(guard_rc 'git commit -m x' "$debugrepo")
assert_exit "commit allowed: debug tag removed" 0 "$rc"

printf '[DEBUG-xxxx]\n' > "$debugrepo/docs.txt"

rc=$(guard_rc 'git commit -m x' "$debugrepo")
assert_exit "commit allowed: docs-safe [DEBUG-xxxx] spelling does not match" 0 "$rc"

# Hex is hex in either case: a tag typed with capitals is the same tag.
uptag=$(printf '[DEBUG-%s]' A4F2)
printf '%s\n' "$uptag" > "$debugrepo/upper.txt"

rc=$(guard_rc 'git commit -m x' "$debugrepo")
assert_exit "commit blocked: uppercase-hex debug tag" 2 "$rc"

rm -f "$debugrepo/upper.txt"

# A commit stages the whole index no matter which directory it is typed in,
# so the scan has to cover the whole repo, not the hook's cwd subtree.
mkdir -p "$debugrepo/sub"
printf '%s\n' "$tag" > "$debugrepo/root-tag.txt"

rc=$(guard_rc 'git commit -m x' "$debugrepo/sub")
assert_exit "commit blocked: tag at repo root, commit run from a subdirectory" 2 "$rc"

rm -f "$debugrepo/root-tag.txt"

rc=$(guard_rc 'git commit -m x' "$debugrepo/sub")
assert_exit "commit allowed from a subdirectory once the tag is gone" 0 "$rc"

self_hits=$(git -C "$root" grep -lE --untracked -e '\[DEBUG-[0-9a-fA-F]{4}\]' -- :/ 2>/dev/null)
if [ -z "$self_hits" ]; then
  ok "plugin repo has no literal debug-tag hits on itself"
else
  notok "plugin repo has no literal debug-tag hits on itself (found: $self_hits)"
fi

printf '%s\n' "$tag" > "$debugrepo/untracked.txt"
rc=$(guard_rc 'git status' "$debugrepo")
assert_exit "plain git status allowed in tagged repo" 0 "$rc"

# --- Rule 7: placeholder text in lines a commit would add --------------------
# Fixtures are throwaway repos on a feature branch (rule 4 blocks main). Own
# identity and no signing so the owner's git config never matters.
mkrepo() { # dir -> init repo with identity, feature branch
  mkdir -p "$1"
  git -C "$1" init -q -b feature/x
  git -C "$1" config user.email test@example.com
  git -C "$1" config user.name Test
  git -C "$1" config commit.gpgsign false
  git -C "$1" config tag.gpgsign false
}

GJ='{"placeholders":[{"pattern":"x{6,}","paths":["src/"],"why":"filler text"}]}'
PH=xxxxxxxxxxxx

# mk7 dir [guards-json]: one commit holding src/a.txt (3 lines) and guards.json
mk7() {
  mkrepo "$1"
  mkdir -p "$1/src" "$1/docs/architecture"
  printf 'one\ntwo\nthree\n' > "$1/src/a.txt"
  printf '%s\n' "${2:-$GJ}" > "$1/docs/architecture/guards.json"
  git -C "$1" add -A
  git -C "$1" commit -q -m init
}

r7="$tmpdir/r7staged"; mk7 "$r7"
printf 'one\ntwo\n%s\nthree\n' "$PH" > "$r7/src/a.txt"
git -C "$r7" add src/a.txt
guard_run 'git commit -m x' "$r7"
assert_exit "rule 7: staged placeholder blocked" 2 "$g_rc"
assert_has "rule 7: names file:line and pattern/why" "$g_err" "  src/a.txt:3: $PH  [x{6,}: filler text]"
assert_has "rule 7: message header" "$g_err" "Blocked: placeholder text in lines this commit would add (patterns from docs/architecture/guards.json)."

r7="$tmpdir/r7unstaged"; mk7 "$r7"
printf 'one\ntwo\nthree\n%s\n' "$PH" > "$r7/src/a.txt"
guard_run 'git commit -m x' "$r7"
assert_exit "rule 7: unstaged placeholder in tracked file blocked" 2 "$g_rc"
assert_has "rule 7: unstaged hit has line 4" "$g_err" "src/a.txt:4:"

r7="$tmpdir/r7untracked"; mk7 "$r7"
printf 'ok\n%s\n' "$PH" > "$r7/src/new.txt"
guard_run 'git commit -m x' "$r7"
assert_exit "rule 7: untracked new file blocked" 2 "$g_rc"
assert_has "rule 7: untracked hit file:line" "$g_err" "src/new.txt:2:"

r7="$tmpdir/r7case"; mk7 "$r7"
printf 'XXXXXXXX\n' > "$r7/src/new.txt"
guard_run 'git commit -m x' "$r7"
assert_exit "rule 7: case-insensitive match blocked" 2 "$g_rc"

# A placeholder already in HEAD is never reported.
r7="$tmpdir/r7head"; mk7 "$r7"
printf 'one\n%s\nthree\n' "$PH" > "$r7/src/a.txt"
git -C "$r7" add -A; git -C "$r7" commit -q -m old
printf 'one\n%s\nthree\nclean new line\n' "$PH" > "$r7/src/a.txt"
guard_run 'git commit -m x' "$r7"
assert_exit "rule 7: line already in HEAD allowed" 0 "$g_rc"

r7="$tmpdir/r7outside"; mk7 "$r7"
printf '%s\n' "$PH" > "$r7/docs/x.txt"
guard_run 'git commit -m x' "$r7"
assert_exit "rule 7: placeholder outside paths allowed" 0 "$g_rc"

r7="$tmpdir/r7clean"; mk7 "$r7"
printf 'one\ntwo\nthree\nfour\n' > "$r7/src/a.txt"
guard_run 'git commit -m x' "$r7"
assert_exit "rule 7: clean change allowed" 0 "$g_rc"

r7="$tmpdir/r7nocfg"; mkrepo "$r7"; mkdir -p "$r7/src"
printf 'a\n' > "$r7/src/a.txt"; git -C "$r7" add -A; git -C "$r7" commit -q -m init
printf '%s\n' "$PH" > "$r7/src/a.txt"
guard_run 'git commit -m x' "$r7"
assert_exit "rule 7: no guards.json allowed" 0 "$g_rc"

r7="$tmpdir/r7confirm"; mk7 "$r7" '{"confirm":[{"pattern":"x","reason":"y"}]}'
printf '%s\n' "$PH" > "$r7/src/a.txt"
guard_run 'git commit -m x' "$r7"
assert_exit "rule 7: guards.json with only a confirm key allowed" 0 "$g_rc"

# Repo with no commit yet.
r7="$tmpdir/r7fresh"; mkrepo "$r7"; mkdir -p "$r7/src" "$r7/docs/architecture"
printf '%s\n' "$GJ" > "$r7/docs/architecture/guards.json"
printf 'a\n%s\n' "$PH" > "$r7/src/a.txt"
git -C "$r7" add -A
guard_run 'git commit -m x' "$r7"
assert_exit "rule 7: repo with no commit yet blocked" 2 "$g_rc"
assert_has "rule 7: no-commit repo names file:line" "$g_err" "src/a.txt:2:"

r7="$tmpdir/r7two"; mk7 "$r7" '{"placeholders":[{"pattern":"x{6,}","paths":["src/"],"why":"filler"},{"pattern":"tbd-text","paths":["src/"]}]}'
printf '%s\nTBD-TEXT here\n' "$PH" > "$r7/src/b.txt"
guard_run 'git commit -m x' "$r7"
assert_exit "rule 7: two entries blocked" 2 "$g_rc"
assert_has "rule 7: first entry's pattern and why" "$g_err" "src/b.txt:1: $PH  [x{6,}: filler]"
assert_has "rule 7: second entry's pattern, no why" "$g_err" "src/b.txt:2: TBD-TEXT here  [tbd-text]"

r7="$tmpdir/r7many"; mk7 "$r7"
for i in $(seq 1 25); do printf '%s\n' "$PH"; done > "$r7/src/many.txt"
guard_run 'git commit -m x' "$r7"
assert_exit "rule 7: 25 hits blocked" 2 "$g_rc"
assert_eq "rule 7: 20 hit lines listed" 20 "$(printf '%s\n' "$g_err" | grep -c '^  src/many.txt:')"
assert_has "rule 7: remainder summarized" "$g_err" "  … and 5 more"

r7="$tmpdir/r7badjson"; mk7 "$r7" 'not json {'
guard_run 'git commit -m x' "$r7"
assert_exit "rule 7: guards.json not JSON blocked" 2 "$g_rc"
assert_has "rule 7: invalid JSON names guards.json" "$g_err" "docs/architecture/guards.json cannot be read"

r7="$tmpdir/r7notlist"; mk7 "$r7" '{"placeholders":"x"}'
guard_run 'git commit -m x' "$r7"
assert_exit "rule 7: placeholders not a list blocked" 2 "$g_rc"

bad7() { # desc json
  r7="$tmpdir/r7bad$((++bad7n))"; mk7 "$r7" "$2"
  guard_run 'git commit -m x' "$r7"
  assert_exit "rule 7: $1 blocked" 2 "$g_rc"
  assert_has "rule 7: $1 names the entry" "$g_err" "placeholders entry 1"
}
bad7n=0
bad7 "entry missing paths" '{"placeholders":[{"pattern":"x"}]}'
bad7 "entry with empty paths" '{"placeholders":[{"pattern":"x","paths":[]}]}'
bad7 "entry with .. in a path" '{"placeholders":[{"pattern":"x","paths":["src/../etc"]}]}'
bad7 "entry with absolute path" '{"placeholders":[{"pattern":"x","paths":["/etc"]}]}'
bad7 "entry with invalid regex" '{"placeholders":[{"pattern":"(","paths":["src/"]}]}'

# Folder named with glob characters is matched literally.
r7="$tmpdir/r7glob"; mk7 "$r7" '{"placeholders":[{"pattern":"x{6,}","paths":["src/[id]/"]}]}'
mkdir -p "$r7/src/[id]" "$r7/src/i"
printf '%s\n' "$PH" > "$r7/src/[id]/p.txt"
guard_run 'git commit -m x' "$r7"
assert_exit "rule 7: glob-named folder caught" 2 "$g_rc"
assert_has "rule 7: glob-named folder hit file" "$g_err" "src/[id]/p.txt:1:"
rm -f "$r7/src/[id]/p.txt"; printf '%s\n' "$PH" > "$r7/src/i/p.txt"
guard_run 'git commit -m x' "$r7"
assert_exit "rule 7: glob char does not widen to src/i/" 0 "$g_rc"

r7="$tmpdir/r7bin"; mk7 "$r7"
printf '\377\376\000\001%s\n' "$PH" > "$r7/src/bin.dat"
guard_run 'git commit -m x' "$r7"
# A new binary file is skipped, as git's own diff skips a tracked one
# ("Binary files differ"): bytes that happen to spell the pattern are not text.
assert_exit "rule 7: untracked binary file (NUL byte) is not scanned" 0 "$g_rc"
assert_eq "rule 7: no python traceback on binary" 0 "$(printf '%s' "$g_err" | grep -c Traceback)"

# Text that is not valid UTF-8 (no NUL byte) is still text.
r7="$tmpdir/r7latin"; mk7 "$r7"
printf 'caf\351 %s\n' "$PH" > "$r7/src/latin.txt"
guard_run 'git commit -m x' "$r7"
assert_exit "rule 7: non-UTF-8 text file still checked" 2 "$g_rc"
assert_has "rule 7: non-UTF-8 text file named with its line" "$g_err" "  src/latin.txt:1: "

r7="$tmpdir/r7sub"; mk7 "$r7"
mkdir -p "$r7/docs/deep"
printf '%s\n' "$PH" > "$r7/src/new.txt"
guard_run 'git commit -m x' "$r7/docs/deep"
assert_exit "rule 7: commit from a subfolder checks whole repo" 2 "$g_rc"

guard_run 'git status' "$r7"
assert_exit "rule 7: git status not checked" 0 "$g_rc"

# The index is what a plain commit takes: filler that is staged and then
# fixed only in the working copy is still on its way into the commit.
r7="$tmpdir/r7index"; mk7 "$r7"
printf 'one\ntwo\n%s\nthree\n' "$PH" > "$r7/src/a.txt"
git -C "$r7" add src/a.txt
printf 'one\ntwo\nreal text\nthree\n' > "$r7/src/a.txt"
guard_run 'git commit -m x' "$r7"
assert_exit "rule 7: staged filler blocked though the working copy is clean" 2 "$g_rc"
assert_has "rule 7: staged-only filler named with its line" "$g_err" "  src/a.txt:3: $PH  [x{6,}: filler text]"

# Staged and unstaged copies of the same line are one hit, not two.
r7="$tmpdir/r7once"; mk7 "$r7"
printf 'one\ntwo\n%s\nthree\n' "$PH" > "$r7/src/a.txt"
git -C "$r7" add src/a.txt
guard_run 'git commit -m x' "$r7"
assert_eq "rule 7: a line both staged and in the working copy is listed once" 1 "$(printf '%s\n' "$g_err" | grep -c 'src/a.txt:3:')"

# The owner's git diff settings must not switch the check off.
for setting in diff.noprefix diff.mnemonicPrefix; do
  r7="$tmpdir/r7$setting"; mk7 "$r7"
  git -C "$r7" config "$setting" true
  printf 'one\ntwo\n%s\nthree\n' "$PH" > "$r7/src/a.txt"
  guard_run 'git commit -am x' "$r7"
  assert_exit "rule 7: still blocks with $setting=true" 2 "$g_rc"
  assert_has "rule 7: file named with $setting=true" "$g_err" "  src/a.txt:3: $PH"
done

# File names git writes specially in a diff header: a space (trailing tab)
# and a double quote (C-quoted).
r7="$tmpdir/r7names"; mk7 "$r7"
printf '%s\n' "$PH" > "$r7/src/my file.txt"
printf '%s\n' "$PH" > "$r7/src/quo\"te.txt"
git -C "$r7" add -A
guard_run 'git commit -m x' "$r7"
assert_has "rule 7: staged file with a space named exactly" "$g_err" "  src/my file.txt:1: $PH"
assert_has "rule 7: staged file with a quote in its name is checked" "$g_err" "  src/quo\"te.txt:1: $PH"

# A name with both an accent and a quote: git quotes it, and the accent must
# survive the unquoting.
r7="$tmpdir/r7uni"; mk7 "$r7"
uni=$(printf 'caf\303\251"q.txt')
printf '%s\n' "$PH" > "$r7/src/$uni"
git -C "$r7" add -A
guard_run 'git commit -m x' "$r7"
assert_has "rule 7: staged file with an accent and a quote is checked" "$g_err" "  src/$uni:1: $PH"

# diff.interHunkContext makes git print unchanged lines between two changes
# even with no context asked for; line numbers must still be the file's.
r7="$tmpdir/r7hunk"; mk7 "$r7"
git -C "$r7" config diff.interHunkContext 3
printf 'one\n%s\ntwo\n%s\nthree\n' "$PH" "$PH" > "$r7/src/a.txt"
guard_run 'git commit -am x' "$r7"
assert_has "rule 7: first line number right with interHunkContext" "$g_err" "  src/a.txt:2: $PH"
assert_has "rule 7: second line number right with interHunkContext" "$g_err" "  src/a.txt:4: $PH"

# git stores a symlink as the path it points to, never the file behind it.
r7="$tmpdir/r7link"; mk7 "$r7"
printf '%s\n' "$PH" > "$tmpdir/outside.txt"
ln -s "$tmpdir/outside.txt" "$r7/src/link.txt"
guard_run 'git commit -m x' "$r7"
assert_exit "rule 7: new symlink is not read through to its target" 0 "$g_rc"
ln -s "missing-$PH" "$r7/src/named.txt"
guard_run 'git commit -m x' "$r7"
assert_has "rule 7: new symlink's own target path is what is checked" "$g_err" "  src/named.txt:1: missing-$PH"

# A path that matches nothing would switch the entry off without a word.
for badpath in 'src/*.txt' 'scr/'; do
  r7="$tmpdir/r7nopath"; rm -rf "$r7"
  mk7 "$r7" "{\"placeholders\":[{\"pattern\":\"x{6,}\",\"paths\":[\"$badpath\"]}]}"
  printf '%s\n' "$PH" > "$r7/src/new.txt"
  guard_run 'git commit -m x' "$r7"
  assert_exit "rule 7: path '$badpath' that does not exist blocks" 2 "$g_rc"
  assert_has "rule 7: path '$badpath' named in the message" "$g_err" "placeholders entry 1 has a path that does not exist ($badpath)"
done

# A pattern python refuses with something other than re.error.
r7="$tmpdir/r7overflow"
mk7 "$r7" '{"placeholders":[{"pattern":"x{99999999999999999999}","paths":["src/"]}]}'
guard_run 'git commit -m x' "$r7"
assert_exit "rule 7: pattern python cannot compile blocks" 2 "$g_rc"
assert_has "rule 7: uncompilable pattern names its entry" "$g_err" "placeholders entry 1 has a pattern that does not compile"

# When the check itself cannot run, the commit is refused, not waved through.
r7="$tmpdir/r7broken"; mk7 "$r7"
printf 'not an index\n' > "$r7/.git/index"
guard_run 'git commit -m x' "$r7"
assert_exit "rule 7: check that cannot run blocks" 2 "$g_rc"
assert_has "rule 7: says the check could not run" "$g_err" "Blocked: the placeholder check could not run"

# The file that lists the patterns is never checked against them.
r7="$tmpdir/r7self"
mk7 "$r7" '{"placeholders":[{"pattern":"x{6,}","paths":["src/"]}]}'
printf '%s\n' '{"placeholders":[{"pattern":"lorem ipsum","paths":["docs/","src/"],"why":"x"}]}' > "$r7/docs/architecture/guards.json"
guard_run 'git commit -am x' "$r7"
assert_exit "rule 7: guards.json naming its own pattern is allowed" 0 "$g_rc"

# A merge brings lines the other branch already committed: not this commit's.
r7="$tmpdir/r7merge"; mk7 "$r7"
git -C "$r7" checkout -q -b other
printf '%s\n' "$PH" > "$r7/src/theirs.txt"
git -C "$r7" add -A; git -C "$r7" commit -q -m theirs
git -C "$r7" checkout -q feature/x
printf 'mine\n' > "$r7/src/mine.txt"
git -C "$r7" add -A; git -C "$r7" commit -q -m mine
git -C "$r7" merge -q --no-commit --no-ff other >/dev/null 2>&1
guard_run 'git commit --no-edit' "$r7"
assert_exit "rule 7: merge commit not blamed for the other branch's lines" 0 "$g_rc"
printf '%s\n' "$PH" >> "$r7/src/mine.txt"
guard_run 'git commit --no-edit' "$r7"
assert_exit "rule 7: filler added while merging is still blocked" 2 "$g_rc"
assert_has "rule 7: merge-time filler named" "$g_err" "  src/mine.txt:2: $PH"
assert_eq "rule 7: the other branch's line is not listed" 0 "$(printf '%s\n' "$g_err" | grep -c 'theirs.txt')"

# A move staged with git is not an addition.
r7="$tmpdir/r7move"; mk7 "$r7"
printf 'legacy %s\nmore\nlines\nhere\n' "$PH" > "$r7/src/old.txt"
git -C "$r7" add -A; git -C "$r7" commit -q -m old
git -C "$r7" mv src/old.txt src/moved.txt
guard_run 'git commit -m x' "$r7"
assert_exit "rule 7: staged move of old text allowed" 0 "$g_rc"

# --- Rule 8: version check on gh pr create ----------------------------------
# mk8 dir: plugin repo on a feature branch, tagged v0.1.0
mk8() {
  mkrepo "$1"
  mkdir -p "$1/.claude-plugin" "$1/skills/x" "$1/docs"
  printf '{"name":"demo","version":"0.1.0"}\n' > "$1/.claude-plugin/plugin.json"
  printf 'skill\n' > "$1/skills/x/SKILL.md"
  printf 'doc\n' > "$1/docs/a.md"
  git -C "$1" add -A
  git -C "$1" commit -q -m init
  git -C "$1" tag v0.1.0
}
PRC='gh pr create --title t --body b'
dec() { printf '%s' "$g_out" | python3 -c 'import json,sys; print(json.load(sys.stdin)["hookSpecificOutput"]["permissionDecision"])'; }
rsn() { printf '%s' "$g_out" | python3 -c 'import json,sys; print(json.load(sys.stdin)["hookSpecificOutput"]["permissionDecisionReason"])'; }
TAIL='and plugin.json is still 0.1.0. Installed copies update only when the version changes. Open this pull request without a version bump?'

r8="$tmpdir/r8one"; mk8 "$r8"
printf 'more\n' >> "$r8/skills/x/SKILL.md"; git -C "$r8" commit -q -am change
guard_run "$PRC" "$r8"
assert_exit "rule 8: unbumped change exits 0" 0 "$g_rc"
assert_eq "rule 8: decision is ask" ask "$(dec)"
assert_eq "rule 8: exact reason, one file" "se: files an installed copy runs changed since v0.1.0 (skills/x/SKILL.md), $TAIL" "$(rsn)"

r8="$tmpdir/r8five"; mk8 "$r8"
for f in e d c b a; do printf '%s\n' "$f" > "$r8/skills/x/$f.md"; done
git -C "$r8" add -A; git -C "$r8" commit -q -m change
guard_run "$PRC" "$r8"
assert_eq "rule 8: exact reason, 5 files" "se: files an installed copy runs changed since v0.1.0 (skills/x/a.md, skills/x/b.md, skills/x/c.md and 2 more), $TAIL" "$(rsn)"

r8="$tmpdir/r8bump"; mk8 "$r8"
printf 'more\n' >> "$r8/skills/x/SKILL.md"
printf '{"name":"demo","version":"0.1.1"}\n' > "$r8/.claude-plugin/plugin.json"
git -C "$r8" commit -q -am bump
guard_run "$PRC" "$r8"
assert_exit "rule 8: bumped exits 0" 0 "$g_rc"
assert_eq "rule 8: bumped prints nothing" "" "$g_out"

r8="$tmpdir/r8docs"; mk8 "$r8"
mkdir -p "$r8/tests"
printf 'x\n' >> "$r8/docs/a.md"; printf 't\n' > "$r8/tests/t.sh"
printf 'r\n' > "$r8/README.md"; printf 'c\n' > "$r8/CHANGELOG.md"
git -C "$r8" add -A; git -C "$r8" commit -q -m docs
guard_run "$PRC" "$r8"
assert_exit "rule 8: non-runtime changes exit 0" 0 "$g_rc"
assert_eq "rule 8: non-runtime changes print nothing" "" "$g_out"

r8="$tmpdir/r8notag"; mkrepo "$r8"; mkdir -p "$r8/.claude-plugin"
printf '{"name":"demo","version":"0.1.0"}\n' > "$r8/.claude-plugin/plugin.json"
git -C "$r8" add -A; git -C "$r8" commit -q -m init
guard_run "$PRC" "$r8"
assert_exit "rule 8: no tag exits 0" 0 "$g_rc"
assert_eq "rule 8: no tag prints nothing" "" "$g_out"

r8="$tmpdir/r8noplugin"; mkrepo "$r8"
printf 'a\n' > "$r8/a.txt"; git -C "$r8" add -A; git -C "$r8" commit -q -m init; git -C "$r8" tag v0.1.0
printf 'b\n' > "$r8/b.txt"; git -C "$r8" add -A; git -C "$r8" commit -q -m two
guard_run "$PRC" "$r8"
assert_exit "rule 8: no plugin.json exits 0" 0 "$g_rc"
assert_eq "rule 8: no plugin.json prints nothing" "" "$g_out"

mkt() { # dir marketplace-json -> committed after the tag
  printf '%s\n' "$2" > "$1/.claude-plugin/marketplace.json"
  git -C "$1" add -A; git -C "$1" commit -q -m mkt
}
r8="$tmpdir/r8mkt1"; mk8 "$r8"
mkt "$r8" '{"plugins":[{"name":"demo","version":"0.2.0"}]}'
guard_run "$PRC" "$r8"
assert_exit "rule 8: marketplace version mismatch blocked" 2 "$g_rc"
assert_has "rule 8: mismatch message exact" "$g_err" "Blocked: .claude-plugin/marketplace.json says version 0.2.0 for 'demo' but plugin.json says 0.1.0. Make them the same before opening the pull request."

r8="$tmpdir/r8mkt2"; mk8 "$r8"
mkt "$r8" '{"plugins":[{"name":"demo"}]}'
guard_run "$PRC" "$r8"
assert_eq "rule 8: marketplace entry without version does not block" 0 "$g_rc"

r8="$tmpdir/r8mkt3"; mk8 "$r8"
mkt "$r8" '{"plugins":[{"name":"other","version":"9.9.9"}]}'
guard_run "$PRC" "$r8"
assert_eq "rule 8: marketplace entry for another plugin does not block" 0 "$g_rc"

r8="$tmpdir/r8other"; mk8 "$r8"
printf 'more\n' >> "$r8/skills/x/SKILL.md"; git -C "$r8" commit -q -am change
guard_run 'gh pr view' "$r8"
assert_eq "rule 8: gh pr view prints nothing" "" "$g_out"
guard_run 'gh pr edit 5 --body x' "$r8"
assert_exit "rule 8: gh pr edit exits 0" 0 "$g_rc"
assert_eq "rule 8: gh pr edit prints nothing" "" "$g_out"
guard_run 'gh pr create --title t --body "... Generated with Claude Code"' "$r8"
assert_exit "rule 8: rule 2b still wins" 2 "$g_rc"

r8="$tmpdir/r8dirty"; mk8 "$r8"
printf 'more\n' >> "$r8/skills/x/SKILL.md"
guard_run "$PRC" "$r8"
assert_exit "rule 8: uncommitted change exits 0" 0 "$g_rc"
assert_eq "rule 8: uncommitted change prints nothing" "" "$g_out"

# The pull request carries commits, so the version read is the committed one.
r8="$tmpdir/r8wtbump"; mk8 "$r8"
printf 'more\n' >> "$r8/skills/x/SKILL.md"; git -C "$r8" commit -q -am change
printf '{"name":"demo","version":"0.1.1"}\n' > "$r8/.claude-plugin/plugin.json"
guard_run "$PRC" "$r8"
assert_eq "rule 8: a bump that is not committed still asks" ask "$(dec 2>/dev/null)"

r8="$tmpdir/r8wtmkt"; mk8 "$r8"
printf '{"plugins":[{"name":"demo","version":"0.2.0"}]}\n' > "$r8/.claude-plugin/marketplace.json"
guard_run "$PRC" "$r8"
assert_exit "rule 8: a marketplace mismatch that is not committed does not block" 0 "$g_rc"

# --- Sanity: an unrelated command is never touched --------------------------
rc=$(guard_rc 'git status' "$featrepo")
assert_exit "plain git status allowed" 0 "$rc"

# --- A flag counts only for the command it belongs to ------------------------
M1="Blocked: 'git commit --no-verify' bypasses commit hooks."
M3="Blocked: plain force-push can destroy remote history."
M3V="Blocked: 'git push --no-verify' bypasses pre-push hooks."
M5="Blocked: 'git worktree remove --force' discards uncommitted work unrecoverably."

allowed() { # desc cmd
  guard_run "$2" "$featrepo"
  assert_exit "$1 allowed" 0 "$g_rc"
}
refused() { # desc message cmd
  guard_run "$3" "$featrepo"
  assert_exit "$1 refused" 2 "$g_rc"
  assert_has "$1 says why" "$g_err" "$2"
}

allowed "C3.1 head -n then commit" 'head -n 5 x; git commit -m y'
allowed "C3.2 rm -f then push" 'rm -f x && git push'
allowed "C3.2 rm -f then worktree remove" 'rm -f x && git worktree remove wt'
allowed "C3.3 flag named in a double-quoted message" 'git commit -m "explain the -n flag"'
allowed "C3.3 flag named in a single-quoted message" "git commit -m 'explain the -n flag'"
refused "C3.4 commit -anm" "$M1" 'git commit -anm x'
refused "C3.4 commit -qn" "$M1" 'git commit -qn -m x'
refused "C3.4 push -uf" "$M3" 'git push -uf origin b'
allowed "C3.5 -m note" 'git commit -m note'
allowed "C3.5 -mnote" 'git commit -mnote'
allowed "C3.6 head -n and commit on two lines" $'head -n 5 x\ngit commit -m y'
refused "C3.6 backslash-newline before --no-verify" "$M1" $'git commit \\\n--no-verify -m y'
refused "C3.7 env A=1 git commit -n" "$M1" 'env A=1 git commit -n -m y'
refused "C3.7 /usr/bin/git push -f" "$M3" '/usr/bin/git push -f'
refused "C3.7 command git commit -n" "$M1" 'command git commit -n'
refused "C3.7 git -C dir commit -n" "$M1" 'git -C ../x commit -n -m y'
refused "C3.7 git -c k=v push --force" "$M3" 'git -c k=v push --force'
refused "C3.8 after then" "$M1" 'if true; then git commit -n -m y; fi'
refused "C3.8 in parentheses" "$M3" '(git push -f)'
refused "C3.8 in braces" "$M3" '{ git push -f; }'
refused "C3.8 in a pipe" "$M1" 'echo y | git commit -n -m x'
refused "C3.8 in the background" "$M3" 'git push -f &'
refused "C3.9 lease on one push, -f on the next" "$M3" 'git push --force-with-lease origin a && git push -f origin b'
refused "C3.10 commit --no-verif" "$M1" 'git commit --no-verif -m x'
refused "C3.10 push --no-verif" "$M3V" 'git push --no-verif'
heredoc=$'git commit -m "$(cat <<\'EOF\'\nsubject\n\nrun it with -n to see\nEOF\n)"'
refused "C3.11 here-document message with -n" "$M1" "$heredoc"
refused "C3.11 here-document message after head -n" "$M1" "head -n 5 x; $heredoc"

# C3.12: a python3 first on PATH that breaks only the splitting call (it is
# the one carrying the se-split argument) and passes every other call through.
realpy=$(command -v python3)
for how in 1 0; do
  mkdir -p "$tmpdir/py$how"
  cat > "$tmpdir/py$how/python3" <<EOF
#!/bin/bash
for a in "\$@"; do
  if [ "\$a" = se-split ]; then : > "$tmpdir/py$how/hit"; exit $how; fi
done
exec "$realpy" "\$@"
EOF
  chmod +x "$tmpdir/py$how/python3"
  oldpath=$PATH
  PATH="$tmpdir/py$how:$PATH"
  refused "C3.12 helper exit $how, no output: commit -n" "$M1" 'git commit -n'
  refused "C3.12 helper exit $how, no output: whole-line check" "$M1" 'head -n 5 x; git commit -m y'
  PATH=$oldpath
  if [ -f "$tmpdir/py$how/hit" ]; then
    ok "C3.12 helper stand-in (exit $how) was really called"
  else
    notok "C3.12 helper stand-in (exit $how) was really called"
  fi
done

refused "C3.13 bash -lc" "$M1" "bash -lc 'git commit -n -m y'"
refused "C3.13 bash -c holding sh -c" "$M3" "bash -c \"sh -c 'git push -f'\""
refused "C3.13 eval" "$M1" 'eval git commit -n -m y'
refused "C3.13 zsh -c" "$M1" "zsh -c 'git commit --no-verify'"
# C3.14: the whole-line check wants a space or the end of the line after -n,
# so the refusal is shown with "-n ;". The spelling "-n;" passed that check
# before this change and still does.
refused "C3.14 backtick" "$M1" 'echo `date` -n ; git commit -m y'
allowed "C3.14 backtick, -n touching the semicolon, as before" 'echo `date` -n; git commit -m y'
refused "C3.14 unbalanced quote" "$M1" 'echo "x -n ; git commit -m y'
refused "C3.14 process substitution" "$M1" 'cat <(ls) -n ; git commit -m y'
refused "C3.15 worktree remove --force" "$M5" 'git worktree remove --force wt'
refused "C3.15 worktree remove -f" "$M5" 'git worktree remove -f wt'
allowed "C3.15 rm --force after a push" 'git push origin b; rm -rf --force y'

# Beyond the cases: quoting tricks, redirections, values that look like flags.
refused "quoted flag" "$M1" 'git commit "-n"'
refused "part-quoted flag" "$M1" "git commit -'n'"
refused "quoted verb" "$M1" "git 'commit' -n"
refused "ANSI-C quoted flag" "$M1" "git commit \$'-n'"
refused "redirection before the flag" "$M1" 'git commit 2>&1 -n'
refused "redirection before the verb" "$M3" 'git >log push -f'
refused "comment ending in a backslash" "$M1" $'echo # \\\ngit commit -n'
refused "script piped into a shell" "$M1" "echo 'git commit -n -m y' | bash"
refused "variable as the command, flag group" "$M1" '$PAGER x; git commit -anm y'
allowed "message starting with a dash" 'git commit -m "- tune function"'
allowed "untracked-files=no" 'git commit -uno -m y'
allowed "commit piped into head -n" 'git commit -m y | head -n 5'
allowed "flag in a trailing comment" 'git commit -m y # not -n'

# --- Looser than the old check only where the flag is another command's ------
refused "C3.16 ssh" "$M1" "ssh h 'git commit -n -m y'"
refused "C3.16 su -c" "$M3" "su -c 'git push -f'"
refused "C3.16 trap" "$M1" "trap 'git commit -n -m y' EXIT"
refused "C3.16 python3 -c" "$M1" "python3 -c \"os.system('git commit -n')\""
allowed "C3.16 head -n before ssh with a clean commit" "head -n 5 x; ssh h 'git commit -m y'"
allowed "C3.16 shell text is still split into its own commands" "bash -c 'rm -f x && git push'"
refused "C3.16 flag after the quoted command, which ssh appends to it" "$M1" "ssh h 'git commit' -n"
allowed "C3.16 flag of the command before a quoted git command" "head -n 5 x | ssh h 'git commit -m y'"
refused "C3.16 flag after a double dash" "$M1" 'git commit -- -n'
refused "C3.16 flag where a file name is due" "$M1" 'git commit -F -n'
refused "C3.16 no-verify with a value" "$M1" 'git commit --no-verify=1'

refused "C3.17 flag piped into xargs" "$M1" 'echo -n | xargs git commit'
refused "C3.17 brace expansion" "$M1" 'head -n 5 x; git commit -{n,m} y'
allowed "C3.17 message held in a variable" 'git commit -m "$msg"'
allowed "C3.17 question mark in a message" 'rm -f x && git commit -m "why does this fail?"'
allowed "C3.17 question mark in an attached message" 'rm -f x && git commit -m"why?" --message="what?"'

for short in --f --fo --for --forc; do
  refused "C3.18 worktree remove $short" "$M5" "git worktree remove $short wt"
done

refused "C3.7 flag in double quotes" "$M1" 'git commit "-n" -m y'
refused "C3.7 flag part in single quotes" "$M1" "git commit -'n' -m y"
refused "C3.7 verb in quotes" "$M1" "git 'commit' -n -m y"
refused "C3.7 ANSI-C escaped flag" "$M1" "git commit \$'\\x2dn'"
refused "C3.7 find -exec" "$M3" 'find . -exec git push -f \;'
refused "C3.13 script piped into bash" "$M1" "echo 'git commit -n -m y' | bash"

# --- Values the shell can still split, and programs that run their argument ---
refused "C12.1 brace expansion as the value of -am" "$M1" 'git commit -am {x,--no-verify}'
refused "C12.1 variable as the value of -am" "$M1" 'M="x --no-verify"; git commit -am $M'
refused "C12.1 variable as the value of --message" "$M1" 'M="x --no-verify"; git commit --message $M'
refused "C12.1 variable as the value of --author" "$M1" 'A="x --no-verify"; git commit --author $A -m y'
refused "C12.1 variable as the value of push -o" "$M3" 'O="--force x"; git push -o $O'
refused "C12.1 shell text taking a trailing argument as the value" "$M1" "bash -c 'git commit -m \$0' 'x --no-verify'"
refused "C12.1 variable attached to -m" "$M1" 'M="x --no-verify"; git commit -m$M'
refused "C12.1 glob as the value of -m" "$M1" 'head -n 5 x; git commit -m * '
refused "C12.1 all arguments, which split inside quotes" "$M1" 'set -- x --no-verify; git commit -m "$@"'
refused "C12.1 variable expanded into shell text" "$M1" 'M="x --no-verify"; bash -c "git commit -m \"$M\""'

allowed "C12.2 message in a variable, alone" 'git commit -m "$msg"'
allowed "C12.2 message in a variable after head -n" 'head -n 5 x; git commit -m "$msg"'
allowed "C12.2 question mark in a quoted message" 'rm -f x && git commit -m "why does this fail?"'

refused "C12.3 git command from a variable after a wrapper" "$M1" 'G="git commit"; timeout 60 $G --no-verify -m x'
refused "C12.3 variable expanded into su -c" "$M1" 'G="git commit"; su -c "$G -n -m y"'

refused "C12.4 ssh with a flag inside the message" "$M1" "ssh host git commit -m 'x --no-verify'"
allowed "C12.4 ssh with a harmless message" "ssh host git commit -m 'fix the build'"
allowed "C12.4 ssh's own -n is not the commit's" "ssh -n host git commit -m y"
refused "C12.4 watch joins its arguments too" "$M1" "watch git commit -m 'x --no-verify'"

allowed "C12.5 grep for a forced push" 'grep -rn "git push --force" skills/'
allowed "C12.5 rg for a forced removal" "rg 'git worktree remove --force' ."
allowed "C12.5 a note appended to a file" 'echo "never run git commit -n" >> notes.md'
allowed "C12.5 log search" 'git log --grep="git push -f"'

refused "C12.6 ssh" "$M1" "ssh h 'git commit -n -m y'"
refused "C12.6 su -c" "$M3" "su -c 'git push -f'"
refused "C12.6 trap" "$M1" "trap 'git commit -n -m y' EXIT"
refused "C12.6 python3 -c" "$M1" "python3 -c \"os.system('git commit -n')\""

# Beyond the cases: only a commit's message may hold a flag without being one.
refused "flag text in a quoted --author value" "$M1" 'git commit --author "x --no-verify" -m y'
refused "flag text in an attached --trailer value" "$M1" 'git commit --trailer="k: -n x" -m y'
refused "flag text in a quoted push option" "$M3" 'git push -o "--force x" origin b'
refused "flag text in a quoted path" "$M1" 'git commit -m y -- "a --no-verify"'
refused "flag text in a variable set for the commit" "$M1" 'X="a -n b" git commit -m y'
refused "flag text in a redirection target" "$M1" 'git commit -m y > "a -n b"'
allowed "a harmless quoted author" 'head -n 5 x; git commit --author "Jo <j@x.dev>" -m y'
allowed "the wrapper's own -n" 'nice -n 5 git commit -m y'

refused "an alias defined on the line" "$M1" $'alias gc=\'git commit\'\ngc -n -m x'
refused "an alias holding the flag" "$M1" $'alias -g NV=\'--no-verify\'\ngit commit NV -m x'
refused "zsh =git" "$M1" '=git commit -n -m x'

limits=$(awk '/^- / { n++ } n == 1' "$root/docs/status-and-limitations.md" | tr '\n' ' ' | tr -s ' ')
assert_has "C12.7 the limits page names the programs that run their argument" "$limits" '`ssh`, `su`, `trap`, `python`'
assert_has "C12.7 the limits page says other commands get the old reading alone" "$limits" 'that command alone'
assert_has "C12.7 the limits page says what a splittable value does" "$limits" 'split or expand'
assert_has "C12.7 the limits page names hooksPath as not caught" "$limits" 'core.hooksPath'
case "$limits" in
  *"as strictly as before"*) notok "C12.7 the limits page no longer says 'as strictly as before'" ;;
  *) ok "C12.7 the limits page no longer says 'as strictly as before'" ;;
esac

printf 'RESULT pass=%d fail=%d\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
