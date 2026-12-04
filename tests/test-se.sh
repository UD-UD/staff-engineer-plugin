#!/bin/bash
# Fixture-driven checks of every scripts/se subcommand. Builds a throwaway git
# repo (+ one linked worktree) under mktemp, drives `se` against it, and
# tears the fixture down again. Never modifies scripts/se; only ever runs it.
set -u
# The suite must not inherit what the README tells the owner to set: a cloud
# session's CLAUDE_CODE_REMOTE=true sends every local-mode case down the cloud
# path, SE_CODEX=off silences the codex cases, and GIT_AUTHOR_*/GIT_COMMITTER_*
# override the fixtures' own commit identities. Cases that need one set it.
unset CLAUDE_CODE_REMOTE SE_CODEX \
  GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL

here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/.." && pwd)"
se="$root/scripts/se"

pass=0
fail=0

ok() { pass=$((pass + 1)); printf 'ok - %s\n' "$1"; }
notok() { fail=$((fail + 1)); printf 'not ok - %s\n' "$1"; }

assert_exit() { # desc expected actual
  if [ "$2" = "$3" ]; then ok "$1"; else notok "$1 (expected exit $2, got $3)"; fi
}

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

assert_true() { # desc [ test-expr result ]
  if [ "$2" = "0" ]; then ok "$1"; else notok "$1"; fi
}

tmpdir=$(mktemp -d)
trap 'rm -rf "$tmpdir"' EXIT

# --- fixture: main repo -----------------------------------------------------
main="$tmpdir/main"
mkdir -p "$main"
git -C "$main" init -q -b main
git -C "$main" config user.email test@example.com
git -C "$main" config user.name Test

printf '# fixture\n' > "$main/README.md"
{
  printf '.env\n'
  printf 'pc-ran\n'
  printf 'scratchpad/\n'
  printf 'shared-dir\n'
  printf 'node_modules/\n'
  printf '.data/\n'
} > "$main/.gitignore"

sentinel="$tmpdir/predelete-sentinel"
checkcanary="$tmpdir/check-canary-$$"
mkdir -p "$main/docs/architecture"
cat > "$main/docs/architecture/worktree.json" <<EOF
{
  "copy": [
    {"path": ".env", "required": true, "why": "local secret needed for dev"}
  ],
  "symlink": [
    {"path": "shared-dir", "why": "heavy shared dependency dir"}
  ],
  "postCreate": [
    {"run": "touch pc-ran", "why": "marks postCreate ran"}
  ],
  "preDelete": [
    {"run": "touch $sentinel", "why": "marks preDelete ran"},
    {"check": "touch $checkcanary", "why": "must never execute - prose only"}
  ],
  "baseline": [
    {"run": "true", "why": "always passes"},
    {"run": "false", "why": "always fails"}
  ]
}
EOF

git -C "$main" add -A
git -C "$main" commit -q -m init

# Untracked/gitignored content that lives only in the main checkout's
# working directory — sync sources, plus a marker main "already has" so it
# isn't mistaken for something unique to the worktree later.
echo "SECRET=1" > "$main/.env"
mkdir -p "$main/shared-dir"
echo "shared" > "$main/shared-dir/file.txt"
touch "$main/pc-ran"

# --- fixture: a worktree on a feature branch --------------------------------
mkdir -p "$main/.claude/worktrees"
feat="$main/.claude/worktrees/feat-x"
git -C "$main" worktree add -q -b feat-x "$feat" main

# ============================================================ se (status) ==
emptyhome=$(mktemp -d)
out=$(cd "$main" && HOME="$emptyhome" "$se")
rc=$?
assert_exit "se status exits 0" 0 "$rc"
assert_contains "se status prints a BRANCH header" "$out" "BRANCH"

# resume list is a numbered menu grouped under a heading per checkout, so its
# rows sit one level in. Non-interactive runs (stdin/stdout not a tty, as
# every `$(...)` capture in this suite is) never prompt.
assert_contains "se status numbers resume line 1" "$out" "    1  cd "
assert_contains "se status numbers resume line 2" "$out" "    2  cd "
assert_not_contains "se status (non-interactive) does not print the picker prompt" "$out" "Join ["

out=$(cd "$main" && HOME="$emptyhome" SE_NO_PROMPT=1 "$se")
rc=$?
assert_exit "SE_NO_PROMPT=1 se exits 0" 0 "$rc"
assert_contains "SE_NO_PROMPT=1 se numbers resume line 1" "$out" "    1  cd "
assert_not_contains "SE_NO_PROMPT=1 se does not print the picker prompt" "$out" "Join ["

rm -rf "$emptyhome"

# --- session lookup: Claude Code's path encoding flattens more than / and . -
# A worktree with a `+` in its name is stored with the `+` as `-`, so a naive
# tr '/.' '--' misses its transcripts and the board wrongly calls it fresh.
plushome=$(mktemp -d)
plusfeat="$main/.claude/worktrees/feat+plus"
git -C "$main" worktree add -q -b feat-plus "$plusfeat" main
# git reports the fully resolved path (macOS /var -> /private/var), and that
# is what se encodes, so the fixture has to use the same form.
plusreal=$(cd "$plusfeat" && pwd -P)
loose=$(printf '%s' "$plusreal" | sed 's/[^A-Za-z0-9]/-/g')
mkdir -p "$plushome/.claude/projects/$loose"
printf '{"type":"ai-title","aiTitle":"Plus named worktree"}\n{"cwd":"%s"}\n' "$plusreal" \
  > "$plushome/.claude/projects/$loose/session-a.jsonl"

out=$(cd "$main" && HOME="$plushome" SE_NO_PROMPT=1 "$se")
assert_contains "session found despite + flattened in the stored path" "$out" "Plus named worktree"
assert_not_contains "the + worktree is not reported fresh" "$out" "$plusreal && claude    # no saved session"

# Same loose directory, but its transcript's cwd points somewhere else: the
# looser match must not be trusted, or two similarly-named worktrees would
# borrow each other's sessions.
printf '{"type":"ai-title","aiTitle":"Someone elses session"}\n{"cwd":"/somewhere/else"}\n' \
  > "$plushome/.claude/projects/$loose/session-a.jsonl"
out=$(cd "$main" && HOME="$plushome" SE_NO_PROMPT=1 "$se")
assert_not_contains "loose match rejected when the transcript cwd disagrees" "$out" "Someone elses session"

git -C "$main" worktree remove "$plusfeat"
git -C "$main" branch -D feat-plus >/dev/null 2>&1
rm -rf "$plushome"

# --- attribution: the folder holding a transcript is not where the work was -
# Claude Code stores a session's transcript in the project folder for the
# directory it was LAUNCHED from and never moves or copies it. Entering a
# worktree is recorded inline instead, as a `worktree-state` line naming the
# worktree; leaving writes the same record with a null payload. So a session
# filed under the main checkout may have done all its work in a worktree, and
# the board has to say so — and resume it there.
atthome=$(mktemp -d)
mainreal=$(cd "$main" && pwd -P)
featreal=$(cd "$feat" && pwd -P)
attmain="$atthome/.claude/projects/$(printf '%s' "$mainreal" | tr '/.' '--')"
attfeat="$atthome/.claude/projects/$(printf '%s' "$featreal" | tr '/.' '--')"
mkdir -p "$attmain" "$attfeat"

# Launched from main, entered the worktree, and left again before ending —
# the common shape: 9 of 10 real worktree sessions end back outside. The last
# NON-NULL record is what says where the work happened.
{
  printf '{"type":"ai-title","aiTitle":"Mobile work"}\n'
  printf '{"cwd":"%s"}\n' "$mainreal"
  printf '{"type":"worktree-state","sessionId":"sess-mobile","worktreeSession":{"originalCwd":"%s","worktreePath":"%s","worktreeName":"feat/x","worktreeBranch":"feat-x","originalBranch":"main"}}\n' "$mainreal" "$featreal"
  printf '{"cwd":"%s"}\n' "$featreal"
  printf '{"type":"worktree-state","sessionId":"sess-mobile","worktreeSession":null}\n'
} > "$attmain/sess-mobile.jsonl"

printf '{"type":"ai-title","aiTitle":"Plain main work"}\n{"cwd":"%s"}\n' "$mainreal" \
  > "$attmain/sess-plain.jsonl"
printf '{"type":"ai-title","aiTitle":"Own worktree session"}\n{"cwd":"%s"}\n' "$featreal" \
  > "$attfeat/sess-own.jsonl"

touch -t 202601030000 "$attfeat/sess-own.jsonl"
touch -t 202601020000 "$attmain/sess-mobile.jsonl"
touch -t 202601010000 "$attmain/sess-plain.jsonl"

out=$(cd "$main" && HOME="$atthome" SE_NO_PROMPT=1 "$se")

assert_contains "a session that entered a worktree resumes there, by id" \
  "$out" "cd $featreal && claude --resume sess-mobile"
assert_not_contains "it is not offered from the directory it was launched in" \
  "$out" "cd $mainreal && claude --resume sess-mobile"
assert_contains "the worktree's own session is still listed" \
  "$out" "cd $featreal && claude --resume sess-own"
assert_contains "a session that never left stays with its own checkout" \
  "$out" "cd $mainreal && claude --resume sess-plain"
assert_contains "the moved session says which checkout it started from" \
  "$out" "started from $(basename "$mainreal")"
assert_contains "resume rows are grouped under a heading naming the branch" \
  "$out" "$(printf '\n  feat-x\n')"
assert_contains "the base checkout gets its own group heading" \
  "$out" "$(printf '\n  main\n')"
# One code path for every resume: name the conversation, never trust file order.
assert_not_contains "resume no longer relies on --continue" "$out" "claude --continue"

# At most three sessions per checkout, newest first: a fourth is not offered.
for s in ancient older newer; do
  printf '{"type":"ai-title","aiTitle":"Filler %s"}\n{"cwd":"%s"}\n' "$s" "$mainreal" \
    > "$attmain/sess-$s.jsonl"
done
touch -t 202512310000 "$attmain/sess-ancient.jsonl"
touch -t 202601010100 "$attmain/sess-older.jsonl"
touch -t 202601010200 "$attmain/sess-newer.jsonl"
out=$(cd "$main" && HOME="$atthome" SE_NO_PROMPT=1 "$se")
assert_contains "the checkout's three newest sessions are offered" "$out" "sess-newer"
assert_not_contains "a fourth, older session is not offered" "$out" "sess-ancient"

# A worktree that has been torn down since the session ran: the recorded
# worktreePath matches no checkout, so the session falls back to the folder
# that stores it rather than vanishing from the board.
printf '{"type":"ai-title","aiTitle":"Gone worktree"}\n{"cwd":"%s"}\n{"type":"worktree-state","sessionId":"sess-gone","worktreeSession":{"originalCwd":"%s","worktreePath":"%s/.claude/worktrees/removed","worktreeName":"removed","worktreeBranch":"removed","originalBranch":"main"}}\n' \
  "$mainreal" "$mainreal" "$mainreal" > "$attfeat/sess-gone.jsonl"
touch -t 202601040000 "$attfeat/sess-gone.jsonl"
out=$(cd "$main" && HOME="$atthome" SE_NO_PROMPT=1 "$se")
assert_contains "a session naming a removed worktree stays where it is stored" \
  "$out" "cd $featreal && claude --resume sess-gone"
# The age comes from the transcript's mtime, read with `stat`, whose flags
# differ between BSD (macOS) and GNU (Linux, cloud sessions).
printf '%s' "$out" | grep -Eq "claude --resume sess-gone +# [0-9]+[mhd] · Gone worktree"
assert_true "a session's age reads as a number and a unit" "$?"

rm -rf "$atthome"

# --- a detached checkout has no branch to head its group with ---------------
# Groups are headed by branch so the list and the table share a key, but a
# detached checkout has no branch — fall back to its directory name rather
# than heading the group "(detached)", which names nothing.
dethome=$(mktemp -d)
detwt="$main/.claude/worktrees/det"
git -C "$main" worktree add -q --detach "$detwt" main
detreal=$(cd "$detwt" && pwd -P)
detdir="$dethome/.claude/projects/$(printf '%s' "$detreal" | tr '/.' '--')"
mkdir -p "$detdir"
printf '{"type":"ai-title","aiTitle":"Detached work"}\n{"cwd":"%s"}\n' "$detreal" \
  > "$detdir/sess-det.jsonl"

out=$(cd "$main" && HOME="$dethome" SE_NO_PROMPT=1 "$se")
assert_contains "a detached checkout heads its group with the directory name" \
  "$out" "$(printf '\n  det\n')"
assert_not_contains "a group is never headed \"(detached)\"" \
  "$out" "$(printf '\n  (detached)\n')"
assert_contains "its session is still resumable" "$out" "cd $detreal && claude --resume sess-det"

git -C "$main" worktree remove "$detwt"
rm -rf "$dethome"

# --- plan lookup: branch names contain characters the filename does not -----
# Claude Code's own worktrees produce branches like `worktree-fix+mobile`, but
# the plan file on disk has the `+` flattened. Looking only for the exact
# branch name misses a plan that is right there, and raises a false anomaly.
planhome=$(mktemp -d)
plusfeat2="$main/.claude/worktrees/feat+plus2"
git -C "$main" worktree add -q -b "feat+plus2" "$plusfeat2" main
mkdir -p "$plusfeat2/docs/plan"
printf '# plan\n\n## TODO\n- [x] 1. already done\n- [ ] 2. flattened plan step\n' \
  > "$plusfeat2/docs/plan/feat-plus2.md"

out=$(cd "$main" && HOME="$planhome" SE_NO_PROMPT=1 "$se")
assert_contains "plan found when the branch name flattens to the filename" \
  "$out" "flattened plan step"
assert_contains "its TODO progress is counted" "$out" "1/2"
assert_not_contains "no false missing-plan anomaly for a + branch" \
  "$out" "feat+plus2 — no plan file"

git -C "$main" worktree remove "$plusfeat2"
git -C "$main" branch -D "feat+plus2" >/dev/null 2>&1
rm -rf "$planhome"

# A branch with no plan of its own, cut from a base whose docs/plan/ holds one
# leftover plan, must not take that plan as its own. Filing finished plans
# into docs/plan/archive/ makes a lone leftover the normal case, and a cloud
# session on a fresh branch read its open step as its own next step.
inhrepo="$tmpdir/inherit"
git init -q -b main "$inhrepo"
git -C "$inhrepo" config user.email test@example.com
git -C "$inhrepo" config user.name Test
mkdir -p "$inhrepo/docs/plan"
printf '# plan\n\n## TODO\n- [x] 1. done\n- [ ] 2. tear down old-feature\n- [ ] 3. other\n' \
  > "$inhrepo/docs/plan/worktree-old-feature.md"
git -C "$inhrepo" add -A
git -C "$inhrepo" commit -q -m init
git -C "$inhrepo" worktree add -q -b new-work "$inhrepo/.claude/worktrees/new-work" main
inhhome=$(mktemp -d)
out=$(cd "$inhrepo" && HOME="$inhhome" SE_COLOR=never SE_NO_PROMPT=1 "$se" 2>&1)
assert_not_contains "a leftover plan on base is not a new branch's next step" \
  "$out" "tear down old-feature"
assert_not_contains "nor is its progress counted for the new branch" "$out" "1/3"
assert_contains "the new branch is told it has no plan" \
  "$out" "new-work — no plan file"
rm -rf "$inhhome"

# =================================================================== help ==
out=$(cd "$main" && "$se" help)
rc=$?
assert_exit "se help exits 0" 0 "$rc"
for sub in status env baseline teardown debt help; do
  assert_contains "se help mentions '$sub'" "$out" "$sub"
done
assert_contains "se help mentions SE_NO_PROMPT" "$out" "SE_NO_PROMPT"
assert_contains "se help mentions SE_COLOR" "$out" "SE_COLOR"
# The usage block ends itself rather than at a hardcoded line number, so
# growing it can neither truncate the help nor spill shell code into it.
assert_contains "se help prints through its last entry" "$out" "help              this text"
assert_not_contains "se help stops before the shell code" "$out" "set -u"

out=$(cd "$main" && "$se" bogus 2>&1)
rc=$?
assert_exit "se bogus exits 2" 2 "$rc"

# ================================================================= color ===
# $(...) capture never gives `se` a tty, so this is exactly the auto/off
# regression guard: no escape byte should ever leak into a piped/captured run.
esc=$(printf '\033')
colorhome=$(mktemp -d)

out_auto=$(cd "$main" && HOME="$colorhome" "$se")
assert_not_contains "default (auto, non-tty) output has no escape sequence" "$out_auto" "${esc}["

out_always=$(cd "$main" && HOME="$colorhome" SE_COLOR=always "$se")
assert_contains "SE_COLOR=always output has an escape sequence" "$out_always" "${esc}["

out_never=$(cd "$main" && HOME="$colorhome" SE_COLOR=never "$se")
assert_not_contains "SE_COLOR=never output has no escape sequence" "$out_never" "${esc}["

out_nocolor=$(cd "$main" && HOME="$colorhome" NO_COLOR=1 SE_COLOR=auto "$se")
assert_not_contains "NO_COLOR=1 SE_COLOR=auto output has no escape sequence" "$out_nocolor" "${esc}["

# Alignment regression: the colorized board, with escapes stripped, must be
# byte-identical to the plain one — this is the assertion that protects the
# table (printf pads by bytes; coloring before padding would corrupt it).
stripped_always=$(printf '%s\n' "$out_always" | sed "s/${esc}\[[0-9;]*m//g")
if [ "$out_auto" = "$stripped_always" ]; then
  ok "color does not change table alignment (stripped SE_COLOR=always == plain)"
else
  notok "color does not change table alignment (stripped SE_COLOR=always == plain)"
fi

rm -rf "$colorhome"

# =================================================================== env ===
# The agent sandbox: gitignored, so git never carries it into a new worktree,
# and nothing else creates it — `se baseline` only does so as a side effect of
# writing its report, and a worktree may never run one.
assert_true "the fresh worktree has no scratchpad/ before se env" \
  "$([ -d "$feat/scratchpad" ] && echo 1 || echo 0)"

out1=$(cd "$feat" && "$se" env)
rc1=$?
assert_exit "se env (first run) exits 0" 0 "$rc1"
assert_true "se env creates the scratchpad/ sandbox" "$([ -d "$feat/scratchpad" ] && echo 0 || echo 1)"
assert_contains "se env says it created the sandbox" "$out1" "scratchpad/: created"
assert_contains "se env copies .env (annotated object entry)" "$out1" "copy .env: done"
assert_true "se env leaves .env in the worktree" "$([ -f "$feat/.env" ] && echo 0 || echo 1)"
assert_contains "se env symlinks shared-dir (annotated object entry)" "$out1" "symlink shared-dir: done"
assert_true "se env leaves a real symlink for shared-dir" "$([ -L "$feat/shared-dir" ] && echo 0 || echo 1)"
assert_true "se env's postCreate hook creates pc-ran" "$([ -f "$feat/pc-ran" ] && echo 0 || echo 1)"

out2=$(cd "$feat" && "$se" env)
rc2=$?
assert_exit "se env (second run) exits 0" 0 "$rc2"
assert_contains "se env is idempotent (.env already present)" "$out2" "copy .env: already present"
assert_contains "se env is idempotent (shared-dir already present)" "$out2" "symlink shared-dir: already present"
assert_contains "se env is idempotent (scratchpad already present)" "$out2" "scratchpad/: already present"

# A checkout with no worktree.json still gets its sandbox — the scratchpad
# half runs before the config half can bail out. This is the common case:
# most repos never write a worktree.json at all.
nocfg="$tmpdir/nocfg"
mkdir -p "$nocfg"
git -C "$nocfg" init -q -b main
git -C "$nocfg" config user.email test@example.com
git -C "$nocfg" config user.name Test
printf 'scratchpad/\n' > "$nocfg/.gitignore"
printf '# fixture\n' > "$nocfg/README.md"
git -C "$nocfg" add -A
git -C "$nocfg" commit -q -m init

out=$(cd "$nocfg" && "$se" env)
rc=$?
assert_exit "se env with no worktree.json exits 0" 0 "$rc"
assert_true "se env creates scratchpad/ even with no worktree.json" \
  "$([ -d "$nocfg/scratchpad" ] && echo 0 || echo 1)"
assert_contains "se env reports it had nothing else to do" "$out" "nothing else to do"

# Not gitignored: still created, but said out loud on stderr. An un-ignored
# sandbox turns everything an agent writes into a spurious working change.
rm -rf "$nocfg/scratchpad"
printf '\n' > "$nocfg/.gitignore"
err=$(cd "$nocfg" && "$se" env 2>&1 >/dev/null)
assert_contains "se env warns when scratchpad/ is not gitignored" "$err" "NOT gitignored"
assert_true "se env creates it anyway" "$([ -d "$nocfg/scratchpad" ] && echo 0 || echo 1)"

# =============================================================== baseline ==
out=$(cd "$feat" && "$se" baseline)
rc=$?
assert_exit "se baseline exits 0" 0 "$rc"
pass_lines=$(printf '%s\n' "$out" | grep -cE '^PASS true ')
fail_lines=$(printf '%s\n' "$out" | grep -cE '^FAIL false ')
assert_true "se baseline prints one PASS line" "$([ "$pass_lines" -eq 1 ] && echo 0 || echo 1)"
assert_true "se baseline prints one FAIL line" "$([ "$fail_lines" -eq 1 ] && echo 0 || echo 1)"
assert_contains "se baseline prints why on a failing command" "$out" "always fails"
assert_true "se baseline writes scratchpad/baseline.md" "$([ -f "$feat/scratchpad/baseline.md" ] && echo 0 || echo 1)"

# =============================================================== teardown ==
# 1. nothing to show for it — refuse. feat-x has not diverged from main at
#    all, so git itself calls it merged while it is plainly not finished; the
#    missing completed plan is what holds the gate. The worktree is clean (the
#    files env/baseline left behind are all covered by .gitignore).
out=$(cd "$main" && "$se" teardown feat-x 2>&1)
rc=$?
assert_exit "se teardown refuses a branch with nothing to show for it" 1 "$rc"
assert_contains "the refusal explains it reads as a fresh branch" "$out" "no completed plan"
assert_true "worktree survives the refusal" "$([ -d "$feat" ] && echo 0 || echo 1)"

# 1b. genuinely unmerged — the other refusal, and the other message.
featU="$main/.claude/worktrees/feat-u"
git -C "$main" worktree add -q -b feat-u "$featU" main
touch "$featU/unmerged.txt"
git -C "$featU" add unmerged.txt
git -C "$featU" commit -q -m "feat-u: work main does not have"
out=$(cd "$main" && "$se" teardown feat-u 2>&1)
rc=$?
assert_exit "se teardown refuses a branch with unmerged commits" 1 "$rc"
assert_contains "the unmerged refusal names the reason" "$out" "not merged"
assert_true "the unmerged worktree survives" "$([ -d "$featU" ] && echo 0 || echo 1)"
git -C "$main" worktree remove "$featU"
git -C "$main" branch -D feat-u >/dev/null 2>&1

# 2. dirty — refuse, even though it would otherwise be mergeable.
echo junk > "$feat/junk.txt"
out=$(cd "$main" && "$se" teardown feat-x 2>&1)
rc=$?
assert_exit "se teardown refuses while dirty" 1 "$rc"
assert_contains "dirty refusal names the reason" "$out" "uncommitted changes"
rm -f "$feat/junk.txt"

# 3. merge it for real. Also drop rebuildable noise (node_modules) into the
#    worktree — excluded from the ignored-file gate, so it must not block
#    the successful teardown below.
printf 'change\n' >> "$feat/README.md"
git -C "$feat" add README.md
git -C "$feat" commit -q -m "feat: change"
git -C "$main" merge -q --no-ff -m "merge feat-x" feat-x >/dev/null

mkdir -p "$feat/node_modules/pkg"
echo "cache" > "$feat/node_modules/pkg/index.js"
# Per-checkout local state that main has too (a dev database). It is not
# unique, so the gate lets teardown proceed — but git cannot rmdir a
# non-empty directory, so leaving it here used to abort the removal after
# git had already unregistered the worktree.
mkdir -p "$feat/.data" "$main/.data"
echo "worktree db" > "$feat/.data/dev-shared.db"
echo "main db" > "$main/.data/dev-shared.db"
# Nested too: a monorepo's packages/*/node_modules is just as rebuildable,
# and must not read as a precious unique file.
mkdir -p "$feat/packages/app/node_modules/pkg"
echo "cache" > "$feat/packages/app/node_modules/pkg/index.js"

out=$(cd "$main" && "$se" teardown feat-x 2>&1)
rc=$?
assert_exit "se teardown succeeds once merged, clean, and free of unique ignored files" 0 "$rc"
assert_true "teardown removes the worktree directory" "$([ ! -d "$feat" ] && echo 0 || echo 1)"
assert_true "teardown deletes the branch" "$(git -C "$main" show-ref --verify -q refs/heads/feat-x && echo 1 || echo 0)"
assert_true "teardown's preDelete run entry executes (sentinel exists)" "$([ -f "$sentinel" ] && echo 0 || echo 1)"
assert_contains "teardown prints a manual-checks heading for check: entries" "$out" "manual checks (not run):"
assert_contains "teardown prints the check text verbatim" "$out" "touch $checkcanary"
assert_true "teardown never executes a check: entry" "$([ ! -e "$checkcanary" ] && echo 0 || echo 1)"
assert_contains "teardown says which local state it cleared" "$out" "clearing local state: .data"
assert_true "main's own local state is untouched" "$([ -f "$main/.data/dev-shared.db" ] && echo 0 || echo 1)"
assert_not_contains "teardown does not fail on a non-empty directory" "$out" "Directory not empty"

# ============================================== teardown: new hard gates ===
# feat-y: a config-declared `copy` file exists in the worktree and differs
# from main's copy — refuse, even though git itself sees the worktree as
# clean (the file is gitignored).
featY="$main/.claude/worktrees/feat-y"
git -C "$main" worktree add -q -b feat-y "$featY" main
cat > "$featY/docs/architecture/worktree.json" <<'EOF'
{"copy": [{"path": ".env", "required": true, "why": "local secret"}]}
EOF
git -C "$featY" add docs/architecture/worktree.json
git -C "$featY" commit -q -m "feat-y: config"
touch "$featY/feat-y-marker.txt"
git -C "$featY" add feat-y-marker.txt
git -C "$featY" commit -q -m "feat-y: marker"
git -C "$main" merge -q --no-ff -m "merge feat-y" feat-y >/dev/null

echo "DIFFERENT=1" > "$featY/.env"

out=$(cd "$main" && "$se" teardown feat-y 2>&1)
rc=$?
assert_exit "se teardown refuses when a config-declared copy file differs from main" 1 "$rc"
assert_contains "copy-gate refusal names .env" "$out" ".env"
assert_true "feat-y worktree survives the copy-gate refusal" "$([ -d "$featY" ] && echo 0 || echo 1)"

# feat-z: no copy config at all, but a unique gitignored file with no git
# history (a local db) exists only in the worktree — refuse.
featZ="$main/.claude/worktrees/feat-z"
git -C "$main" worktree add -q -b feat-z "$featZ" main
cat > "$featZ/docs/architecture/worktree.json" <<'EOF'
{"postCreate": [{"run": "true", "why": "no-op"}]}
EOF
git -C "$featZ" add docs/architecture/worktree.json
git -C "$featZ" commit -q -m "feat-z: config"
touch "$featZ/feat-z-marker.txt"
git -C "$featZ" add feat-z-marker.txt
git -C "$featZ" commit -q -m "feat-z: marker"
git -C "$main" merge -q --no-ff -m "merge feat-z" feat-z >/dev/null

mkdir -p "$featZ/.data"
echo "db-bytes" > "$featZ/.data/local.db"

out=$(cd "$main" && "$se" teardown feat-z 2>&1)
rc=$?
assert_exit "se teardown refuses when a unique ignored file exists only in the worktree" 1 "$rc"
assert_contains "ignored-file refusal names .data/local.db" "$out" ".data/local.db"
assert_true "feat-z worktree survives the ignored-file refusal" "$([ -d "$featZ" ] && echo 0 || echo 1)"

# --- teardown: a merged branch whose tip sits on main's own history ---------
# After a PR merges, a branch is sometimes left pointing at the merge commit
# itself. Nothing unique remains on it, and its tip is on main's first-parent
# chain — indistinguishable, by that test alone, from a branch freshly created
# off main with no work yet. The status board flags it for teardown on the
# strength of its completed plan, so teardown has to accept it too, or the
# board recommends a command the tool refuses.
featM="$main/.claude/worktrees/feat-m"
git -C "$main" worktree add -q -b feat-m "$featM" main
mkdir -p "$featM/docs/plan"
printf '# plan\n\n## TODO\n- [x] 1. the work\n- [x] 2. the rest\n' > "$featM/docs/plan/feat-m.md"
git -C "$featM" add docs/plan/feat-m.md
git -C "$featM" commit -q -m "feat-m: plan"
git -C "$main" merge -q --no-ff -m "merge feat-m" feat-m >/dev/null
# The branch is moved onto the merge commit — exactly the shape left behind
# in the wild, and what made teardown refuse a branch it had itself merged.
# It has to be moved from inside its own worktree: git refuses to force-update
# a branch that is checked out somewhere, so `git branch -f` here would fail
# silently enough to leave the fixture testing nothing.
git -C "$featM" reset --hard main >/dev/null 2>&1

out=$(cd "$main" && "$se" 2>&1)
assert_contains "the board flags the merged branch for teardown" "$out" "se teardown feat-m"

out=$(cd "$main" && "$se" teardown feat-m 2>&1)
rc=$?
assert_exit "se teardown accepts a merged branch with a complete plan" 0 "$rc"
assert_true "its worktree is removed" "$([ ! -d "$featM" ] && echo 0 || echo 1)"

# The plan is what distinguishes it from a fresh branch, so without one the
# same shape must still be refused.
featN="$main/.claude/worktrees/feat-n"
git -C "$main" worktree add -q -b feat-n "$featN" main
out=$(cd "$main" && "$se" teardown feat-n 2>&1)
rc=$?
assert_exit "se teardown still refuses a branch with nothing to show for it" 1 "$rc"
assert_contains "the refusal says what it checked" "$out" "no completed plan"
assert_true "that worktree survives" "$([ -d "$featN" ] && echo 0 || echo 1)"
git -C "$main" worktree remove "$featN"
git -C "$main" branch -D feat-n >/dev/null 2>&1

# --- status: merged, but the plan still has unticked items ------------------
# A branch that merged with open checklist items looks, on the board, exactly
# like one whose plan is finished — and NEXT STEP then points at work that
# may already have shipped. Either the checklist is lying or something went
# out unfinished; both deserve their own line. The teardown recommendation
# stays: the tool accepts this branch, and the board never contradicts it.
featP="$main/.claude/worktrees/feat-p"
git -C "$main" worktree add -q -b feat-p "$featP" main
mkdir -p "$featP/docs/plan"
printf '# plan\n\n## TODO\n- [x] 1. the work\n- [ ] 2. browser tests\n' > "$featP/docs/plan/feat-p.md"
git -C "$featP" add docs/plan/feat-p.md
git -C "$featP" commit -q -m "feat-p: plan"
git -C "$main" merge -q --no-ff -m "merge feat-p" feat-p >/dev/null
# The control: same shape, every item ticked. Built here rather than reusing
# feat-m, whose worktree the teardown test above has already removed.
featQ="$main/.claude/worktrees/feat-q"
git -C "$main" worktree add -q -b feat-q "$featQ" main
mkdir -p "$featQ/docs/plan"
printf '# plan\n\n## TODO\n- [x] 1. the work\n- [x] 2. browser tests\n' > "$featQ/docs/plan/feat-q.md"
git -C "$featQ" add docs/plan/feat-q.md
git -C "$featQ" commit -q -m "feat-q: plan"
git -C "$main" merge -q --no-ff -m "merge feat-q" feat-q >/dev/null

out=$(cd "$main" && SE_COLOR=never "$se" 2>&1)
assert_contains "a merged branch with open plan items gets its own anomaly line" \
  "$out" "feat-p — MERGED with 1 unticked plan item"
assert_contains "the teardown recommendation still appears alongside it" \
  "$out" "se teardown feat-p"
assert_contains "the fully ticked control is still recommended for teardown" \
  "$out" "se teardown feat-q"
assert_not_contains "a merged branch with a finished plan is not flagged as unticked" \
  "$out" "feat-q — MERGED with"
git -C "$main" worktree remove "$featP"
git -C "$main" branch -D feat-p >/dev/null 2>&1
git -C "$main" worktree remove "$featQ"
git -C "$main" branch -D feat-q >/dev/null 2>&1

# --- plans filed into docs/plan/archive/ at PR time -------------------------
# The pr step moves a branch's plan into docs/plan/archive/ in its last commit,
# so after the merge the plan is only there. The board, the unticked-items
# anomaly and the teardown gate must all still find it.
featR="$main/.claude/worktrees/feat-r"
git -C "$main" worktree add -q -b feat-r "$featR" main
mkdir -p "$featR/docs/plan/archive"
printf '# plan\n\n## TODO\n- [x] 1. the work\n- [x] 2. the rest\n' > "$featR/docs/plan/archive/feat-r.md"
git -C "$featR" add docs/plan/archive/feat-r.md
git -C "$featR" commit -q -m "feat-r: plan, filed"
git -C "$main" merge -q --no-ff -m "merge feat-r" feat-r >/dev/null
# Left on the merge commit: only its finished plan tells it from a fresh branch.
git -C "$featR" reset --hard main >/dev/null 2>&1
featS="$main/.claude/worktrees/feat-s"
git -C "$main" worktree add -q -b feat-s "$featS" main
mkdir -p "$featS/docs/plan/archive"
printf '# plan\n\n## TODO\n- [x] 1. the work\n- [ ] 2. browser tests\n' > "$featS/docs/plan/archive/feat-s.md"
git -C "$featS" add docs/plan/archive/feat-s.md
git -C "$featS" commit -q -m "feat-s: plan, filed"
git -C "$main" merge -q --no-ff -m "merge feat-s" feat-s >/dev/null

out=$(cd "$main" && SE_COLOR=never "$se" 2>&1)
row=$(printf '%s\n' "$out" | grep '^feat-r ')
case "$row" in
  *" 2/2 "*) ok "board: an archived plan fills the TODO column" ;;
  *) notok "board: an archived plan fills the TODO column (row: $row)" ;;
esac
assert_contains "board: a merged branch with an archived finished plan is offered for teardown" "$out" "se teardown feat-r"
assert_contains "board: an archived plan's open items still raise the unticked anomaly" \
  "$out" "feat-s — MERGED with 1 unticked plan item"
out=$(cd "$main" && "$se" teardown feat-r 2>&1); rc=$?
assert_exit "teardown: accepts a merged branch whose finished plan is archived" 0 "$rc"
git -C "$main" worktree remove "$featS"
git -C "$main" branch -D feat-s >/dev/null 2>&1

# --- memory notes naming a torn-down branch ---------------------------------
# The memory folder outlives the worktree, and its notes keep saying "in
# flight" until someone updates them. Teardown names the notes to update.
featT="$main/.claude/worktrees/feat-t"
git -C "$main" worktree add -q -b feat-t "$featT" main
mkdir -p "$featT/docs/plan"
printf '# plan\n\n## TODO\n- [x] 1. the work\n' > "$featT/docs/plan/feat-t.md"
git -C "$featT" add docs/plan/feat-t.md
git -C "$featT" commit -q -m "feat-t: plan"
git -C "$main" merge -q --no-ff -m "merge feat-t" feat-t >/dev/null
tdhome=$(mktemp -d)
# A folder name with `|` in it: the listing must print paths as data, never
# splice them into a sed program (GNU sed's `e` flag runs commands).
tdmem="$tdhome/mem|x"
mkdir -p "$tdmem" "$tdhome/.claude"
printf '{"autoMemoryDirectory": "~/mem|x"}\n' > "$tdhome/.claude/settings.json"
printf -- '- [Feat T](feat-t-status.md) — feat-t in flight\n- [Other](other.md) — unrelated\n' > "$tdmem/MEMORY.md"
printf 'Branch feat-t is in flight.\n' > "$tdmem/feat-t-status.md"
printf 'Nothing to do with it.\n' > "$tdmem/other.md"
printf 'We defeat-them first, then ship feat-tx.\n' > "$tdmem/lookalike.md"
printf 'Lives in .claude/worktrees/feat-t until merged.\n' > "$tdmem/by-path.md"
out=$(cd "$main" && HOME="$tdhome" "$se" teardown feat-t 2>&1); rc=$?
assert_exit "teardown with memory notes still succeeds" 0 "$rc"
assert_contains "teardown names the memory notes that mention the branch" "$out" "memory notes naming feat-t"
assert_contains "teardown lists the note itself, by its full path" "$out" "  $tdmem/feat-t-status.md"
assert_contains "teardown lists the index line too" "$out" "MEMORY.md"
assert_not_contains "teardown leaves unrelated notes out" "$out" "other.md"
assert_not_contains "teardown ignores the branch name inside other words" "$out" "lookalike.md"
assert_contains "teardown finds a note naming the worktree by its path" "$out" "  $tdmem/by-path.md"
assert_true "teardown changes no memory note" "$(grep -q 'in flight' "$tdmem/feat-t-status.md" && echo 0 || echo 1)"
rm -rf "$tdhome"

# --- finished plans that were never filed -----------------------------------
# Plans for merged or deleted branches pile up in docs/plan/ beside the live
# ones. `se plans` lists the ones the next PR files and the ones the owner has
# to decide on; the board counts them. Nothing is ever moved by se itself.
planrepo="$tmpdir/planrepo"
mkdir -p "$planrepo/docs/plan"
git -C "$planrepo" init -q -b main
git -C "$planrepo" config user.email test@example.com
git -C "$planrepo" config user.name Test
printf 'Plans live here.\n' > "$planrepo/docs/plan/README.md"
printf '# plan\n\n## TODO\n- [x] 1. done\n' > "$planrepo/docs/plan/gone-done.md"
printf '# plan\n\n## TODO\n- [x] 1. done\n- [ ] 2. never finished\n' > "$planrepo/docs/plan/gone-open.md"
git -C "$planrepo" add -A
git -C "$planrepo" commit -q -m init
git -C "$planrepo" checkout -q -b merged-x
printf '# plan\n\n## TODO\n- [x] 1. done\n' > "$planrepo/docs/plan/merged-x.md"
git -C "$planrepo" add -A
git -C "$planrepo" commit -q -m "merged-x: work"
git -C "$planrepo" checkout -q main
git -C "$planrepo" merge -q --no-ff -m "merge merged-x" merged-x >/dev/null
git -C "$planrepo" checkout -q -b live-y
printf '# plan\n\n## TODO\n- [ ] 1. in progress\n' > "$planrepo/docs/plan/live-y.md"
git -C "$planrepo" add -A
git -C "$planrepo" commit -q -m "live-y: plan"
git -C "$planrepo" checkout -q main
git -C "$planrepo" merge -q --no-ff -m "merge live-y plan only" live-y >/dev/null
git -C "$planrepo" checkout -q live-y
printf 'more\n' > "$planrepo/wip.txt"
git -C "$planrepo" add -A
git -C "$planrepo" commit -q -m "live-y: more work"
git -C "$planrepo" checkout -q main

out=$(cd "$planrepo" && SE_COLOR=never "$se" plans 2>&1); rc=$?
assert_exit "plans: exits 0" 0 "$rc"
assert_contains "plans: a merged branch's finished plan is to be filed" "$out" "file  docs/plan/merged-x.md"
assert_contains "plans: a deleted branch's finished plan is to be filed" "$out" "file  docs/plan/gone-done.md"
assert_contains "plans: a deleted branch with open items is the owner's call" "$out" "ask   docs/plan/gone-open.md"
assert_not_contains "plans: a live branch's plan stays" "$out" "live-y.md"
assert_not_contains "plans: the folder's README is not a plan" "$out" "README.md"
out=$(cd "$planrepo" && SE_COLOR=never SE_NO_PROMPT=1 "$se" 2>&1)
assert_contains "board: counts the finished plans not filed" "$out" "2 finished plan(s) in docs/plan/ not filed"
assert_contains "board: names the plan the owner has to decide on" \
  "$out" "docs/plan/gone-open.md — its branch is gone with 1 open item(s)"

# ============================================================ schema: env ==
# required:true copy missing from main -> se env fails loudly.
reqrepo="$tmpdir/reqrepo"
mkdir -p "$reqrepo/docs/architecture"
git -C "$reqrepo" init -q -b main
cat > "$reqrepo/docs/architecture/worktree.json" <<'EOF'
{"copy": [{"path": ".missing-secret", "required": true, "why": "must exist"}]}
EOF

out=$(cd "$reqrepo" && "$se" env 2>&1)
rc=$?
assert_exit "se env fails when a required copy entry is missing from main" 1 "$rc"
assert_contains "required-missing message names the file" "$out" ".missing-secret"

# bare-string shorthand still works. Uses a real worktree (not the main
# checkout itself) so "copy" has an actual main -> worktree direction to
# prove: pre-creating .env in the same dir would trivially read "already
# present" and prove nothing.
barerepo="$tmpdir/barerepo"
mkdir -p "$barerepo/docs/architecture"
git -C "$barerepo" init -q -b main
git -C "$barerepo" config user.email test@example.com
git -C "$barerepo" config user.name Test
printf '.env\n' > "$barerepo/.gitignore"
cat > "$barerepo/docs/architecture/worktree.json" <<'EOF'
{"copy": [".env"], "postCreate": ["touch bare-pc-ran"], "baseline": ["true"]}
EOF
git -C "$barerepo" add -A
git -C "$barerepo" commit -q -m init
echo "SECRET=1" > "$barerepo/.env"

bareWt="$barerepo/wt"
git -C "$barerepo" worktree add -q -b bare-wt "$bareWt" main

out=$(cd "$bareWt" && "$se" env)
rc=$?
assert_exit "se env (bare-string shorthand) exits 0" 0 "$rc"
assert_contains "bare-string copy shorthand works" "$out" "copy .env: done"
assert_true "bare-string postCreate shorthand runs" "$([ -f "$bareWt/bare-pc-ran" ] && echo 0 || echo 1)"

out=$(cd "$bareWt" && "$se" baseline)
rc=$?
assert_exit "se baseline (bare-string shorthand) exits 0" 0 "$rc"
assert_contains "bare-string baseline shorthand runs" "$out" "PASS true "

# old nested layout -> se env exits 1 with a migration message.
oldrepo="$tmpdir/oldrepo"
mkdir -p "$oldrepo/docs/architecture"
git -C "$oldrepo" init -q -b main
cat > "$oldrepo/docs/architecture/worktree.json" <<'EOF'
{"sync": {"copyFiles": [".env"]}, "hooks": {"postCreate": ["npm ci"]}, "baseline": {"commands": ["npm test"]}}
EOF

out=$(cd "$oldrepo" && "$se" env 2>&1)
rc=$?
assert_exit "se env exits 1 on the old nested layout" 1 "$rc"
assert_contains "old-layout message names the migration" "$out" "old nested layout"

# garbage/unrecognized keys -> se env exits 1 with the generic message.
garbagerepo="$tmpdir/garbagerepo"
mkdir -p "$garbagerepo/docs/architecture"
git -C "$garbagerepo" init -q -b main
cat > "$garbagerepo/docs/architecture/worktree.json" <<'EOF'
{"foo": "bar", "setupSteps": ["do a thing"]}
EOF

out=$(cd "$garbagerepo" && "$se" env 2>&1)
rc=$?
assert_exit "se env exits 1 on unrecognized-keys config" 1 "$rc"
assert_contains "unrecognized-keys message lists a canonical key" "$out" "copy"

# ===================================================================== debt =
debtrepo="$tmpdir/debtrepo"
mkdir -p "$debtrepo/src"
git -C "$debtrepo" init -q -b main
printf '# se-debt: temp shortcut, revisit at 10k rps\n' > "$debtrepo/src/a.py"
printf '// se-debt: no trigger\n' > "$debtrepo/src/b.js"
printf 'This project tracks se-debt: markers for shortcuts.\n' > "$debtrepo/NOTES.md"

out=$(cd "$debtrepo" && "$se" debt)
rc=$?
assert_exit "se debt exits 0 (markers present)" 0 "$rc"
rows=$(printf '%s\n' "$out" | grep -cE '^src/[ab]\.(py|js):1  se-debt:')
assert_true "se debt reports exactly 2 rows" "$([ "$rows" -eq 2 ] && echo 0 || echo 1)"
notrigger=$(printf '%s\n' "$out" | grep -c '\[no-trigger\]')
assert_true "se debt flags exactly 1 marker as [no-trigger]" "$([ "$notrigger" -eq 1 ] && echo 0 || echo 1)"
assert_contains "se debt's [no-trigger] tag is on b.js" "$out" "src/b.js:1  se-debt: no trigger [no-trigger]"
assert_contains "se debt prints a correct summary" "$out" "2 markers, 1 without trigger."

cleanrepo="$tmpdir/cleanrepo"
mkdir -p "$cleanrepo"
git -C "$cleanrepo" init -q -b main
out=$(cd "$cleanrepo" && "$se" debt)
rc=$?
assert_exit "se debt exits 0 (clean repo)" 0 "$rc"
assert_contains "se debt reports a clean ledger" "$out" "No se-debt markers. Clean ledger."

# ============================================================ resume picker =
# `se status`'s resume menu prompts interactively only when stdin+stdout are
# both a real terminal. Drive it through a pty (macOS `script`) so the tty
# checks pass, with a fake `claude` on PATH so nothing real ever launches.
pickrepo="$tmpdir/pickrepo"
mkdir -p "$pickrepo"
git -C "$pickrepo" init -q -b main
git -C "$pickrepo" config user.email test@example.com
git -C "$pickrepo" config user.name Test
printf '# fixture\n' > "$pickrepo/README.md"
git -C "$pickrepo" add -A
git -C "$pickrepo" commit -q -m init
pickrepo_real=$(cd "$pickrepo" && pwd -P)

# A saved session for the (only) worktree, so its resume row is "join ->
# --continue" rather than "fresh, no saved session".
pickhome=$(mktemp -d)
pick_enc=$(printf '%s' "$pickrepo_real" | tr '/.' '--')
mkdir -p "$pickhome/.claude/projects/$pick_enc"
printf '{"aiTitle":"pick test session"}\n' > "$pickhome/.claude/projects/$pick_enc/sess1.jsonl"

fakebin="$tmpdir/fakebin"
mkdir -p "$fakebin"
fakelog="$tmpdir/fake-claude.log"
cat > "$fakebin/claude" <<CLAUDEEOF
#!/bin/sh
{
  echo "cwd:\$(pwd -P)"
  echo "args:\$*"
} >> "$fakelog"
CLAUDEEOF
chmod +x "$fakebin/claude"

pick_rcfile="$tmpdir/pick-rc"
run_picker() { # $1 = stdin to feed the pty
  # The trailing sleep keeps the write end of the pipe open a moment after
  # the input is written: `script` tears the pty down as soon as its own
  # stdin hits EOF, which otherwise races the child's `read` and can kill it
  # before the input is ever consumed.
  # SE_COLOR=never: this test drives the interactive picker over a real pty
  # (so [ -t 1 ] is true and auto-color would kick in) but only cares about
  # the plain text — color itself is covered separately below.
  { printf '%s' "$1"; sleep 0.5; } | pty_run "cd '$pickrepo' || exit 1; PATH='$fakebin:'\"\$PATH\" HOME='$pickhome' SE_COLOR=never '$se'; echo \$? > '$pick_rcfile'" 2>&1
}

# `script` gives the picker a real pty. BSD's (macOS) takes the command after
# the output file; util-linux's (Ubuntu, the cloud's OS) takes it with -c and
# rejects the BSD form, which used to make this section skip on Linux.
if script -q -c true /dev/null >/dev/null 2>&1; then
  pty_run() { script -q -c "$1" /dev/null; }
else
  pty_run() { script -q /dev/null sh -c "$1"; }
fi

# A real resume_launch call always logs args exactly "" (bare `claude`) or
# "--resume <id>" — distinct from the harmless `claude agents --json` probe
# cmd_status's live overlay also makes through the same fake claude on PATH.
launched() { grep -qE '^args:(--resume [^ ]+)?$' "$fakelog"; }

have_pty=0
if command -v script >/dev/null 2>&1; then
  ptytest=$(pty_run '[ -t 0 ] && [ -t 1 ] && echo PTY_OK' 2>/dev/null)
  case "$ptytest" in *PTY_OK*) have_pty=1 ;; esac
fi

if [ "$have_pty" -eq 1 ]; then
  : > "$fakelog"
  out=$(run_picker $'q\n')
  rc=$(cat "$pick_rcfile" 2>/dev/null)
  assert_exit "resume picker: q exits 0" 0 "$rc"
  assert_true "resume picker: q launches nothing" "$(launched && echo 1 || echo 0)"

  # Interactive rows sit under a heading naming the branch; the runnable
  # `cd ... && claude` form is for the non-interactive output, where a bare
  # name would be useless.
  assert_contains "picker groups rows under the branch" "$out" "  main"
  assert_contains "picker rows are indented under their group" "$out" "    1 "
  assert_contains "picker menu names the session" "$out" "pick test session"
  assert_not_contains "picker menu drops the full cd command" "$out" "&& claude"

  : > "$fakelog"
  out=$(run_picker $'zzz\nq\n')
  rc=$(cat "$pick_rcfile" 2>/dev/null)
  assert_exit "resume picker: invalid choice then q exits 0" 0 "$rc"
  assert_contains "resume picker: invalid choice re-prompts" "$out" "not a valid choice"
  assert_true "resume picker: invalid choice then q launches nothing" "$(launched && echo 1 || echo 0)"

  : > "$fakelog"
  run_picker $'1\n' >/dev/null
  log=$(cat "$fakelog" 2>/dev/null)
  assert_contains "resume picker: choosing 1 resumes that session by id" "$log" "args:--resume sess1"
  assert_contains "resume picker: choosing 1 launches in the right directory" "$log" "cwd:$pickrepo_real"

  : > "$fakelog"
  run_picker $'n1\n' >/dev/null
  log=$(cat "$fakelog" 2>/dev/null)
  assert_true "resume picker: n1 invokes claude" "$(launched && echo 0 || echo 1)"
  assert_not_contains "resume picker: n1 starts fresh rather than resuming" "$log" "args:--resume"
  assert_contains "resume picker: n1 launches in the right directory" "$log" "cwd:$pickrepo_real"
else
  printf 'SKIP - resume picker: q exits 0 and launches nothing (no pty available)\n'
  printf 'SKIP - resume picker: invalid choice re-prompts (no pty available)\n'
  printf 'SKIP - resume picker: choosing 1 resumes that session by id in the right directory (no pty available)\n'
  printf 'SKIP - resume picker: n1 starts fresh in the right directory (no pty available)\n'
fi
rm -rf "$pickhome"

# ================================================================ context =
# What a session in this repo loads before any work starts: root CLAUDE.md and
# what it @imports outside code, CLAUDE.local.md, rule notes with no paths:,
# and the memory index — measured against Claude Code's own budgets (200
# lines for CLAUDE.md; 200 lines or 25 KB for MEMORY.md, past which the rest
# silently never loads).
ctxrepo="$tmpdir/ctxrepo"
mkdir -p "$ctxrepo/docs" "$ctxrepo/.claude/rules/area"
git -C "$ctxrepo" init -q -b main
ctxreal=$(cd "$ctxrepo" && pwd -P)
{
  printf '# Project\n'
  printf 'See @docs/extra.md for more.\n'
  printf 'Inline `@docs/inline.md` is code, not an import.\n'
  printf '```bash\n@docs/incode.md\n```\n'
  i=7; while [ "$i" -le 210 ]; do printf 'line %d\n' "$i"; i=$((i + 1)); done
} > "$ctxrepo/CLAUDE.md"
printf 'extra\nSee @nested.md\nthree\nfour\nfive\n' > "$ctxrepo/docs/extra.md"
printf 'nested\n' > "$ctxrepo/docs/nested.md"
printf 'never imported\n' > "$ctxrepo/docs/inline.md"
printf 'never imported\n' > "$ctxrepo/docs/incode.md"
printf -- '---\npaths:\n  - "src/**"\n---\nscoped rule\n' > "$ctxrepo/.claude/rules/scoped.md"
printf '# area\nalways\n' > "$ctxrepo/.claude/rules/area/unscoped.md"
printf 'local notes\n' > "$ctxrepo/CLAUDE.local.md"

ctxhome=$(mktemp -d)
ctxmem="$ctxhome/.claude/projects/$(printf '%s' "$ctxreal" | tr '/.' '--')/memory"
mkdir -p "$ctxmem"
printf -- '- [A](a.md) — a\n- [Gone](missing.md) — gone\n' > "$ctxmem/MEMORY.md"
printf -- '---\nname: a\n---\nsee [[future-note]]\n' > "$ctxmem/a.md"
printf 'orphan\n' > "$ctxmem/orphan.md"

out=$(cd "$ctxrepo" && HOME="$ctxhome" SE_COLOR=never "$se" context 2>&1); rc=$?
assert_exit "context: over budget and broken index exit 1" 1 "$rc"
printf '%s\n' "$out" | grep -Eq '^  CLAUDE\.md +210 '
assert_true "context: CLAUDE.md row shows its 210 lines" "$?"
assert_contains "context: an @import outside code is counted" "$out" "@docs/extra.md"
assert_contains "context: an import's own import resolves from its folder" "$out" "@docs/nested.md"
assert_not_contains "context: an @path in inline code is not an import" "$out" "inline.md"
assert_not_contains "context: an @path in a code block is not an import" "$out" "incode.md"
assert_contains "context: CLAUDE.local.md is counted" "$out" "CLAUDE.local.md"
assert_contains "context: a rule note with no paths: is counted" "$out" ".claude/rules/area/unscoped.md"
assert_not_contains "context: a rule note scoped by paths: is not" "$out" ".claude/rules/scoped.md"
assert_contains "context: memory index measured against its cutoff" "$out" "2 of 200"
assert_contains "context: CLAUDE.md over 200 lines is a finding" "$out" "CLAUDE.md is 210 lines"
assert_contains "context: unscoped rule is a finding" "$out" ".claude/rules/area/unscoped.md has no paths:"
assert_contains "context: index line naming a missing note is a finding" \
  "$out" "memory index line 2 points at missing.md, which does not exist"
assert_contains "context: a note the index does not list is a finding" "$out" "memory note orphan.md is not listed"
assert_not_contains "context: a listed note is not flagged" "$out" "memory note a.md"
assert_not_contains "context: a [[link]] with no note yet is not flagged" "$out" "future-note"

# The board carries the same findings, from the same function.
out=$(cd "$ctxrepo" && HOME="$ctxhome" SE_COLOR=never SE_NO_PROMPT=1 "$se" 2>&1)
assert_contains "board: one context summary line" "$out" "context: CLAUDE.md 210 lines · memory index 2/200 lines"
assert_contains "board: context findings are anomalies" "$out" "! memory index line 2 points at missing.md"
assert_contains "board: CLAUDE.md size is an anomaly" "$out" "! CLAUDE.md is 210 lines"

# Past the memory cutoff, by lines and by bytes: the notes beyond it never load.
cuthome=$(mktemp -d)
cutmem="$cuthome/.claude/projects/$(printf '%s' "$ctxreal" | tr '/.' '--')/memory"
mkdir -p "$cutmem"
i=1; while [ "$i" -le 205 ]; do printf -- '- note %d\n' "$i"; i=$((i + 1)); done > "$cutmem/MEMORY.md"
out=$(cd "$ctxrepo" && HOME="$cuthome" SE_COLOR=never "$se" context 2>&1)
assert_contains "context: index past 200 lines is a finding" "$out" "memory index is 205 lines — past Claude Code's 200-line cutoff"
python3 -c 'import sys; open(sys.argv[1], "w").write(("x" * 2700 + "\n") * 10)' "$cutmem/MEMORY.md"
out=$(cd "$ctxrepo" && HOME="$cuthome" SE_COLOR=never "$se" context 2>&1); rc=$?
assert_contains "context: index past 25 KB is a finding" "$out" "past Claude Code's 25 KB cutoff"
assert_exit "context: past the memory cutoff exits 1" 1 "$rc"

# autoMemoryDirectory moves the folder (user settings, ~ expanded).
mkdir -p "$cuthome/elsewhere/mem"
printf -- '- [X](nope.md)\n' > "$cuthome/elsewhere/mem/MEMORY.md"
printf '{"autoMemoryDirectory": "~/elsewhere/mem"}\n' > "$cuthome/.claude/settings.json"
out=$(cd "$ctxrepo" && HOME="$cuthome" SE_COLOR=never "$se" context 2>&1)
assert_contains "context: autoMemoryDirectory is honoured" "$out" "points at nope.md"
# A cloned repo's committed settings must not move it: Claude Code ignores the
# key there, and so does se.
mkdir -p "$cuthome/repo-mem"
printf -- '- [R](repo-only.md)\n' > "$cuthome/repo-mem/MEMORY.md"
printf '{"autoMemoryDirectory": "%s"}\n' "$cuthome/repo-mem" > "$ctxrepo/.claude/settings.json"
out=$(cd "$ctxrepo" && HOME="$cuthome" SE_COLOR=never "$se" context 2>&1)
assert_not_contains "context: committed project settings cannot move the memory folder" "$out" "repo-only.md"
rm -f "$ctxrepo/.claude/settings.json"

# A small CLAUDE.md, no memory folder: nothing to flag, exit 0.
cleanctx="$tmpdir/cleanctx"
mkdir -p "$cleanctx"
git -C "$cleanctx" init -q -b main
printf '# shim\nsee docs/\n' > "$cleanctx/CLAUDE.md"
nomemhome=$(mktemp -d)
out=$(cd "$cleanctx" && HOME="$nomemhome" SE_COLOR=never "$se" context 2>&1); rc=$?
assert_exit "context: within budget exits 0" 0 "$rc"
assert_not_contains "context: within budget has no findings" "$out" "Findings"
assert_not_contains "context: no memory folder means no memory row" "$out" "memory index"
rm -rf "$ctxhome" "$cuthome" "$nomemhome"

# --- se codex: is the Codex CLI usable? ------------------------------------
# A stub codex whose `login status` exit code is controlled by FAKE_LOGIN_RC,
# and whose login output carries a marker that must never be echoed. The
# "not installed" PATH holds only symlinks to the tools se needs, so a real
# codex (e.g. under ~/.nvm) cannot leak in.
codexbin="$tmpdir/codexbin"
essbin="$tmpdir/essbin"
mkdir -p "$codexbin" "$essbin"
cat > "$codexbin/codex" <<'CODEXEOF'
#!/bin/sh
case "$1" in
  --version) echo "codex-cli 0.160.0" ;;
  login) echo "Logged in as secret-account@example.com"; exit "${FAKE_LOGIN_RC:-0}" ;;
esac
CODEXEOF
chmod +x "$codexbin/codex"
for tool in bash sh env git sed cat grep date stat tr head; do
  tp=$(command -v "$tool" 2>/dev/null) && [ -x "$tp" ] && ln -sf "$tp" "$essbin/$tool"
done

out=$(cd "$main" && PATH="$codexbin:$essbin" FAKE_LOGIN_RC=0 "$se" codex 2>&1); rc=$?
assert_exit "codex: ready exits 0" 0 "$rc"
assert_true "codex: ready prints exactly the ready line" "$([ "$out" = "codex: ready (codex-cli 0.160.0)" ] && echo 0 || echo 1)"

out=$(cd "$main" && PATH="$codexbin:$essbin" FAKE_LOGIN_RC=1 "$se" codex 2>&1); rc=$?
assert_exit "codex: not logged in exits 1" 1 "$rc"
assert_true "codex: not logged in prints exactly the login line" "$([ "$out" = "codex: installed but not logged in — run codex login" ] && echo 0 || echo 1)"
assert_not_contains "codex: never prints login status output" "$out" "secret-account"

out=$(cd "$main" && PATH="$essbin" "$se" codex 2>&1); rc=$?
assert_exit "codex: not installed exits 1" 1 "$rc"
assert_true "codex: not installed prints exactly the not-installed line" "$([ "$out" = "codex: not installed" ] && echo 0 || echo 1)"

# SE_CODEX=off silences every Codex offer, since skills offer only on
# `codex: ready`. It wins even over a ready, logged-in CLI; anything but off or
# ask fails closed.
out=$(cd "$main" && PATH="$codexbin:$essbin" FAKE_LOGIN_RC=0 SE_CODEX=off "$se" codex 2>&1); rc=$?
assert_exit "codex: SE_CODEX=off exits 1 even when ready" 1 "$rc"
assert_true "codex: SE_CODEX=off prints exactly the off line" "$([ "$out" = "codex: off (SE_CODEX=off)" ] && echo 0 || echo 1)"
out=$(cd "$main" && PATH="$essbin" SE_CODEX=off "$se" codex 2>&1); rc=$?
assert_true "codex: SE_CODEX=off needs no codex CLI" "$([ "$rc" = 1 ] && [ "$out" = "codex: off (SE_CODEX=off)" ] && echo 0 || echo 1)"
out=$(cd "$main" && PATH="$codexbin:$essbin" FAKE_LOGIN_RC=0 SE_CODEX=ask "$se" codex 2>&1); rc=$?
assert_exit "codex: SE_CODEX=ask behaves as unset" 0 "$rc"
assert_true "codex: SE_CODEX=ask still prints the ready line" "$([ "$out" = "codex: ready (codex-cli 0.160.0)" ] && echo 0 || echo 1)"
out=$(cd "$main" && PATH="$codexbin:$essbin" FAKE_LOGIN_RC=0 SE_CODEX=sometimes "$se" codex 2>&1); rc=$?
assert_exit "codex: an unknown SE_CODEX exits 1" 1 "$rc"
assert_contains "codex: an unknown SE_CODEX says what is allowed" "$out" "SE_CODEX must be off or ask (got 'sometimes')"
assert_not_contains "codex: an unknown SE_CODEX never reads as ready" "$out" "codex: ready"

# Outside any git repo the verb must still work (it needs no repo state).
nogit="$tmpdir/nogit"
mkdir -p "$nogit"
out=$(cd "$nogit" && PATH="$codexbin:$essbin" FAKE_LOGIN_RC=0 "$se" codex 2>&1); rc=$?
assert_exit "codex: works outside a git repo (exit 0)" 0 "$rc"
assert_true "codex: outside a git repo prints the ready line" "$([ "$out" = "codex: ready (codex-cli 0.160.0)" ] && echo 0 || echo 1)"

# --- handoff: hand the branch to a cloud session, pick it back up -----------
# A cloud session clones the PUSHED branch and none of the conversation, so
# `se handoff` refuses until everything is committed and the plan carries a
# Handoff note from today, then pushes. `se pickup` brings the cloud's commits
# back by fast-forward only. A bare repo stands in for GitHub; a second clone
# with CLAUDE_CODE_REMOTE=true stands in for the cloud session.
today=$(date +%F)
hhome="$tmpdir/hhome"
mkdir -p "$hhome"
horigin="$tmpdir/horigin.git"
git init -q --bare "$horigin"
hrepo="$tmpdir/hrepo"
mkdir -p "$hrepo"
git -C "$hrepo" init -q -b main
git -C "$hrepo" config user.email test@example.com
git -C "$hrepo" config user.name Test
printf '# h\n' > "$hrepo/README.md"
git -C "$hrepo" add -A
git -C "$hrepo" commit -q -m init
git -C "$hrepo" remote add origin "$horigin"
git -C "$hrepo" push -q -u origin main 2>/dev/null
handoff() { (cd "$1" && HOME="$hhome" SE_COLOR=never "$se" handoff 2>&1); }
pickup() { (cd "$1" && HOME="$hhome" SE_COLOR=never "$se" pickup 2>&1); }

out=$(handoff "$hrepo"); rc=$?
assert_exit "handoff: refuses on the base branch" 1 "$rc"
assert_contains "handoff: says it will not hand off the base branch" "$out" "you are on main"
git -C "$hrepo" checkout -q --detach
out=$(handoff "$hrepo"); rc=$?
assert_exit "handoff: refuses a detached HEAD" 1 "$rc"
assert_contains "handoff: says the HEAD is detached" "$out" "detached HEAD"
git -C "$hrepo" checkout -q main

git -C "$hrepo" checkout -q -b feat-h
out=$(handoff "$hrepo"); rc=$?
assert_exit "handoff: refuses a branch with no plan" 1 "$rc"
assert_contains "handoff: names the missing plan" "$out" "no plan for feat-h"

mkdir -p "$hrepo/docs/plan"
printf '# plan\n\n## TODO\n- [x] 1. first\n- [ ] 2. second\n' > "$hrepo/docs/plan/feat-h.md"
out=$(handoff "$hrepo"); rc=$?
assert_exit "handoff: refuses uncommitted work" 1 "$rc"
assert_contains "handoff: lists the uncommitted file" "$out" "docs/plan/feat-h.md"
assert_contains "handoff: says why uncommitted work matters" "$out" "the cloud only gets what is pushed"

git -C "$hrepo" add -A
git -C "$hrepo" commit -q -m "plan"
out=$(handoff "$hrepo"); rc=$?
assert_exit "handoff: refuses a plan with no Handoff note" 1 "$rc"
assert_contains "handoff: asks for today's note" "$out" "### Handoff → cloud, $today"

printf '\n## Handoffs\n\n### Handoff → cloud, 2020-01-01\n**Next:** old\n' >> "$hrepo/docs/plan/feat-h.md"
git -C "$hrepo" commit -q -am "old note"
out=$(handoff "$hrepo"); rc=$?
assert_exit "handoff: refuses a note from another day" 1 "$rc"

printf '\n### Handoff → local, %s (written in the cloud)\n**Next:** wrong way\n' "$today" >> "$hrepo/docs/plan/feat-h.md"
git -C "$hrepo" commit -q -am "local note"
out=$(handoff "$hrepo"); rc=$?
assert_exit "handoff: refuses a note pointing the wrong way, even one that names the cloud" 1 "$rc"
out=$(cd "$hrepo" && HOME="$hhome" SE_COLOR=never "$se" 2>&1)
assert_not_contains "board: a note pointing back is not 'handed to the cloud'" "$out" "handed to the cloud"

printf '\n### Handoff → cloud, %s\n**Done:** item 1\n**Next:** item 2\n' "$today" >> "$hrepo/docs/plan/feat-h.md"
git -C "$hrepo" commit -q -am "handoff note"
git -C "$hrepo" remote rename origin upstream
out=$(handoff "$hrepo"); rc=$?
assert_exit "handoff: refuses without an origin remote" 1 "$rc"
assert_contains "handoff: says the cloud clones from origin" "$out" "no origin remote"
git -C "$hrepo" remote rename upstream origin

out=$(handoff "$hrepo"); rc=$?
assert_exit "handoff: succeeds once everything is in place" 0 "$rc"
assert_true "handoff: origin has the branch at this commit" "$([ "$(git -C "$horigin" rev-parse feat-h 2>/dev/null)" = "$(git -C "$hrepo" rev-parse HEAD)" ] && echo 0 || echo 1)"
assert_true "handoff: the branch now tracks origin" "$([ "$(git -C "$hrepo" rev-parse --abbrev-ref 'feat-h@{upstream}' 2>/dev/null)" = "origin/feat-h" ] && echo 0 || echo 1)"
assert_contains "handoff: prints the commit the cloud starts from" "$out" "$(git -C "$hrepo" rev-parse --short HEAD)"
assert_contains "handoff: prints the cloud command" "$out" "claude --cloud \"Continue branch feat-h"
assert_contains "handoff: the prompt names the plan" "$out" "docs/plan/feat-h.md"
assert_contains "handoff: the prompt asks for a note back" "$out" "### Handoff → local"
assert_contains "handoff: warns when cloud commits would carry attribution" "$out" "sessionUrl"

mkdir -p "$hrepo/.claude"
printf '{"attribution": {"commit": "", "pr": "", "sessionUrl": false}}\n' > "$hrepo/.claude/settings.json"
# A global excludes file often ignores .claude/ outright: the switches then sit
# on disk, uncommitted, and the cloud never sees them.
printf '/.claude\n' >> "$hrepo/.git/info/exclude"
out=$(handoff "$hrepo"); rc=$?
assert_exit "handoff: an ignored settings file is not uncommitted work" 0 "$rc"
assert_contains "handoff: still warns when the switches are on disk but not committed" "$out" "sessionUrl"
git -C "$hrepo" add -f .claude/settings.json
git -C "$hrepo" commit -q -m "no attribution in the cloud"
out=$(handoff "$hrepo"); rc=$?
assert_exit "handoff: succeeds again after a new commit" 0 "$rc"
assert_not_contains "handoff: no attribution warning once the switches are set" "$out" "sessionUrl"
assert_contains "handoff: the prompt forbids attribution" "$out" "no AI attribution"
assert_contains "handoff: a non-GitHub origin gets the generic phone route" "$out" "claude.ai/code → this repository, branch feat-h"
# A GitHub origin names the repo to pick on the phone. Fetch URL GitHub, push
# URL the local stand-in, so the push still lands.
git -C "$hrepo" remote set-url origin git@github.com:acme/widgets.git
git -C "$hrepo" remote set-url --push origin "$horigin"
out=$(handoff "$hrepo")
assert_contains "handoff: a GitHub origin names owner/repo for the phone" "$out" "claude.ai/code → acme/widgets, branch feat-h"
git -C "$hrepo" remote set-url --push origin "$tmpdir/nowhere.git"
out=$(handoff "$hrepo"); rc=$?
assert_exit "handoff: a failed push fails" 1 "$rc"
assert_contains "handoff: a failed push says nothing was handed off" "$out" "push to origin failed"
assert_not_contains "handoff: a failed push that was not a rejection does not send you to pickup" "$out" "se pickup"
git -C "$hrepo" remote set-url origin "$horigin"
git -C "$hrepo" config --unset remote.origin.pushurl

out=$(cd "$hrepo" && HOME="$hhome" SE_COLOR=never "$se" 2>&1)
assert_contains "board: shows a branch handed to the cloud" "$out" "feat-h — handed to the cloud $today"

# The cloud session: a fresh clone of the pushed branch.
hcloud="$tmpdir/hcloud"
git clone -q -b feat-h "$horigin" "$hcloud" 2>/dev/null
git -C "$hcloud" config user.email cloud@example.com
git -C "$hcloud" config user.name Cloud
cloud_handoff() { (cd "$hcloud" && HOME="$hhome" CLAUDE_CODE_REMOTE=true SE_COLOR=never "$se" handoff 2>&1); }
out=$(cloud_handoff); rc=$?
assert_exit "handoff (cloud): refuses until the note points back" 1 "$rc"
assert_contains "handoff (cloud): asks for a note back" "$out" "### Handoff → local, $today"

git -C "$hcloud" remote rename origin gh
out=$(cloud_handoff); rc=$?
assert_exit "handoff (cloud): refuses a checkout with no origin" 1 "$rc"
assert_contains "handoff (cloud): says how to add origin in the cloud" "$out" "git remote add origin https://github.com/"
git -C "$hcloud" remote rename gh origin

git -C "$hcloud" checkout -q -b claude/side
out=$(cloud_handoff); rc=$?
assert_exit "handoff (cloud): refuses a branch the plan does not name" 1 "$rc"
assert_contains "handoff (cloud): names the branch with no plan" "$out" "no plan for claude/side"
git -C "$hcloud" checkout -q feat-h

sed -i.bak 's/- \[ \] 2. second/- [x] 2. second/' "$hcloud/docs/plan/feat-h.md" && rm -f "$hcloud/docs/plan/feat-h.md.bak"
printf '\n### Handoff → local, %s\n**Done:** item 2\n**Next:** wire the pickup\n' "$today" >> "$hcloud/docs/plan/feat-h.md"
git -C "$hcloud" commit -q -am "cloud: tick item 2"
out=$(cloud_handoff); rc=$?
assert_exit "handoff (cloud): pushes once the note points back" 0 "$rc"
assert_contains "handoff (cloud): tells the owner what to run at the desk" "$out" "se pickup"
assert_not_contains "handoff (cloud): prints no cloud command in the cloud" "$out" "claude --cloud"
assert_true "handoff (cloud): origin has the cloud's commit" "$([ "$(git -C "$horigin" rev-parse feat-h)" = "$(git -C "$hcloud" rev-parse HEAD)" ] && echo 0 || echo 1)"

out=$(cd "$hcloud" && HOME="$hhome" CLAUDE_CODE_REMOTE=true SE_COLOR=never "$se" pickup 2>&1); rc=$?
assert_exit "pickup: refuses in a cloud session" 1 "$rc"
assert_contains "pickup: says where it runs" "$out" "runs on your machine"

# Back at the desk.
touch "$hrepo/stray.txt"
before=$(git -C "$hrepo" rev-parse HEAD)
out=$(pickup "$hrepo"); rc=$?
assert_exit "pickup: refuses uncommitted work" 1 "$rc"
assert_contains "pickup: lists the uncommitted file" "$out" "stray.txt"
assert_true "pickup: a refusal moves nothing" "$([ "$(git -C "$hrepo" rev-parse HEAD)" = "$before" ] && echo 0 || echo 1)"
rm -f "$hrepo/stray.txt"

out=$(pickup "$hrepo"); rc=$?
assert_exit "pickup: fast-forwards to the cloud's work" 0 "$rc"
assert_true "pickup: this checkout is at origin's commit" "$([ "$(git -C "$hrepo" rev-parse HEAD)" = "$(git -C "$horigin" rev-parse feat-h)" ] && echo 0 || echo 1)"
assert_contains "pickup: lists the commits it brought back" "$out" "cloud: tick item 2"
assert_contains "pickup: prints the cloud's Handoff note" "$out" "wire the pickup"
assert_not_contains "pickup: commits with a human author bring no authorship warning" "$out" "noreply@anthropic.com"
assert_true "pickup: the item the cloud ticked is ticked here" "$(grep -q -- '- \[x\] 2. second' "$hrepo/docs/plan/feat-h.md" && echo 0 || echo 1)"
out=$(cd "$hrepo" && HOME="$hhome" SE_COLOR=never "$se" 2>&1)
assert_not_contains "board: the cloud line clears once the note points back" "$out" "handed to the cloud"

out=$(pickup "$hrepo"); rc=$?
assert_exit "pickup: nothing new is not an error" 0 "$rc"
assert_contains "pickup: says nothing is new" "$out" "nothing new"

# The cloud commits a file this desk keeps ignored and private: pickup stops
# rather than replace it.
# ...committed under the cloud machine's own identity, which se flags on both
# sides: commit authorship stays human.
printf 'cloud copy\n' > "$hcloud/private.txt"
git -C "$hcloud" add private.txt
git -C "$hcloud" -c user.name=Claude -c user.email=noreply@anthropic.com commit -q -m "cloud: add private.txt"
out=$(cloud_handoff); rc=$?
assert_exit "handoff (cloud): a Claude-authored commit still goes out" 0 "$rc"
assert_contains "handoff (cloud): warns about a Claude-authored commit" "$out" "authored as Claude <noreply@anthropic.com>"
assert_contains "handoff (cloud): names the Claude-authored commit" "$out" "cloud: add private.txt"
assert_contains "handoff (cloud): says which variables to set" "$out" "GIT_AUTHOR_EMAIL"
printf '/private.txt\n' >> "$hrepo/.git/info/exclude"
printf 'desk only\n' > "$hrepo/private.txt"
before=$(git -C "$hrepo" rev-parse HEAD)
out=$(pickup "$hrepo"); rc=$?
assert_exit "pickup: refuses to overwrite an ignored local file" 1 "$rc"
assert_contains "pickup: names the file it would overwrite" "$out" "private.txt"
assert_true "pickup: the ignored file keeps the desk's copy" "$([ "$(cat "$hrepo/private.txt")" = "desk only" ] && echo 0 || echo 1)"
assert_true "pickup: an overwrite refusal moves nothing" "$([ "$(git -C "$hrepo" rev-parse HEAD)" = "$before" ] && echo 0 || echo 1)"
rm -f "$hrepo/private.txt"
out=$(pickup "$hrepo"); rc=$?
assert_exit "pickup: goes ahead once the local copy is moved aside" 0 "$rc"
assert_contains "pickup: warns about a Claude-authored commit it brought in" "$out" "authored as Claude <noreply@anthropic.com>"
assert_contains "pickup: names the Claude-authored commit" "$out" "cloud: add private.txt"

printf 'local\n' > "$hrepo/local.txt"
git -C "$hrepo" add local.txt
git -C "$hrepo" commit -q -m "local: more work"
out=$(pickup "$hrepo"); rc=$?
assert_exit "pickup: a checkout ahead of origin is not an error" 0 "$rc"
assert_contains "pickup: says there is nothing to pick up" "$out" "nothing to pick up"

printf 'cloud\n' > "$hcloud/cloud.txt"
git -C "$hcloud" add cloud.txt
git -C "$hcloud" commit -q -m "cloud: more work"
git -C "$hcloud" push -q origin feat-h 2>/dev/null
before=$(git -C "$hrepo" rev-parse HEAD)
out=$(pickup "$hrepo"); rc=$?
assert_exit "pickup: refuses diverged histories" 1 "$rc"
assert_contains "pickup: names the divergence" "$out" "diverged"
assert_contains "pickup: lists the local side" "$out" "local: more work"
assert_contains "pickup: lists the cloud side" "$out" "cloud: more work"
assert_true "pickup: a diverged refusal moves nothing" "$([ "$(git -C "$hrepo" rev-parse HEAD)" = "$before" ] && echo 0 || echo 1)"

printf '\n### Handoff → cloud, %s\n**Next:** again\n' "$today" >> "$hrepo/docs/plan/feat-h.md"
git -C "$hrepo" commit -q -am "handoff again"
out=$(handoff "$hrepo"); rc=$?
assert_exit "handoff: a rejected push fails" 1 "$rc"
assert_contains "handoff: a rejected push says to pick up first" "$out" "se pickup"
assert_true "handoff: never force-pushes over the cloud's work" "$([ "$(git -C "$horigin" rev-parse feat-h)" = "$(git -C "$hcloud" rev-parse HEAD)" ] && echo 0 || echo 1)"

git -C "$hrepo" checkout -q -b feat-local
printf '# plan\n\n## TODO\n- [ ] 1. x\n' > "$hrepo/docs/plan/feat-local.md"
git -C "$hrepo" add docs/plan/feat-local.md
git -C "$hrepo" commit -q -m "plan for a branch origin never saw"
out=$(pickup "$hrepo"); rc=$?
assert_exit "pickup: a failed fetch fails" 1 "$rc"
assert_contains "pickup: a failed fetch names the branch" "$out" "could not fetch feat-local from origin"
assert_contains "pickup: a failed fetch shows git's reason" "$out" "feat-local"
assert_true "pickup: a failed fetch shows more than the headline" "$([ "$(printf '%s\n' "$out" | grep -c .)" -ge 2 ] && echo 0 || echo 1)"
git -C "$hrepo" checkout -q feat-h

printf 'RESULT pass=%d fail=%d\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
