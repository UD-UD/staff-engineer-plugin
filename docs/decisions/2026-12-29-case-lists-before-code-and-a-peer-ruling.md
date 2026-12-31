## 2026-12-29 — Case lists before code and a peer ruling on a removed test

**Decided.** A plan gets a cases file beside it, `docs/plan/<branch>.cases.md`: for each step, the
bad inputs, unusual states, failures and environments that must hold. A builder writes a failing
test for each case before the code and names the case id in it; `se cases` exits 1 while a case
has no test. Before a pull request, `facts check` stops a branch that removed the test guarding
a confirmed behaviour. A fresh `peer` agent on Fable then rules, from the code and with cited
lines, whether the removal makes sense. If another test still guards the behaviour, only the
guard is replaced; otherwise the behaviour is closed, and the owner can reopen it.

**Why.** Of about 37 findings on four of this repo's branches, none was a forgotten feature.
Nearly all were a case nobody listed: odd input, unusual state, a different environment. A
record of past mistakes alone would not have caught them; a list written before the code does.

**Reviewers are given none of it.** The staff reviewer and the inquisitor are told to leave the
knowledge base and the case lists unopened, and a hook refuses them the read. A reviewer handed
the list of expected cases checks that list and stops looking; one handed past pitfalls leans
against the work. This keeps the 2026-10-06 decision that a reviewer starts with fresh eyes.
The cases file is separate from the plan for the same reason: the reviewer reads the plan.

**Rejected - the cases inside the plan file.** The reviewer would read them.

**Rejected - stopping the pull request until the owner rules.** The owner chose a peer agent:
most removals are honest, and a ruling with cited lines is quicker to overrule than to make.

**Rejected - the reviewing agent as the peer.** It has already formed a view of the branch.

**Rejected - the peer on the session's own model.** The owner chose Fable for this one ruling.

**Known limit.** The hook sees only the text of a shell command, so a broad command can still
show a reviewer a case list. The instruction covers what the hook cannot.
