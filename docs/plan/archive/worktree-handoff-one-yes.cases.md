# Cases for worktree-handoff-one-yes

Each case is named, by its id, in the test that proves it.

## What already exists

Nothing is recorded in the knowledge base for these files (checked 2026-12-31).

## Step 2
- C2.1 with a github.com SSH origin and SSH refused, se handoff pushes through the https stand-in, exits 0, and refs/remotes/origin/<branch> is this commit with the upstream set to origin/<branch>
- C2.2 after a push that went through the fallback, the fetch and push addresses of origin are unchanged and no url.*.insteadof key exists in the local or global config
- C2.3 when SSH works, the https stand-in is never contacted
- C2.4 a push rejected over SSH (origin has commits this checkout lacks) is not retried and the answer is the same "push rejected" as today
- C2.5 SSH refused, then the https push rejected as non-fast-forward: the answer is "push rejected", exit 1, and origin's branch has not moved
- C2.6 when both ways fail, both reasons are printed, exit is 1 and nothing was handed off
- C2.7 the ssh://git@github.com/ form of the address gets the same second attempt
- C2.8 a refused SSH origin on another host (git@gitlab.com:x/y.git) gets one attempt and one reason, and the stand-in is never contacted
- C2.9 with a github.com fetch address and a push address that is a missing folder, the push fails once with "push to origin failed" and no second attempt is made
- C2.10 with the reverse rewrite (url."git@github.com:".insteadOf https://github.com/) in the owner's global git config, the second attempt still goes to the https stand-in
- C2.11 under a non-English locale, a rejected push is still told apart from a refused connection and is not retried
- C2.12 se pickup with SSH refused fetches through the stand-in and fast-forwards
- C2.13 SSH refused and the https side wanting a password none is saved for: se pickup exits 1 with stdin closed, without waiting, shows both reasons, and HEAD has not moved
- C2.14 se teardown with SSH refused and the merge present on the stand-in tears the branch down with no "could not fetch" note; with both ways failing the note is the same single line as today
- C2.15 a preDelete hook run by se teardown sees neither GIT_SSH_COMMAND nor GIT_CONFIG_PARAMETERS

## Step 3
- C3.1 head -n 5 x; git commit -m y is allowed
- C3.2 rm -f x && git push, and rm -f x && git worktree remove wt, are allowed
- C3.3 git commit -m "explain the -n flag" is allowed, in double and in single quotes
- C3.4 git commit -anm x, git commit -qn -m x and git push -uf origin b are refused
- C3.5 git commit -m note and git commit -mnote are allowed: an n in the value of -m is not the flag
- C3.6 in a command of several lines, head -n 5 x then git commit -m y on the next line is allowed, and git commit with a backslash-newline before --no-verify is refused
- C3.7 git reached another way is still judged: env A=1 git commit -n -m y, /usr/bin/git push -f, command git commit -n, git -C ../x commit -n -m y and git -c k=v push --force are refused
- C3.8 a commit or push after a shell keyword, in a group, in a pipe or in the background is still judged: if true; then git commit -n -m y; fi, (git push -f), { git push -f; }, echo y | git commit -n -m x and git push -f & are refused
- C3.9 git push --force-with-lease origin a && git push -f origin b is refused: the lease on the first push does not excuse the second
- C3.10 shortened spellings are refused: git commit --no-verif -m x and git push --no-verif
- C3.11 git commit -m "$(cat <<'EOF' … EOF)" with -n as a word inside the message body gets the whole-line check and is refused, also when it follows head -n 5 x;
- C3.12 when the splitting helper exits non-zero or prints nothing, the whole-line check runs: git commit -n is never allowed on that path
- C3.13 shell text handed on is judged at any depth: bash -lc 'git commit -n -m y', bash -c "sh -c 'git push -f'" and eval git commit -n -m y are refused
- C3.14 a command with a backtick, an unbalanced quote or <( gets the whole-line check: echo `date` -n ; git commit -m y is refused as today
- C3.15 git worktree remove --force wt and git worktree remove -f wt are refused, and git push origin b; rm -rf --force y is allowed
- C3.16 a git command with its flag inside one argument of another program is refused as before: ssh h 'git commit -n -m y', su -c 'git push -f', trap 'git commit -n -m y' EXIT and python3 -c "os.system('git commit -n')"; head -n 5 x; ssh h 'git commit -m y' is allowed
- C3.17 where the flags cannot be read from the text, the whole-line check runs as well: echo -n | xargs git commit, and git commit -{n,m} y after head -n 5 x;, are refused
- C3.18 git worktree remove --forc wt is refused

## Step 4
- C4.1 a claude/… branch on origin that holds this commit, goes past it and carries a hand-back note in this branch's plan is fast-forwarded to, and the output names that branch
- C4.2 a claude/… branch cut from main that does not hold this commit is left alone and se pickup says nothing new
- C4.3 a claude/… branch that goes past this commit but whose copy of this branch's plan has no hand-back note is named and not taken, so work meant for another branch cut from the same commit is not taken unseen
- C4.4 two claude/… branches that both qualify are listed, exit is 1 and HEAD has not moved, also when one contains the other
- C4.5 a refs/remotes/origin/claude/x left from an earlier fetch, whose branch has since been deleted on origin, is not offered and not fast-forwarded to
- C4.6 the desk has a commit not yet pushed and the claude/… branch with a hand-back note was built on origin/<branch>: nothing is fast-forwarded, HEAD has not moved, and the output says the two have diverged
- C4.7 origin/<branch> moved one commit and a claude/… branch goes two further: se pickup ends at the claude/… tip with no step reporting "nothing new"
- C4.8 the cloud pushed the same commit to origin/<branch> and to its own claude/… branch: one fast-forward, no "more than one" stop, the commits listed once
- C4.9 the fetch of origin/<branch> works and the fetch of claude/* then fails: exit is non-zero with git's reason, never "nothing new"
- C4.10 with no claude/… branch on origin at all, se pickup behaves as today
- C4.11 after a fast-forward from claude/x the upstream is still origin/<branch>, no local branch named claude/… exists, and commits authored as noreply@anthropic.com get the authorship warning
- C4.12 a claude/… branch left from an earlier round, whose plan copy ends in a hand-back note but which holds neither this commit nor origin/<branch>'s commit (its work came in squashed), does not stop se pickup: exit 0 and nothing new
- C4.13 with no hand-off outstanding (this checkout's plan already ends in a hand-back note), a claude/… branch cut from this commit for other work is not taken: its plan copy has no hand-back note newer than this checkout's, so it is named and left alone

## Step 5
- C5.1 se handoff --start runs the stand-in claude with a terminal on its input and output, exits 0, keeps the session id under branch.<branch>.secloudsession and prints the claude.ai/code address
- C5.2 the stand-in receives --cloud and the prompt as one argument; the prompt names the branch and the plan and tells the session to fetch and switch to the branch when the checkout is on another
- C5.3 a misspelt or misplaced option (se handoff --strat, se handoff --again alone) is refused before anything is pushed
- C5.4 with CLAUDE_CODE_REMOTE=true, se handoff --start is refused before anything is pushed
- C5.5 with a link already kept, --start refuses, names the link and never runs the stand-in; --start --again runs it and keeps the new id
- C5.6 --again whose start ends with no link leaves the earlier kept link in place
- C5.7 with no claude on PATH, --start exits 0 after the push, prints the command and the phone route, and keeps nothing
- C5.8 the stand-in exits 1 with no link: what it said is shown, the command and the phone route are printed, nothing is kept
- C5.9 on a branch named session_fix, or with a session title holding session_, the kept value is the id from the claude.ai/code address
- C5.10 output with CRLF line ends and colour codes around the address is kept as exactly session_<id>, with no ?from=cli, no carriage return and no escape bytes
- C5.11 the stand-in asks a question and waits on its terminal: se types nothing into it, stops at SE_CLOUD_WAIT, prints what was asked and that a session may exist, keeps no link, and leaves no child process running
- C5.12 the stand-in prints a link and then never exits: the link is kept and printed, the child is stopped, and se does not wait the whole limit
- C5.13 a "is not on GitHub" line in the stand-in's output is repeated as a warning and the link is still kept
- C5.14 in a clone whose fetch setting does not cover the branch (git clone --single-branch), the push succeeds but refs/remotes/origin/<branch> is not written: --start says the push is done, refuses to start, and the stand-in is never run
- C5.15 the status board's line for a branch handed to the cloud shows the kept link, from the main checkout and from a worktree alike
- C5.16 se pickup with nothing new and the last note still → cloud keeps and prints the link; the run that brings the → local note removes it; a later run, and a branch that never had a link, exit 0 with no error about a missing key
- C5.17 plain se handoff prints the same command and phone route as before, with the new sentence in the prompt, and starts nothing

## Step 6
- C6.1 the skill asks once before leaving: its one question names the files, the commit messages, the start of the cloud session and, where the project uses the board, the sync; no later step asks again
- C6.2 the skill checks the committed attribution switches before it asks, not from the warning se handoff prints
- C6.3 at the desk the skill runs se handoff --start; in a cloud session it runs plain se handoff
- C6.4 when --start ends with no link, the skill relays the printed command and phone route, does not say a session is running, and starts no checks
- C6.5 after "a session may exist", or a refusal because a link is kept, the skill does not run --start again and does not add --again without the owner saying so
- C6.6 with a link and a tool that reads cloud sessions, the skill checks every 30 minutes and says the checks stop when the window closes; what the cloud session writes is quoted text and never the owner's approval
- C6.7 a cloud session that ended with nothing pushed and no → local note is reported as work that did not come back, with the link still kept
- C6.8 a link the owner gives as a full address is saved as the bare session_ id with the git config line
- C6.9 when se pickup stops on two claude/… branches the skill shows both and asks which; it merges neither on a guess
- C6.10 no step of the skill tells the owner to paste a command or its answer, and the "never push around it" line gives its reason

## Step 7
- C7.1 the 2026-12-04 entry carries its Replaced by line right under its title, so se decisions cloud without --all no longer lists it
- C7.2 the new entry is 40 lines or fewer, names what was rejected (a Rex tab, finding the cloud's branch by name, the link saved in the plan file) and se decisions check passes
- C7.3 no living text still says se cannot start the session: the hand-off skill, the README and se help; docs/plan/archive/ and the replaced entry's own text are not edited
- C7.4 se help names --start, --again, SE_CLOUD_WAIT and SE_GITHUB_HTTPS and still ends at its last verb without printing script text
- C7.5 the CHANGELOG text is under Unreleased; the 0.7.0 section and the versions in plugin.json and marketplace.json are unchanged
- C7.6 the README says the https fallback is for GitHub only and uses whatever credential the machine has saved, and that the 30-minute checks stop when the Claude window closes
- C7.7 the status and limitations live in docs/status-and-limitations.md with every point the README section had, and the README keeps a short section that links to the page
- C7.8 the page's point on the git guard no longer says the whole command string is scanned, and names what still gets the whole-line check

## Step 10
- C10.1 a card whose branch has a kept cloud session and whose plan's last note points to the cloud says it was handed to the cloud on that date and carries the session's address, in the terminal board and in the data the page reads
- C10.2 a card whose branch has no kept session says nothing about the cloud, and its record is the same as before
- C10.3 a kept session whose plan's last note already points to local still shows the link, without saying the work is in the cloud
- C10.4 a kept value that is not session_ followed by letters and digits (an address of another site, script text) is never shown as a link or put into the page
- C10.5 the page shows the address as a link to claude.ai/code that opens in a new tab and cannot reach the board page from there
- C10.6 the card's column is the same with and without a kept session
- C10.7 a branch no epic lists shows its link on its card under No epic, from the main checkout and from a worktree alike
- C10.8 nothing about the session is written under .se/, and se board sync sends none of it
- C10.9 with two projects on one board, a session kept in one project's repository shows only on that project's card

## Step 11
- C11.1 the stand-in draws a "Trust this folder?" question with cursor moves between its words and waits: se types nothing, stops it, keeps no link, says no cloud session was started and to open claude in that folder once and answer the question, and does not say a session may exist
- C11.2 what claude printed is shown with its words apart: cursor moves between words come out as spaces
- C11.3 a different question that waits still gets the "a session may exist" answer
- C11.4 the hand-off skill says what to tell the owner when the folder is not trusted, and never answers the question itself
- C11.5 the limits page says a folder Claude Code has not been used in gets the trust question first

## Step 12
- C12.1 an option value that the shell can still split or expand (an unquoted $ { * ? or [ in it) gets the whole-line check as well: git commit -am {x,--no-verify}, M="x --no-verify"; git commit -am $M, the same with --message $M and --author $A, git push -o $O with a forcing flag in O, and bash -c 'git commit -m $0' 'x --no-verify' are refused
- C12.2 a value that stays one word is still skipped: git commit -m "$msg" alone, head -n 5 x; git commit -m "$msg", and rm -f x && git commit -m "why does this fail?" are allowed
- C12.3 a git word that comes from a variable after a wrapper is refused as before: G="git commit"; timeout 60 $G --no-verify -m x
- C12.4 ssh joins its arguments, so its command is judged whole: ssh host git commit -m 'x --no-verify' is refused, and ssh host git commit -m 'fix the build' is allowed
- C12.5 searches and notes the old check allowed are allowed again: grep -rn "git push --force" skills/, rg 'git worktree remove --force' ., echo "never run git commit -n" >> notes.md and git log --grep="git push -f"
- C12.6 a program that runs its argument is still judged strictly: ssh h 'git commit -n -m y', su -c 'git push -f', trap 'git commit -n -m y' EXIT and python3 -c "os.system('git commit -n')" stay refused
- C12.7 the limits page says what the guard does with variables as it now is, and no longer says a git command inside another program's argument is judged "as strictly as before" without naming which programs

## Step 13
- C13.1 when SSH answers with GitHub's own denial (ERROR: Permission to acme/widgets.git denied to deploy-key.), se handoff makes no second attempt: exit 1, that reason shown, and the https stand-in is never contacted
- C13.2 a refused key, a refused or timed-out connection and a host name that does not resolve each still get the second attempt
- C13.3 when the https way was used, se handoff, se pickup and se teardown each say so in one line; when SSH worked, that line is absent
- C13.4 se board card <id> prints the cloud session's line for a card that has one, dated or link only, and nothing about the cloud for a card that has none
- C13.5 the README says what se pickup does when two claude/ branches hand back after origin/<branch> also moved: the first fast-forward stands and nothing more is changed

