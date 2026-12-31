## 2026-12-31 — Consult an outside reviewer: Amp by default, Codex on request

**Context.** The first review of a change was done by the Claude `staff-reviewer` agent, the same
model family that built it. Codex was offered beside it and read the live folder, git-ignored
files included. The owner asked for the reviews to run on Amp.

**Decided.** With Amp installed and logged in, `/se:review` gets its first review from Amp, and
`plan` and `debug` offer it. Amp works in a throwaway copy of the tracked files, under a plugin
that refuses edits and any command off a short read-only list. Codex runs only when the owner
names it, in the same kind of copy. No model is chosen or reported unless the owner names one.
Without Amp, or when a run fails, the Claude reviewer runs. The sin check and `peer` stay on
Claude. `se consult` takes the place of `se codex`, and a script, `scripts/consult`, does the run.

**Why.** A reviewer outside the family that built the change does not share its habits. The copy
keeps the reviewer away from the real files, the knowledge base and the case lists.

**What this replaces.**
- All of 2026-10-06, "Optional Codex second opinion via the CLI"
  (2026-10-06-optional-codex-second-opinion-via-the-cli-detected.md).
- One sentence of 2026-12-04, "Keep project knowledge from drifting"
  (2026-12-04-keep-project-knowledge-from-drifting-make-se-work.md): "the Claude reviewers
  always run". The rest of that entry stands.

**Rejected.**
- **Skill wording only, no script:** the session would build the copy and call Amp by hand each
  time, and the one mistake is Amp running in the live folder.
- **Amp wrapped in a Claude agent:** puts Claude between the owner and the reviewer again, and
  lets it filter the findings.
- **Amp in the live folder, told only to be read-only:** Amp runs tools without asking.
- **The name `peer`:** already taken by the agent that rules on a removed test.

**What it costs.** Each run of Amp leaves a private thread in the owner's Amp account and uses
credits. Amp's interface is young, so a changed Amp makes the run fail. Amp cannot run tests. The
plugin is a filter and not a wall. Anything that called `se codex` breaks.
