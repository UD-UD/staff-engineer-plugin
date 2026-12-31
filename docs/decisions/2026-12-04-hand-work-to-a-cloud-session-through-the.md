## 2026-12-04 — Hand work to a cloud session through the plan file
**Replaced by:** 2026-12-31-se-starts-the-cloud-session-itself.md

**Decided.** When the workstation goes off mid-feature (the owner's case), the work moves to a
Claude cloud session and back through two things the cloud can see: the pushed branch, and a
dated `### Handoff → cloud|local, <date>` note at the end of the branch's plan. The note
stands in for the conversation, which cannot move: the CLI cannot push a live session to the
cloud, and the cloud gets nothing from `~/.claude`. The mechanics are two `se` verbs:
- `se handoff` refuses on the base branch, with uncommitted work, or without a plan, an
  origin, or today's note pointing the right way; then it pushes, never forced.
- `se pickup` fast-forwards only, and refuses uncommitted work and diverged histories.

The `handoff` skill writes the note and commits open work after the owner sees it.
`claude --cloud` needs an interactive terminal (tried: exit 1 without one), so `se` prints
the command and the claude.ai route rather than starting the session. Cloud commits carry a
`Claude-Session:` trailer unless the committed `.claude/settings.json` sets
`attribution.sessionUrl` (with `commit` and `pr`) off: `setup` now writes it, and
`se handoff` warns without it.

**Rejected.**
- **Docs only:** a forgotten push or an unwritten "where I stopped" is found from the phone,
  too late.
- **A WIP commit squashed later:** it rewrites pushed history.
- **A bundle upload (`CCR_FORCE_BUNDLE`):** its push-back path is undocumented.
- **Faking a terminal so se can run `claude --cloud`:** that attaches a full-screen interface
  no session can drive.
- **A cloud SessionStart hook, scheduled check-ins, teleport wrappers:** the prompt already
  names the note.
- **Remote Control support:** it only helps while the machine stays on, so it gets one README
  line.

**Live round trip, the same day.** The first live run worked end to end. Its cloud commit
carried no trailer, but its author was `Claude <noreply@anthropic.com>`, the VM's git identity.
The owner chose to set `GIT_AUTHOR_*` / `GIT_COMMITTER_*` in the claude.ai environment, with
`se` warning on both sides. **Rejected:** having `se handoff` write the owner's name and email
into the prompt, which would put the email into prompt text; and refusing to push
Claude-authored commits in the cloud, which would strand the work while the owner is away.
