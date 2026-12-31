# Cases for worktree-consult

Each case is named, by its id, in the test that proves it.

## What already exists

Nothing is recorded in the knowledge base for these files (checked 2026-12-31).

## Step 2
- C2.1 se consult prints one line for amp and one for codex and exits 0 when amp is ready, whatever codex is; se consult codex exits 0 only when codex is ready
- C2.2 amp not installed, a refused key ("Invalid or missing API key"), nothing saved, and an unreachable server each give their own line and exit 1; the unreachable one never tells the owner to log in
- C2.3 an amp that hangs, or waits on the keyboard, is given up after the wait and reported as not answering, with no process left behind
- C2.4 nothing that amp usage or codex login status prints ever shows, and an empty or many-line version still gives one line
- C2.5 SE_CONSULT=off silences both engines without starting either; SE_CODEX=off leaves amp ready and turns codex off; a wrong value in SE_CODEX does not make amp look unready
- C2.6 an unknown SE_CONSULT value exits 1, says what is allowed and never reads as ready
- C2.7 it works outside a git repository and with only basic tools on PATH, without python3
- C2.8 se codex is an unknown command (exit 2), se consult with any other word is wrong usage (exit 2), and se help names consult and no codex verb
- C2.9 with SE_CONSULT=off or SE_CODEX=off exported in the caller's shell, tests/test-se.sh gives the same result

## Step 3
- C3.1 the copy holds the merge base and the head of the branch, measured against origin's base branch even when the local one is behind, and its diff equals the real one
- C3.2 no common ancestor, a missing base, or no difference (also when only left-out files changed) is a failure with a reason and the engine is never started
- C3.3 --uncommitted takes staged, unstaged, deleted and untracked files, with names that hold spaces, a leading dash or a line end, and leaves out ignored files and untracked files under scratchpad/
- C3.4 .se/, .amp/ and case lists are absent from both commits even when tracked, also under docs/plan/archive/ and in a nested project's docs/plan/
- C3.5 a tracked file that an ignore rule matches is in the copy; the owner's signing, hooks, template and global ignore settings do not touch it
- C3.6 a link that points outside the repository is left out; a link inside it stays a link
- C3.7 nothing in the copy (git config, fetch record, shared object paths) or in the engine's environment names the real folder, and there is no remote
- C3.8 the real repository's head, index, status and files are the same before and after a review, a plan and a diagnose run
- C3.9 the review prompt holds the reviewer file's body without its frontmatter, the scope, the one line of what was asked, the oracle request for amp only, and nothing from a case list, .se/ or an earlier answer
- C3.10 the copy is on a branch with the real branch's name, and files, folders or branches named base, change or consult-base do not confuse the scope
- C3.11 amp is started in the copy with private visibility, no editor, and no mode or model; --model passes exactly the name given
- C3.12 the read-only plugin is in place and reported active before amp starts; when it is not active the run fails and amp is not started
- C3.13 exit 0 with an error result, an empty result, a cut-off last line, no result record or no JSON at all is a failure with a reason and no answer file, and so is a non-zero exit
- C3.14 a model name in the engine's stream or error output reaches neither the answer, the reason nor the terminal
- C3.15 the copy's own path, in both spellings, is taken out of the answer
- C3.16 an engine that changes a file or commits in the copy makes the run fail
- C3.17 at the time limit an engine that ignores the stop request and a child it started are both ended; 0, empty or a word as SE_CONSULT_WAIT means the default
- C3.18 the copy is gone after success, failure, the time limit and a stop signal, also when the signal comes while it is being built
- C3.19 without -o two runs write two files and print their paths; with -o an old file is removed before the run and never survives a failure
- C3.20 --with codex runs codex read-only in the copy against consult-base and returns its final answer; codex off or not ready fails without trying amp
- C3.21 consult plan copies HEAD and consult diagnose the working tree, each with the given file as CONSULT-INPUT.md; a missing or empty input file is wrong usage
- C3.22 when commits are reviewed and uncommitted edits exist, one line says they are left out
- C3.23 it works from a linked worktree, from a subfolder and on a detached head, and outside a repository it stops with a reason

## Step 4
- C4.1 edit_file, create_file and any local tool the plugin does not know are rejected; web lookups pass
- C4.2 the commands the reviewer file prescribes pass: git diff consult-base consult-change -- . ':(exclude)*.cases.md', git diff --name-status -M, git branch --show-current, git show, git log, git grep, cat, grep -n, rg, sed -n '1,40p'
- C4.3 a second command after ;, &, &&, ||, | or a line end is judged on its own: cat a & rm -rf b and git log | sh are rejected
- C4.4 git verbs and options that write or run something are rejected: git commit, git checkout, git branch x, git diff --output=f, git -c core.pager=x log, git diff --ext-diff, git grep -Ox, git -C elsewhere show
- C4.5 listed words are rejected in the forms that write or run: uniq in out, sort -o f, sed -i, sed -n 'w f', sed -n '1e ls', rg --pre x, find -exec, -ok, -delete, -fprint
- C4.6 a path that leaves the copy is rejected in a command, in its working folder and in a reading tool: ~/.ssh/config, /etc/passwd, ../../x; the copy's own full path passes
- C4.7 redirections, $, backticks and <( outside single quotes are rejected, and the same characters inside single quotes are not: grep -n '=>' f and rg 'foo|bar' pass
- C4.8 other ways to start a command are rejected: X=1 make, (rm x), { rm x; }, env rm x, command rm x, \rm x, python3 -c
- C4.9 an empty, missing or non-text command, an unclosed quote and an error inside the plugin are all rejected
- C4.10 every rejection says the review is read-only and what may be used instead
- C4.11 without node the test file prints SKIP and still its RESULT line

## Step 5
- C5.1 the review skill consults Amp first when se consult exits 0, whoever wrote the code, and otherwise uses the staff-reviewer agent as before
- C5.2 the notice says the copy holds the repository's tracked files and that what Amp reads goes to Amp's servers as a private thread
- C5.3 a failed run, a missing runner or a refused permission leads to "Consult failed: <reason>" and the staff-reviewer agent in the same turn, never to "no findings"
- C5.4 each of Amp's findings is checked against the reviewed commit, and the report says how many were dropped, also when all were
- C5.5 Codex runs only when the user names it; when it is off or not ready the user is told so and it is not silently replaced
- C5.6 "not Amp this time" is honoured, and a scope the runner cannot build goes to the staff-reviewer agent with the reason
- C5.7 the pull request skill offers the sin check alone and names Codex nowhere, and still reviews the whole branch in step 1
- C5.8 the runner is given only the scope and the one line of what was asked: nothing from the knowledge store, no case list, no earlier findings, no reasoning
- C5.9 the skills call the runner and the ready check through the plugin's own folder, and both files exist

## Step 6
- C6.1 the plan skill offers Amp beside the sin check only when se consult exits 0, says what Amp gets, and says nothing about it otherwise
- C6.2 the plan goes over as a snapshot, run in the repository the plan is about, with no session reasoning and no sin findings
- C6.3 the debug skill offers a diagnosis from Amp, with the redacted note, ruled-out causes only, and says Amp can also read the tracked files
- C6.4 a failed or timed-out run shows "Consult failed: <reason>" and the act / accept / reject round or the debugging goes on
- C6.5 Codex is used in either skill only when the user names it, and points keep their own tag, [amp] or [codex], when both ran
- C6.6 check-sins takes a consult result from the plan skill only, no longer from the pull request skill
- C6.7 cases mode still hands the inquisitor nothing but the plan and the repository, with no outside opinion

## Step 7
- C7.1 no living doc or help text names se codex as something that exists; released changelog sections, archived plans and old decisions are unchanged
- C7.2 the README says Amp reviews first when it is ready, what is sent, how to ask for Codex, and how SE_CONSULT, SE_CODEX and SE_CONSULT_WAIT work
- C7.3 the README no longer says the Claude reviewers run either way, and its layout and verb lists name consult
- C7.4 the limits page says the plugin is a filter and not a wall, that each run leaves a private thread and uses credits, and that Amp's output shape is not a promised interface
- C7.5 the limits page no longer says Codex reads the case lists and the knowledge folder, and keeps all its other points
- C7.6 the changelog says se codex is gone and what replaces it
- C7.7 the new decision is at most 40 lines, the 2026-10-06 Codex entry points to it, and the 2026-12-04 entry stays current
