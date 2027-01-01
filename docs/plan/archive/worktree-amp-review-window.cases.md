# Cases for worktree-amp-review-window

Each case is named, by its id, in the test that proves it. What only a real
Rex and a real Amp can show is tried by hand in steps 4 and 6 of the plan, and
written down there.

## What already exists

Nothing is recorded in the knowledge base for these files (checked 2027-01-01).

## Step 1
- C1.1 with a session, the copy is kept in the consult folder of SE_HOME, readable by the owner only also when that folder was there before with wider rights, and the second review of a branch uses the same folder
- C1.2 the second review's copy holds the code as it is now: a file deleted since is gone, a read-only folder does not stop it, and the folder itself and the plugin file are the same ones as before
- C1.3 anything else left under .amp/ of a kept copy is removed before the next run
- C1.4 a run that fails before there is anything to copy leaves the kept copy as it was
- C1.5 a run killed while the copy is made does not harm the next one
- C1.6 two consults of the same work at the same time each give an answer, and the second leaves the first one's copy alone
- C1.7 a folder unused for a week is deleted, one that was used since is not, nor one that a consult or a window is in
- C1.8 a folder without a thread goes as soon as no window stands in it
- C1.9 without a session and without a window, with a model named, or with codex, the temporary folder is used and removed and nothing is kept
- C1.10 a consult folder that cannot be made, or that lies inside the repository, still gives a review

## Step 2
- C2.1 a second review of the same branch in the same session goes on in the first one's thread, and is told to look again and to say what is fixed; the first is not told so
- C2.2 another branch, another session, another repository with the same branch name and a detached head each get a new thread
- C2.3 origin/x and x are the same branch, and a linked worktree is the same repository
- C2.4 plan consults share a thread by the plan's name only, never with a review; without a name each has its own; a name with slashes, dots, spaces or great length stays in the consult folder
- C2.5 two diagnoses never share a thread
- C2.6 --name on a review or a diagnosis, or without a value, is wrong usage
- C2.7 a thread that is gone, or whose run fails, is replaced by a fresh one in the same run, said in one line, and the new one is remembered
- C2.8 a thread note that is empty, cut short or starts with a dash is never given to amp
- C2.9 a named model gets a thread of its own and the remembered one stays
- C2.10 all attempts share one time limit
- C2.11 a kept thread is not archived after the run, and a temporary one is as before

## Step 3
- C3.24 the window script gets the thread, the copy, one line with the request's id and the command to run, and amp is not run out of sight
- C3.25 the request file holds the whole prompt and not the id, and git status in the copy does not show it
- C3.26 the answer is the first finished turn after the request: an earlier turn, a later one, a note typed in the middle and a tool result that repeats the id are not taken for it
- C3.27 a window that cannot be opened, is closed half way, or never gets the line leads to the same thread without the window, and to a fresh one when that is refused as open, and amp in the window is stopped
- C3.28 a run stopped by the owner, in a message or in a tool, ends the consult with that reason and starts nothing else
- C3.29 at the time limit and on a stop signal amp in the window is stopped, and nothing else is started
- C3.30 an error, an empty answer, a length limit, or amp waiting for input without an answer is noticed well before the time limit
- C3.31 one failed look at the thread does not end the run, five in a row do
- C3.32 a script that is missing, a folder or not executable is said in one line and the review goes on; a path that starts with ~ and one with spaces work
- C3.33 two consults of one session at once: each has a window of its own, and neither waits for the other
- C3.34 amp in the window runs in the copy with the cleaned environment, and never finds a repository above the copy
- C3.35 the folder counts as in use for as long as that amp runs
- C3.36 the copy's path is taken out of the answer also when it is written from the home folder or as a file link
- C3.37 a change to the copy during a run in the window makes the run fail

## Step 5
- C5.10 the review skill says that a re-review goes on by itself, and that nothing more is passed for it
- C5.11 the review skill says that the owner can watch and type, and what follows when they stop a review
- C5.12 the plan skill passes the plan's name, the same one each time
- C5.13 the lines before the answer's path are passed on, and only the last line is the path
- C5.14 the README says where copies are kept, for how long, and how to write a window script
- C5.15 the limits page says what a window and a kept copy cost
- C5.16 the decision entry is there, is 40 lines or fewer, and passes the check
- C5.17 the debug skill's words hold for a diagnosis in a window
