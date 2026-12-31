## 2026-12-30 — Board sync leaves the knowledge base on this machine

**Decided.** `se board sync` saves the board's files in `.se/` to the `se-board` branch and
leaves `.se/knowledge/` out: the items and the hook's "already shown" records stay on the
machine they were written on. A knowledge folder that the `se-board` branch carries anyway is
never shown to agents, the same rule as for one the project itself tracks.

**Why.** The board and the knowledge base were built on two branches and both keep their files
in `.se/`. Together, a sync pushed the knowledge base to GitHub, which the owner had asked to
keep ignored for now. And once `.se/` is a checkout of a branch, whatever is pushed to that
branch arrives in the folder the hook reads from and would be shown to agents as "confirmed by
the owner". Only the owner's own yes on this machine makes an item their word.

**Rejected - syncing the knowledge base with the board.** Cloud sessions and other machines
would get it, which is a real gain. The cost is that anyone who can push to one branch can
write instructions every agent then follows as the owner's. That needs a way to tell whose
word an item is, which does not exist yet.

**Rejected - syncing only the "already shown" records.** They say which session saw which
file. They mean nothing on another machine and would change on every sync.

**Costs accepted.** A cloud session has the board and not the knowledge base. A second machine
builds its own. The owner asked for this on 2026-12-30, after seeing both options.
