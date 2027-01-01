# Status and known limitations

First draft, evolving fast. Honest edges:

- The git guard judges the hook-skipping and forcing flags per command: a
  flag on a neighbouring command, or inside a commit's quoted message, does
  not block. Shell text given to `bash -c`, `sh -c`, `zsh -c` or `eval` is
  judged too. A program that runs its argument (`ssh`, `su`, `trap`, `python`
  and other interpreters, wrappers such as `sudo`, `timeout` or `find`) has
  that argument judged as a command, which can refuse a harmless mention of a
  flag. For any other command (`grep`, `echo`, `git log`) the old whole-line
  reading applies to that command alone. The old whole-line check runs on the
  whole line, so a flag of another command can still refuse it, when the text
  cannot be split with certainty (unbalanced quotes, a backtick, `$(`, `<(`,
  a here-document, `xargs`, a script piped into a shell, the guard's own
  helper failing), when a command or git word comes from a variable, or when
  a value can still be split or expand (an unquoted `$`, `{`, `*`, `?` or
  `[`). Not caught: a flag that reaches git only through a variable or the
  environment while the command runs, an alias, a forced push written as
  `+refspec`, `-c core.hooksPath=...` and `HUSKY=0`. The guard's other rules
  (attribution, commits on `main`, debug tags and so on) still read the whole
  line, and `git commit -F file` messages aren't scanned.
- The fallback to https is for GitHub only, when the SSH connection to
  github.com is refused or unreachable. It uses whatever credential the
  machine has saved. A rejected push is never tried again.
- `claude --cloud` is not a documented interface for scripts. When its
  wording changes and `se handoff --start` finds no session address, it
  prints the command for you to run; if `claude` is still running at the time
  limit, `se` stops it and says a session may exist.
- A folder Claude Code has not been used in gets Claude's own "trust this
  folder" question first. `se` does not answer it, so the first hand-off from a
  fresh clone needs you to open Claude there once.
- The desk's checks on a cloud session stop when the Claude window closes.
  `se pickup` covers coming back.
- `se pickup` recognises the cloud's own branch by the hand-back note in the
  plan. Work pushed there without that note is not taken: when it goes past
  your commit it is named, and left for you to take by hand.
- The guard and `se` need `python3` on PATH.
- The `confirm` prompt matches text in Bash commands. A deploy reached
  through a wrapper script or alias the project did not list is not caught,
  nor is one made through a tool other than Bash; a command that only
  mentions the text (`grep "pnpm deploy:dev" README.md`) prompts too. A
  `guards.json` that cannot be read switches the prompt off with a warning,
  and refuses commits until it is fixed. The file is read from the repo of
  the session's working directory, so a command that `cd`s into another
  repo first is judged by the wrong file.
- The `placeholders` check reads the working tree, as the debug-tag rule
  does. A file moved with plain `mv` reads as a new file until the move is
  staged, and the rule follows each branch's own `guards.json`.
- The main-branch rule resolves the branch from the session's working
  directory; a command that `cd`s elsewhere first can evade it.
- `se` can't see sessions started from a *subdirectory* of a worktree
  (different encoded path); `~/.claude/history.jsonl` is the fallback index.
- `se teardown` and the board's merged detection need a real merge commit —
  a squashed or fast-forwarded branch reads as unmerged and is refused; use
  manual `git worktree remove` + `git branch -d` for those.
- The knowledge base is git-ignored, so it is missing from cloud sessions
  and other clones, and a full `git clean -x` deletes it. Its only history
  is what each item's own file keeps. `se board sync` leaves it out too, so
  a second machine builds its own.
- A knowledge folder that git tracks is never shown to agents: it came with
  the repository, so its items are not your word. Committing anything under
  `.se/`, or adding it as a submodule, therefore turns the hook off for that
  project, `facts about` prints nothing from it and `facts check` compares
  nothing. The other `facts` commands still read such a folder when you run
  them yourself. A name that differs from `.se` only by letter case counts
  too, on any file system (`.SE`, or one written with a long s), and so
  does a knowledge folder that is a git checkout of its own.
- Once such a folder also holds an item of your own that no commit holds,
  `facts check` stops with exit 2, names the tracked path, and the `pr`
  skill opens no pull request: otherwise one tracked file would switch off
  the check on tests that guard your own items. Read each file git tracks there
  first: delete the ones you did not write (`git rm <path>`), and take your
  own out of git but keep them (`git rm --cached <path>`), or do as the
  next point describes for the board's branch. Then run it again. A file
  that is only taken out of git stays in the folder and is shown as your
  word from then on.
- A commit you pull that tracks a file under the exact name of one of your
  items replaces yours without a word, as git overwrites ignored files.
  It takes someone who knows the item's name.
- The same holds when the `se-board` branch carries a `knowledge` folder,
  which only happens when someone pushed one there: `se board sync` says so
  in one line and nothing from the folder is shown. To use the folder again,
  read each file the branch brought, delete the ones that are not yours, and
  take the rest off the branch (`git -C .se rm -r --cached knowledge`, commit,
  sync). Whatever is left in the folder after that is shown as your word.
  If that sync stops because the branch moved on meanwhile, move the files
  you kept out of the folder, sync, and move them back.
  While the branch carries the folder, a sync stops, pushing nothing, when
  you changed one of the files it brought and the branch has moved on, or
  when it brings a file under the name of one of your own.
- `facts check` fails on any guarding test the base branch once had and no
  longer has, whenever the commit that removed it was made. So a test the
  base branch dropped long ago, and that one worktree wrote again under the
  same name, fails on every other branch until that worktree merges.
- A cloned repository can ship a `HEAD` file inside `.se`, which gives the
  folder the shape of a git repository of its own, with a configuration
  that can name a command to run. When the knowledge folder holds items,
  `facts check` then asks git nothing from inside it, stops with exit 2 and
  names the file: take it out of git (`git rm`) and run the check again.
- A guard reached through a linked folder is followed as the link stood
  where the branch forked. One whose link the base branch removed together
  with the test is only listed, not failed.
- One folder is shared by every worktree, so an item confirmed during
  unfinished work is seen by every branch at once.
- Reviewers are kept away from the knowledge base and the case lists by a
  hook that refuses the read, and refuses `facts` and `se cases`, plus an
  instruction. The hook sees only a shell command's text, so a broad
  command (`cat docs/plan/*.md`, a search of the whole repo) can still
  reach a case list, and so can a script that runs `facts` for them. It
  errs towards refusing: a line that sets a variable to text that reads
  like running `facts` (`MSG='see facts' git log`) is refused too. It is
  a backstop against a reviewer reading too much, not a wall: a line built
  to get round it can (`X=$(a; b) facts list`). A
  reviewer of se itself cannot run `facts` by hand; it runs the tests.
- That hook does not reach Amp or Codex. They work in a copy that
  leaves out `.se/`, `.amp/` and the case lists.
- Amp's read-only plugin is a filter and not a wall. It refuses edits and any
  command it does not recognise, but the run still has your account and your
  network. Codex has no such plugin: its read-only sandbox stops writes, not
  reads, so it can read files outside the copy.
- Each run of Amp leaves a private thread in your Amp account holding what Amp
  read, and uses Amp credits. A Codex run sends what it reads to OpenAI.
- Amp's output shape is not a promised interface. When a new Amp changes it,
  the run fails and Claude reviews instead.
- Amp cannot run the tests or any of the project's code, so what it reports
  comes from reading.
- A re-review goes on in the thread of the first one, so it is not a look with
  fresh eyes, and the thread grows with every round. A new Claude session
  starts a new one.
- A kept copy of the code stays in `~/.se/consult` for a week after its last
  use, and longer while an Amp window stands in it. The clean-up runs at the
  start of a consult, so the last ones stay until there is another.
- What you type into Amp's window while it works joins that run and can change
  its answer. When you are in the middle of a line as a review starts, the
  request waits a while and is then sent together with it.
- Where Amp's windows go is up to the window script. The one for Rex stacks a
  second one below the first while that is in use, and otherwise puts another
  thread in its place.
- A window script reads Amp's screen to tell whether Amp is at work. When a new
  Amp looks different, the run goes on without the window.
- A model you name gets a thread of its own, without the window and without
  memory.
- `se cases` never counts a file under `docs/` or in a build service's own
  folder (`.github/`, `.gitlab/`, `.circleci/`, `.buildkite/`). Otherwise it
  takes a test file to be one with `test` or `spec` in its path
  (`tests/x.sh`, `x.test.ts`, `x_test.go`, `XTest.java`). A project that
  names its tests another way, or keeps them inside its source files, gets
  every case reported as untested.
- Every case is named in a test, and a reviewer reads the tests. What is
  kept from reviewers is the list as a checklist, not the tests themselves.
- "Discuss first, write once" is wording: no script can tell when a
  discussion has concluded.
- The `facts` hook runs on every read, edit, search and shell call and adds
  30 to 75 ms to each.
- The board page: right after the machine wakes from sleep the page takes a
  few seconds to reconnect, and `se board open` in that gap opens a second
  tab. A server left running across a plugin update is replaced on the
  next `se board open`; until then it shows the old version's rules. The
  page shows each read for up to a minute, so a change made elsewhere (a
  commit, a pull request) takes that long to appear; an idea added or moved
  on the page shows at once.
- The board's "test file" rule knows common names only (`tests/`, `test/`,
  `__tests__/`, `*.test.*`, `*.spec.*`, `test_*`, `*_test.*`); a project
  that names tests differently shows a card as In progress too early.
- Two machines that each give out ids before syncing can give one number to
  two cards. The sync then stops on `.se/ids` for you to settle.
- Nothing blocks building a card that is not ready.
- Builder file-scope discipline is instruction-enforced, not mechanical.
- So are the stage gates (principle 4): a hook can't tell approval from
  silence, so they live in the principles and skills, not in a script.
