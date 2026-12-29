#!/bin/bash
# facts hook, facts reopen and the local exclude entry.
set -u
unset CLAUDE_CODE_REMOTE SE_CODEX FACTS_DIR FACTS_TODAY GIT_DIR GIT_WORK_TREE \
  GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/.." && pwd)"
facts="$root/scripts/facts"

pass=0
fail=0

ok() { pass=$((pass + 1)); printf 'ok - %s\n' "$1"; }
notok() { fail=$((fail + 1)); printf 'not ok - %s\n' "$1"; }

assert_eq() { # desc actual expected
  if [ "$2" = "$3" ]; then ok "$1"; else notok "$1 (got: $2 | want: $3)"; fi
}

assert_contains() { # desc haystack needle
  case "$2" in
    *"$3"*) ok "$1" ;;
    *) notok "$1 (missing: $3 | in: $2)" ;;
  esac
}

tmpdir=$(mktemp -d)
tmpdir=$(cd "$tmpdir" && pwd -P)
trap 'chmod -R u+w "$tmpdir"; rm -rf "$tmpdir"' EXIT
export HOME="$tmpdir/home" XDG_CONFIG_HOME="$tmpdir/home"
mkdir -p "$HOME"

run() {
  local dir="$1"
  shift
  (cd "$dir" && "$facts" "$@") >"$tmpdir/out" 2>"$tmpdir/err"
  rc=$?
  out=$(cat "$tmpdir/out")
  err=$(cat "$tmpdir/err")
}

# feed <raw stdin> : run the hook from a folder that is not the repository
feed() {
  (cd "$tmpdir" && printf '%s' "$1" | "$facts" hook) >"$tmpdir/out" 2>"$tmpdir/err"
  rc=$?
  out=$(cat "$tmpdir/out")
  err=$(cat "$tmpdir/err")
}

# hook <cwd> <tool> <tool_input json> [session] [agent_type] [agent_id]
hook() {
  feed "$(python3 -c 'import json,sys
a = sys.argv[1:] + [""] * 6
d = {"cwd": a[0], "tool_name": a[1], "tool_input": json.loads(a[2]), "session_id": a[3] or "s1"}
if a[4]: d["agent_type"] = a[4]
if a[5]: d["agent_id"] = a[5]
print(json.dumps(d))' "$@")"
}

# obj <key> <value> : a one-key tool_input
obj() { python3 -c 'import json,sys; print(json.dumps({sys.argv[1]: sys.argv[2]}))' "$1" "$2"; }
# read_file <cwd> <path> [session] [agent_type] [agent_id]
read_file() { local d="$1" p="$2"; shift 2; hook "$d" Read "$(obj file_path "$p")" "$@"; }

jget() {
  python3 -c 'import json,sys
d=json.load(open(sys.argv[1], encoding="utf-8"))
print(eval(sys.argv[2]))' "$tmpdir/out" "$1" 2>&1
}
# the added context of the last run, or "" when there was no output
context() {
  [ -n "$out" ] || return 0
  jget 'd["hookSpecificOutput"]["additionalContext"] if d["hookSpecificOutput"]["hookEventName"] == "PreToolUse" else "wrong event"'
}
shown() { context | sed -n 's/^- \[[a-z]*\] \([a-z0-9-]*\):.*/\1/p' | tr '\n' ' ' | sed 's/ $//'; }
decision() {
  [ -n "$out" ] || { echo none; return; }
  jget '"%s %s %s" % (d["hookSpecificOutput"]["hookEventName"], d["hookSpecificOutput"]["permissionDecision"], bool(d["hookSpecificOutput"]["permissionDecisionReason"].strip()))'
}

newrepo() { # name [ignore-line] -> prints path
  local r="$tmpdir/$1"
  mkdir -p "$r/scripts" "$r/tests" "$r/docs/plan"
  git -C "$r" init -q -b main
  git -C "$r" config user.email test@example.com
  git -C "$r" config user.name Test
  printf '%s\n' "${2-.se/}" >"$r/.gitignore"
  printf 'se\n' >"$r/scripts/se"
  printf 'other\n' >"$r/scripts/other"
  printf 'keeps the backup\n' >"$r/tests/guard.sh"
  printf '## Step 1\n' >"$r/docs/plan/x.cases.md"
  git -C "$r" add -A
  git -C "$r" commit -q -m init
  printf '%s' "$r"
}

add() { # dir kind id about claim [more args]
  local d="$1" k="$2" i="$3" a="$4" c="$5"
  shift 5
  run "$d" add --kind "$k" --id "$i" --about "$a" --evidence "owner 2026-01-02" "$@" "$c"
}
confirmed() { add "$@"; run "$1" confirm "$3"; }

header='Project knowledge on record for scripts/se (confirmed by the owner). Each item is a claim with evidence: follow it, and if the code contradicts it, report the conflict instead of deciding which is right.'

# ---- C9.1 once per file
r=$(newrepo c1)
confirmed "$r" pitfall link-backup scripts/se "A backup entry can be a link."
confirmed "$r" behaviour keeps-backup scripts/se "The backup is kept." --guards tests/guard.sh --guards "scripts/se::se"
confirmed "$r" behaviour no-guard scripts/other "Other."
read_file "$r" "$r/scripts/se"
assert_eq "C9.1 the first Read exits 0" "$rc" 0
assert_eq "C9.1 the first Read returns the items as added context" "$(context)" "$header
- [behaviour] keeps-backup: The backup is kept. (guarded by tests/guard.sh, scripts/se::se)
- [pitfall] link-backup: A backup entry can be a link."
read_file "$r" "$r/scripts/se"
assert_eq "C9.1 a second Read returns nothing" "$rc $out" "0 "
hook "$r" Edit "$(obj file_path "$r/scripts/se")"
assert_eq "C9.1 an Edit after the Read returns nothing" "$out" ""
hook "$r" Edit "$(obj file_path "$r/scripts/other")"
assert_eq "C9.1 the first Edit of a file returns its items" "$(shown)" no-guard
hook "$r" Write "$(obj file_path "$r/scripts/other")" s-write
assert_eq "C9.1 the first Write of a file returns its items" "$(shown)" no-guard
hook "$r" Bash "$(obj command "cat scripts/se")" s1
assert_eq "C9.20 a Bash call naming a file already shown on Read returns nothing" "$rc $out" "0 "

# ---- C9.2 per agent and per session
read_file "$r" scripts/se s1 se:builder a1
assert_eq "C9.2 another agent in the same session is shown the items" "$(shown)" "keeps-backup link-backup"
read_file "$r" scripts/se s1 se:builder a1
assert_eq "C9.2 that agent is shown them once" "$out" ""
read_file "$r" scripts/se s1 se:builder a2
assert_eq "C9.2 a second agent of the same type is shown them" "$(shown)" "keeps-backup link-backup"
read_file "$r" scripts/se s2
assert_eq "C9.2 a new session is shown the items" "$(shown)" "keeps-backup link-backup"
read_file "$r" scripts/se s2
assert_eq "C9.2 the new session is shown them once" "$out" ""
run "$r" list --json
assert_eq "C9.2 the seen-state is not read as an item by list" \
  "$(jget '",".join(i["id"] for i in d["items"])')$err" "keeps-backup,link-backup,no-guard"
run "$r" check
assert_eq "C9.2 the seen-state does not disturb check" "$rc $err" "0 "

# ---- C9.3 nothing to say
read_file "$r" tests/guard.sh s3
assert_eq "C9.3 a file with no items returns nothing" "$rc $out$err" "0 "
read_file "$r" /etc/hosts s3
assert_eq "C9.3 a file outside the repository returns nothing" "$rc $out" "0 "
e=$(newrepo c3)
read_file "$e" scripts/se
assert_eq "C9.3 a missing store returns nothing" "$rc $out$err" "0 "
assert_eq "C9.3 a missing store is not created" "$([ -e "$e/.se" ] && echo there)" ""
mkdir -p "$tmpdir/nogit"
export GIT_CEILING_DIRECTORIES="$tmpdir"
read_file "$tmpdir/nogit" x
assert_eq "C9.3 outside a git repository the hook returns nothing and exits 0" "$rc $out" "0 "
unset GIT_CEILING_DIRECTORIES

# ---- C9.4 only confirmed
r=$(newrepo c4)
add "$r" pitfall cand scripts/se "Candidate."
confirmed "$r" pitfall shut scripts/se "Closed."
run "$r" close shut --why old
read_file "$r" scripts/se
assert_eq "C9.4 candidates and closed items are never shown" "$rc $out" "0 "
confirmed "$r" pitfall live scripts/se "Live."
read_file "$r" scripts/se s2
assert_eq "C9.4 only the confirmed item is shown" "$(shown)" live

# ---- C9.5 bad input
for bad in 'not json' '' '[1]' '"x"' '{}' '{"tool_name": "Read"}' \
  '{"tool_name": "Read", "tool_input": {}}' '{"tool_name": "Read", "tool_input": "x"}' \
  '{"tool_name": "Read", "tool_input": {"file_path": 5}}' \
  '{"tool_name": "Read", "tool_input": {"file_path": ""}, "agent_type": 7}'; do
  feed "$bad"
  assert_eq "C9.5 input '$bad' exits 0 with no output" "$rc $out" "0 "
done
feed 'not json'
assert_eq "C9.5 the problem is one line on stderr" "$(printf '%s\n' "$err" | wc -l | tr -d ' ')" 1
assert_contains "C9.5 the line says what was wrong" "$err" "not JSON"
feed "{\"tool_name\": \"Read\", \"tool_input\": {\"file_path\": \"$r/scripts/se\"}, \"cwd\": \"/no/such/dir\", \"session_id\": \"s\"}"
assert_eq "C9.5 a cwd that does not exist exits 0" "$rc" 0

# ---- C9.6 broken store file
r=$(newrepo c6)
confirmed "$r" pitfall healthy scripts/se "Healthy."
printf 'nonsense\n' >"$r/.se/knowledge/bad-one.md"
read_file "$r" scripts/se
assert_eq "C9.6 a broken store file exits 0" "$rc" 0
assert_eq "C9.6 the healthy items are still shown" "$(shown)" healthy
assert_contains "C9.6 the broken file is named on stderr" "$err" "bad-one.md"

# ---- C9.7, C9.8, C9.9, C9.17 reviewers
r=$(newrepo c7)
confirmed "$r" pitfall live scripts/se "Live."
store="$r/.se/knowledge"
for who in staff-reviewer inquisitor se:staff-reviewer se:inquisitor a:b:inquisitor; do
  for tool in Read Edit Write; do
    hook "$r" $tool "$(obj file_path scripts/se)" "s-$who-$tool" "$who" r1
    assert_eq "C9.7 $who is shown nothing on $tool" "$rc $out" "0 "
  done
done
read_file "$r" scripts/se s-check se:builder b1
assert_eq "C9.7 a builder is still shown the items" "$(shown)" live

denied="PreToolUse deny True"
ln -s ../.se/knowledge/live.md "$r/tests/sneaky"
ln -s ../docs/plan/x.cases.md "$r/tests/sneaky-cases"
# aimed <label> <tool> <tool_input>
aimed() {
  local who
  for who in se:staff-reviewer inquisitor; do
    hook "$r" "$2" "$3" s1 "$who" r1
    assert_eq "C9.8 $who is denied $1" "$rc $(decision)" "0 $denied"
  done
  hook "$r" "$2" "$3"
  assert_eq "C9.8 the main session is not denied $1" "$(decision | grep -c deny)" 0
  hook "$r" "$2" "$3" s1 se:builder b1
  assert_eq "C9.8 a builder is not denied $1" "$(decision | grep -c deny)" 0
}
aimed "Read of an item" Read "$(obj file_path "$store/live.md")"
aimed "Read of an item by relative path" Read "$(obj file_path ./.se/knowledge/live.md)"
aimed "Read of an item through a link" Read "$(obj file_path tests/sneaky)"
aimed "Read of a cases file" Read "$(obj file_path "$r/docs/plan/x.cases.md")"
aimed "Read of a cases file through a link" Read "$(obj file_path tests/sneaky-cases)"
aimed "Edit of an item" Edit "$(obj file_path "$store/live.md")"
aimed "Write in the store" Write "$(obj file_path "$store/new.md")"
aimed "Grep of the store path" Grep '{"pattern": "x", "path": ".se/knowledge"}'
aimed "Grep with a cases glob" Grep '{"pattern": "x", "glob": "*.cases.md"}'
aimed "Grep of a cases file" Grep '{"pattern": "x", "path": "docs/plan/x.cases.md"}'
aimed "Glob for the store" Glob '{"pattern": ".se/knowledge/*.md"}'
aimed "Glob for cases files" Glob '{"pattern": "**/*.cases.md"}'
aimed "Glob split over path and pattern" Glob '{"path": ".se", "pattern": "knowledge/*"}'
for call in 'Read {"file_path":"scripts/se"}' 'Grep {"pattern":"x","path":"scripts"}' 'Glob {"pattern":"**/*.md"}'; do
  hook "$r" "${call%% *}" "${call#* }" s9 se:staff-reviewer r9
  assert_eq "C9.8 a reviewer's unrelated ${call%% *} gets no output" "$rc $out" "0 "
done
export GIT_CEILING_DIRECTORIES="$tmpdir"
hook "$tmpdir/nogit" Read "$(obj file_path a.cases.md)" s1 inquisitor r1
assert_eq "C9.8 a cases file is denied even outside a repository" "$(decision)" "$denied"
unset GIT_CEILING_DIRECTORIES

for cmd in "cat .se/knowledge/live.md" "ls $store" "head docs/plan/x.cases.md" "grep -r x . --include=*.cases.md"; do
  hook "$r" Bash "$(obj command "$cmd")" s1 se:inquisitor r1
  assert_eq "C9.9 a reviewer is denied: ${cmd%% *}" "$rc $(decision)" "0 $denied"
  hook "$r" Bash "$(obj command "$cmd")"
  assert_eq "C9.9 the main session may run: ${cmd%% *}" "$rc $out" "0 "
done
hook "$r" Bash "$(obj command "git diff main...HEAD")" s1 se:staff-reviewer r1
assert_eq "C9.9 an unrelated command is not denied" "$rc $out" "0 "

for cmd in "git diff main...HEAD -- . ':(exclude)*.cases.md'" \
  'git diff main...HEAD -- . ":(exclude)*.cases.md"' \
  "git diff main...HEAD -- . ':!*.cases.md' ':^.se/knowledge'" \
  "git diff main...HEAD -- . :!*.cases.md"; do
  hook "$r" Bash "$(obj command "$cmd")" s1 se:staff-reviewer r1
  assert_eq "C9.17 an exclude pathspec is let through: $cmd" "$rc $out" "0 "
done
for cmd in "cat docs/plan/x.cases.md" \
  "git diff main...HEAD -- docs/plan/x.cases.md ':(exclude)*.cases.md'" \
  "cat .se/knowledge/live.md ':!x'"; do
  hook "$r" Bash "$(obj command "$cmd")" s1 se:staff-reviewer r1
  assert_eq "C9.17 naming a cases file outside an exclude is still denied: $cmd" "$rc $(decision)" "0 $denied"
done

# ---- C9.10 the cap
r=$(newrepo c10)
claim=$(python3 -c 'print("word " * 30 + "end")')
n=10
while [ $n -lt 40 ]; do
  confirmed "$r" pitfall "item-$n" scripts/se "$claim"
  n=$((n + 1))
done
read_file "$r" scripts/se
assert_eq "C9.10 the added context is at most 2,000 characters" "$(jget 'len(d["hookSpecificOutput"]["additionalContext"]) <= 2000')" True
count=$(shown | wc -w | tr -d ' ')
assert_eq "C9.10 as many items as fit are shown" "$([ "$count" -ge 8 ] && [ "$count" -lt 30 ] && echo yes)" yes
last=$(context | tail -1)
assert_contains "C9.10 the last line says how many items were left out" "$last" "$((30 - count)) more"
assert_contains "C9.10 the last line says how to see them" "$last" "run: facts about scripts/se"
confirmed "$r" pitfall huge scripts/other "$(python3 -c 'print("y" * 5000)')"
read_file "$r" scripts/other
assert_eq "C9.10 one item too big for the cap is left out and counted" \
  "$(jget 'len(d["hookSpecificOutput"]["additionalContext"]) <= 2000') $(context | tail -1 | grep -c '1 more')" "True 1"

# ---- C9.11 one file, several spellings
r=$(newrepo c11)
confirmed "$r" pitfall live scripts/se "Live."
ln -s ../scripts/se "$r/tests/link"
ln -s "$r" "$tmpdir/c11-link"
n=0
for p in scripts/se ./scripts/se "$r/scripts/se" tests/link "$tmpdir/c11-link/scripts/se" tests/../scripts/se; do
  n=$((n + 1))
  read_file "$r" "$p" "s$n"
  assert_eq "C9.11 spelling $n resolves to scripts/se" "$(context | head -1)" "$header"
  read_file "$r" scripts/se "s$n"
  assert_eq "C9.11 spelling $n counts as the same file" "$out" ""
done
read_file "$r/scripts" se s-sub
assert_eq "C9.11 a path relative to a sub-folder cwd resolves" "$(shown)" live
read_file "$tmpdir/c11-link" scripts/se s-linkcwd
assert_eq "C9.11 a cwd through a link resolves" "$(shown)" live
confirmed "$r" pitfall on-link tests/link "About the link itself."
read_file "$r" tests/link s-both
assert_eq "C9.11 a link also brings up items about its own path" "$(shown)" "live on-link"

# ---- C9.12 worktree
r=$(newrepo c12)
w="$tmpdir/c12-wt"
git -C "$r" worktree add -q -b side "$w"
confirmed "$r" pitfall live scripts/se "Live."
confirmed "$r" pitfall new-ones 'scripts/*' "Scripts."
read_file "$w" "$w/scripts/se"
assert_eq "C9.12 from a worktree the main store is read, paths relative to the worktree" \
  "$(context | head -1)" "$header"
assert_eq "C9.12 both items match" "$(shown)" "live new-ones"
hook "$w" Write "$(obj file_path "$w/scripts/brand-new")"
assert_eq "C9.12 a file only now being written in the worktree matches a glob" "$(shown)" new-ones
assert_eq "C9.12 the seen-state is kept in the main checkout" \
  "$([ -d "$r/.se/knowledge/.seen" ] && [ ! -e "$w/.se" ] && echo yes)" yes

# ---- C9.13 the local exclude file
count_line() { grep -c '^\.se/$' "$1" 2>/dev/null; }
r=$(newrepo c13 'scratchpad/')
add "$r" pitfall one scripts/se "One."
assert_eq "C9.13 creating the store adds .se/ to the local exclude file" "$(count_line "$r/.git/info/exclude")" 1
assert_eq "C9.13 the store is now ignored" "$(git -C "$r" status --porcelain)" ""
rm -rf "$r/.se"
add "$r" pitfall two scripts/se "Two."
assert_eq "C9.13 it is never added twice" "$(count_line "$r/.git/info/exclude")" 1
r=$(newrepo c13b '.se/')
add "$r" pitfall one scripts/se "One."
assert_eq "C9.13 nothing is added when .gitignore already ignores it" "$rc $(count_line "$r/.git/info/exclude")" "0 0"
r=$(newrepo c13c 'scratchpad/')
rm -rf "$r/.git/info"
w="$tmpdir/c13c-wt"
git -C "$r" worktree add -q -b side "$w"
add "$w" pitfall one scripts/se "One."
assert_eq "C9.13 from a worktree the main checkout's exclude file is made and written" \
  "$rc $(count_line "$r/.git/info/exclude")" "0 1"
r=$(newrepo c13d 'scratchpad/')
printf 'no newline' >"$r/.git/info/exclude"
add "$r" pitfall one scripts/se "One."
assert_eq "C9.13 the line is added on its own line" "$(cat "$r/.git/info/exclude")" "no newline
.se/"
r=$(newrepo c13e 'scratchpad/')
export FACTS_DIR="$tmpdir/elsewhere"
add "$r" pitfall one scripts/se "One."
assert_eq "C9.13 nothing is added when FACTS_DIR is set" "$rc $(count_line "$r/.git/info/exclude")" "0 0"
unset FACTS_DIR

# ---- C9.14 reopen
r=$(newrepo c14)
export FACTS_TODAY=2026-03-04
confirmed "$r" behaviour kept scripts/se "Kept."
run "$r" reopen kept --why "not closed"
assert_eq "C9.14 reopen refuses a confirmed item" "$rc" 2
assert_contains "C9.14 that refusal says it is not closed" "$err" "is not closed"
add "$r" pitfall cand scripts/se "Candidate."
run "$r" reopen cand --why x
assert_eq "C9.14 reopen refuses a candidate" "$rc" 2
run "$r" reopen nobody --why x
assert_eq "C9.14 reopen refuses an unknown id" "$rc" 2
export FACTS_TODAY=2026-04-01
run "$r" close kept --why "removal made sense, see a:1" --by peer --replaced-by cand
run "$r" reopen kept
assert_eq "C9.14 reopen needs a reason" "$rc" 2
run "$r" reopen kept --why " "
assert_eq "C9.14 reopen refuses a blank reason" "$rc" 2
export FACTS_TODAY=2026-05-02
run "$r" reopen kept --why "owner overrules"
assert_eq "C9.14 reopen exits 0" "$rc" 0
run "$r" list --status confirmed --json
assert_eq "C9.14 the item is confirmed again with until cleared" \
  "$(jget '[[i[k] for k in ("id","status","since","until","closed_why","closed_by","replaced_by")] for i in d["items"]]')" \
  "[['kept', 'confirmed', '2026-03-04', '', '', '', '']]"
first="closed 2026-04-01 by peer: removal made sense, see a:1 (replaced by cand); reopened 2026-05-02: owner overrules"
assert_eq "C9.14 history keeps the earlier closing" "$(jget 'd["items"][0]["history"]')" "['$first']"
export FACTS_TODAY=2026-06-01
run "$r" close kept --why again
export FACTS_TODAY=2026-06-02
run "$r" reopen kept --why "back, again"
run "$r" list --status confirmed --json
assert_eq "C9.14 a second reopen appends to history" "$(jget 'd["items"][0]["history"]')" \
  "['$first', 'closed 2026-06-01 by owner: again; reopened 2026-06-02: back, again']"
run "$r" list --status candidate --json
assert_eq "C9.14 an item never reopened has an empty history" "$(jget 'd["items"][0]["history"]')" "[]"
unset FACTS_TODAY

# ---- C9.15 pruning, and a seen-state that cannot be written
r=$(newrepo c15)
confirmed "$r" pitfall live scripts/se "Live."
seen="$r/.se/knowledge/.seen"
mkdir -p "$seen"
: >"$seen/00000000000000000000000000000001"
: >"$seen/00000000000000000000000000000002"
touch -t 200001010000 "$seen/00000000000000000000000000000001"
read_file "$r" tests/guard.sh
assert_eq "C9.15 seen-state older than seven days is pruned" "$([ -e "$seen/00000000000000000000000000000001" ] && echo there)" ""
assert_eq "C9.15 newer seen-state is kept" "$([ -e "$seen/00000000000000000000000000000002" ] && echo there)" there
: >"$seen/00000000000000000000000000000008"
: >"$seen/00000000000000000000000000000006"
touch -t 202603121200 "$seen/00000000000000000000000000000008"
touch -t 202603141200 "$seen/00000000000000000000000000000006"
export FACTS_TODAY=2026-03-20
read_file "$r" tests/guard.sh
unset FACTS_TODAY
assert_eq "C9.15 FACTS_TODAY decides the age" \
  "$([ -e "$seen/00000000000000000000000000000008" ] && echo eight)$([ -e "$seen/00000000000000000000000000000006" ] && echo six)" six
rm -rf "$seen"
mkdir "$seen"
chmod 555 "$seen"
read_file "$r" scripts/se
assert_eq "C9.15 an unwritable seen-state folder exits 0 and still delivers" "$rc $(shown)" "0 live"
chmod 755 "$seen"
rm -rf "$seen"
printf 'a file\n' >"$seen"
read_file "$r" scripts/se
assert_eq "C9.15 a seen-state that is not a folder exits 0 and still delivers" "$rc $(shown)" "0 live"
rm "$seen"
read_file "$r" scripts/se s-bytes
for f in "$seen"/*; do printf '\377\376 junk\n' >"$f"; done
read_file "$r" scripts/se s-bytes
assert_eq "C9.15 a seen-state that cannot be read exits 0 and still delivers" "$rc $(shown)" "0 live"

# ---- C9.18 replace a behaviour's guards
r=$(newrepo c18)
export FACTS_TODAY=2026-03-04
confirmed "$r" behaviour kept scripts/se "Kept." --guards tests/guard.sh --guards "scripts/se::se"
printf 'still keeps, a [1]\n' >"$r/tests/new, guard.sh"
export FACTS_TODAY=2026-05-02
run "$r" guard kept --guards "./tests/new, guard.sh::keeps, a [1]" --guards scripts/other --why "another test covers it" --by peer
assert_eq "C9.18 guard exits 0" "$rc" 0
run "$r" list --json
assert_eq "C9.18 guard replaces the guards, one per flag" \
  "$(jget '(d["items"][0]["guards"], d["items"][0]["status"])')" \
  "(['tests/new, guard.sh::keeps, a [1]', 'scripts/other'], 'confirmed')"
first='guards changed 2026-05-02 by peer, were ["tests/guard.sh", "scripts/se::se"]: another test covers it'
assert_eq "C9.18 the old guards, who and why go to history" "$(jget 'd["items"][0]["history"]')" "['$first']"
run "$r" guard kept --guards tests/guard.sh --why back
run "$r" list --json
assert_eq "C9.18 a second change appends, by the owner when not said" \
  "$(jget 'd["items"][0]["history"][1]')" \
  'guards changed 2026-05-02 by owner, were ["tests/new, guard.sh::keeps, a [1]", "scripts/other"]: back'
before=$(cat "$r/.se/knowledge/kept.md")
for bad in tests/absent.sh "tests/guard.sh::no such text" "tests/guard.sh::" tests ""; do
  run "$r" guard kept --guards scripts/se --guards "$bad" --why x
  assert_eq "C9.18 guard refuses '$bad'" "$rc" 2
done
run "$r" guard kept --why x
assert_eq "C9.18 guard needs at least one entry" "$rc" 2
run "$r" guard kept --guards scripts/se
assert_eq "C9.18 guard needs a reason" "$rc" 2
run "$r" guard kept --guards scripts/se --why "  "
assert_eq "C9.18 guard refuses a blank reason" "$rc" 2
assert_eq "C9.18 a refused guard changes nothing" "$(cat "$r/.se/knowledge/kept.md")" "$before"
confirmed "$r" pitfall trap scripts/se "Pitfall."
add "$r" behaviour cand scripts/se "Candidate."
confirmed "$r" behaviour shut scripts/se "Closed."
run "$r" close shut --why old
for id in trap cand shut nobody; do
  run "$r" guard "$id" --guards scripts/se --why x
  assert_eq "C9.18 guard refuses $id" "$rc $(printf '%s' "$err" | grep -c "$id")" "2 1"
done
run "$tmpdir" --help
assert_contains "C9.18 the usage names the verb" "$out" "facts guard <id>"
unset FACTS_TODAY

# ---- C9.19 the checkout is the file's own, not the cwd's
r=$(newrepo c19)
w="$r/.claude/worktrees/x"
git -C "$r" worktree add -q -b side "$w"
confirmed "$r" pitfall live scripts/se "Live."
confirmed "$r" pitfall fresh 'new/**' "Fresh."
read_file "$r" "$w/scripts/se" s1
assert_eq "C9.19 cwd in main, file in a nested worktree: shown for scripts/se" "$(context | head -1)" "$header"
read_file "$r" .claude/worktrees/x/scripts/se s2
assert_eq "C9.19 the same file by a relative path" "$(shown)" live
read_file "$w" "$r/scripts/se" s3
assert_eq "C9.19 cwd in a worktree, a main-checkout file by absolute path" "$(context | head -1)" "$header"
hook "$r" Write "$(obj file_path "$w/new/deep/file.ts")" s4
assert_eq "C9.19 a file in folders not made yet is placed by the nearest one there is" "$(shown)" fresh
mkdir -p "$tmpdir/nogit19"
export GIT_CEILING_DIRECTORIES="$tmpdir"
read_file "$r" "$tmpdir/nogit19/scripts/se" s5
assert_eq "C9.19 a file in no git repository returns nothing" "$rc $out" "0 "
read_file "$tmpdir/nogit19" "$r/scripts/se" s6
assert_eq "C9.19 a cwd in no repository still finds the file's checkout" "$(shown)" live
unset GIT_CEILING_DIRECTORIES
o=$(newrepo c19-other)
read_file "$r" "$o/scripts/se" s7
assert_eq "C9.19 a file in another repository gets nothing from this store" "$rc $out" "0 "

# ---- C12.4 searches rooted at the .se folder
r=$(newrepo c124)
confirmed "$r" pitfall live scripts/se "Live."
blind() { # label tool tool_input
  local who
  for who in se:staff-reviewer inquisitor; do
    hook "$r" "$2" "$3" s1 "$who" r1
    assert_eq "C12.4 $who is denied $1" "$rc $(decision)" "0 $denied"
  done
  hook "$r" "$2" "$3"
  assert_eq "C12.4 the main session is not denied $1" "$(decision | grep -c deny)" 0
}
ln -s ../.se "$r/tests/to-se"
blind "Grep with path .se" Grep '{"pattern": "x", "path": ".se"}'
blind "Grep with the absolute .se path" Grep "{\"pattern\": \"x\", \"path\": \"$r/.se\"}"
blind "Grep inside .se" Grep '{"pattern": "x", "path": "./.se/other"}'
blind "Grep through a link to .se" Grep '{"pattern": "x", "path": "tests/to-se"}'
blind "Grep with a .se/ glob" Grep '{"pattern": "x", "glob": ".se/**"}'
blind "Glob with path .se" Glob '{"pattern": "*", "path": ".se"}'
blind "Glob with a .se/ pattern" Glob '{"pattern": ".se/**/*.md"}'
for cmd in "rg . .se" "ls .se" "grep -r x ./.se" "ls $r/.se/" "cd .se && ls" "ls .se; true" "cat .se/*/*"; do
  blind "Bash: ${cmd%"$r"*}" Bash "$(obj command "$cmd")"
done
for cmd in "ls .secrets" "cat x.se" "ls scripts/se"; do
  hook "$r" Bash "$(obj command "$cmd")" s1 se:inquisitor r1
  assert_eq "C12.4 a reviewer may run: $cmd" "$rc $out" "0 "
done

# ---- C12.7 more exclude spellings
for cmd in "git diff main -- . ':(exclude,glob)**/*.cases.md'" \
  "git diff main -- . ':(top,exclude)docs/plan/x.cases.md'" \
  "grep -r x . --exclude=*.cases.md" \
  "grep -r x . --exclude='*.cases.md'" \
  "git diff main -- . ':(exclude)docs/my plan/x.cases.md'" \
  'git diff main -- . ":!docs/my plan/x.cases.md"'; do
  hook "$r" Bash "$(obj command "$cmd")" s1 se:staff-reviewer r1
  assert_eq "C12.7 an exclude spelling is let through: $cmd" "$rc $out" "0 "
done
for cmd in "git diff main -- ':(glob)**/*.cases.md'" \
  "grep -r x . --include=*.cases.md" \
  "cat 'docs/plan/x.cases.md" \
  "bash -c 'cat docs/plan/x.cases.md'"; do
  hook "$r" Bash "$(obj command "$cmd")" s1 se:staff-reviewer r1
  assert_eq "C12.7 a command that is not an exclude is still denied: $cmd" "$rc $(decision)" "0 $denied"
done
hook "$r" Bash "$(obj command "cat docs/plan/x.cases.md")" s1 se:staff-reviewer r1
assert_contains "C12.7 the refusal names the accepted form" \
  "$(jget 'd["hookSpecificOutput"]["permissionDecisionReason"]')" "-- . ':(exclude)*.cases.md'"

# ---- C12.21 more ways to leave the cases files out
for cmd in "rg -n foo -g '!*.cases.md'" \
  "rg foo --glob='!*.cases.md'" \
  "rg foo --iglob '!*.cases.md'" \
  "grep -rn foo . --exclude '*.cases.md'" \
  "find . -name '*.md' -not -name '*.cases.md'" \
  "find . ! -name '*.cases.md'" \
  "find . -not -path '*/x.cases.md'" \
  "find . ! -path '*/x.cases.md'" \
  "fd -E '*.cases.md'"; do
  for who in se:staff-reviewer inquisitor; do
    hook "$r" Bash "$(obj command "$cmd")" s1 "$who" r1
    assert_eq "C12.21 $who may leave cases files out: $cmd" "$rc $out" "0 "
  done
done
hook "$r" Grep '{"pattern": "x", "glob": "!*.cases.md"}' s1 se:staff-reviewer r1
assert_eq "C12.21 a Grep with an excluding glob is let through" "$rc $out" "0 "
for cmd in "cat docs/plan/x.cases.md" \
  "rg foo docs/plan/x.cases.md -g '!*.cases.md'" \
  "rg foo -g '*.cases.md'" \
  "rg foo --glob='*.cases.md'" \
  "find . -name '*.cases.md'" \
  "cat -E docs/plan/x.cases.md" \
  "grep -rn foo . --exclude '*.md' docs/plan/x.cases.md"; do
  hook "$r" Bash "$(obj command "$cmd")" s1 se:staff-reviewer r1
  assert_eq "C12.21 naming a cases file elsewhere is still denied: $cmd" "$rc $(decision)" "0 $denied"
done
hook "$r" Grep '{"pattern": "x", "glob": "!a.md,*.cases.md"}' s1 se:staff-reviewer r1
assert_eq "C12.21 a Grep glob that also includes cases files is denied" "$rc $(decision)" "0 $denied"

# ---- C12.20 the hook stays silent and exits 0 on an unexpected error
boom="$tmpdir/boom"
mkdir -p "$boom"
printf 'raise RuntimeError("boom")\n' >"$boom/subprocess.py"
PYTHONPATH="$boom" read_file "$r" scripts/se s-boom
assert_eq "C12.20 the hook still exits 0 with no output" "$rc $out" "0 "

# ---- C9.20 a Bash call that names a file
r=$(newrepo c920)
confirmed "$r" pitfall live scripts/se "Live."
confirmed "$r" pitfall second scripts/other "Second."
confirmed "$r" pitfall fresh 'docs/new*' "Fresh."
# bash_call <command> [session] [agent_type] [agent_id]
bash_call() { local c="$1"; shift; hook "$r" Bash "$(obj command "$c")" "$@"; }
read_file "$r" scripts/se s-read
asread=$(context)
bash_call 'echo "hello" >> scripts/se' s-b
assert_eq "C9.20 an append to a file shows its items, as a Read would" "$rc $(context)" "0 $asread"
assert_eq "C9.20 the text is the Read text" "$(context)" "$header
- [pitfall] live: Live."
bash_call 'cat scripts/se' s-b
assert_eq "C9.20 a second Bash call returns nothing" "$rc $out" "0 "
read_file "$r" scripts/se s-b
assert_eq "C9.20 a Read after the Bash call returns nothing" "$out" ""
n=0
for c in 'cat scripts/se' 'cat <scripts/se' 'sort scripts/se>/dev/null' 'ls 2>scripts/se' 'echo x>>scripts/se' \
  'cat scripts/se; ls' 'wc -l "scripts/se"' "echo \"it's\" ; cat scripts/se '" "cat $r/scripts/se"; do
  n=$((n + 1))
  bash_call "$c" "s-form$n"
  assert_eq "C9.20 the file is found in: $c" "$(shown)" live
done
bash_call 'echo x > docs/newfile' s-new
assert_eq "C9.20 a redirect target not there yet counts" "$(shown)" fresh
bash_call 'echo x >>docs/newer' s-new2
assert_eq "C9.20 an appended target not there yet counts" "$(shown)" fresh
bash_call 'cat docs/newfile' s-new3
assert_eq "C9.20 a missing file that is no target does not count" "$rc $out" "0 "
bash_call 'cat scripts/s* scripts/s? scripts/s[e]' s-glob
assert_eq "C9.20 words with glob characters are skipped" "$rc $out" "0 "
bash_call "$(python3 -c 'print("echo " + "w " * 39 + "scripts/se")')" s-far
assert_eq "C9.20 no more than 40 words are looked at" "$rc $out" "0 "
bash_call "$(python3 -c 'print("echo " + "w " * 38 + "scripts/se")')" s-near
assert_eq "C9.20 the 40th word is looked at" "$(shown)" live
bash_call 'diff scripts/se scripts/other ./scripts/se' s-two
assert_eq "C9.20 several files show the items of each once" "$(shown)" "live second"
read_file "$r" scripts/other s-two
assert_eq "C9.20 each of them is then recorded as shown" "$out" ""
read_file "$r" scripts/se s-part
bash_call 'diff scripts/se scripts/other' s-part
assert_eq "C9.20 only the file not yet shown is shown" "$(shown)" second
bash_call 'cat scripts/se' s-ag se:builder a1
assert_eq "C9.20 a builder is shown the items" "$(shown)" live
bash_call 'cat scripts/se' s-ag se:builder a2
assert_eq "C9.20 the record is per agent" "$(shown)" live
for who in se:staff-reviewer inquisitor; do
  bash_call 'cat scripts/se' "s-$who" "$who" r1
  assert_eq "C9.20 $who is shown nothing on Bash" "$rc $out" "0 "
done
claim=$(python3 -c 'print("word " * 30 + "end")')
n=10
while [ $n -lt 25 ]; do
  confirmed "$r" pitfall "item-$n" scripts/se "$claim"
  confirmed "$r" pitfall "more-$n" tests/guard.sh "$claim"
  n=$((n + 1))
done
bash_call 'cat scripts/se tests/guard.sh' s-cap
assert_eq "C9.20 several files stay within one 2,000 character cap" \
  "$(jget 'len(d["hookSpecificOutput"]["additionalContext"]) <= 2000')" True
read_file "$r" tests/guard.sh s-cap
assert_contains "C9.20 a file the cap left no room for is shown later" "$(context)" "more-10"

stub="$tmpdir/stub"
mkdir -p "$stub"
printf '#!/bin/sh\necho called >>"%s/called"\nexit 1\n' "$stub" >"$stub/git"
chmod +x "$stub/git"
for c in ls 'git status' 'npm test' 'echo "hello" world' 'cat scripts/*' 'ls scripts 2>/dev/null' 'echo x > no/such/folder'; do
  PATH="$stub:$PATH" bash_call "$c" s-quiet
  assert_eq "C9.20 no file word, no output: $c" "$rc $out$err" "0 "
done
assert_eq "C9.20 no file word means no git call" "$([ -e "$stub/called" ] && echo called)" ""
PATH="$stub:$PATH" bash_call 'cat scripts/se' s-stub
assert_eq "C9.20 the stub git is the one the hook would call" "$([ -e "$stub/called" ] && echo called)" called
boom="$tmpdir/nosub"
mkdir -p "$boom"
printf 'raise RuntimeError("subprocess imported")\n' >"$boom/subprocess.py"
PYTHONPATH="$boom" bash_call 'git status' s-quiet
assert_eq "C9.20 no file word means no subprocess" "$rc $out$err" "0 "

# ---- C12.26 the reviewer deny rule, command by command
r=$(newrepo c1226)
for cmd in "fd . ; cat -E docs/plan/x.cases.md" "fd . && cat -E docs/plan/x.cases.md" \
  "fd . || cat -E docs/plan/x.cases.md" "fd . | cat -E docs/plan/x.cases.md" "fd .
cat -E docs/plan/x.cases.md" "fd .;cat -E docs/plan/x.cases.md" \
  "find . -name '*.cases.md' -print" "find . -path ./.se -print" "find . -path ./.se -prune -print" \
  "rg foo -g'*.cases.md'" "grep -rn foo .se"; do
  hook "$r" Bash "$(obj command "$cmd")" s1 se:staff-reviewer r1
  assert_eq "C12.26 a reviewer is denied: $cmd" "$rc $(decision)" "0 PreToolUse deny True"
done
for cmd in "fd -E '*.cases.md' foo" "git status && fdfind -E .se/knowledge foo" \
  "rg foo -g'!*.cases.md'" "find . -type f -not -iname '*.cases.md'" \
  "find . -path ./.se -prune -o -type f -print" "grep -rn foo . --exclude-dir .se" \
  "grep -rn foo . --exclude-dir=.se"; do
  hook "$r" Bash "$(obj command "$cmd")" s1 se:staff-reviewer r1
  assert_eq "C12.26 a reviewer may leave files out: $cmd" "$rc $out" "0 "
done

# ---- C9.21 the seen-state and the store are never followed through a link
r=$(newrepo c21)
confirmed "$r" pitfall live scripts/se "Live."
victim=$(mktemp -d)
: >"$victim/old-notes.txt"
: >"$victim/0000000000000000000000000000000a"
touch -t 200001010000 "$victim/old-notes.txt" "$victim/0000000000000000000000000000000a"
ln -s "$victim" "$r/.se/knowledge/.seen"
read_file "$r" scripts/se s-link
assert_eq "C9.21 a seen-state that is a link exits 0 and still delivers" "$rc $(shown)" "0 live"
assert_eq "C9.21 nothing is pruned or written through a linked seen-state" \
  "$(ls "$victim" | tr '\n' ' ')" "0000000000000000000000000000000a old-notes.txt "
rm "$r/.se/knowledge/.seen"
seen="$r/.se/knowledge/.seen"
mkdir "$seen"
: >"$seen/keep-me.txt"
touch -t 200001010000 "$seen/keep-me.txt"
ln -s "$victim/old-notes.txt" "$seen/0000000000000000000000000000000b"
read_file "$r" tests/guard.sh s-link2
assert_eq "C9.21 only files the hook made are pruned: another name stays" "$([ -e "$seen/keep-me.txt" ] && echo there)" there
assert_eq "C9.21 a link in the seen-state is never followed" "$([ -e "$victim/old-notes.txt" ] && echo there)" there
r=$(newrepo c21b)
confirmed "$r" pitfall live scripts/se "Live."
mv "$r/.se" "$victim/se-outside"
ln -s "$victim/se-outside" "$r/.se"
read_file "$r" scripts/se s-link3
assert_eq "C9.21 a store reached through a link out of the checkout is not read by the hook" "$rc $(shown)" "0 "
assert_eq "C9.21 and the hook writes nothing there" "$([ -e "$victim/se-outside/knowledge/.seen" ] && echo there)" ""
run "$r" list
assert_eq "C9.21 the commands refuse such a store" "$rc" 2
FACTS_DIR="$victim/se-outside/knowledge" run "$r" list
assert_eq "C9.21 FACTS_DIR may still name a store elsewhere" "$rc" 0
rm -rf "$victim"

printf 'RESULT pass=%s fail=%s\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
