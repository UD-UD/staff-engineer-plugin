#!/bin/bash
# The facts hook is wired into the plugin: hooks.json runs it on the six
# tools it needs, and the setup skill says where the knowledge base lives.
set -u

here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/.." && pwd)"

pass=0
fail=0

ok() { pass=$((pass + 1)); printf 'ok - %s\n' "$1"; }
notok() { fail=$((fail + 1)); printf 'not ok - %s\n' "$1"; }

# One line per PreToolUse entry whose command runs `facts hook`: its tools,
# sorted and comma-joined.
entries=$(python3 - "$root/hooks/hooks.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
for e in d["hooks"]["PreToolUse"]:
    for h in e["hooks"]:
        if h.get("type") == "command" and h["command"].endswith('"${CLAUDE_PLUGIN_ROOT}/scripts/facts" hook'):
            print(",".join(sorted(e["matcher"].split("|"))))
PY
)
wired=$(python3 - "$root/hooks/hooks.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
print([h["command"] for e in d["hooks"]["PreToolUse"] for h in e["hooks"] if h["command"].endswith("facts\" hook")][0])
PY
)

if [ "$entries" = "Bash,Edit,Glob,Grep,Read,Write" ]; then
  ok "C9.16 hooks.json runs facts hook once, for Read, Edit, Write, Grep, Glob and Bash"
else
  notok "C9.16 hooks.json runs facts hook once, for Read, Edit, Write, Grep, Glob and Bash (got: $entries)"
fi

if [ -x "$root/scripts/facts" ]; then
  ok "C9.16 the script the hook runs is executable"
else
  notok "C9.16 the script the hook runs is executable"
fi

# The wired command, fed a real hook input with no store, stays silent and exits 0.
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
out=$(printf '{"hook_event_name":"PreToolUse","tool_name":"Read","tool_input":{"file_path":"%s/x.txt"},"cwd":"%s","session_id":"s1"}' "$tmp" "$tmp" |
  CLAUDE_PLUGIN_ROOT="$root" FACTS_DIR="$tmp/store" /bin/bash -c "$wired" 2>/dev/null)
rc=$?
if [ "$rc" -eq 0 ] && [ -z "$out" ]; then
  ok "C9.16 the wired command is silent and exits 0 when nothing is on record"
else
  notok "C9.16 the wired command is silent and exits 0 when nothing is on record (rc=$rc out=$out)"
fi

# C12.33 without python3 the wired command does nothing, as the other hooks do
mkdir "$tmp/nopython"
asked='{"hook_event_name":"PreToolUse","tool_name":"Read","tool_input":{"file_path":"/x/.se/knowledge/a.md"},"cwd":"/","session_id":"s1","agent_type":"se:staff-reviewer"}'
out=$(printf '%s' "$asked" | CLAUDE_PLUGIN_ROOT="$root" PATH="$tmp/nopython" /bin/bash -c "$wired" 2>&1)
rc=$?
if [ "$rc" -eq 0 ] && [ -z "$out" ]; then
  ok "C12.33 with no python3 the wired command is silent and exits 0"
else
  notok "C12.33 with no python3 the wired command is silent and exits 0 (rc=$rc out=$out)"
fi
out=$(printf '%s' "$asked" | CLAUDE_PLUGIN_ROOT="$root" /bin/bash -c "$wired" 2>/dev/null)
case "$out" in
  *'"permissionDecision": "deny"'*) ok "C12.33 with python3 the wired command still runs the hook" ;;
  *) notok "C12.33 with python3 the wired command still runs the hook (out=$out)" ;;
esac

case "$(tr '\n' ' ' < "$root/skills/setup/SKILL.md" | tr -s ' ')" in
  *".se/knowledge/"*"git-ignored"*) ok "the setup skill says where the knowledge base lives and that it is git-ignored" ;;
  *) notok "the setup skill says where the knowledge base lives and that it is git-ignored" ;;
esac

printf 'RESULT pass=%d fail=%d\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
