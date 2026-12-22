## 2026-12-05 — A branch's plan is only one named for it

**Decided.** `se` finds a branch's plan only by its name: exact, then flattened, in
`docs/plan/` and then `docs/plan/archive/`. The "there is exactly one plan here" fallback
(recorded under 2026-08-30, and kept for the board's display when the teardown gate dropped
it) is removed. A branch without its own plan gets the board's "no plan file" line.

**Why.** Since 0.4.0 the pr step files finished plans into `docs/plan/archive/`, so `main`
usually holds a single leftover plan, and every fresh branch showed it as its own. A cloud
session on a new branch read that plan's last step off the board and offered to tear down
`ponytail-adoptions`.

**Rejected.** Keeping the fallback but skipping a plan the base branch already carries: more
code, and it needs the base ref, which a cloud clone may not have. A plan named differently
from its branch now shows "no plan file"; renaming it fixes that, and `se handoff` and the
teardown gate already required the branch's name.
