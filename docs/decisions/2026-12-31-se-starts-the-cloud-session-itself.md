## 2026-12-31 — se starts the cloud session itself

**Decided.** `se handoff --start` pushes and then starts the cloud session, and keeps its link
with the branch in the local git config. It runs `claude --cloud "<prompt>"` in a
pseudo-terminal it holds. When it cannot start the session it prints the command, as before.

**Why.** The owner asked to be rid of the errands: paste a command, paste the answer back. A
trial showed the old reason for only printing it no longer holds. `claude -p … --cloud` is
refused, but in a pseudo-terminal `claude --cloud` exits by itself with the session's address
and shows no full-screen interface. It is not a documented interface for scripts, so the
address is read by its shape, and there is never a second start.

**What stays from 2026-12-04** (hand work to a cloud session through the plan file):
- The dated Handoff note in the branch's plan stands in for the conversation.
- `se handoff` refuses uncommitted work, the base branch, or a missing plan, origin or note.
- A push is never forced, and `se pickup` is fast-forward only, refusing diverged histories.
- Cloud commits: attribution off in the committed settings, and the owner's `GIT_AUTHOR_*` /
  `GIT_COMMITTER_*` in the claude.ai environment, with `se` warning on both sides.
- Still rejected: docs only, a WIP commit squashed later, a bundle upload, a cloud
  SessionStart hook or teleport wrappers, Remote Control support, the owner's email in the
  prompt, and refusing to push Claude-authored commits.

**Rejected.**
- **A Rex tab as the starter:** not needed; the pseudo-terminal works wherever Python does.
- **Finding the cloud's branch by name:** it is named after the session's title, so `se pickup`
  looks for a new hand-back note in the plan instead.
- **The link saved in the plan file:** it would be pushed, and a session link does not belong
  in the repository's history.
- **Writing the tracking record by hand after an https push:** rewriting the address for that
  one command makes git record it itself.
