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

printf 'RESULT pass=%d fail=%d\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
