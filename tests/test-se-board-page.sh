#!/bin/bash
# Board page checks: the local server, driven over HTTP with a fake `se`.
set -u
unset SE_BOARD_CACHE_SECONDS

here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/.." && pwd)"
server="$root/board/server.py"

pass=0
fail=0

ok() { pass=$((pass + 1)); printf 'ok - %s\n' "$1"; }
notok() { fail=$((fail + 1)); printf 'not ok - %s\n' "$1"; }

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

assert_eq() { # desc got want
  if [ "$2" = "$3" ]; then ok "$1"; else notok "$1 (got: $2, want: $3)"; fi
}

for need in python3 curl; do
  if ! command -v "$need" >/dev/null 2>&1; then
    printf 'SKIP - %s not found\n' "$need"
    printf 'RESULT pass=0 fail=0\n'
    exit 0
  fi
done

tmpdir=$(mktemp -d)
pids=""
cleanup() {
  for p in $pids; do
    kill "$p" 2>/dev/null
    wait "$p" 2>/dev/null
  done
  rm -rf "$tmpdir"
}
trap cleanup EXIT
home="$tmpdir/home"
mkdir -p "$home"

# The fake `se`: logs each run, prints fixed records, fails while the marker exists.
fake="$tmpdir/se"
log="$tmpdir/se.log"
broken="$tmpdir/broken"
cat > "$fake" <<EOF
#!/bin/bash
printf '%s | %s\n' "\$*" "\$(pwd -P)" >> "$log"
if [ -e "$broken" ]; then echo "se: fixture broke" >&2; exit 1; fi
printf 'META\tfancy-chat\t/Users/x/fancy-chat\t2\t3\n'
printf 'CARD\tidea\tship\t\tpromote a merged change through each environment\n'
printf 'CARD\tprioritised\tenvironments\tenv-scan\tplan started. Not ready: no test plan\n'
printf 'CARD\tready\tenvironments\tagent-slices\t7 steps, test plan, files listed\n'
printf 'CARD\tprogress\t\tcontext-hygiene\t2 of 5 steps done\n'
printf 'CARD\treview\trelease\tcleanup\tpull request 21\n'
printf 'CARD\tdone\trelease\tteardown-gate\t\n'
printf 'OLDER\t8\n'
printf 'SOMETHING\tnew\n'
printf 'META\tstaff-engineer-plugin\t/Users/x/staff-engineer-plugin\t0\t0\n'
printf 'ERROR\t/Users/x/gone\tcould not be read\n'
EOF
chmod +x "$fake"

freeport() {
  python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])'
}

# jq is not a given; evaluate a Python expression over the JSON on stdin as `d`.
# eval is safe here: every expression is a literal written in this file, and the
# data under test is only ever a value inside it.
jget() { # json expr
  printf '%s' "$1" | python3 -c 'import json, sys; d = json.load(sys.stdin); print(eval(sys.argv[1]))' "$2" 2>/dev/null
}

get() { curl -s -m 5 "$@"; }
status() { curl -s -m 5 -o /dev/null -w '%{http_code}' "$@"; }

start() { # port -> sets started_pid, waits for /ping
  HOME="$home" python3 "$server" --port "$1" --se "$fake" >"$tmpdir/server-$1.out" 2>&1 &
  started_pid=$!
  pids="$pids $started_pid"
  n=0
  while [ "$n" -lt 50 ]; do
    get "http://127.0.0.1:$1/ping" >/dev/null 2>&1 && return 0
    n=$((n + 1))
    sleep 0.1
  done
  return 1
}

wait_pages() { # base want tries(0.1s each)
  n=0
  while [ "$n" -lt "$3" ]; do
    [ "$(jget "$(get "$1/ping")" 'd["pages"]')" = "$2" ] && return 0
    n=$((n + 1))
    sleep 0.1
  done
  return 1
}

# --- version ---
want_version=$(python3 -c 'import json, sys; print(json.load(open(sys.argv[1]))["version"])' "$root/.claude-plugin/plugin.json")
assert_eq "--version prints the plugin version" "$(python3 "$server" --version 2>&1)" "$want_version"

# --- ping and the port as the lock ---
port=$(freeport)
base="http://127.0.0.1:$port"
if start "$port"; then ok "server starts"; else notok "server starts"; cat "$tmpdir/server-$port.out"; fi
first=$started_pid

ping=$(get "$base/ping")
assert_eq "ping names the app" "$(jget "$ping" 'd["app"]')" "se-board"
assert_eq "ping gives the version" "$(jget "$ping" 'd["version"]')" "$want_version"
assert_eq "ping gives the server pid" "$(jget "$ping" 'd["pid"]')" "$first"
assert_eq "ping counts no pages" "$(jget "$ping" 'd["pages"]')" "0"
assert_eq "ping gives the plugin folder it runs from" "$(jget "$ping" 'd["root"]')" "$root"
assert_eq "an answer is kept for a minute by default" \
  "$(python3 -B -c 'import sys; sys.path.insert(0, sys.argv[1]); import server; print(server.CACHE_SECONDS)' "$root/board" 2>&1)" "60.0"

HOME="$home" python3 "$server" --port "$port" --se "$fake" >"$tmpdir/second.out" 2>"$tmpdir/second.err" &
second=$!
pids="$pids $second"
n=0
while [ "$n" -lt 50 ] && kill -0 "$second" 2>/dev/null; do n=$((n + 1)); sleep 0.1; done
if kill -0 "$second" 2>/dev/null; then
  notok "a second server on the same port exits (still running)"
else
  wait "$second"
  assert_eq "a second server on the same port exits 3" "$?" "3"
fi
assert_eq "and says why on stderr" "$(cat "$tmpdir/second.err")" "se board: port $port is already in use"
assert_eq "the first server still answers" "$(jget "$(get "$base/ping")" 'd["pid"]')" "$first"

# --- data ---
data=$(get "$base/data")
again=$(get "$base/data")
assert_eq "two quick /data requests run se once" "$(wc -l < "$log" | tr -d ' ')" "1"
assert_eq "se is asked for every project, from the home folder" \
  "$(head -1 "$log")" "board --all --records | $(cd "$home" && pwd -P)"
assert_eq "the kept answer is the same" "$again" "$data"

assert_eq "no error after a good run" "$(jget "$data" 'd["error"]')" ""
assert_contains "read_at is a local ISO time to the second" \
  "$(jget "$data" '__import__("re").sub("[0-9]", "9", d["read_at"])')" "9999-99-99T99:99:99"
assert_eq "projects in order" "$(jget "$data" '",".join(p["name"] for p in d["projects"])')" \
  "fancy-chat,staff-engineer-plugin,gone"
p0='d["projects"][0]'
assert_eq "path, epics, tasks, older of the first project" \
  "$(jget "$data" "'|'.join(str($p0[k]) for k in ('path', 'epics', 'tasks', 'older', 'error'))")" \
  "/Users/x/fancy-chat|2|3|8|"
assert_eq "six cards, columns as printed" "$(jget "$data" "','.join(c['column'] for c in $p0['cards'])")" \
  "idea,prioritised,ready,progress,review,done"
assert_eq "the idea card has an empty task" \
  "$(jget "$data" "'|'.join($p0['cards'][0][k] for k in ('column', 'epic', 'task', 'note'))")" \
  "idea|ship||promote a merged change through each environment"
assert_eq "the no-epic card has an empty epic" \
  "$(jget "$data" "'|'.join($p0['cards'][3][k] for k in ('column', 'epic', 'task', 'note'))")" \
  "progress||context-hygiene|2 of 5 steps done"
assert_eq "an empty note stays empty" "$(jget "$data" "$p0['cards'][5]['note']")" ""
assert_eq "the second project is empty" \
  "$(jget "$data" "'|'.join(str(d['projects'][1][k]) for k in ('epics', 'tasks', 'older', 'error', 'cards'))")" \
  "0|0|0||[]"
assert_eq "an unreadable project carries its reason" \
  "$(jget "$data" "'|'.join(str(d['projects'][2][k]) for k in ('name', 'path', 'error', 'cards'))")" \
  "gone|/Users/x/gone|could not be read|[]"

# --- refusals ---
assert_eq "POST is refused" "$(status -X POST "$base/data")" "405"
assert_eq "PUT is refused" "$(status -X PUT "$base/data")" "405"
assert_eq "DELETE is refused" "$(status -X DELETE "$base/data")" "405"
assert_contains "the refusal says not allowed" "$(get -X POST "$base/data")" '{"error": "not allowed"}'
assert_eq "a foreign Host is refused" "$(status -H 'Host: evil.example' "$base/data")" "403"
assert_eq "a foreign Host is refused on the stream" "$(status -H 'Host: evil.example' "$base/events")" "403"
assert_eq "localhost is accepted" "$(status -H "Host: localhost:$port" "$base/ping")" "200"
assert_eq "an unknown path is 404" "$(status "$base/nope")" "404"
assert_eq "the server's own source is not served" "$(status "$base/server.py")" "404"

# --- headers and the page files ---
for path in / /data; do
  headers=$(get -D - -o /dev/null "$base$path" | tr -d '\r')
  assert_contains "$path: nosniff" "$headers" "X-Content-Type-Options: nosniff"
  assert_contains "$path: no framing" "$headers" "X-Frame-Options: DENY"
  assert_contains "$path: no referrer" "$headers" "Referrer-Policy: no-referrer"
  assert_contains "$path: not cached" "$headers" "Cache-Control: no-store"
  assert_contains "$path: content security policy" "$headers" \
    "Content-Security-Policy: default-src 'none'; script-src 'self'; style-src 'self'; connect-src 'self'; base-uri 'none'; form-action 'none'"
done

typed() { curl -s -m 5 -o /dev/null -w '%{http_code} %{content_type}' "$1"; }
assert_contains "/ is HTML" "$(typed "$base/")" "200 text/html"
assert_contains "/app.js is JavaScript" "$(typed "$base/app.js")" "200 text/javascript"
assert_contains "/style.css is CSS" "$(typed "$base/style.css")" "200 text/css"
page=$(get "$base/")
assert_contains "the page has its title" "$page" "<title>Board</title>"
assert_not_contains "index.html asks nothing of http" "$page" "http://"
assert_not_contains "index.html asks nothing of https" "$page" "https://"
assert_not_contains "app.js never sets innerHTML" "$(get "$base/app.js")" "innerHTML"
assert_eq "nothing is logged per request" "$(cat "$tmpdir/server-$port.out")" ""

# --- the two changes the page may make: a new idea, and an idea's priority ---
proj="$tmpdir/proj"
mkdir -p "$proj"
proj=$(cd "$proj" && pwd -P)
wlog="$tmpdir/writes.log"
refuse="$tmpdir/refuse"
writer="$tmpdir/se-writer"
cat > "$writer" <<EOF
#!/bin/bash
if [ "\$2" = "--all" ]; then
  echo read >> "$tmpdir/reads.log"
  printf 'META\tproj\t%s\t1\t0\n' "$proj"
  printf 'ERROR\t%s\tcould not be read\n' "$tmpdir"
  exit 0
fi
if [ -e "$refuse" ]; then echo "noise" >&2; echo "se board \$2: refused" >&2; exit 1; fi
printf '%s|%s\n' "\$*" "\$(pwd -P)" >> "$wlog"
EOF
chmod +x "$writer"
: > "$wlog"
: > "$tmpdir/reads.log"
wport=$(freeport)
wbase="http://127.0.0.1:$wport"
fake_was=$fake
fake=$writer
start "$wport" || cat "$tmpdir/server-$wport.out"
fake=$fake_was
writer_pid=$started_pid

post() { # path json [origin] [content type] -> "status body"
  local origin=${3-$wbase} ctype=${4-application/json}
  curl -s -m 10 -o "$tmpdir/post.out" -w '%{http_code} ' -X POST \
    ${origin:+-H "Origin: $origin"} ${ctype:+-H "Content-Type: $ctype"} --data-binary "$2" "$wbase$1"
  cat "$tmpdir/post.out"
}
# The JSON is never written inside "$( )": bash 3.2 brace-expands {a, b} there
# into two commands, and two equal refusals would then pass as "got" and "want".
posted() { # desc want path json [origin] [content type]
  local desc=$1 want=$2 out
  shift 2
  out=$(post "$@")
  assert_eq "$desc" "$out" "$want"
}
reads() { wc -l < "$tmpdir/reads.log" | tr -d ' '; }
changes() { wc -l < "$wlog" | tr -d ' '; }
done_ok='200 {"ok": true}'

get "$wbase/data" >/dev/null
get "$wbase/data" >/dev/null
assert_eq "two reads inside a minute run se once" "$(reads)" "1"
posted "a new idea is accepted" "$done_ok" /add "{\"project\": \"$proj\", \"text\": \"  A new \\t idea \"}"
assert_eq "se adds it inside that project, as one line of text" "$(tail -1 "$wlog")" "board add -- A new idea|$proj"
get "$wbase/data" >/dev/null
assert_eq "the next read after a change is a fresh one" "$(reads)" "2"
posted "a move to Prioritised is accepted" "$done_ok" /move "{\"project\": \"$proj\", \"epic\": \"ship\", \"to\": \"prioritised\"}"
assert_eq "se prioritises that epic" "$(tail -1 "$wlog")" "board prioritise ship|$proj"
posted "a move back to Idea is accepted" "$done_ok" /move "{\"project\": \"$proj\", \"epic\": \"ship\", \"to\": \"idea\"}"
assert_eq "se takes the priority off" "$(tail -1 "$wlog")" "board deprioritise ship|$proj"
good="{\"project\": \"$proj\", \"text\": \"x\"}"
posted "localhost as the origin is accepted" "$done_ok" /add "$good" "http://localhost:$wport"
a200=$(printf 'a%.0s' $(seq 200))
posted "an idea of 200 characters is accepted" "$done_ok" /add "{\"project\": \"$proj\", \"text\": \"$a200\"}"
assert_eq "and reaches se whole" "$(tail -1 "$wlog")" "board add -- $a200|$proj"
posted "an idea with details is accepted" "$done_ok" /add "{\"project\": \"$proj\", \"text\": \"T\", \"details\": \"Why it matters\"}"
assert_eq "se gets the details before the idea" "$(tail -1 "$wlog")" "board add --details Why it matters -- T|$proj"
d2000=$a200$a200$a200$a200$a200$a200$a200$a200$a200$a200
posted "details of 2000 characters are accepted" "$done_ok" /add "{\"project\": \"$proj\", \"text\": \"T\", \"details\": \"$d2000\"}"
written=$(changes)
assert_eq "seven changes reached se" "$written" "7"

posted "another site's page is refused" '403 {"error": "wrong origin"}' /add "$good" "http://evil.example"
posted "the right name on the wrong port is refused" '403 {"error": "wrong origin"}' /add "$good" "http://127.0.0.1:1"
posted "no origin at all is refused" '403 {"error": "wrong origin"}' /add "$good" ""
posted "a form post is refused" '415 {"error": "send JSON"}' /add "$good" "$wbase" "text/plain"
assert_eq "a foreign Host is refused on a change" \
  "$(status -X POST -H 'Host: evil.example' -H "Origin: $wbase" -H 'Content-Type: application/json' --data-binary "$good" "$wbase/add")" "403"
assert_eq "no preflight is answered" "$(status -X OPTIONS -H "Origin: http://evil.example" "$wbase/add")" "405"
assert_eq "PUT is no change" "$(status -X PUT -H "Origin: $wbase" -H 'Content-Type: application/json' --data-binary "$good" "$wbase/add")" "405"
unknown='400 {"error": "unknown project"}'
posted "a folder the board does not list is refused" "$unknown" /add "{\"project\": \"$home\", \"text\": \"x\"}"
posted "a project that could not be read is refused" "$unknown" /add "{\"project\": \"$tmpdir\", \"text\": \"x\"}"
posted "no project is refused" "$unknown" /add '{"text": "x"}'
length='400 {"error": "an idea is 1 to 200 characters"}'
posted "an empty idea is refused" "$length" /add "{\"project\": \"$proj\", \"text\": \"  \"}"
posted "an idea that is not text is refused" "$length" /add "{\"project\": \"$proj\", \"text\": [\"x\"]}"
posted "an idea of 201 characters is refused" "$length" /add "{\"project\": \"$proj\", \"text\": \"a$a200\"}"
moved='400 {"error": "only an idea can be moved, and only to or from Prioritised"}'
posted "a path as the epic is refused" "$moved" /move "{\"project\": \"$proj\", \"epic\": \"../x\", \"to\": \"idea\"}"
posted "an option as the epic is refused" "$moved" /move "{\"project\": \"$proj\", \"epic\": \"--all\", \"to\": \"idea\"}"
posted "a move to a worked-out column is refused" "$moved" /move "{\"project\": \"$proj\", \"epic\": \"ship\", \"to\": \"done\"}"
posted "a move with no epic is refused" "$moved" /move "{\"project\": \"$proj\", \"to\": \"idea\"}"
posted "a column that is not text is refused" "$moved" /move "{\"project\": \"$proj\", \"epic\": \"ship\", \"to\": [\"idea\"]}"
posted "an idea with a control character is refused" "$length" /add "{\"project\": \"$proj\", \"text\": \"a\\u0000b\"}"
posted "an idea with half a character is refused" "$length" /add "{\"project\": \"$proj\", \"text\": \"a\\ud800b\"}"
# A length no browser sends: the byte 0xB2 reads as the digit "²".
raw=$(python3 -c '
import socket, sys
s = socket.create_connection(("127.0.0.1", int(sys.argv[1])), 5)
s.sendall(b"POST /add HTTP/1.0\r\nHost: 127.0.0.1:" + sys.argv[1].encode() + b"\r\nContent-Length: \xb2\r\n\r\n")
print(s.recv(64).decode("latin-1").split("\r\n")[0])' "$wport" 2>&1)
assert_eq "a length that is no number still gets an answer" "$raw" "HTTP/1.0 403 Forbidden"
posted "a body that is not JSON is refused" '400 {"error": "not a JSON object"}' /add 'project=x'
posted "a JSON list is refused" '400 {"error": "not a JSON object"}' /add '["x"]'
detailed='400 {"error": "details are at most 2000 characters"}'
posted "details of 2001 characters are refused" "$detailed" /add "{\"project\": \"$proj\", \"text\": \"T\", \"details\": \"a$d2000\"}"
posted "details that are not text are refused" "$detailed" /add "{\"project\": \"$proj\", \"text\": \"T\", \"details\": 7}"
posted "details with a control character are refused" "$detailed" /add "{\"project\": \"$proj\", \"text\": \"T\", \"details\": \"a\\u0000b\"}"
posted "a body over 16 KB is refused" '413 {"error": "too large"}' /add "{\"project\": \"$proj\", \"text\": \"$(printf 'a%.0s' $(seq 20000))\"}"
assert_eq "none of the refusals reached se" "$(changes)" "$written"
: > "$refuse"
posted "what se refuses comes back in its own words" '400 {"error": "se board add: refused"}' /add "$good"
rm "$refuse"
assert_eq "a change path is not readable" "$(status "$wbase/add")" "404"
kill "$writer_pid" 2>/dev/null
wait "$writer_pid" 2>/dev/null

# --- ids, rank, waves, sessions and the card panel ---
# Records are written with "~" for the tab `se` puts between fields.
cdir="$tmpdir/cards"
mkdir -p "$cdir/proj"
cproj=$(cd "$cdir/proj" && pwd -P)
tr '~' '\t' > "$cdir/all.records" <<EOF
META~proj~$cproj~3~2
CARD~idea~ship~~a rough one~SE-007~hand
NEXT~SE-007~wait~nothing until you prioritise it
CARD~prioritised~knowledge~~plan started~SE-004~work
NEXT~SE-004~plan~write its test plan
CARD~progress~board~drive~4 of 9 steps done~SE-002~work
NEXT~SE-002~build~carry on with wave 2
WAVE~SE-002~1~3~3
WAVE~SE-002~2~1~2~The page works from cards
SESSION~SE-002~1a2b3c4d-5e6f-7788~/Users/x/wt/drive
CARD~review~cloud~thing~pull request 9~~work
CARD~idea~old-idea~~five fields
CARD~prioritised~old-next~~five fields
CARD~ready~environments~agent-slices~five fields
CARD~idea~old~task-idea~five fields
ERROR~$cdir~could not be read
EOF
tr '~' '\t' > "$cdir/card.records" <<'EOF'
CARD~progress~board~drive~4 of 9 steps done~SE-002~work
NEXT~SE-002~build~carry on with wave 2
SESSION~SE-002~1a2b3c4d-5e6f-7788~/Users/x/wt/drive
TITLE~The board drives the work
IDEA~Start work from a card.
IDEA~A card shows everything.
WAVE~SE-002~0~1~1
WAVE~SE-002~1~2~2~Card ids, and one card per idea
WAVE~SE-002~2~0~1
STEP~~-~a loose step
STEP~0~x~get ready
STEP~1~x~a short id on every card
STEP~1~x~ids on the page
STEP~2~-~card panel
FILES~- change `board/app.js`
FILES~- create tests/x.sh
TEST~The panel opens
PR~31~OPEN~https://github.com/o/r/pull/31
LINK~https://github.com/o/r/blob/worktree-drive/
DECISION~docs/decisions/a.md~Cards get short ids
DTEXT~docs/decisions/a.md~Names are long.
DTEXT~docs/decisions/a.md~An id is given once.
DECISION~docs/decisions/b.md~A wave is a sub-card
DOC~docs/architecture/board.md
TESTFILE~tests/test-se-board-cards.sh
EOF
tr '~' '\t' > "$cdir/epic.records" <<'EOF'
CARD~epic~board~~2 tasks~SE-010~work
NEXT~SE-010~none~finished
TASK~SE-011~drive~done~merged
TASK~SE-012~rank~ready~3 steps
TITLE~The board
PR~7~MERGED~
EOF
cat > "$cdir/se" <<'EOF'
#!/bin/bash
d=$(dirname "$0")
if [ "$2" = "--all" ]; then echo read >> "$d/reads.log"; cat "$d/all.records"; exit 0; fi
printf '%s|%s\n' "$*" "$(pwd -P)" >> "$d/calls.log"
if [ -e "$d/refuse-$2" ]; then echo "noise" >&2; echo "se board $2: no card W-099 here (se board lists them)" >&2; exit 1; fi
if [ "$2" = card ]; then
  case "$4" in SE-010) f=epic ;; SE-020) f=shaped ;; SE-030) f=words ;; SE-031) f=unworded ;; SE-040) f=prose ;; SE-041) f=bracket ;; *) f=card ;; esac
  cat "$d/$f.records"
fi
EOF
chmod +x "$cdir/se"
: > "$cdir/calls.log"
: > "$cdir/reads.log"
wport=$(freeport)
wbase="http://127.0.0.1:$wport"
fake=$cdir/se
start "$wport" || cat "$tmpdir/server-$wport.out"
fake=$fake_was
cards_pid=$started_pid

same_json() { # desc got-json want-json
  local got want
  got=$(printf '%s' "$2" | python3 -c 'import json, sys; print(json.dumps(json.load(sys.stdin), sort_keys=True))' 2>&1)
  want=$(printf '%s' "$3" | python3 -c 'import json, sys; print(json.dumps(json.load(sys.stdin), sort_keys=True))' 2>&1)
  assert_eq "$1" "$got" "$want"
}
calls() { cat "$cdir/calls.log"; }

data=$(get "$wbase/data")
c='d["projects"][0]["cards"]'
assert_eq "/data carries each card's id and who set its column" \
  "$(jget "$data" "','.join(x['id'] + ':' + x['by'] for x in $c)")" \
  "SE-007:hand,SE-004:work,SE-002:work,:work,:hand,:hand,:work,:work"
same_json "/data carries next, waves and session" "$(jget "$data" "__import__('json').dumps($c[2])")" \
  '{"column": "progress", "epic": "board", "task": "drive", "note": "4 of 9 steps done", "id": "SE-002", "by": "work",
    "next": {"key": "build", "text": "carry on with wave 2"},
    "waves": [{"n": 1, "done": 3, "total": 3, "title": ""}, {"n": 2, "done": 1, "total": 2, "title": "The page works from cards"}],
    "session": {"id": "1a2b3c4d-5e6f-7788", "path": "/Users/x/wt/drive"}}'
same_json "an old five-field card still parses" "$(jget "$data" "__import__('json').dumps($c[4])")" \
  '{"column": "idea", "epic": "old-idea", "task": "", "note": "five fields", "id": "", "by": "hand",
    "next": null, "waves": [], "session": null}'
same_json "a card gets only its own lines" "$(jget "$data" "__import__('json').dumps([$c[1]['next'], $c[1]['waves'], $c[1]['session']])")" \
  '[{"key": "plan", "text": "write its test plan"}, [], null]'

enc() { python3 -c 'import sys, urllib.parse; print(urllib.parse.quote(sys.argv[1], safe=""))' "$1"; }
qproj=$(enc "$cproj")
card=$(get "$wbase/card?project=$qproj&id=SE-002")
assert_eq "se is asked for that card inside its project" "$(calls)" "board card --records SE-002|$cproj"
want_card='{"id": "SE-002", "column": "progress", "epic": "board", "task": "drive", "note": "4 of 9 steps done", "by": "work",
  "title": "The board drives the work",
  "next": {"key": "build", "text": "carry on with wave 2"},
  "session": {"id": "1a2b3c4d-5e6f-7788", "path": "/Users/x/wt/drive"},
  "idea": [{"kind": "text", "text": "Start work from a card. A card shows everything."}],
  "tasks": [],
  "waves": [
    {"n": 0, "done": 1, "total": 1, "title": "", "steps": [{"done": true, "text": "get ready", "verify": "", "note": ""}]},
    {"n": 1, "done": 2, "total": 2, "title": "Card ids, and one card per idea", "steps": [{"done": true, "text": "a short id on every card", "verify": "", "note": ""}, {"done": true, "text": "ids on the page", "verify": "", "note": ""}]},
    {"n": 2, "done": 0, "total": 1, "title": "", "steps": [{"done": false, "text": "card panel", "verify": "", "note": ""}]}],
  "steps": [{"done": false, "text": "a loose step", "verify": "", "note": ""}],
  "plain": [], "checks": [],
  "files": [{"path": "board/app.js", "kind": "changed"}, {"path": "tests/x.sh", "kind": "new"}],
  "filesText": [{"kind": "list", "items": ["change `board/app.js`", "create tests/x.sh"]}],
  "tests": [{"kind": "text", "text": "The panel opens"}],
  "decisions": [
    {"path": "docs/decisions/a.md", "title": "Cards get short ids", "text": [{"kind": "text", "text": "Names are long. An id is given once."}]},
    {"path": "docs/decisions/b.md", "title": "A wave is a sub-card", "text": []}],
  "docs": ["docs/architecture/board.md"],
  "testFiles": ["tests/test-se-board-cards.sh"],
  "pr": {"number": 31, "state": "OPEN", "url": "https://github.com/o/r/pull/31"},
  "link": "https://github.com/o/r/blob/worktree-drive/"}'
same_json "/card maps every record" "$card" "$want_card"
same_json "/card of an epic lists its tasks; what is absent stays empty" "$(get "$wbase/card?project=$qproj&id=SE-010")" \
  '{"id": "SE-010", "column": "epic", "epic": "board", "task": "", "note": "2 tasks", "by": "work", "title": "The board",
    "next": {"key": "none", "text": "finished"}, "session": null, "idea": [],
    "tasks": [{"id": "SE-011", "task": "drive", "column": "done", "note": "merged"}, {"id": "SE-012", "task": "rank", "column": "ready", "note": "3 steps"}],
    "waves": [], "steps": [], "plain": [], "checks": [], "files": [], "filesText": [], "tests": [], "decisions": [], "docs": [], "testFiles": [],
    "pr": {"number": 7, "state": "MERGED", "url": ""}, "link": null}'


# The panel gets paragraphs, lists and the parts of a step, not source lines.
tr '~' '\t' > "$cdir/shaped.records" <<'EOF'
CARD~progress~board~shape~1 of 3 steps done~SE-020~work
WAVE~SE-020~1~1~2
STEP~1~x~1. (built 2026-12-29, suite 1004 → 1053 (all green)) se board prints one project → verify: a task lands -> verify: once
STEP~1~-~2. card panel
STEP~~-~(never closed (half a pair ->  verify:  b
STEP~~-~say (why) later
FILES~| Path | Create / change | Why |
FILES~|------|:---------------:|-----|
FILES~| scripts/se | change | board verb |
FILES~  | board/app.js |  | the page |
TEST~A paragraph wrapped by hand
TEST~at a narrow width.
TEST~
TEST~The second paragraph.
TEST~- an item that runs on
TEST~  onto a second line
TEST~* another item
TEST~
TEST~10. an item after a gap
TEST~
TEST~Words after the list.
DECISION~docs/decisions/c.md~Shaped
DTEXT~docs/decisions/c.md~**Decided.** One thing
DTEXT~docs/decisions/c.md~and `no_other`.
DTEXT~docs/decisions/c.md~**Why.** Because.
DTEXT~docs/decisions/c.md~### What it costs
DTEXT~docs/decisions/c.md~Little.
EOF
shaped=$(get "$wbase/card?project=$qproj&id=SE-020")
shaped_part() { jget "$shaped" "__import__('json').dumps(d$1)"; }
same_json "a table gives one item per row, without its header" "$(shaped_part "['filesText']")" \
  '[{"kind": "list", "items": ["scripts/se · change · board verb", "board/app.js · the page"]}]'
same_json "wrapped lines join, gaps split, and a list runs over a gap" "$(shaped_part "['tests']")" \
  '[{"kind": "text", "text": "A paragraph wrapped by hand at a narrow width."},
    {"kind": "text", "text": "The second paragraph."},
    {"kind": "list", "items": ["an item that runs on onto a second line", "another item", "an item after a gap"]},
    {"kind": "text", "text": "Words after the list."}]'
same_json "a bold label and a heading start their own paragraphs" "$(shaped_part "['decisions'][0]['text']")" \
  '[{"kind": "text", "text": "**Decided.** One thing and `no_other`."},
    {"kind": "text", "text": "**Why.** Because."},
    {"kind": "text", "text": "**What it costs**"},
    {"kind": "text", "text": "Little."}]'
same_json "a step gives up its note and its verify clause" "$(shaped_part "['waves'][0]['steps']")" \
  '[{"done": true, "text": "1. se board prints one project", "note": "built 2026-12-29, suite 1004 → 1053 (all green)",
     "verify": "a task lands -> verify: once"},
    {"done": false, "text": "2. card panel", "note": "", "verify": ""}]'
same_json "unbalanced or later parentheses are no note" "$(shaped_part "['steps']")" \
  '[{"done": false, "text": "(never closed (half a pair", "note": "", "verify": "b"},
    {"done": false, "text": "say (why) later", "note": "", "verify": ""}]'

# The owner's reading of a plan: its plain words, its checks, its files by name.
tr '~' '\t' > "$cdir/words.records" <<'EOF'
CARD~ready~board~words~3 steps~SE-030~work
PLAIN~You will see what changes.
PLAIN~Nothing else does.
PLAIN~
PLAIN~The card will say so.
TEST~Level: through the command line.
TEST~- An idea is still there
TEST~  after a restart.
TEST~  - how: restart the server
TEST~    against a fixture
TEST~  more of the how
TEST~* The card says **what** changes.
TEST~Prose between the items.
TEST~  indented after prose
TEST~10. Nothing is lost.
TEST~
TEST~## A heading
TEST~| not | a check |
FILES~| File | Change | Why |
FILES~|------|--------|-----|
FILES~| scripts/se | change | board verb: view |
FILES~| `board/a.js`, board/b.css, README.md. | create | a new page |
FILES~| docs/decisions/2026-12-29-*.md | create (3) | the decisions |
FILES~
FILES~- `floor.sh` (create): lays the tiles.
FILES~- change `board/app.js`
FILES~- src/app.js: change the handler
FILES~- `lib/c.py` — edited, so that it can create cards
FILES~- lib/d.py: the reader, e.g. of records
FILES~- floor.sh (change): again
FILES~
FILES~Prose about other/things.py that is no row.
EOF
words=$(get "$wbase/card?project=$qproj&id=SE-030")
words_part() { jget "$words" "__import__('json').dumps(d$1)"; }
same_json "/card shapes the plain words" "$(words_part "['plain']")" \
  '[{"kind": "text", "text": "You will see what changes. Nothing else does."},
    {"kind": "text", "text": "The card will say so."}]'
same_json "/card gives each top-level item as a check, without the how-to" "$(words_part "['checks']")" \
  '["An idea is still there after a restart.", "The card says **what** changes.", "Nothing is lost."]'
same_json "/card gives each file by name, new or changed" "$(words_part "['files']")" \
  '[{"path": "scripts/se", "kind": "changed"},
    {"path": "board/a.js", "kind": "new"}, {"path": "board/b.css", "kind": "new"}, {"path": "README.md", "kind": "new"},
    {"path": "docs/decisions/2026-12-29-*.md", "kind": "new"},
    {"path": "floor.sh", "kind": "new"},
    {"path": "board/app.js", "kind": "changed"},
    {"path": "src/app.js", "kind": "changed"},
    {"path": "lib/c.py", "kind": "changed"},
    {"path": "lib/d.py", "kind": ""}]'
tr '~' '\t' > "$cdir/unworded.records" <<'EOF'
CARD~ready~board~older~3 steps~SE-031~work
TEST~- An item of an older plan.
EOF
assert_eq "/card: a plan without plain words has no checks" \
  "$(jget "$(get "$wbase/card?project=$qproj&id=SE-031")" "[d['checks'], d['plain'], len(d['tests'])]")" "[[], [], 1]"

# A files section written as prose: its backticked paths are the files.
tr '~' '\t' > "$cdir/prose.records" <<'EOF'
CARD~ready~board~prose~3 steps~SE-040~work
FILES~`PRINCIPLES.md`, `skills/plan/SKILL.md`, `agents/explainer.md`,
FILES~`agents/builder.md`, `agents/inquisitor.md` (cases-only mode),
FILES~`agents/staff-reviewer.md` and `skills/review/SKILL.md` (one line each),
FILES~`agents/peer.md` (new), `skills/pr/SKILL.md`, `skills/check-sins/SKILL.md`
FILES~(cases mode), `skills/setup/SKILL.md` (where the folder lives; `facts` makes
FILES~it and its ignore entry), `scripts/se` (`cases`), `scripts/facts` (new; the
FILES~hook is its `hook` verb, so there is no separate hook script),
FILES~`hooks/hooks.json`, `tests/`, `README.md`, `CHANGELOG.md`, `docs/decisions/`.
EOF
same_json "/card reads the files of a prose section from its backticks" \
  "$(jget "$(get "$wbase/card?project=$qproj&id=SE-040")" "__import__('json').dumps(d['files'])")" \
  '[{"path": "PRINCIPLES.md", "kind": ""}, {"path": "skills/plan/SKILL.md", "kind": ""},
    {"path": "agents/explainer.md", "kind": ""}, {"path": "agents/builder.md", "kind": ""},
    {"path": "agents/inquisitor.md", "kind": ""}, {"path": "agents/staff-reviewer.md", "kind": ""},
    {"path": "skills/review/SKILL.md", "kind": ""}, {"path": "agents/peer.md", "kind": "new"},
    {"path": "skills/pr/SKILL.md", "kind": ""}, {"path": "skills/check-sins/SKILL.md", "kind": ""},
    {"path": "skills/setup/SKILL.md", "kind": ""}, {"path": "scripts/se", "kind": ""},
    {"path": "scripts/facts", "kind": "new"}, {"path": "hooks/hooks.json", "kind": ""},
    {"path": "tests/", "kind": ""}, {"path": "README.md", "kind": ""},
    {"path": "CHANGELOG.md", "kind": ""}, {"path": "docs/decisions/", "kind": ""}]'
tr '~' '\t' > "$cdir/bracket.records" <<'EOF'
CARD~ready~board~bracket~3 steps~SE-041~work
FILES~The reader in `lib/c.py`(changed) and `lib/d.py` (the new one).
EOF
bracket=$(get "$wbase/card?project=$qproj&id=SE-041")
same_json "/card: a (changed) bracket marks its file, another first word marks nothing" \
  "$(jget "$bracket" "__import__('json').dumps(d['files'])")" \
  '[{"path": "lib/c.py", "kind": "changed"}, {"path": "lib/d.py", "kind": ""}]'

: > "$cdir/calls.log"
asked() { get -w ' %{http_code}' "$wbase/card?$1"; }
assert_eq "/card: an unlisted folder is refused" "$(asked "project=$(enc "$home")&id=SE-002")" '{"error": "unknown project"} 400'
assert_eq "/card: an unreadable project is refused" "$(asked "project=$(enc "$cdir")&id=SE-002")" '{"error": "unknown project"} 400'
assert_eq "/card: no project is refused" "$(asked "id=SE-002")" '{"error": "unknown project"} 400'
long_id=SE-$(printf '1%.0s' $(seq 197))
for bad in "..%2Fx" "SE-1%3Bls" "" "$long_id" "SE-1%0A" "--all"; do
  assert_eq "/card: id '${bad:0:12}' is refused" "$(asked "project=$qproj&id=$bad")" '{"error": "not a card id"} 400'
done
assert_eq "/card: a foreign Host is refused" "$(status -H 'Host: evil.example' "$wbase/card?project=$qproj&id=SE-002")" "403"
assert_eq "none of those ran se" "$(calls)" ""
: > "$cdir/refuse-card"
assert_eq "/card: what se says comes back" "$(asked "project=$qproj&id=W-099")" \
  '{"error": "se board card: no card W-099 here (se board lists them)"} 400'
rm "$cdir/refuse-card"
assert_eq "a query on another path changes nothing" "$(status "$wbase/data?x=1")" "200"

: > "$cdir/calls.log"
rank="{\"project\": \"$cproj\", \"id\": \"SE-004\", \"place\": 2}"
posted "/rank: another site's page is refused" '403 {"error": "wrong origin"}' /rank "$rank" "http://evil.example"
posted "/rank: a form post is refused" '415 {"error": "send JSON"}' /rank "$rank" "$wbase" "text/plain"
posted "/rank: an unlisted project is refused" "$unknown" /rank "{\"project\": \"$home\", \"id\": \"SE-004\", \"place\": 2}"
placed='400 {"error": "a place is a number from 1 to 999"}'
for bad in 0 1000 '"2"' true 1.5 null; do
  posted "/rank: place $bad is refused" "$placed" /rank "{\"project\": \"$cproj\", \"id\": \"SE-004\", \"place\": $bad}"
done
posted "/rank: no place is refused" "$placed" /rank "{\"project\": \"$cproj\", \"id\": \"SE-004\"}"
for bad in '"../x"' '"SE-1;ls"' '""' 7 "\"$long_id\""; do
  posted "/rank: id ${bad:0:12} is refused" '400 {"error": "not a card id"}' /rank "{\"project\": \"$cproj\", \"id\": $bad, \"place\": 1}"
done
assert_eq "no refused rank ran se" "$(calls)" ""

get "$wbase/data" >/dev/null
before=$(wc -l < "$cdir/reads.log" | tr -d ' ')
posted "/rank is accepted" "$done_ok" /rank "$rank"
assert_eq "se ranks it inside that project" "$(calls)" "board rank SE-004 2|$cproj"
get "$wbase/data" >/dev/null
assert_eq "the read after a rank is a fresh one" "$(wc -l < "$cdir/reads.log" | tr -d ' ')" "$((before + 1))"
: > "$cdir/refuse-rank"
posted "/rank: what se refuses comes back" '400 {"error": "se board rank: no card W-099 here (se board lists them)"}' /rank "$rank"
rm "$cdir/refuse-rank"

: > "$cdir/calls.log"
posted "a move with a place is accepted" "$done_ok" /move "{\"project\": \"$cproj\", \"epic\": \"ship\", \"to\": \"prioritised\", \"place\": 3}"
assert_eq "se prioritises, then ranks" "$(calls)" "board prioritise ship|$cproj
board rank ship 3|$cproj"
: > "$cdir/calls.log"
posted "a move without a place is accepted" "$done_ok" /move "{\"project\": \"$cproj\", \"epic\": \"ship\", \"to\": \"prioritised\"}"
assert_eq "and only prioritises" "$(calls)" "board prioritise ship|$cproj"
: > "$cdir/calls.log"
posted "a move back to Idea ignores a place" "$done_ok" /move "{\"project\": \"$cproj\", \"epic\": \"ship\", \"to\": \"idea\", \"place\": 1}"
assert_eq "and only deprioritises" "$(calls)" "board deprioritise ship|$cproj"
: > "$cdir/calls.log"
posted "a move with a bad place is refused" "$placed" /move "{\"project\": \"$cproj\", \"epic\": \"ship\", \"to\": \"prioritised\", \"place\": 0}"
assert_eq "before anything is moved" "$(calls)" ""
: > "$cdir/refuse-rank"
get "$wbase/data" >/dev/null
before=$(wc -l < "$cdir/reads.log" | tr -d ' ')
posted "a failed rank after a move says why" '400 {"error": "se board rank: no card W-099 here (se board lists them)"}' \
  /move "{\"project\": \"$cproj\", \"epic\": \"ship\", \"to\": \"prioritised\", \"place\": 3}"
get "$wbase/data" >/dev/null
assert_eq "and the move that did happen shows" "$(wc -l < "$cdir/reads.log" | tr -d ' ')" "$((before + 1))"
rm "$cdir/refuse-rank"
kill "$cards_pid" 2>/dev/null
wait "$cards_pid" 2>/dev/null

# --- the stream is how an open page is counted ---
curl -s -N "$base/events" > "$tmpdir/events.out" 2>/dev/null &
watcher=$!
pids="$pids $watcher"
if wait_pages "$base" 1 50; then ok "an open stream counts as one page"; else notok "an open stream counts as one page"; fi
n=0
while [ "$n" -lt 50 ] && ! grep -q '^: ping' "$tmpdir/events.out"; do n=$((n + 1)); sleep 0.1; done
assert_contains "the stream greets at once" "$(cat "$tmpdir/events.out")" ": hello"
assert_eq "it opens by asking for a 1 s retry" "$(head -1 "$tmpdir/events.out")" "retry: 1000"
assert_contains "the stream keeps pinging" "$(cat "$tmpdir/events.out")" ": ping"
kill "$watcher" 2>/dev/null
wait "$watcher" 2>/dev/null
if wait_pages "$base" 0 50; then ok "a closed stream stops counting within 5 s"; else notok "a closed stream stops counting within 5 s"; fi

# --- SIGTERM with a stream open ---
curl -s -N "$base/events" >/dev/null 2>&1 &
watcher=$!
pids="$pids $watcher"
wait_pages "$base" 1 50
kill -TERM "$first"
n=0
while [ "$n" -lt 30 ] && kill -0 "$first" 2>/dev/null; do n=$((n + 1)); sleep 0.1; done
if kill -0 "$first" 2>/dev/null; then
  notok "SIGTERM ends the server within 3 s with a stream open"
else
  wait "$first"
  assert_eq "SIGTERM ends the server cleanly within 3 s with a stream open" "$?" "0"
fi

# --- a failing run (no cache, so each /data runs se again) ---
port=$(freeport)
base="http://127.0.0.1:$port"
export SE_BOARD_CACHE_SECONDS=0
start "$port" || cat "$tmpdir/server-$port.out"
unset SE_BOARD_CACHE_SECONDS

: > "$broken"
data=$(get "$base/data")
assert_eq "failing from the start: no projects" "$(jget "$data" 'd["projects"]')" "[]"
assert_contains "failing from the start: says why" "$(jget "$data" 'd["error"]')" "fixture broke"
assert_eq "a failing run still answers 200" "$(status "$base/data")" "200"

rm "$broken"
data=$(get "$base/data")
assert_eq "a good run clears the error" "$(jget "$data" 'd["error"]')" ""
: > "$broken"
data=$(get "$base/data")
assert_contains "a later failure is reported" "$(jget "$data" 'd["error"]')" "fixture broke"
assert_eq "and keeps the last good projects" "$(jget "$data" '",".join(p["name"] for p in d["projects"])')" \
  "fancy-chat,staff-engineer-plugin,gone"


# --- se board open / stop: the real se and the real server ---
# Fake openers come first on PATH, so no real window can appear.
unset CLAUDE_CODE_REMOTE
se="$root/scripts/se"
export HOME="$home"
export SE_HOME="$tmpdir/se-home"
fakebin="$tmpdir/fakebin"
mkdir -p "$fakebin" "$tmpdir/nowhere"
openlog="$tmpdir/open.log"
curlpids="$tmpdir/curl.pids"
connect="$tmpdir/connect" # while it exists, the "window" connects after 1 s
: > "$openlog"
: > "$curlpids"
cat > "$fakebin/open" <<EOF
#!/bin/bash
printf '%s\n' "\$*" >> "$openlog"
[ -e "$connect" ] || exit 0
for a in "\$@"; do case "\$a" in http*) url=\$a ;; esac; done
( sleep 1; exec curl -s -N "\${url}events" ) </dev/null >/dev/null 2>&1 &
echo \$! >> "$curlpids"
EOF
cp "$fakebin/open" "$fakebin/xdg-open"
printf '#!/bin/sh\nexit 1\n' > "$fakebin/claude"
chmod +x "$fakebin/open" "$fakebin/xdg-open" "$fakebin/claude"
export PATH="$fakebin:$PATH"

board_ports=""
cleanup_board() {
  # Servers started by `se board open` are nobody's children: ask them who they are.
  for p in $board_ports; do
    bp=$(jget "$(curl -s -m 2 "http://127.0.0.1:$p/ping" 2>/dev/null)" 'd["pid"]')
    [ -z "$bp" ] || kill "$bp" 2>/dev/null
  done
  : > "$tmpdir/stop-reconnect"
  while IFS= read -r p; do kill "$p" 2>/dev/null; done < "$curlpids"
  cleanup
}
trap cleanup_board EXIT

use_port() { # -> a fresh SE_BOARD_PORT, address in $url
  export SE_BOARD_PORT=$(freeport)
  url="http://127.0.0.1:$SE_BOARD_PORT/"
  board_ports="$board_ports $SE_BOARD_PORT"
}
ping_of() { jget "$(get "${url}ping")" "d['$1']"; }
board() { out=$(cd "$tmpdir/nowhere" && "$se" board "$@" 2>"$tmpdir/board.err"); rc=$?; err=$(cat "$tmpdir/board.err"); }
opens() { wc -l < "$openlog" | tr -d ' '; }
gone() { # pid -> true once it has exited
  n=0
  while [ "$n" -lt 50 ]; do
    kill -0 "$1" 2>/dev/null || return 0
    n=$((n + 1))
    sleep 0.1
  done
  return 1
}
close_windows() {
  while IFS= read -r p; do kill "$p" 2>/dev/null; done < "$curlpids"
  : > "$curlpids"
  wait_pages "${url%/}" 0 60
}

# Two projects the common file names.
for name in alpha beta; do
  git init -q "$tmpdir/repos/$name"
done
mkdir -p "$SE_HOME"
( cd "$tmpdir/repos" && printf '%s/alpha\n%s/beta\n' "$(pwd -P)" "$(pwd -P)" ) > "$SE_HOME/projects"

use_port
board open
assert_eq "open with nothing running exits 0" "$rc" "0"
assert_contains "and prints the address" "$out" "board: $url"
assert_eq "the board answers" "$(ping_of app)" "se-board"
assert_eq "one window is opened" "$(opens)" "1"
assert_eq "at the board's address, as a tab in the default browser" "$(cat "$openlog")" "$url"
if [ -f "$SE_HOME/board.log" ]; then ok "board.log is in the home folder"; else notok "board.log is in the home folder"; fi
if [ -e "$SE_HOME/opening" ]; then notok "the opening lock is released"; else ok "the opening lock is released"; fi
pid=$(ping_of pid)
sleep 3
assert_eq "the server outlives the command" "$(ping_of pid)" "$pid"
assert_eq "the server has its own process group" "$(ps -o pgid= -p "$pid" | tr -d ' ')" "$pid"

data=$(get "${url}data")
assert_eq "/data through the real chain names both projects" \
  "$(jget "$data" '",".join(p["name"] for p in d["projects"])')" "alpha,beta"

alpha=$(cd "$tmpdir/repos/alpha" && pwd -P)
send() { # path json -> "body status", through the real se
  curl -s -m 20 -w ' %{http_code}' -X POST -H "Origin: ${url%/}" -H 'Content-Type: application/json' --data-binary "$2" "${url%/}$1"
}
column_of() { # epic -> its column in alpha, read fresh from /data
  jget "$(get "${url}data")" "','.join(c['column'] for c in d['projects'][0]['cards'] if c['epic'] == '$1')"
}
out=$(send /add "{\"project\": \"$alpha\", \"text\": \"Calm colours\"}")
assert_eq "an idea added on the page is accepted" "$out" '{"ok": true} 200'
assert_eq "and is a file in that project" "$(cat "$alpha/.se/epics/calm-colours.md" 2>&1)" "# Calm colours"
assert_eq "and shows under Idea at the next read" "$(column_of calm-colours)" "idea"
out=$(send /move "{\"project\": \"$alpha\", \"epic\": \"calm-colours\", \"to\": \"prioritised\"}")
assert_eq "a move on the page is accepted" "$out" '{"ok": true} 200'
assert_eq "and shows under Prioritised at the next read" "$(column_of calm-colours)" "prioritised"
out=$(send /add "{\"project\": \"$alpha\", \"text\": \"Quiet type\", \"details\": \"Line one.\\r\\nLine two.\"}")
assert_eq "an idea with details is accepted through the real se" "$out" '{"ok": true} 200'
assert_eq "and its details are the paragraph in the file" "$(cat "$alpha/.se/epics/quiet-type.md" 2>&1)" "# Quiet type

Line one.
Line two."
out=$(send /add "{\"project\": \"$alpha\", \"text\": \"calm colours\"}")
assert_eq "the same idea twice is refused in se's words" "$out" \
  "{\"error\": \"se board add: an epic named 'calm-colours' already exists\"} 400"
rm -r "$alpha/.se"

board open
assert_eq "a second open with no page exits 0" "$rc" "0"
assert_eq "and opens a window again" "$(opens)" "2"
assert_eq "with the same single server" "$(ping_of pid)" "$pid"

curl -s -N "${url}events" >/dev/null 2>&1 &
watcher=$!
pids="$pids $watcher"
wait_pages "${url%/}" 1 50
board open
assert_eq "with a page connected open exits 0" "$rc" "0"
assert_eq "and says the board is open" "$out" "the board is already open: $url"
assert_eq "and opens nothing" "$(opens)" "2"
kill "$watcher" 2>/dev/null
wait "$watcher" 2>/dev/null
if wait_pages "${url%/}" 0 60; then ok "the page is gone"; else notok "the page is gone"; fi
board open
assert_eq "after the page closed open opens again" "$(opens)" "3"

# A crash can leave the lock behind.
mkdir "$SE_HOME/opening"
old=$(date -v-60S +%Y%m%d%H%M.%S 2>/dev/null || date -d '60 seconds ago' +%Y%m%d%H%M.%S)
touch -t "$old" "$SE_HOME/opening"
: > "$connect"
board open
assert_eq "a leftover lock does not block" "$(opens)" "4"
if [ -e "$SE_HOME/opening" ]; then notok "the leftover lock is gone"; else ok "the leftover lock is gone"; fi
close_windows

board stop
assert_eq "stop says so" "$out" "board stopped"
assert_eq "stop exits 0" "$rc" "0"
assert_eq "the port no longer answers" "$(status "${url}ping")" "000"
if gone "$pid"; then ok "the server process is gone"; else notok "the server process is gone"; fi
board stop
assert_eq "stop again says it is not running" "$out" "the board is not running"
assert_eq "and exits 0" "$rc" "0"

# --- open from a repository nobody listed adds it ---
cp "$SE_HOME/projects" "$tmpdir/projects.keep"
git init -q "$tmpdir/repos/gamma"
( cd "$tmpdir/repos/gamma" && "$se" board open >/dev/null 2>&1 )
assert_eq "open from an unlisted repository adds it to the common file" \
  "$(tail -1 "$SE_HOME/projects")" "$(cd "$tmpdir/repos/gamma" && pwd -P)"
data=$(get "${url}data")
assert_eq "and the page shows it" \
  "$(jget "$data" '",".join(p["name"] for p in d["projects"])')" "alpha,beta,gamma"
close_windows
board stop
cp "$tmpdir/projects.keep" "$SE_HOME/projects"

# --- two sessions at the same moment ---
: > "$openlog"
( cd "$tmpdir/nowhere" && "$se" board open > "$tmpdir/a.out" 2>&1 ) &
a=$!
( cd "$tmpdir/nowhere" && "$se" board open > "$tmpdir/b.out" 2>&1 ) &
b=$!
wait "$a"; rc_a=$?
wait "$b"; rc_b=$?
assert_eq "both simultaneous opens exit 0" "$rc_a $rc_b" "0 0"
assert_eq "and exactly one window opens" "$(opens)" "1"
assert_contains "one of them reports it already open" \
  "$(cat "$tmpdir/a.out" "$tmpdir/b.out")" "the board is already open: $url"
close_windows
rm "$connect"
board stop

# --- an older board is replaced ---
oldtree="$tmpdir/oldtree"
mkdir -p "$oldtree"
cp -R "$root/board" "$root/.claude-plugin" "$oldtree/"
sed 's/"version": "[^"]*"/"version": "0.0.1"/' "$root/.claude-plugin/plugin.json" > "$oldtree/.claude-plugin/plugin.json"
start_old() {
  python3 "$oldtree/board/server.py" --port "$SE_BOARD_PORT" --se "$se" >"$tmpdir/old.out" 2>&1 &
  old_pid=$!
  pids="$pids $old_pid"
  n=0
  while [ "$n" -lt 50 ] && ! get "${url}ping" >/dev/null 2>&1; do n=$((n + 1)); sleep 0.1; done
}
use_port
start_old
assert_eq "the old board runs" "$(ping_of version)" "0.0.1"
: > "$openlog"
board open
assert_contains "open says it restarted" "$out" "restarted the board (was 0.0.1, now $want_version)"
assert_eq "the board is the new version" "$(ping_of version)" "$want_version"
assert_not_contains "with another pid" "$(ping_of pid)" "$old_pid"
if gone "$old_pid"; then ok "the old server is gone"; else notok "the old server is gone"; fi
board stop

# An open page reconnects to the new server: that window must not be doubled.
start_old
( while [ ! -e "$tmpdir/stop-reconnect" ]; do
    curl -s -N -m 20 "${url}events" >/dev/null 2>&1
    sleep 1
  done ) &
reconnect=$!
pids="$pids $reconnect"
wait_pages "${url%/}" 1 50
: > "$openlog"
board open
assert_contains "a restart under an open page is reported" "$out" "restarted the board (was 0.0.1"
assert_contains "and waits for the page to come back" "$out" "the board is already open: $url"
assert_eq "and opens no second window" "$(opens)" "0"
: > "$tmpdir/stop-reconnect"
board stop

# A window left open while no server runs must count once open starts one.
use_port
rm "$tmpdir/stop-reconnect"
( while [ ! -e "$tmpdir/stop-reconnect" ]; do
    curl -s -N -m 20 "${url}events" >/dev/null 2>&1
    sleep 1
  done ) &
reconnect=$!
pids="$pids $reconnect"
: > "$openlog"
board open
assert_eq "a fresh start under a waiting window finds it" "$out" "the board is already open: $url"
assert_eq "and opens no other" "$(opens)" "0"
: > "$tmpdir/stop-reconnect"
board stop

# --- a newer board is left alone, one whose folder is gone is replaced ---
start_copy() { # tree version
  mkdir -p "$1"
  cp -R "$root/board" "$root/.claude-plugin" "$1/"
  sed "s/\"version\": \"[^\"]*\"/\"version\": \"$2\"/" "$root/.claude-plugin/plugin.json" > "$1/.claude-plugin/plugin.json"
  python3 -B "$1/board/server.py" --port "$SE_BOARD_PORT" --se "$se" >"$tmpdir/copy.out" 2>&1 &
  copy_pid=$!
  pids="$pids $copy_pid"
  n=0
  while [ "$n" -lt 50 ] && ! get "${url}ping" >/dev/null 2>&1; do n=$((n + 1)); sleep 0.1; done
}
use_port
start_copy "$tmpdir/newer" 99.0.0
board open
assert_eq "open under a newer board exits 0" "$rc" "0"
assert_eq "a newer board is not replaced" "$(ping_of pid)" "$copy_pid"
assert_not_contains "and no restart is reported" "$out" "restarted"
board stop

use_port
start_copy "$tmpdir/deleted tree" "$want_version"
board open
assert_eq "the same version from a folder that exists stays" "$(ping_of pid)" "$copy_pid"
rm -rf "$tmpdir/deleted tree/board"
board open
assert_contains "a board whose folder is gone is replaced" "$out" "restarted the board (its folder is gone)"
assert_not_contains "with another pid" "$(ping_of pid)" "$copy_pid"
if gone "$copy_pid"; then ok "the orphaned server is gone"; else notok "the orphaned server is gone"; fi
board stop

# --- something else holds the port ---
use_port
mkdir -p "$tmpdir/foreign"
python3 -m http.server "$SE_BOARD_PORT" --bind 127.0.0.1 --directory "$tmpdir/foreign" >/dev/null 2>&1 &
foreign=$!
pids="$pids $foreign"
n=0
while [ "$n" -lt 50 ] && ! get "$url" >/dev/null 2>&1; do n=$((n + 1)); sleep 0.1; done
: > "$openlog"
for verb in open stop; do
  board "$verb"
  assert_eq "$verb with a foreign program on the port exits 1" "$rc" "1"
  assert_eq "$verb says why" "$err" \
    "se board: port $SE_BOARD_PORT is held by something that is not the board; stop it, or set SE_BOARD_PORT"
  if kill -0 "$foreign" 2>/dev/null; then ok "$verb leaves that program running"; else notok "$verb leaves that program running"; fi
done
assert_eq "and nothing was opened" "$(opens)" "0"

# --- cloud, usage, help ---
use_port
export CLAUDE_CODE_REMOTE=true
board open
unset CLAUDE_CODE_REMOTE
assert_eq "open in a cloud session exits 1" "$rc" "1"
assert_eq "and says what to run instead" "$err" \
  "se board: there is no page in a cloud session; se board prints this project's board"
assert_eq "nothing listens" "$(status "${url}ping")" "000"
assert_eq "nothing was opened" "$(opens)" "0"
board open extra
assert_eq "an extra argument to open exits 2" "$rc" "2"
board stop extra
assert_eq "an extra argument to stop exits 2" "$rc" "2"
help=$("$se" help)
assert_contains "help names open" "$help" "board open"
assert_contains "help names stop" "$help" "board stop"
assert_contains "help names the port setting" "$help" "SE_BOARD_PORT"

# --- se through symlinks, as installed in ~/.local/bin ---
mkdir -p "$tmpdir/linkbin" "$tmpdir/linkmid"
ln -s "$se" "$tmpdir/linkmid/se"
ln -s ../linkmid/se "$tmpdir/linkbin/se"
: > "$connect"
out=$(cd "$tmpdir/nowhere" && PATH="$tmpdir/linkbin:$PATH" se board open 2>&1)
assert_contains "open through a symlink starts the board" "$out" "board: $url"
assert_eq "with the plugin's own version" "$(ping_of version)" "$want_version"
close_windows
rm "$connect"
board stop
assert_eq "stop works outside a repository" "$out" "board stopped"

# --- the pointer on the status view ---
repo="$tmpdir/repos/alpha"
git -C "$repo" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
status_view() { (cd "$repo" && SE_NO_PROMPT=1 SE_COLOR=never "$se" status 2>&1); }
assert_not_contains "no epics, no board line" "$(status_view)" "board:"
mkdir -p "$repo/.se/epics"
printf '# Ship\n' > "$repo/.se/epics/ship.md"
assert_eq "the second line points at the board" "$(status_view | sed -n 2p)" "board: 1 epic(s) → se board"

printf 'RESULT pass=%d fail=%d\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
