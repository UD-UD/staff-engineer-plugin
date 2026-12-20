#!/bin/bash
# Exercises hooks/scripts/confirm-guard.sh: feed it the JSON shape Claude
# Code's PreToolUse hook sends on stdin, parse what it prints with python3 and
# assert on fields. The hook must always exit 0; "ask" is how it prompts.
set -u

here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/.." && pwd)"
guard="$root/hooks/scripts/confirm-guard.sh"

pass=0
fail=0

ok() { pass=$((pass + 1)); printf 'ok - %s\n' "$1"; }
notok() { fail=$((fail + 1)); printf 'not ok - %s\n' "$1"; }

assert_eq() { # desc expected actual
  if [ "$2" = "$3" ]; then ok "$1"; else notok "$1 (expected [$2], got [$3])"; fi
}

# Fixture commits must not depend on the owner's git config.
export GIT_AUTHOR_NAME=T GIT_AUTHOR_EMAIL=t@example.com
export GIT_COMMITTER_NAME=T GIT_COMMITTER_EMAIL=t@example.com
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null

out=""
rc=0
# run_guard cmd [cwd]: sets $out (stdout) and $rc (exit code).
run_guard() {
  out=$(python3 - "$1" "${2:-}" <<'PY' | /bin/bash "$guard" 2>/dev/null
import json, sys
cmd, cwd = sys.argv[1], sys.argv[2]
d = {"tool_input": {"command": cmd}}
if cwd:
    d["cwd"] = cwd
print(json.dumps(d))
PY
  ); rc=$?
}

# jget path: read a dotted path from $out as JSON; "<none>" if absent/unparseable.
jget() {
  printf '%s' "$out" | python3 -c '
import json, sys
try:
    v = json.load(sys.stdin)
    for k in sys.argv[1].split("."):
        v = v[k]
    print(v)
except Exception:
    print("<none>")
' "$1"
}

expect_ask() { # desc cmd cwd
  run_guard "$2" "$3"
  assert_eq "$1: exit 0" 0 "$rc"
  assert_eq "$1: asks" ask "$(jget hookSpecificOutput.permissionDecision)"
}
expect_quiet() { # desc cmd cwd
  run_guard "$2" "$3"
  assert_eq "$1: exit 0" 0 "$rc"
  assert_eq "$1: prints nothing" "" "$out"
}

tmpdir=$(mktemp -d)
trap 'rm -rf "$tmpdir"' EXIT

mkrepo() { # dir json-or-empty
  mkdir -p "$1/docs/architecture"
  git -C "$1" init -q -b main
  if [ -n "$2" ]; then printf '%s' "$2" > "$1/docs/architecture/guards.json"; fi
  git -C "$1" add -A 2>/dev/null
  git -C "$1" commit -q --allow-empty -m init
}

cfg_main='{"confirm":[
 {"match":"pnpm deploy:dev","env":"dev","why":"Deploys the worker to dev"},
 {"match":"wrangler deploy*--env production","env":"prod"}
]}'

# --- no config --------------------------------------------------------------
norepo="$tmpdir/noconf"
mkrepo "$norepo" ""
expect_quiet "no guards.json" "pnpm deploy:dev" "$norepo"

# --- matching, exact reason -------------------------------------------------
repo="$tmpdir/repo"
mkrepo "$repo" "$cfg_main"
run_guard "pnpm deploy:dev" "$repo"
assert_eq "ask with why: exit 0" 0 "$rc"
assert_eq "ask with why: decision" ask "$(jget hookSpecificOutput.permissionDecision)"
assert_eq "ask with why: event name" PreToolUse "$(jget hookSpecificOutput.hookEventName)"
assert_eq "ask with why: reason" 'se: this command touches DEV. Matched "pnpm deploy:dev": Deploys the worker to dev. Run it?' "$(jget hookSpecificOutput.permissionDecisionReason)"

run_guard "wrangler deploy --env production" "$repo"
assert_eq "ask without why: reason" 'se: this command touches PROD. Matched "wrangler deploy*--env production". Run it?' "$(jget hookSpecificOutput.permissionDecisionReason)"

# --- word-edge rule: matches ------------------------------------------------
expect_ask "match inside cd && ..." "cd app && pnpm deploy:dev" "$repo"
expect_ask "match before semicolon" "npx pnpm deploy:dev;" "$repo"
expect_ask "match in \$(...)" 'echo $(pnpm deploy:dev)' "$repo"
expect_ask "match after path prefix" "/usr/local/bin/pnpm deploy:dev" "$repo"
expect_ask "match with extra spaces" "pnpm   deploy:dev" "$repo"
expect_ask "match across a tab" "pnpm	deploy:dev" "$repo"

# --- word-edge rule: non-matches --------------------------------------------
expect_quiet "pnpm deploy:development no match" "pnpm deploy:development" "$repo"
expect_quiet "xpnpm deploy:dev no match" "xpnpm deploy:dev" "$repo"
expect_quiet "pnpm deploy:dev-2 no match" "pnpm deploy:dev-2" "$repo"
expect_quiet "pnpm deploy:dev.x no match" "pnpm deploy:dev.x" "$repo"
expect_quiet "wrong case no match" "PNPM deploy:dev" "$repo"

mkrepo "$tmpdir/shortrepo" '{"confirm":[{"match":"pnpm deploy","env":"dev"}]}'
expect_quiet "pnpm deploy does not match pnpm deploy:dev" "pnpm deploy:dev" "$tmpdir/shortrepo"
expect_ask "pnpm deploy matches pnpm deploy" "pnpm deploy" "$tmpdir/shortrepo"

# --- wildcard ---------------------------------------------------------------
expect_ask "wildcard matches" "wrangler deploy --minify --env production" "$repo"
expect_quiet "wildcard does not match dev" "wrangler deploy --env dev" "$repo"
expect_ask "wildcard spans newline" "wrangler deploy \\
  --env production" "$repo"

# --- several entries --------------------------------------------------------
mkrepo "$tmpdir/two" '{"confirm":[
 {"match":"wrangler deploy","env":"prod","why":"Default target is production"},
 {"match":"wrangler deploy*--env dev","env":"dev"}
]}'
run_guard "wrangler deploy --env dev" "$tmpdir/two"
assert_eq "two envs: reason" 'se: this command touches PROD, DEV. Matched "wrangler deploy": Default target is production; "wrangler deploy*--env dev". Run it?' "$(jget hookSpecificOutput.permissionDecisionReason)"
assert_eq "two envs: exit 0" 0 "$rc"

mkrepo "$tmpdir/same" '{"confirm":[
 {"match":"make ship","env":"dev"},
 {"match":"make ship*now","env":"Dev","why":"fast"}
]}'
run_guard "make ship now" "$tmpdir/same"
assert_eq "same env named once" 'se: this command touches DEV. Matched "make ship"; "make ship*now": fast. Run it?' "$(jget hookSpecificOutput.permissionDecisionReason)"

# --- cwd variations ---------------------------------------------------------
mkdir -p "$repo/src/deep"
expect_ask "cwd in subfolder" "pnpm deploy:dev" "$repo/src/deep"

wt="$tmpdir/linked"
git -C "$repo" worktree add -q -b feat "$wt" 2>/dev/null
expect_ask "cwd in linked worktree" "pnpm deploy:dev" "$wt"

plain="$tmpdir/plain"
mkdir -p "$plain"
expect_quiet "cwd not in a git repo" "pnpm deploy:dev" "$plain"

# --- broken config ----------------------------------------------------------
check_warning() { # desc
  assert_eq "$1: exit 0" 0 "$rc"
  assert_eq "$1: no ask" "<none>" "$(jget hookSpecificOutput.permissionDecision)"
  case "$(jget systemMessage)" in
    *docs/architecture/guards.json*) ok "$1: systemMessage names guards.json" ;;
    *) notok "$1: systemMessage names guards.json (got [$(jget systemMessage)])" ;;
  esac
  assert_eq "$1: additionalContext equals systemMessage" "$(jget systemMessage)" "$(jget hookSpecificOutput.additionalContext)"
  assert_eq "$1: event name" PreToolUse "$(jget hookSpecificOutput.hookEventName)"
}

mkrepo "$tmpdir/badjson" '{ not json'
run_guard "pnpm deploy:dev" "$tmpdir/badjson"
check_warning "invalid JSON"

mkrepo "$tmpdir/toplist" '[{"match":"pnpm deploy:dev","env":"dev"}]'
run_guard "pnpm deploy:dev" "$tmpdir/toplist"
check_warning "top-level list"

mkrepo "$tmpdir/notlist" '{"confirm":{"match":"pnpm deploy:dev","env":"dev"}}'
run_guard "pnpm deploy:dev" "$tmpdir/notlist"
check_warning "confirm not a list"

mkrepo "$tmpdir/oneBad" '{"confirm":[
 {"match":"pnpm deploy:dev"},
 {"match":"make ship","env":"prod"}
]}'
run_guard "make ship" "$tmpdir/oneBad"
assert_eq "bad+valid, valid match: exit 0" 0 "$rc"
assert_eq "bad+valid, valid match: asks" ask "$(jget hookSpecificOutput.permissionDecision)"
assert_eq "bad+valid, valid match: reason" 'se: this command touches PROD. Matched "make ship". Run it?' "$(jget hookSpecificOutput.permissionDecisionReason)"
case "$(jget systemMessage)" in
  *"confirm entry 1"*) ok "bad+valid, valid match: warning names confirm entry 1" ;;
  *) notok "bad+valid, valid match: warning names confirm entry 1 (got [$(jget systemMessage)])" ;;
esac
run_guard "ls -la" "$tmpdir/oneBad"
assert_eq "bad+valid, unrelated: exit 0" 0 "$rc"
assert_eq "bad+valid, unrelated: no ask" "<none>" "$(jget hookSpecificOutput.permissionDecision)"
case "$(jget systemMessage)" in
  *"confirm entry 1"*) ok "bad+valid, unrelated: warning names confirm entry 1" ;;
  *) notok "bad+valid, unrelated: warning names confirm entry 1 (got [$(jget systemMessage)])" ;;
esac

mkrepo "$tmpdir/nokey" '{"placeholders":{"a":"b"}}'
expect_quiet "no confirm key" "pnpm deploy:dev" "$tmpdir/nokey"

# --- degenerate input -------------------------------------------------------
expect_quiet "empty command" "" "$repo"

out=$(printf 'this is not json' | /bin/bash "$guard" 2>/dev/null); rc=$?
assert_eq "non-JSON stdin: exit 0" 0 "$rc"
assert_eq "non-JSON stdin: prints nothing" "" "$out"

out=$(printf '' | /bin/bash "$guard" 2>/dev/null); rc=$?
assert_eq "empty stdin: exit 0" 0 "$rc"
assert_eq "empty stdin: prints nothing" "" "$out"

# --- 200 KB command goes through stdin, not argv ----------------------------
out=$(python3 - "$repo" <<'PY' | /bin/bash "$guard" 2>/dev/null
import json, sys
cmd = ("echo padding; " * 15000) + "pnpm deploy:dev"
assert len(cmd) > 200000
print(json.dumps({"tool_input": {"command": cmd}, "cwd": sys.argv[1]}))
PY
); rc=$?
assert_eq "200 KB command: exit 0" 0 "$rc"
assert_eq "200 KB command: asks" ask "$(jget hookSpecificOutput.permissionDecision)"

# --- registration -----------------------------------------------------------
reg=$(python3 - "$root/hooks/hooks.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
for e in d["hooks"]["PreToolUse"]:
    if e.get("matcher") == "Bash" and any("confirm-guard.sh" in h.get("command", "") for h in e["hooks"]):
        print("yes"); break
else:
    print("no")
PY
)
assert_eq "hooks.json registers confirm-guard.sh on Bash" yes "$reg"

# --- spaces around the wildcard ---------------------------------------------
# "a * b" must also match the shortest form, where nothing sits in between.
mkrepo "$tmpdir/spaced" '{"confirm":[{"match":"wrangler deploy * --env production","env":"prod"}]}'
expect_ask "spaced wildcard matches the shortest form" "wrangler deploy --env production" "$tmpdir/spaced"
expect_ask "spaced wildcard matches with flags between" "wrangler deploy --minify --env production" "$tmpdir/spaced"
expect_quiet "spaced wildcard still needs both ends" "wrangler deploy --env dev" "$tmpdir/spaced"

# --- line continuation ------------------------------------------------------
# The shell joins "\<newline>" before it runs anything, so a literal match
# must see through it too.
mkrepo "$tmpdir/cont" '{"confirm":[{"match":"terraform apply -auto-approve","env":"prod"}]}'
expect_ask "backslash-newline inside a literal match" "terraform apply \\
  -auto-approve" "$tmpdir/cont"

# --- a worktree whose branch predates guards.json ---------------------------
# setup writes the file in the main checkout; a worktree cut earlier has no
# copy, and a deploy from it touches the same environment.
old="$tmpdir/oldmain"; mkrepo "$old" ''
oldwt="$tmpdir/oldmain-wt"
git -C "$old" worktree add -q -b earlier "$oldwt" 2>/dev/null
printf '%s' '{"confirm":[{"match":"pnpm deploy:dev","env":"dev"}]}' > "$old/docs/architecture/guards.json"
expect_ask "worktree without the file falls back to the main checkout's" "pnpm deploy:dev" "$oldwt"
assert_eq "fallback reason names the environment" 'se: this command touches DEV. Matched "pnpm deploy:dev". Run it?' "$(jget hookSpecificOutput.permissionDecisionReason)"
mkdir -p "$oldwt/sub"
expect_ask "fallback also from a subfolder of the worktree" "pnpm deploy:dev" "$oldwt/sub"

# The worktree's own file wins when it has one.
mkdir -p "$oldwt/docs/architecture"
printf '%s' '{"confirm":[{"match":"pnpm deploy:stage","env":"staging"}]}' > "$oldwt/docs/architecture/guards.json"
expect_quiet "worktree's own file replaces the main checkout's" "pnpm deploy:dev" "$oldwt"
expect_ask "worktree's own file is the one read" "pnpm deploy:stage" "$oldwt"

printf 'RESULT pass=%d fail=%d\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
