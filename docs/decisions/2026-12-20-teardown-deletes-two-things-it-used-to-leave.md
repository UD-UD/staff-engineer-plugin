## 2026-12-20 — Teardown deletes two things it used to leave to the caller

**Decided.** `se teardown` now does two things itself that it used to refuse or leave to git:
- It deletes the branch with `git branch -D`, after proving with
  `git merge-base --is-ancestor` that the branch is contained in the same base ref the merge
  gate judged against (`origin/<base>`, fetched first). The proof is a refusal gate that runs
  before anything is removed, and it is taken on the branch's tip commit: if the tip has moved
  by the time the `preDelete` hooks finish, teardown refuses, and it checks once more before
  the delete.
- It removes gitignored files that exist only in the worktree, when the repo's
  `worktree.json` lists them under `backup` and a verified copy has been written to
  `<backupDir>/<name>-<date>-<time>/`. Everything not listed still refuses, with the old
  message.

**Why.** Worktree cleanup was the most frequent request in the usage report for 2026-10-10 to
2026-12-13 (5 of 20 sessions). Each one needed a `git pull` on main first, because
`git branch -d` compares against whatever the main checkout has checked out, and each one
stopped while a local database and a settings file were copied by hand. Both steps are
mechanical, so they belong in the script. The rule "teardown never deletes your files for
you" becomes "teardown deletes only what you declared, after it has checked the copy".

**Rejected.** Fast-forwarding the main checkout's `main` so `-d` would pass: it changes files
in a checkout the owner may be working in. A fixed backup folder inside `.git`: nobody would
find the copies. Backing up every unique ignored file without a list: a worktree's build
output and caches would be copied on every cleanup. A `--force`: the plugin has never had one.
