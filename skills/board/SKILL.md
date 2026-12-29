---
name: board
description: Project board - "show me the board", "open the board", "what's planned", "what is ready to build", "add an idea", "prioritise this", "new epic", "break this epic into tasks". One board of epics and tasks across every project; `se board` works out the columns.
---

# Project Board

`se board` works out each card's column (Idea, Prioritised, Engineering ready,
In progress, In review, Done) from the epic files, the plan, the branch and the
pull request. The user sets one thing, whether an idea is prioritised; nobody
sets anything else. This skill is the judgment around it.

## 1. Show it

**Open the board only when the user asks for it in that message.** Never at
session start, never after finishing a piece of work, never to be helpful. One
board serves every session, and a tab nobody asked for is what it exists to
prevent.

- Asked to open or show it: run
  `"${CLAUDE_PLUGIN_ROOT}/scripts/se" board open` and pass on what it prints.
- Asked what is planned or ready, or in a cloud session (`CLAUDE_CODE_REMOTE`
  is `true`, where there is no page): run
  `"${CLAUDE_PLUGIN_ROOT}/scripts/se" board` for this project, or `board --all`
  for every project (at the desk; in a cloud session run plain `board`), and
  answer from the output.

**Done when:** the user has what `board open` printed, or an answer taken from
this run's output.

## 2. Read it

Never restate the whole board. Say what answers the question: what is ready for
a builder, what is stuck in Prioritised and the reason the board prints, what
is in review.

Only an idea's priority is stored, so a card in any other wrong column is never
fixed by editing the board. The fix is in the work: tick the plan, fill the
missing section, open the pull request. When the rule itself is wrong, tell the
user it is a bug in the rule.

**Done when:** the question is answered, with the board's own reason for any
card that is stuck.

## 3. Write down an idea

Run `"${CLAUDE_PLUGIN_ROOT}/scripts/se" board add "<the idea, in the user's
words>"`. It creates the epic, `.se/epics/<name>.md` in the **main checkout**
(ignored by git), names it after the idea's first six words, and prints the
name. It works from a worktree too. The user can do the same on the page, with
the plus in the Idea column.

When the user gave more than a title, pass the rest in their words as the
paragraph under it: `board add --details "<the rest>" -- "<the idea>"`. Write no
task list, and do not plan the idea unasked.

**Prioritising is the user's call, never yours.** When they say an idea is
prioritised, run `board prioritise <name>`; `board deprioritise <name>` moves
it back. Both are for an idea with no task list yet. Never run either because
an idea looks important.

**Done when:** the epic shows under Idea or Prioritised as the user said, or
the user has the path and text.

## 4. Break an epic into tasks

Only when the user asks. Settle what is unclear with the `grill` skill, then add
`## Tasks` with one line per task:

```markdown
## Tasks
- <task-name>: one line saying what it is
```

A task is what one worktree and one pull request can carry. Its name uses only
letters, digits, dots, dashes and underscores. Task `x` is the worktree `x`
(branch `worktree-x`) and that branch's plan file. Each task is planned on its
own with the `plan` skill when its worktree starts.

Show the list and **wait for the user's yes** before writing it.

**Done when:** the approved tasks are in the epic file and show on the board.

## 5. Sync

`"${CLAUDE_PLUGIN_ROOT}/scripts/se" board sync` saves this project's `.se/`
folder to a `se-board` branch of its GitHub repository, so cloud sessions and
other machines see the same epics.

The first time in a project, tell the user that branch will appear there and
wait for their yes. After that, run it when they ask, and offer it in one line
before a `handoff` to the cloud.

**Done when:** the command exited 0, or the user has what it printed.

## 6. Forget or stop

Both only on request.

- `board forget <name>` takes a project off the board.
- `board stop` ends the board's server.

**Done when:** the command has run and the user has its answer.
