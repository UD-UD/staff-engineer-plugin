## 2026-12-04 — Keep project knowledge from drifting; make se work in cloud sessions

**Decided.** After fancy-chat needed a four-commit clean-up (root `CLAUDE.md` at 122 KB,
stale memory notes, 34 finished plans beside live ones, docs describing removed features,
Codex offered after the owner chose Claude-only reviews), se measures and tidies instead of
only stating rules: a new `se context` verb and board line report what loads at session start
against Claude Code's own budgets (CLAUDE.md 200 lines; memory index 200 lines / 25 KB) and
memory-index integrity; `setup` ships a generic context-budget test for the project's own CI;
the `pr` step files `docs/plan/<branch>.md` (and other finished plans) into
`docs/plan/archive/` on the branch, and `se` reads archived plans too; `se teardown` lists the
memory notes naming the branch; review checks living docs for leftovers of what the diff
removes or renames; `SE_CODEX=off|ask` (default `ask`) silences every Codex offer through
`se codex`; `PRINCIPLES.md` drops procedure the skills already hold (every rule and number
kept) with size budgets in the manifest test. The trim reached 6.1 KB, not the 5.0 KB
estimated at planning: the named procedure was ~1.3 KB, and going further would cut rules,
which the 2026-09-21 decision forbids — the budgets (6,400 / 1,550 bytes) are set at what it
reached. The plans to file are listed by a small read-only verb, `se plans`, so the `pr`
step reads a list rather than parsing the board. The owner also asked that se be installable in
Claude cloud sessions: the suite runs on Linux in CI, `se`'s `stat` call works on GNU, the
PATH hint stays quiet in cloud sessions, and the README documents the claude.ai account route.
`claude plugin validate --strict` showed claude.ai refuses a plugin with files in `bin/`, so
`bin/se` moved to `scripts/se` and a SessionStart hook (`se-on-path.sh`) puts `scripts/` on the
session PATH through `CLAUDE_ENV_FILE`; plain `se` and the skills' full path were both checked
in live headless sessions, local and with `CLAUDE_CODE_REMOTE=true` (owner: "keep both").

**Rejected — command guards and owner-only baseline commands (ideas 1 and 2).** Not chosen by
the owner.

**Rejected — teardown filing the plan.** It would be a commit on main.

**Rejected — an `se drift` verb.** What hurt fancy-chat was mostly meaning, which no grep
finds; dead paths are covered by the template test in CI.

**Rejected — an `always` value for `SE_CODEX`.** Codex was only ever an extra opinion; the
Claude reviewers always run.

**Rejected — `setup` writing `extraKnownMarketplaces` into project settings, or a setup-script
install, for cloud sessions.** Anthropic-hosted cloud sessions never show the trust dialog
those settings need, and the docs do not say `claude` is on PATH at setup time.

**Rejected — keeping `bin/se` as a symlink to `scripts/se`.** Tried: validate still refuses
the plugin. **Rejected — a second, `bin/`-free plugin for the cloud.** It would duplicate the
whole tree.
