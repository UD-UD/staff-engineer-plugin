## 2026-12-29 — The project board works out every column but one

**See also:** 2026-12-29-a-board-card-has-a-short-id-and.md, which adds ids, the order of
Prioritised, and one card that follows its work through every column.

**Decided.** `se board` shows epics and tasks in six columns (Idea, Prioritised, Engineering
ready, In progress, In review, Done). Five of them nobody ever sets: a card's column is worked
out on every read from what already exists, which is the epic file, the task's plan, its
branch and worktree, and its pull request. The first rule that fits wins, from Done down. A
task is one worktree, matched by name.

One column is the owner's to set: whether an idea is prioritised. It is one line,
`Prioritised: <date>`, in the idea's own epic file (`.se/epics/<epic>.md`), written by
`se board prioritise <name>` and taken out by `se board deprioritise <name>`. The line counts
only while the epic has no task list; an epic with tasks is past that point and its cards
follow their plans. `se board add <text>` writes a new idea down. The board page can make
these two changes, through the same commands, and no others.

**Why.** A stored status is a second copy of the truth and it goes stale: the research for
this feature found the same complaint in every tracker it looked at, cards that say "in
progress" for work merged weeks ago. The plugin already holds every fact those five columns
need in files and git, so a script reads them and the board cannot disagree with the work.
Priority is the exception because no file or branch can show it: it is a choice, not a fact.
The first build stored nothing and had a read-only page; on first use the owner asked to move
an idea to Prioritised by hand and to add ideas on the page.

**Rejected.** A status field per task, set by Claude or by the owner: stale by design.
Dragging a card into a worked-out column: the same problem by another door. A separate file
for priorities: a second place to keep in step with the epic files, where a line in the
epic's own file travels with it through `se board sync`. GitHub Issues as the store: a
network call on every read, and tied to one host. A hard stop on starting a task that is not
Engineering ready: a filled heading is a weak signal, so the column only reports. Counting
only committed changes as "in progress": code is committed late in this workflow, so a task
being built would sit in Prioritised; uncommitted files in its worktree count.
