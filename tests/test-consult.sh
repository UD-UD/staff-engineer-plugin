#!/bin/bash
# Checks for scripts/consult, the runner: the throwaway copy, the engine run, the
# answer. amp and codex are stand-ins, se and the plugin file too. Each
# description names its case id (C3.x).
set -u
unset CLAUDE_CODE_REMOTE CLAUDE_CODE_SESSION_ID SE_CONSULT_WINDOW SE_CODEX SE_CONSULT SE_CONSULT_WAIT AMP_API_KEY \
  GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL \
  GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_CONFIG_GLOBAL GIT_CONFIG_NOSYSTEM \
  XDG_CONFIG_HOME

here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/.." && pwd)"

pass=0
fail=0

ok() { pass=$((pass + 1)); printf 'ok - %s\n' "$1"; }
notok() { fail=$((fail + 1)); printf 'not ok - %s\n' "$1"; }
eq() { # description want got
  if [ "$2" = "$3" ]; then ok "$1"; else notok "$1 (want: $2 | got: $3)"; fi
}
has() { # description text needle
  case "$2" in *"$3"*) ok "$1" ;; *) notok "$1 (missing: $3 | in: $2)" ;; esac
}
lacks() { # description text needle
  case "$2" in *"$3"*) notok "$1 (holds: $3)" ;; *) ok "$1" ;; esac
}
yes_() { # description command...
  local d="$1"; shift
  if "$@" >/dev/null 2>&1; then ok "$d"; else notok "$d"; fi
}
no_() { # description command...
  local d="$1"; shift
  if "$@" >/dev/null 2>&1; then notok "$d"; else ok "$d"; fi
}

T="$(cd "$(mktemp -d)" && pwd -P)"
cleanup() {
  local f
  for f in "$T"/st/*/pids; do
    [ -f "$f" ] && kill -9 $(cat "$f") 2>/dev/null
  done
  chmod -R u+rwx "$T" 2>/dev/null
  rm -rf "$T"
}
trap cleanup EXIT

export HOME="$T/home"
mkdir -p "$HOME" "$T/st" "$T/tmp" "$T/out"
REALGIT="$(command -v git)"
BASEPATH="$PATH"

# ---- the plugin folder: the real runner and reviewer file, stand-ins beside them
P="$T/plugin"
mkdir -p "$P/scripts" "$P/agents"
cp "$root/scripts/consult" "$P/scripts/consult" 2>/dev/null
cp "$root/agents/staff-reviewer.md" "$P/agents/"
printf 'export default function standInPlugin() {}\n' >"$P/scripts/consult-read-only.js"
cat >"$P/scripts/se" <<'EOF'
#!/bin/bash
[ "${1:-}" = consult ] || exit 2
engine="${2:-amp}"
if [ "${SE_CONSULT:-}" = off ]; then echo "consult: off (SE_CONSULT=off)"; exit 1; fi
if [ "$engine" = codex ] && [ "${SE_CODEX:-}" = off ]; then echo "codex: off (SE_CODEX=off)"; exit 1; fi
echo "$engine: ready (1.0)"
EOF
chmod +x "$P/scripts/se" "$P/scripts/consult" 2>/dev/null

# ---- the stand-in engine: behaviour from the file "mode" beside it
cat >"$T/engine.py" <<'EOF'
#!/usr/bin/env python3
import json, os, shutil, signal, subprocess, sys, time
here = os.path.dirname(os.path.abspath(sys.argv[0]))
name, args = os.path.basename(sys.argv[0]), sys.argv[1:]

def read(f, default):
    try:
        return open(os.path.join(here, f)).read().strip()
    except OSError:
        return default

def write(f, text, how="w"):
    with open(os.path.join(here, f), how) as out:
        out.write(text)

write("calls", name + " " + " ".join(args) + "\n", "a")
if args[:2] == ["plugins", "list"]:
    state = read("plugins", "active")
    plugin = os.path.join(os.getcwd(), ".amp/plugins/consult-read-only.js")
    write("plugin-seen", open(plugin).read() if os.path.exists(plugin) else "none")
    if state == "missing":
        print("No plugins found.")
    elif state == "inactive":
        print("x %s  inactive\n    events: tool.call" % plugin)
    elif state == "other":
        print("\u2713 /somewhere/other.js  active\n    events: tool.call")
    else:
        print("\u2713 %s  active\n    events: tool.call" % plugin)
    sys.exit(1 if state == "fail" else 0)

mode = read("mode", "ok")
write("args", "\n".join(args) + "\n")
write("cwd", os.getcwd())
write("env", "".join("%s=%s\n" % kv for kv in sorted(os.environ.items())))
write("prompt", sys.stdin.read())
shutil.copytree(".", os.path.join(here, "copy"), symlinks=True)

def sleeper(ignore):
    code = "import signal,time;" + ("signal.signal(15,signal.SIG_IGN);" if ignore else "") + \
           "open(%r,'a').write('');time.sleep(60)" % os.path.join(here, "up")
    return subprocess.Popen([sys.executable, "-c", code])

if mode in ("hang", "stubborn"):
    if mode == "stubborn":
        signal.signal(signal.SIGTERM, signal.SIG_IGN)
    child = sleeper(mode == "stubborn")
    while not os.path.exists(os.path.join(here, "up")):
        time.sleep(0.01)
    write("pids.new", "%d %d\n" % (os.getpid(), child.pid))
    os.rename(os.path.join(here, "pids.new"), os.path.join(here, "pids"))
    time.sleep(60)
if mode == "child":
    child = sleeper(False)
    write("pids", "%d\n" % child.pid)
if mode == "slow":
    time.sleep(1)

def git(*a):
    subprocess.check_call(["git", "-c", "user.name=x", "-c", "user.email=x@x"] + list(a),
                          stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

if mode == "gitbare":
    for verb in (["diff", "consult-base", "consult-change"], ["log", "-1"]):
        done = subprocess.run(["git"] + verb, cwd="vendor/inner.git",
                              stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    write("bare", "%d %s" % (done.returncode, done.stdout.decode()))
if mode == "gitdiff":
    write("diff", subprocess.check_output(["git", "diff", "consult-base", "consult-change",
                                           "--", "src/a.py"]).decode())
if mode == "edit":
    open("src/a.py", "a").write("changed\n")
if mode == "newfile":
    open("made.txt", "w").write("x\n")
if mode == "hidden":
    open(".git/info/exclude", "a").write("made.log\n")
    open("made.log", "w").write("x\n")
if mode == "commit":
    git("commit", "--allow-empty", "-m", "more")
if mode == "tag":
    git("tag", "mine")
if mode == "pluginedit":
    open(".amp/plugins/consult-read-only.js", "a").write("//x\n")
if mode == "gitgone":
    shutil.rmtree(".git")
if mode == "readonly":
    os.chmod("src/a.py", 0o400)
    os.chmod("src", 0o500)

answer = "FINDING src/a.py:1 the answer"
if mode == "paths":
    answer = "see %s/src/a.py:3 and %s/src/b.py:4" % (os.environ["PWD"], os.getcwd())

if name == "codex":
    if mode == "exit1":
        sys.stderr.write("model zorblax-9 broke\n")
        sys.exit(1)
    out = args[args.index("-o") + 1]
    print("model: zorblax-9")
    if mode != "noresult":
        open(out, "w").write("" if mode == "empty" else answer + "\n")
    sys.exit(0)

start = json.dumps({"type": "system", "subtype": "init", "model": "zorblax-9"})
last = {"type": "result", "subtype": "success", "is_error": False, "result": answer}
if mode == "error":
    last.update(is_error=True, result="zorblax-9 overloaded")
if mode == "subtype":
    last.update(subtype="error_max_turns")
if mode == "empty":
    last.update(result="  ")
if mode == "nonstring":
    last.update(result=["zorblax-9"])
sys.stderr.write("using zorblax-9\n")
if mode == "nojson":
    print("zorblax-9 says hello")
elif mode == "silent":
    pass
else:
    print(start)
    if mode == "cut":
        print(json.dumps(last))
        sys.stdout.write(json.dumps(last)[:30])
    elif mode != "noresult":
        print(json.dumps(last))
sys.exit(1 if mode == "exit1" else 0)
EOF
chmod +x "$T/engine.py"

stub() { # name [mode]
  if [ ! -d "$T/st/$1" ]; then
    mkdir -p "$T/st/$1" "$T/tmp/$1.real"
    # the temporary folder is reached through a link, so the copy has two spellings
    ln -s "$T/tmp/$1.real" "$T/tmp/$1"
    cp "$T/engine.py" "$T/st/$1/amp"
    cp "$T/engine.py" "$T/st/$1/codex"
  fi
  if [ -n "${2:-}" ]; then printf '%s\n' "$2" >"$T/st/$1/mode"; fi
}

stub guard
for e in amp codex; do
  if [ "$(PATH="$T/st/guard:$BASEPATH" command -v $e)" != "$T/st/guard/$e" ]; then
    echo "not ok - the stand-in $e is not first on PATH"; echo "RESULT pass=0 fail=1"; exit 1
  fi
done

# The runner as run <name>. Leading VAR=value words go to its environment, CWD
# picks the folder. code/out/err <name> read what it left.
consult_() { # name [VAR=value...] args...
  local n="$1"; shift
  stub "$n"
  local pre
  pre=("PATH=$T/st/$n:$BASEPATH" "TMPDIR=$T/tmp/$n")
  while case "${1:-}" in [A-Z]*=*) true ;; *) false ;; esac; do
    pre[${#pre[@]}]="$1"; shift
  done
  cd "${CWD:-$REPO}" && exec env "${pre[@]}" "$P/scripts/consult" "$@" \
    >"$T/out/$n.out" 2>"$T/out/$n.err"
}
c() { (consult_ "$@"); echo $? >"$T/out/$1.code"; }
code() { cat "$T/out/$1.code"; }
out() { cat "$T/out/$1.out"; }
err() { cat "$T/out/$1.err"; }
answer_file() { tail -n 1 "$T/out/$1.out"; }
leftover() { ls -A "$T/tmp/$1.real"; }
started() { [ -f "$T/st/$1/args" ]; }
arglist() { tr '\n' ' ' <"$T/st/$1/args"; }
in_copy() { local n="$1"; shift; git -C "$T/st/$n/copy" "$@"; }
names() { in_copy "$1" ls-tree -r --name-only "$2" | tr '\n' ' '; }
wait_for() { # file
  local i=0
  while [ ! -e "$1" ] && [ $i -lt 400 ]; do sleep 0.05; i=$((i + 1)); done
  [ -e "$1" ]
}
dead() { # pid...
  local p i
  for p in "$@"; do
    i=0
    while kill -0 "$p" 2>/dev/null && [ $i -lt 100 ]; do sleep 0.05; i=$((i + 1)); done
    kill -0 "$p" 2>/dev/null && return 1
  done
  return 0
}
failed() { # description name reason: exit 1, that reason, no answer file, no copy left
  eq "$1: exit 1" 1 "$(code "$2")"
  eq "$1: reason" "consult: failed: $3" "$(err "$2")"
  eq "$1: no answer file and nothing on stdout" "" "$(out "$2")$(ls "$T/out/$2.md" 2>/dev/null)"
  eq "$1: no copy left" "" "$(leftover "$2")"
}

# ---- the fixture repository
g() { git -c user.name=t -c user.email=t@t -c init.defaultBranch=main "$@" >/dev/null 2>&1; }
ORIGIN="$T/origin.git"
SEED="$T/seed"
REPO="$T/realrepo"
g init --bare "$ORIGIN"
g -C "$ORIGIN" symbolic-ref HEAD refs/heads/main
g init "$SEED"
(
  cd "$SEED" || exit 1
  mkdir -p src docs/plan/archive pkg/docs/plan .se/knowledge .amp
  printf 'one\n' >src/a.py
  printf 'bee\n' >src/b.py
  printf 'gone\n' >del.txt
  printf '#!/bin/sh\n' >run.sh; chmod +x run.sh
  printf 'the plan\n' >docs/plan/x.md
  printf 'case old\n' >docs/plan/old.cases.md
  printf 'case archived\n' >docs/plan/archive/z.cases.md
  printf 'case nested\n' >pkg/docs/plan/n.cases.md
  printf 'SECRET-KNOWLEDGE\n' >.se/knowledge/k.md
  printf '{}\n' >.amp/settings.json
  printf '.env\n*.log\n' >.gitignore
  printf 'keep.txt export-ignore\nsubst.txt export-subst\n*.py text eol=crlf\n' >.gitattributes
  printf 'kept\n' >keep.txt
  printf '$Format:%%H$\n' >subst.txt
  printf 'tracked though ignored\n' >forced.log
  ln -s src/a.py in-link
  ln -s /etc/hosts out-abs
  ln -s ../../elsewhere out-rel
  ln -s . dot
  ln -s dot/../elsewhere out-hop
  g add -A
  g add -f forced.log .se .amp
  g update-index --add --cacheinfo 160000,1111111111111111111111111111111111111111,sub
  g commit -m o1
  g remote add origin "$ORIGIN"
  g push origin main
)
g clone "$ORIGIN" "$REPO"
printf 'o2\n' >"$SEED/o2.txt"; g -C "$SEED" add o2.txt; g -C "$SEED" commit -m o2; g -C "$SEED" push origin main
g -C "$REPO" fetch
g -C "$REPO" checkout -b feature origin/main
printf 'o3\n' >"$SEED/o3.txt"; g -C "$SEED" add o3.txt; g -C "$SEED" commit -m o3; g -C "$SEED" push origin main
g -C "$REPO" fetch
(
  cd "$REPO" || exit 1
  printf 'one\ntwo\n' >src/a.py
  printf 'new\n' >src/new.py
  rm del.txt
  printf 'case old, edited\n' >docs/plan/old.cases.md
  printf 'SECRET-KNOWLEDGE 2\n' >.se/knowledge/k.md
  g add -A src del.txt
  g add -f docs/plan/old.cases.md .se/knowledge/k.md
  g commit -m c1
)
printf 'SECRET-ENV\n' >"$REPO/.env"
mkdir -p "$REPO/scratchpad" "$REPO/bin"
printf 'SECRET-ANSWER earlier review\n' >"$REPO/scratchpad/consult-review-old.md"

# ---- 1. a review of the branch: what the copy holds and how amp is started
c main review --asked "$(printf 'add two\nand new\r\nnow')" -o "$T/out/main.md"
eq "C3.1 a review of the branch exits 0" 0 "$(code main)"
eq "C3.1 the answer's path is the last line" "$T/out/main.md" "$(answer_file main)"
eq "C3.1 the answer file holds the answer only" "FINDING src/a.py:1 the answer" "$(cat "$T/out/main.md" 2>/dev/null)"
eq "C3.1 the copy's diff is the branch's diff from origin's main, not the stale local one" \
  "D del.txt M src/a.py A src/new.py " \
  "$(in_copy main diff --name-status consult-base consult-change | tr '\t\n' '  ')"
eq "C3.1 the base holds origin's o2 but not the later o3" "o2.txt " \
  "$(in_copy main ls-tree --name-only consult-base | grep '^o[0-9]' | tr '\n' ' ')"
eq "C3.1 HEAD of the copy is consult-change" "$(in_copy main rev-parse consult-change)" "$(in_copy main rev-parse HEAD)"
eq "C3.1 the changed file has the head's content" "one|two|" "$(tr '\n' '|' <"$T/st/main/copy/src/a.py")"
eq "C3.4 .se/, .amp/ and case lists are not in the base commit" \
  ".gitattributes .gitignore del.txt docs/plan/x.md dot forced.log in-link keep.txt o2.txt run.sh src/a.py src/b.py subst.txt " \
  "$(names main consult-base)"
eq "C3.4 .se/, .amp/ and case lists are not in the change commit" \
  ".gitattributes .gitignore docs/plan/x.md dot forced.log in-link keep.txt o2.txt run.sh src/a.py src/b.py src/new.py subst.txt " \
  "$(names main consult-change)"
eq "C3.5 a tracked file that an ignore rule matches is in the copy" "tracked though ignored" "$(cat "$T/st/main/copy/forced.log" 2>/dev/null)"
eq "C3.5 export-subst and line-ending attributes leave the content alone" '$Format:%H$|one' \
  "$(cat "$T/st/main/copy/subst.txt")|$(head -n 1 "$T/st/main/copy/src/a.py")"
eq "C3.5 an export-ignore file is copied" "kept" "$(cat "$T/st/main/copy/keep.txt" 2>/dev/null)"
yes_ "C3.5 the executable bit is kept" test -x "$T/st/main/copy/run.sh"
eq "C3.6 a link inside the repository stays a link" "src/a.py ." \
  "$(readlink "$T/st/main/copy/in-link") $(readlink "$T/st/main/copy/dot")"
eq "C3.6 absolute, climbing and through-a-link targets are left out" "" \
  "$(cd "$T/st/main/copy" && ls -d out-abs out-rel out-hop 2>/dev/null)"
eq "C3.7 the copy has no remote" "" "$(in_copy main remote)"
no_ "C3.7 the copy has no fetch record" test -e "$T/st/main/copy/.git/FETCH_HEAD"
no_ "C3.7 the copy shares no object store" test -e "$T/st/main/copy/.git/objects/info/alternates"
eq "C3.7 no file in the copy names the real folder or its origin" "" \
  "$(grep -rl -e "$REPO" -e "$ORIGIN" "$T/st/main/copy")"

prompt="$(cat "$T/st/main/prompt")"
body="$(awk 'n >= 2 { print } /^---$/ { n++ }' "$root/agents/staff-reviewer.md" | sed '/./,$!d')"
has "C3.9 the prompt holds the reviewer file's body" "$prompt" "$body"
lacks "C3.9 the prompt leaves out the frontmatter" "$prompt" "tools: Read, Grep, Glob, Bash"
has "C3.9 the prompt names the scope" "$prompt" "git diff consult-base consult-change -- . ':(exclude)*.cases.md'"
has "C3.9 what was asked is one line" "$prompt" "add two and new now"
has "C3.9 the prompt says tests cannot be run" "$prompt" "tests cannot be run"
has "C3.9 amp is asked for its oracle" "$prompt" "Ask the oracle to review the change and use its answer. End with one line saying whether the oracle was consulted."
lacks "C3.9 nothing from a case list" "$prompt" "case old"
lacks "C3.9 nothing from .se/" "$prompt" "SECRET-KNOWLEDGE"
lacks "C3.9 nothing from an earlier answer" "$prompt" "SECRET-ANSWER"
eq "C3.10 the copy is on the real branch's name" feature "$(in_copy main symbolic-ref --short HEAD)"
eq "C3.11 amp is started with private visibility, no editor, no mode and no model" \
  "-x --stream-json --visibility private --no-ide --no-notifications --no-color --title code review " "$(arglist main)"
has "C3.11 amp runs inside the copy" "$(cat "$T/st/main/cwd")" "$T/tmp/main.real/consult-"
eq "C3.12 the plugin is the runner's own file and is checked before the run" \
  "export default function standInPlugin() {}|amp plugins list" \
  "$(cat "$T/st/main/plugin-seen")|$(head -n 1 "$T/st/main/calls")"
eq "C3.12 the plugin is kept out of the copy's git status" "" "$(in_copy main status --porcelain)"
eq "C3.14 the model name is in neither the answer nor the terminal" "" \
  "$(cat "$T/out/main.md" "$T/out/main.out" "$T/out/main.err" | grep zorblax)"
eq "C3.18 the copy is gone after success" "" "$(leftover main)"
eq "C3.22 no uncommitted edits, no note" "$T/out/main.md" "$(out main)"

# ---- the engine's environment
c env GIT_EDITOR=x CLAUDE_X=1 CLAUDE_PROJECT_DIR=/p SE_HOME="$T/sehome" OLDPWD="$T" \
  RIPGREP_CONFIG_PATH=/r GREP_OPTIONS=-n LESSOPEN=x BASH_ENV=/b ENV=/e PAGER=less \
  NAMES_REPO="look in $REPO/src" KEEP_ME=1 "PATH=$T/st/env:$REPO/bin:.:$BASEPATH" \
  review --model some-model-1 --asked "fix $REPO/src/a.py" -o "$T/out/env.md"
envfile="$(cat "$T/st/env/env" 2>/dev/null)"
eq "C3.7 the run with a loaded environment succeeds" 0 "$(code env)"
lacks "C3.7 no variable or PATH entry names the real folder" "$envfile" "$REPO"
eq "C3.7 the only GIT_ names and pagers are the runner's own, the caller's are gone" \
  "GIT_CONFIG_COUNT=2|GIT_CONFIG_GLOBAL=/dev/null|GIT_CONFIG_KEY_0=safe.bareRepository|GIT_CONFIG_KEY_1=core.fsmonitor|GIT_CONFIG_NOSYSTEM=1|GIT_CONFIG_VALUE_0=explicit|GIT_CONFIG_VALUE_1=false|GIT_OPTIONAL_LOCKS=0|GIT_PAGER=cat|GIT_TERMINAL_PROMPT=0|PAGER=cat|" \
  "$(grep -E '^(GIT_|PAGER=)' "$T/st/env/env" | tr '\n' '|')"
eq "C3.7 CLAUDE_, SE_, OLDPWD and the settings that start programs are dropped" "" \
  "$(grep -E '^(CLAUDE_|SE_|OLDPWD=|RIPGREP_CONFIG_PATH=|GREP_OPTIONS=|LESSOPEN=|BASH_ENV=|ENV=)' "$T/st/env/env")"
has "C3.7 other variables stay" "$envfile" "KEEP_ME=1"
has "C3.7 HOME stays" "$envfile" "HOME=$HOME"
has "C3.7 PWD is the copy" "$envfile" "PWD=$T/tmp/env/consult-"
has "C3.7 what was asked does not name the real folder" "$(cat "$T/st/env/prompt")" "What was asked for: fix src/a.py"
has "C3.11 --model passes exactly the name given" "$(arglist env)" " --model some-model-1 "

# ---- only the repository's own path is taken out, never a longer name that starts like it
names_in="a $REPO-legacy/server.js b ${REPO}_old c ${REPO}2 d $REPO.bak e ${REPO}é f $REPO@2/x g $REPO--old h"
root_in="at $REPO: (in $REPO) then $REPO/src/a.py and $REPO. A “${REPO}” or ${REPO}—fails, ${REPO}… ${REPO}...done _${REPO}_ ${REPO}- also $REPO"
root_out="at .: (in .) then src/a.py and .. A “.” or .—fails, .… ....done _._ .- also ."
printf '%s\n%s\n' "$names_in" "$root_in" >"$T/names.txt"
c sib diagnose "$T/names.txt" -o "$T/out/sib.md"
eq "C3.7 a sibling folder's path arrives whole in CONSULT-INPUT.md, the root in no form" \
  "$names_in|$root_out|" "$(tr '\n' '|' <"$T/st/sib/copy/CONSULT-INPUT.md")"
c sibask review --asked "$names_in $root_in" -o "$T/out/sibask.md"
has "C3.7 a sibling folder's path arrives whole in the prompt, the root in no form" \
  "$(cat "$T/st/sibask/prompt")" "What was asked for: $names_in $root_out"

# ---- the owner's git settings touch neither the copy nor git run inside it
H="$T/ownerhome"
mkdir -p "$H/hooks" "$H/template" "$H/.config/git"
printf 'from the template\n' >"$H/template/marker"
printf '#!/bin/sh\ntouch "%s/hook-ran"\nexit 1\n' "$T" >"$H/hooks/pre-commit"
cp "$H/hooks/pre-commit" "$H/hooks/post-checkout"
cp "$H/hooks/pre-commit" "$H/hooks/reference-transaction"
printf '#!/bin/sh\ntouch "%s/external-ran"\n' "$T" >"$H/external"
chmod +x "$H"/hooks/* "$H/external"
printf '*.py\nrun.sh\n' >"$H/ignore"
printf '*.py ident\n' >"$H/.config/git/attributes"
printf '[commit]\n gpgsign = true\n[gpg]\n program = false\n[init]\n templateDir = %s\n[core]\n excludesFile = %s\n autocrlf = true\n hooksPath = %s\n[diff]\n external = %s\n' \
  "$H/template" "$H/ignore" "$H/hooks" "$H/external" >"$H/.gitconfig"
stub owner gitdiff
c owner HOME="$H" review -o "$T/out/owner.md"
eq "C3.5 signing, hooks, template and global ignore: the run succeeds" 0 "$(code owner)"
eq "C3.5 the global ignore list drops nothing" "$(names main consult-change)" "$(names owner consult-change)"
no_ "C3.5 the owner's template is not used" test -e "$T/st/owner/copy/.git/marker"
eq "C3.5 autocrlf does not change the files" "one|two|" "$(tr '\n' '|' <"$T/st/owner/copy/src/a.py" | tr -d '\r')"
has "C3.5 the engine's own git diff in the copy shows the change" "$(cat "$T/st/owner/diff" 2>/dev/null)" "+two"
no_ "C3.5 a global diff.external does not run for the engine's git diff" test -e "$T/external-ran"
rm -f "$T/hook-ran"

# ---- tracked files that form a bare repository, whose config names a program
B="$T/barefix"
printf '#!/bin/sh\ntouch "%s/bare-ran"\n' "$T" >"$T/bare-external"
chmod +x "$T/bare-external"
g init "$T/inner"
printf '1\n' >"$T/inner/f"; g -C "$T/inner" add f; g -C "$T/inner" commit -m 1; g -C "$T/inner" tag consult-base
printf '2\n' >"$T/inner/f"; g -C "$T/inner" commit -am 2; g -C "$T/inner" tag consult-change
g init "$B"
mkdir -p "$B/vendor/inner.git/refs"
cp -R "$T/inner/.git/HEAD" "$T/inner/.git/objects" "$T/inner/.git/refs" "$B/vendor/inner.git/"
printf '[core]\n\trepositoryformatversion = 0\n\tbare = true\n[diff]\n\texternal = %s\n' "$T/bare-external" >"$B/vendor/inner.git/config"
g -C "$B" add -A
g -C "$B" commit -m base
g -C "$B" checkout -b topic
printf 'x\n' >"$B/x"; g -C "$B" add x; g -C "$B" commit -m x
(cd "$B/vendor/inner.git" && git diff consult-base consult-change) >/dev/null 2>&1
yes_ "C3.5 the fixture's embedded bare repository does run its program for a plain git diff" test -e "$T/bare-ran"
rm -f "$T/bare-ran"
stub bare gitbare
CWD="$B" c bare review -o "$T/out/bare.md"
eq "C3.5 an embedded bare repository in the copy: the run succeeds" 0 "$(code bare)"
has "C3.5 git run inside the embedded bare repository refuses it" "$(cat "$T/st/bare/bare" 2>/dev/null)" "cannot use bare repository"
no_ "C3.5 the embedded bare repository's program does not run" test -e "$T/bare-ran"

# ---- links that lead through other links
L="$T/linkfix"
g init "$L"
(
  cd "$L" || exit 1
  mkdir -p src sub/deep
  printf 'a\n' >src/a.py
  printf 'k\n' >sub/deep/keep
  ln -s ../.. sub/deep/up               # a folder link to the top
  ln -s sub/deep a                      # a folder link downwards
  ln -s a/../../../x b                  # two links, climbs out
  ln -s sub/deep/up hop                 # a link to a folder link
  ln -s hop/../outside climbs           # through it, climbs out
  ln -s HOP/../outside shouts           # the same, spelled in capitals
  ln -s hop/src/a.py stays              # through it, stays inside
  ln -s loop2 loop1
  ln -s loop1 loop2
  g add -A
  g commit -m base
  g checkout -b topic
  printf 'b\n' >>src/a.py
  g commit -am more
)
CWD="$L" c links review -o "$T/out/links.md"
eq "C3.6 links through other links: the run succeeds" 0 "$(code links)"
eq "C3.6 chains that climb out and loops are left out, links that stay inside are kept" \
  "a hop stays sub/deep/up " \
  "$(in_copy links ls-tree -r consult-change | awk '$1 == "120000" { print $4 }' | tr '\n' ' ')"
eq "C3.6 a link through another link still leads to the file" "a|b|" "$(tr '\n' '|' <"$T/st/links/copy/stays")"
# with the check on the tree switched off, the walk of the checked-out copy still stops the run
cp "$P/scripts/consult" "$T/consult.whole"
awk '/^if __name__ == / { print "resolve = lambda *a: []" } { print }' "$T/consult.whole" >"$P/scripts/consult"
CWD="$L" c walk review -o "$T/out/walk.md"
cp "$T/consult.whole" "$P/scripts/consult"
failed "C3.6 a link that really leads outside the checked-out copy" walk "a link in the copy leads outside it: b"
no_ "C3.6 amp is not started with such a link" test -f "$T/st/walk/calls"

# ---- 2. no difference, no base, no common ancestor
(
  g clone "$ORIGIN" "$T/nodiff"
  g -C "$T/nodiff" checkout -b only-left-out
  printf 'edited\n' >"$T/nodiff/docs/plan/old.cases.md"
  printf 'edited\n' >"$T/nodiff/.se/knowledge/k.md"
  g -C "$T/nodiff" add -f docs/plan/old.cases.md .se/knowledge/k.md
  g -C "$T/nodiff" commit -m left
  g -C "$T/nodiff" checkout --orphan lonely
  g -C "$T/nodiff" commit -m lonely
  g -C "$T/nodiff" checkout only-left-out
)
CWD="$T/nodiff" c leftonly review -o "$T/out/leftonly.md"
failed "C3.2 only left-out files changed" leftonly "there is no difference to review"
c same review --base feature -o "$T/out/same.md"
failed "C3.2 no difference" same "there is no difference to review"
c nobase review --base nosuch -o "$T/out/nobase.md"
failed "C3.2 a missing base" nobase "the base was not found: nosuch"
CWD="$T/nodiff" c lonely review --head lonely -o "$T/out/lonely.md"
failed "C3.2 no common ancestor" lonely "the base and the head have no common ancestor"
eq "C3.2 amp is never started" "" \
  "$(cat "$T"/st/leftonly/calls "$T"/st/same/calls "$T"/st/nobase/calls "$T"/st/lonely/calls 2>/dev/null)"

# ---- 3. the working tree
W="$T/work"
g clone "$ORIGIN" "$W"
(
  cd "$W" || exit 1
  g checkout -b wip
  printf 'staged\n' >src/b.py; g add src/b.py
  printf 'unstaged\n' >src/a.py
  rm del.txt
  printf 'spaces\n' >'with space.txt'
  printf 'dash\n' >'-dash.txt'
  printf 'newline\n' >"$(printf 'two\nlines.txt')"
  printf 'quote\n' >'q"uo\te.txt'
  printf 'SECRET-ENV\n' >.env
  g rm --cached forced.log
  mkdir -p scratchpad pkg/scratchpad
  printf 'SECRET-SCRATCH\n' >scratchpad/notes.txt
  printf 'tracked scratch\n' >scratchpad/tracked.txt; g add -f scratchpad/tracked.txt
  printf 'deeper\n' >pkg/scratchpad/n.txt
  printf 'case new\n' >docs/plan/new.cases.md
  rm in-link; ln -s /etc/hosts in-link
)
CWD="$W" c wip review --uncommitted -o "$T/out/wip.md"
eq "C3.3 --uncommitted exits 0" 0 "$(code wip)"
# forced.log is ignored and no longer tracked, so it reads as deleted
eq "C3.3 staged, unstaged, deleted and untracked files, odd names too" \
  'A -dash.txt|D del.txt|D forced.log|D in-link|A pkg/scratchpad/n.txt|A "q\"uo\\te.txt"|A scratchpad/tracked.txt|M src/a.py|M src/b.py|A "two\nlines.txt"|A with space.txt|' \
  "$(in_copy wip diff --name-status --no-renames consult-base consult-change | tr '\t\n' ' |')"
eq "C3.3 the content is the working file's" "unstaged|staged" "$(cat "$T/st/wip/copy/src/a.py")|$(cat "$T/st/wip/copy/src/b.py")"
eq "C3.3 ignored and untracked scratchpad files are left out" "" "$(grep -r SECRET "$T/st/wip/copy" 2>/dev/null)"
eq "C3.10 with --uncommitted the branch name is kept" wip "$(in_copy wip symbolic-ref --short HEAD)"
eq "C3.22 an --uncommitted review prints no note" "$T/out/wip.md" "$(out wip)"

printf 'dirty\n' >>"$REPO/src/b.py"
c dirty review -o "$T/out/dirty.md"
eq "C3.22 uncommitted edits get one line, then the answer's path" \
  "consult: uncommitted edits are left out of this review|$T/out/dirty.md|" "$(out dirty | tr '\n' '|')"
eq "C3.22 the edit is not in the review" "bee" "$(cat "$T/st/dirty/copy/src/b.py")"
g -C "$REPO" checkout src/b.py

# ---- 4. plan and diagnose, and the real repository before and after
printf 'PLAN SNAPSHOT\n' >"$T/snap.md"
printf 'fails at %s/src/a.py line 1\n' "$REPO" >"$T/diag.txt"
printf 'dirty diag\n' >>"$REPO/src/b.py"
printf 'untracked\n' >"$REPO/loose.txt"
printf 'mine\n' >"$REPO/CONSULT-INPUT.md"
touch "$REPO/src/new.py" # stale in the index: a refresh would rewrite it
snapshot() {
  (
    cd "$REPO" || exit 1
    export GIT_OPTIONAL_LOCKS=0
    git rev-parse HEAD
    git status --porcelain --ignored --untracked-files=all
    cksum .git/index
    find . -path ./.git -prune -o -type f -print | LC_ALL=C sort | while IFS= read -r f; do cksum "$f"; done
    find . -path ./.git -prune -o -type l -print | LC_ALL=C sort | while IFS= read -r f; do echo "$f $(readlink "$f")"; done
    git for-each-ref
  )
}
before="$(snapshot)"
c s_review review -o "$T/out/s_review.md"
c s_plan plan "$T/snap.md" -o "$T/out/s_plan.md"
c s_diag diagnose "$T/diag.txt" -o "$T/out/s_diag.md"
eq "C3.8 review, plan and diagnose all exit 0" "0 0 0" "$(code s_review) $(code s_plan) $(code s_diag)"
eq "C3.8 the real repository is the same before and after" "$before" "$(snapshot)"
eq "C3.21 plan copies HEAD" "bee" "$(cat "$T/st/s_plan/copy/src/b.py")"
no_ "C3.21 plan leaves untracked files behind" test -e "$T/st/s_plan/copy/loose.txt"
eq "C3.21 plan gets the given file as CONSULT-INPUT.md, over the repository's own" "PLAN SNAPSHOT" "$(cat "$T/st/s_plan/copy/CONSULT-INPUT.md")"
eq "C3.21 plan is one commit" "1" "$(in_copy s_plan rev-list --count HEAD)"
eq "C3.21 diagnose copies the working tree" "bee|dirty diag||untracked" \
  "$(tr -d '\r' <"$T/st/s_diag/copy/src/b.py" | tr '\n' '|')|$(cat "$T/st/s_diag/copy/loose.txt")"
eq "C3.21 diagnose gets the given file, without the real folder's path" "fails at src/a.py line 1" "$(cat "$T/st/s_diag/copy/CONSULT-INPUT.md")"
eq "C3.21 diagnose is one commit" "1" "$(in_copy s_diag rev-list --count HEAD)"
has "C3.9 a plan prompt asks why the plan is wrong" "$(cat "$T/st/s_plan/prompt")" "strongest reasons the plan in CONSULT-INPUT.md is wrong"
has "C3.9 a diagnosis prompt asks for the cause" "$(cat "$T/st/s_diag/prompt")" "likeliest cause of the problem in CONSULT-INPUT.md"
has "C3.9 a diagnosis prompt forbids edits" "$(cat "$T/st/s_diag/prompt")" "Make no edits."
has "C3.9 a plan prompt asks amp for its oracle" "$(cat "$T/st/s_plan/prompt")" "Ask the oracle"
lacks "C3.9 a plan prompt carries no review instructions" "$(cat "$T/st/s_plan/prompt")" "staff engineer"
has "C3.11 a plan run is titled plan review" "$(arglist s_plan)" "--title plan review "
has "C3.11 a diagnosis run is titled diagnosis" "$(arglist s_diag)" "--title diagnosis "
g -C "$REPO" checkout src/b.py
rm -f "$REPO/loose.txt" "$REPO/CONSULT-INPUT.md"

: >"$T/empty.md"
for bad in "plan $T/nosuch.md" "diagnose $T/empty.md" "plan" "review extra" "review --with other" \
  "review --head x --uncommitted" "frobnicate" "review --model" "plan $T/snap.md --asked x"; do
  c usage $bad
  eq "C3.21 wrong usage exits 2: $(echo "$bad" | sed "s|$T/||")" 2 "$(code usage)"
done
no_ "C3.21 wrong usage starts no engine" test -f "$T/st/usage/calls"

# ---- 5. names that look like the scope
g -C "$REPO" branch base HEAD~1
g -C "$REPO" checkout -b change
mkdir "$REPO/consult-base"
printf 'x\n' >"$REPO/consult-base/base"
printf 'y\n' >"$REPO/change"
g -C "$REPO" add consult-base change
g -C "$REPO" commit -m names
c named review -o "$T/out/named.md"
eq "C3.10 files, folders and branches with those names do not confuse the scope" \
  "change consult-base/base del.txt src/a.py src/new.py " \
  "$(cd "$T/st/named/copy" && git diff --name-only consult-base consult-change -- . ':(exclude)*.cases.md' 2>&1 | tr '\n' ' ')"
eq "C3.10 the copy's branch is change" change "$(in_copy named symbolic-ref --short HEAD)"
g -C "$REPO" checkout -b consult-base
c cbase review -o "$T/out/cbase.md"
eq "C3.10 a branch named consult-base still diffs from the tag" \
  "refs/heads/consult-base|change consult-base/base del.txt src/a.py src/new.py " \
  "$(in_copy cbase symbolic-ref HEAD)|$(in_copy cbase diff --name-only consult-base consult-change -- . | tr '\n' ' ')"
g -C "$REPO" checkout feature
g -C "$REPO" branch -D consult-base base

# ---- 6. linked worktree, subfolder, detached head, --head, --base, outside
g -C "$REPO" worktree add -b linked "$T/linked" feature
CWD="$T/linked/src" c linked review -o "$T/out/linked.md"
eq "C3.23 from a subfolder of a linked worktree" "0 linked" "$(code linked) $(in_copy linked symbolic-ref --short HEAD)"
lacks "C3.23 the linked worktree's main checkout is not named either" "$(cat "$T/st/linked/env")" "$REPO"
g -C "$T/linked" checkout --detach
CWD="$T/linked" c detached review -o "$T/out/detached.md"
eq "C3.23 on a detached head" "0 detached" "$(code detached) $(in_copy detached symbolic-ref --short HEAD)"
CWD="$T/nodiff" c headbr review --head origin/main --base HEAD~1 -o "$T/out/headbr.md"
eq "C3.10 --head names the branch and is what is reviewed" "0 main A o3.txt" \
  "$(code headbr) $(in_copy headbr symbolic-ref --short HEAD) $(in_copy headbr diff --name-status consult-base consult-change | tr '\t' ' ')"
g -C "$REPO" branch -f main origin/main~2
c plainbase review --base main -o "$T/out/plainbase.md"
eq "C3.1 --base main prefers origin/main" "D del.txt M src/a.py A src/new.py " \
  "$(in_copy plainbase diff --name-status consult-base consult-change | tr '\t\n' '  ')"
CWD="$T" c outside review -o "$T/out/outside.md"
failed "C3.23 outside a repository" outside "not inside a git repository"

# ---- 7. failures of the engine
for m in "error|Amp reported an error" "subtype|Amp reported an error" "empty|Amp gave no final answer" \
  "nonstring|Amp gave no final answer" "noresult|Amp gave no final answer" "silent|Amp gave no final answer" \
  "cut|Amp's output could not be read" "nojson|Amp's output could not be read" "exit1|Amp stopped with exit code 1"; do
  n="f_${m%%|*}"
  stub "$n" "${m%%|*}"
  c "$n" review -o "$T/out/$n.md"
  failed "C3.13 ${m%%|*}" "$n" "${m#*|}"
done
eq "C3.14 no failure repeats the model name" "" "$(cat "$T"/out/f_*.err "$T"/out/f_*.out | grep zorblax)"

for m in edit newfile hidden commit tag pluginedit gitgone; do
  stub "m_$m" "$m"
  c "m_$m" review -o "$T/out/m_$m.md"
  failed "C3.16 $m in the copy" "m_$m" "Amp changed the copy it was reviewing"
done

for m in inactive missing other fail; do
  stub "p_$m"
  echo "$m" >"$T/st/p_$m/plugins"
  c "p_$m" review -o "$T/out/p_$m.md"
  failed "C3.12 plugin list says $m" "p_$m" "the read-only plugin is not active"
  no_ "C3.12 plugin $m: amp is not started" started "p_$m"
done

stub ro readonly
c ro review -o "$T/out/ro.md"
eq "C3.18 read-only files in the copy are deleted too" "0|" "$(code ro)|$(leftover ro)"

stub paths paths
c paths review -o "$T/out/paths.md"
eq "C3.15 the copy's path is taken out in both spellings" "see src/a.py:3 and src/b.py:4" "$(cat "$T/out/paths.md" 2>/dev/null)"

stub ch child
c ch review -o "$T/out/ch.md"
eq "C3.17 a finished engine's run succeeds" 0 "$(code ch)"
yes_ "C3.17 a child that outlives it is stopped" dead $(cat "$T/st/ch/pids" 2>/dev/null || echo $$)

# ---- 8. the answer file
c d1 review & a=$!
c d2 review & b=$!
wait $a $b
f1="$(answer_file d1)"; f2="$(answer_file d2)"
eq "C3.19 without -o each run exits 0" "0 0" "$(code d1) $(code d2)"
if [ -n "$f1" ] && [ "$f1" != "$f2" ] && [ -f "$f1" ] && [ -f "$f2" ]; then
  ok "C3.19 two runs write two files"
else
  notok "C3.19 two runs write two files ($f1 | $f2)"
fi
yes_ "C3.19 the file is scratchpad/consult-review-<date and time>.md at the top" \
  sh -c 'echo "$1" | grep -Eq "^$2/scratchpad/consult-review-[0-9]{4}-[0-9]{2}-[0-9]{2}-[0-9]{6}(-2)?\.md$"' x "$f1" "$REPO"
rm -rf "$W/scratchpad"
CWD="$W" c d4 plan "$T/snap.md"
yes_ "C3.19 a missing scratchpad/ is created" test -f "$(answer_file d4)"
mkdir "$T/out/isdir" "$T/out/locked"
chmod 500 "$T/out/locked"
for bad in "nodir|$T/out/no-such-folder/a.md" "isdir|$T/out/isdir" "locked|$T/out/locked/a.md"; do
  n="o_${bad%%|*}"
  if [ "$n" = o_locked ] && [ -w "$T/out/locked" ]; then
    echo "SKIP - this user can write to a locked folder"
    continue
  fi
  # off: a ready check that ran first would exit 1
  c "$n" SE_CONSULT=off review -o "${bad#*|}"
  eq "C3.19 -o ${bad%%|*} is wrong usage, before the ready check" 2 "$(code "$n")"
  c "$n" review -o "${bad#*|}"
  eq "C3.19 -o ${bad%%|*} is wrong usage" 2 "$(code "$n")"
  no_ "C3.19 -o ${bad%%|*} starts no engine" test -f "$T/st/$n/calls"
  has "C3.19 -o ${bad%%|*} says what is wrong" "$(err "$n")" "consult: the answer cannot be written to ${bad#*|}"
done
printf 'OLD\n' >"$T/out/old.md"
stub old exit1
c old review -o "$T/out/old.md"
eq "C3.19 an old -o file does not survive a failure" 1 "$(code old)"
no_ "C3.19 the old file is gone" test -e "$T/out/old.md"
printf 'OLD\n' >"$T/out/old2.md"
c old2 SE_CONSULT=off review -o "$T/out/old2.md"
no_ "C3.19 the old file is removed before the ready check" test -e "$T/out/old2.md"
failed "C3.20 SE_CONSULT=off" old2 "consult: off (SE_CONSULT=off)"

# ---- 9. codex
c x review --with codex -o "$T/out/x.md"
eq "C3.20 codex review exits 0 with its answer" "0|FINDING src/a.py:1 the answer" "$(code x)|$(cat "$T/out/x.md" 2>/dev/null)"
has "C3.20 codex reviews read-only against consult-base" "$(arglist x)" 'exec review -c sandbox_mode="read-only" --base consult-base -o '
eq "C3.20 codex gets no prompt for a review" "" "$(cat "$T/st/x/prompt")"
has "C3.20 codex runs in the copy" "$(cat "$T/st/x/cwd")" "$T/tmp/x.real/consult-"
lacks "C3.20 codex's answer file is outside the copy" "$(arglist x)" "/copy/"
c xm plan "$T/snap.md" --with codex --model m-2 -o "$T/out/xm.md"
has "C3.20 codex plan is read-only, with the model" "$(arglist xm)" "exec -s read-only -m m-2 -o "
eq "C3.20 the prompt is read from stdin" "- " "$(arglist xm | awk '{print $NF " "}')"
has "C3.20 codex gets the plan prompt" "$(cat "$T/st/xm/prompt")" "strongest reasons the plan in CONSULT-INPUT.md is wrong"
lacks "C3.9 codex is not asked for an oracle" "$(cat "$T/st/xm/prompt")" "oracle"
for m in "exit1|Codex stopped with exit code 1" "empty|Codex gave no final answer" \
  "noresult|Codex gave no final answer" "edit|Codex changed the copy it was reviewing"; do
  n="x_${m%%|*}"
  stub "$n" "${m%%|*}"
  c "$n" review --with codex -o "$T/out/$n.md"
  failed "C3.20 codex ${m%%|*}" "$n" "${m#*|}"
done
eq "C3.14 codex failures and output never name the model" "" \
  "$(cat "$T"/out/x*.err "$T"/out/x*.out "$T"/out/x*.md 2>/dev/null | grep zorblax)"
c xoff SE_CODEX=off review --with codex -o "$T/out/xoff.md"
failed "C3.20 codex off" xoff "codex: off (SE_CODEX=off)"
no_ "C3.20 codex off starts neither codex nor amp" test -f "$T/st/xoff/calls"

# ---- 10. the time limit and stop signals (slow, so at the same time)
stub w_stub stubborn
c w_stub SE_CONSULT_WAIT=1 review -o "$T/out/w_stub.md" &
for v in "zero|0" "none|" "word|soon" "neg|-3"; do
  stub "w_${v%%|*}" slow
  c "w_${v%%|*}" SE_CONSULT_WAIT="${v#*|}" review -o "$T/out/w_${v%%|*}.md" &
done
signalled() { # name signal
  consult_ "$1" review -o "$T/out/$1.md" &
  local p=$!
  if wait_for "$T/st/$1/pids"; then
    ls "$T/tmp/$1.real" >"$T/st/$1/had-copy"
    kill "-$2" $p
  else
    kill -9 $p 2>/dev/null
  fi
  wait $p
  echo $? >"$T/out/$1.code"
}
for s in INT TERM HUP; do
  stub "s_$s" hang
  signalled "s_$s" $s &
done
# a git that stops in the middle of building the copy
stub s_build
cat >"$T/st/s_build/git" <<EOF
#!/bin/sh
for a; do
  if [ "\$a" = fast-import ]; then echo \$\$ >"$T/st/s_build/pids"; exec sleep 60; fi
done
exec "$REALGIT" "\$@"
EOF
chmod +x "$T/st/s_build/git"
signalled s_build TERM &
wait

failed "C3.17 the time limit" w_stub "Amp did not finish within 1 seconds"
eq "C3.17 the engine and its child were running" 2 "$(wc -w <"$T/st/w_stub/pids" | tr -d ' ')"
yes_ "C3.17 both are ended, though they ignore the request" dead $(cat "$T/st/w_stub/pids" 2>/dev/null || echo $$)
eq "C3.17 0, empty, a word or a negative number as SE_CONSULT_WAIT means the default" "0 0 0 0" \
  "$(code w_zero) $(code w_none) $(code w_word) $(code w_neg)"
for s in INT TERM HUP build; do
  failed "C3.18 stop signal ($s)" "s_$s" "stopped by a signal"
  has "C3.18 the copy was there when the signal came ($s)" "$(cat "$T/st/s_$s/had-copy" 2>/dev/null)" "consult-"
  yes_ "C3.18 nothing is left running ($s)" dead $(cat "$T/st/s_$s/pids" 2>/dev/null || echo $$)
done
no_ "C3.18 a signal while the copy is built means amp never starts" test -f "$T/st/s_build/calls"

printf 'RESULT pass=%d fail=%d\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
