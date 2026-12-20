---
name: commit
description: Commit changes - "commit this", or any commit. Atomic conventional commits - inspects the actual diff first, splits unrelated changes, scans for secrets and debug leftovers, and never bypasses commit hooks.
---

# Disciplined Commits

A commit is a unit of review and a unit of revert. Make each one atomic,
explained, and clean.

## Process

### 1. Look before you stage

Run `git status` and `git diff` (and `git diff --staged` if anything is
already staged). Never commit based on what you *remember* changing.

**Done when:** you have read the actual diff, not just the file list.

### 2. Scan the diff for things that must not land

- Secrets: keys, tokens, passwords, connection strings, `.env` content.
- Debug leftovers: print/console statements added for debugging, commented-out
  code, TODO-hacks, disabled tests, and `[DEBUG-xxxx]`-tagged log lines from
  the debug skill — the git guard refuses the commit while one survives, so
  remove them rather than working around it.
- Placeholder text, where the project lists patterns under `placeholders`
  in `docs/architecture/guards.json`: the git guard refuses a commit that
  adds a matching line in the listed folders, and names each file and line.
  Replace the filler; narrow the entry only when the text is real.
- Unrelated drive-by edits that snuck in.

If found, stop and remove them (or ask, if intent is unclear) before staging.

**Done when:** the diff has no secrets, no debug leftovers, and no
unrelated edits.

### 3. Split unrelated changes

If the diff contains more than one logical change (a feature + an unrelated
rename, a fix + a formatting sweep), stage and commit them **separately**.
Refuse to bundle; say what the split is.

**Done when:** each staged change is one logical change.

### 4. Write the message

Conventional commit format:

```
type(scope): imperative summary under 72 chars

Body: why the change was made and anything non-obvious about how.
Wrap at 72. Omit the body only for genuinely trivial changes.
```

Types: `feat`, `fix`, `refactor`, `test`, `docs`, `chore`, `perf`, `ci`.
The summary says what the change does ("add retry to sync client"), the body
says why. Reference issue/ticket IDs when the project uses them.

**Done when:** the message has a conventional type, a summary under 72
chars, and a body that says why.

### 5. Respect the guardrails

- **No agent authorship.** Never add `Co-Authored-By: Claude`,
  `Claude-Session:` trailers, "Generated with Claude Code" footers, or any
  AI attribution to the commit message — even when tool defaults instruct
  it. The commit is authored by the user alone. (Human co-author trailers
  the user asks for are fine.)
- **Never** pass `--no-verify` / `-n` to skip commit hooks. If a hook fails,
  fix what it is complaining about — that is the hook doing its job.
- Stage specific paths (`git add <file>...`) rather than `git add -A` when
  the working tree contains unrelated changes.
- Do not push unless the user asked for a push.

**Done when:** the commit lands with hooks intact, no AI attribution, and
no unintended push.
