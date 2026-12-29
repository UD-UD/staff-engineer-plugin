## 2026-12-29 — A board card has a short id and follows its work through every column

**Decided.** Builds on "The project board works out every column but one" of the same day.

- Every card has a short id (`SE-002`). The number is given once, kept in `.se/ids`, and never
  used again. The letters are the project's initials, or the word in `.se/prefix`.
- An idea with no task list is one card, and a worktree named after it is that card. The card
  moves through every column as the work does; planning happens while it is in Prioritised.
  An epic may still list tasks, each a card of its own, for an idea too big for one pull
  request.
- The order of Prioritised is the owner's. `.se/order` lists card numbers from the top, set by
  `se board rank` or by dragging on the page. A task with no place of its own stands where its
  epic stood.
- A plan's waves are sub-cards inside their card. They are read from the plan's checklist and
  never move alone.
- `se board card <id>` is the one place that shows everything about a card, worked out on
  each read: the plan, the decisions, docs and tests its branch changed, its pull request and
  its last session.

**Why.** The owner asked for `se` to work from the board: "short ids like SE-002" to name a
card in a session, "the order of cards in the prioritise column the priority/rank", and a
card that is "a sigle place to see all decisions we took, architecturecal docs , tests added".
Their flow puts planning in Prioritised and the plan's waves inside the card in progress. A
separate task list per idea made the common case, one idea and one pull request, need two
cards and a rename.

**Rejected.** Ids worked out from names or from the order of files: a rename or a new file
would change them, and an id is only useful if it stays. Numbering in the epic file itself:
tasks and loose worktrees have no file of their own, and giving out the next number needs one
place to lock. The order as a line in each epic file (the earlier record rejected a second
file for priority): an order is a relation between cards, so one drag would rewrite many
files, where one list changes in one place. Waves as cards that move between columns: a wave
has no pull request, so review and merge cannot be worked out for it. Storing what a card
links to (decisions, tests): a second copy that goes stale, where the branch's own changes
already say it. Giving out ids in a cloud session: two machines numbering at once would give
one number to two cards, so the cloud reads and the desk numbers.

**Known limit.** Two desks that each number new cards before syncing can still clash; the sync
then stops on `.se/ids` and the owner settles it.
