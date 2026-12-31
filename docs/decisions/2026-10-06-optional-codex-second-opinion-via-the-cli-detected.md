## 2026-10-06 — Optional Codex second opinion via the CLI, detected by `se codex`
**Replaced by:** 2026-12-31-consult-an-outside-reviewer-amp-by-default.md

**Decided.** When the Codex CLI is installed and logged in (`se codex`:
`command -v codex`, then `codex login status`), `plan`, `pr`, `review` and
`debug` offer it in one line as a second model; nothing changes when it is
not. `plan` and `pr` combine the offer with check-sins (`pr` once, not in its self-review too); `review` offers it only for
uncommitted work and the current branch against its base (the two scopes
`codex review` reviews identically); `debug` offers a read-only diagnosis
once every hypothesis is dead, from a redacted note. Each offer says Codex can read any file in the repo (a read-only sandbox stops writes, not reads). Plan and debug runs get a
snapshot as input, review holds edits until Codex is collected, and every run writes a fresh result file; a failure is reported, never
read as "no findings". The plan for this was itself checked by both the
inquisitor and Codex: they overlapped on 2 points and each caught issues
the other missed.

**Rejected — calling the Codex plugin's `/codex:review` or
`/codex:adversarial-review`.** Both are `disable-model-invocation: true`,
so a skill cannot call them, and it would tie `se` to another plugin's file
layout.

**Rejected — detecting with `command -v codex` alone.** A logged-out Codex
would fail mid-review; the login check costs ~0.05s.

**Rejected — Codex writing the debug fix.** It would bypass
regression-test-first and edit the tree outside the session's control.

**Rejected — Codex on commit ranges or PRs.** `codex review` only takes
uncommitted, a base branch, or one commit; anything else reviews a
different diff from the one the staff reviewer saw.
