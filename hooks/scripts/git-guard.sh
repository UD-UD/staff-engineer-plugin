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

# --- Which command carries which flag (rules 1, 3 and 5) -------------------
# A flag counts only for the simple command it belongs to. The helper prints
# "split" and then what it found: skip (commit), force and pushskip (push),
# wtforce (worktree remove), and whole when part of the line cannot be judged.
# A program that runs its argument has that argument judged; any other command
# that only mentions a git command is read as the whole-line check reads it.
split_commands() {
  python3 -I -c '
import re, sys

SQ, DQ, BS, NL = chr(39), chr(34), chr(92), chr(10)
SHELLS = ("bash", "sh", "zsh", "dash", "ksh")
# Words that may stand in front of the name of the command that really runs.
LEADING = ("if", "then", "elif", "else", "do", "while", "until", "!", "time", "{", "}",
           "command", "builtin", "exec", "env", "nohup", "nice", "sudo")
# Programs that run an argument as a command, shells and eval aside.
RUNNERS = ("ssh", "su", "sudo", "doas", "trap", "env", "nohup", "time", "timeout", "watch",
           "nice", "xargs", "find", "parallel", "nodejs", "php", "osascript")
INTERPRETERS = r"(python|perl|ruby|node|[gmn]?awk)[\d.]*\Z"
# These join their arguments and have a shell split them again.
JOINERS = ("ssh", "watch", "parallel")
# Not judged strictly themselves, but a joiner may stand behind them.
WRAPPERS = ("setsid", "stdbuf", "ionice", "sshpass", "flock", "caffeinate")
# Flag text, wherever it stands. Only a commit message may hold it harmlessly.
FLAG = re.compile(r"--no-verify|--force(?![\w-])|(?<!\S)-[nf](?!\S)", re.I)
found = set()
lease_on_line = False

class Word(str):
    # loose: the shell may still split or expand it into other words.
    # var: a loose variable. dyn: a variable this shell expands, quoted or not.
    loose = var = dyn = False

def split(text):
    # The simple commands of text: for each, its words with the quoting taken
    # off, and the text it was written as.
    cmds, words, word = [], [], None
    marks = set()
    start = 0
    drop = False    # the next word is the target of a redirection
    i, n = 0, len(text)

    def end_word():
        nonlocal word, drop
        if word is not None:
            if drop and FLAG.search(word) and re.search(r"\s", word):
                found.add("whole")
            if not drop:
                w = Word(word)
                for mark in marks:
                    setattr(w, mark, True)
                words.append(w)
            word, drop = None, False
            marks.clear()

    def end_cmd(at):
        nonlocal words, drop, start
        end_word()
        if words:
            cmds.append((words, text[start:at]))
        words, drop, start = [], False, at + 1

    while i < n:
        c = text[i]
        if c == BS:
            nxt = text[i + 1:i + 2]
            if nxt != NL:
                word = (word or "") + nxt
            i += 2
        elif c == SQ or text[i:i + 2] == "$" + SQ:
            ansi = c != SQ
            j = i + (2 if ansi else 1)
            buf = ""
            while j < n and text[j] != SQ:
                if ansi and text[j] == BS:
                    buf += text[j:j + 2]
                    j += 2
                else:
                    buf += text[j]
                    j += 1
            if j >= n:
                raise ValueError("unbalanced quote")
            if ansi:
                buf = buf.encode("latin-1", "backslashreplace").decode("unicode_escape")
            word = (word or "") + buf
            i = j + 1
        elif c == DQ:
            j = i + 1
            buf = ""
            while j < n and text[j] != DQ:
                if text[j] == "$":
                    marks.add("dyn")
                    # "$@" and "${a[@]}" make several words even when quoted.
                    if re.compile(r"\$(@|\{[^}]*@)").match(text, j):
                        marks.update(("loose", "var"))
                if text[j] == BS and text[j + 1:j + 2] in (DQ, BS, "$", "`", NL):
                    if text[j + 1] != NL:
                        buf += text[j + 1]
                    j += 2
                else:
                    buf += text[j]
                    j += 1
            if j >= n:
                raise ValueError("unbalanced quote")
            word = (word or "") + buf
            i = j + 1
        elif c == "#" and word is None:
            while i < n and text[i] != NL:
                i += 1
        elif c in " \t\r":
            end_word()
            i += 1
        elif c in "<>" or text[i:i + 2] == "&>":
            # 2>&1, >>log: neither the number nor the target is an argument.
            if word is not None and word.isdigit():
                word = None
                marks.clear()
            end_word()
            i += 1
            while i < n and text[i] in "<>&|":
                i += 1
            drop = True
        elif c in ";&|()" or c == NL:
            end_cmd(i)
            i += 1
        else:
            if c == "$":
                marks.update(("loose", "var", "dyn"))
            elif c in "{*?[":
                marks.add("loose")
            word = (word or "") + c
            i += 1
    end_cmd(n)
    return cmds

def base(word):
    return word.rsplit("/", 1)[-1]

def buried(a):
    # Flag text inside a longer word, which git does not read as that flag.
    return bool(FLAG.search(a)) and bool(re.search(r"\s|=", a) or not a.startswith("-"))

def flags(args, valued, attached, long_valued, commit=False):
    # The options git would read: (long options, short option letters), and
    # whether an argument holds text the shell may still turn into an option.
    longs, shorts = [], set()
    dynamic, ended = False, False
    i = 0
    while i < len(args):
        a = args[i]
        i += 1
        seen, takes, message = a, False, False
        attached_message = False
        if a == "--":
            ended = True
        elif a.startswith("--"):
            longs.append(a)
            name, eq, _ = a.partition("=")
            if name in long_valued or name == "--message":
                seen, takes, message = name, not eq, commit and name == "--message"
                attached_message = message and bool(eq)
        elif a.startswith("-"):
            for k, ch in enumerate(a[1:], 1):
                if not ch.isalnum():
                    break
                shorts.add(ch)
                if ch in valued:
                    seen, takes, message = a[:k + 1], k == len(a) - 1, commit and ch == "m"
                    attached_message = message and not takes
                    break
                if ch in attached:
                    seen = a[:k + 1]
                    break
        if not attached_message and buried(a):
            found.add("whole")
        if any(mark in seen for mark in "${*?"):
            dynamic = True
        # Only a message may look like a flag without being one. Any other
        # value that starts with a dash is read as a flag too.
        if takes and not ended and i < len(args) and (message or not args[i].startswith("-")):
            if not message and buried(args[i]):
                found.add("whole")
            i += 1
    if dynamic:
        found.add("whole")
    return longs, shorts

def no_verify(longs):
    # git takes any shortening that only one option starts with.
    return any(a.startswith("--no-verify") or
               (len(a) >= len("--no-veri") and "--no-verify".startswith(a)) for a in longs)

def old_check(text, written=False):
    # The whole-line check, applied to part of the line. written: the text as
    # typed, read just as the whole line would be. Otherwise the words handed
    # to a program that runs them, where quotes and brackets only separate.
    t = text if written else re.sub("[" + SQ + DQ + "(),;]", " ", text)
    if re.search(r"git\s+commit", t):
        if "--no-verify" in t or re.search(r"\s-n(\s|\Z)", t):
            found.add("skip")
    lease = "--force-with-lease" in t or (written and lease_on_line)
    if re.search(r"git\s+push", t) and not lease:
        if re.search(r"--force(\s|\Z)", t) or re.search(r"\s-f(\s|\Z)", t):
            found.add("force")
        if "--no-verify" in t:
            found.add("pushskip")
    low = t.lower()
    if re.search(r"git\s+worktree\s+remove", low):
        if re.search(r"--force(\s|\Z)", low) or re.search(r"\s-f(\s|\Z)", low):
            found.add("wtforce")

def git_call(args):
    # args: the words after "git". True when it is one of the three judged here.
    i = 0
    while i < len(args) and args[i].startswith("-"):
        i += 2 if args[i] in ("-C", "-c", "--git-dir", "--work-tree", "--namespace",
                              "--super-prefix", "--config-env", "--attr-source") else 1
    # An option or value the shell can still expand may bring words with it.
    if any(a.loose or buried(a) for a in args[:i]):
        found.add("whole")
    if i >= len(args):
        return
    verb, rest = args[i], args[i + 1:]
    judged_verb = verb in ("commit", "push") or (
        verb.lower() == "worktree" and [w.lower() for w in rest[:1]] == ["remove"])
    if judged_verb and any(a.loose for a in rest):
        found.add("whole")
    if "$" in verb:
        found.add("whole")
    elif verb == "commit":
        longs, shorts = flags(rest, "mFCct", "uS", (
            "--message", "--file", "--author", "--date", "--reuse-message", "--reedit-message",
            "--fixup", "--squash", "--template", "--trailer", "--cleanup", "--pathspec-from-file"),
            commit=True)
        if "n" in shorts or no_verify(longs):
            found.add("skip")
    elif verb == "push":
        longs, shorts = flags(rest, "o", "", ("--push-option", "--repo", "--receive-pack", "--exec"))
        if "f" in shorts or "--force" in longs:
            found.add("force")
        if no_verify(longs):
            found.add("pushskip")
    elif verb.lower() == "worktree" and [w.lower() for w in rest[:1]] == ["remove"]:
        longs, shorts = flags(rest[1:], "", "", ())
        # --force is the only long option here that starts with f.
        if "f" in shorts or "F" in shorts or any(
                len(a) > 2 and "--force".startswith(a.lower()) for a in longs):
            found.add("wtforce")
    else:
        return False
    return True

def shell_call(args):
    # args: the words after the name of a shell. Returns the position of the
    # command text it judged, if it was handed one.
    i, takes_text = 0, False
    while i < len(args):
        a = args[i]
        if a == "--":
            i += 1
            break
        if len(a) < 2 or a[0] not in "-+":
            break
        if a.startswith("--"):
            i += 2 if a in ("--rcfile", "--init-file") else 1
            continue
        takes_text = takes_text or (a[0] == "-" and "c" in a)
        i += 2 if a[-1] in "oO" else 1
    if takes_text:
        if i < len(args):
            # Filled in by this shell, then read again as code.
            if args[i].dyn:
                found.add("whole")
            judge(args[i])
            return i
    elif i >= len(args):
        # A shell reading its script from a pipe: the script is not in view.
        found.add("whole")

def judge(text):
    joined = text.replace(BS + NL, "")
    if any(mark in joined for mark in ("`", "$(", "<(", ">(", "<<")):
        raise ValueError("cannot be split")
    for words, written in split(text):
        runner, name, assigned = False, "", 0
        while assigned < len(words) and re.match(r"[A-Za-z_]\w*\+?=", words[assigned]):
            assigned += 1
        for w in words:
            if w in LEADING or w.startswith("-") or re.match(r"[A-Za-z_]\w*\+?=", w):
                runner = runner or w in RUNNERS
                continue
            # The name of the command. Held in a variable, it cannot be judged.
            name = base(w)
            if "$" in name:
                found.add("whole")
            break
        # An alias carries its text to wherever its name is typed.
        if name == "alias":
            found.add("whole")
        strict = runner or name in RUNNERS or bool(re.match(INTERPRETERS, name))
        # A variable where the git word would be looked for may be that word.
        # zsh reads =git as the path of git.
        gits = [i for i, w in enumerate(words) if base(w).lstrip("=").lower() == "git"]
        if any(w.var for w in words[assigned:gits[0] + 1 if gits else len(words)]):
            found.add("whole")
        judged, handed = False, set()
        for i, w in enumerate(words):
            program = base(w)
            if i in gits:
                judged = git_call(words[i + 1:]) or judged
            elif program in SHELLS:
                at = shell_call(words[i + 1:])
                if at is not None:
                    handed.add(i + 1 + at)
            elif program == "eval":
                if any(a.dyn for a in words[i + 1:]):
                    found.add("whole")
                judge(" ".join(words[i + 1:]))
                handed.update(range(i + 1, len(words)))
        # xargs adds arguments that are not in view.
        if "xargs" in map(base, words) and any(re.search(r"\bgit\b", w) for w in words):
            found.add("whole")
        joiner = next((i for i, w in enumerate(words) if base(w) in JOINERS and
                       (strict or name in WRAPPERS or base(w) == name)), None)
        if joiner is not None:
            # No message value is skipped: it is split again on the other side.
            rest = words[joiner + 1:]
            for i, w in enumerate(rest):
                if re.search(r"\bgit\b", w, re.I):
                    old_check(" ".join(rest[i:]))
                    break
            if any(w.dyn for w in words):
                found.add("whole")
        if judged:
            # Words in front of git: an assignment or a wrapper value.
            if any(FLAG.search(w) and re.search(r"\s", w) for w in words[:gits[0] if gits else 0]):
                found.add("whole")
            continue
        if strict and any(w.dyn for w in words):
            found.add("whole")
        # A git command written inside one word.
        for i, w in enumerate(words):
            if i not in handed and re.search(r"\bgit\s+(commit|push|worktree)\b", w, re.I):
                if strict:
                    # With the words after it: a program may append them.
                    old_check(" ".join(words[i:]))
                else:
                    old_check(written, True)

try:
    line = sys.stdin.buffer.read().decode("utf-8", "replace")
    lease_on_line = "--force-with-lease" in line
    judge(line)
except Exception:
    found.add("whole")
print(" ".join(["split"] + sorted(found)))
' se-split 2>/dev/null
}

commit_skip=0 push_force=0 push_skip=0 wt_force=0

# The check on the whole line, for what the helper cannot judge.
whole_line_check() {
  if [[ "$cmd" =~ git[[:space:]]+commit ]]; then
    if [[ "$cmd" =~ --no-verify ]] || [[ "$cmd" =~ [[:space:]]-n([[:space:]]|$) ]]; then
      commit_skip=1
    fi
  fi
  if [[ "$cmd" =~ git[[:space:]]+push ]] && [[ ! "$cmd" =~ --force-with-lease ]]; then
    if [[ "$cmd" =~ --force([[:space:]]|$) ]] || [[ "$cmd" =~ [[:space:]]-f([[:space:]]|$) ]]; then
      push_force=1
    fi
    if [[ "$cmd" =~ --no-verify ]]; then
      push_skip=1
    fi
  fi
  if [[ "$lc_cmd" =~ git[[:space:]]+worktree[[:space:]]+remove ]]; then
    if [[ "$lc_cmd" =~ --force([[:space:]]|$) ]] || [[ "$lc_cmd" =~ [[:space:]]-f([[:space:]]|$) ]]; then
      wt_force=1
    fi
  fi
}

# The helper only starts for a command that can name git, quoting aside.
if [[ "$(printf '%s' "$lc_cmd" | tr -d '\\\n"'\')" == *git* ]] || [[ "$cmd" == *"\$'"* ]]; then
  verdict=$(printf '%s' "$cmd" | split_commands) || verdict=""
  case "$verdict" in
    split|"split "*)
      for f in ${verdict#split}; do
        case "$f" in
          skip) commit_skip=1 ;;
          force) push_force=1 ;;
          pushskip) push_skip=1 ;;
          wtforce) wt_force=1 ;;
          whole) whole_line_check ;;
        esac
      done
      ;;
    *) whole_line_check ;;
  esac
fi

# --- Rule 1: no bypassing commit hooks -------------------------------------
# Catches --no-verify and the -n shorthand on git commit.
if [ $commit_skip -eq 1 ]; then
  block "Blocked: 'git commit --no-verify' bypasses commit hooks. Fix whatever the hook is failing on instead of skipping it."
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
if [ $push_force -eq 1 ]; then
  block "Blocked: plain force-push can destroy remote history. Use 'git push --force-with-lease' if a rewrite is truly needed, and never against a shared branch."
fi
if [ $push_skip -eq 1 ]; then
  block "Blocked: 'git push --no-verify' bypasses pre-push hooks. Fix the underlying failure instead."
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
if [ $wt_force -eq 1 ]; then
  block "Blocked: 'git worktree remove --force' discards uncommitted work unrecoverably. Check 'git status' in the worktree, save what matters, then remove without --force."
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
