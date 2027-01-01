# Amp reviews in a window you can watch, and re-reviews that remember

## In plain words

When Claude asks Amp for a review, a real Amp window opens beside Claude Code
and you watch the review happen. You can type your own thoughts into it, and
Amp can still read the code there after the review is done. A second review of
the same work in the same Claude session goes on in the same Amp conversation,
so Amp can say whether what it found before is fixed. Without that window
everything works as it did before. We know it works when a real review shows
up live, its findings reach Claude, and a second review picks up the first.

## Problem

`scripts/consult` runs Amp unseen and starts a new thread every time. The owner
cannot follow a review, cannot add to it, and a re-review starts from nothing.

Settled with the owner on 2027-01-01:

- The window is Amp's own, not a log of its output, and typing in it is wanted.
- A review goes on in the same thread for the same Claude session and branch.
  A plan consult does for the same plan. A diagnosis always gets a new thread.
- Claude still sends only the scope and one line of what was asked. Amp
  remembers only what was said in its own thread.
- Amp can read the code between reviews: the read-only copy stays.
- A thread that cannot be continued is replaced by a fresh one, said in one
  line. Only when that fails too does the Claude reviewer take over.
- Unchanged: the copy, the read-only plugin, the private thread, no model
  named, and everything outside Rex.

What Amp was seen to do (throwaway repository, 2026-12-31 and 2027-01-01):

- A thread that is open in one Amp is refused to another ("already open and
  active in another Amp"), and a window opened on a thread that a script is
  running shows nothing. So the run has to happen inside the window.
- `amp threads new` gives an empty private thread, and a window can open it.
- A message typed from outside lands and runs; no permission is asked; the
  plugin's refusals hold in the window.
- `amp threads export` shows a turn's end: the last assistant message is
  `complete` with `end_turn`. While it works the last message is the user's or
  a tool's, or `complete` with `tool_use`.
- A note typed in the middle of a turn joins that turn.
- Escape twice stops a turn. The message is then marked `cancelled`, or, when a
  tool or the oracle was running, that tool's result is.
- Closing the window in the middle of a turn frees the thread at once.

## Approach

`consult` keeps the copy and the thread, and asks a small script of the owner's
to show the window. The script's path is in `SE_CONSULT_WINDOW`; the one for Rex
lives in the owner's dotfiles, so the plugin knows no terminal.

- **A kept folder per piece of work**, `~/.se/consult/<key>/`, holds the copy,
  the thread's name and a lock. The key is made from the session, the
  repository, the kind and the branch or plan name. The copy is refreshed in
  place, because a window is standing in it. Folders unused for a week go, and
  those without a thread (a diagnosis in a window) at once, but never one that a
  consult or an open Amp window holds a lock on.
- **The window script** has three verbs: `ask` shows a thread and types one
  line into it, `look` says whether it is still shown and whether Amp is at
  work, `stop` interrupts it.
  The line points at a request file in the copy and carries an id.
- **The answer** is the first finished turn after the line with that id, read
  from the thread. Turns the owner types are never taken for it.
- **Order of fallbacks**: the window, then the same thread without a window,
  then a fresh thread, then (as today) the Claude reviewer. The time limit, a
  stop by the owner and a changed copy end the run at once. After a stop by the
  owner Claude asks before another reviewer takes over.
- **What is remembered after a fallback**: when only the window failed and still
  has the thread open, the next consult goes on in that thread. A thread that
  gave an error or no answer is replaced by the fresh one.
- **Amp waiting without an answer** counts as a stop: Escape before Amp has
  written a word leaves no mark in the thread (seen on 2027-01-01).

Rejected:

- **A log of Amp's output in a pane:** it is not Amp's window, and nothing can
  be typed into it.
- **A window that watches a run started elsewhere:** Amp does not show it.
- **Rex commands in the plugin:** ties it to one terminal.
- **One thread for everything:** mixes unrelated work and never stops growing.

## Files

| Repository | File | Change |
|---|---|---|
| plugin | `scripts/consult` | changed: kept folder, thread memory, the window run, fallbacks |
| plugin | `skills/review/SKILL.md` | changed: what a re-review does, the window |
| plugin | `skills/plan/SKILL.md` | changed: passes the plan's name |
| plugin | `README.md` | changed: the window, the setting, where copies are kept |
| plugin | `docs/status-and-limitations.md` | changed: what it costs and cannot do |
| plugin | `docs/decisions/2027-01-01-amp-works-in-the-owner-s-own-window.md` | new: the decision |
| plugin | `CHANGELOG.md` | changed |
| plugin | `tests/test-consult.sh` | changed: a session or window setting in the caller's shell must not reach it |
| plugin | `tests/test-consult-window.sh` | new: threads, kept copies, the window |
| plugin | `tests/test-consult-review.sh`, `tests/test-consult-offers.sh`, `tests/test-consult-docs.sh` | changed: wording |
| dotfiles | `claude/amp-window.sh` | new: the window script for Rex |
| dotfiles | `etc/symlink_dotfiles.sh`, `home/.zshenv.sh` | changed: link it, and set `SE_CONSULT_WINDOW` in Rex |
| dotfiles | `docs/neovim-and-rex.md`, `README.md`, `CLAUDE.md` | changed: how it fits together |

## Test plan

- A second review of the same branch in the same session goes on in the first
  one's conversation, and another branch or session starts a new one.
  - Stand-in `amp` that keeps threads in files, `tests/test-consult-window.sh`.
- Two consults for the same plan share a conversation, two plans do not, and
  two diagnoses never do.
- After a second review Amp sees the code as it is now, and the folder its
  window stands in was never taken away.
- A review in the window brings back Amp's answer, and never a turn the owner
  typed.
  - Stand-in window script that appends to the same thread files.
- When the window cannot be used, or is closed half way, the review still comes
  back with an answer.
- When the owner stops the review in the window, or the time runs out, Amp is
  stopped and the run says so.
- Without the setting nothing changes.
  - The 303 checks of `tests/test-consult.sh` stay green. Only its
    `unset` line changes, to keep the caller's own settings out.
- In Rex, a real review opens the window beside Claude Code without taking the
  keyboard, shows the work live, and a second one goes on in it.
  - By hand, on a throwaway repository.

## Non-goals

Codex in a window, other terminals, threads shared between sessions, tidying
old threads in the Amp account.

## Risks

- **Typing at the same moment** as the script can garble its line. The id then
  never shows up in the thread and the run goes on without the window. A line
  being typed gets 20 seconds first; after that the request is sent with it.
- **Amp's interface is young.** The thread's shape, the "already open" rule and
  the window's look may change. Each surprise leads to a fallback.
- **Code on disk:** kept copies stay under `~/.se/consult`, readable by the
  owner only, until a week after their last use.
- **More than one window:** two consults at once each get one, the second below
  the first (the owner's wish on 2027-01-01, after seeing one window for two
  reviews). A window nobody is using is taken for other work, so they do not
  pile up.
- **A named model** starts a fresh thread without the window, since a thread
  keeps the model it started with.

## TODO

Wave 1: Re-reviews go on in the same conversation
- [x] 1. A kept folder per piece of work, refreshed in place and swept after a week → verify: new checks green, `tests/test-consult.sh` green with only its `unset` line changed
- [x] 2. The thread is remembered and continued, with a fresh one when it cannot be → verify: new checks green

Wave 2: The review runs in Amp's own window
- [x] 3. The request goes through the window script and its answer comes back, with every fallback → verify: new checks green
- [x] 4. The window script for Rex, linked and switched on in the dotfiles → verify: `sh -n`, and the run by hand in step 6

Wave 3: Say what changed, and try it for real
- [x] 5. Skills, README, limits, changelog and the decision say what it does now → verify: the wording checks and the whole suite green
- [x] 6. Two real reviews in Rex on a throwaway repository, the second going on from the first → verify: the window shows both, and both answers reach `consult`
  - Also by hand: stopped with Escape, closed half way, with a line being
    typed, and a second consult while the window was busy. The Escape run
    showed that a stop can leave no mark, which changed step 3.
