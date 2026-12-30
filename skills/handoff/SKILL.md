---
name: handoff
description: Handoff - "hand off", "I'm leaving my desk", "continue this in the cloud", "the laptop is going off", "pick up from the cloud". Moves the branch to a Claude cloud session and back through the plan file and GitHub; `se handoff` and `se pickup` do the mechanics.
---

# Handoff — the machine goes off, the work carries on

A cloud session clones the **pushed** branch. It gets none of this
conversation and none of `~/.claude`, so memory, user settings and local
plugins stay behind. The plan file carries the work: a Handoff note in it
stands in for the conversation. `se` does the mechanics, and this skill
writes the note.

Which way: with `CLAUDE_CODE_REMOTE=true` you are in the cloud, handing back
to the desk (`→ local`); otherwise you are handing to the cloud (`→ cloud`).
Back at the desk after a cloud session, go straight to step 5.

### 1. Find the plan

`docs/plan/<branch>.md` (the name the `plan` skill gives it), or
`docs/plan/archive/<branch>.md` once a PR has filed it; the note goes in
whichever exists. If there is no plan, stop and offer `/se:plan`: without one the other side starts blind, and
`se handoff` refuses.

### 2. Write the Handoff note

Tick the TODO items that are done. Then add the note at the very end of the
plan, under a `## Handoffs` heading (create it after `## TODO` if missing):

```markdown
### Handoff → cloud, 2026-12-04
**Done:** what this session finished, by TODO item number.
**Next:** the exact next step: the command to run, the file to open, the test that is red.
**Open questions:** what is undecided, and who decides it.
**Only in this conversation:** decisions made in chat and not yet written down; facts from memory notes the other side needs; anything the user said not to do.
```

Date it with `date +%F`, and write `→ local` when handing back from the
cloud. The note is pushed, so it holds nothing secret. Write plain sentences
and never `- [ ]`, which `se` counts as a TODO item. Fill every part; write
"none" rather than dropping one. A decision that passes the
`plan` skill's gates goes in the decision log now, not only in the note.

**Done when:** the plan's last Handoff heading is today's and points the
right way, with all four parts filled.

### 3. Commit, after the user sees it

Leaving is the user's request to push. What gets pushed is still theirs to
see first, so show the files and the commit messages and wait for a yes.

- Follow the `commit` skill: conventional messages, the why in the body, no
  AI attribution of any kind, never `--no-verify`.
- Unfinished work is committed as it is, and its message says so (for
  example "parser half-done, tests red — see the plan's Handoff note").
- The note gets its own commit: `docs(plan): hand off <branch> to the cloud`.

### 4. Hand it over

At the desk, if the project uses the board (`.se/epics` exists in the main
checkout), first offer `se board sync` so the cloud session sees the same cards;
the first sync in a project needs the user's yes (see the `board` skill).

Run `"${CLAUDE_PLUGIN_ROOT}/scripts/se" handoff`. It refuses until everything
is committed and the note is right; fix what it names and run it again.
Never push around it and never force.

- **At the desk**, relay the two routes it prints, verbatim:
  - The `claude --cloud "…"` command, which the user runs in a terminal on
    this machine before leaving. It needs an interactive terminal, so it
    cannot run from this session.
  - The claude.ai/code route for the phone, with the same prompt.
- **In the cloud**, tell the user to run `se pickup` at the desk.
- **If it warns about attribution:** cloud commits would carry a
  `Claude-Session:` trailer.
  - Offer to add the switches to `.claude/settings.json` as their own commit
    before leaving:
    `{"attribution": {"commit": "", "pr": "", "sessionUrl": false}}`.
  - Use `git add -f` if a global ignore hides `.claude/`.

**Done when:** `se handoff` exited 0 and the user has the route.

### 5. Back at the desk

In the branch's worktree, run `"${CLAUDE_PLUGIN_ROOT}/scripts/se" pickup`. It
fast-forwards to the cloud's commits and prints the cloud's note; carry on
from its **Next**. If it refuses:

- **Uncommitted work here:** show it, and the user decides whether to commit
  it or move it aside. Never discard it.
- **Diverged:** both sides moved on. Show both lists and ask how to combine
  them (rebase or merge). Never force anything.

## In a cloud session

- Work on the branch the session was given. Never create a worktree and never
  tear one down; both happen at the desk.
- `se board` reads cards here but gives out no new ids.
- No AI attribution in commits, as everywhere. If `se handoff` warns that
  commits are authored as Claude, tell the user; the fix is the environment
  variables under "One-time setup" below. Don't re-author the commits on a
  guess.
- If the checkout has no `origin`, add the repo's GitHub URL as `origin` and
  fetch the branch. (Seen live: a cloud checkout arrived without one.)

## One-time setup (the user, once per repo)

The README's "Leaving your desk" section has the steps:

- the Claude GitHub App on the repo;
- se added on claude.ai;
- the attribution switches committed;
- `GIT_AUTHOR_NAME`, `GIT_AUTHOR_EMAIL`, `GIT_COMMITTER_NAME` and
  `GIT_COMMITTER_EMAIL` set to the user's own in the claude.ai cloud
  environment. Otherwise the cloud commits as
  `Claude <noreply@anthropic.com>`, and `se` warns about it on both sides.
- branch protection on the base branch.
