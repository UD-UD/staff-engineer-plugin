# Cleanup in one go

Pull request 1 of 3 for release 0.5.0. Approved by the owner on 2026-12-20 from the page
"se 0.5.0 plan: what is worth building" (pieces 1 and 11), after a second opinion from Codex
Astra that reached the same verdicts.

## Why

Worktree cleanup was the most frequent request in the usage report (5 of 20 sessions between
2026-10-10 and 2026-12-13) and the owner typed "merged, file and clean up" again on 14 and 18
December. Each cleanup today is one `se teardown <name>` at a time, needs a `git pull` on main
first, and stops for a manual backup whenever the worktree holds a local database or settings
file. The board prints three lines for a finished worktree where one is enough. Separately, the
plan this work comes from lived only in a doc and took a transcript search to find.

## What changes

1. **Several names.** `se teardown a b c` runs each name through the same gates, in order. A
   refusal on one does not stop the others. It ends with a summary of what was removed and what
   was refused, and exits non-zero when anything was refused. One name behaves exactly as today.
2. **No pull first.** `se teardown` fetches the base branch from `origin` before it judges
   "merged" (best effort: no prompt, short timeout, a one-line note when `origin` cannot be
   reached, then it judges against the last fetched state). The branch is deleted after `se`
   itself proves its tip is an ancestor of the base ref, so a stale local `main` no longer makes
   the delete fail.
3. **Backup of declared files.** `worktree.json` gains an optional `backup` list (entries like
   `copy`: `{"path": ..., "why": ...}` or a bare string; a path is a file or a directory) and an
   optional `backupDir` string (relative to the main checkout, or absolute; default
   `scratchpad/worktree-backups`). When every refusal gate has passed, teardown copies each
   declared path that exists in the worktree and is not identical to the main checkout's copy to
   `<backupDir>/<name>-<YYYYMMDD-HHMMSS>/<path>`, checks the copy, and only then removes the
   worktree. The two "would be lost" gates treat a declared path, and anything under it, as
   safe. A failed copy refuses the teardown and leaves the worktree whole. Nothing undeclared is
   ever copied or deleted: those refusals stay.
4. **One board line per finished worktree.** A worktree the board tells you to tear down no
   longer also gets "no plan file → start one" and "stale … abandoned?". The red lines
   (uncommitted files, unticked plan items) stay.
5. **Plan drafts stay findable.** A `scratchpad/plan-draft-*.md` in the main checkout is listed
   by `se plans` and counted in one board line. The plan skill says a plan written for another
   repository is saved there under that name; the worktree skill says to move it into
   `docs/plan/` when its worktree starts.

## Non-goals

- No `--force`, no "remove everything merged" flag, no new listing command: the board is the list.
- No globs in `backup` paths.
- No fetch from the status board: it stays instant and works offline.
- Squash merges are still not recognised as merged (unchanged; `git branch --merged` cannot see them).
- No version bump here: the release step of 0.5.0 does it.

## Decisions

- Each name runs in a subshell, so the existing `exit 1` refusals become that name's result
  without rewriting the function.
- `git branch -D` replaces `git branch -d`, guarded by `git merge-base --is-ancestor <branch>
  <base ref>` run by `se` first. It is the check `-d` makes, pointed at the ref the merge gate
  already used instead of at whatever the main checkout has checked out.
- Backups are copied last, after the gates, so a refused teardown leaves no half-made backup.
- "se teardown never deletes them for you" still holds for anything not declared in `backup`.
- Added by the staff review (TODO 6):
  - The ancestor proof is taken on the branch's tip commit. Teardown refuses if the tip
    or the worktree's HEAD has moved once the `preDelete` hooks finish, and checks the tip
    again before `git branch -D`.
  - `backup` is read from the main checkout's `worktree.json` as well as the worktree's, so an
    entry added on main covers worktrees that already exist. `backupDir` is main's, else the
    worktree's, else the default.
  - Refused as config errors before anything moves: a `backupDir` inside the worktree being
    removed, a `backup` entry of `.` or with an empty or `.` segment, and overlapping entries.
  - A `backup` entry that is a symlink is copied as the file or folder it points to.
  - The fetch never asks for a password. It leaves a caller's `GIT_SSH_COMMAND` or `GIT_SSH`
    alone and builds on `core.sshCommand`; an askpass program is not used.

## Files

`scripts/se`, `tests/test-se.sh`, `tests/test-se-board.sh` (new), `skills/worktree/SKILL.md`,
`skills/plan/SKILL.md`, `skills/status/SKILL.md`, `skills/setup/SKILL.md` (only where it lists
the `worktree.json` keys), `README.md`, `CHANGELOG.md`, `docs/decisions.md`.

## TODO

- [x] 1. Several names in `se teardown`. Verify: new tests in `tests/test-se.sh` — three
      worktrees (merged and clean, merged and dirty, not merged) in one command remove exactly
      the first, name both refusals with today's reasons, print the summary, exit 1; a
      one-name run prints what it prints today. `bash tests/run.sh` green.
- [x] 2. Board: one line per finished worktree, and plan drafts listed. Verify: new
      `tests/test-se-board.sh` — a merged, clean, plan-less, 8-day-old worktree yields exactly
      one anomaly line naming it; a merged dirty one keeps its red line; a draft in
      `scratchpad/` appears in `se plans` and as one board line; no drafts, no line.
      `bash tests/run.sh` green.
- [x] 3. Fetch before judging, and delete the branch on `se`'s own ancestor check. Verify:
      tests with a local bare `origin` — a branch merged on `origin` while local `main` and
      `origin/main` are stale is torn down and its branch deleted; an unreachable `origin`
      prints the note, does not hang, and judges against the last fetched state; a repo with no
      `origin` behaves as today. `bash tests/run.sh` green.
- [x] 4. `backup` and `backupDir`. Verify: tests — a declared unique file and a declared
      directory are copied to the stamped folder with identical content and the worktree goes;
      a declared file identical to main's is not copied; an undeclared unique ignored file
      still refuses and no backup folder is made; an unwritable `backupDir` refuses and the
      worktree survives; the default folder is used when `backupDir` is absent.
      `bash tests/run.sh` green.
- [x] 5. Skills and docs: worktree skill (step 2 keys, step 5 batch path, draft hand-over),
      plan skill (draft rule), status skill (drafts line), setup skill key list, `se help`,
      README, CHANGELOG `Unreleased`, `docs/decisions.md`. Verify: `bash tests/run.sh` green
      (manifest and budget checks included); every new verb form and key appears in `se help`.
- [x] 6. Staff review of the whole branch diff; fix what it finds. Verify: no open findings.
