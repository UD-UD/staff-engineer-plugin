#!/bin/bash
# Fixture-driven checks of `se decisions`: list and search, `check` before a
# PR, and `split`, which moves a single docs/decisions.md into one file per
# decision. Each case builds a throwaway repo under mktemp and drives
# scripts/se against it. Never modifies scripts/se.
set -u
unset CLAUDE_CODE_REMOTE SE_CODEX \
  GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL

here="$(cd "$(dirname "$0")" && pwd)"
se="$(cd "$here/.." && pwd)/scripts/se"

pass=0
fail=0
ok() { pass=$((pass + 1)); printf 'ok - %s\n' "$1"; }
notok() { fail=$((fail + 1)); printf 'not ok - %s\n' "$1"; }

assert_eq() { # desc expected actual
  if [ "$2" = "$3" ]; then ok "$1"; else notok "$1 (expected [$2], got [$3])"; fi
}
assert_has() { # desc haystack needle
  case "$2" in *"$3"*) ok "$1" ;; *) notok "$1 (no [$3] in [$2])" ;; esac
}
assert_lacks() { # desc haystack needle
  case "$2" in *"$3"*) notok "$1 (found [$3] in [$2])" ;; *) ok "$1" ;; esac
}

tmpdir=$(mktemp -d)
trap 'rm -rf "$tmpdir"' EXIT
# Fixtures must not reach ~/.se when this file runs on its own.
export SE_HOME="$tmpdir/se-home"

n=0
repo=""
new_repo() { # fresh repo on main with one commit; sets $repo
  n=$((n + 1))
  repo="$tmpdir/r$n"
  mkdir -p "$repo/docs"
  git -C "$repo" init -q -b main
  git -C "$repo" config user.email test@example.com
  git -C "$repo" config user.name Test
  printf '# fixture\n' > "$repo/README.md"
  commit init
}
commit() { git -C "$repo" add -A; git -C "$repo" commit -q -m "$1"; }
run() { out=$(cd "$repo" && "$se" decisions "$@" 2>&1); rc=$?; }
put() { # name text: one decision file
  mkdir -p "$repo/docs/decisions"
  printf '%s\n' "$2" > "$repo/docs/decisions/$1"
}
body() { # count: that many lines of text
  local i
  for ((i = 1; i <= $1; i++)); do printf 'line %d\n' "$i"; done
}
files() { (cd "$repo/docs/decisions" 2>/dev/null && find . -type f | sed 's|^\./||' | LC_ALL=C sort); }

# --- list and search --------------------------------------------------------

new_repo
run
assert_eq "no log: exits 0" 0 "$rc"
assert_has "no log: says so" "$out" "No decisions recorded"

cat > "$repo/docs/decisions.md" <<'MD'
# Decisions

Newest first.

## 2026-03-02 — Store sessions in Redis

**Decided.** Redis.

**Rejected — Postgres for sessions.** Too slow for this.

## 2026-03-01 — Pick a queue

**Decided.** A table in Postgres.

```markdown
## 2020-01-01 — Sample inside a code block
```
MD
run
assert_has "single file: lists an entry" "$out" "2026-03-02  Store sessions in Redis"
assert_has "single file: names the line to open" "$out" "docs/decisions.md:5"
assert_lacks "single file: a heading in a code block is no entry" "$out" "2020-01-01"

put 2026-04-01-use-postgres-everywhere.md '## 2026-04-01 — Use Postgres everywhere

**Decided.** One database.'
put 2026-05-01-drop-the-mail-worker.md '## 2026-05-01 — Drop the mail worker

**Decided.** It wrote to postgres and nobody read it.'
run postgres
assert_eq "search: both layouts, title matches first, then newest" \
  "2026-04-01 2026-05-01 2026-03-02 2026-03-01" \
  "$(printf '%s\n' "$out" | grep -oE '^[0-9]{4}-[0-9]{2}-[0-9]{2}' | tr '\n' ' ' | sed 's/ $//')"
assert_has "search: prints the file" "$out" "docs/decisions/2026-04-01-use-postgres-everywhere.md"
assert_has "search: shows the matching Rejected line" "$out" "Rejected — Postgres for sessions."
run POSTGRES slow
assert_has "search: every word must match, in any case" "$out" "Store sessions in Redis"
assert_lacks "search: an entry with one of two words is left out" "$out" "Use Postgres everywhere"
put README.md '# How this log works: zebra'
run zebra
assert_eq "search: no match exits 0" 0 "$rc"
assert_has "search: no match says so" "$out" "No decisions match: zebra"
run --bogus
assert_eq "unknown option exits 2" 2 "$rc"
mkdir -p "$repo/sub"
assert_has "works from a subfolder" "$(cd "$repo/sub" && "$se" decisions redis 2>&1)" "Store sessions in Redis"

put 2026-02-01-old-way.md '## 2026-02-01 — Old way of naming things
**Replaced by:** 2026-04-01-use-postgres-everywhere.md

Text.'
run naming
assert_lacks "a replaced entry is hidden" "$out" "Old way of naming"
assert_has "hidden entries are counted" "$out" "1 replaced"
run --all naming
assert_has "--all shows a replaced entry" "$out" "Old way of naming"

new_repo
for i in $(seq 10 34); do
  put "2026-01-01-entry-$i.md" "## 2026-01-01 — Entry $i check"
done
run
assert_eq "shows 20 entries" 20 "$(printf '%s\n' "$out" | grep -c '^2026-')"
assert_has "says how many more there are" "$out" "5 more"
run -- check
assert_eq "-- searches for the word check" 20 "$(printf '%s\n' "$out" | grep -c '^2026-')"

# --- split ------------------------------------------------------------------

new_repo
run split
assert_eq "split: nothing to move exits 0" 0 "$rc"

mk_log() {
  cat > "$repo/docs/decisions.md" <<'MD'
# Decisions

House rules for this log.

## 2026-03-03 — Same title, twice & for (real)

See [the plan](plan/a.md), [`code`](architecture/b.md#x), [site](https://x.test/a),
[up](../README.md), [here](#top) and `[not](a-link.md)`.

[ref]: plan/c.md

```markdown
[kept](as-is.md)
## 2020-01-01 — not an entry
```

## 2026-03-03 — Same title, twice & for (real)

A second one.
## 2026-03-01 — One two three four five six seven eight nine ten
Last, with no blank line before it.
MD
}
mk_log
cp "$repo/docs/decisions.md" "$tmpdir/orig.md"
commit log
run split
assert_eq "split: exits 0" 0 "$rc"
assert_eq "split: one file per entry, 8 words, -2 for a repeat" \
  "2026-03-01-one-two-three-four-five-six-seven-eight.md
2026-03-03-same-title-twice-for-real-2.md
2026-03-03-same-title-twice-for-real.md" "$(files)"
first=$(cat "$repo/docs/decisions/2026-03-03-same-title-twice-for-real.md")
assert_eq "split: text is unchanged but for relative links" '## 2026-03-03 — Same title, twice & for (real)

See [the plan](../plan/a.md), [`code`](../architecture/b.md#x), [site](https://x.test/a),
[up](../../README.md), [here](#top) and `[not](a-link.md)`.

[ref]: ../plan/c.md

```markdown
[kept](as-is.md)
## 2020-01-01 — not an entry
```' "$first"
left=$(cat "$repo/docs/decisions.md")
assert_has "split: text above the first entry stays" "$left" "House rules for this log."
assert_has "split: a pointer is left" "$left" "(decisions/)"
assert_lacks "split: no entry is left in the old file" "$left" "## 2026-"
commit split
run split
assert_eq "split again: exits 0" 0 "$rc"
assert_eq "split again: changes nothing" "" "$(git -C "$repo" status --porcelain)"

# An entry merged in later from an older branch, on either side of the pointer.
printf '\n## 2026-03-09 — Late one\n\nLate text.\n' >> "$repo/docs/decisions.md"
run split
assert_has "split: a later entry is moved" "$(files)" "2026-03-09-late-one.md"
assert_eq "split: the old file is back to the pointer" "$left" "$(cat "$repo/docs/decisions.md")"
pointer=$(grep -F '(decisions/)' "$repo/docs/decisions.md")
printf '# Decisions\n\n## 2026-03-10 — Above the pointer\n\nText.\n\n%s\n' "$pointer" > "$repo/docs/decisions.md"
run split
assert_lacks "split: the pointer never ends up inside an entry" \
  "$(cat "$repo/docs/decisions/2026-03-10-above-the-pointer.md")" "(decisions/)"
assert_has "split: the pointer is kept" "$(cat "$repo/docs/decisions.md")" "(decisions/)"
printf '\n## 2026-03-09 — Late one\n\nLate text.\n' >> "$repo/docs/decisions.md"
run split
assert_lacks "split: an entry already moved is not copied twice" "$(files)" "late-one-2.md"

# Refusals leave everything as it was.
new_repo
printf '# D\n\n## 2026-01-01 — A\n\ntext\n\n## No date here\n\ntext\n' > "$repo/docs/decisions.md"
cp "$repo/docs/decisions.md" "$tmpdir/orig.md"
run split
assert_eq "split: a heading without a date is refused" 1 "$rc"
assert_has "split: and its line is named" "$out" "docs/decisions.md:7"
assert_eq "split: refusal leaves the file alone" "$(cat "$tmpdir/orig.md")" "$(cat "$repo/docs/decisions.md")"
printf '# D\n\n## 2026-01-01 — A\n\n```\nnever closed\n\n## 2026-01-02 — B\n' > "$repo/docs/decisions.md"
run split
assert_eq "split: a code block that never closes is refused" 1 "$rc"

# The second write fails half way (file-size limit): the first file goes too.
{ printf '# D\n\n## 2026-01-02 — Small\n\ntext\n\n## 2026-01-01 — Huge\n\n'
  head -c 200000 /dev/zero | tr '\0' 'x'; printf '\n'; } > "$repo/docs/decisions.md"
cp "$repo/docs/decisions.md" "$tmpdir/orig.md"
out=$(cd "$repo" && ulimit -f 128 && "$se" decisions split 2>&1); rc=$?
assert_eq "split: a failed write exits 1" 1 "$rc"
assert_eq "split: a failed write removes the files it made" "" "$(files)"
if cmp -s "$tmpdir/orig.md" "$repo/docs/decisions.md"; then
  ok "split: a failed write leaves the original"
else
  notok "split: a failed write leaves the original"
fi

# --- check ------------------------------------------------------------------

new_repo
{ printf '# D\n\n## 2026-01-02 — Long and old\n\n'; body 50; printf '\n## 2026-01-01 — Short\n\ntext\n'; } > "$repo/docs/decisions.md"
commit log
git -C "$repo" checkout -q -b feature/x
run check
assert_eq "check: an old long entry passes untouched" 0 "$rc"
run split
commit split
run check
assert_eq "check: an old long entry passes when split moves it" 0 "$rc"
f="$repo/docs/decisions/2026-01-02-long-and-old.md"
sed '1a\
**Replaced by:** 2026-01-01-short.md
' "$f" > "$tmpdir/t" && cat "$tmpdir/t" > "$f"
run check
assert_eq "check: an old long entry passes when marked replaced" 0 "$rc"
sed 's/2026-01-01-short/2026-01-01-nowhere/' "$f" > "$tmpdir/t" && cat "$tmpdir/t" > "$f"
run check
assert_eq "check: Replaced by pointing nowhere fails" 1 "$rc"
assert_has "check: and names the target" "$out" "2026-01-01-nowhere.md"
git -C "$repo" checkout -q -- docs

{ printf '## 2026-02-01 — New and exact\n\n'; body 38; } > "$repo/docs/decisions/2026-02-01-new-and-exact.md"
run check
assert_eq "check: a new entry of 40 lines passes" 0 "$rc"
printf 'one more\n' >> "$repo/docs/decisions/2026-02-01-new-and-exact.md"
run check
assert_eq "check: a new entry of 41 lines fails" 1 "$rc"
assert_has "check: gives the length" "$out" "41 lines"
commit long
run check
assert_eq "check: a committed new entry is still new to the branch" 1 "$rc"
rm "$repo/docs/decisions/2026-02-01-new-and-exact.md"

put New_Decision.md '## 2026-02-02 — Named badly'
run check
assert_eq "check: a bad file name fails" 1 "$rc"
assert_has "check: suggests the name" "$out" "2026-02-02-named-badly.md"
rm "$repo/docs/decisions/New_Decision.md"
put 2026-02-03-wrong-date.md '## 2026-02-02 — Wrong date'
run check
assert_eq "check: a date that differs from the title fails" 1 "$rc"
rm "$repo/docs/decisions/2026-02-03-wrong-date.md"
put 2026-02-03-no-title.md 'Just text.'
run check
assert_eq "check: a file with no dated title fails" 1 "$rc"
rm "$repo/docs/decisions/2026-02-03-no-title.md"

printf '\n## 2026-02-04 — In the wrong place\n\ntext\n' >> "$repo/docs/decisions.md"
run check
assert_eq "check: a new entry in the old file fails once the folder exists" 1 "$rc"
assert_has "check: and is named" "$out" "In the wrong place"

# A project that never splits: old entries stay, new ones get their own file.
new_repo
printf '# D\n\n## 2026-01-01 — Old\n\ntext\n' > "$repo/docs/decisions.md"
commit log
git -C "$repo" checkout -q -b feature/y
printf '\n## 2026-01-02 — Appended\n\ntext\n' >> "$repo/docs/decisions.md"
run check
assert_eq "check: with no folder, the old file is still the place" 0 "$rc"
git -C "$repo" checkout -q -- docs
put 2026-01-03-new-one.md '## 2026-01-03 — New one'
run check
assert_eq "check: old entries beside a folder pass" 0 "$rc"

# --- found in review ---------------------------------------------------------

# The user's own git grep settings must not change what counts as an old entry.
new_repo
{ printf '# D\n\n## 2026-01-02 — Long and old\n\n'; body 50; } > "$repo/docs/decisions.md"
commit log
git -C "$repo" config grep.lineNumber true
git -C "$repo" config grep.column true
git -C "$repo" config color.ui always
run check
assert_eq "check: git grep settings do not make an old entry new" 0 "$rc"

# With no base branch to compare to, check must not answer "ok".
new_repo
git -C "$repo" branch -q -m master
{ printf '## 2026-01-02 — Long and new\n\n'; body 60; } > "$repo/docs/decisions.md"
commit log
run check
assert_eq "check: an unknown base branch exits 1" 1 "$rc"
assert_has "check: and names the base branch" "$out" "main"

# Footnotes and prose shaped like [label]: text are not links.
new_repo
printf '%s\n' '## 2026-01-01 — Notes' '' '[^1]: See the benchmark in the plan.' '[^2]: plan.md' \
  '[Update 2026-02-01]: this held up' '[Run]: done `now`' '[ref]: plan/c.md "The plan"' > "$repo/docs/decisions.md"
run split
assert_eq "split: only real link definitions are rewritten" '## 2026-01-01 — Notes

[^1]: See the benchmark in the plan.
[^2]: plan.md
[Update 2026-02-01]: this held up
[Run]: done `now`
[ref]: ../plan/c.md "The plan"' "$(cat "$repo/docs/decisions/2026-01-01-notes.md")"

# A single-file project names the newer entry by its title.
new_repo
commit base
git -C "$repo" checkout -q -b feature/z
printf '%s\n' '## 2026-01-02 — New way' '' 'text' '' '## 2026-01-01 — Old way' '' \
  '**Replaced by:** 2026-01-02 — New way' '' 'text' > "$repo/docs/decisions.md"
run check
assert_eq "check: Replaced by may name an entry's title" 0 "$rc"
run
assert_lacks "an entry replaced by title is hidden" "$out" "Old way"
run split
run check
assert_eq "check: that title still resolves after split" 0 "$rc"

# The marker counts only right under the title.
new_repo
commit base
git -C "$repo" checkout -q -b feature/z
put 2026-01-01-the-convention.md '## 2026-01-01 — The convention

Mark an old entry like this:

**Replaced by:** <new file>'
run
assert_has "a marker further down does not hide the entry" "$out" "The convention"
run check
assert_eq "check: a marker further down is not judged" 0 "$rc"

# A title that ends in code keeps its closing backtick.
new_repo
printf '%s\n' '## 2026-01-02 — Detected by `se codex`' '' 'text' '' '## 2026-01-01 — Old way' '' \
  '**Replaced by:** 2026-01-02 — Detected by `se codex`' > "$repo/docs/decisions.md"
run check
assert_eq "check: Replaced by may name a title that ends in code" 0 "$rc"

# A link target in angle brackets may hold a space.
new_repo
printf '%s\n' '## 2026-01-01 — Spaces' '' '[ref]: <plan/a b.md> "title"' '[x](<plan/c d.md>)' > "$repo/docs/decisions.md"
run split
assert_eq "split: rewrites targets in angle brackets" '## 2026-01-01 — Spaces

[ref]: <../plan/a b.md> "title"
[x](<../plan/c d.md>)' "$(cat "$repo/docs/decisions/2026-01-01-spaces.md")"

# No log at all: nothing to compare, so no base branch is needed.
new_repo
git -C "$repo" branch -q -m master
run check
assert_eq "check: a repo with no decisions passes without a base branch" 0 "$rc"

run check --strict
assert_eq "check with anything after it exits 2, not a silent search" 2 "$rc"
run split now
assert_eq "split with anything after it exits 2" 2 "$rc"

printf 'RESULT pass=%d fail=%d\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
