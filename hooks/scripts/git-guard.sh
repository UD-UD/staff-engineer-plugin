#!/usr/bin/env bash
# PreToolUse guard for Bash tool calls.
# Blocks git invocations that bypass the safety checks this plugin exists to
# enforce. Exit 2 blocks the tool call; the stderr message is fed back to
# Claude so it can correct course instead of retrying blindly.

set -u

input=$(cat)

# Hook input is JSON on stdin; the command lives at .tool_input.command.
# python3 ships with macOS/Linux dev setups; jq often does not.
cmd=$(printf '%s' "$input" | python3 -c '
import json, sys
try:
    print(json.load(sys.stdin).get("tool_input", {}).get("command", ""))
except Exception:
    pass
' 2>/dev/null)

[ -z "$cmd" ] && exit 0

cwd=$(printf '%s' "$input" | python3 -c '
import json, sys
try:
    print(json.load(sys.stdin).get("cwd", ""))
except Exception:
    pass
' 2>/dev/null)

lc_cmd=$(printf '%s' "$cmd" | tr '[:upper:]' '[:lower:]')

block() {
  printf '%s\n' "$1" >&2
  exit 2
}

# --- Rule 1: no bypassing commit hooks -------------------------------------
# Catches --no-verify and the -n shorthand on git commit.
if [[ "$cmd" =~ git[[:space:]]+commit ]]; then
  if [[ "$cmd" =~ --no-verify ]] || [[ "$cmd" =~ [[:space:]]-n([[:space:]]|$) ]]; then
    block "Blocked: 'git commit --no-verify' bypasses commit hooks. Fix whatever the hook is failing on instead of skipping it."
  fi
fi

# --- Rule 2: no agent authorship in commits --------------------------------
# Git history is human-owned. Catches the AI attribution trailers/footers
# that agent tooling appends to commit messages by default. Case-insensitive
# via the lowercased command; human co-author trailers are unaffected.
if [[ "$lc_cmd" =~ git[[:space:]]+commit ]]; then
  if [[ "$lc_cmd" == *"co-authored-by: claude"* ]] || \
     [[ "$lc_cmd" == *"noreply@anthropic.com"* ]] || \
     [[ "$lc_cmd" == *"claude-session:"* ]] || \
     [[ "$lc_cmd" == *"generated with"*"claude"* ]]; then
    block "Blocked: no agent authorship in commits. Rewrite the commit message without Co-Authored-By: Claude, Claude-Session, or 'Generated with Claude Code' attribution — the user authors their own history."
  fi
fi

# --- Rule 2b: no agent authorship in PRs -----------------------------------
# Same rule as commits, applied to PR titles/bodies written via the gh CLI.
if [[ "$lc_cmd" =~ gh[[:space:]]+pr[[:space:]]+(create|edit) ]]; then
  if [[ "$lc_cmd" == *"generated with"*"claude"* ]] || \
     [[ "$lc_cmd" == *"claude.ai/code"* ]] || \
     [[ "$lc_cmd" == *"co-authored-by: claude"* ]] || \
     [[ "$lc_cmd" == *"noreply@anthropic.com"* ]]; then
    block "Blocked: no agent authorship in PRs. Remove 'Generated with Claude Code' footers, claude.ai session links, and any AI attribution from the PR title/body — the user authors their own history."
  fi
fi

# --- Rule 3: no plain force-push -------------------------------------------
# --force-with-lease is the acceptable form; bare --force / -f is not.
if [[ "$cmd" =~ git[[:space:]]+push ]] && [[ ! "$cmd" =~ --force-with-lease ]]; then
  if [[ "$cmd" =~ --force([[:space:]]|$) ]] || [[ "$cmd" =~ [[:space:]]-f([[:space:]]|$) ]]; then
    block "Blocked: plain force-push can destroy remote history. Use 'git push --force-with-lease' if a rewrite is truly needed, and never against a shared branch."
  fi
  if [[ "$cmd" =~ --no-verify ]]; then
    block "Blocked: 'git push --no-verify' bypasses pre-push hooks. Fix the underlying failure instead."
  fi
fi

# --- Rule 4: main is untouched ---------------------------------------------
# Features live in worktrees; direct commits on main/master are blocked.
# Escape hatch (explicit user approval only): prefix the command with
# STAFF_ENGINEER_ALLOW_MAIN=1 so the override stays visible in the transcript.
if [[ "$lc_cmd" =~ git[[:space:]]+commit ]] && [[ "$lc_cmd" != *staff_engineer_allow_main=1* ]]; then
  branch=$(git -C "${cwd:-.}" branch --show-current 2>/dev/null)
  case "$branch" in
    main|master)
      block "Blocked: direct commits to '$branch' are not allowed — features start in a worktree (see /se:worktree). If the user explicitly approved committing to $branch, prefix the command with STAFF_ENGINEER_ALLOW_MAIN=1."
      ;;
  esac
fi

# --- Rule 5: no forced worktree removal ------------------------------------
# 'git worktree remove --force' discards a dirty worktree's uncommitted
# changes unrecoverably. If plain remove refuses, that's a signal, not an
# obstacle.
if [[ "$lc_cmd" =~ git[[:space:]]+worktree[[:space:]]+remove ]]; then
  if [[ "$lc_cmd" =~ --force([[:space:]]|$) ]] || [[ "$lc_cmd" =~ [[:space:]]-f([[:space:]]|$) ]]; then
    block "Blocked: 'git worktree remove --force' discards uncommitted work unrecoverably. Check 'git status' in the worktree, save what matters, then remove without --force."
  fi
fi

# --- Rule 6: no debug tags in the working tree ------------------------------
# Debug markers use a 4-hex-char suffix (e.g. printf '[DEBUG-%s]' a4f2) so
# they're easy to grep for and unlikely to appear by accident. Hex in either
# case, since a tag typed with capitals is the same tag. Checks tracked and
# untracked-not-ignored files, so a stray marker in a new file can't slip
# through either, and scans from the repo root (':/') because the commit
# stages the whole index however deep the cwd is.
if [[ "$lc_cmd" =~ git[[:space:]]+commit ]]; then
  hits=$(git -C "${cwd:-.}" grep -lE --untracked -e '\[DEBUG-[0-9a-fA-F]{4}\]' -- :/ 2>/dev/null)
  if [ -n "$hits" ]; then
    block "Blocked: debug tags found in the working tree. Remove them before committing:
$hits"
  fi
fi

# --- Rule 7: no placeholder text in lines a commit adds ----------------------
# A repo can list text that must never reach a commit (lorem ipsum, TODO-style
# filler, stub copy) in docs/architecture/guards.json under "placeholders",
# each entry a case-insensitive regex plus the folders it applies to. Only
# lines the working tree ADDS over HEAD are checked, so old text is never
# reported. Both the index and the working tree are diffed: the index is
# what a plain commit takes, and a command that stages and commits in one go
# reaches this hook with nothing staged yet; untracked files count line by
# line. Paths are literal folders or files, so src/[id]/ is not read as a
# glob. No config file means no rule, and python only starts once the file
# exists, so repos without one pay for a single git call. A config that
# cannot be read, and a check that cannot run, block instead of silently
# letting the commit through.
if [[ "$lc_cmd" =~ git[[:space:]]+commit ]]; then
  top=$(git -C "${cwd:-.}" rev-parse --show-toplevel 2>/dev/null)
  if [ -n "$top" ] && [ -f "$top/docs/architecture/guards.json" ]; then
    msg=$(python3 -c '
import ast, json, os, re, subprocess, sys

top = sys.argv[1]
CFG = "docs/architecture/guards.json"

def bad(text):
    sys.stdout.buffer.write(text.encode("utf-8", "replace"))
    sys.exit(3)

try:
    with open(os.path.join(top, CFG), "rb") as f:
        cfg = json.loads(f.read().decode("utf-8"))
    if not isinstance(cfg, dict):
        raise ValueError("top level is not an object")
except Exception as e:
    bad("Blocked: %s cannot be read (%s). Fix it before committing." % (CFG, e))

if "placeholders" not in cfg:
    sys.exit(0)
entries = cfg["placeholders"]
if not isinstance(entries, list):
    bad("Blocked: %s placeholders is not a list. Fix it before committing." % CFG)

def entry_bad(n, what):
    bad("Blocked: %s placeholders entry %d %s. Fix it before committing." % (CFG, n, what))

compiled = []
for n, e in enumerate(entries, 1):
    if not isinstance(e, dict):
        entry_bad(n, "is not an object")
    pat = e.get("pattern")
    if not isinstance(pat, str) or not pat:
        entry_bad(n, "has no pattern string")
    paths = e.get("paths")
    if not isinstance(paths, list) or not paths:
        entry_bad(n, "has no paths list")
    for p in paths:
        if not isinstance(p, str) or not p:
            entry_bad(n, "has a path that is not a non-empty string")
        if p.startswith("/") or ".." in p.split("/"):
            entry_bad(n, "has a path that is not repo-relative (%s)" % p)
        # Paths are literal folders or files. One that matches nothing (a
        # glob, a typo) would switch the entry off without a word.
        if not os.path.lexists(os.path.join(top, p)):
            entry_bad(n, "has a path that does not exist (%s)" % p)
    why = e.get("why", "")
    if not isinstance(why, str):
        entry_bad(n, "has a why that is not a string")
    try:
        rx = re.compile(pat, re.IGNORECASE)
    except Exception as err:
        entry_bad(n, "has a pattern that does not compile (%s)" % err)
    compiled.append((pat, why, rx, paths))

def git(*args):
    # quotePath on: a name git has to quote comes fully escaped, in ASCII,
    # which is the one form name_of() can undo for every name.
    r = subprocess.run(["git", "--literal-pathspecs", "-c", "core.quotePath=true"] + list(args),
                       cwd=top, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if r.returncode != 0:
        raise RuntimeError("git %s failed: %s" % (args[0], r.stderr.decode("utf-8", "replace").strip()))
    return r.stdout

def have(ref):
    return subprocess.run(["git", "rev-parse", "--verify", "-q", ref], cwd=top,
                          stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0

# A line is new in this commit only when every parent lacks it: while a merge
# is being concluded, lines the other branch already committed are not new.
if have("HEAD"):
    bases = ["HEAD"] + (["MERGE_HEAD"] if have("MERGE_HEAD") else [])
else:
    bases = [git("hash-object", "-t", "tree", "/dev/null").decode().strip()]

def name_of(header):
    # "+++ b/x", "+++ b/my file<TAB>", "+++ <C-quoted b/name>", "+++ /dev/null"
    s = header[4:].rstrip("\t")
    if s.startswith("\""):
        try:
            s = ast.literal_eval("b" + s).decode("utf-8", "replace")
        except Exception:
            return None
    return s[2:] if s.startswith("b/") else None

def added_tracked(paths, base, cached):
    # The prefixes and flags are forced so diff.* settings in the git config cannot
    # change the shape of what is parsed. -M keeps a staged move from reading
    # as a file full of new lines.
    args = ["diff", "--no-color", "--no-ext-diff", "--no-textconv", "--src-prefix=a/",
            "--dst-prefix=b/", "-M", "-U0", "--inter-hunk-context=0"] + (["--cached"] if cached else [])
    res = set()
    cur, ln, in_hunk = None, 0, False
    text = git(*(args + [base, "--"] + paths)).decode("utf-8", "replace")
    for line in text.split("\n"):
        if line.startswith("diff --git "):
            in_hunk = False
            cur = None
        elif not in_hunk and line.startswith("+++ "):
            cur = name_of(line)
        elif line.startswith("@@"):
            m = re.match(r"@@ -\S+ \+(\d+)", line)
            if m and cur:
                in_hunk, ln = True, int(m.group(1))
        elif in_hunk and cur:
            if line.startswith("+"):
                res.add((cur, ln, line[1:]))
                ln += 1
            elif line.startswith(" "):
                ln += 1
    return res

def added_untracked(paths):
    res = set()
    raw = git("ls-files", "--others", "--exclude-standard", "-z", "--", *paths)
    for name in raw.split(b"\0"):
        if not name:
            continue
        full = os.path.join(top.encode(), name)
        try:
            if os.path.islink(full):
                # git stores a link as the path it points to.
                raw_data = os.readlink(full)
            else:
                with open(full, "rb") as f:
                    raw_data = f.read()
        except Exception:
            continue
        # A NUL byte early on is how git itself tells binary from text; its
        # diff skips a tracked binary file, so a new one is skipped too.
        if b"\0" in raw_data[:8000]:
            continue
        data = raw_data.decode("utf-8", "replace")
        lines = data.split("\n")
        if lines and lines[-1] == "":
            lines.pop()
        fn = name.decode("utf-8", "replace")
        for i, l in enumerate(lines, 1):
            res.add((fn, i, l))
    return res

def added(paths):
    # The index is what a plain commit takes; the working tree is what a
    # commit that stages in the same command will take. Both are read.
    res = added_untracked(paths)
    for cached in (True, False):
        per_base = [added_tracked(paths, b, cached) for b in bases]
        res |= set.intersection(*per_base)
    return res

hits = set()
for pat, why, rx, paths in compiled:
    tag = "%s: %s" % (pat, why) if why else pat
    for fn, ln, text in added(paths):
        if fn != CFG and rx.search(text):
            hits.add((fn, ln, text.strip()[:120], tag))
if not hits:
    sys.exit(0)
hits = sorted(hits)
msg = ["Blocked: placeholder text in lines this commit would add (patterns from %s). Replace it, or narrow the entry if the text is real:" % CFG]
for fn, ln, text, tag in hits[:20]:
    msg.append("  %s:%d: %s  [%s]" % (fn, ln, text, tag))
if len(hits) > 20:
    msg.append("  \u2026 and %d more" % (len(hits) - 20))
bad("\n".join(msg))
' "$top" 2>&1)
    rc=$?
    [ $rc -eq 3 ] && block "$msg"
    [ $rc -eq 0 ] || block "Blocked: the placeholder check could not run (${msg##*$'\n'}), so this commit was not checked. Fix what it names, or the placeholders entries in docs/architecture/guards.json, then commit again."
  fi
fi

# --- Rule 8: unbumped plugin version on 'gh pr create' -----------------------
# A plugin installed from a marketplace only updates when its version changes,
# so a pull request that changes files an installed copy runs, with plugin.json
# still on the last tag's version, ships changes nobody receives. That is
# sometimes intended, so it asks (permissionDecision "ask") instead of
# blocking. A marketplace.json that disagrees with plugin.json is plainly wrong
# and blocks. Only committed content counts, the two manifests included: the
# PR carries commits. Repos without .claude-plugin/plugin.json never start
# python.
if [[ "$lc_cmd" =~ gh[[:space:]]+pr[[:space:]]+create ]]; then
  top=$(git -C "${cwd:-.}" rev-parse --show-toplevel 2>/dev/null)
  if [ -n "$top" ] && [ -f "$top/.claude-plugin/plugin.json" ]; then
    msg=$(python3 -c '
import json, subprocess, sys

top = sys.argv[1]

def git(*args):
    return subprocess.run(["git", "-C", top] + list(args), stdout=subprocess.PIPE,
                          stderr=subprocess.DEVNULL)

def load(name):
    # The committed copy: a pull request carries commits, not the working tree.
    try:
        return json.loads(git("show", "HEAD:.claude-plugin/" + name).stdout.decode("utf-8"))
    except Exception:
        return None

plugin = load("plugin.json")
if not isinstance(plugin, dict) or not isinstance(plugin.get("version"), str):
    sys.exit(0)
name, version = plugin.get("name"), plugin["version"]

mkt = load("marketplace.json")
if isinstance(mkt, dict) and isinstance(mkt.get("plugins"), list):
    for p in mkt["plugins"]:
        if isinstance(p, dict) and p.get("name") == name and isinstance(p.get("version"), str) \
                and p["version"] != version:
            sys.stdout.write("Blocked: .claude-plugin/marketplace.json says version %s for %s but plugin.json says %s. Make them the same before opening the pull request." % (p["version"], chr(39) + str(name) + chr(39), version))
            sys.exit(3)

r = git("describe", "--tags", "--abbrev=0", "--match", "v[0-9]*", "HEAD")
tag = r.stdout.decode("utf-8", "replace").strip()
if r.returncode != 0 or not tag:
    sys.exit(0)
if version != (tag[1:] if tag.startswith("v") else tag):
    sys.exit(0)

d = git("diff", "--name-only", tag, "HEAD", "--", ".", ":(exclude)docs", ":(exclude)tests",
        ":(exclude).github", ":(exclude)README.md", ":(exclude)CHANGELOG.md",
        ":(exclude)LICENSE", ":(exclude).gitignore")
files = sorted(l for l in d.stdout.decode("utf-8", "replace").split("\n") if l)
if not files:
    sys.exit(0)
lst = ", ".join(files[:3])
if len(files) > 3:
    lst += " and %d more" % (len(files) - 3)
reason = ("se: files an installed copy runs changed since %s (%s), and plugin.json is still %s. "
          "Installed copies update only when the version changes. "
          "Open this pull request without a version bump?") % (tag, lst, version)
print(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse",
                                         "permissionDecision": "ask",
                                         "permissionDecisionReason": reason}}))
' "$top" 2>/dev/null)
    rc=$?
    [ $rc -eq 3 ] && block "$msg"
    [ $rc -eq 0 ] || block "Blocked: the plugin version check could not run, so this pull request was not checked. Run it again; if it keeps failing, check .claude-plugin/plugin.json and the repo's tags."
    [ -n "$msg" ] && printf '%s\n' "$msg"
  fi
fi

exit 0
