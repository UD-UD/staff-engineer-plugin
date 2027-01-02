#!/bin/bash
# Checks for what scripts/consult keeps between two consults (the copy and the
# thread) and for the run in Amp's own window. amp, codex and the window script
# are stand-ins that keep their threads in files. Each description names its
# case id (C1.x, C2.x, C3.24 and up).
set -u
unset CLAUDE_CODE_REMOTE CLAUDE_CODE_SESSION_ID SE_CONSULT_WINDOW SE_HOME SE_CODEX SE_CONSULT \
  SE_CONSULT_WAIT AMP_API_KEY GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME \
  GIT_COMMITTER_EMAIL GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_CONFIG_GLOBAL \
  GIT_CONFIG_NOSYSTEM XDG_CONFIG_HOME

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
lacks() { # description text needle; an empty text proves nothing
  case "$2" in "") notok "$1 (nothing to read)" ;; *"$3"*) notok "$1 (holds: $3)" ;; *) ok "$1" ;; esac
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
  for f in "$T"/st/*/pids; do [ -f "$f" ] && kill -9 $(cat "$f") 2>/dev/null; done
  chmod -R u+rwx "$T" 2>/dev/null
  rm -rf "$T"
}
trap cleanup EXIT
export HOME="$T/home"
mkdir -p "$HOME" "$T/st"
BASEPATH="$PATH"

# ---- the plugin folder: the real runner, with two of its waits made short
P="$T/plugin"
mkdir -p "$P/scripts" "$P/agents"
sed -e 's/^LANDING = 30 /LANDING = 3 /' -e 's/^IDLE = 10 /IDLE = 1 /' "$root/scripts/consult" >"$P/scripts/consult"
eq "the two waits this file shortens are there" 2 "$(grep -cE '^(LANDING = 3|IDLE = 1) ' "$P/scripts/consult")"
cp "$root/agents/staff-reviewer.md" "$P/agents/"
printf 'export default function standInPlugin() {}\n' >"$P/scripts/consult-read-only.js"
printf '#!/bin/bash\necho "${2:-amp}: ready (1.0)"\n' >"$P/scripts/se"
chmod +x "$P/scripts/se" "$P/scripts/consult"

# ---- the stand-in for amp, codex and the window script, told apart by its name.
# "amode" and "wmode" beside it say how the two behave.
cat >"$T/standin.py" <<'EOF'
#!/usr/bin/env python3
import json, os, subprocess, sys, time, uuid
here = os.path.dirname(os.path.abspath(sys.argv[0]))
name, args = os.path.basename(sys.argv[0]), sys.argv[1:]

def read(f, default=""):
    try:
        with open(os.path.join(here, f)) as got:
            return got.read().strip()
    except OSError:
        return default

def write(f, text, how="w"):
    with open(os.path.join(here, f), how) as out:
        out.write(text)

def there(f):
    return os.path.exists(os.path.join(here, f))

def count(prefix):
    n = 1
    while there("%s.%d" % (prefix, n)):
        n += 1
    return n

def messages(thread):
    return json.loads(read("threads/" + thread))

def add(thread, *more):
    write("threads/" + thread, json.dumps((messages(thread) if there("threads/" + thread) else []) + list(more)))

def user(text):
    return {"role": "user", "content": [{"type": "text", "text": text}]}

def result(text, status="done"):
    return {"role": "user", "content": [{"type": "tool_result", "run": {"status": status, "result": text}}]}

def said(text, state="complete", reason="end_turn"):
    return {"role": "assistant", "state": {"type": state, "stopReason": reason} if reason else {"type": state},
            "content": [{"type": "thinking", "thinking": "zorblax-9 thinks"}, {"type": "text", "text": text}]}

def sent_off(helper, call="c1", status="running"):
    """Amp starts a helper (the oracle) that works on by itself."""
    return [{"role": "assistant", "state": {"type": "complete", "stopReason": "tool_use"},
             "content": [{"type": "tool_use", "id": call, "name": "Task", "input": {"mode": "async"}}]},
            {"role": "user", "content": [{"type": "tool_result", "toolUseID": call, "run": {
                "status": "done", "result": {"id": helper, "status": status, "message": "in the background"}}}]}]

def reported(helper):
    return user("A background subagent you started has ended. This message comes from Amp.\nID: %s\nStatus: completed" % helper)

def fetched(helper, result="its findings"):
    """Amp asks the helper again and waits for it."""
    return [{"role": "assistant", "state": {"type": "complete", "stopReason": "tool_use"},
             "content": [{"type": "tool_use", "id": "c9", "name": "Task", "input": {"id": helper, "mode": "wait"}}]},
            {"role": "user", "content": [{"type": "tool_result", "toolUseID": "c9",
                                          "run": {"status": "done", "result": result}}]}]

def look_at_copy(folder):
    """What the engine sees: the files without .git, and the code."""
    seen = []
    for at, folders, files in os.walk(folder):
        folders[:] = [f for f in folders if f != ".git"]
        seen += [os.path.relpath(os.path.join(at, f), folder) for f in files]
    return "%s | %s" % (" ".join(sorted(seen)), open(os.path.join(folder, "src/a.py")).read().replace("\n", ","))

if name == "codex":
    open(args[args.index("-o") + 1], "w").write("CODEX\n")
    sys.exit(0)

if name == "amp":
    write("calls", " ".join(args) + "\n", "a")
    mode = read("amode")
    if args[:2] == ["plugins", "list"]:
        print("\u2713 .amp/plugins/consult-read-only.js  active")
    elif args[:2] == ["threads", "new"]:
        if mode == "nonew":
            sys.exit(1)
        thread = "T-" + str(uuid.uuid4())
        add(thread)
        print("https://ampcode.com/threads/" + thread)
    elif args[:2] == ["threads", "export"]:
        looks = count("look")
        write("look.%d" % looks, "")
        if looks <= int(read("badlooks", "0")):
            print("zorblax-9 is not JSON")
            sys.exit(0)
        print(json.dumps({"id": args[2], "messages": messages(args[2])}))
    elif "-x" in args:
        prompt = sys.stdin.read()
        n = count("prompt")
        write("prompt.%d" % n, prompt)
        write("args.%d" % n, " ".join(args))
        write("cwd.%d" % n, os.getcwd())
        write("seen.%d" % n, look_at_copy("."))
        going_on = args[:2] == ["threads", "continue"]
        thread = args[2] if going_on else "T-" + str(uuid.uuid4())
        if going_on and there("open-" + thread):
            sys.exit("Error: This thread is already open and active in another Amp")
        if going_on and not there("threads/" + thread):
            sys.exit("Thread does not exist.")
        if going_on and mode == "failcontinue":
            time.sleep(1)
            sys.exit(1)
        if (going_on and mode == "hangcontinue") or (not going_on and mode in ("hang", "failcontinue+hang")):
            write("pids", "%d\n" % os.getpid())
            time.sleep(60)
        if going_on and mode == "failcontinue+hang":
            time.sleep(1)
            sys.exit(1)
        if mode == "slow":
            time.sleep(1.5)
        if mode == "readonly":
            os.chmod("src", 0o500)
        add(thread, user(prompt), said("UNSEEN %d" % n))
        print(json.dumps({"type": "system", "session_id": thread, "model": "zorblax-9"}))
        print(json.dumps({"type": "result", "subtype": "success", "is_error": False,
                          "result": "UNSEEN %d" % n, "session_id": thread}))
    else:  # the Amp of the window
        write("window-env", "".join("%s=%s\n" % kv for kv in sorted(os.environ.items())))
        write("window-args", " ".join(args))
        write("window-cwd", os.getcwd())
        os.rename(".git", "../aside")  # as while a copy is refreshed
        above = subprocess.run(["git", "rev-parse", "--show-toplevel"], stdout=subprocess.PIPE,
                               stderr=subprocess.DEVNULL).stdout.decode().strip()
        os.rename("../aside", ".git")
        write("window-above", above or "none")
        write("pids", "%d\n" % os.getpid())
        write("window-up", "")
        time.sleep(60)
    sys.exit(0)

# ---- the window script
mode = read("wmode", "ok")
verb, thread = args[:2]
if verb == "stop":
    write("stopped", thread + "\n", "a")
elif verb == "look":
    if mode == "hold" and there("go") and not there("went"):
        write("went", "")
        add(thread, said("HELD"))
    if mode == "late":
        if not there("first"):
            write("first", str(time.time()))
        if there("landed"):
            add(thread, said("LATE"))
            sys.exit(0)
        if time.time() - float(read("first")) > 1.2:  # longer than IDLE, shorter than LANDING
            write("landed", "")
            add(thread, user(read("line.1")))
        sys.exit(3)
    # the window looks idle meanwhile. helper: the oracle needs longer than IDLE; helperlate: it is
    # done, and its report needs longer than IDLE but not than LANDING
    if mode in ("helper", "helperlate"):
        if not there("first"):
            write("first", str(time.time()))
        if time.time() - float(read("first")) > {"helper": 2.5, "helperlate": 1.5}[mode] and not there("went"):
            write("went", "")
            add(thread, reported("T-oracle"), said("THE WHOLE ANSWER"))
        sys.exit(3)
    if mode == "helperslow":  # as helperlate, and Amp begins its answer only after the report is seen
        if not there("first"):
            write("first", str(time.time()))
        if there("reported") and not there("went"):
            write("went", "")
            add(thread, said("THE WHOLE ANSWER"))
        elif time.time() - float(read("first")) > 1.5 and not there("reported"):
            write("reported", "")
            add(thread, reported("T-oracle"))
        sys.exit(3)
    if mode == "edit" and not there("went"):
        write("went", "")
        open(os.path.join(read("folder"), "src/a.py"), "a").write("changed\n")
        add(thread, said("EDITED"))
    sys.exit({"closed": 1, "idle": 3, "helpergone": 3}.get(mode, 0))
elif verb == "ask":
    folder, line, command = args[2], args[3], args[4:]
    n = count("asked")
    request = open(os.path.join(folder, ".amp/consult-request.md")).read()
    write("request.%d" % n, request)
    write("seen-window.%d" % n, look_at_copy(folder))
    write("line.%d" % n, line)
    write("folder", folder)
    write("status", subprocess.check_output(["git", "status", "--porcelain"], cwd=folder).decode() or "clean")
    write("asked.%d" % n, json.dumps({"thread": thread, "folder": folder, "command": command}))
    if mode == "refuse":
        sys.exit(1)
    if mode != "closed":
        write("open-" + thread, "")
    if mode == "stuckopen":
        sys.exit(1)
    if mode == "run":
        subprocess.Popen(command, cwd="/", stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                         stderr=open(os.path.join(here, "window-err"), "w"), start_new_session=True,
                         env=dict(os.environ, GIT_EDITOR="x", CLAUDE_X="1", SE_X="1"))
        while not there("window-up"):
            time.sleep(0.02)
    if mode in ("deaf", "late"):
        sys.exit(0)
    if mode == "owner":
        add(thread, user("what is this?"), said("EARLIER TURN"))
    add(thread, user(line))
    final = said("WINDOW %d" % n)
    if mode == "owner":
        add(thread, said("reading", reason="tool_use"), result("a file that says: " + line),
            user("my own reasoning"), said("between", reason="tool_use"), result("x"),
            said("THE ANSWER"), user("and another thing?"), said("LATER TURN"))
    elif mode in ("helper", "helperhangs"):
        add(thread, *sent_off("T-oracle"), said("WAITING FOR THE ORACLE"))
        if mode == "helper":
            add(thread, user("how is it going?"), said("STILL WAITING"),
                user("is T-oracle done yet?"), said("WAITING ON"))
    elif mode in ("helpergone", "helperbusy", "helperlate", "helperslow"):  # it ended, and its report is not there
        add(thread, *sent_off("T-oracle", status="completed"), said("WAITING FOR THE ORACLE"))
    elif mode == "helpers":  # two: one reports in the middle of the turn, one after it
        add(thread, *sent_off("T-one"), *sent_off("T-two", "c2"), reported("T-two"),
            said("ONE IS STILL OUT"), reported("T-one"), said("BOTH ARE IN"), user("thanks"), said("LATER TURN"))
    elif mode == "fetched":
        add(thread, *sent_off("T-oracle"), *fetched("T-oracle"), said("WITH ITS FINDINGS"))
    elif mode == "records":  # what Amp waited for comes as a record, like the start of a helper does
        ended = {"id": "T-oracle", "status": "completed", "message": "its findings"}
        add(thread, *sent_off("T-oracle"), *fetched("T-oracle", ended),
            *fetched(None, dict(ended, id="T-other")), said("WITH BOTH RECORDS"))
    elif mode == "paths":
        home = os.environ["HOME"]
        add(thread, said("see %s/src/a.py:1, ~%s/src/b.py:2 and [c](file://%s/src/c.py)"
                         % (folder, folder[len(home):], folder)))
    elif mode == "cancelled":
        add(thread, said("half", "cancelled", None))
    elif mode == "cancelledtool":
        add(thread, said("asking", reason="tool_use"), result("", "cancelled"))
    elif mode == "error":
        add(thread, said("zorblax-9 overloaded", "error", None))
    elif mode == "empty":
        add(thread, said("  "))
    elif mode == "length":
        add(thread, said("cut sho", reason="max_tokens"))
    elif mode in ("ok", "run"):
        add(thread, said("working", reason="tool_use"), result("x"), final)
EOF
chmod +x "$T/standin.py"

# ---- running it: w <case> <run> [VAR=value...] args...
S="$T/st"
stub() { # case [amode] [wmode]
  if [ ! -d "$S/$1" ]; then
    mkdir -p "$S/$1/threads" "$S/$1/tmp"
    local n
    for n in amp codex window; do cp "$T/standin.py" "$S/$1/$n"; done
  fi
  [ -z "${2:-}" ] || printf '%s\n' "$2" >"$S/$1/amode"
  [ -z "${3:-}" ] || printf '%s\n' "$3" >"$S/$1/wmode"
}
start() { # the runner itself, in place of this shell
  local n="$1" r="$2"; shift 2
  stub "$n"
  local pre
  pre=("PATH=$S/$n:$BASEPATH" "TMPDIR=$S/$n/tmp" "SE_HOME=$S/$n/se" "SE_CONSULT_WAIT=20")
  while case "${1:-}" in [A-Z]*=*) true ;; *) false ;; esac; do
    pre[${#pre[@]}]="$1"; shift
  done
  cd "${CWD:-$REPO}" && exec env "${pre[@]}" "$P/scripts/consult" "$@" -o "$S/$n/$r.md" \
    >"$S/$n/$r.out" 2>"$S/$n/$r.err"
}
w() { (start "$@"); echo $? >"$S/$1/$2.code"; }
ONE="CLAUDE_CODE_SESSION_ID=one"
win() { printf 'SE_CONSULT_WINDOW=%s' "$S/$1/window"; }
code() { cat "$S/$1/$2.code" 2>/dev/null; }
out() { cat "$S/$1/$2.out" 2>/dev/null; }
err() { cat "$S/$1/$2.err" 2>/dev/null; }
answer() { cat "$S/$1/$2.md" 2>/dev/null; }
at() { cat "$S/$1/$2" 2>/dev/null; }
did() { printf '%s %s' "$(code "$1" "$2")" "$(answer "$1" "$2")"; }
went_on() { grep -c '^threads continue T-.* -x ' "$S/$1/calls"; } # runs that went on in a thread, unseen
began() { grep -c '^-x ' "$S/$1/calls"; }                        # runs that began one, unseen
kept() { (cd "$S/$1/se/consult" 2>/dev/null && ls -d */ 2>/dev/null | tr -d '/\n'); }
folder() { printf '%s/se/consult/%s' "$S/$1" "$(kept "$1")"; }
inode() { ls -di "$1" | awk '{ print $1 }'; }
waiting() { # file
  local i=0
  while [ ! -e "$1" ] && [ $i -lt 400 ]; do sleep 0.05; i=$((i + 1)); done
  [ -e "$1" ]
}
hold() { # seconds file... : keeps the files locked, as a consult or a window does
  python3 -c 'import fcntl, sys, time
held = [open(f, "a") for f in sys.argv[2:]]
[fcntl.flock(f, fcntl.LOCK_SH) for f in held]
open(sys.argv[2] + ".held", "w")
time.sleep(float(sys.argv[1]))' "$@" &
}

# ---- the fixture repository, and a copy of it for cases that change it
g() { git -c user.name=t -c user.email=t@t -c init.defaultBranch=main "$@" >/dev/null 2>&1; }
REPO="$T/repo"
g init "$REPO"
(
  cd "$REPO" || exit 1
  mkdir src
  printf 'one\n' >src/a.py
  printf 'bee\n' >src/b.py
  g add -A; g commit -m base
  g checkout -b other; printf 'other\n' >src/a.py; g commit -am other
  g checkout -b feature main; printf 'two\n' >src/a.py; printf 'x\n' >gone.txt; g add -A; g commit -m c1
)
printf 'PLAN\n' >"$T/plan.md"
mine() { cp -R "$REPO" "$T/$1"; }
second() { printf 'three\n' >"$1/src/a.py"; g -C "$1" rm gone.txt; g -C "$1" commit -am c2; }

# ======== runs, side by side =================================================

r_keep() { # the same work twice, unseen, with things left in the copy in between
  mine keep; stub keep readonly
  mkdir -p "$S/keep/se/consult"; chmod 755 "$S/keep/se/consult"
  CWD="$T/keep" w keep 1 $ONE review
  local f; f="$(folder keep)"
  inode "$f/copy" >"$S/keep/i1"; inode "$f/copy/.amp/plugins/consult-read-only.js" >>"$S/keep/i1"
  ls -ld "$S/keep/se/consult" "$f" | cut -c1-10 | tr '\n' ' ' >"$S/keep/rights"
  printf '{}\n' >"$f/copy/.amp/settings.json"; printf 'bad\n' >"$f/copy/.amp/plugins/evil.js"
  ln -s /etc "$f/copy/.amp/link"
  (cd "$f/copy" && find . | LC_ALL=C sort | cksum) >"$S/keep/before"
  CWD="$T/keep" w keep bad $ONE review --base nosuch
  (cd "$f/copy" && find . | LC_ALL=C sort | cksum) >"$S/keep/after"
  second "$T/keep"
  CWD="$T/keep" w keep 2 $ONE review
  inode "$f/copy" >"$S/keep/i2"; inode "$f/copy/.amp/plugins/consult-read-only.js" >>"$S/keep/i2"
  rm -rf "$f/copy/.git"; printf 'half\n' >"$f/copy/half"
  CWD="$T/keep" w keep 3 $ONE review
}
r_twice() { # the same work at the same moment
  stub twice slow
  w twice 1 $ONE review &
  waiting "$S/twice/prompt.1"
  w twice 2 $ONE review
  wait
}
r_sweep() {
  stub sweep
  local c="$S/sweep/se/consult" d
  for d in old new old-used old-shown bare bare-shown; do
    mkdir -p "$c/$d/copy"; : >"$c/$d/lock"; : >"$c/$d/shown"
    case $d in bare*) ;; *) echo T-x >"$c/$d/thread" ;; esac
    case $d in old*) touch -t 202001010000 "$c/$d/lock" ;; esac
  done
  hold 15 "$c/old-used/lock" "$c/old-shown/shown" "$c/bare-shown/shown"
  echo $! >"$S/sweep/pids"
  waiting "$c/old-used/lock.held"; touch -t 202001010000 "$c/old-used/lock"
  w sweep 1 $ONE review --head other
  kill "$(cat "$S/sweep/pids")"
}
r_gate() { # another consult is cleaning up just now
  stub gate
  local c="$S/gate/se/consult"; mkdir -p "$c"
  python3 -c 'import fcntl, os, sys, time
fcntl.flock(os.open(sys.argv[1], os.O_RDONLY), fcntl.LOCK_EX)
open(sys.argv[2] + "/held", "w")
time.sleep(2)
open(sys.argv[2] + "/made", "w").write(" ".join(os.listdir(sys.argv[1])) or "nothing")' "$c" "$S/gate" &
  waiting "$S/gate/held"
  w gate 1 $ONE review
  wait
}
r_unkept() { # consults that keep nothing clean up too
  local n
  for n in codex model alone; do
    stub "sweep$n"
    mkdir -p "$S/sweep$n/se/consult/old/copy"; echo T-x >"$S/sweep$n/se/consult/old/thread"
    touch -t 202001010000 "$S/sweep$n/se/consult/old/lock"
  done
  w sweepcodex 1 $ONE review --with codex
  w sweepmodel 1 $ONE review --model m-1
  w sweepalone 1 $ONE diagnose "$T/plan.md"
}
r_plain() { # nothing is kept
  w plain 1 review
  w plain 2 $ONE review --model m-1
  w plain 3 $ONE "$(win plain)" review --with codex
  printf 'x\n' >"$S/plain/file"
  w plain 4 $ONE SE_HOME="$S/plain/file/sub" review
  mine plain
  CWD="$T/plain" w plain 5 $ONE SE_HOME="$T/plain/se" "$(win plain)" review
}
r_apart() { # one stand-in, so that every thread is in one place
  mine apart2; g clone "$REPO" "$T/apart3"
  w apart 1 $ONE review
  w apart 2 $ONE review --head other
  w apart 3 CLAUDE_CODE_SESSION_ID=two review
  CWD="$T/apart2" w apart 4 $ONE review
  local sha; sha="$(git -C "$REPO" rev-parse feature)"
  w apart 5 $ONE review --head "$sha"
  w apart 6 $ONE review --head "$sha"
}
r_same() {
  g clone "$REPO" "$T/same"; g -C "$T/same" checkout feature
  g -C "$T/same" branch main origin/main
  CWD="$T/same" w same 1 $ONE review --base main --head origin/feature
  CWD="$T/same" w same 2 $ONE review --base main
  g -C "$T/same" checkout main; g -C "$T/same" worktree add "$T/same-linked" feature
  CWD="$T/same-linked" w same 3 $ONE review --base main
}
r_plans() {
  local long; long="$(printf 'n%.0s' $(seq 1 3000))"
  w plans 1 $ONE plan "$T/plan.md" --name feature
  w plans 2 $ONE plan "$T/plan.md" --name feature
  w plans 3 $ONE plan "$T/plan.md" --name "../../up and/away"
  w plans 4 $ONE plan "$T/plan.md" --name "$long"
  w plans 5 $ONE plan "$T/plan.md"
  w plans 6 $ONE plan "$T/plan.md"
  w plans 7 $ONE review
  w plans 8 $ONE diagnose "$T/plan.md"
  w plans 9 $ONE diagnose "$T/plan.md"
  w plans u1 review --name x
  w plans u2 diagnose "$T/plan.md" --name x
  w plans u3 plan "$T/plan.md" --name ""
}
r_lost() {
  w lost 1 $ONE review
  rm "$S/lost/threads"/T-*
  w lost 2 $ONE review
  cp "$(folder lost)/thread" "$S/lost/thread2"
  w lost 3 $ONE review
  echo failcontinue >"$S/lost/amode"
  w lost 4 $ONE review
  cp "$(folder lost)/thread" "$S/lost/thread4"
}
r_notes() {
  w notes 1 $ONE review
  local n=2 text
  for text in "" "-x" "T-" "T-01a2d014-0b25-76ed"; do
    printf '%s' "$text" >"$(folder notes)/thread"
    w notes $n $ONE review
    n=$((n + 1))
  done
}
r_model() {
  w model 1 $ONE review
  w model 2 $ONE "$(win model)" review --model m-1
  w model 3 $ONE review
}
r_limit() {
  w limit 1 $ONE review
  echo failcontinue+hang >"$S/limit/amode"
  date +%s >"$S/limit/t0"
  w limit 2 $ONE SE_CONSULT_WAIT=3 review
  date +%s >"$S/limit/t1"
}
r_hang() {
  w hang 1 $ONE review
  echo hangcontinue >"$S/hang/amode"
  w hang 2 $ONE SE_CONSULT_WAIT=1 review
}
r_win() { # two reviews in the window
  mine win
  CWD="$T/win" w win 1 $ONE "$(win win)" review --asked "add two"
  second "$T/win"
  CWD="$T/win" w win 2 $ONE "$(win win)" review
}
r_oneoff() {
  w oneoff 1 $ONE "$(win oneoff)" diagnose "$T/plan.md"
  kept oneoff >"$S/oneoff/first"
  w oneoff 2 "$(win oneoff)" review
}
r_mode() { # case: one review in a window that behaves so
  stub "$1" "" "$1"
  w "$1" 1 $ONE "$(win "$1")" review
}
r_refused() { # the thread is known, the window is not to be had
  w "$1" 1 $ONE review
  cp "$(folder "$1")/thread" "$S/$1/thread1"
  echo "$2" >"$S/$1/wmode"
  w "$1" 2 $ONE "$(win "$1")" review
  cp "$(folder "$1")/thread" "$S/$1/thread2"
}
r_nonew() { stub nonew nonew; w nonew 1 $ONE "$(win nonew)" review; }
r_helperbusy() { stub helperbusy "" helperbusy; w helperbusy 1 $ONE "$(win helperbusy)" SE_CONSULT_WAIT=12 review; }
r_helperhangs() { stub helperhangs "" helperhangs; w helperhangs 1 $ONE "$(win helperhangs)" SE_CONSULT_WAIT=3 review; }
r_silent() { stub silent "" silent; w silent 1 $ONE "$(win silent)" SE_CONSULT_WAIT=2 review; }
r_signal() {
  stub signal "" silent
  start signal 1 $ONE "$(win signal)" review &
  local p=$!
  waiting "$S/signal/look.1"; kill -TERM $p
  wait $p; echo $? >"$S/signal/1.code"
}
r_looks() { # 1: some bad looks, 2: nothing but bad looks
  stub looks1; echo 3 >"$S/looks1/badlooks"; w looks1 1 $ONE "$(win looks1)" review
}
r_looks5() { stub looks5; echo 99 >"$S/looks5/badlooks"; w looks5 1 $ONE "$(win looks5)" review; }
r_script() {
  w script 1 $ONE SE_CONSULT_WINDOW="$S/script/nothing" review
  w script 2 $ONE SE_CONSULT_WINDOW="$S/script" review --head other
  printf 'x\n' >"$S/script/plain"
  w script 3 CLAUDE_CODE_SESSION_ID=two SE_CONSULT_WINDOW="$S/script/plain" review
  mkdir -p "$S/script/has space"; cp "$S/script/window" "$S/script/has space/"
  ln -s "$S/script/threads" "$S/script/has space/threads"
  w script 4 CLAUDE_CODE_SESSION_ID=three SE_CONSULT_WINDOW="$S/script/has space/window" review
  w script 5 CLAUDE_CODE_SESSION_ID=four HOME="$S/script" SE_CONSULT_WINDOW="~/window" review
}
r_both() { # two works of one session at the same time; the second has a stand-in of its own
  stub both "" hold
  w both 1 $ONE "$(win both)" review &
  waiting "$S/both/look.1"
  w both2 1 $ONE SE_HOME="$S/both/se" "$(win both2)" review --head other
  code both 1 >"$S/both/meanwhile"
  : >"$S/both/go"
  wait
}
r_run() {
  stub run "" run
  g init "$S/run" # a repository above the copies
  w run 1 NAMES="in $REPO" $ONE "$(win run)" GIT_EDITOR=x review
  local f; f="$(folder run)"
  if python3 -c 'import fcntl, sys
fcntl.flock(open(sys.argv[1], "a"), fcntl.LOCK_EX | fcntl.LOCK_NB)' "$f/shown" 2>/dev/null; then
    echo free >"$S/run/during"
  else
    echo held >"$S/run/during"
  fi
  kill "$(cat "$S/run/pids")"
  local i=0
  while kill -0 "$(cat "$S/run/pids")" 2>/dev/null && [ $i -lt 100 ]; do sleep 0.05; i=$((i + 1)); done
  python3 -c 'import fcntl, sys
fcntl.flock(open(sys.argv[1], "a"), fcntl.LOCK_EX | fcntl.LOCK_NB)' "$f/shown" && echo free >"$S/run/later"
}
r_paths() {
  stub paths "" paths
  w paths 1 HOME="$S/paths" SE_HOME="$S/paths/.se" $ONE "$(win paths)" review
}

batch() { local r; for r in "$@"; do $r & done; wait; }
batch r_keep r_twice r_sweep r_gate r_unkept r_plain r_apart r_same r_plans
batch r_lost r_notes r_model r_limit r_hang r_win r_oneoff "r_mode owner" "r_mode cancelled"
batch "r_mode cancelledtool" "r_mode error" "r_mode empty" "r_mode length" "r_mode idle" \
  "r_mode deaf" "r_mode late" "r_mode closed" "r_mode edit" r_nonew
batch "r_refused refused refuse" "r_refused stuck stuckopen" "r_refused unheard deaf" "r_refused broken error" r_silent r_signal r_looks r_looks5 \
  r_script r_both r_run r_paths
batch "r_mode helper" "r_mode helpers" "r_mode fetched" "r_mode records" "r_mode helpergone" "r_mode helperlate" \
  "r_mode helperslow" r_helperbusy r_helperhangs

# ======== 1. the kept copy ===================================================

eq "C1.1 both reviews answer" "0 UNSEEN 1|0 UNSEEN 2" "$(did keep 1)|$(did keep 2)"
eq "C1.1 both work in the one folder kept in SE_HOME" "$(folder keep)/copy|$(folder keep)/copy" \
  "$(at keep cwd.1)|$(at keep cwd.2)"
eq "C1.1 only the owner can look into it, though the folder above was open" "drwx------ drwx------ " "$(at keep rights)"
eq "C1.2 the first copy holds the code as it was" \
  ".amp/plugins/consult-read-only.js gone.txt src/a.py src/b.py | two," "$(at keep seen.1)"
eq "C1.2 C1.3 the second holds the code as it is now, and nothing that was left under .amp/" \
  ".amp/plugins/consult-read-only.js src/a.py src/b.py | three," "$(at keep seen.2)"
eq "C1.2 the folder and the plugin file are the same ones" "$(at keep i1)" "$(at keep i2)"
yes_ "C1.3 a link left under .amp/ is removed, not what it leads to" test -d /etc
eq "C1.4 a run with nothing to copy fails" "1 " "$(did keep bad)"
eq "C1.4 and leaves the kept copy as it was" "$(at keep before)" "$(at keep after)"
eq "C1.5 after a half-made copy the next run is whole" \
  "0 UNSEEN 3|.amp/plugins/consult-read-only.js src/a.py src/b.py | three," "$(did keep 3)|$(at keep seen.3)"

eq "C1.6 both consults of the same work answer" "0 UNSEEN 1|0 UNSEEN 2" "$(did twice 1)|$(did twice 2)"
has "C1.6 the second says that it goes its own way" "$(out twice 2)" \
  "consult: another consult of this work is running, so this one has its own thread"
has "C1.6 and works in a temporary folder" "$(at twice cwd.2)" "$S/twice/tmp/consult-"

eq "C1.7 C1.8 swept: unused for a week, or without a thread. Left: used since, locked, or with a window in it" \
  "bare-shown new old-shown old-used" \
  "$(cd "$S/sweep/se/consult" && ls -d new old* bare* 2>/dev/null | LC_ALL=C sort | tr '\n' ' ' | sed 's/ $//')"

eq "C1.7 a folder is not made while another consult cleans up, which could take it away" "nothing|0 UNSEEN 1" \
  "$(at gate made)|$(did gate 1)"
eq "C1.7 a consult with codex, with a named model or of a diagnosis sweeps as well" "0 0 0|" \
  "$(code sweepcodex 1) $(code sweepmodel 1) $(code sweepalone 1)|$(cat "$S"/sweep{codex,model,alone}/se/consult/old/thread 2>/dev/null)"

eq "C1.9 no session, a named model and codex all answer" "0 UNSEEN 1|0 UNSEEN 2|0 CODEX" \
  "$(did plain 1)|$(did plain 2)|$(did plain 3)"
no_ "C1.9 and nothing is kept" test -e "$S/plain/se"
eq "C1.9 C1.10 nor left in the temporary folder" "" "$(ls -A "$S/plain/tmp")"
eq "C1.10 a consult folder that cannot be made" "0 UNSEEN 3" "$(did plain 4)"
eq "C1.10 one inside the repository" "0 UNSEEN 4" "$(did plain 5)"
no_ "C1.10 is not made there" test -e "$T/plain/se"

# ======== 2. the thread ======================================================

first="$(at keep prompt.1)"; later="$(at keep prompt.2)"
eq "C2.1 the second and third review go on in the first one's thread" "1 2 1" \
  "$(began keep) $(went_on keep) $(ls "$S/keep/threads" | wc -l | tr -d ' ')"
has "C2.1 a re-review is told to look again" "$later" "read them again and do not go by what you saw before"
has "C2.1 and to say what is fixed" "$later" "saying whether it is fixed or still there"
has "C2.1 and still has the whole prompt" "$later" "consult-base and consult-change are commits in this repository"
lacks "C2.1 the first review is not told so" "$first" "You reviewed earlier states"
eq "C2.2 C2.3 six different works, six threads" "6 0" "$(began apart) $(went_on apart)"
eq "C2.2 each answers" "000000" "$(for r in 1 2 3 4 5 6; do code apart $r | tr -d '\n'; done)"
eq "C2.3 origin/feature, feature and a linked worktree are one work" "000 1 2" \
  "$(for r in 1 2 3; do code same $r | tr -d '\n'; done) $(began same) $(went_on same)"

eq "C2.4 C2.5 of nine runs only the second of the same plan goes on in a thread" "000000000 8 1" \
  "$(for r in 1 2 3 4 5 6 7 8 9; do code plans $r | tr -d '\n'; done) $(began plans) $(went_on plans)"
has "C2.4 it is told that the plan changed" "$(at plans prompt.2)" "You judged an earlier version of this plan in this thread"
eq "C2.4 three names and the review are kept, all directly in the consult folder" "4" \
  "$(ls -d "$S/plans/se/consult"/*/ | wc -l | tr -d ' ')"
eq "C2.4 nothing is made outside it" "consult" "$(ls -A "$S/plans/se")"
eq "C2.6 --name on a review, on a diagnosis and without a value" "2 2 2" "$(code plans u1) $(code plans u2) $(code plans u3)"

eq "C2.7 a thread that is gone is replaced" "0 UNSEEN 3" "$(did lost 2)"
eq "C2.7 said in one line" "consult: the Amp thread could not be continued, starting a fresh one|$S/lost/2.md|" \
  "$(out lost 2 | tr '\n' '|')"
lacks "C2.7 the fresh one is not told of an earlier review" "$(at lost prompt.3)" "You reviewed earlier states"
has "C2.7 the new one is remembered" "$(at lost args.4)" "threads continue $(at lost thread2) -x"
eq "C2.7 a run that fails in the thread is replaced too" "0 UNSEEN 6" "$(did lost 4)"
no_ "C2.7 and the note changes" cmp -s "$S/lost/thread2" "$S/lost/thread4"
eq "C2.8 a spoilt note means a fresh thread" "00000 5 0" \
  "$(for r in 1 2 3 4 5; do code notes $r | tr -d '\n'; done) $(began notes) $(went_on notes)"
eq "C2.9 a named model gets a thread of its own, unseen" \
  "0 UNSEEN 2|-x --stream-json --visibility private --no-ide --no-notifications --no-color --title code review --model m-1" \
  "$(did model 2)|$(at model args.2)"
has "C2.9 the remembered thread stays" "$(at model args.3)" "threads continue $(cd "$S/model/threads" && grep -l 'UNSEEN 1' T-*) -x"
eq "C2.10 one limit for all attempts" "consult: failed: Amp did not finish within 3 seconds" "$(err limit 2)"
yes_ "C2.10 and not one for each" test $(($(at limit t1) - $(at limit t0))) -le 5
eq "C2.10 at the limit no fresh thread is begun" "consult: failed: Amp did not finish within 1 seconds|1" \
  "$(err hang 2)|$(began hang)"
eq "C2.11 a kept thread is not archived, a temporary one is as before" \
  "-x --stream-json --visibility private --no-ide --no-notifications --no-color --title code review --no-archive-after-execute|-x --stream-json --visibility private --no-ide --no-notifications --no-color --title code review" \
  "$(at keep args.1)|$(at plain args.1)"
eq "C2.11 a run that goes on" "-x --stream-json --visibility private --no-ide --no-notifications --no-color" \
  "$(at keep args.2 | sed 's/^threads continue T-[0-9a-f-]* //')"

# ======== 3. the window ======================================================

eq "C3.24 both reviews come back from the window" "0 WINDOW 1|0 WINDOW 2" "$(did win 1)|$(did win 2)"
eq "C3.24 with nothing but the answer's path printed" "$S/win/1.md|$S/win/2.md" "$(out win 1)|$(out win 2)"
eq "C3.24 amp is not run out of sight, and one thread serves both" "0 0 1" \
  "$(began win) $(went_on win) $(grep -c '^threads new --visibility private' "$S/win/calls")"
thread="$(ls "$S/win/threads")"
eq "C3.24 the script gets the thread, the copy and the command" \
  "$thread|$(folder win)/copy|$P/scripts/consult attach $(folder win) $thread $S/win/amp" \
  "$(python3 -c 'import json, sys
a = json.load(open(sys.argv[1]))
print("%s|%s|%s" % (a["thread"], a["folder"], " ".join(a["command"][1:6])))' "$S/win/asked.1")"
yes_ "C3.24 the line is short and ends with the request's id" \
  sh -c 'grep -Eq "^Code review: follow the instructions in \.amp/consult-request\.md\. Request id: [0-9a-f]{8}$" "$1"' x "$S/win/line.1"
no_ "C3.24 each request has its own id" cmp -s "$S/win/line.1" "$S/win/line.2"
has "C3.25 the request file holds the prompt" "$(at win request.1)" "What was asked for: add two"
lacks "C3.25 but not the id" "$(at win request.1)" "$(sed 's/.*id: //' "$S/win/line.1")"
lacks "C3.25 a first review is not told of an earlier one" "$(at win request.1)" "You reviewed earlier states"
has "C3.25 a re-review in the window is" "$(at win request.2)" "You reviewed earlier states"
eq "C3.25 git status in the copy does not show the file" "clean" "$(at win status)"
has "C3.25 the second review's copy is the code as it is now" "$(at win seen-window.2)" "src/a.py src/b.py | three,"
eq "C3.26 not an earlier turn, a later one, a note in between or a tool result with the id" "0 THE ANSWER" "$(did owner 1)"
eq "C2.5 C1.8 a diagnosis has a window and a folder of its own, gone at the next consult" "0 WINDOW 1|0 WINDOW 2|1" \
  "$(did oneoff 1)|$(did oneoff 2)|$(ls -d "$S/oneoff/se/consult"/*/ | wc -l | tr -d ' ')"
no_ "C1.8 the first one's folder is gone" test -e "$S/oneoff/se/consult/$(at oneoff first)"

without="consult: going on without the Amp window:"
fresh="consult: the Amp thread could not be continued, starting a fresh one"
eq "C3.27 a window that cannot be opened: the same thread without it" "0 UNSEEN 2|1 1" \
  "$(did refused 2)|$(began refused) $(went_on refused)"
eq "C3.27 said in one line" "$without it could not be opened or typed into|$S/refused/2.md|" "$(out refused 2 | tr '\n' '|')"
has "C3.27 and told that it is a re-review" "$(at refused prompt.2)" "You reviewed earlier states"
eq "C3.27 one that stays open on the thread: a fresh one" "0 UNSEEN 3|$without it could not be opened or typed into|$fresh|" \
  "$(did stuck 2)|$(out stuck 2 | grep '^consult' | tr '\n' '|')"
eq "C3.27 one closed half way: the same thread without it" "0 UNSEEN 1|$without it was closed|0 1" \
  "$(did closed 1)|$(out closed 1 | grep '^consult')|$(began closed) $(went_on closed)"
eq "C3.27 a line that never arrives" "0 UNSEEN 2|$without the request did not arrive in it" \
  "$(did deaf 1)|$(out deaf 1 | grep 'window')"
eq "C3.27 amp in the window is stopped first" "1" "$(at deaf stopped | grep -c '^T-')"
for n in stuck unheard; do
  yes_ "C3.27 $n: the window still has the thread open, so the next review goes on in it" \
    cmp "$S/$n/thread1" "$S/$n/thread2"
done
no_ "C3.27 a thread that gave an error is not gone on with" cmp -s "$S/broken/thread1" "$S/broken/thread2"
eq "C3.27 each of them has an answer" "0 UNSEEN 3|0 UNSEEN 3" "$(did unheard 2)|$(did broken 2)"
eq "C3.27 no thread to be had for a window" "0 UNSEEN 1|$without Amp did not start a thread" \
  "$(did nonew 1)|$(out nonew 1 | grep window)"

for m in cancelled cancelledtool; do
  eq "C3.28 $m: the run ends with the reason" "1 |consult: failed: the run was stopped in the Amp window" "$(did $m 1)|$(err $m 1)"
  eq "C3.28 $m: nothing else is started, and the owner's window is left alone" "0 0 " "$(began $m) $(went_on $m) $(at $m stopped)"
done
eq "C3.29 at the time limit" "1 |consult: failed: Amp did not finish within 2 seconds" "$(did silent 1)|$(err silent 1)"
eq "C3.29 on a stop signal" "1 |consult: failed: stopped by a signal" "$(did signal 1)|$(err signal 1)"
for m in silent signal; do
  eq "C3.29 $m: amp in the window is stopped and nothing else started" "1 0 0" \
    "$(at $m stopped | grep -c '^T-') $(began $m) $(went_on $m)"
done
for m in "error|Amp reported an error" "empty|Amp gave no final answer" "length|Amp gave no final answer"; do
  n="${m%%|*}"
  eq "C3.30 $n is noticed, and the review goes on without the window" "$without ${m#*|}|0 UNSEEN 2" \
    "$(out "$n" 1 | grep window)|$(did "$n" 1)"
done
eq "C3.28 C3.30 amp waiting for input without an answer: perhaps stopped by the owner, so nothing else is started" \
  "1 |consult: failed: Amp stopped in its window without an answer|0 0" \
  "$(did idle 1)|$(err idle 1)|$(began idle) $(went_on idle)"
eq "C3.30 a request that lands late is waited for, whatever the window says meanwhile" "0 LATE|$S/late/1.md" \
  "$(did late 1)|$(out late 1)"
eq "C3.38 a turn that ends while the oracle still works is not the answer, nor is one the owner asks for meanwhile" \
  "0 THE WHOLE ANSWER|$S/helper/1.md" "$(did helper 1)|$(out helper 1)"
eq "C3.38 with two helpers the answer comes after both, and no later turn is taken for it" "0 BOTH ARE IN" "$(did helpers 1)"
eq "C3.38 one that Amp itself waited for does not report again" "0 WITH ITS FINDINGS" "$(did fetched 1)"
eq "C3.38 one whose findings came as a record is not waited for, nor is one that never went to the background" \
  "0 WITH BOTH RECORDS" "$(did records 1)"
eq "C3.38 a report that comes a little after its helper ended is waited for" "0 THE WHOLE ANSWER" "$(did helperlate 1)"
eq "C3.38 and after such a report Amp gets its time to begin the answer" "0 THE WHOLE ANSWER" "$(did helperslow 1)"
eq "C3.38 one that never comes back ends the run at the time limit, and amp is stopped" \
  "1 |consult: failed: Amp did not finish within 3 seconds|1" \
  "$(did helperhangs 1)|$(err helperhangs 1)|$(at helperhangs stopped | grep -c '^T-')"
for case in helpergone helperbusy; do # the window looks idle, and at work
  eq "C3.38 one that ended without a report: no half answer, the reason is said, amp is stopped, nothing else is started ($case)" \
    "1 |consult: failed: Amp stopped in its window, waiting for a helper that ended without a report|1|0 0" \
    "$(did $case 1)|$(err $case 1)|$(at $case stopped | grep -c '^T-')|$(began $case) $(went_on $case)"
done
eq "C3.30 no line or answer repeats the model's name" "" \
  "$(cat "$S"/*/*.out "$S"/*/*.err "$S"/*/*.md 2>/dev/null | grep zorblax)"
eq "C3.31 three bad looks do not end the run" "0 WINDOW 1|$S/looks1/1.md" "$(did looks1 1)|$(out looks1 1)"
eq "C3.31 five in a row do" "$without its thread could not be read|5" \
  "$(out looks5 1 | grep window)|$(ls "$S/looks5" | grep -c '^look\.')"
bad="consult: SE_CONSULT_WINDOW is not a program that can be run, going on without the window"
for r in 1 2 3; do
  eq "C3.32 a script that is missing, a folder or not executable ($r)" "0 UNSEEN $r|$bad" \
    "$(did script $r)|$(out script $r | head -n 1)"
done
eq "C3.32 a path with a space" "0 WINDOW 1" "$(did script 4)"
eq "C3.32 a path that starts with ~" "0 WINDOW 1" "$(did script 5)"
eq "C3.33 two at once: each has a window" "0 HELD|0 WINDOW 1" "$(did both 1)|$(did both2 1)"
eq "C3.33 and neither has anything to say about it" "$S/both/1.md|$S/both2/1.md" "$(out both 1)|$(out both2 1)"
eq "C3.33 the second did not wait for the first" "" "$(at both meanwhile)"

eq "C3.34 the command starts amp on the thread" \
  "0 WINDOW 1|threads continue $(ls "$S/run/threads") --visibility private --no-ide --no-notifications" \
  "$(did run 1)|$(at run window-args)"
eq "C3.34 in the copy" "$(folder run)/copy" "$(at run window-cwd)"
lacks "C3.34 its environment does not name the repository" "$(at run window-env)" "$REPO"
eq "C3.34 nor does a file beside the copy" "" "$(grep -rl "$REPO" "$(folder run)" 2>/dev/null)"
yes_ "C3.34 where there are files to look at" test -s "$(folder run)/thread"
eq "C3.34 nor hold anything of Claude Code's, se's or the caller's git" "" \
  "$(grep -E '^(CLAUDE_|SE_|GIT_EDITOR=)' "$S/run/window-env")"
has "C3.34 git's settings are the runner's" "$(at run window-env)" "GIT_CONFIG_GLOBAL=/dev/null"
eq "C3.34 no repository is found above the copy" "none" "$(at run window-above)"
eq "C3.35 the folder is in use while that amp runs, and free after" "held free" "$(at run during) $(at run later)"
eq "C3.36 the copy's path is gone in every spelling" "see src/a.py:1, src/b.py:2 and [c](src/c.py)" "$(answer paths 1)"
eq "C3.37 a changed copy" "1 |consult: failed: Amp changed the copy it was reviewing" "$(did edit 1)|$(err edit 1)"

printf 'RESULT pass=%d fail=%d\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
