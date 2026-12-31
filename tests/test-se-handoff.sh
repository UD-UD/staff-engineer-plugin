#!/bin/bash
# `se handoff`, `se pickup` and `se teardown` when SSH to GitHub is refused.
# Three stand-ins, so nothing here touches the network beyond 127.0.0.1:
#   refuse.sh  an ssh with no usable key;
#   serve.sh   an ssh that works: it runs the upload-pack or receive-pack git
#              asked for against the bare repositories in a local folder;
#   SE_GITHUB_HTTPS  a file:// folder (or a local HTTP server that wants a
#              password and records every request) in place of github.com.
# The hand-off and teardown cases for a working origin stay in test-se.sh.
set -u
unset CLAUDE_CODE_REMOTE SE_CODEX SE_GITHUB_HTTPS \
  GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL \
  GIT_SSH GIT_SSH_COMMAND GIT_ASKPASS SSH_ASKPASS \
  GIT_CONFIG_GLOBAL GIT_CONFIG_PARAMETERS GIT_CONFIG_COUNT XDG_CONFIG_HOME

here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/.." && pwd)"
se="$root/scripts/se"

pass=0
fail=0

ok() { pass=$((pass + 1)); printf 'ok - %s\n' "$1"; }
notok() { fail=$((fail + 1)); printf 'not ok - %s\n' "$1"; }

assert_eq() { # desc expected actual
  if [ "$2" = "$3" ]; then ok "$1"; else notok "$1 (expected '$2', got '$3')"; fi
}
assert_contains() { # desc haystack needle
  case "$2" in
    *"$3"*) ok "$1" ;;
    *) notok "$1 (missing: $3; got: $2)" ;;
  esac
}
assert_not_contains() { # desc haystack needle
  case "$2" in
    *"$3"*) notok "$1 (unexpectedly present: $3; got: $2)" ;;
    *) ok "$1" ;;
  esac
}

tmpdir=$(mktemp -d)
server_pid=""
trap '[ -z "$server_pid" ] || kill "$server_pid" 2>/dev/null; rm -rf "$tmpdir"' EXIT
export SE_HOME="$tmpdir/se-home"
export HOME="$tmpdir/home"
export SE_COLOR=never
# A system gitconfig may name a credential helper or rewrite addresses.
export GIT_CONFIG_NOSYSTEM=1
# Say which ssh flags to use, so git does not probe the stand-ins with `ssh -G`.
export GIT_SSH_VARIANT=ssh
mkdir -p "$HOME"
reset_global() {
  printf '[user]\n\tname = Test\n\temail = test@example.com\n' > "$HOME/.gitconfig"
}
reset_global
today=$(date +%F)

# --- stand-ins --------------------------------------------------------------
sshlog="$tmpdir/ssh.log"
refuse="$tmpdir/refuse.sh"
cat > "$refuse" <<EOF
#!/bin/sh
printf 'call\n' >> "$sshlog"
echo "git@github.com: Permission denied (publickey)." >&2
exit 255
EOF
serve="$tmpdir/serve.sh"
cat > "$serve" <<EOF
#!/bin/sh
printf 'call\n' >> "$sshlog"
for last; do :; done
verb=\${last%% *}
path=\$(printf '%s' "\${last#* }" | tr -d "'")
exec git "\${verb#git-}" "\$SE_TEST_SSHROOT/\${path#/}"
EOF
chmod +x "$refuse" "$serve"
ssh_calls() { if [ -f "$sshlog" ]; then grep -c . "$sshlog"; else echo 0; fi; }

httplog="$tmpdir/http.log"
portfile="$tmpdir/http.port"
cat > "$tmpdir/server.py" <<'PY'
import http.server, sys

log, portfile = sys.argv[1:3]


class H(http.server.BaseHTTPRequestHandler):
    def answer(self):
        with open(log, "a") as f:
            f.write(self.requestline + "\n")
        self.send_response(401)
        self.send_header("WWW-Authenticate", 'Basic realm="stand-in"')
        self.send_header("Content-Length", "0")
        self.end_headers()

    do_GET = do_POST = answer

    def log_message(self, *args):
        pass


s = http.server.ThreadingHTTPServer(("127.0.0.1", 0), H)
with open(portfile, "w") as f:
    f.write(str(s.server_address[1]))
s.serve_forever()
PY
python3 -I "$tmpdir/server.py" "$httplog" "$portfile" >/dev/null 2>&1 &
server_pid=$!
disown "$server_pid" # no "Terminated" notice when the trap stops it
i=0
while [ ! -s "$portfile" ] && [ "$i" -lt 100 ]; do sleep 0.1; i=$((i + 1)); done
httpbase="http://127.0.0.1:$(cat "$portfile" 2>/dev/null)/"
http_requests() { if [ -f "$httplog" ]; then grep -c . "$httplog"; else echo 0; fi; }

# --- fixtures ----------------------------------------------------------------
# fix <name>: $gh/acme/widgets.git stands for the repository on GitHub, $desk is
# a checkout on branch `feat`, ready to hand off, origin git@github.com:….
fix() {
  reset_global
  rm -f "$sshlog" "$httplog"
  gh="$tmpdir/$1/gh" desk="$tmpdir/$1/desk"
  bare="$gh/acme/widgets.git"
  mkdir -p "$gh/acme" "$desk"
  git init -q --bare -b main "$bare"
  git -C "$desk" init -q -b main
  printf '# f\n' > "$desk/README.md"
  git -C "$desk" add -A && git -C "$desk" commit -q -m init
  git -C "$desk" remote add origin "$bare"
  git -C "$desk" push -q -u origin main 2>/dev/null
  git -C "$desk" checkout -q -b feat
  mkdir -p "$desk/docs/plan"
  printf '# plan\n\n## Handoffs\n\n### Handoff → cloud, %s\n**Next:** go\n' "$today" > "$desk/docs/plan/feat.md"
  git -C "$desk" add -A && git -C "$desk" commit -q -m plan
  git -C "$desk" remote set-url origin git@github.com:acme/widgets.git
  standin="file://$gh/"
}
# A commit on <branch> of the stand-in that the desk does not have.
elsewhere() { # branch -> sets $theirs
  local other="$tmpdir/other.$RANDOM$RANDOM"
  git clone -q "$bare" "$other" 2>/dev/null
  git -C "$other" checkout -q "$1" 2>/dev/null || git -C "$other" checkout -q -b "$1"
  printf 'theirs\n' > "$other/theirs.txt"
  git -C "$other" add theirs.txt && git -C "$other" commit -q -m "cloud work"
  git -C "$other" push -q origin "$1" 2>/dev/null
  theirs=$(git -C "$other" rev-parse HEAD)
}
# run <ssh stand-in> <https base> <verb...>: se in $desk, stdin closed, killed
# after 30 seconds so a prompt or a hang fails instead of stopping the suite.
run() { # sets $out $rc
  local ssh=$1 base=$2
  shift 2
  out=$(cd "$desk" && GIT_SSH_COMMAND="$ssh" SE_GITHUB_HTTPS="$base" SE_TEST_SSHROOT="$gh" \
    perl -e 'alarm 30; exec @ARGV' "$se" "$@" 2>&1 <&-)
  rc=$?
}
head_of() { git -C "$desk" rev-parse HEAD; }
ref_in() { git -C "$1" rev-parse --verify -q "$2"; }
upstream() { git -C "$desk" rev-parse --abbrev-ref 'feat@{upstream}' 2>/dev/null; }
rewrites() { git -C "$desk" config --get-regexp '^url\..*insteadof$'; }

# --- the second attempt ------------------------------------------------------
fix c1
run "$refuse" "$standin" handoff
assert_eq "C2.1 handoff with SSH refused exits 0" 0 "$rc"
assert_eq "C2.1 the stand-in has the branch at this commit" "$(head_of)" "$(ref_in "$bare" refs/heads/feat)"
assert_eq "C2.1 refs/remotes/origin/feat is this commit" "$(head_of)" "$(ref_in "$desk" refs/remotes/origin/feat)"
assert_eq "C2.1 the upstream is origin/feat" "origin/feat" "$(upstream)"
assert_eq "C2.1 SSH was tried once first" 1 "$(ssh_calls)"
assert_contains "C2.1 says it pushed" "$out" "pushed feat at "
assert_not_contains "C2.1 a fallback that worked shows no failure" "$out" "Permission denied"
assert_eq "C2.2 the fetch address is unchanged" "git@github.com:acme/widgets.git" "$(git -C "$desk" remote get-url origin)"
assert_eq "C2.2 the push address is unchanged" "git@github.com:acme/widgets.git" "$(git -C "$desk" remote get-url --push origin)"
assert_eq "C2.2 no url rewrite is left in the local or global config" "" "$(rewrites)"

fix c3
run "$serve" "$httpbase" handoff
assert_eq "C2.3 handoff over working SSH exits 0" 0 "$rc"
assert_eq "C2.3 the push went over SSH" "$(head_of)" "$(ref_in "$bare" refs/heads/feat)"
assert_eq "C2.3 SSH was used once" 1 "$(ssh_calls)"
assert_eq "C2.3 the https stand-in got no request" 0 "$(http_requests)"

fix c4
git -C "$desk" push -q "$bare" feat 2>/dev/null
elsewhere feat
run "$serve" "$httpbase" handoff
assert_eq "C2.4 a push rejected over SSH exits 1" 1 "$rc"
assert_contains "C2.4 the answer is the same as today" "$out" "se handoff: push rejected — origin/feat has commits this checkout lacks; run se pickup first"
assert_eq "C2.4 one SSH attempt" 1 "$(ssh_calls)"
assert_eq "C2.4 not retried over https" 0 "$(http_requests)"
assert_not_contains "C2.4 no second reason" "$out" "over https"

fix c5
git -C "$desk" push -q "$bare" feat 2>/dev/null
elsewhere feat
run "$refuse" "$standin" handoff
assert_eq "C2.5 SSH refused then rejected over https exits 1" 1 "$rc"
assert_contains "C2.5 the answer is push rejected" "$out" "se handoff: push rejected — origin/feat has commits this checkout lacks; run se pickup first"
assert_contains "C2.5 git's own rejection is shown" "$out" "[rejected]"
assert_eq "C2.5 origin's branch has not moved" "$theirs" "$(ref_in "$bare" refs/heads/feat)"

fix c6
run "$refuse" "file://$tmpdir/c6/nothing/" handoff
assert_eq "C2.6 both ways failing exits 1" 1 "$rc"
assert_contains "C2.6 nothing was handed off" "$out" "se handoff: push to origin failed — nothing was handed off:"
assert_contains "C2.6 the SSH reason is labelled" "$out" "over SSH:"
assert_contains "C2.6 the SSH reason is shown" "$out" "Permission denied (publickey)"
assert_contains "C2.6 the https reason is labelled" "$out" "over https (file://$tmpdir/c6/nothing/):"
assert_contains "C2.6 the https reason is shown" "$out" "nothing/acme/widgets.git' does not appear to be a git repository"
assert_not_contains "C2.6 does not claim a push" "$out" "pushed feat"
assert_eq "C2.6 no tracking ref is written" "" "$(ref_in "$desk" refs/remotes/origin/feat)"

fix c7
git -C "$desk" remote set-url origin ssh://git@github.com/acme/widgets.git
run "$refuse" "$standin" handoff
assert_eq "C2.7 the ssh:// form gets the second attempt" 0 "$rc"
assert_eq "C2.7 the stand-in has the branch" "$(head_of)" "$(ref_in "$bare" refs/heads/feat)"

fix c8
git -C "$desk" remote set-url origin git@gitlab.com:x/y.git
run "$refuse" "$httpbase" handoff
assert_eq "C2.8 another host exits 1" 1 "$rc"
assert_eq "C2.8 one attempt" 1 "$(ssh_calls)"
assert_eq "C2.8 one reason" 1 "$(printf '%s\n' "$out" | grep -c 'Permission denied')"
assert_not_contains "C2.8 no second attempt is reported" "$out" "over https"
assert_eq "C2.8 the https stand-in got no request" 0 "$(http_requests)"

fix c9
git -C "$desk" remote set-url --push origin "$tmpdir/c9/nowhere.git"
run "$refuse" "$httpbase" handoff
assert_eq "C2.9 a push address that is a missing folder exits 1" 1 "$rc"
assert_contains "C2.9 says the push failed" "$out" "se handoff: push to origin failed — nothing was handed off:"
assert_eq "C2.9 fails once" 1 "$(printf '%s\n' "$out" | grep -c 'does not appear to be a git repository')"
assert_eq "C2.9 no SSH attempt" 0 "$(ssh_calls)"
assert_eq "C2.9 no second attempt over https" 0 "$(http_requests)"

# The owner's rewrite turns https addresses into SSH ones.
for key in insteadOf pushInsteadOf; do
  for saved in git@github.com:acme/widgets.git https://github.com/acme/widgets.git; do
    fix "c10-$key-${saved%%:*}"
    git config --global "url.git@github.com:.$key" https://github.com/
    git -C "$desk" remote set-url origin "$saved"
    run "$refuse" "$standin" handoff
    assert_eq "C2.10 $key, saved $saved: exits 0" 0 "$rc"
    assert_eq "C2.10 $key, saved $saved: the second attempt reached the stand-in" "$(head_of)" "$(ref_in "$bare" refs/heads/feat)"
  done
done
reset_global

# --- a translated git ---------------------------------------------------------
# A stand-in `git` that words push and fetch failures in German unless it runs
# under LC_ALL=C, as a git with translations installed would.
realgit=$(command -v git)
mkdir -p "$tmpdir/de"
cat > "$tmpdir/de/git" <<EOF
#!/bin/bash
net=""
for a in "\$@"; do case "\$a" in push|fetch) net=1 ;; esac; done
if [ -z "\$net" ] || [ "\${LC_ALL:-}" = C ]; then exec "$realgit" "\$@"; fi
err=\$(mktemp "$tmpdir/de/err.XXXXXX")
"$realgit" "\$@" 2>"\$err"
rc=\$?
sed -e 's/\[rejected\]/[abgelehnt]/' -e 's/fetch first/zuerst anfordern/' -e 's/non-fast-forward/kein Vorspulen/' \\
  -e 's/Could not read from remote repository/Konnte nicht vom Remote-Repository lesen/' \\
  -e 's/Permission denied (publickey)/Zugriff verweigert/' "\$err" >&2
rm -f "\$err"
exit \$rc
EOF
chmod +x "$tmpdir/de/git"
german() { # run args, under a German locale with the translated git first
  local PATH="$tmpdir/de:$PATH"
  export PATH
  LANG=de_DE.UTF-8 LC_ALL=de_DE.UTF-8 run "$@" 2>/dev/null
}

fix c11a
git -C "$desk" push -q "$bare" feat 2>/dev/null
elsewhere feat
german "$serve" "$httpbase" handoff
assert_contains "C2.11 German locale: a rejection over SSH is still a rejection" "$out" "se handoff: push rejected"
assert_eq "C2.11 German locale: and is not retried (one SSH attempt)" 1 "$(ssh_calls)"
assert_eq "C2.11 German locale: and is not retried (nothing over https)" 0 "$(http_requests)"

fix c11b
git -C "$desk" push -q "$bare" feat 2>/dev/null
elsewhere feat
german "$refuse" "$standin" handoff
assert_contains "C2.11 German locale: a refused connection is retried and its rejection recognised" "$out" "se handoff: push rejected"
assert_eq "C2.11 German locale: origin's branch has not moved" "$theirs" "$(ref_in "$bare" refs/heads/feat)"

# --- pickup -------------------------------------------------------------------
fix c12
git -C "$desk" push -q "$bare" feat 2>/dev/null
elsewhere feat
run "$refuse" "$standin" pickup
assert_eq "C2.12 pickup with SSH refused exits 0" 0 "$rc"
assert_eq "C2.12 the checkout fast-forwarded to the stand-in's commit" "$theirs" "$(head_of)"
assert_eq "C2.12 refs/remotes/origin/feat is that commit" "$theirs" "$(ref_in "$desk" refs/remotes/origin/feat)"
assert_contains "C2.12 lists what came back" "$out" "cloud work"

fix c13
before=$(head_of)
asked="$tmpdir/c13/asked"
askpass="$tmpdir/c13/askpass.sh"
printf '#!/bin/sh\necho asked >> "%s"\necho secret\n' "$asked" > "$askpass"
chmod +x "$askpass"
git config --global core.askPass "$askpass"
started=$SECONDS
GIT_ASKPASS="$askpass" SSH_ASKPASS="$askpass" run "$refuse" "$httpbase" pickup
took=$((SECONDS - started))
assert_eq "C2.13 pickup exits 1" 1 "$rc"
assert_eq "C2.13 without waiting (under 15s)" yes "$([ "$took" -lt 15 ] && echo yes || echo "no: ${took}s")"
assert_contains "C2.13 keeps the message" "$out" "se pickup: could not fetch feat from origin:"
assert_contains "C2.13 shows the SSH reason" "$out" "Permission denied (publickey)"
assert_contains "C2.13 shows the https reason" "$out" "terminal prompts disabled"
assert_eq "C2.13 the https side was asked" yes "$([ "$(http_requests)" -gt 0 ] && echo yes || echo no)"
assert_eq "C2.13 no askpass program was run" no "$([ -e "$asked" ] && echo yes || echo no)"
assert_eq "C2.13 HEAD has not moved" "$before" "$(head_of)"
reset_global

# --- teardown -------------------------------------------------------------------
# merged <name>: branch feat-t has its own worktree and is merged on the
# stand-in, which the desk has not fetched.
merged() {
  fix "$1"
  git -C "$desk" checkout -q main
  wt="$desk/.claude/worktrees/feat-t"
  printf '.claude/\n' >> "$desk/.git/info/exclude"
  git -C "$desk" worktree add -q -b feat-t "$wt" main
  printf 'y\n' > "$wt/b.txt"
  git -C "$wt" add b.txt && git -C "$wt" commit -q -m work
  git -C "$wt" push -q "$bare" feat-t 2>/dev/null
  local other="$tmpdir/$1/other"
  git clone -q "$bare" "$other" 2>/dev/null
  git -C "$other" merge -q --no-ff -m merge origin/feat-t >/dev/null
  git -C "$other" push -q origin main 2>/dev/null
}
note="se teardown: could not fetch main from origin — judging against origin/main as it stands locally"

merged c14a
run "$refuse" "$standin" teardown feat-t
assert_eq "C2.14 teardown with SSH refused exits 0" 0 "$rc"
assert_eq "C2.14 the worktree is gone" no "$([ -d "$wt" ] && echo yes || echo no)"
assert_eq "C2.14 the branch is gone" "" "$(ref_in "$desk" refs/heads/feat-t)"
assert_not_contains "C2.14 no could-not-fetch note" "$out" "could not fetch"

merged c14b
run "$refuse" "file://$tmpdir/c14b/nothing/" teardown feat-t
assert_eq "C2.14 both ways failing: the unmerged-looking branch is refused" 1 "$rc"
assert_eq "C2.14 both ways failing: the note is the one line of today" "$note" "$(printf '%s\n' "$out" | grep 'could not fetch')"
assert_not_contains "C2.14 both ways failing: no SSH reason is added" "$out" "Permission denied"
assert_not_contains "C2.14 both ways failing: no https reason is added" "$out" "does not appear"

merged c15
hookrec="$tmpdir/c15/hook"
mkdir -p "$wt/docs/architecture" "$desk/docs/architecture"
printf 'docs/architecture/\n' >> "$desk/.git/info/exclude"
printf '{}\n' > "$desk/docs/architecture/worktree.json"
printf '{"preDelete": ["printf %%s \\"${GIT_SSH_COMMAND:-unset} ${GIT_CONFIG_PARAMETERS:-unset}\\" > %s"]}\n' "$hookrec" \
  > "$wt/docs/architecture/worktree.json"
# The stand-in comes from core.sshCommand, so the caller exports nothing.
git -C "$desk" config core.sshCommand "$refuse"
out=$(cd "$desk" && SE_GITHUB_HTTPS="$standin" perl -e 'alarm 30; exec @ARGV' "$se" teardown feat-t 2>&1 <&-); rc=$?
assert_eq "C2.15 teardown through the fallback exits 0" 0 "$rc"
assert_not_contains "C2.15 the fallback fetched" "$out" "could not fetch"
assert_eq "C2.15 the preDelete hook saw neither variable" "unset unset" "$(cat "$hookrec" 2>/dev/null)"

# --- pickup: the cloud's own branch ------------------------------------------
# A cloud session works on claude/<title>-xxxxxx unless it switches to ours.
# ready <name>: the desk has handed `feat` off; $start is its commit.
ready() {
  fix "$1"
  run "$serve" "$httpbase" handoff
  start=$(head_of)
}
cloud_clone() { # <start branch> -> sets $cloud, a fresh clone on that branch
  cloud="$tmpdir/cloud.$RANDOM$RANDOM"
  git clone -q "$bare" "$cloud" 2>/dev/null
  git -C "$cloud" checkout -q "$1"
}
cloud_commit() { # subject: a commit in $cloud, sets $tip
  printf '%s\n' "$1" >> "$cloud/cloud.txt"
  git -C "$cloud" add -A && git -C "$cloud" commit -q -m "$1"
  tip=$(git -C "$cloud" rev-parse HEAD)
}
cloud_note() { # the hand-back note in this branch's plan, committed; sets $tip
  printf '\n### Handoff → local, %s\n**Done:** it\n**Next:** wire the pickup\n' "$today" >> "$cloud/docs/plan/feat.md"
  git -C "$cloud" add -A && git -C "$cloud" commit -q -m "cloud: hand back"
  tip=$(git -C "$cloud" rev-parse HEAD)
}
cloud_push() { git -C "$cloud" push -q origin "HEAD:refs/heads/$1" 2>/dev/null; }
# cloud_work <start branch> <claude/ branch> <subject>: one commit and the note.
cloud_work() {
  cloud_clone "$1"
  cloud_commit "$3"
  cloud_note
  cloud_push "$2"
}
pickup() { run "$serve" "$httpbase" pickup; }

one=claude/cloud-session-startup-abc123
two=claude/another-title-abc123

ready p1
cloud_work feat "$one" "cloud: item one"
pickup
assert_eq "C4.1 exits 0" 0 "$rc"
assert_eq "C4.1 fast-forwarded to the claude/ tip" "$tip" "$(head_of)"
assert_contains "C4.1 names the branch" "$out" "picked up 2 commit(s) from origin/$one:"
assert_contains "C4.1 lists the commits" "$out" "cloud: item one"
assert_contains "C4.1 prints the note it brought back" "$out" "wire the pickup"
assert_not_contains "C4.1 does not also say nothing new" "$out" "nothing new"

ready p2
cloud_clone main
cloud_commit "cloud: from main"
cloud_push "$one"
pickup
assert_eq "C4.2 exits 0" 0 "$rc"
assert_eq "C4.2 HEAD has not moved" "$start" "$(head_of)"
assert_contains "C4.2 says nothing new" "$out" "nothing new on origin/feat"
assert_not_contains "C4.2 the branch is not mentioned" "$out" "$one"

ready p3
cloud_clone feat
cloud_commit "cloud: other work"
cloud_push "$one"
pickup
assert_eq "C4.3 exits 0" 0 "$rc"
assert_eq "C4.3 HEAD has not moved" "$start" "$(head_of)"
assert_contains "C4.3 named, with the reason" "$out" "origin/$one goes past this commit but was left alone: its plan carries no new hand-back note for feat."
assert_contains "C4.3 gives the command to take it by hand" "$out" "git merge --ff-only origin/$one"
assert_contains "C4.3 nothing was picked up" "$out" "nothing new on origin/feat"

ready p4a
cloud_work feat "$one" "cloud: first"
cloud_work feat "$two" "cloud: second"
pickup
assert_eq "C4.4 two side by side: exits 1" 1 "$rc"
assert_eq "C4.4 two side by side: HEAD has not moved" "$start" "$(head_of)"
assert_contains "C4.4 two side by side: lists the first" "$out" "origin/$one"
assert_contains "C4.4 two side by side: lists the second" "$out" "origin/$two"
assert_contains "C4.4 two side by side: says there is more than one" "$out" "more than one"
assert_not_contains "C4.4 two side by side: no nothing new" "$out" "nothing new"

ready p4b
cloud_work feat "$one" "cloud: first"
cloud_commit "cloud: further"
cloud_push "$two"
pickup
assert_eq "C4.4 one holds the other: exits 1" 1 "$rc"
assert_eq "C4.4 one holds the other: HEAD has not moved" "$start" "$(head_of)"
assert_contains "C4.4 one holds the other: lists the shorter" "$out" "origin/$one"
assert_contains "C4.4 one holds the other: lists the longer" "$out" "origin/$two"

ready p5
cloud_work feat "$one" "cloud: deleted work"
git -C "$desk" fetch -q "$bare" '+refs/heads/claude/*:refs/remotes/origin/claude/*'
assert_eq "C4.5 the earlier fetch left a tracking ref" "$tip" "$(ref_in "$desk" "refs/remotes/origin/$one")"
git -C "$bare" branch -q -D "$one"
pickup
assert_eq "C4.5 exits 0" 0 "$rc"
assert_eq "C4.5 HEAD has not moved" "$start" "$(head_of)"
assert_not_contains "C4.5 the deleted branch is not offered" "$out" "$one"
assert_eq "C4.5 the tracking ref is pruned" "" "$(ref_in "$desk" "refs/remotes/origin/$one")"
assert_eq "C4.5 origin/feat is kept" "$start" "$(ref_in "$desk" refs/remotes/origin/feat)"

ready p6
cloud_work feat "$one" "cloud: beside the desk"
printf 'desk\n' > "$desk/desk.txt"
git -C "$desk" add desk.txt && git -C "$desk" commit -q -m "desk: unpushed"
before=$(head_of)
pickup
assert_eq "C4.6 exits 1" 1 "$rc"
assert_eq "C4.6 HEAD has not moved" "$before" "$(head_of)"
assert_contains "C4.6 says the two have diverged" "$out" "feat and origin/$one have diverged"
assert_contains "C4.6 lists the desk's side" "$out" "desk: unpushed"
assert_contains "C4.6 lists the cloud's side" "$out" "cloud: beside the desk"
assert_not_contains "C4.6 does not say there is nothing to pick up" "$out" "nothing to pick up"

ready p7
cloud_clone feat
cloud_commit "cloud: on our branch"
cloud_push feat
middle=$tip
cloud_commit "cloud: then its own"
cloud_note
cloud_push "$one"
pickup
assert_eq "C4.7 exits 0" 0 "$rc"
assert_eq "C4.7 ends at the claude/ tip" "$tip" "$(head_of)"
assert_eq "C4.7 origin/feat was fetched" "$middle" "$(ref_in "$desk" refs/remotes/origin/feat)"
assert_contains "C4.7 the first step is reported" "$out" "picked up 1 commit(s) from origin/feat:"
assert_contains "C4.7 and the second" "$out" "picked up 2 commit(s) from origin/$one:"
assert_not_contains "C4.7 never says nothing new" "$out" "nothing new"

ready p8
cloud_work feat "$one" "cloud: pushed twice"
cloud_push feat
pickup
assert_eq "C4.8 exits 0" 0 "$rc"
assert_eq "C4.8 fast-forwarded" "$tip" "$(head_of)"
assert_eq "C4.8 one fast-forward" 1 "$(printf '%s\n' "$out" | grep -c 'picked up')"
assert_eq "C4.8 the commits are listed once" 1 "$(printf '%s\n' "$out" | grep -c 'cloud: pushed twice')"
assert_not_contains "C4.8 no more-than-one stop" "$out" "more than one"

# An ssh that serves the first connection and is refused from then on, so the
# fetch of origin/feat works and the fetch of claude/* does not.
once="$tmpdir/once.sh"
cat > "$once" <<EOF
#!/bin/sh
if [ -e "\$SE_TEST_SSHROOT/used" ]; then
  echo "ssh: connect to host github.com port 22: Connection refused" >&2
  exit 255
fi
: > "\$SE_TEST_SSHROOT/used"
exec "$serve" "\$@"
EOF
chmod +x "$once"
ready p9
cloud_work feat "$one" "cloud: unreachable"
git -C "$desk" update-ref -d refs/remotes/origin/feat
run "$once" "file://$tmpdir/p9/nothing/" pickup
assert_eq "C4.9 the fetch of origin/feat had worked" "$start" "$(ref_in "$desk" refs/remotes/origin/feat)"
assert_eq "C4.9 exits 1" 1 "$rc"
assert_contains "C4.9 says which fetch failed" "$out" "se pickup: could not fetch the claude/ branches from origin:"
assert_contains "C4.9 git's SSH reason" "$out" "Connection refused"
assert_contains "C4.9 git's https reason" "$out" "does not appear to be a git repository"
assert_not_contains "C4.9 never says nothing new" "$out" "nothing new"
assert_eq "C4.9 HEAD has not moved" "$start" "$(head_of)"

ready p10
pickup
assert_eq "C4.10 no claude/ branch: exits 0" 0 "$rc"
assert_eq "C4.10 the first line is today's" "nothing new on origin/feat" "$(printf '%s\n' "$out" | head -1)"
assert_not_contains "C4.10 no claude/ branch is mentioned" "$out" "claude/"
elsewhere feat
pickup
assert_eq "C4.10 origin/feat moved: exits 0" 0 "$rc"
assert_eq "C4.10 origin/feat moved: fast-forwarded" "$theirs" "$(head_of)"

ready p11
cloud_clone feat
GIT_AUTHOR_NAME=Claude GIT_AUTHOR_EMAIL=noreply@anthropic.com \
  GIT_COMMITTER_NAME=Claude GIT_COMMITTER_EMAIL=noreply@anthropic.com \
  cloud_commit "cloud: as claude"
unset GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL
cloud_note
cloud_push claude/x
pickup
assert_eq "C4.11 exits 0" 0 "$rc"
assert_eq "C4.11 fast-forwarded from claude/x" "$tip" "$(head_of)"
assert_eq "C4.11 the upstream is still origin/feat" "origin/feat" "$(upstream)"
assert_eq "C4.11 no local claude/ branch" "" "$(git -C "$desk" for-each-ref refs/heads/claude)"
assert_contains "C4.11 authorship warning" "$out" "1 commit(s) authored as Claude <noreply@anthropic.com>"
assert_contains "C4.11 names the commit" "$out" "cloud: as claude"

# An earlier round's branch, whose work then came in squashed, note and all.
ready p12a
cloud_work feat "$one" "cloud: earlier round"
git -C "$desk" fetch -q "$bare" "$one"
git -C "$desk" merge -q --squash FETCH_HEAD >/dev/null
git -C "$desk" commit -q -m "desk: squashed round"
git -C "$desk" push -q "$bare" feat 2>/dev/null
before=$(head_of)
pickup
assert_eq "C4.12 squashed with its note: exits 0" 0 "$rc"
assert_eq "C4.12 squashed with its note: HEAD has not moved" "$before" "$(head_of)"
assert_contains "C4.12 squashed with its note: nothing new" "$out" "nothing new on origin/feat"

# The same, when only the work came in: the note is still new to this checkout,
# and only the branch holding neither commit says it is stale.
ready p12b
cloud_work feat "$one" "cloud: earlier round"
printf 'squashed\n' > "$desk/cloud.txt"
git -C "$desk" add cloud.txt && git -C "$desk" commit -q -m "desk: squashed without the note"
git -C "$desk" push -q "$bare" feat 2>/dev/null
before=$(head_of)
pickup
assert_eq "C4.12 squashed without its note: exits 0" 0 "$rc"
assert_eq "C4.12 squashed without its note: HEAD has not moved" "$before" "$(head_of)"
assert_contains "C4.12 squashed without its note: nothing new" "$out" "nothing new on origin/feat"
assert_not_contains "C4.12 squashed without its note: the branch is not mentioned" "$out" "$one"

ready p13
cloud_work feat feat "cloud: the round that came back"
pickup
back=$(head_of)
assert_eq "C4.13 the round before is back, with its note" "$tip" "$back"
cloud_clone feat
cloud_commit "cloud: other work"
cloud_push "$two"
pickup
assert_eq "C4.13 exits 0" 0 "$rc"
assert_eq "C4.13 HEAD has not moved" "$back" "$(head_of)"
assert_contains "C4.13 named and left alone" "$out" "origin/$two goes past this commit but was left alone: its plan carries no new hand-back note for feat."
assert_contains "C4.13 nothing was picked up" "$out" "nothing new on origin/feat"

# --- handoff --start: the cloud session is started here ----------------------
# A real `claude --cloud` creates a real cloud session, so no run below may
# reach one: the stand-in is first on PATH from here on, and the suite stops if
# it is not. The one case without any claude builds its own PATH.
unset SE_CLOUD_WAIT
stub="$tmpdir/stub"
rec="$tmpdir/claude-rec"
export SE_TEST_CLAUDE="$rec"
mkdir -p "$stub"
cat > "$stub/claude" <<'EOF'
#!/bin/bash
[ "${1:-}" != "agents" ] || exit 1
if ! { [ -t 0 ] && [ -t 1 ]; }; then echo "stand-in: needs a terminal" >&2; exit 1; fi
d=$SE_TEST_CLAUDE
echo run >> "$d/runs"
echo "$$" >> "$d/pids"
echo "$#" > "$d/argc"
printf '%s\n' "$@" > "$d/args"
id=${SE_TEST_ID:-session_01AbCdEf23}
link() {
  printf '\033[?25l\033[1mCreated cloud session: %s\033[0m\r\n' "${SE_TEST_TITLE:-Cloud session startup trial}"
  printf 'View: \033[36mhttps://claude.ai/code/%s?from=cli&m=0\033[39m\r\n' "$id"
  printf 'Resume with: claude --teleport %s\r\n\033[?25h' "$id"
}
hang() { sleep 300 & echo "$!" >> "$d/pids"; wait; }
ask() {
  printf 'Do you trust this folder? (y/n) '
  while :; do
    if IFS= read -r -n1 c; then echo "got[$c]" >> "$d/typed"; else sleep 1; fi
  done
}
# The "trust this folder" dialog, as claude draws it: every word is placed by a
# cursor move (forward, or to a column), with colour codes around them.
dialog() {
  printf '\033[2J\033[H\033[1m\033[33mTrust\033[1Cthis\033[Cfolder?\033[0m\r\n'
  printf '\033[2m/work/acme/widgets\033[0m\r\n'
  printf 'Files\033[1Chere\033[1Ccan\033[1Crun\033[1Ccode\033[1Cwithout\033[1Casking.\033[3CLearn\033[1Cmore\r\n'
  printf '\033[36m\342\235\257\033[1CNo,\033[1Cexit\033[0m\r\n'
  printf '\033[3GYes,\033[8GI\033[10Gtrust\033[16Gthis\033[21Gfolder\r\n'
  printf '\033[2menter\033[1Cto\033[1Cconfirm\033[1C\302\267\033[1Cesc\033[1Cto\033[1Ccancel\033[0m\r\n'
}
listen() { # records whatever is typed at it, and never ends by itself
  while :; do
    if IFS= read -r -n1 c; then echo "got[$c]" >> "$d/typed"; else sleep 1; fi
  done
}
case "${SE_TEST_MODE:-normal}" in
  trust) dialog; listen ;;
  trustexit) dialog; exit 1 ;;
  login) printf 'Do\033[1Cyou\033[1Cwant\033[1Cto\033[1Clog\033[1Cin?\033[1C(y/n) '; listen ;;
  normal) link ;;
  nolink) echo "Sessions are listed on the web." ;;
  fail) echo "Error: you are not signed in" >&2; exit 1 ;;
  ask) ask ;;
  stubborn) trap '' TERM HUP INT; ask ;;
  hang) link; hang ;;
  linkfail) link; exit 3 ;;
  late) link; exec </dev/null >/dev/null 2>&1; sleep 1 ;;
  notgithub)
    link
    printf 'Branch feat is not on GitHub, so the cloud session starts from its own commit, which origin/main has (e29e26d5a56b).\r\n' ;;
esac
EOF
chmod +x "$stub/claude"
PATH="$stub:$PATH"
export PATH
[ "$(command -v claude)" = "$stub/claude" ] || { echo "not ok - the stand-in claude is not first on PATH"; exit 1; }

esc=$(printf '\033')
cr=$(printf '\r')
url=https://claude.ai/code/session_01AbCdEf23
claude_reset() { rm -rf "$rec"; mkdir -p "$rec"; unset SE_TEST_MODE SE_TEST_ID SE_TEST_TITLE; }
runs() { if [ -f "$rec/runs" ]; then grep -c . "$rec/runs"; else echo 0; fi; }
kept() { git -C "$desk" config "branch.${1:-feat}.secloudsession"; }
keep() { git -C "$desk" config branch.feat.secloudsession "$1"; }
begin() { claude_reset; fix "$1"; }
start() { run "$serve" "$httpbase" handoff --start "$@"; }
left_running() { # -> the stand-in's processes still alive after a moment
  local p i alive
  for i in 1 2 3 4 5 6 7 8 9 10; do
    alive=""
    for p in $(cat "$rec/pids" 2>/dev/null); do
      ! kill -0 "$p" 2>/dev/null || alive="$alive $p"
    done
    [ -n "$alive" ] || break
    sleep 0.2
  done
  printf '%s' "$alive"
}
under() { [ "$1" -lt "$2" ] && echo yes || echo "no: ${1}s"; }

begin c51
start
assert_eq "C5.1 --start exits 0" 0 "$rc"
assert_eq "C5.1 the stand-in ran once, with a terminal on both ends" 1 "$(runs)"
assert_eq "C5.1 the id is kept with the branch" session_01AbCdEf23 "$(kept)"
assert_contains "C5.1 says the session is running" "$out" "the cloud session for feat is running: $url"
assert_eq "C5.1 the branch was pushed" "$(head_of)" "$(ref_in "$bare" refs/heads/feat)"
assert_not_contains "C5.1 no command to paste" "$out" 'claude --cloud "'
assert_not_contains "C5.1 no warning for a clean exit" "$out" "claude exited"
assert_not_contains "C5.1 no stopped warning for a clean exit" "$out" "was stopped"

assert_eq "C5.2 two arguments" 2 "$(cat "$rec/argc")"
assert_eq "C5.2 the first is --cloud" --cloud "$(sed -n 1p "$rec/args")"
prompt=$(sed -n 2p "$rec/args")
assert_contains "C5.2 the prompt names the branch and says to switch to it" "$prompt" "Continue branch feat. If the checkout is on another branch, fetch feat and switch to it first. Stay on it and push only to it."
assert_contains "C5.2 the prompt names the plan" "$prompt" "Read docs/plan/feat.md, its last '### Handoff → cloud' note first"
assert_contains "C5.2 the prompt arrived whole, to its end" "$prompt" "commit, with no AI attribution of any kind; push this branch."

begin c51w
SE_CLOUD_WAIT=abc start
assert_eq "C5.1 a SE_CLOUD_WAIT that is no number falls back" session_01AbCdEf23 "$(kept)"
begin c51l
SE_TEST_MODE=late start
assert_eq "C5.1 terminal closed before the exit: exits 0" 0 "$rc"
assert_eq "C5.1 terminal closed before the exit: kept" session_01AbCdEf23 "$(kept)"
assert_not_contains "C5.1 terminal closed before the exit: waited for, not stopped" "$out" "was stopped"

n=0
for args in "--strat" "--again" "--start now" "feat"; do
  n=$((n + 1))
  begin "c53-$n"
  # shellcheck disable=SC2086
  run "$serve" "$httpbase" handoff $args
  assert_eq "C5.3 '$args' exits 2" 2 "$rc"
  assert_contains "C5.3 '$args' prints the usage" "$out" "se handoff: usage: se handoff [--start [--again]]"
  assert_eq "C5.3 '$args' pushed nothing" "" "$(ref_in "$bare" refs/heads/feat)"
  assert_eq "C5.3 '$args' ran no claude" 0 "$(runs)"
done

begin c54
printf '\n### Handoff → local, %s\n**Next:** back\n' "$today" >> "$desk/docs/plan/feat.md"
git -C "$desk" commit -q -am "note back"
CLAUDE_CODE_REMOTE=true start
assert_eq "C5.4 refused in a cloud session" 1 "$rc"
assert_contains "C5.4 says why" "$out" "se handoff: --start runs on your machine"
assert_eq "C5.4 nothing was pushed" "" "$(ref_in "$bare" refs/heads/feat)"
assert_eq "C5.4 the stand-in was not run" 0 "$(runs)"
unset CLAUDE_CODE_REMOTE

begin c55
keep session_old111
start
assert_eq "C5.5 a kept link refuses --start" 1 "$rc"
assert_contains "C5.5 names the link" "$out" "https://claude.ai/code/session_old111"
assert_contains "C5.5 says what to do" "$out" "run se pickup first, or pass --again"
assert_eq "C5.5 the stand-in was never run" 0 "$(runs)"
assert_eq "C5.5 nothing was pushed" "" "$(ref_in "$bare" refs/heads/feat)"
assert_eq "C5.5 the old link stays" session_old111 "$(kept)"
start --again
assert_eq "C5.5 --again exits 0" 0 "$rc"
assert_eq "C5.5 --again runs the stand-in" 1 "$(runs)"
assert_eq "C5.5 --again keeps the new id" session_01AbCdEf23 "$(kept)"

for mode in nolink fail ask; do
  begin "c56-$mode"
  keep session_old111
  SE_TEST_MODE=$mode SE_CLOUD_WAIT=2 start --again
  assert_eq "C5.6 $mode: the stand-in ran" 1 "$(runs)"
  assert_eq "C5.6 $mode: the earlier link is left in place" session_old111 "$(kept)"
done

# A PATH with the machine's tools and no claude anywhere on it.
bare_bin="$tmpdir/no-claude-bin"
mkdir -p "$bare_bin"
ln -sf /bin/* /usr/bin/* "$bare_bin/" 2>/dev/null
rm -f "$bare_bin/claude" "$bare_bin/git" "$bare_bin/python3"
ln -s "$realgit" "$bare_bin/git"
ln -s "$(python3 -c 'import sys; print(sys.executable)')" "$bare_bin/python3"
begin c57
if PATH="$bare_bin" /bin/bash -c 'command -v claude' >/dev/null 2>&1; then
  notok "C5.7 a PATH with no claude could not be built; not run"
else
  ok "C5.7 the PATH holds no claude, stand-in or real"
  out=$(cd "$desk" && PATH="$bare_bin" GIT_SSH_COMMAND="$serve" SE_GITHUB_HTTPS="$httpbase" SE_TEST_SSHROOT="$gh" \
    perl -e 'alarm 30; exec @ARGV' "$se" handoff --start 2>&1 <&-); rc=$?
  assert_eq "C5.7 no claude: exits 0" 0 "$rc"
  assert_eq "C5.7 no claude: the push is done" "$(head_of)" "$(ref_in "$bare" refs/heads/feat)"
  assert_contains "C5.7 no claude: says so" "$out" "claude is not on PATH, so the cloud session was not started (the push is done)."
  assert_contains "C5.7 no claude: prints the command" "$out" 'claude --cloud "Continue branch feat.'
  assert_contains "C5.7 no claude: prints the phone route" "$out" "Or from your phone: claude.ai/code → acme/widgets, branch feat, and paste:"
  assert_eq "C5.7 no claude: nothing is kept" "" "$(kept)"
  assert_eq "C5.7 no claude: the stand-in was not run either" 0 "$(runs)"
fi

begin c58
SE_TEST_MODE=fail start
assert_eq "C5.8 exits 0" 0 "$rc"
assert_contains "C5.8 shows what claude said" "$out" "Error: you are not signed in"
assert_contains "C5.8 says it was not started" "$out" "the cloud session was not started (the push is done)."
assert_contains "C5.8 prints the command" "$out" 'claude --cloud "Continue branch feat.'
assert_contains "C5.8 prints the phone route" "$out" "Or from your phone: claude.ai/code → acme/widgets"
assert_eq "C5.8 nothing is kept" "" "$(kept)"

begin c59
git -C "$desk" branch -q -m feat session_fix
git -C "$desk" mv docs/plan/feat.md docs/plan/session_fix.md
git -C "$desk" commit -q -m rename
SE_TEST_TITLE="Fix session_fix and session_zzz999" start
assert_eq "C5.9 exits 0" 0 "$rc"
assert_eq "C5.9 the kept value is the id in the address, not one from the title or branch" session_01AbCdEf23 "$(kept session_fix)"

begin c510
SE_TEST_ID=session_01VbYc5a7hHvEh2Pqyx3AdV5 start
assert_eq "C5.10 exactly session_<id>: no query, CR or escape bytes" session_01VbYc5a7hHvEh2Pqyx3AdV5 "$(kept)"
assert_not_contains "C5.10 the printed address has no query" "$out" "?from=cli"
assert_not_contains "C5.10 no escape bytes are printed" "$out" "$esc"
assert_not_contains "C5.10 no carriage return is printed" "$out" "$cr"

for mode in ask stubborn; do
  begin "c511-$mode"
  began=$SECONDS
  SE_TEST_MODE=$mode SE_CLOUD_WAIT=2 start
  took=$((SECONDS - began))
  assert_eq "C5.11 $mode: exits 1" 1 "$rc"
  assert_eq "C5.11 $mode: stops at the limit (under 15s)" yes "$(under "$took" 15)"
  assert_contains "C5.11 $mode: prints what was asked" "$out" "Do you trust this folder? (y/n)"
  assert_contains "C5.11 $mode: says a session may exist" "$out" "A session may exist: look at claude.ai/code before starting another."
  assert_eq "C5.11 $mode: nothing was typed" no "$([ -e "$rec/typed" ] && echo yes || echo no)"
  assert_eq "C5.11 $mode: no link is kept" "" "$(kept)"
  assert_eq "C5.11 $mode: the stand-in was started" 1 "$(runs)"
  assert_eq "C5.11 $mode: no process is left" "" "$(left_running)"
  assert_not_contains "C5.11 $mode: no command for a second start" "$out" 'claude --cloud "'
done

begin c512
began=$SECONDS
SE_TEST_MODE=hang SE_CLOUD_WAIT=30 start
took=$((SECONDS - began))
assert_eq "C5.12 link then hang: exits 0" 0 "$rc"
assert_eq "C5.12 does not wait out the limit (under 15s)" yes "$(under "$took" 15)"
assert_eq "C5.12 the link is kept" session_01AbCdEf23 "$(kept)"
assert_contains "C5.12 the link is printed" "$out" "$url"
assert_contains "C5.12 warns that claude was stopped" "$out" "claude did not exit by itself and was stopped"
assert_eq "C5.12 the stand-in and its child are stopped" "" "$(left_running)"

begin c512f
SE_TEST_MODE=linkfail start
assert_eq "C5.12 link then failing exit: exits 0" 0 "$rc"
assert_eq "C5.12 link then failing exit: kept" session_01AbCdEf23 "$(kept)"
assert_contains "C5.12 link then failing exit: warns" "$out" "claude exited with status 3"

begin c513
SE_TEST_MODE=notgithub start
assert_eq "C5.13 exits 0" 0 "$rc"
assert_contains "C5.13 the line is repeated as a warning" "$out" "! Branch feat is not on GitHub, so the cloud session starts from its own commit"
assert_eq "C5.13 the link is still kept" session_01AbCdEf23 "$(kept)"

begin c514
single="$tmpdir/c514/single"
git clone -q --single-branch -b main "$bare" "$single" 2>/dev/null
git -C "$single" checkout -q -b feat
mkdir -p "$single/docs/plan"
cp "$desk/docs/plan/feat.md" "$single/docs/plan/feat.md"
git -C "$single" add -A && git -C "$single" commit -q -m plan
git -C "$single" remote set-url origin git@github.com:acme/widgets.git
desk=$single
start
assert_eq "C5.14 the push succeeds" "$(head_of)" "$(ref_in "$bare" refs/heads/feat)"
assert_eq "C5.14 origin/feat is not recorded here" "" "$(ref_in "$desk" refs/remotes/origin/feat)"
assert_eq "C5.14 exits 1" 1 "$rc"
assert_contains "C5.14 says the push is done and nothing was started" "$out" "the push is done, but the cloud session was not started: origin/feat is not recorded here as this commit"
assert_contains "C5.14 prints the command" "$out" 'claude --cloud "Continue branch feat.'
assert_contains "C5.14 prints the phone route" "$out" "Or from your phone: claude.ai/code → acme/widgets"
assert_eq "C5.14 the stand-in was never run" 0 "$(runs)"
assert_eq "C5.14 nothing is kept" "" "$(kept)"

begin c515
board() { run "$serve" "$httpbase" status; }
line="feat — handed to the cloud $today → \`se pickup\` when back"
git -C "$desk" checkout -q main
printf '.claude/\n' >> "$desk/.git/info/exclude"
git -C "$desk" worktree add -q "$desk/.claude/worktrees/feat" feat
board
assert_contains "C5.15 with no link the line is today's" "$out" "$line"
assert_not_contains "C5.15 with no link no address is shown" "$out" "claude.ai/code"
keep session_01AbCdEf23
board
assert_contains "C5.15 from the main checkout the line shows the link" "$out" "$line · $url"
main_desk=$desk
desk="$desk/.claude/worktrees/feat"
board
assert_contains "C5.15 from a worktree the line shows the link" "$out" "$line · $url"
desk=$main_desk

# quiet <desc>: nothing about a missing key.
quiet() {
  assert_not_contains "$1: no error" "$out" "error"
  assert_not_contains "$1: nothing fatal" "$out" "fatal"
  assert_not_contains "$1: the key is not named" "$out" "secloudsession"
}
begin c516
start
pickup
assert_eq "C5.16 nothing new: exits 0" 0 "$rc"
assert_contains "C5.16 nothing new: says so" "$out" "nothing new on origin/feat"
assert_contains "C5.16 nothing new: prints the link" "$out" "cloud session: $url"
assert_eq "C5.16 nothing new: the link is kept" session_01AbCdEf23 "$(kept)"
cloud_work feat "$one" "cloud: back"
pickup
assert_eq "C5.16 the note came back: exits 0" 0 "$rc"
assert_eq "C5.16 the note came back: fast-forwarded" "$tip" "$(head_of)"
assert_eq "C5.16 the note came back: the link is removed" "" "$(kept)"
quiet "C5.16 the note came back"
pickup
assert_eq "C5.16 a later run exits 0" 0 "$rc"
assert_not_contains "C5.16 a later run shows no link" "$out" "cloud session:"
quiet "C5.16 a later run"
claude_reset
ready c516n
cloud_work feat "$one" "cloud: never linked"
pickup
assert_eq "C5.16 a branch that never had a link exits 0" 0 "$rc"
quiet "C5.16 never linked"

begin c517
run "$serve" "$httpbase" handoff
assert_eq "C5.17 plain handoff exits 0" 0 "$rc"
prompt="Continue branch feat. If the checkout is on another branch, fetch feat and switch to it first. Stay on it and push only to it. Read docs/plan/feat.md, its last '### Handoff → cloud' note first, then carry on with its TODO. Before you stop: add a note headed '### Handoff → local, YYYY-MM-DD' (that day) under '## Handoffs' at the end of that plan, with Done, Next, Open questions and Only in this conversation; commit, with no AI attribution of any kind; push this branch."
routes="The cloud session starts from this commit.

Start it before you leave, in a terminal on this machine:
  claude --cloud \"$prompt\"

Or from your phone: claude.ai/code → acme/widgets, branch feat, and paste:
  $prompt"
assert_contains "C5.17 the same command and phone route, with the new sentence" "$out" "$routes"
assert_eq "C5.17 starts nothing" 0 "$(runs)"
assert_eq "C5.17 keeps nothing" "" "$(kept)"

# --- handoff --start: claude asks to trust the folder ------------------------
started_not="claude asked whether to trust this folder, so no cloud session was started (the push is done)."
begin c111
began=$SECONDS
SE_TEST_MODE=trust SE_CLOUD_WAIT=30 start
took=$((SECONDS - began))
assert_eq "C11.1 exits 1" 1 "$rc"
assert_eq "C11.1 does not wait out the limit (under 15s)" yes "$(under "$took" 15)"
assert_eq "C11.1 the stand-in was started once" 1 "$(runs)"
assert_eq "C11.1 nothing was typed" "" "$(cat "$rec/typed" 2>/dev/null)"
assert_eq "C11.1 no process is left" "" "$(left_running)"
assert_eq "C11.1 no link is kept" "" "$(kept)"
assert_eq "C11.1 the branch was pushed" "$(head_of)" "$(ref_in "$bare" refs/heads/feat)"
assert_contains "C11.1 says no cloud session was started" "$out" "$started_not"
assert_contains "C11.1 says what the owner does once, and where" "$out" "Open claude in $(git -C "$desk" rev-parse --show-toplevel) once and answer its question, then run se handoff --start again."
assert_not_contains "C11.1 does not say a session may exist" "$out" "A session may exist"
assert_not_contains "C11.1 no command for a start that would ask again" "$out" 'claude --cloud "'
assert_contains "C11.2 the question's words are apart" "$out" "  Trust this folder?"
assert_contains "C11.2 runs of spaces are one" "$out" "  Files here can run code without asking. Learn more"
assert_contains "C11.2 words placed by column are apart" "$out" "Yes, I trust this folder"
assert_contains "C11.2 the last line's words are apart" "$out" "esc to cancel"
assert_not_contains "C11.2 no escape bytes are printed" "$out" "$esc"

begin c111x
keep session_old111
SE_TEST_MODE=trustexit start --again
assert_eq "C11.1 claude ends after asking: exits 1" 1 "$rc"
assert_contains "C11.1 claude ends after asking: says no session was started" "$out" "$started_not"
assert_eq "C11.1 claude ends after asking: the earlier link is left in place" session_old111 "$(kept)"

begin c113
SE_TEST_MODE=login SE_CLOUD_WAIT=2 start
assert_eq "C11.3 another question: exits 1" 1 "$rc"
assert_contains "C11.3 another question: shows what was asked" "$out" "Do you want to log in? (y/n)"
assert_contains "C11.3 another question: says a session may exist" "$out" "A session may exist: look at claude.ai/code before starting another."
assert_not_contains "C11.3 another question: says nothing about trust" "$out" "trust this folder"
assert_eq "C11.3 another question: nothing was typed" "" "$(cat "$rec/typed" 2>/dev/null)"

# --- which failures get the second attempt, and saying so (step 13) -----------
# says <name> <message>: an ssh that fails with that one line, as ssh (or, for
# an ERROR: line, GitHub itself) words it. Sets $says.
says() {
  says="$tmpdir/says-$1.sh"
  printf '%s\n' "$2" > "$says.msg"
  cat > "$says" <<EOF
#!/bin/sh
printf 'call\n' >> "$sshlog"
cat "$says.msg" >&2
exit 255
EOF
  chmod +x "$says"
}
used="se: SSH to GitHub was refused, so origin was reached over https for this one command"
used_lines() { printf '%s\n' "$out" | grep -cxF "$used"; }

for answer in 'ERROR: Permission to acme/widgets.git denied to deploy-key.' 'ERROR: Repository not found.'; do
  denied=$((${denied:-0} + 1))
  fix "c13-denied$denied"
  says denied "$answer"
  run "$says" "$httpbase" handoff
  assert_eq "C13.1 $answer: handoff exits 1" 1 "$rc"
  assert_contains "C13.1 $answer: the reason is shown" "$out" "$answer"
  assert_eq "C13.1 $answer: one SSH attempt" 1 "$(ssh_calls)"
  assert_eq "C13.1 $answer: the https stand-in is never contacted" 0 "$(http_requests)"
  assert_not_contains "C13.1 $answer: no second attempt is reported" "$out" "over https"
  run "$says" "$standin" handoff
  assert_eq "C13.1 $answer: not pushed through an https that would work" "" "$(ref_in "$bare" refs/heads/feat)"
done

n=0
for answer in \
  'git@github.com: Permission denied (publickey).' \
  'git@github.com: Permission denied (publickey,password).' \
  'ssh: connect to host github.com port 22: Connection refused' \
  'ssh: connect to host github.com port 22: Connection timed out' \
  'ssh: connect to host github.com port 22: Operation timed out' \
  'ssh: Could not resolve hostname github.com: nodename nor servname provided, or not known' \
  'ssh: connect to host github.com port 22: No route to host' \
  'ssh: connect to host github.com port 22: Network is unreachable' \
  'Host key verification failed.' \
  'Connection closed by 140.82.112.3 port 22' \
  'kex_exchange_identification: read: Connection reset by peer' \
  'Connection reset by 140.82.112.3 port 22'; do
  n=$((n + 1))
  fix "c13-again$n"
  says "again$n" "$answer"
  run "$says" "$standin" handoff
  assert_eq "C13.2 $answer: exits 0" 0 "$rc"
  assert_eq "C13.2 $answer: the second attempt reached the stand-in" "$(head_of)" "$(ref_in "$bare" refs/heads/feat)"
done

fix c13-said-handoff
run "$refuse" "$standin" handoff
assert_eq "C13.3 handoff over https says so in one line" 1 "$(used_lines)"
fix c13-quiet-handoff
run "$serve" "$httpbase" handoff
assert_eq "C13.3 handoff over working SSH exits 0" 0 "$rc"
assert_not_contains "C13.3 handoff over working SSH says nothing of https" "$out" "https for this one command"

fix c13-said-pickup
git -C "$desk" push -q "$bare" feat 2>/dev/null
elsewhere feat
run "$refuse" "$standin" pickup
assert_eq "C13.3 pickup over https exits 0" 0 "$rc"
assert_eq "C13.3 pickup, two fetches over https, says so in one line" 1 "$(used_lines)"
fix c13-said-second
git -C "$desk" push -q "$bare" feat 2>/dev/null
run "$once" "$standin" pickup
assert_eq "C13.3 pickup with only the second fetch over https exits 0" 0 "$rc"
assert_eq "C13.3 and says so in one line" 1 "$(used_lines)"
fix c13-quiet-pickup
git -C "$desk" push -q "$bare" feat 2>/dev/null
run "$serve" "$httpbase" pickup
assert_eq "C13.3 pickup over working SSH exits 0" 0 "$rc"
assert_not_contains "C13.3 pickup over working SSH says nothing of https" "$out" "https for this one command"

merged c13-said-teardown
run "$refuse" "$standin" teardown feat-t
assert_eq "C13.3 teardown over https exits 0" 0 "$rc"
assert_eq "C13.3 teardown over https says so in one line" 1 "$(used_lines)"
merged c13-quiet-teardown
run "$serve" "$httpbase" teardown feat-t
assert_eq "C13.3 teardown over working SSH exits 0" 0 "$rc"
assert_not_contains "C13.3 teardown over working SSH says nothing of https" "$out" "https for this one command"
merged c13-failed-teardown
run "$refuse" "file://$tmpdir/c13-failed-teardown/nothing/" teardown feat-t
assert_not_contains "C13.3 both ways failing: https is not said to have worked" "$out" "https for this one command"

printf 'RESULT pass=%d fail=%d\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
