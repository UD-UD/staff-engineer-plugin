#!/bin/bash
# Exercises hooks/scripts/se-on-path.sh: run it with a controlled
# CLAUDE_ENV_FILE / CLAUDE_PLUGIN_ROOT and check what a session's shell sees
# after sourcing the env file, the way Claude Code does before Bash commands.
set -u

here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/.." && pwd)"
hook="$root/hooks/scripts/se-on-path.sh"

pass=0
fail=0

ok() { pass=$((pass + 1)); printf 'ok - %s\n' "$1"; }
notok() { fail=$((fail + 1)); printf 'not ok - %s\n' "$1"; }

tmpdir=$(mktemp -d)
trap 'rm -rf "$tmpdir"' EXIT

# A plugin root with a space and a quote in it: the export line must survive
# both when the session's shell sources it.
plugin_root="$tmpdir/plugin root's copy"
mkdir -p "$plugin_root/scripts"
printf '#!/bin/sh\necho plugin-se\n' > "$plugin_root/scripts/se"
chmod +x "$plugin_root/scripts/se"
sys_path="/usr/bin:/bin:/usr/sbin:/sbin"

# --- Case 1: env file given -> se resolves to the plugin's copy ------------
envfile="$tmpdir/env1"
out=$(CLAUDE_ENV_FILE="$envfile" CLAUDE_PLUGIN_ROOT="$plugin_root" PATH="$sys_path" "$hook")
rc=$?
if [ "$rc" -eq 0 ]; then ok "env file: exits 0"; else notok "env file: exits 0 (got $rc)"; fi
if [ -z "$out" ]; then ok "env file: prints nothing (stdout would become context)"; else notok "env file: prints nothing (got: $out)"; fi
for sh in bash sh; do
  got=$(PATH="$sys_path" "$sh" -c '. "$1" && command -v se && se' _ "$envfile" 2>&1)
  want="$(printf '%s\n%s' "$plugin_root/scripts/se" "plugin-se")"
  if [ "$got" = "$want" ]; then
    ok "sourced by $sh: se is the plugin's scripts/se and runs"
  else
    notok "sourced by $sh: se is the plugin's scripts/se and runs (got: $got)"
  fi
done

# --- Case 2: SessionStart fires again (resume, clear, compact) -------------
CLAUDE_ENV_FILE="$envfile" CLAUDE_PLUGIN_ROOT="$plugin_root" PATH="$sys_path" "$hook"
lines=$(grep -c 'PATH' "$envfile")
if [ "$lines" -eq 1 ]; then ok "second run: still one PATH line"; else notok "second run: still one PATH line (got $lines)"; fi

# --- Case 3: no CLAUDE_ENV_FILE -> nothing to do, nothing said -------------
out3=$(env -u CLAUDE_ENV_FILE CLAUDE_PLUGIN_ROOT="$plugin_root" PATH="$sys_path" "$hook" 2>&1)
rc3=$?
if [ "$rc3" -eq 0 ] && [ -z "$out3" ]; then
  ok "no CLAUDE_ENV_FILE: exits 0 silently"
else
  notok "no CLAUDE_ENV_FILE: exits 0 silently (rc $rc3, got: $out3)"
fi

# --- Case 4: no CLAUDE_PLUGIN_ROOT -> writes nothing -----------------------
envfile4="$tmpdir/env4"
out4=$(env -u CLAUDE_PLUGIN_ROOT CLAUDE_ENV_FILE="$envfile4" PATH="$sys_path" "$hook" 2>&1)
rc4=$?
if [ "$rc4" -eq 0 ] && [ -z "$out4" ] && [ ! -s "$envfile4" ]; then
  ok "no CLAUDE_PLUGIN_ROOT: exits 0, writes nothing"
else
  notok "no CLAUDE_PLUGIN_ROOT: exits 0, writes nothing (rc $rc4, got: $out4)"
fi

# --- Case 5: env file cannot be written -> never fails the session ---------
out5=$(CLAUDE_ENV_FILE="$tmpdir/missing/dir/env" CLAUDE_PLUGIN_ROOT="$plugin_root" PATH="$sys_path" "$hook" 2>&1)
rc5=$?
if [ "$rc5" -eq 0 ] && [ -z "$out5" ]; then
  ok "unwritable env file: exits 0 silently"
else
  notok "unwritable env file: exits 0 silently (rc $rc5, got: $out5)"
fi

printf 'RESULT pass=%d fail=%d\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
