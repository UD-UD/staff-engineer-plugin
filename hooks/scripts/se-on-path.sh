#!/usr/bin/env bash
# SessionStart hook: put the plugin's scripts/ on PATH for the session's Bash
# commands, so a plain `se` works in every session, local or cloud.
#
# Why not bin/: Claude Code would add a plugin's bin/ to PATH by itself, but
# claude.ai refuses a plugin with files in bin/, and claude.ai is the only
# route into cloud sessions. CLAUDE_ENV_FILE is the documented way for a
# SessionStart hook to set environment for later Bash commands.
#
# Contract: stdout becomes session context, so this prints nothing, and it
# must never fail a session, so every path exits 0.
set -u

[ -n "${CLAUDE_PLUGIN_ROOT:-}" ] && [ -n "${CLAUDE_ENV_FILE:-}" ] || exit 0

# Single-quoted for any POSIX shell; an embedded ' becomes '\''.
dir="$CLAUDE_PLUGIN_ROOT/scripts"
quoted=${dir//\'/\'\\\'\'}
line="export PATH='$quoted':\"\$PATH\""

# SessionStart fires again on resume, clear and compact: add the line once.
grep -qxF "$line" "$CLAUDE_ENV_FILE" 2>/dev/null ||
  { printf '%s\n' "$line" >> "$CLAUDE_ENV_FILE"; } 2>/dev/null

exit 0
