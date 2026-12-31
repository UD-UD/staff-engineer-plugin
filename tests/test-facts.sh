#!/bin/bash
# facts: the shared, git-ignored store of behaviours and pitfalls.
set -u
unset CLAUDE_CODE_REMOTE SE_CODEX FACTS_DIR FACTS_TODAY GIT_DIR GIT_WORK_TREE \
  GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL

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

assert_not_contains() { # desc haystack needle
  case "$2" in
    *"$3"*) notok "$1 (unexpectedly present: $3)" ;;
    *) ok "$1" ;;
  esac
}

tmpdir=$(mktemp -d)
tmpdir=$(cd "$tmpdir" && pwd -P)
trap 'rm -rf "$tmpdir"' EXIT

export FACTS_TODAY=2026-03-04
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

# run <dir> <facts args...> : sets rc, out, err
run() {
  local dir="$1"
  shift
  (cd "$dir" && "$facts" "$@") >"$tmpdir/out" 2>"$tmpdir/err"
  rc=$?
  out=$(cat "$tmpdir/out")
  err=$(cat "$tmpdir/err")
}

lines() { if [ -z "$1" ]; then echo 0; else printf '%s\n' "$1" | wc -l | tr -d ' '; fi; }

# jget <python expression over d> : read the last run's JSON output
jget() {
  python3 -c 'import json,sys
d=json.load(open(sys.argv[1], encoding="utf-8"))
print(eval(sys.argv[2]))' "$tmpdir/out" "$1" 2>&1
}
ids() { jget '",".join(i["id"] for i in d["items"])'; }

newrepo() { # name -> prints path; a repo on main with a few files
  local r="$tmpdir/$1"
  mkdir -p "$r/scripts" "$r/hooks/scripts" "$r/tests"
  git -C "$r" init -q -b main
  git -C "$r" config user.email test@example.com
  git -C "$r" config user.name Test
  printf '.se/\nignored/\n' >"$r/.gitignore"
  printf 'se\n' >"$r/scripts/se"
  printf 'old\n' >"$r/scripts/se-old"
  printf 'hook\n' >"$r/hooks/scripts/a.sh"
  printf 'keeps the backup\n' >"$r/tests/guard.sh"
  git -C "$r" add -A
  git -C "$r" commit -q -m init
  printf '%s' "$r"
}

# add <dir> <kind> <id> <about> <claim> [more args]
add() {
  local d="$1" k="$2" i="$3" a="$4" c="$5"
  shift 5
  run "$d" add --kind "$k" --id "$i" --about "$a" --evidence "owner 2026-01-02" "$@" "$c"
}
confirmed() { add "$@"; run "$1" confirm "$3"; }

count_items() { ls "$1/.se/knowledge" 2>/dev/null | wc -l | tr -d ' '; }

# ---- C5.1 no store
r=$(newrepo c1)
run "$r" about scripts/se
assert_eq "C5.1 about with no store exits 0" "$rc" 0
assert_contains "C5.1 about with no store says nothing is recorded" "$out" "Nothing is recorded"
run "$r" list
assert_eq "C5.1 list with no store exits 0" "$rc" 0
assert_contains "C5.1 list with no store says nothing is recorded" "$out" "Nothing is recorded"
run "$r" check
assert_eq "C5.1 check with no store exits 0" "$rc" 0
assert_contains "C5.1 check with no store says nothing is recorded" "$out" "Nothing is recorded"
add "$r" pitfall first scripts/se "A first claim."
assert_eq "C5.1 add with no store exits 0" "$rc" 0
assert_eq "C5.1 add creates the folder" "$([ -f "$r/.se/knowledge/first.md" ] && echo yes)" yes
run "$r" list --json
assert_eq "C5.1 the added item is a dated candidate" \
  "$(jget 'd["items"][0]["status"]+" "+d["items"][0]["since"]+" "+d["items"][0]["kind"]')" \
  "candidate 2026-03-04 pitfall"

# ---- C5.2 linked worktree
r=$(newrepo c2)
w="$tmpdir/c2-wt"
git -C "$r" worktree add -q -b side "$w"
add "$w" behaviour from-wt scripts/se "Added from a worktree."
assert_eq "C5.2 add from a worktree writes the main checkout's folder" \
  "$([ -f "$r/.se/knowledge/from-wt.md" ] && echo yes)" yes
assert_eq "C5.2 add from a worktree writes nothing under the worktree" "$([ -e "$w/.se" ] && echo there)" ""
run "$w" confirm from-wt
assert_eq "C5.2 confirm from a worktree exits 0" "$rc" 0
run "$r" list --status confirmed --json
assert_eq "C5.2 the main checkout sees the worktree's confirm" "$(ids)" from-wt
run "$w" about scripts/se --json
assert_eq "C5.2 about from a worktree reads the shared folder" "$(ids)" from-wt
run "$w" list --json
assert_eq "C5.2 list from a worktree reads the shared folder" "$(ids)" from-wt
run "$w" check --json
assert_eq "C5.2 check from a worktree reads the shared folder" \
  "$(jget '",".join(i["id"] for i in d["unguarded"])')" from-wt
run "$w" close from-wt --why done
run "$r" list --status closed --json
assert_eq "C5.2 close from a worktree writes the shared folder" "$(ids)" from-wt

# ---- C5.3 refused input writes nothing
r=$(newrepo c3)
run "$r" add --kind pitfall --id x --about scripts/se "A claim."
assert_eq "C5.3 add with no evidence exits 2" "$rc" 2
run "$r" add --kind pitfall --id x --about scripts/se --evidence "" "A claim."
assert_eq "C5.3 add with empty evidence exits 2" "$rc" 2
add "$r" pitfall x scripts/se ""
assert_eq "C5.3 add with an empty claim exits 2" "$rc" 2
add "$r" pitfall x scripts/se "   "
assert_eq "C5.3 add with a blank claim exits 2" "$rc" 2
add "$r" lesson x scripts/se "A claim."
assert_eq "C5.3 add with an unknown kind exits 2" "$rc" 2
add "$r" pitfall x "" "A claim."
assert_eq "C5.3 add with an empty about exits 2" "$rc" 2
assert_eq "C5.3 a refused add says why in one line on stderr" "$(lines "$err")" 1
assert_eq "C5.3 refused adds write nothing" "$(count_items "$r")" 0

# ---- C5.4 duplicate ids
r=$(newrepo c4)
add "$r" pitfall dup scripts/se "Original."
add "$r" pitfall dup scripts/se "Second."
assert_eq "C5.4 adding a candidate's id again exits 2" "$rc" 2
assert_contains "C5.4 the refusal names the id" "$err" "dup"
run "$r" confirm dup
add "$r" behaviour dup scripts/se "Third."
assert_eq "C5.4 adding a confirmed item's id again exits 2" "$rc" 2
run "$r" close dup --why done
add "$r" pitfall dup scripts/se "Fourth."
assert_eq "C5.4 adding a closed item's id again exits 2" "$rc" 2
add "$r" pitfall DUP scripts/se "Fifth."
assert_eq "C5.4 an id differing only in letter case is refused" "$rc" 2
run "$r" list --json
assert_eq "C5.4 the original claim is untouched" "$(jget '[i["claim"] for i in d["items"]]')" "['Original.']"
sed 's/^id: dup/id: Mixed/' "$r/.se/knowledge/dup.md" >"$r/.se/knowledge/Mixed.md"
add "$r" pitfall mixed scripts/se "Sixth."
assert_eq "C5.4 an id is refused when a file differs only in letter case" "$rc" 2
assert_eq "C5.4 that refusal writes nothing" "$(count_items "$r")" 2

# ---- C5.5 bad ids
r=$(newrepo c5)
for bad in "a/b" "a..b" ".." "a b" "-lead" "a.b" ""; do
  run "$r" add --kind pitfall --id="$bad" --about scripts/se --evidence e "A claim."
  assert_eq "C5.5 add refuses the id '$bad'" "$rc" 2
done
run "$r" add --kind pitfall --id -lead --about scripts/se --evidence e "A claim."
assert_eq "C5.5 add refuses a leading dash given as a separate word" "$rc" 2
assert_eq "C5.5 refused ids write nothing" "$(find "$r/.se" -type f 2>/dev/null | wc -l | tr -d ' ')" 0
run "$r" confirm ../../scripts/se
assert_eq "C5.5 confirm refuses an id holding a slash" "$rc" 2
run "$r" close "a b" --why x
assert_eq "C5.5 close refuses an id holding a space" "$rc" 2

# ---- C5.6 broken store files
r=$(newrepo c6)
confirmed "$r" pitfall good scripts/se "A good one."
k="$r/.se/knowledge"
broken() { # label content
  printf '%b' "$2" >"$k/bad-one.md"
  run "$r" check
  assert_eq "C5.6 check exits 2 on $1" "$rc" 2
  assert_contains "C5.6 check names the file on $1" "$err" "bad-one.md"
  run "$r" about scripts/se --json
  assert_eq "C5.6 about still answers on $1" "$rc $(ids)" "0 good"
  assert_contains "C5.6 about warns on stderr on $1" "$err" "bad-one.md"
}
broken "no closing line" '---\nid: bad-one\nkind: pitfall\nstatus: confirmed\n'
broken "no opening line" 'id: bad-one\n'
broken "a missing id" '---\nkind: pitfall\nstatus: confirmed\n---\nx\n'
broken "a missing kind" '---\nid: bad-one\nstatus: confirmed\n---\nx\n'
broken "a missing status" '---\nid: bad-one\nkind: pitfall\n---\nx\n'
broken "an unknown kind" '---\nid: bad-one\nkind: lesson\nstatus: confirmed\n---\nx\n'
broken "an unknown status" '---\nid: bad-one\nkind: pitfall\nstatus: maybe\n---\nx\n'
broken "an id unlike its file name" '---\nid: other\nkind: pitfall\nstatus: confirmed\n---\nx\n'
broken "a list that is not JSON" '---\nid: bad-one\nkind: pitfall\nstatus: confirmed\nabout: [scripts/se]\n---\nx\n'
broken "a list that is a bare word" '---\nid: bad-one\nkind: pitfall\nstatus: confirmed\nabout: scripts/se\n---\nx\n'
broken "a list holding a number" '---\nid: bad-one\nkind: pitfall\nstatus: confirmed\nevidence: ["a", 2]\n---\nx\n'
broken "a list that is a JSON string" '---\nid: bad-one\nkind: pitfall\nstatus: confirmed\nguards: "a"\n---\nx\n'
broken "bytes that are not text" '---\nid: bad-one\nkind: pitfall\nstatus: confirmed\n---\n\0377\n'
run "$r" list
assert_eq "C5.6 list skips a broken file and exits 0" "$rc" 0
assert_contains "C5.6 list warns about the broken file" "$err" "bad-one.md"
run "$r" confirm bad-one
assert_eq "C5.6 confirm on a broken file exits 2" "$rc" 2

# ---- C5.7 globs and path forms
r=$(newrepo c7)
printf 'top\n' >"$r/hooks/top.sh"
confirmed "$r" pitfall plain scripts/se "Plain path."
confirmed "$r" pitfall deep 'hooks/**' "Deep glob."
confirmed "$r" pitfall one 'hooks/*' "One level."
run "$r" about scripts/se --json
assert_eq "C5.7 a plain path matches itself" "$(ids)" plain
run "$r" about ./scripts/se --json
assert_eq "C5.7 a dot-slash path matches" "$(ids)" plain
run "$r" about "$r/scripts/se" --json
assert_eq "C5.7 an absolute path matches" "$(ids)" plain
run "$r/scripts" about se --json
assert_eq "C5.7 a path relative to the current directory matches" "$(ids)" plain
run "$r/scripts" about ../hooks/scripts/a.sh --json
assert_eq "C5.7 a two-star glob crosses folders, a one-star glob does not" "$(ids)" deep
run "$r" about hooks/top.sh --json
assert_eq "C5.7 a one-star glob matches within one folder" "$(ids)" "deep,one"
run "$r" about scripts/se-old --json
assert_eq "C5.7 scripts/se-old does not match scripts/se" "$(ids)" ""
add "$r" pitfall dotted ./scripts/se-old "Dot-slash about."
run "$r" confirm dotted
run "$r" about scripts/se-old --json
assert_eq "C5.7 an about stored from a dot-slash path still matches" "$(ids)" dotted

# ---- C5.8 only confirmed without --all
r=$(newrepo c8)
add "$r" pitfall cand scripts/se "Shared word alpha."
confirmed "$r" pitfall conf scripts/se "Shared word alpha."
confirmed "$r" pitfall gone scripts/se "Shared word alpha."
run "$r" close gone --why old
run "$r" about scripts/se --json
assert_eq "C5.8 about by path returns only confirmed items" "$(ids)" conf
run "$r" about alpha --json
assert_eq "C5.8 about by word returns only confirmed items" "$(ids)" conf
run "$r" about scripts/se --all --json
assert_eq "C5.8 --all adds candidates and closed items" "$(ids)" "cand,conf,gone"

# ---- C5.9 whole words
r=$(newrepo c9)
confirmed "$r" pitfall report-only scripts/se "The report is printed."
confirmed "$r" pitfall port-taken scripts/se "Something else."
confirmed "$r" pitfall other scripts/se "The PORT may be taken."
run "$r" about port --json
assert_eq "C5.9 port matches in an id or claim, any case, and not in report" "$(ids)" "other,port-taken"
run "$r" about PoRt --json
assert_eq "C5.9 the asked word's letter case does not matter" "$(ids)" "other,port-taken"
run "$r" about por --json
assert_eq "C5.9 part of a word matches nothing" "$(ids)" ""
run "$r" about por
assert_eq "C5.9 nothing found is one line" "$rc $(lines "$out")" "0 1"

# ---- C5.10 a removed guard file
r=$(newrepo c10)
confirmed "$r" behaviour keeps-backup scripts/se "The backup is kept." --guards tests/guard.sh
run "$r" check
assert_eq "C5.10 check exits 0 while the guard file is there" "$rc" 0
rm "$r/tests/guard.sh"
run "$r" check
assert_eq "C5.10 check exits 1 when a guard file is gone" "$rc" 1
assert_contains "C5.10 check names the item" "$out" "keeps-backup"
assert_contains "C5.10 check names the guard" "$out" "tests/guard.sh"
run "$r" check --json
assert_eq "C5.10 the JSON lists the removed guard" \
  "$rc $(jget '[(g["id"], g["guard"]) for g in d["removed_guards"]]')" "1 [('keeps-backup', 'tests/guard.sh')]"
run "$r" close keeps-backup --why "peer ruled it" --by peer
run "$r" check
assert_eq "C5.10 check exits 0 once the behaviour is closed" "$rc" 0
add "$r" behaviour not-yet scripts/se "Only a candidate." --guards tests/guard.sh
confirmed "$r" pitfall trap scripts/se "A pitfall." --guards tests/guard.sh
confirmed "$r" behaviour sees-it scripts/se "A confirmed behaviour with the same guard." --guards scripts/se
python3 - "$r/.se/knowledge/sees-it.md" <<'EOF'
import sys
p = sys.argv[1]
s = open(p).read().replace('guards: ["scripts/se"]', 'guards: ["tests/guard.sh"]', 1)
open(p, "w").write(s)
EOF
run "$r" check --json
assert_eq "C5.10 the guard that fails a confirmed behaviour fails no candidate and no pitfall" \
  "$rc $(jget '[g["id"] for g in d["removed_guards"]]')" "1 ['sees-it']"
run "$r" close sees-it --why "only there to show the guard counts as removed"
run "$r" check
assert_eq "C5.10 candidates and pitfalls never fail check" "$rc" 0

# ---- C5.11 guard text
r=$(newrepo c11)
confirmed "$r" behaviour keeps-text scripts/se "The backup is kept." --guards "tests/guard.sh::keeps the backup"
run "$r" check
assert_eq "C5.11 check exits 0 while the text is there" "$rc" 0
printf 'something else\n' >"$r/tests/guard.sh"
run "$r" check
assert_eq "C5.11 check exits 1 when the text is gone from the file" "$rc" 1
assert_contains "C5.11 check names the guard with its text" "$out" "tests/guard.sh::keeps the backup"

# ---- C5.12 links
r=$(newrepo c12)
ln -s guard.sh "$r/tests/link.sh"
confirmed "$r" behaviour linked scripts/se "Guarded by a link." --guards "tests/link.sh::keeps the backup"
run "$r" check
assert_eq "C5.12 a link to an existing file counts as present" "$rc" 0
git -C "$r" add -A
git -C "$r" commit -q -m link
rm "$r/tests/guard.sh"
run "$r" check
assert_eq "C5.12 a dangling link counts as gone" "$rc" 1

# ---- C5.13 one flag, one entry, kept verbatim
r=$(newrepo c13)
mkdir -p "$r/app/[id]" "$r/app/i"
printf 'export default page\n' >"$r/app/[id]/page.ts"
printf 'other\n' >"$r/app/i/page.ts"
printf 'x\n' >"$r/scripts/a,b ?"
run "$r" add --kind behaviour --id verbatim \
  --about 'app/[id]/page.ts' --about 'scripts/a,b ?' \
  --guards 'app/[id]/page.ts::export default page' --guards 'scripts/a,b ?' \
  --evidence 'the owner said yes, on Tuesday' --evidence 'see [1] and "2", café' "A claim."
assert_eq "C5.13 add accepts entries with commas, brackets and spaces" "$rc" 0
run "$r" confirm verbatim
run "$r" list --json
assert_eq "C5.13 each --about is one entry, unchanged" \
  "$(jget 'd["items"][0]["about"]')" "['app/[id]/page.ts', 'scripts/a,b ?']"
assert_eq "C5.13 each --guards is one entry, unchanged" \
  "$(jget 'd["items"][0]["guards"]')" "['app/[id]/page.ts::export default page', 'scripts/a,b ?']"
assert_eq "C5.13 each --evidence is one entry, unchanged" \
  "$(jget 'd["items"][0]["evidence"] == ["the owner said yes, on Tuesday", "see [1] and \"2\", caf\u00e9"]')" True
run "$r" about 'app/[id]/page.ts' --json
assert_eq "C5.13 app/[id]/page.ts matches itself" "$(ids)" verbatim
run "$r" about app/i/page.ts --json
assert_eq "C5.13 brackets are not a character class" "$(ids)" ""
run "$r" about 'scripts/a,b x' --json
assert_eq "C5.13 a question mark is literal" "$(ids)" ""
run "$r" check
assert_eq "C5.13 guards with these characters are found" "$rc" 0
assert_contains "C5.13 the stored list line is a JSON array" "$(cat "$r/.se/knowledge/verbatim.md")" \
  'about: ["app/[id]/page.ts", "scripts/a,b ?"]'
for flag in about guards evidence; do
  run "$r" add --kind pitfall --id x --about scripts/se --evidence e --$flag "" "A claim."
  assert_eq "C5.13 an empty --$flag value is refused" "$rc" 2
done
run "$r" add --kind pitfall --id x --about scripts/se --evidence "$(printf 'a\nstatus: confirmed')" "A claim."
assert_eq "C5.13 an entry holding a line break is refused" "$rc" 2
assert_eq "C5.13 refused entries write nothing" "$(count_items "$r")" 1

# ---- C5.14 about matching no file
r=$(newrepo c14)
confirmed "$r" pitfall stale scripts/se-old "About a file that goes."
confirmed "$r" pitfall live 'hooks/**' "Still there."
run "$r" about scripts/se-old --json
assert_eq "C5.14 about returns the item while its file is there" "$(ids)" stale
rm "$r/scripts/se-old"
run "$r" check --json
assert_eq "C5.14 check lists the item whose about matches no file, exit 0" \
  "$rc $(jget '[i["id"] for i in d["stale_about"]]')" "0 ['stale']"
run "$r" check
assert_contains "C5.14 the plain output names it" "$out" "stale"
run "$r" about scripts/se-old --json
assert_eq "C5.14 about no longer returns it for that path" "$(ids)" ""

# ---- C5.15 replaced decisions
r=$(newrepo c15)
mkdir -p "$r/docs"
printf '# D1\n\n**Replaced by:** D2\n' >"$r/docs/d1.md"
printf '# D2\n\nMentions **Replaced by:** mid-line.\n' >"$r/docs/d2.md"
run "$r" add --kind behaviour --id old-rule --about scripts/se --evidence docs/d1.md --evidence "owner 2026-01-02" "Old."
run "$r" confirm old-rule
run "$r" add --kind pitfall --id worded --about scripts/se --evidence "decision docs/d1.md:3" "Worded."
run "$r" confirm worded
run "$r" add --kind pitfall --id current --about scripts/se --evidence "docs/d2.md" "Current."
run "$r" confirm current
run "$r" check --json
assert_eq "C5.15 check lists items citing a decision file that carries Replaced by" \
  "$rc $(jget '[(i["id"], i["path"]) for i in d["replaced_decisions"]]')" \
  "0 [('old-rule', 'docs/d1.md'), ('worded', 'docs/d1.md')]"

# ---- C5.16 close and confirm
r=$(newrepo c16)
add "$r" pitfall shut scripts/se "To be closed."
sed 's/^closed_by:.*/&\
extra: kept: as is/' "$r/.se/knowledge/shut.md" >"$tmpdir/shut.md"
cp "$tmpdir/shut.md" "$r/.se/knowledge/shut.md"
run "$r" confirm shut
assert_eq "C5.16 confirm exits 0" "$rc" 0
FACTS_TODAY=2026-05-06 run "$r" close shut --why "no longer: true" --replaced-by newer
assert_eq "C5.16 close exits 0" "$rc" 0
assert_eq "C5.16 close keeps the file" "$([ -f "$r/.se/knowledge/shut.md" ] && echo yes)" yes
assert_contains "C5.16 a key facts does not know survives a rewrite" "$(cat "$r/.se/knowledge/shut.md")" "extra: kept: as is"
run "$r" list --json
assert_eq "C5.16 close sets status, until, the reason, who and what replaced it" \
  "$(jget '[d["items"][0][k] for k in ("status","since","until","closed_why","closed_by","replaced_by")]')" \
  "['closed', '2026-03-04', '2026-05-06', 'no longer: true', 'owner', 'newer']"
run "$r" close shut --why again
assert_eq "C5.16 closing twice is refused" "$rc" 2
run "$r" confirm shut
assert_eq "C5.16 confirming a closed item is refused" "$rc" 2
run "$r" close nobody --why x
assert_eq "C5.16 closing an unknown id is refused" "$rc" 2
assert_contains "C5.16 that refusal names the id" "$err" "nobody"
run "$r" confirm nobody
assert_eq "C5.16 confirming an unknown id is refused" "$rc" 2
add "$r" pitfall open scripts/se "Still open."
run "$r" close open
assert_eq "C5.16 close with no reason is refused" "$rc" 2
run "$r" close open --why ""
assert_eq "C5.16 close with an empty reason is refused" "$rc" 2
run "$r" list --status candidate --json
assert_eq "C5.16 a refused close leaves the item as it was" "$(ids)" open

# ---- C5.17 claims come back unchanged
r=$(newrepo c17)
claim='--- not a header: "double" and '\''single'\'' quotes, café 日本 [x], trailing  '
claim="$claim
---
second: line"
add "$r" pitfall odd scripts/se "$claim"
assert_eq "C5.17 a claim starting with three dashes is accepted" "$rc" 0
run "$r" confirm odd
printf '%s' "$claim" >"$tmpdir/claim"
run "$r" about scripts/se --json
assert_eq "C5.17 three dashes, colons, quotes and non-ASCII come back unchanged" \
  "$(jget 'd["items"][0]["claim"] == open("'"$tmpdir/claim"'", encoding="utf-8").read()')" True
(cd "$r" && LC_ALL=C LANG=C "$facts" about scripts/se) >"$tmpdir/out" 2>&1
assert_contains "C5.17 non-ASCII prints under the C locale" "$(cat "$tmpdir/out")" "café 日本"

# ---- C5.18 JSON keys
r=$(newrepo c18)
for stage in "no store" "nothing found"; do
  run "$r" about scripts/nothing --json
  assert_eq "C5.18 about JSON keeps its key with $stage" "$rc $(jget 'd')" "0 {'items': []}"
  run "$r" list --status closed --json
  assert_eq "C5.18 list JSON keeps its key with $stage" "$rc $(jget 'd')" "0 {'items': []}"
  run "$r" check --json
  assert_eq "C5.18 check JSON keeps its keys with $stage" "$rc $(jget 'sorted(d.items())')" \
    "0 [('lost_on_base', []), ('not_on_branch', []), ('removed_guards', []), ('replaced_decisions', []), ('stale_about', []), ('touched', []), ('unguarded', [])]"
  add "$r" pitfall only-candidate scripts/se "Not confirmed."
done

# ---- C5.19 outside git
o="$tmpdir/outside"
mkdir -p "$o"
export GIT_CEILING_DIRECTORIES="$tmpdir"
for verb in "about x" "list" "add --kind pitfall --id a --about x --evidence e c" "confirm a" "close a --why w" "check"; do
  run "$o" $verb
  assert_eq "C5.19 outside git '${verb%% *}' exits 2 with one line" "$rc $(lines "$err") $(lines "$out")" "2 1 0"
done
assert_eq "C5.19 outside git nothing is written" "$(ls -A "$o")" ""
FACTS_DIR="$tmpdir/elsewhere" run "$o" add --kind pitfall --id a --about x --evidence e "c"
assert_eq "C5.19 FACTS_DIR works outside git" "$rc $([ -f "$tmpdir/elsewhere/a.md" ] && echo yes)" "0 yes"
unset GIT_CEILING_DIRECTORIES

# ---- C5.20 spaces
r=$(newrepo "c 20 repo")
mkdir -p "$r/my dir"
printf 'the old text\n' >"$r/my dir/my file.sh"
confirmed "$r" behaviour spaced "my dir/my file.sh" "A spaced path." --guards "my dir/my file.sh::the old text"
run "$r" about "my dir/my file.sh" --json
assert_eq "C5.20 about finds a path with a space" "$(ids)" spaced
run "$r" check --json
assert_eq "C5.20 a guard with a space passes check, and check lists the changed spaced path" \
  "$rc $(jget '([i["id"] for i in d["touched"]], d["stale_about"])')" "0 (['spaced'], [])"
git -C "$r" add -A
git -C "$r" commit -q -m spaced
rm "$r/my dir/my file.sh"
run "$r" check
assert_eq "C5.20 check fails when the spaced guard file is gone" "$rc" 1

# ---- contract: what check lists against a base
r=$(newrepo base)
printf 'g\n' >"$r/gone.txt"
git -C "$r" add -A
git -C "$r" commit -q -m more
git -C "$r" checkout -q -b topic
for f in committed staged dirty; do printf '1\n' >"$r/$f.txt"; done
git -C "$r" add dirty.txt
git -C "$r" commit -q -m dirty
git -C "$r" add committed.txt
git -C "$r" commit -q -m committed
git -C "$r" add staged.txt
printf '2\n' >"$r/dirty.txt"
printf 'n\n' >"$r/untracked é.txt"
git -C "$r" rm -q gone.txt
for f in committed staged dirty gone; do confirmed "$r" pitfall "on-$f" "$f.txt" "About $f."; done
confirmed "$r" pitfall on-new "untracked é.txt" "About new."
confirmed "$r" pitfall on-quiet scripts/se "Unchanged."
run "$r" check --json
assert_eq "check lists confirmed items in committed, staged, dirty, untracked and removed paths" \
  "$(jget '",".join(i["id"] for i in d["touched"])')" "on-committed,on-dirty,on-gone,on-new,on-staged"
run "$r" check --base HEAD --json
assert_eq "check --base narrows the listing to changes since that ref" \
  "$(jget '",".join(i["id"] for i in d["touched"])')" "on-dirty,on-gone,on-new,on-staged"
run "$r" check --base no-such-ref
assert_eq "check exits 2 for a --base that does not exist" "$rc" 2
git -C "$r" branch -m main trunk
run "$r" check
assert_eq "check with no base branch still exits 0" "$rc" 0
assert_contains "check with no base branch says the listing is skipped" "$out" "not listed"
git -C "$r" update-ref refs/remotes/origin/main HEAD
run "$r" check --json
assert_eq "check prefers origin/main as the base" \
  "$(jget '",".join(i["id"] for i in d["touched"])')" "on-dirty,on-gone,on-new,on-staged"

# ---- C12.1 a guard counts as removed only when the branch's base had it
r=$(newrepo c121)
git -C "$r" branch b
git -C "$r" checkout -q -b a
printf 'new test\n' >"$r/tests/new.sh"
printf 'keeps the backup\nand the new text\n' >"$r/tests/guard.sh"
git -C "$r" add -A
git -C "$r" commit -q -m "a adds"
confirmed "$r" behaviour from-a scripts/se "Added by a." --guards tests/new.sh --guards "tests/guard.sh::the new text"
git -C "$r" checkout -q b
run "$r" check
assert_eq "C12.1 a guard the branch never had does not fail" "$rc" 0
assert_contains "C12.1 the plain output notes a guard not on this branch" "$out" "note: from-a: guard tests/new.sh: not on this branch"
assert_not_contains "C12.1 a guard the branch never had is not a FAIL line" "$out" "FAIL"
run "$r" check --json
assert_eq "C12.1 the JSON lists it under not_on_branch" \
  "$rc $(jget '([(g["id"], g["guard"], g["why"]) for g in d["not_on_branch"]], d["removed_guards"])')" \
  "0 ([('from-a', 'tests/new.sh', 'file'), ('from-a', 'tests/guard.sh::the new text', 'text')], [])"
git -C "$r" checkout -q a
git -C "$r" checkout -q -b later main
git -C "$r" merge -q a
git -C "$r" branch -f main later
git -C "$r" checkout -q -b deletes
git -C "$r" rm -q tests/new.sh
git -C "$r" commit -q -m "delete the guard"
run "$r" check --json
assert_eq "C12.1 a branch that deletes a guard present at its base fails" \
  "$rc $(jget '[g["guard"] for g in d["removed_guards"]]')" "1 ['tests/new.sh']"
git -C "$r" checkout -q later
git -C "$r" branch -m main trunk
rm "$r/tests/new.sh"
run "$r" check
assert_eq "C12.1 with no base ref, an uncommitted removal of a guard in HEAD fails" "$rc" 1
git -C "$r" checkout -q tests/new.sh
printf 'x\n' >"$r/tests/loose.sh"
confirmed "$r" behaviour loose scripts/se "Loose." --guards tests/loose.sh
rm "$r/tests/loose.sh"
run "$r" check --json
assert_eq "C12.17 with no base ref, a guard HEAD never had fails too, as nothing was compared" \
  "$rc $(jget '[(g["guard"], g["why"]) for g in d["removed_guards"]]')" "1 [('tests/loose.sh', 'no base')]"

r="$tmpdir/c121-unborn"
git init -q -b main "$r"
printf 'x\n' >"$r/t.sh"
confirmed "$r" behaviour unborn t.sh "Unborn." --guards t.sh
rm "$r/t.sh"
run "$r" check
assert_eq "C12.1 with no HEAD a missing guard still fails" "$rc" 1

o="$tmpdir/c121-nogit"
mkdir -p "$o"
printf 'x\n' >"$o/t.sh"
export GIT_CEILING_DIRECTORIES="$tmpdir" FACTS_DIR="$tmpdir/c121-store"
confirmed "$o" behaviour outside t.sh "Outside." --guards t.sh
rm "$o/t.sh"
run "$o" check
assert_eq "C12.1 outside git a missing guard still fails" "$rc" 1
unset GIT_CEILING_DIRECTORIES FACTS_DIR

# ---- C12.15 the default base
r=$(newrepo c1215)
confirmed "$r" pitfall on-se scripts/se "About se."
git -C "$r" checkout -q -b dev
printf 'changed\n' >"$r/scripts/se"
git -C "$r" commit -q -am change
git -C "$r" update-ref refs/remotes/origin/dev HEAD
git -C "$r" update-ref refs/remotes/origin/main main
git -C "$r" checkout -q -b topic
touched() { jget '",".join(i["id"] for i in d["touched"])'; }
run "$r" check --json
assert_eq "C12.15 without origin/HEAD, origin/main is the base" "$(touched)" on-se
git -C "$r" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/dev
run "$r" check --json
assert_eq "C12.15 the branch origin/HEAD names is the base" "$(touched)" ""
git -C "$r" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/gone
run "$r" check --json
assert_eq "C12.15 an origin/HEAD naming nothing falls back to origin/main" "$(touched)" on-se
git -C "$r" symbolic-ref -d refs/remotes/origin/HEAD
git -C "$r" update-ref -d refs/remotes/origin/main
git -C "$r" branch -m main master
run "$r" check --json
assert_eq "C12.15 master is used when there is no main" "$(touched)" on-se
git -C "$r" update-ref refs/remotes/origin/master dev
run "$r" check --json
assert_eq "C12.15 origin/master comes before master" "$(touched)" ""

# ---- C12.2 confirm refuses a guard that is not there
r=$(newrepo c122)
mkdir -p "$r/tests"
printf 'class TestX:\n    def test_keeps(self): pass\n' >"$r/tests/test_x.py"
for bad in "tests/test_x.py::TestX::test_keeps" "tests/absent.py" "tests"; do
  rm -rf "$r/.se"
  add "$r" behaviour keeps scripts/se "Kept." --guards "$bad"
  before=$(cat "$r/.se/knowledge/keeps.md")
  run "$r" confirm keeps
  assert_eq "C12.2 confirm refuses the guard '$bad'" "$rc $(lines "$err")" "2 1"
  assert_eq "C12.2 the refused confirm of '$bad' writes nothing" "$(cat "$r/.se/knowledge/keeps.md")" "$before"
done

# ---- C12.3 about with a folder
r=$(newrepo c123)
confirmed "$r" pitfall deep 'hooks/scripts/a.sh' "Deep."
confirmed "$r" pitfall all-hooks 'hooks/**' "All."
confirmed "$r" pitfall elsewhere scripts/se "Elsewhere."
for arg in hooks/ hooks ./hooks "$r/hooks"; do
  run "$r" about "$arg" --json
  assert_eq "C12.3 about '${arg#"$tmpdir"/}' returns the items for files under it" "$rc $(ids)" "0 all-hooks,deep"
done
run "$r/hooks" about scripts --json
assert_eq "C12.3 a folder is taken from the current directory" "$(ids)" "all-hooks,deep"
printf 'u\n' >"$r/tests/untracked.sh"
mkdir -p "$r/ignored"
printf 'i\n' >"$r/ignored/i.sh"
confirmed "$r" pitfall on-untracked tests/untracked.sh "U."
confirmed "$r" pitfall on-ignored ignored/i.sh "I."
run "$r" about tests --json
assert_eq "C12.3 untracked files under a folder count" "$(ids)" on-untracked
run "$r" about ignored --json
assert_eq "C12.3 ignored files under a folder do not count" "$(ids)" ""
n=0
for bad in hooks hooks/ ./hooks "$r/hooks" nowhere/ .; do
  n=$((n + 1))
  add "$r" pitfall "bad-$n" "$bad" "Folder."
  assert_eq "C12.3 add refuses the about entry '${bad#"$tmpdir"/}'" "$rc" 2
  assert_contains "C12.3 the refusal of '${bad#"$tmpdir"/}' says to write <folder>/**" "$err" "**"
done
add "$r" pitfall bad-hooks hooks "Folder."
assert_contains "C12.3 the refusal names the form to write" "$err" "hooks/**"
assert_eq "C12.3 refused adds write nothing" "$(count_items "$r")" 5

# ---- C12.5 reopen restores the status before closing
r=$(newrepo c125)
add "$r" pitfall cand scripts/se "Candidate."
run "$r" close cand --why no
run "$r" list --json
assert_eq "C12.5 close records the status it closed" "$(jget 'd["items"][0]["closed_from"]')" candidate
run "$r" reopen cand --why back
run "$r" list --json
assert_eq "C12.5 a closed candidate reopens as a candidate" \
  "$(jget '(d["items"][0]["status"], d["items"][0]["closed_from"])')" "('candidate', '')"
run "$r" confirm cand
run "$r" close cand --why no
run "$r" reopen cand --why back
run "$r" list --status confirmed --json
assert_eq "C12.5 a closed confirmed item reopens as confirmed" "$(ids)" cand
run "$r" close cand --why no
grep -v '^closed_from:' "$r/.se/knowledge/cand.md" >"$tmpdir/old.md"
cp "$tmpdir/old.md" "$r/.se/knowledge/cand.md"
run "$r" reopen cand --why back
run "$r" list --status confirmed --json
assert_eq "C12.5 a closed item with no closed_from reopens as confirmed" "$(ids)" cand

# ---- C12.6 submodules and bare repositories
lib=$(newrepo c126-lib)
top=$(newrepo c126-top)
git -C "$top" -c protocol.file.allow=always submodule --quiet add "$lib" one
git -C "$top" -c protocol.file.allow=always submodule --quiet add "$lib" two
git -C "$top" commit -q -m subs
add "$top/one" pitfall in-one scripts/se "One."
assert_eq "C12.6 the store is in the submodule's own working folder" \
  "$rc $([ -f "$top/one/.se/knowledge/in-one.md" ] && echo yes)" "0 yes"
assert_eq "C12.6 nothing is put in the parent's git folder" "$(find "$top/.git" -name '.se' | wc -l | tr -d ' ')" 0
run "$top/two" list --json
assert_eq "C12.6 a sibling submodule does not see the item" "$(ids)" ""
add "$top/two" pitfall in-two scripts/se "Two."
run "$top/one/scripts" list --json
assert_eq "C12.6 each submodule keeps its own items" "$(ids)" in-one
assert_eq "C12.6 the submodule's store is kept out of its git" "$(git -C "$top/one" status --porcelain)" ""
git -C "$top/one" worktree add -q -b side "$tmpdir/c126-subwt"
run "$tmpdir/c126-subwt" list --json
assert_eq "C12.6 a linked worktree of a submodule reads the submodule's store" "$(ids)" in-one
git clone -q --bare "$lib" "$tmpdir/c126-bare.git"
run "$tmpdir/c126-bare.git" list
assert_eq "C12.6 a bare repository is refused" "$rc $(lines "$err")" "2 1"
for bare in c126-bare.git c126-dot/.git; do
  [ -d "$tmpdir/$bare" ] || git clone -q --bare "$lib" "$tmpdir/$bare"
  git -C "$tmpdir/$bare" worktree add -q "$tmpdir/c126-wt-$(basename "$bare")" main 2>/dev/null
  run "$tmpdir/c126-wt-$(basename "$bare")" add --kind pitfall --id a --about x --evidence e "c"
  assert_eq "C12.6 a worktree of the bare repository $bare is refused" "$rc $(lines "$err")" "2 1"
done

# ---- C12.16 a guard the branch added and then deleted
r=$(newrepo c1216)
git -C "$r" checkout -q -b topic
printf 'new test\n' >"$r/tests/test-new.sh"
printf 'keeps the backup\nbrand new line\n' >"$r/tests/guard.sh"
git -C "$r" add -A
git -C "$r" commit -q -m "add the guards"
confirmed "$r" behaviour added scripts/se "Added." --guards tests/test-new.sh
confirmed "$r" behaviour texted scripts/se "Texted." --guards "tests/guard.sh::brand new line"
git -C "$r" rm -q tests/test-new.sh
printf 'keeps the backup\n' >"$r/tests/guard.sh"
git -C "$r" commit -q -am "delete them"
removed() { jget '[g["guard"] for g in d["removed_guards"]]'; }
run "$r" check --json
assert_eq "C12.16 a guard added and then deleted on the branch counts as removed" \
  "$rc $(removed)" "1 ['tests/test-new.sh', 'tests/guard.sh::brand new line']"
git -C "$r" checkout -q -b side main
printf 's\n' >"$r/tests/side.sh"
git -C "$r" add -A
git -C "$r" commit -q -m "side adds"
confirmed "$r" behaviour sided scripts/se "Sided." --guards tests/side.sh
git -C "$r" rm -q tests/side.sh
git -C "$r" commit -q -m "side deletes"
git -C "$r" checkout -q topic
git -C "$r" merge -q --no-edit side
run "$r" check --json
assert_contains "C12.16 a guard added and deleted on a merged side branch counts too" "$(removed)" "tests/side.sh"
printf 'x\n' >"$r/tests/never.sh"
confirmed "$r" behaviour never scripts/se "Never." --guards tests/never.sh
rm "$r/tests/never.sh"
run "$r" check --json
assert_eq "C12.16 a guard in neither the fork nor a branch commit stays not_on_branch" \
  "$(jget '[g["guard"] for g in d["not_on_branch"]]')" "['tests/never.sh']"

# ---- C12.17 a missing guard with nothing to compare with
r=$(newrepo c1217)
git -C "$r" checkout -q -b topic
confirmed "$r" behaviour kept scripts/se "Kept." --guards tests/guard.sh
git -C "$r" rm -q tests/guard.sh
git -C "$r" commit -q -m drop
git -C "$r" branch -m main trunk
run "$r" check
assert_eq "C12.17 with no base ref a missing guard exits 1" "$rc" 1
assert_contains "C12.17 the output says nothing could be compared" "$out" "nothing could be compared"
assert_contains "C12.17 the output names --base <ref>" "$out" "--base <ref>"
run "$r" check --json
assert_eq "C12.17 the JSON carries it under removed_guards as no base" \
  "$rc $(jget '([(g["id"], g["why"]) for g in d["removed_guards"]], d["not_on_branch"])')" \
  "1 ([('kept', 'no base')], [])"
run "$r" check --base trunk --json
assert_eq "C12.17 with a base it is judged against that base" \
  "$rc $(jget '[g["why"] for g in d["removed_guards"]]')" "1 ['file']"
git -C "$r" checkout -q --orphan lone
git -C "$r" commit -q -m lone
run "$r" check --base trunk --json
assert_eq "C12.17 with no merge-base a missing guard exits 1 as no base" \
  "$rc $(jget '[g["why"] for g in d["removed_guards"]]')" "1 ['no base']"

# ---- C12.19 absolute paths
r=$(newrepo c1219)
wt="$r/.claude/worktrees/x"
git -C "$r" worktree add -q -b x "$wt"
printf 'only in the worktree\n' >"$wt/tests/test-a.sh"
add "$r" behaviour in-wt "$wt/tests/test-a.sh" "In the worktree." --guards "$wt/tests/test-a.sh::only in the worktree"
run "$r" list --json
assert_eq "C12.19 a worktree path given from main is stored from the worktree's top" \
  "$rc $(jget '(d["items"][0]["about"], d["items"][0]["guards"])')" \
  "0 (['tests/test-a.sh'], ['tests/test-a.sh::only in the worktree'])"
run "$r" confirm in-wt
assert_eq "C12.19 confirm from main checks the file in that worktree" "$rc" 0
add "$r" behaviour bad-text scripts/se "Bad." --guards "$wt/tests/test-a.sh::no such text"
run "$r" confirm bad-text
assert_eq "C12.19 confirm refuses text the worktree file does not hold" "$rc" 2
add "$wt" pitfall from-wt "$r/scripts/se" "Main path from the worktree."
run "$wt" list --json
assert_eq "C12.19 a main path given from a worktree is stored from the main top" \
  "$(jget '[i["about"] for i in d["items"] if i["id"] == "from-wt"]')" "[['scripts/se']]"
add "$r" pitfall wt-glob "$wt/tests/**" "Glob."
run "$r" list --json
assert_eq "C12.19 an absolute glob in a worktree is stored from its top" \
  "$(jget '[i["about"] for i in d["items"] if i["id"] == "wt-glob"]')" "[['tests/**']]"
other=$(newrepo c1219-other)
before=$(count_items "$r")
for bad in "$other/scripts/se" "$tmpdir/nowhere/x.sh" /etc/hosts; do
  add "$r" pitfall bad-about "$bad" "Outside."
  assert_eq "C12.19 an absolute --about outside the repository is refused: ${bad#"$tmpdir"/}" "$rc $(lines "$err")" "2 1"
  add "$r" behaviour bad-guard scripts/se "Outside." --guards "$bad::x"
  assert_eq "C12.19 an absolute --guards outside the repository is refused: ${bad#"$tmpdir"/}" "$rc $(lines "$err")" "2 1"
done
assert_eq "C12.19 the refused adds write nothing" "$(count_items "$r")" "$before"
r=$(newrepo c1219-stored)
confirmed "$r" behaviour odd scripts/se "Odd." --guards tests/guard.sh
sed 's|^guards: .*|guards: ["/no/such/guard::t", "::t"]|' "$r/.se/knowledge/odd.md" >"$tmpdir/odd.md"
cp "$tmpdir/odd.md" "$r/.se/knowledge/odd.md"
run "$r" check --json
assert_eq "C12.19 a stored entry that cannot be looked up does not crash check" \
  "$rc $(lines "$err") $(jget '[g["guard"] for g in d["not_on_branch"]]')" "0 0 ['/no/such/guard::t', '::t']"

# ---- C12.20 an unexpected error
r=$(newrepo c1220)
confirmed "$r" behaviour b scripts/se "B." --guards tests/guard.sh
boom="$tmpdir/boom"
mkdir -p "$boom"
printf 'raise RuntimeError("boom\\nsecond line")\n' >"$boom/subprocess.py"
for verb in "about x" "list" "add --kind pitfall --id a --about x --evidence e c" "confirm b" \
  "close b --why w" "reopen b --why w" "guard b --guards tests/guard.sh --why w" "check"; do
  PYTHONPATH="$boom" run "$r" $verb
  assert_eq "C12.20 an unexpected error in '${verb%% *}' exits 2 with one line" \
    "$rc $(lines "$err") $(lines "$out") ${err%%: boom*}" "2 1 0 facts: internal error: RuntimeError"
done

# ---- C12.24 an absolute path that would be stored with ..
r=$(newrepo c1224)
printf 'holds\n' >"$r/tests/t.sh"
upper="$tmpdir/C1224"   # the same folder where the file system ignores case, none elsewhere
for flags in "--about scripts/se --guards $upper/tests/t.sh::holds" "--about $upper/scripts/se"; do
  run "$r" add --kind behaviour --id cased --evidence e $flags "Cased."
  assert_eq "C12.24 add refuses ${flags##* }" "$rc $(lines "$err") $(count_items "$r")" "2 1 0"
done
confirmed "$r" behaviour true-case scripts/se "True." --guards "$r/tests/t.sh::holds"
run "$r" guard true-case --guards "$upper/tests/t.sh::holds" --why w
assert_eq "C12.24 guard refuses the same path" "$rc $(lines "$err")" "2 1"
run "$r" list --json
assert_eq "C12.24 no stored path holds .." "$(jget '[i["guards"] for i in d["items"]]')" "[['tests/t.sh::holds']]"

# ---- C12.25 a guard through a linked folder, added and removed on the branch
r=$(newrepo c1225)
git -C "$r" checkout -q -b work
ln -s tests "$r/link"
printf 'holds\n' >"$r/tests/t.sh"
git -C "$r" add -A
git -C "$r" commit -q -m add
confirmed "$r" behaviour through scripts/se "Through." --guards "link/t.sh::holds"
git -C "$r" rm -q link tests/t.sh
git -C "$r" commit -q -m drop
run "$r" check --json
assert_eq "C12.25 a guard through a linked folder, added and removed on the branch, is removed" \
  "$rc $(jget '[g["guard"] for g in d["removed_guards"]]')" "1 ['link/t.sh::holds']"
r=$(newrepo c1225b)
ln -s tests "$r/link"
git -C "$r" add -A
git -C "$r" commit -q -m link
git -C "$r" checkout -q -b work
printf 'holds\n' >"$r/tests/t.sh"
git -C "$r" add -A
git -C "$r" commit -q -m add
confirmed "$r" behaviour through scripts/se "Through." --guards "link/t.sh::holds"
git -C "$r" rm -q tests/t.sh
git -C "$r" commit -q -m drop
run "$r" check --json
assert_eq "C12.25 a link there from the start, its target added and removed, counts too" \
  "$rc $(jget '[g["guard"] for g in d["removed_guards"]]')" "1 ['link/t.sh::holds']"

# ---- usage
run "$tmpdir" --help
assert_eq "--help exits 0" "$rc" 0
assert_contains "--help shows the verbs" "$out" "facts close"
run "$tmpdir"
assert_eq "no arguments shows usage and exits 0" "$rc $(printf '%s' "$out" | grep -c 'facts close')" "0 1"
run "$tmpdir" nonsense
assert_eq "an unknown verb exits 2 with one line" "$rc $(lines "$err")" "2 1"

# ---- C12.27 a guard that was on the base branch and is gone there too
r=$(newrepo c1227)
confirmed "$r" behaviour by-file scripts/se "Kept by a file." --guards tests/guard.sh
confirmed "$r" behaviour by-text scripts/se "Kept by a text." --guards "scripts/se-old::old"
confirmed "$r" behaviour elsewhere scripts/se "Its test is in another worktree." \
  --guards "tests/guard.sh::keeps the backup"
git -C "$r" rm -q tests/guard.sh
printf 'new\n' >"$r/scripts/se-old"
git -C "$r" commit -q -a -m "drop the tests, past the pull request step"
lost=$(git -C "$r" rev-parse --short HEAD)
run "$r" check
assert_eq "C12.27 on the base branch itself a lost guard fails" "$rc" 1
git -C "$r" checkout -q -b later
printf 'more\n' >>"$r/scripts/se"
git -C "$r" commit -q -a -m "unrelated work"
run "$r" check
assert_eq "C12.27 a later branch fails on a guard lost on the base branch" "$rc" 1
assert_contains "C12.27 the plain output says where it was lost" "$out" \
  "FAIL by-file: guard tests/guard.sh: it was on the base branch and was removed there (commit $lost)"
assert_contains "C12.27 a text guard lost there is named too" "$out" \
  "FAIL by-text: guard scripts/se-old::old: it was on the base branch and was removed there (commit $lost)"
assert_not_contains "C12.27 it is not called not on this branch" "$out" "by-file: guard tests/guard.sh: not on this branch"
run "$r" check --json
assert_eq "C12.27 the JSON lists them under lost_on_base, with the commit" \
  "$rc $(jget '([(g["id"], g["guard"], g["why"], g["commit"]) for g in d["lost_on_base"]], d["removed_guards"], d["not_on_branch"])')" \
  "1 ([('by-file', 'tests/guard.sh', 'file', '$lost'), ('by-text', 'scripts/se-old::old', 'text', '$lost'), ('elsewhere', 'tests/guard.sh::keeps the backup', 'file', '$lost')], [], [])"
r=$(newrepo c1227b)
confirmed "$r" behaviour new-file scripts/se "A." --guards tests/guard.sh
python3 - "$r/.se/knowledge/new-file.md" <<'EOF'
import sys
p = sys.argv[1]
s = open(p).read().replace('["tests/guard.sh"]', '["tests/never.sh", "tests/guard.sh::words never written", "scripts/se::words never written"]', 1)
open(p, "w").write(s)
EOF
git -C "$r" checkout -q -b later
run "$r" check --json
assert_eq "C12.27 a file or a text the base branch never had stays a note" \
  "$rc $(jget '(d["lost_on_base"], [g["guard"] for g in d["not_on_branch"]])')" \
  "0 ([], ['tests/never.sh', 'tests/guard.sh::words never written', 'scripts/se::words never written'])"
r=$(newrepo c1227c)
confirmed "$r" behaviour back scripts/se "Back." --guards tests/guard.sh --guards "scripts/se-old::old"
git -C "$r" rm -q tests/guard.sh
printf 'new\n' >"$r/scripts/se-old"
git -C "$r" commit -q -a -m "drop them"
git -C "$r" branch forked-then
mkdir -p "$r/tests"
printf 'keeps the backup\n' >"$r/tests/guard.sh"
printf 'old\n' >"$r/scripts/se-old"
git -C "$r" add -A
git -C "$r" commit -q -m "put them back"
git -C "$r" checkout -q forked-then
run "$r" check --json
assert_eq "C12.27 a guard the base branch has again is not lost, only not on this branch" \
  "$rc $(jget '(d["lost_on_base"], [g["guard"] for g in d["not_on_branch"]])')" \
  "0 ([], ['tests/guard.sh', 'scripts/se-old::old'])"
# ---- C19.2 dropped long ago on the base branch, written again only in another worktree
r=$(newrepo c192)
git -C "$r" rm -q tests/guard.sh
GIT_COMMITTER_DATE="2026-01-01T12:00:00+0000" git -C "$r" commit -q -m "an old test, dropped long ago"
dropped=$(git -C "$r" rev-parse --short HEAD)
a="$tmpdir/c192-a"
git -C "$r" worktree add -q "$a" -b a
mkdir -p "$a/tests"
printf 'keeps the backup\n' >"$a/tests/guard.sh"
confirmed "$a" behaviour reborn scripts/se "Guarded by a test of the same name, written later." --guards tests/guard.sh
run "$a" check
assert_eq "C19.2 the worktree that has the new test passes" "$rc" 0
git -C "$r" checkout -q -b unrelated
run "$r" check --json
assert_eq "C19.2 any other branch fails it as lost on the base branch" \
  "$rc $(jget '([(g["guard"], g["commit"]) for g in d["lost_on_base"]], d["not_on_branch"])')" \
  "1 ([('tests/guard.sh', '$dropped')], [])"
git -C "$r" checkout -q main
mkdir -p "$r/tests"
printf 'keeps the backup\n' >"$r/tests/guard.sh"
git -C "$r" add -A
git -C "$r" commit -q -m "the base branch has it again"
git -C "$r" checkout -q unrelated
run "$r" check --json
assert_eq "C19.2 once the base branch has it again it is only a note" \
  "$rc $(jget '(d["lost_on_base"], [g["guard"] for g in d["not_on_branch"]])')" "0 ([], ['tests/guard.sh'])"

# ---- C19.1 a removal dated before the item was recorded, merged by fast-forward
r=$(newrepo c191)
confirmed "$r" behaviour by-file scripts/se "Kept by a file." --guards tests/guard.sh
confirmed "$r" behaviour by-text scripts/se "Kept by a text." --guards "scripts/se-old::old"
git -C "$r" checkout -q -b side
git -C "$r" rm -q tests/guard.sh
printf 'new\n' >"$r/scripts/se-old"
GIT_AUTHOR_DATE="2026-01-01T12:00:00+0000" GIT_COMMITTER_DATE="2026-01-01T12:00:00+0000" \
  git -C "$r" commit -q -a -m "dropped before the items were recorded"
lost=$(git -C "$r" rev-parse --short HEAD)
git -C "$r" checkout -q main
git -C "$r" merge -q --ff-only side
run "$r" check
assert_eq "C19.1 an old-dated removal fails on the base branch" "$rc" 1
git -C "$r" checkout -q -b later
printf 'more\n' >>"$r/scripts/se"
git -C "$r" commit -q -a -m "unrelated work"
run "$r" check
assert_eq "C19.1 and on a later branch" "$rc" 1
assert_contains "C19.1 the commit that removed the file is named" "$out" \
  "FAIL by-file: guard tests/guard.sh: it was on the base branch and was removed there (commit $lost)"
assert_contains "C19.1 a text guard the same way" "$out" \
  "FAIL by-text: guard scripts/se-old::old: it was on the base branch and was removed there (commit $lost)"
run "$r" check --json
assert_eq "C19.1 the JSON lists them under lost_on_base" \
  "$rc $(jget '([(g["id"], g["guard"], g["commit"]) for g in d["lost_on_base"]], d["not_on_branch"])')" \
  "1 ([('by-file', 'tests/guard.sh', '$lost'), ('by-text', 'scripts/se-old::old', '$lost')], [])"

# ---- C19.3 guard --keep drops what check fails, on the same store
run "$r" guard by-file --keep --guards scripts/se --why "the test was dropped"
assert_eq "C19.3 guard --keep drops a guard lost by a commit dated before the item, and says so" \
  "$rc $out" "0 changed the guards of by-file; dropped tests/guard.sh"
run "$r" list --json
assert_eq "C19.3 the dropped guard is gone from the item" \
  "$(jget '[i["guards"] for i in d["items"] if i["id"] == "by-file"][0]')" "['scripts/se']"

# ---- C19.4 a guard reached through a linked folder, lost on the base branch
r=$(newrepo c194)
git -C "$r" rm -q tests/guard.sh
mkdir -p "$r/real"
printf 'keeps\n' >"$r/real/t.sh"
ln -s real "$r/tests"
git -C "$r" add -A
git -C "$r" commit -q -m "tests is a link to real"
confirmed "$r" behaviour by-file scripts/se "Kept by a file." --guards tests/t.sh
confirmed "$r" behaviour by-text scripts/se "Kept by a text." --guards "tests/t.sh::keeps"
git -C "$r" rm -q real/t.sh
git -C "$r" commit -q -m "drop the test"
lost=$(git -C "$r" rev-parse --short HEAD)
git -C "$r" checkout -q -b later
printf 'more\n' >>"$r/scripts/se"
git -C "$r" commit -q -a -m "unrelated work"
run "$r" check --json
assert_eq "C19.4 file and text guard through the link are lost on the base branch, with the commit" \
  "$rc $(jget '([(g["id"], g["guard"], g["commit"]) for g in d["lost_on_base"]], d["not_on_branch"])')" \
  "1 ([('by-file', 'tests/t.sh', '$lost'), ('by-text', 'tests/t.sh::keeps', '$lost')], [])"
r=$(newrepo c194b)
confirmed "$r" behaviour older scripts/se "Older than the link." --guards tests/guard.sh
git -C "$r" rm -q tests/guard.sh
git -C "$r" commit -q -m "drop the test"
lost=$(git -C "$r" rev-parse --short HEAD)
mkdir -p "$r/real"
printf 'x\n' >"$r/real/other"
ln -s real "$r/tests"
git -C "$r" add -A
git -C "$r" commit -q -m "tests becomes a link"
git -C "$r" checkout -q -b later
run "$r" check --json
assert_eq "C19.4 a test dropped before its folder became a link is still lost" \
  "$rc $(jget '[(g["guard"], g["commit"]) for g in d["lost_on_base"]]')" "1 [('tests/guard.sh', '$lost')]"
r=$(newrepo c195)
confirmed "$r" behaviour outward scripts/se "Its folder later became a link that leaves the checkout." --guards tests/guard.sh
git -C "$r" rm -q tests/guard.sh
git -C "$r" commit -q -m "drop the test"
lost=$(git -C "$r" rev-parse --short HEAD)
ln -s ../outside "$r/tests"
git -C "$r" add -A
git -C "$r" commit -q -m "tests becomes a link that leaves the checkout"
git -C "$r" checkout -q -b later
run "$r" check --json
assert_eq "C19.5 a guard whose folder now links out of the checkout is still found lost" \
  "$rc $(jget '[(g["guard"], g["commit"]) for g in d["lost_on_base"]]')" "1 [('tests/guard.sh', '$lost')]"

# ---- C20.9 a repository named by GIT_DIR, with no .git entry in its work tree
r=$(newrepo c209)
mv "$r/.git" "$tmpdir/c209-elsewhere.git"
(cd "$r" && GIT_DIR="$tmpdir/c209-elsewhere.git" GIT_WORK_TREE="$r" "$facts" add --kind pitfall --id named \
  --about scripts/se --evidence "owner 2026-01-02" "Found through GIT_DIR.") >"$tmpdir/out" 2>"$tmpdir/err"
assert_eq "C20.9 add works in a work tree whose git folder GIT_DIR names" "$? $(cat "$tmpdir/err")" "0 "
assert_eq "C20.9 and the item is stored in that work tree" "$(ls "$r/.se/knowledge")" "named.md"

# ---- C12.32 a relative about or guards path is read from the current folder, as about reads it
r=$(newrepo c1232)
run "$r/scripts" add --kind pitfall --id from-sub --about se --about './*.sh' --about '../tests/**' \
  --evidence "owner 2026-01-02" "Added from a subfolder."
assert_eq "C12.32 add from a subfolder exits 0" "$rc" 0
run "$r" list --json
assert_eq "C12.32 about entries are stored from the top of the checkout" \
  "$(jget 'd["items"][0]["about"]')" "['scripts/se', 'scripts/*.sh', 'tests/**']"
run "$r" confirm from-sub
run "$r/scripts" about se --json
assert_eq "C12.32 the same word finds it from the same folder" "$(ids)" from-sub
run "$r" about scripts/se --json
assert_eq "C12.32 and its full path finds it from the top" "$(ids)" from-sub
run "$r/tests" add --kind behaviour --id guarded-sub --about guard.sh --guards guard.sh \
  --guards "./guard.sh::keeps" --guards "../scripts/se" --evidence "owner 2026-01-02" "Guarded from a subfolder."
run "$r/tests" confirm guarded-sub
assert_eq "C12.32 guards typed in a subfolder are found there" "$rc" 0
run "$r" list --json
assert_eq "C12.32 guards are stored from the top of the checkout" \
  "$(jget '[i["guards"] for i in d["items"] if i["id"] == "guarded-sub"][0]')" \
  "['tests/guard.sh', 'tests/guard.sh::keeps', 'scripts/se']"
run "$r/tests" guard guarded-sub --guards "../scripts/se::se" --why "moved"
run "$r" list --json
assert_eq "C12.32 the guard verb reads them the same way" \
  "$rc $(jget '[i["guards"] for i in d["items"] if i["id"] == "guarded-sub"][0]')" "0 ['scripts/se::se']"
run "$r/scripts" add --kind pitfall --id outside --about '../../x' --evidence "owner 2026-01-02" "Outside."
assert_eq "C12.32 a relative path that leaves the checkout is refused" "$rc $(lines "$err")" "2 1"
run "$r/scripts" add --kind pitfall --id a-folder --about ../tests --evidence "owner 2026-01-02" "A folder."
assert_contains "C12.32 a folder is still refused, with its path from the top" "$rc $err" "2 facts: about entry '../tests' names a folder; write tests/**"
run "$r/scripts" add --kind pitfall --id not-a-folder --about tests --evidence "owner 2026-01-02" "No scripts/tests."
assert_eq "C12.32 a name that is a folder only at the top is not one from here" "$rc" 0

printf 'RESULT pass=%s fail=%s\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
