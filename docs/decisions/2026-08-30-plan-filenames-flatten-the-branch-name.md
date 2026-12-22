## 2026-08-30 — Plan filenames flatten the branch name

**Decided.** The plan file is `docs/plan/<branch>.md` with every character
outside `[A-Za-z0-9._-]` replaced by `-`. `se` looks for the exact branch name
first and the flattened form second, then falls back to "there is exactly one
plan here".

**Why.** Claude Code's own worktrees turn `fix/mobile-keyboard-and-touch` into
branch `worktree-fix+mobile-keyboard-and-touch`, and the plan was written with
the `+` flattened. Looking only for the exact name reported "no plan file" for
a worktree whose plan was sitting right there, with blank TODO progress and a
false anomaly. The rule is now stated in the plan and worktree skills so the
writer and the reader agree.
