#!/usr/bin/env bash
# PreToolUse guard for Bash tool calls.
# Reads docs/architecture/guards.json ("confirm" list) from the repo the
# command runs in. A command that matches an entry gets Claude Code's own
# permission prompt, naming the environment it touches. It never blocks: it
# always exits 0, and prints nothing unless there is something to say.
# A broken guards.json prints a warning instead of silently turning the
# prompts off.
#
# The hook JSON reaches python3 on stdin (a pipe), never as an argument, so a
# very large command cannot hit the OS argument-size limit. python3 ships with
# macOS/Linux dev setups; jq often does not. No python3: do nothing.

set -u

command -v python3 >/dev/null 2>&1 || exit 0

exec python3 -c '
import json, os, re, subprocess, sys

try:
    data = json.load(sys.stdin)
    cmd = data["tool_input"]["command"]
    cwd = data.get("cwd") or "."
except Exception:
    sys.exit(0)
if not isinstance(cmd, str) or not cmd.strip():
    sys.exit(0)
if not isinstance(cwd, str):
    cwd = "."

# One git call answers both questions: where this checkout starts, and where
# the repo it belongs to keeps its .git folder.
try:
    found = subprocess.run(
        ["git", "-C", cwd, "rev-parse", "--show-toplevel", "--git-common-dir"],
        stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=10,
    ).stdout.decode("utf-8", "replace").split("\n")
except Exception:
    sys.exit(0)
if len(found) < 2 or not found[0]:
    sys.exit(0)
top = found[0]
common = os.path.normpath(os.path.join(cwd, found[1]))

# A linked worktree cut before the file existed has no copy of it, and a
# deploy from there touches the same environment: fall back to the main
# checkout, which is the folder holding the shared .git.
REL = os.path.join("docs", "architecture", "guards.json")
path = os.path.join(top, REL)
if not os.path.isfile(path) and os.path.basename(common) == ".git":
    path = os.path.join(os.path.dirname(common), REL)
if not os.path.isfile(path):
    sys.exit(0)

problems = []
entries = []
try:
    with open(path, encoding="utf-8") as f:
        cfg = json.load(f)
except Exception:
    cfg = None
    problems.append("is not valid JSON")
if cfg is not None and not isinstance(cfg, dict):
    problems.append("top level must be a JSON object")
elif isinstance(cfg, dict) and "confirm" in cfg:
    conf = cfg["confirm"]
    if not isinstance(conf, list):
        problems.append("\"confirm\" must be a list")
    else:
        for n, e in enumerate(conf, 1):
            if (isinstance(e, dict)
                    and isinstance(e.get("match"), str) and e["match"].strip()
                    and isinstance(e.get("env"), str) and e["env"].strip()):
                why = e.get("why")
                entries.append((e["match"], e["env"], why if isinstance(why, str) and why else ""))
            else:
                problems.append("confirm entry %d needs \"match\" and \"env\"" % n)

def squash(s):
    # The shell joins a backslash-newline before it runs anything.
    return re.sub(r"\s+", " ", s.replace("\\\n", ""))

norm = squash(cmd)
edge = r"[\w:.\-]"
matched = []
for match, env, why in entries:
    # Spaces next to a "*" belong to the wildcard: "a * b" also matches "a b".
    pat = ".*".join(re.escape(p.strip()) for p in squash(match).split("*"))
    if re.search("(?<!" + edge + ")(?:" + pat + ")(?!" + edge + ")", norm, re.S):
        matched.append((match, env, why))

msg = None
if problems:
    msg = ("se: docs/architecture/guards.json: " + "; ".join(problems) +
           ". Confirmation before shared-environment commands is off for the affected entries until it is fixed.")

out = None
if matched:
    envs = []
    for _, env, _ in matched:
        if env.upper() not in envs:
            envs.append(env.upper())
    items = []
    for match, _, why in matched:
        items.append("\"" + match + "\"" + (": " + why if why else ""))
    reason = "se: this command touches " + ", ".join(envs) + ". Matched " + "; ".join(items) + ". Run it?"
    out = {"hookSpecificOutput": {"hookEventName": "PreToolUse",
                                  "permissionDecision": "ask",
                                  "permissionDecisionReason": reason}}
    if msg:
        out["systemMessage"] = msg
elif msg:
    out = {"systemMessage": msg,
           "hookSpecificOutput": {"hookEventName": "PreToolUse", "additionalContext": msg}}

if out is not None:
    print(json.dumps(out))
sys.exit(0)
' 2>/dev/null || exit 0
