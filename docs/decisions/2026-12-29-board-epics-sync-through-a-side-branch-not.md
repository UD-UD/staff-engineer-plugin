## 2026-12-29 — Board epics sync through a side branch, not pull requests

**Decided.** A project's epic files live in `.se/`, which git ignores in the project. They
reach other machines and cloud sessions through `se board sync`: it makes `.se/` a linked
checkout of a branch named `se-board` in the same repository, commits what changed with the
message `board: sync`, rebases on the remote branch and pushes, never forced. When two
machines changed the same line, sync stops, keeps this machine's version in `.se` and pushes
nothing. Before the first sync in a project the folder is a plain ignored folder and nothing
leaves the machine.

**Why.** The owner asked for board data in "a git ignore folder for SE which is synced across
cloud and local sessions". A cloud session starts from a fresh clone and sees only what is on
the remote, so a plain ignored folder never reaches it. A branch is the smallest thing that
does, and a real checkout gets git's own merge when two sessions edit.

**Rejected.** A small planning pull request per epic into the base branch: the owner wanted
the board out of the tracked tree, and it would put an approval and a CI run between having an
idea and seeing it. A snapshot of the folder written into a ref with plumbing: two editors
would need a hand-written three-way merge. A separate clone inside `.se/`: it needs the
network to create and stores every object twice.

**Costs accepted.** A `se-board` branch shows in the repository's branch list once sync has
run there. `.se` appears in `git worktree list`; `se` leaves it out of its own lists, other
tools will show it. The sync commit and rebase run without the project's commit hooks
(`core.hooksPath=/dev/null`): those hooks lint and test code, the branch holds only epic
files, and a hook that fails there would make every sync fail. Push hooks still run. This is
the one place `se` skips a hook, and only on this branch.
