## 2027-01-01 — Amp works in the owner's own window, and re-reviews go on in its thread

**Context.** `scripts/consult` ran Amp out of sight and began a new thread every time. The owner
wanted to watch a review, to add to it, and to have a re-review know the first one.

**Decided.** When `SE_CONSULT_WINDOW` names a script, the run happens inside Amp's own window: the
script shows the thread and types one line that points at a request file in the copy, and the
answer is read from the thread. Reviews of one branch in one Claude session share a thread, and so
do second opinions on one plan; a diagnosis never does. For both the copy is kept, in
`~/.se/consult`. Whatever goes wrong leads to the run as it was before: the same thread without
the window, then a new thread, then the Claude reviewer. Only the owner's stop, the time limit and
a changed copy end it at once.

**Why.** Amp refuses a thread that is open in another Amp, and a window opened on a thread that a
script is running shows nothing (both tried). So to be seen, the run has to be in the window.

**What this changes.** In 2026-12-31, "Consult an outside reviewer"
(2026-12-31-consult-an-outside-reviewer-amp-by-default.md), the copy was always thrown away. The
rest of that entry stands: the copy, the plugin that refuses edits, the private thread, no model
named. Claude still passes no earlier findings on.

**Rejected.**
- **A log of Amp's output in a pane:** it is not Amp's window, and nothing can be typed into it.
- **Commands for one terminal in the plugin:** the script belongs to the owner's own set-up.
- **One thread for all work:** it mixes unrelated work and never stops growing.
- **Amp in the live folder, so that it can always read the code:** it runs tools without asking.

**What it costs.** A re-review is not a look with fresh eyes. Copies of code stay on the disk for
a week. Telling whether Amp is at work means reading its screen, which can change.
