# Cases for worktree-right-first-time

Each case is named, by its id, in the test that proves it.

## Step 4
- C4.1 the principles file tells the session to discuss first and write docs once, and stays within its byte budget
- C4.2 the plan skill gives the flow in order: objective, homework, grill, findings in chat, conclusion, one write, one page, approval
- C4.3 the plan skill makes the grill round a fixed step, no longer only "when anything is unclear"
- C4.4 the plan skill no longer tells the session to make a page when a plan is first presented
- C4.5 the grill round's four fixed topics and "few questions, small calls decided and listed" are stated
- C4.6 the explainer agent says when a page is right: nearly decided, or made to be looked at
- C4.7 the plan is never written in the turn that first shows it, or that shows a changed plan: the user must have replied to the plan as it stands

## Step 5
- C5.1 with no store folder, about, list and check exit 0 and say nothing is recorded; add creates the folder
- C5.2 run from a worktree, every verb reads and writes the main checkout's folder
- C5.3 add with no evidence, an empty claim, an unknown kind or an empty about is refused with exit 2 and writes nothing
- C5.4 add with an id that already exists in any status is refused; ids differing only in letter case are the same id
- C5.5 an id holding a slash, two dots, a space or a leading dash is refused
- C5.6 a store file with a broken header makes check exit 2 naming the file; about skips it with a warning on stderr
- C5.7 about matches a path through a glob, given absolute, relative or dot-slash; scripts/se-old does not match scripts/se
- C5.8 about never returns a candidate or closed item without --all
- C5.9 about by word matches whole words in the id or claim, any letter case; port does not match report
- C5.10 check exits 1 when a confirmed behaviour's guard file is gone, and 0 once that behaviour is closed
- C5.11 check exits 1 when a path::text guard's file is still there but the text is gone
- C5.12 a guard that is a link to an existing file counts as present; a dangling link counts as gone
- C5.13 each --about, --guards and --evidence flag is one entry kept verbatim: a comma, a bracket or a space inside it comes back unchanged, and app/[id]/page.ts matches itself
- C5.14 check lists, with exit 0, a confirmed item whose about matches no file, and about no longer returns it for that path
- C5.15 check lists an item whose evidence names a decision file carrying Replaced by
- C5.16 close keeps the file and sets status, until and the reason; closing twice, closing an unknown id and confirming a closed item are refused
- C5.17 a claim holding three dashes, a colon, quotes or non-ASCII text comes back unchanged
- C5.18 the JSON of about, list and check is valid and keeps its keys when nothing is found
- C5.19 outside a git repository with no FACTS_DIR, every verb exits 2 with one line
- C5.20 a path with a space in it works in about, in a guard and in check

## Step 6
- C6.1 with no cases file for the branch, exit 0 and one line saying so
- C6.2 a case named in no changed file gives exit 1 and lists its id and text
- C6.3 with every case named in a file the branch changed, exit 0
- C6.4 an id named only in a file unchanged since the base does not count
- C6.5 an id named only in the cases file, the plan or another file under docs does not count
- C6.6 C5.1 is not satisfied by C5.10, C5.1x or XC5.1
- C6.7 an id named in a new untracked test file counts; one named only in an ignored file does not
- C6.8 --step limits the check to that step; a step with no cases says so and exits 0
- C6.9 a duplicate id, or an id that does not match its step heading, gives exit 2 naming the line
- C6.10 a branch name with a slash or a plus resolves its cases file the way the plan lookup does
- C6.11 se plans and the board never list or count a cases file as a plan
- C6.12 on a detached HEAD or on the base branch, exit 0 with one line
- C6.13 a changed test file with a space or non-ASCII letters in its name is still read, whatever core.quotePath says

## Step 7
- C7.1 homework runs facts about on the paths the change will touch, and each confirmed behaviour found is marked kept, changed or removed under "What already exists" in the cases file
- C7.2 a behaviour marked changed or removed is put to the owner in the grill round
- C7.3 replacing or restructuring something with no behaviours on record starts with an inventory, proposed as candidates at most 15 at a time
- C7.4 once the plan is approved, a cases file is written beside it with a list per step from three sources: confirmed pitfalls, a blind case hunt, the grill answers
- C7.5 the case hunt is given the plan and the repository only, never the recorded pitfalls; pitfalls are merged in after it reports
- C7.6 the inquisitor has a cases mode: per step the bad inputs, unusual states, failures and environments, one line each, grounded in code it read, with no verdict
- C7.7 check-sins can dispatch the cases mode and makes no page for it
- C7.8 a step is ticked only after se cases for that step exits 0, and a builder's dispatch carries that step's cases
- C7.9 the inquisitor is told never to open the knowledge folder or a cases file

## Step 8
- C8.1 given cases, the builder writes one failing test per case before the code and names the case id in the test
- C8.2 the builder's report maps each case id to its test, outside the ten-line cap
- C8.3 a case the builder cannot make hold is reported as blocked, never dropped or reworded
- C8.4 knowledge shown by a hook is a claim with evidence: the builder follows it and reports a conflict with the code instead of deciding

## Step 9
- C9.1 the first Read, Edit or Write of a file with confirmed items returns them as added context; a second touch of that file by the same agent in the same session returns nothing
- C9.2 another agent in the same session, and a new session, are each shown the items once
- C9.3 a file with no confirmed items, a file outside the repository and a missing store all return nothing and exit 0
- C9.4 candidates and closed items are never shown
- C9.5 input that is not JSON, or has no file path, exits 0 with no output
- C9.6 a broken store file exits 0, still shows the healthy items and names the broken file on stderr
- C9.7 for the agent types staff-reviewer and inquisitor, with or without a plugin prefix, nothing is shown for any file
- C9.8 for those agent types a Read, Grep or Glob aimed at the knowledge folder or a cases file is denied with a reason; the same call from the main session or a builder is not
- C9.9 for those agent types a Bash command naming the knowledge folder or a cases file is denied; an unrelated command is not
- C9.10 the added context is capped at 2,000 characters and says how many items were left out
- C9.11 a path given through a link, with a leading dot-slash or as an absolute path resolves to the same file
- C9.12 run from a worktree, the hook reads the main checkout's store and matches paths relative to the worktree
- C9.13 creating the store adds the folder to the main checkout's local exclude file once, and not at all when it is already ignored
- C9.14 reopen makes a closed item confirmed again, clears until and keeps the closing reason in history; it refuses an item that is not closed
- C9.15 seen-state older than seven days is pruned, and a seen-state folder that cannot be written never stops the hook
- C9.16 hooks.json runs the hook for Read, Edit, Write, Grep, Glob and Bash
- C9.17 for those agent types a Bash command that names cases files only inside an exclude pathspec is not denied, so a reviewer can keep them out of its own diff
- C9.18 guard replaces a confirmed behaviour's guards, keeps the old ones in history, and refuses a guard that does not exist, a pitfall, a candidate and a closed item
- C9.19 the checkout a file belongs to is found from the file itself: a session standing in the main checkout that edits a file inside a worktree is shown that file's items
- C9.20 a shell command that names a file with confirmed items, as a word or after > or >>, shows them once, as a Read of that file would; a command that names no existing file costs no git call
- C9.21 the hook never prunes or writes through a link: a seen-state folder that is a link is left alone, only files the hook made are pruned, a record that is a link is neither pruned nor written through, and a store reached through a link out of the checkout is ignored by the hook and refused by the commands
- C9.22 a store that git tracks, under any spelling of its name's case, as files or as a submodule at .se, and whatever git's pathspec settings are, came with the repository and is not the owner's word: the hook shows nothing from it, in a clone, in the repository that committed it or in a worktree of it, and writes no seen-state there; the same store no longer tracked is shown, and a store FACTS_DIR names is shown as before
- C9.23 for the two reviewer agent types a Bash command that runs facts, or se cases, is denied, by any path, behind an assignment, a wrapper such as env, timeout, xargs or eval with its options, a shell keyword such as if or do, any shell or any python, and inside $( ), backticks or a subshell; a command that only reads, names or searches for those words, quoted or not, is not denied, and nobody else is denied

## Step 10
- C10.1 the pr step runs se cases and facts check and opens no pull request while either exits non-zero
- C10.2 for each removed guard the pr step dispatches the peer agent with exactly four inputs: the behaviour, its evidence, the removed guard and the diff command; never the session's reasoning, the plan or the review
- C10.3 the peer runs on Fable, is read-only and is never the agent that reviewed the branch
- C10.4 the peer answers with one of two fixed verdict lines plus facts that each cite a file and line it read; a ruling with no cited fact counts as does not make sense
- C10.5 on makes sense the behaviour is closed by the peer with its reason, and the pull request's Risk section lists the ruling so the owner can overrule with reopen
- C10.6 on does not make sense the pull request stays stopped and the ruling goes to the user
- C10.7 once the review report is in hand, each should-fix finding is proposed as a pitfall and each new behaviour with its guard test as a behaviour, in chat, at most 15 at a time; only what the owner confirms is confirmed
- C10.8 when the peer finds that another test still guards the behaviour, the behaviour is kept and its guard is replaced, not closed

## Step 11
- C11.1 the staff reviewer is told never to open the knowledge folder or a cases file
- C11.2 the review skill passes the reviewer nothing from the store, no case list and no earlier findings
- C11.3 the reviewer's fresh-eyes rules still stand: no author reasoning, the diff command run by the reviewer

## Step 12
- C12.1 facts check counts a guard as removed only when it was there at the branch's base and is gone now; a guard the branch never had is listed as not on this branch and does not fail
- C12.2 confirm refuses a behaviour whose guard file or text is not there
- C12.3 about with a folder returns the items for any file under it, and add refuses an about entry that names a folder or ends in a slash
- C12.4 a reviewer's Grep, Glob or shell search rooted at the .se folder is denied
- C12.5 reopen gives an item back the status it had before it was closed, so a closed candidate does not come back confirmed
- C12.6 inside a submodule the store is the submodule's own, never the parent repository's git folder, and two submodules never share items
- C12.7 the hook also lets through the exclude spellings :(exclude,glob) and --exclude=, and an exclude path holding a space; its refusal names the accepted form
- C12.8 se cases exits 2 on a list line under a step that carries a case id but is not written as "- C<n>.<m> text"
- C12.9 se cases counts a case id only in a test file, one with test or spec in its path; a changelog or a source comment naming it does not count
- C12.10 se cases --step 03 means step 3
- C12.11 the pr step files the cases file into the archive with its plan
- C12.12 the pr step passes one --guards flag per STILL GUARDED BY line
- C12.13 the diff commands that check-sins and the pr step hand to a reviewer leave cases files out, and the inquisitor is given the same exclude
- C12.14 the plan skill does not claim that a draft written inside a worktree is listed by the board
- C12.15 with no --base, facts check compares against the default branch that origin/HEAD names, then origin/main, main, origin/master and master
- C12.16 a guard the branch added and then deleted counts as removed: any commit between the base and HEAD that held it is enough
- C12.17 with a confirmed behaviour's guard missing and no base branch to compare with, check exits 1, says nothing could be compared and names --base
- C12.18 se cases counts a case id only on lines the branch added to a test file (every line of a new file), so an id left in the file by an earlier plan does not count
- C12.19 an absolute about or guards path inside another checkout of the same repository is stored relative to that checkout, one outside every checkout is refused, and a stored path that cannot be looked up never crashes check
- C12.20 an unexpected error ends facts with one line and exit 2, never a traceback with exit 1
- C12.21 the hook also lets through rg -g and --glob with a leading !, --iglob, grep --exclude with a space, find with -not -name, ! -name or -not -path, fd -E, and the Grep tool's glob starting with !
- C12.22 se cases exits 2 on any line under a step heading that holds a case id but is not a case line: a table row, a bare line, a lower-case c1.7
- C12.23 a test file the branch only renamed, or only re-indented, adds no case ids: se cases follows renames and ignores whitespace-only changes when it lists added lines
- C12.24 an absolute about or guards path that lands outside the checkout once made relative (a path starting with ..) is refused, as on macOS when the folder's letter case differs
- C12.25 a guard reached through a linked folder that the branch added and then deleted still counts as removed
- C12.26 the fd -E rule covers only the fd command itself, and the hook also lets through a glued -g'!x', find -not -iname, find -path X -prune and --exclude-dir
- C12.27 facts check fails on a guard that was on the base branch and was removed there, on that branch or on any later one, and names the commit; a file or a text the base branch never had, or has again, stays a note (step 19 took out the date rule: when the removal was made no longer matters)
- C12.28 facts guard --keep keeps the guards facts check does not fail (still in this checkout, or only ever in another worktree), drops the ones the branch removed or the base branch lost, also when run from a linked worktree whose main checkout still has the test, says what it dropped, and refuses to guess when a guard is missing and there is no base branch to compare with, and adds the named ones once; without it the list is replaced; the pr step uses it for a peer's still-guarded ruling
- C12.29 se cases loads no code from the repository it checks or from PYTHONPATH
- C12.30 se cases exits 2 on any list line under a step that is not a case line, with or without an id
- C12.31 a file in a build service's own folder (.github, .gitlab, .circleci, .buildkite) is never a test file
- C12.32 a relative about or guards path given to facts add or facts guard is read from the current folder and stored from the top of the checkout, as facts about reads it; one that leaves the checkout is refused
- C12.33 without python3 the wired hook command does nothing and exits 0; with it, the hook runs

## Step 13

- C13.1 after a first se board sync of a plain .se folder that already holds a knowledge item and the hook's already-shown records, the se-board branch on the remote holds neither, and still holds the epic and the ids file
- C13.2 an item added after .se became the board's checkout stays off the branch at the next sync
- C13.3 with GIT_LITERAL_PATHSPECS=1 set, sync still leaves the knowledge folder out and still saves the epics
- C13.4 a knowledge folder spelt Knowledge is left out as well
- C13.5 after a sync, facts list still prints the local items and the hook still shows a confirmed one in a new session
- C13.6 a knowledge item that arrives from the remote se-board branch is not shown by the hook; nothing else from that folder is shown either; a FACTS_DIR store is still shown
- C13.7 when the se-board branch carries a knowledge folder, sync says in one line that it is not shown to agents, and its exit status is what it would have been
- C13.8 sync run from a linked worktree of the project leaves the knowledge folder out too
- C13.9 a second machine that syncs gets the epics and no knowledge folder
- C13.10 facts about prints no item from a knowledge folder that git tracks, in the project's own index or in the board's checkout, and says why in one line; facts list still prints every item; a FACTS_DIR store is still read
- C13.11 facts check compares nothing on a knowledge folder that git tracks, in the project's own index or in the board's checkout: it says why in one line, exits 0 and with --json prints every list empty; a FACTS_DIR store is still checked
- C13.12 a knowledge folder the branch spells with a letter the file system folds to the same name (the Kelvin sign for K) is left out of what sync saves, and sync says the branch carries one
- C13.13 when a file the branch carries in its knowledge folder was changed here and the branch has moved on, sync stops before anything is rewritten: it names the file and the two ways out, pushes nothing, leaves the changed file exactly as it was and adds no stash entry; when the branch has not moved, the same sync goes through and the change stays here
- C13.14 when the branch brings a knowledge file under the name of one of your own, sync stops with a plain line naming the file, and your file is untouched
- C13.15 se help and the board skill both say that sync leaves the knowledge base on this machine
- C13.16 with GIT_ICASE_PATHSPECS=1 or GIT_GLOB_PATHSPECS=1 set, sync still exits 0, saves the epics and leaves the knowledge folder out
- C13.17 with the knowledge folder named in the user's own ignore rules, a later sync that brings a file under the name of one of your own still stops and your file keeps its content
- C13.18 on a first sync, a local knowledge file that is byte for byte the branch's goes through
- C13.19 without python3, sync stops with one line saying it needs python3 and changes nothing

## Step 14

- C14.1 the se cases test file, run by itself, keeps se's list of projects inside its own temp folder and never in the real home folder

## Step 15

- C15.1 the plan skill says a card's idea is the objective, and that the grill round still runs and asks only what the idea leaves open
- C15.2 the plan skill still names all of: the plain-words opening, the files and test plan sections, a title on every wave, and the cases file
- C15.3 the plan skill does not call the status view the board where it says which list shows a draft

## Step 18

- C18.1 a knowledge folder the project tracks under a name that only folds to `.se` (a long s, `.ſe/knowledge`) counts as tracked: the hook shows nothing from the store and `facts about` prints its not-shown line
- C18.2 the same holds with `GIT_LITERAL_PATHSPECS=1` and with `GIT_NOGLOB_PATHSPECS=1` set
- C18.3 a tracked dot-folder of another name with a `knowledge` folder in it (`.github/knowledge/x.md`) does not turn the store off
- C18.4 `.se` tracked as a submodule entry, and a plainly tracked `.SE/knowledge`, still count as tracked
- C18.5 `facts check` exits 2 with one plain line and compares nothing when the board's branch carries a knowledge file and the store also holds an item of the owner's own that git does not track
- C18.6 the same when the project itself tracks the knowledge folder and an untracked item is added to it
- C18.7 a store whose every item file git tracks still gets the not-shown line and exit 0 from `facts check`
- C18.8 a branch that deleted a guard test, checked while one planted file sits on the board's branch, exits 2 and not 0
- C18.9 untracked files that are not items (the hook's seen records, a dot file, a file not ending .md) do not count as the owner's own items
- C18.10 `facts check --json` in the mixed case prints no report and exits 2
- C18.11 a reviewer's shell line handed to a shell or to eval that opens with an assignment is refused when it runs facts or se cases: `bash -c 'X=1 facts list'`, `eval 'X=1 facts list'`, `sh -c "A=1 B=2 se cases"`; also when only `;`, `&` or `|` stands between the commands, with no space: `bash -c 'X=1;facts'`, `eval 'ls;facts'`
- C18.12 a reviewer's line with an assignment whose value has a space is still allowed when nothing in it runs facts or se cases: `bash -c 'X=1 ls'`, `X='a b' ls`, `MSG='two words' git log`
- C18.13 a knowledge folder that is a git checkout of its own (a `.git` inside it, as a removed submodule leaves behind) counts as tracked: the hook shows nothing from it
- C18.14 `facts check` on a branch that deleted a guard test exits 1 under each of `GIT_ICASE_PATHSPECS=1`, `GIT_GLOB_PATHSPECS=1`, `GIT_NOGLOB_PATHSPECS=1` and `GIT_LITERAL_PATHSPECS=1`, and with glob and noglob both set
- C18.15 the exit 2 line names the tracked path that made the folder not the owner's (`.se/notes.txt` in the project, `.se/knowledge/planted.md` for the board's branch), and says that git could not list its files when that is why
- C18.16 a reviewer's line whose opening assignment takes its value from a command substitution with a space in it is refused when it runs facts or se cases (`X=$(echo 1) facts list`, the same inside `bash -c`, the backtick form), and `X=$(echo 1) ls` is still allowed
- C18.17 a reviewer's line with a no-break space, a vertical tab or a form feed in a quoted word, followed by `; facts list`, is refused and the hook prints no error
- C18.18 a git listing that fails counts as tracked, shown by one test for the project's own index and one for the board checkout's
- C18.19 the owner's own items staged but never committed in the board's checkout still count as their own: `facts check` on a branch that deleted their guard test exits 2, not 0

## Step 19

- C19.1 `facts check` fails on a guard the base branch once had and no longer has, whatever the date of the commit that removed it: a removal dated before the day the item was recorded, merged by fast-forward, fails on the base branch and on a later branch, and the commit is named
- C19.2 a test the base branch dropped long ago and that only another worktree has written again under the same name passes in that worktree, fails on any other branch as lost on the base branch, and is a note again once the base branch has it
- C19.3 `facts guard --keep` drops a guard the base branch lost by a commit dated before the item, as `facts check` fails it, and says what it dropped
- C19.4 a guard reached through a linked folder (`tests` a link to `real`, the guard `tests/t.sh`) that the base branch lost fails as lost on the base branch and names the commit, as the same guard written `real/t.sh` does
- C19.5 a guard the base branch dropped, whose folder later became a link that leaves the checkout, is still found lost on the base branch

## Step 20

- C20.1 `facts check` runs no command named in the git config of a bare-repository shape (`HEAD`, `objects`, `refs`, `config`) that came with the repository inside the knowledge folder: it exits 2 and compares nothing
- C20.2 the same when the shape sits in `.se` itself, beside the knowledge folder
- C20.3 the same with a git too old to know `safe.bareRepository`: git is not asked from inside a folder that holds a `HEAD` entry
- C20.4 every git call facts makes carries `-c safe.bareRepository=explicit`
- C20.5 in a partial clone that left the file contents out, a text guard the base branch lost still fails `facts check`: facts never stops git from fetching what it lacks
- C20.6 a bare-repository shape shipped in an ordinary folder (`src/HEAD`, `src/objects`, `src/refs`) does not hide the owner's items: the hook still shows them for a file under that folder, and `facts check` run from inside it answers as from the top
- C20.7 with a git too old to know that setting, the hook's read of a file under such a folder runs no command its `config` names: git is asked from the nearest folder that holds a `.git` entry
- C20.8 the exit 2 line for a `HEAD` entry names it (`.se/HEAD` or `.se/knowledge/HEAD`) and does not say the folder holds the owner's items; with no item file in the folder `facts check` exits 0
- C20.9 with `GIT_DIR` and `GIT_WORK_TREE` naming a repository whose work tree holds no `.git` entry, facts still works there: the owner named the repository, so git is asked from the current folder

## Step 21

- C21.1 the board does not count a cases file filed in `docs/plan/archive/` as an earlier finished plan

## Step 22

- C22.1 eight board reads at once that find a lock left by a dead run give every card one id, in each of five rounds
- C22.2 a stale folder left by a waiter that died while it was removing a stale lock does not stop a read from giving ids, and no lock folder is left behind
