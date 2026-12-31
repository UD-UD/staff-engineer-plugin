#!/bin/bash
# Board cloud-link checks: a card whose branch was handed to the cloud says so
# and carries the session's link, in the terminal board and on the page. The
# link is read from the repository's local git config and saved nowhere else.
set -u
unset CLAUDE_CODE_REMOTE SE_CODEX SE_BOARD_CACHE_SECONDS \
  GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL

here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/.." && pwd)"
se="$root/scripts/se"
server="$root/board/server.py"

pass=0
fail=0

ok() { pass=$((pass + 1)); printf 'ok - %s\n' "$1"; }
notok() { fail=$((fail + 1)); printf 'not ok - %s\n' "$1"; }

assert_contains() { # desc haystack needle
  case "$2" in
    *"$3"*) ok "$1" ;;
    *) notok "$1 (missing: $3 / got: $2)" ;;
  esac
}

assert_not_contains() { # desc haystack needle
  case "$2" in
    *"$3"*) notok "$1 (unexpectedly present: $3)" ;;
    *) ok "$1" ;;
  esac
}

assert_eq() { # desc expected actual
  if [ "$2" = "$3" ]; then ok "$1"; else notok "$1 (expected: $2 / got: $3)"; fi
}

for need in python3 curl; do
  if ! command -v "$need" >/dev/null 2>&1; then
    printf 'SKIP - %s not found\n' "$need"
    printf 'RESULT pass=0 fail=0\n'
    exit 0
  fi
done

t=$'\t'
tmpdir=$(mktemp -d)
tmpdir=$(cd "$tmpdir" && pwd -P)
server_pid=""
cleanup() {
  if [ -n "$server_pid" ]; then
    kill "$server_pid" 2>/dev/null
    wait "$server_pid" 2>/dev/null
  fi
  rm -rf "$tmpdir"
}
trap cleanup EXIT
export HOME="$tmpdir/home" SE_HOME="$tmpdir/se-home"
export SE_COLOR=never SE_NO_PROMPT=1 GIT_CONFIG_NOSYSTEM=1
mkdir -p "$HOME" "$tmpdir/fakebin"
printf '#!/bin/sh\nexit 1\n' > "$tmpdir/fakebin/gh"
cp "$tmpdir/fakebin/gh" "$tmpdir/fakebin/claude"
chmod +x "$tmpdir/fakebin/gh" "$tmpdir/fakebin/claude"
export PATH="$tmpdir/fakebin:$PATH"

new_repo() { # dir
  mkdir -p "$1"
  git -C "$1" init -q -b main
  git -C "$1" config user.email test@example.com
  git -C "$1" config user.name Test
  printf '# fixture\n' > "$1/README.md"
  printf 'scratchpad/\n.claude/\n' > "$1/.gitignore"
  git -C "$1" add -A
  git -C "$1" commit -q -m init
}

# A worktree with a committed plan, whose last line may be a Handoff note.
add_planned() { # repo name [heading...]
  local repo=$1 name=$2 wt
  shift 2
  wt="$repo/.claude/worktrees/$name"
  git -C "$repo" worktree add -q -b "worktree-$name" "$wt" main
  mkdir -p "$wt/docs/plan"
  {
    printf '# Plan\n\n## TODO\n\n- [ ] 1. one -> verify: a\n'
    for heading in "$@"; do printf '\n%s\n\nNotes.\n' "$heading"; done
  } > "$wt/docs/plan/worktree-$name.md"
  git -C "$wt" add -A
  git -C "$wt" commit -q -m plan
}

keep() { git -C "$1" config "branch.worktree-$2.secloudsession" "$3"; } # repo name value
board() { (cd "$1" && shift && "$se" board "$@" 2>&1); }          # dir args
of_kind() { printf '%s\n' "$1" | awk -F'\t' -v k="$2" '$1 == k'; } # records kind
without_cloud() { printf '%s\n' "$1" | awk -F'\t' '$1 != "CLOUD"'; }

# The line under a card's row, up to the next card or heading.
under() { # view name
  printf '%s\n' "$1" | awk -v n="$2" '
    on && !/^      / { exit }
    on { print }
    index($0, "  " n " ") { on = 1 }'
}

freeport() {
  python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])'
}
get() { curl -s -m 20 "$@"; }
jget() { # json expr (every expression is a literal written in this file)
  printf '%s' "$1" | python3 -c 'import json, sys; d = json.load(sys.stdin); print(eval(sys.argv[1]))' "$2" 2>/dev/null
}
start() { # se -> sets server_pid and base, waits for /ping
  local port n=0
  port=$(freeport)
  base="http://127.0.0.1:$port"
  python3 "$server" --port "$port" --se "$1" >"$tmpdir/server.out" 2>&1 &
  server_pid=$!
  while [ "$n" -lt 50 ]; do
    get "$base/ping" >/dev/null 2>&1 && return 0
    n=$((n + 1))
    sleep 0.1
  done
  cat "$tmpdir/server.out"
  return 1
}
stop() {
  kill "$server_pid" 2>/dev/null
  wait "$server_pid" 2>/dev/null
  server_pid=""
}
# One card of the /data answer, as JSON, found by project and task.
page_card() { # data project task
  printf '%s' "$1" | python3 -c '
import json, sys
for p in json.load(sys.stdin)["projects"]:
    for c in p["cards"]:
        if p["name"] == sys.argv[1] and c["task"] == sys.argv[2]:
            print(json.dumps(c, sort_keys=True))
' "$2" "$3"
}
cloud_of() { # card-json -> "id|url|date", or "none"
  jget "$1" '"|".join(d["cloud"][k] for k in ("id", "url", "date")) if d.get("cloud") else "none"'
}

# --- the fixture: one project with every kind of card ------------------------
shed="$tmpdir/shed"
new_repo "$shed"
mkdir -p "$shed/.se/epics"
printf '# Garden\n\nThe garden.\n\n## Tasks\n- dated: one\n- back: two\n- plain: three\n- shelved: four\n' \
  > "$shed/.se/epics/garden.md"
add_planned "$shed" dated '### Handoff → cloud, 2026-12-29'
add_planned "$shed" back '### Handoff → cloud, 2026-12-20' '### Handoff → local, 2026-12-21'
add_planned "$shed" plain '### Handoff → cloud, 2026-12-18'
add_planned "$shed" shelved '### Handoff → cloud, 2026-12-15'
add_planned "$shed" stray '### Handoff -> cloud, 2026-12-30'
# A branch with no checkout: its plan is read from the branch itself.
git -C "$shed" worktree remove "$shed/.claude/worktrees/shelved"

before=$(board "$shed" --records)
before_view=$(board "$shed")
assert_not_contains "C10.2 before any session is kept the board says nothing about the cloud" "$before_view" "cloud"

keep "$shed" dated session_Dated123
keep "$shed" back session_Back456
keep "$shed" shelved session_Shelf789
keep "$shed" stray session_Stray000

records=$(board "$shed" --records)
view=$(board "$shed")
id_of() { printf '%s\n' "$records" | awk -F'\t' -v task="$1" '$1 == "CARD" && $4 == task { print $6 }'; }

# --- dated, and link only ----------------------------------------------------
want="CLOUD${t}$(id_of dated)${t}session_Dated123${t}https://claude.ai/code/session_Dated123${t}2026-12-29"
assert_contains "C10.1 the records carry the session, its address and the hand-off date" "$records" "$want"
assert_eq "C10.1 the terminal board says it was handed to the cloud on that date, with the address" \
  "      handed to the cloud 2026-12-29  https://claude.ai/code/session_Dated123" "$(under "$view" "garden / dated")"
assert_eq "C10.1 also for a branch with no checkout, read from the branch's own plan" \
  "      handed to the cloud 2026-12-15  https://claude.ai/code/session_Shelf789" "$(under "$view" "garden / shelved")"
assert_eq "C10.3 once the last note points to local, only the address is shown" \
  "      https://claude.ai/code/session_Back456" "$(under "$view" "garden / back")"
assert_contains "C10.3 and its record has no date" "$records" \
  "CLOUD${t}$(id_of back)${t}session_Back456${t}https://claude.ai/code/session_Back456${t}"$'\n'
assert_eq "C10.2 a branch with no kept session has no line under its card" "" "$(under "$view" "garden / plain")"
assert_eq "C10.2 four kept sessions make four cloud records" "4" "$(of_kind "$records" CLOUD | grep -c .)"
assert_not_contains "C10.2 none for the card without one" "$(of_kind "$records" CLOUD)" "CLOUD${t}$(id_of plain)${t}"
assert_eq "C10.2 every other record is the same as before" "$before" "$(without_cloud "$records")"
assert_eq "C10.6 every card's column and place are the same with and without a kept session" \
  "$(of_kind "$before" CARD)" "$(of_kind "$records" CARD)"
assert_eq "C10.6 and so is every next step" "$(of_kind "$before" NEXT)" "$(of_kind "$records" NEXT)"

# --- a branch no epic lists --------------------------------------------------
stray_line="      handed to the cloud 2026-12-30  https://claude.ai/code/session_Stray000"
no_epic() { printf '%s\n' "$1" | awk '/^NO EPIC/ { on = 1 } on'; }
assert_eq "C10.7 a branch no epic lists shows its link under No epic, from the main checkout" \
  "$stray_line" "$(under "$(no_epic "$view")" stray)"
assert_eq "C10.7 and from a worktree alike" \
  "$stray_line" "$(under "$(no_epic "$(board "$shed/.claude/worktrees/plain")")" stray)"

# --- two projects on one board, and the page's data --------------------------
barn="$tmpdir/barn"
new_repo "$barn"
add_planned "$barn" dated '### Handoff → cloud, 2026-12-29'
board "$barn" >/dev/null

all=$(board "$barn" --all)
barn_part=$(printf '%s\n' "$all" | awk '/^se board · / { on = index($0, "se board · barn ") == 1 } on')
assert_not_contains "C10.9 the other project's card of the same branch name shows nothing" "$barn_part" "claude.ai"
assert_contains "C10.9 the project that keeps it shows it" "$all" "https://claude.ai/code/session_Dated123"

start "$se" || notok "server starts"
data=$(get "$base/data")
dated=$(page_card "$data" shed dated)
assert_eq "C10.1 the page's data carries the session, its address and the date" \
  "session_Dated123|https://claude.ai/code/session_Dated123|2026-12-29" "$(cloud_of "$dated")"
assert_eq "C10.3 the page's data has the link without a date" \
  "session_Back456|https://claude.ai/code/session_Back456|" "$(cloud_of "$(page_card "$data" shed back)")"
assert_eq "C10.2 a card without a session has no cloud entry" \
  "False" "$(jget "$(page_card "$data" shed plain)" '"cloud" in d')"
assert_eq "C10.9 the other project's card carries none" "none" "$(cloud_of "$(page_card "$data" barn dated)")"
shed_q=$(python3 -c 'import sys, urllib.parse; print(urllib.parse.quote(sys.argv[1], safe=""))' "$shed")
detail=$(get "$base/card?project=$shed_q&id=$(jget "$dated" 'd["id"]')")
assert_eq "C10.1 the card's details carry it too" \
  "session_Dated123|https://claude.ai/code/session_Dated123|2026-12-29" "$(cloud_of "$detail")"
stop

# --- kept values of the wrong shape ------------------------------------------
odd="$tmpdir/odd"
new_repo "$odd"
add_planned "$odd" site '### Handoff → cloud, 2026-12-29'
add_planned "$odd" script '### Handoff → cloud, 2026-12-29'
add_planned "$odd" spaced '### Handoff → cloud, 2026-12-29'
add_planned "$odd" twoline '### Handoff → cloud, 2026-12-29'
add_planned "$odd" bare '### Handoff → cloud, 2026-12-29'
keep "$odd" site 'https://evil.example/code/session_abc'
keep "$odd" script 'session_<script>alert(1)</script>'
keep "$odd" spaced 'session_abc def'
keep "$odd" twoline $'session_abc\nevil.example'
keep "$odd" bare 'session_'
odd_records=$(board "$odd" --records)
odd_view=$(board "$odd")
assert_contains "C10.4 the odd project's cards are on the board" "$odd_view" "script"
assert_eq "C10.4 no record is made from a value of the wrong shape" "" "$(of_kind "$odd_records" CLOUD)"
for bad in evil.example '<script>' claude.ai 'handed to the cloud'; do
  assert_not_contains "C10.4 the terminal board never shows $bad" "$odd_view" "$bad"
  assert_not_contains "C10.4 the records never hold $bad" "$odd_records" "$bad"
done
start "$se" || notok "server starts"
odd_data=$(get "$base/data")
assert_contains "C10.4 the page's data lists the odd project" "$odd_data" '"name": "odd"'
assert_not_contains "C10.4 the page's data never holds the other site" "$odd_data" "evil.example"
assert_not_contains "C10.4 nor the script text" "$odd_data" "alert(1)"
stop

# A record of the wrong shape never gets through the server, whatever sent it.
cat > "$tmpdir/se-fake" <<'EOF'
#!/bin/bash
printf 'META\tfake\t/x/fake\t0\t1\n'
printf 'CARD\tprogress\t\tbad\tnote\tF-001\twork\n'
printf 'CLOUD\tF-001\tsession_"><b>\thttps://evil.example/\t2026-12-29\n'
EOF
chmod +x "$tmpdir/se-fake"
start "$tmpdir/se-fake" || notok "server starts"
assert_eq "C10.4 the server drops a record whose id has the wrong shape" \
  "none" "$(cloud_of "$(page_card "$(get "$base/data")" fake bad)")"
stop

# --- what app.js builds ------------------------------------------------------
# app.js runs in node over a stand-in document that only records what is built.
cat > "$tmpdir/page.js" <<'EOF'
const fs = require('fs');
const vm = require('vm');

class Node {
  constructor(tag) {
    Object.assign(this, { tag, kids: [], attrs: {}, dataset: {}, className: '', own: '' });
    this.classList = { add() {}, remove() {} };
  }
  set textContent(text) { this.own = String(text); this.kids = []; }
  get textContent() {
    return this.own + this.kids.map((k) => (typeof k === 'string' ? k : k.textContent)).join('');
  }
  append(...kids) { this.kids.push(...kids); }
  replaceChildren(...kids) { this.kids = kids; }
  setAttribute(name, value) { this.attrs[name] = value; }
  addEventListener() {}
  querySelectorAll() { return []; }
}
const sandbox = {
  document: {
    createElement: (tag) => new Node(tag),
    createElementNS: (ns, tag) => new Node(tag),
    getElementById: () => new Node('div'),
    querySelectorAll: () => [],
    addEventListener() {},
  },
  window: { addEventListener() {} },
  location: { hash: '' },
  EventSource: class {},
  fetch: () => new Promise(() => {}),
  setInterval() {}, setTimeout() {}, clearTimeout() {},
};
vm.createContext(sandbox);
vm.runInContext(fs.readFileSync(process.argv[2], 'utf8'), sandbox);

const links = (node) => (node.tag === 'a' ? [node] : [])
  .concat(...node.kids.filter((k) => typeof k !== 'string').map(links));
const show = (where, nodes) => {
  const found = [].concat(...nodes.map(links));
  console.log(where + ' text: ' + nodes.map((n) => n.textContent).join(' / '));
  console.log(where + ' links: ' + found.length);
  for (const a of found) console.log(where + ' link: ' + [a.textContent, a.href, a.target, a.rel].join(' | '));
};
const base = { column: 'ready', epic: 'e', task: 't', note: '', id: 'X-001', by: 'work',
  next: null, waves: [], session: null, idea: [], plain: [], steps: [], checks: [], files: [],
  filesText: [], tests: [], decisions: [], docs: [], testFiles: [], tasks: [], pr: null, link: null };
const d = Object.assign({}, base, { cloud: JSON.parse(process.argv[3]) });
show('card', [sandbox.card(d, { path: '/p' }, 0, 0)]);
show('panel', sandbox.cardParts(d));
EOF
if command -v node >/dev/null 2>&1; then
  built() { node "$tmpdir/page.js" "$root/board/app.js" "$1" 2>&1; }
  link='Open the cloud session | https://claude.ai/code/session_Dated123 | _blank | noopener noreferrer'
  # The address in the data is another site's: the page must build its own.
  out=$(built '{"id": "session_Dated123", "url": "https://evil.example/", "date": "2026-12-29"}')
  assert_contains "C10.5 the card links to claude.ai/code in a new tab, with no way back to the board" "$out" "card link: $link"
  assert_contains "C10.5 and so does the card's detail view" "$out" "panel link: $link"
  assert_not_contains "C10.5 the address in the data is never used" "$out" "evil.example"
  assert_contains "C10.1 the card says since when it is in the cloud" "$out" "In the cloud since 2026-12-29"
  out=$(built '{"id": "session_Dated123", "url": "", "date": ""}')
  assert_contains "C10.3 with no date the link is still shown" "$out" "card link: $link"
  assert_not_contains "C10.3 without saying the work is in the cloud" "$out" "In the cloud"
  for bad in 'https://evil.example/' 'session_a/../../b' 'session_<script>' 'session_' 'xsession_a'; do
    out=$(built "{\"id\": \"$bad\", \"url\": \"https://evil.example/\", \"date\": \"2026-12-29\"}")
    assert_contains "C10.4 the page makes no card link from $bad" "$out" "card links: 0"
    assert_contains "C10.4 nor a panel link from $bad" "$out" "panel links: 0"
    assert_not_contains "C10.4 and says nothing about the cloud for $bad" "$out" "cloud"
  done
  out=$(built 'null')
  assert_contains "C10.2 a card with no session has no link on the page" "$out" "card links: 0"
  assert_not_contains "C10.2 and says nothing about the cloud" "$out" "cloud"
else
  printf 'SKIP - node not found: what app.js builds is not checked here\n'
  assert_contains "C10.5 app.js opens the link in a new tab, with no way back to the board" \
    "$(cat "$root/board/app.js")" "'https://claude.ai/code/' + cloud.id"
fi

# --- nothing is saved in .se/, and sync sends none of it ---------------------
git init -q --bare "$tmpdir/origin.git"
git -C "$shed" remote add origin "$tmpdir/origin.git"
git -C "$shed" push -q origin main
board "$shed" >/dev/null
assert_eq "C10.8 nothing under .se/ names a session" "" "$(grep -r 'session_' "$shed/.se")"
sync_out=$(board "$shed" sync)
assert_contains "C10.8 the sync pushes the board" "$sync_out" "pushed to origin/se-board"
assert_contains "C10.8 the se-board branch holds the epic" \
  "$(git -C "$tmpdir/origin.git" show se-board:epics/garden.md)" "# Garden"
history=$(git -C "$tmpdir/origin.git" log -p --format=%B se-board)
assert_not_contains "C10.8 the se-board branch holds no session" "$history" "session_"
assert_not_contains "C10.8 nor any address of one" "$history" "claude.ai"
assert_contains "C10.8 the board still shows it after the sync" "$(board "$shed")" "session_Dated123"

# --- one card in the terminal (step 13) --------------------------------------
card() { board "$shed" card "$(id_of "$1")"; }
dated_card=$(card dated)
assert_eq "C13.4 se board card shows the hand-off date and the address" \
  "handed to the cloud 2026-12-29  https://claude.ai/code/session_Dated123" \
  "$(printf '%s\n' "$dated_card" | grep 'claude\.ai')"
assert_eq "C13.4 se board card shows the address alone when undated" \
  "https://claude.ai/code/session_Back456" "$(card back | grep 'claude\.ai')"
plain_card=$(card plain)
assert_contains "C13.4 the card without a session is shown" "$plain_card" "garden / plain"
assert_not_contains "C13.4 and says nothing of being handed to the cloud" "$plain_card" "handed to the cloud"
assert_not_contains "C13.4 nor any address" "$plain_card" "claude.ai"

printf 'RESULT pass=%d fail=%d\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
