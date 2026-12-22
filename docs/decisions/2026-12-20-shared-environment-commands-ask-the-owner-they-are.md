## 2026-12-20 — Shared-environment commands ask the owner; they are not blocked

**Decided.** A project lists the commands that touch a shared environment under `confirm` in
`docs/architecture/guards.json`. A hook (`confirm-guard.sh`) answers a matching Bash command
with `permissionDecision: "ask"`, so Claude Code shows its own permission prompt naming the
environment. The same answer is used when `gh pr create` runs in a plugin repo whose plugin
files changed since the last tag with the version left alone. A `guards.json` that cannot be
read makes `confirm-guard` warn and let the command through, while the commit rule that
reads the same file (`placeholders`) refuses the commit. A worktree with no file of its own
uses the main checkout's for `confirm`, because a deploy from any branch touches the same
environment; `placeholders` follows each branch's own file, whose paths are that branch's.

**Why.** "Throw away the phone change" started a redeploy of dev although a principle line
already said to name the target first. A prompt is answered by the owner; anything the agent
types can become a reflex. Auto mode still shows a prompt a hook asked for, so the check
holds in the mode where it matters most. The version check asks instead of failing because a
release here is often several pull requests and only the last one bumps.

**Rejected.** An `SE_ENV=dev` prefix the agent adds to show it asked (the 14 Dec design): the
agent supplies its own proof. Blocking with exit 2 and an escape-hatch variable, as rule 4
does for commits on main: the same weakness, and the owner sees nothing. Asking on every
command while `guards.json` is broken: it freezes the session, so the cheap case (a commit)
fails closed and the constant case fails open with a warning. A version check in the test
suite: every work-in-progress branch would be red until the release commit. Placeholder
patterns on by default: they block hex fixtures and masks in projects that never asked.
