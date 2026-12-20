# Checks and prompts (0.5.0, pull request 3)

Pieces 3, 5 and 6 of the approved 0.5.0 plan: a version check when a pull
request is opened, a placeholder-text check a project switches on, and a
confirmation prompt before a command that touches a shared environment.

## Problem

- A fix merged with plugin files changed and the version left alone, so no
  installed copy picked it up; a second "Version" release was needed (PR 17
  then PR 18).
- `xxxxxxxxxxxx` filler was committed into a screen.
- "Throw away the phone change" started a redeploy of dev. A principle line
  already said to name the target and did not stop it.

## Approach

All three are PreToolUse checks on Bash commands, decided by a script.

**Piece 6: confirm before a shared-environment command.** A new hook,
`confirm-guard.sh`, reads `docs/architecture/guards.json` from the repo the
command runs in. When the command matches a `confirm` entry the hook answers
`permissionDecision: "ask"`, so Claude Code shows its own permission prompt
with the environment, the matched text and the entry's `why`. Auto mode still
shows a prompt a hook asked for, so the owner is asked in every mode where
someone can answer; in a `-p` run the call is denied and the reason reaches
Claude.

**Piece 5: placeholder text.** `git-guard.sh` rule 7, on `git commit`. Off
unless `guards.json` lists `placeholders`, each with a pattern and the
folders it applies to. It looks only at lines added over `HEAD`, in the
index and in the working tree (staged, unstaged and untracked): the index is
what a plain commit takes, and `git add x && git commit` arrives as one
command with nothing staged yet. While a merge is being concluded a line
counts only when neither parent has it.

**Piece 3: version check.** `git-guard.sh` rule 8, on `gh pr create`, only in
a repo with `.claude-plugin/plugin.json`. When files an installed copy runs
changed since the nearest `v*` tag and `plugin.json` still carries that
tag's version, the hook answers `ask`: a release made of several pull
requests says yes, a forgotten bump gets caught. A marketplace entry whose
version differs from `plugin.json` is blocked outright, since that is never
intended.

### `docs/architecture/guards.json`

```json
{
  "confirm": [
    {"match": "pnpm deploy:dev", "env": "dev", "why": "Deploys the worker to dev"},
    {"match": "wrangler deploy*--env production", "env": "prod"}
  ],
  "placeholders": [
    {"pattern": "x{6,}", "paths": ["src/"], "why": "Filler left in a screen"}
  ]
}
```

- `confirm[].match`: literal text, `*` for any run of characters. It must
  start and end on a word edge, so `deploy:dev` does not match
  `deploy:development`. Runs of whitespace compare equal. `env` is required,
  `why` optional. Several matching entries are all named in one prompt.
- `placeholders[].pattern`: a regular expression, case-insensitive. `paths`
  is required: repo-relative folders or files. `why` optional.
- A missing file or missing key switches that check off.

### Alternatives considered

- **`SE_ENV=dev` prefix the agent types** (the 14 Dec design): rejected in
  the value check. The agent can add it as a reflex; a permission prompt is
  answered by the owner.
- **Version check in the test suite**: turns every work-in-progress branch
  red until the release commit. Asking at pull-request time fits a release
  built from several pull requests.
- **Placeholders on by default** (`x{6,}`, `lorem ipsum`): blocks hex
  fixtures and masks in projects that never asked.
- **A key in `worktree.json`**: that file describes a worktree's life;
  these are fences. One new file keeps both guards' config together.

## Files

| File | Change | Why |
|---|---|---|
| `hooks/scripts/confirm-guard.sh` | create | Piece 6 hook |
| `hooks/hooks.json` | change | Register it for Bash |
| `tests/test-confirm-guard.sh` | create | Table of cases for the hook |
| `hooks/scripts/git-guard.sh` | change | Rules 7 and 8 |
| `tests/test-git-guard.sh` | change | Cases for rules 7 and 8 |
| `skills/setup/SKILL.md` | change | Ask which commands touch a shared environment, write `guards.json` |
| `skills/pr/SKILL.md`, `skills/commit/SKILL.md` | change | One line each on the new prompt and the new block |
| `README.md`, `CHANGELOG.md`, `docs/decisions.md` | change | Document the file, the prompt, the two rules |

## Non-goals

- No guard on tools other than Bash (an MCP deploy tool is not covered).
- No `se` verb, no board line, nothing at session start, nothing in
  `PRINCIPLES.md`.
- No default placeholder patterns, no inline "ignore this line" marker.
- No ship skill, no environments map (ideas 1 and 2 come later).
- `scripts/se` is not touched (pull request 21 is open on it).

## Risks

- A deploy reached through a wrapper script or alias the project did not
  list is not caught. `setup` asks for every entry point; the prompt errs
  toward asking (`grep "pnpm deploy:dev"` prompts too).
- A broken `guards.json` cannot ask on every command without freezing the
  session, so `confirm-guard` warns and lets the command through; the commit
  rule, which is rare and cheap to block, refuses until the file is fixed.
- The version prompt appears on every pull request of a multi-PR release.
  One click each.
- `python3` missing: both hooks let everything through, as `git-guard` does
  today.
- `README.md`, `CHANGELOG.md`, `docs/decisions.md` and `skills/setup` are
  also changed by pull request 21: rebase onto main once it merges, before
  this branch is pushed.

## Test plan

- `tests/test-confirm-guard.sh`: no file → silent; match → `ask` naming env,
  text and why; word edges; `*`; whitespace runs; two environments in one
  prompt; cwd in a subfolder and in a linked worktree; not a git repo;
  broken JSON and a bad entry → warning, valid entries still ask; empty
  command.
- `tests/test-git-guard.sh` rule 7: added line blocked with file:line; a
  line already in `HEAD` allowed; outside `paths` allowed; untracked file
  blocked; a new binary file skipped; unstaged change blocked; no config allowed; first commit (no
  `HEAD`); bad regex and missing `paths` block naming the entry; not a
  `git commit` → untouched.
- `tests/test-git-guard.sh` rule 8: unbumped → `ask`; bumped → silent; only
  docs/tests changed → silent; no tag → silent; not a plugin repo → silent;
  marketplace version mismatch → blocked; `gh pr view` untouched.
- `bash tests/run.sh` green, no fewer passes than the 481 baseline.

## TODO

Wave 1 (parallel):
- [x] 1. A command matching a `confirm` entry gets Claude Code's permission prompt naming the environment → verify: `tests/test-confirm-guard.sh` green, hook registered, manifest test green
- [x] 2. A commit adding listed placeholder text in a listed folder is refused with file:line → verify: rule 7 cases green
- [x] 3. `gh pr create` in a plugin repo with changed plugin files and an unbumped version asks first → verify: rule 8 cases green

Wave 2:
- [x] 4. Setup, pr and commit skills, README, changelog and decisions describe the file, the prompt and the two rules → verify: manifest test green, every claim matches the code
- [x] 5. Staff review of the branch diff, findings fixed → verify: `bash tests/run.sh` green
  - One staff review and three Codex Astra passes. Fixed from them: rule 7
    now reads the index as well as the working tree, forces the diff's
    shape against `diff.*` settings, unquotes file names, refuses a path
    that does not exist, fails closed when it cannot run, leaves a merge's
    inherited lines and `guards.json` itself alone, and reads a new symlink
    as git stores it; rule 8 reads the committed manifests; `confirm-guard`
    falls back to the main checkout's file, treats spaces beside `*` as
    part of the wildcard and sees through a backslash-newline.
  - Checked live: a `claude -p` run with Bash allowed and this plugin
    loaded was refused a matching command, with the hook's reason. The
    interactive prompt in auto mode is taken from the Claude Code docs, not
    seen.
  - Left as documented limits: a plain `mv` reads as a new file until
    staged; a release tag not fetched locally hides an unbumped version.
