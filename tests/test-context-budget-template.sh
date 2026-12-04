#!/bin/bash
# Runs skills/setup/templates/context-budget.test.mjs — the test `setup` puts
# into a project's own suite — against fixture repos: one that keeps every
# rule passes, and each broken copy fails with the message naming its fault.
set -u

here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/.." && pwd)"
template="$root/skills/setup/templates/context-budget.test.mjs"

pass=0
fail=0

ok() { pass=$((pass + 1)); printf 'ok - %s\n' "$1"; }
notok() { fail=$((fail + 1)); printf 'not ok - %s\n' "$1"; }

# fs.globSync with withFileTypes needs Node 22.2. CI installs it, so in CI a
# missing Node fails; a machine without it says so rather than passing silently.
if ! node -e 'const [a,b]=process.versions.node.split(".").map(Number); process.exit(a>22||(a===22&&b>=2)?0:1)' 2>/dev/null; then
  have=$(node --version 2>/dev/null || echo none)
  if [ -n "${CI:-}" ]; then
    notok "context-budget template: CI must run Node >= 22.2 (have: $have)"
  else
    printf 'SKIP - context-budget template: needs Node >= 22.2 (have: %s)\n' "$have"
  fi
  printf 'RESULT pass=%d fail=%d\n' "$pass" "$fail"
  [ "$fail" -eq 0 ]
  exit
fi

tmpdir=$(mktemp -d)
trap 'rm -rf "$tmpdir"' EXIT

make_good() { # dir
  mkdir -p "$1/.claude/rules" "$1/src" "$1/docs/architecture"
  git -C "$1" init -q -b main
  printf '# Fixture\n\n## Area notes, loaded on demand\n- `.claude/rules/api.md`\n\nSee [the overview](docs/architecture/overview.md).\n' > "$1/CLAUDE.md"
  printf -- '---\npaths:\n  - "src/**"\n---\n# API\nSee [the handler](../../src/a.ts).\n' > "$1/.claude/rules/api.md"
  printf 'export const a = 1;\n' > "$1/src/a.ts"
  printf '# Overview\nBack to [the readme](../../README.md).\n' > "$1/docs/architecture/overview.md"
  printf '# Readme\nStart at [CLAUDE.md](CLAUDE.md).\n' > "$1/README.md"
}

run() { # dir -> output; exit status in $rc
  out=$(cd "$1" && node --test "$template" 2>&1); rc=$?
}

good="$tmpdir/good"
make_good "$good"
run "$good"
if [ "$rc" -eq 0 ]; then ok "a repo that keeps every rule passes"; else notok "a repo that keeps every rule passes (got: $out)"; fi

mentions() { printf 'Ask @alice before deploying; the client is @anthropic-ai/sdk.\n' >> "$1/CLAUDE.md"; }
mention_dir="$tmpdir/mentions"
make_good "$mention_dir"
mentions "$mention_dir"
run "$mention_dir"
if [ "$rc" -eq 0 ]; then ok "an @mention that names no file is not an import"; else notok "an @mention that names no file is not an import (got: $out)"; fi

expect_fail() { # name mutate-fn needle
  local dir="$tmpdir/$1"
  make_good "$dir"
  "$2" "$dir"
  run "$dir"
  case "$out" in
    *"$3"*) [ "$rc" -ne 0 ] && ok "$1: fails, naming the fault" || notok "$1: fails (exit was 0)" ;;
    *) notok "$1: fails, naming the fault (missing: $3)" ;;
  esac
}

long_root() { i=0; while [ "$i" -lt 200 ]; do printf 'filler\n' >> "$1/CLAUDE.md"; i=$((i + 1)); done; }
imports() { printf 'Also @docs/architecture/overview.md\n' >> "$1/CLAUDE.md"; }
unscoped() { printf '# API\nno frontmatter\n' > "$1/.claude/rules/api.md"; }
dead_glob() { printf -- '---\npaths:\n  - "lib/**"\n---\n# API\n' > "$1/.claude/rules/api.md"; }
dead_link() { printf 'See [the old guide](docs/guide.md).\n' >> "$1/README.md"; }
moved_link() { printf 'And [a moved link](./src/a.ts).\n' >> "$1/.claude/rules/api.md"; }
unlisted() { printf -- '---\npaths:\n  - "src/**"\n---\n# DB\n' > "$1/.claude/rules/db.md"; }

expect_fail "root-over-200-lines" long_root "CLAUDE.md is 206 lines, over 200"
expect_fail "root-imports" imports "CLAUDE.md @-imports a file"
expect_fail "rule-without-paths" unscoped ".claude/rules/api.md has no \`paths:\` list"
expect_fail "rule-glob-matches-nothing" dead_glob "\`lib/**\` matches no file"
expect_fail "readme-dead-link" dead_link "README.md links to docs/guide.md, which does not exist"
expect_fail "rule-link-written-for-root" moved_link ".claude/rules/api.md links to ./src/a.ts, which does not exist"
expect_fail "rule-not-listed-in-root" unlisted "CLAUDE.md does not list .claude/rules/db.md"

printf 'RESULT pass=%d fail=%d\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
