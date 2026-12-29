## 2026-12-29 — A knowledge base of small files in an ignored folder

**Decided.** Each project gets a knowledge base at `.se/knowledge/`: one small text file per
item, in the main checkout, shared by every worktree and git-ignored. An item is a pitfall (what
went wrong before in some files) or a behaviour (what those files already promise, with the test
that guards it). The `facts` script reads and writes it. An item needs evidence, agents only
propose and the owner confirms, and an item that stops being true is closed, never deleted.
Nothing loads at session start: an agent gets an item when it plans a change to the item's
files, and the first time it opens one of them.

**Why.** Builders came back with two or three problems a feature, costing as many review rounds.
What a review found was written into a pull request and then lost to the next feature.

**Rejected - pulling the graph out of the manager-assist plugin and sharing it.** That store
works and its owner wants it left alone until this one has proved itself. Only its field names
are reused, so a later move stays cheap.

**Rejected - a committed folder.** Every branch would edit it, and the owner asked for it to be
ignored for now. The cost is real: it is missing from cloud sessions and other clones, a full
`git clean -x` deletes it, and each item's file holds its only history.

**Rejected - one store per worktree.** A pitfall confirmed on one branch would be unknown to the
branch beside it, which is the loss this is meant to stop.

**Rejected - loading it at session start.** That costs every session whatever it is working on,
and grows with the store. A hook that speaks once per file costs nothing until the file is opened.

**Rejected - a search by meaning, or a model that writes the items.** Both cost money on every
use, and a model can confirm its own guess. Matching is by file path and plain words.
