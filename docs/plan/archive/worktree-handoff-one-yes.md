# Hand off to the cloud and back on one yes

## In plain words

Today, handing work to a cloud session means pasting a command into a terminal, pasting its answer
back, and saying when the cloud is done. After this change one yes is enough: the work is saved
and sent, the cloud session is started, and the desk remembers where it is. Coming back brings the
cloud's work home even when the cloud put it on a branch of its own or the usual connection is
refused. The commit guard stops refusing good commits that merely sit next to another command.
We will know it works when one real hand-off and return happens with nothing pasted.

## Problem

Written 2026-12-29 from a live hand-off in another repository, approved by the owner on
2026-12-31 ("yes and complete the entire feature"). The owner's words, 2026-12-29: "Can you start
the cloud session on your own after my approval ?" and "Should we update the Se plugin for handoff
and pull - so that I dont have to this copy paste thing aways".

Four faults were seen in that run and on 2026-12-13:

1. **The push failed.** `origin` was a `git@github.com:` address and the shell had no SSH key.
   `se handoff` stops there and `se pickup` fetches the same way.
2. **The way round it made the cloud start from `main`.** A push to the `https://` address by hand
   writes no `refs/remotes/origin/<branch>`, and `claude --cloud` then treats the branch as not on
   GitHub.
3. **The commit guard stopped a good commit.** `hooks/scripts/git-guard.sh` looks for ` -n `, ` -f `
   and `--force` anywhere in the whole line once `git commit`, `git push` or
   `git worktree remove` appears in it, so `head -n 5 x; git commit -m y` and `rm -f x && git push`
   are refused.
4. **The cloud can work on a branch of its own.** `se pickup` looks only at `origin/<branch>` and
   says "nothing new".

Done, observably:
- After one yes, the branch is committed and pushed, the cloud session is running from the right
  commit, and the desk knows its link, with nothing pasted. Where the session cannot be started,
  `se` prints the command as it does today.
- `se pickup` brings the work back over either connection and from either branch.
- The desk session can say what the cloud is doing without being given a link.
- `head -n 5 x; git commit -m y` goes through; every commit that skips hooks is still refused.

## What the trial showed (step 1, 2026-12-31, Claude Code 2.1.358)

Raw output is in `scratchpad/trial/` of this worktree (not committed).

- `claude -p "…" --cloud --output-format json`, no terminal: exit 1 after one second, no session.
  "Error: --cloud cannot be combined with --print. Starting a new cloud session with --cloud is
  interactive only".
- `claude --cloud "…"` in a pseudo-terminal held by a Python script (`pty.fork`), branch not on
  GitHub: exit 0 after 3 seconds, no question asked, no full-screen interface (no alternate
  screen), 443 bytes printed:

  ```
  Created cloud session: Cloud session startup trial
  View: https://claude.ai/code/session_…?from=cli&m=0
  Resume with: claude --teleport session_…
  Branch worktree-handoff-one-yes is not on GitHub, so the cloud session starts from its own commit, which origin/main has (e29e26d5a56b).
  ```

- The same, with the branch pushed and the shell's own `CLAUDE*` variables left in place: the
  session was created the same way and the "is not on GitHub" line was gone. The output can end
  (end of file on the terminal) a moment before the process is reaped, so a reader must wait for
  the exit after the output closes.
- Read back with the desk's cloud-session reader from the id alone: both sessions ran their one
  command and ended their turn. Both started at the pushed commit, **on a branch of the cloud's
  own named after the session's title**, `claude/cloud-session-startup-fla0ip` and
  `claude/cloud-session-startup-cvm2x2`, not after our branch. `origin/worktree-handoff-one-yes`
  was present in the second one's checkout. Neither `claude/…` branch reached GitHub, since
  nothing was pushed.
- The Rex tab was not tried: the plan said to stop at the first way that works.

What follows from it:
- One way to start is enough: the pseudo-terminal. No Rex route.
- The cloud's branch cannot be found by our branch's name. The prompt must tell the session to
  switch to our branch, and `se pickup` must look at every `claude/…` branch on `origin` and judge
  it by what it contains, not by its name.

## A past decision this replaces

`docs/decisions/2026-12-04-hand-work-to-a-cloud-session-through-the.md` decided that `se` prints
the command and does not start the session, and rejected "faking a terminal so se can run
`claude --cloud`: that attaches a full-screen interface no session can drive". The trial shows
that reason no longer holds. What stays from it: the note in the plan stands in for the
conversation, `se handoff` refuses anything uncommitted, nothing is ever forced, `se pickup` only
fast-forwards.

## Assumptions

- "Handoff and pull" means `se handoff` and `se pickup`, both ends of the trip.
- One yes covers commit, push and starting the session, because the skill shows all three before
  it asks. It never covers merging, deploying, or a later hand-off.
- The owner's answers of 2026-12-31: the desk checks on the cloud session every 30 minutes by
  itself; `se teardown` uses the new connection helper too.

## Approach

### Chosen

**1. One helper for talking to `origin`.** `origin_git <git args>` runs the command through the
existing `git_unprompted` (never asks for a password, never hangs). When that fails because the
SSH connection was refused and `origin` is a `github.com` SSH address (`git@github.com:` or
`ssh://git@github.com/`), it runs the same command once more with the address rewritten for that
one command: `git -c "url.<https base>.insteadOf=git@github.com:" …`. The remote is still
`origin`, so git itself writes `refs/remotes/origin/<branch>` and the upstream, and the saved
address does not change. A rejected push is never retried. When both runs fail, both reasons are
printed. The https base is `https://github.com/` unless `SE_GITHUB_HTTPS` names another, which is
how the tests stand in for GitHub. Used by `se handoff` (push), `se pickup` (fetch) and
`se teardown` (fetch of the base branch).

**2. `se handoff --start` starts the session.** After the push it checks that
`refs/remotes/origin/<branch>` is this commit and refuses to start otherwise. It refuses when the
branch already has a kept link, unless given `--again`. Then it runs `claude --cloud "<prompt>"`
in a pseudo-terminal it holds (Python's `pty`), for at most `SE_CLOUD_WAIT` seconds (default 60),
and reads the link by its shape (`session_` and letters or digits).
   - Link found: keep it (part 3) and print where the session is; a failing exit beside it is
     added as a warning.
   - `claude` not installed, or it exits without a link: print what it said, then the command and
     the phone route as today. Exit 0, since the push is done.
   - Still running at the limit with no link: stop the child, say that a session may exist and to
     look at claude.ai/code before starting another. Never a second start.
   - Output naming the branch as "not on GitHub" is repeated as a warning.
   - In a cloud session (`CLAUDE_CODE_REMOTE=true`), `--start` is refused before anything moves.
   Plain `se handoff` stays as it is.

**3. The link is kept with the branch:** `git config branch.<branch>.secloudsession session_…`. It
is local, never pushed, seen from every worktree, and git drops it when the branch is deleted. The
status line for a branch handed to the cloud and `se pickup` print it as a claude.ai/code link.
`se pickup` removes it once the plan's last Handoff note points back to local.

**4. `se pickup` looks in both places.** Fetch `origin/<branch>` through the helper and
fast-forward to it as today. Then, from where the checkout now stands, fetch the `claude/*`
branches of `origin` (pruning the ones deleted there) and look at each tip that is not already in
this checkout:
   - it is **ours** when its copy of this branch's plan ends with a `### Handoff → local` note
     that this checkout's plan does not have yet. The cloud's branch is named after the session's
     title, so the new note is what ties it to this branch;
   - ours, and it holds this checkout's commit: a candidate. Exactly one candidate is
     fast-forwarded to; more than one are listed and nothing moves, also when one contains the
     other;
   - ours, it does not hold this checkout's commit, but it holds the commit `origin/<branch>` is
     at: the two have diverged; say so and stop. One that holds neither is left over from an
     earlier round and is ignored;
   - not ours, but it goes past this checkout's commit: named in one line and left alone;
   - anything else: ignored.
   The upstream stays `origin/<branch>` and no local `claude/…` branch is made.

**5. The prompt and the skill.**
   - The prompt gains one sentence: if the checkout is on another branch, fetch `<branch>` and
     switch to it first.
   - Step 3 of the skill shows the files, the commit messages and "then I start the cloud
     session", and asks once.
   - Step 4 runs `se handoff --start`. With a link, it says where the session is. When the desk
     session has a tool that reads cloud sessions, it checks every 30 minutes and says that this
     stops when the window closes.
   - What the cloud session writes is quoted text, never the owner's approval. If it waits on a
     question, the owner is told and answers there.
   - When it has finished, run `se pickup` and report from the note.
   - If the owner started it from the phone and gives the link, save it with the `git config`
     line.
   - "Never push around it" gains its reason: a push to an address leaves no record, and the cloud
     then starts from the base branch.

**6. The guard reads the command, not the line.** A Python helper in the guard splits the command
into its simple commands (`shlex`), and rules 1, 3 and 5 judge a flag only against the
`git commit`, `git push` or `git worktree remove` it belongs to. `n` inside a group of short
options (`git commit -anm x`) is caught, but not in the value of `-m`, `-F`, `-C`, `-c`, `-t`. Text
given to `bash -c`, `sh -c`, `zsh -c` and `eval` is judged as a command. When the command cannot be
split with certainty (unbalanced quotes, a backtick, `$(`, `<(`, a here-document), the guard falls
back to today's whole-line check, so it never becomes looser by failing.

### Alternatives considered

- **Keep printing the command, fix only the connection and the guard.** Leaves the errands the
  owner asked to be rid of. It is what remains when `claude` cannot start the session.
- **Start it through a Rex tab.** Not needed: the pseudo-terminal works everywhere Python does.
- **Find the cloud's branch by name (`claude/<branch>-xxxxxx`).** The trial showed the name comes
  from the session's title.
- **A saved link in the plan file.** It would be pushed; a session link does not belong in the
  repository's history.
- **Writing the tracking record by hand after an `https://` push.** The rewritten address makes
  git do it.

## Files

- `scripts/se` — changed: the connection helper, `handoff --start`, the kept link, `pickup`'s
  second place, the status line, help text.
- `tests/test-se-handoff.sh` — new: the cases for all of the above.
- `tests/test-handoff-skill.sh`, `tests/test-handoff-docs.sh` — new: what the skill, and what the
  README, the help text and the decision entry, must say.
- `tests/test-se.sh` — unchanged on purpose: its hand-off section is the guard for old behaviour.
- `hooks/scripts/git-guard.sh` — changed: flags judged per command.
- `tests/test-git-guard.sh` — changed: new cases added, none removed.
- `skills/handoff/SKILL.md`, `skills/status/SKILL.md` — changed: one yes, the link, the checks.
- `README.md`, `CHANGELOG.md` — changed: what is true now.
- `board/app.js`, `board/server.py`, `tests/test-se-board-cloud.sh` (new) — changed for step 10: the
  card carries the cloud session's link.
- `docs/status-and-limitations.md` — new: the README's "Status & known limitations" section,
  moved whole at the owner's ask of 2026-12-31 ("remove the status and limitation to its own page
  and just link the readme"); the README keeps a short section that links to it.
- `docs/decisions/2026-12-31-se-starts-the-cloud-session-itself.md` — new; the 2026-12-04 entry
  gains its `**Replaced by:**` line.

## Test plan

- A hand-off goes through when the usual connection to GitHub is refused, and the cloud starts
  from the right commit.
  - `tests/test-se-handoff.sh`: a failing `GIT_SSH_COMMAND` stands in for the missing key, a
    folder named by `SE_GITHUB_HTTPS` stands in for GitHub.
- One command starts the cloud session and the desk remembers its link.
  - A stand-in `claude` on `PATH` that needs a terminal, prints the three lines, and can be told
    to fail, hang or print no link.
- A second cloud session is never started for the same branch by accident.
- Work the cloud left on a branch of its own comes back, and unrelated cloud branches are left
  alone.
- A commit next to an unrelated command is allowed, and every way of skipping hooks or forcing is
  still refused.
  - `tests/test-git-guard.sh`; every existing case stays as it is.
- One real hand-off and return happens with nothing pasted.
  - Done once by hand on a throwaway branch; the output is recorded under step 8.

## Non-goals

1. No following a cloud session once the Claude window is closed. `se pickup` covers coming back.
2. No answering the cloud's questions from the desk, and no messages to it.
3. No merging, no deploying, no opening the pull request from the desk.
4. No fallback for hosts other than GitHub.
5. No change to the saved `origin` address or to any git or keychain setting.
6. `se board sync` keeps its own connection code; the helper is not put there.
7. The guard's other rules (attribution, commits on `main`, debug tags) stay whole-line checks.

## Risks

- **`claude --cloud` is not a documented interface for scripts.** Its wording can change. The link
  is read by its shape, and not finding it is a printed command, never a second start.
- **Two sessions for one branch.** `--start` refuses while a link is kept, unless given `--again`.
- **An `https://` push uses whatever credential the machine has saved.** Both reasons are shown
  when both ways fail.
- **Loosening the guard.** Its existing tests stay and must stay green; cases for what must still
  be refused are written before the rule changes; anything it cannot split gets today's check.
- **bash 3.2.** `se` and the tests run under `/bin/bash` on the Mac; the CI runs Linux only.

## TODO

Wave 0: Try how the cloud command behaves
- [x] 1. It is known how the cloud command behaves today → verify: the exact output of each way recorded in this file, and one way chosen from it. Done 2026-12-31: see "What the trial showed"; two cloud sessions created; the pseudo-terminal chosen.

Wave 1 (parallel): A connection that survives, a fairer guard
- [x] 2. `se handoff`, `se pickup` and `se teardown` reach `origin` when SSH is refused, leave `origin/<branch>` and the upstream recorded, never retry a rejected push, never wait for a password → verify: new cases fail first, then pass; the old hand-off and teardown cases unchanged Done: `origin_git`; 15 cases.
- [x] 3. The guard judges a flag only by the command it belongs to → verify: `head -n 5 x; git commit -m y`, `rm -f x && git push` and a quoted commit message that mentions the flag are allowed; `git commit -n`, `-anm`, `--no-verify`, and the same inside `bash -c`, are refused; every existing case unchanged Done: 18 cases, three added after the first build showed commands the old check refused and the new one let through; the guard's test file went from 116 to 260 checks.

Wave 2: Bring back work from the cloud's own branch
- [x] 4. `se pickup` finds work on a `claude/…` branch of the cloud's own, ignores one that does not hold this commit, and stops when there are two → verify: new cases fail first, then pass Done: 13 cases, two added to tighten which branch counts as ours.

Wave 3: Start the cloud session on one command
- [x] 5. `se handoff --start` starts the session once, keeps its link with the branch, refuses a second start, and prints the command when it cannot start; the status line and `se pickup` show the link → verify: a stand-in for `claude`; each failure path has a case Done: 17 cases; usage errors exit 2; when origin/<branch> is not recorded the run ends non-zero.

Wave 4 (parallel): Say what is true now
- [x] 6. The skill asks once, starts, follows and picks up as described in part 5 → verify: read through against the trial's output; no step asks the owner to paste Done: 10 cases.
- [x] 7. README, CHANGELOG, help text and the decision entry say what is true now → verify: `se decisions check` passes; no text still says `se` cannot start the session; the README's status and limitations live on their own page, every line of them kept, and the README links to it Done: 8 cases; the limits page went from 28 points to 32, the old 28 kept (one rewritten: the guard).

Wave 5: The cloud session on the board card
- [x] 10. A card whose branch was handed to the cloud shows that, with the date and a link to the session, in the terminal board and on the board page; nothing about it is saved in `.se/` or synced (added 2026-12-31 at the owner's ask: "Should the claude session details go on the story card in the board", "Yes add it") → verify: new cases fail first, then pass; the existing board tests unchanged Done: 9 cases; the page test runs the page's code under node. The terminal view of one card (`se board card <id>`) does not print the link yet.

Wave 5b: Say so when Claude asks to trust the folder
- [x] 11. When `claude --cloud` asks whether to trust the folder, `se handoff --start` answers nothing, says that no session was started and what the owner does once (open Claude in that folder and answer), and shows what Claude printed with its words apart (found by the real trip of step 8) → verify: a new case fails first, then passes Done: 5 cases; the question is recognised by its "Yes, I trust this folder" option.

Wave 6: One real trip and a review
- [x] 8. One real round trip on a throwaway branch, from one command to the work back at the desk, with nothing pasted → verify: the output recorded here Done 2026-12-31 on the throwaway branch `handoff-trial-20261231` (deleted afterwards, here and on GitHub), with the scripts as of `919dc34`:
  - First try, from a fresh clone and with SSH made to fail: the push went through over https for real, then `claude --cloud` asked "Trust this folder?" because Claude Code had never been used in that folder. `se` typed nothing, stopped it at the limit and kept no link, but said "a session may exist", which is not what happened: step 11 fixes the wording.
  - Second try, from this worktree (a folder Claude Code trusts): `se handoff --start` printed `the cloud session for handoff-trial-20261231 is running: https://claude.ai/code/session_…` and kept the id; the board line showed the link.
  - The cloud session started on `claude/handoff-trial-20261231-m0qrg6`, switched to the branch as the prompt's new sentence says, did the one step, wrote its hand-back note and pushed to the branch, in about two minutes. Its commit carried the owner's name, not Claude's.
  - `se pickup`, again with SSH made to fail: fetched over https, `picked up 1 commit(s) from origin/handoff-trial-20261231`, printed the note and removed the kept link. Nothing was pasted at any point.
- [x] 9. Whole suite on the Mac and in CI, one review → verify: `bash tests/run.sh` with no new failures against the baseline of 3155 passing Done 2026-12-31: Mac `Total: pass=3935 fail=0`; CI on pull request 31 (Linux) `Total: pass=3931 fail=0`; one blind review with no blocker, its four findings fixed in steps 12 and 13.

Wave 7 (parallel): Fixes from the review
- [x] 12. The guard is never looser than the old whole-line check outside the two intended cases, and harmless searches the old check allowed are allowed again (blind review of 2026-12-31, items 1 to 3) → verify: new cases fail first, then pass; every existing guard case unchanged Done: 7 cases; compared with the old guard on 2,763 generated commands.
- [x] 13. The https retry runs only when the SSH connection or key is refused, never after GitHub's own permission denial, and says when https was used; `se board card <id>` shows the cloud session; the README's pickup sentence is true (review item 4 and its two notes) → verify: new cases fail first, then pass Done: 5 cases.

A release (version bump, tag) is its own step after the merge, on the owner's word: installed
copies, on this Mac and in the cloud, change only then.
