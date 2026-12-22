## 2026-12-23 — One file per decision, found by a script

**Decided.** The decision log is `docs/decisions/<date>-<title>.md`, one entry each.
`se decisions <words>` searches it, `se decisions check` judges only what a branch adds, and
`se decisions split` moves an existing single file over. A single `docs/decisions.md` stays
supported: the search reads both.

**Why.** One project's file reached 1.2 MB and 416 entries: too large for an agent to read, and
touched by 228 of 779 commits in 90 days. Its own CLAUDE.md asked for an entry on every bug fix,
so the layout alone would not have slowed it; `plan` and `setup` now say what stays out.

**Rejected — an archive file per month or year.** One month there was 360 KB, branches still
share the current file, and a search still has to read every archive.

**Rejected — a committed index.** Every branch would edit it, which brings the conflicts back.
The list is built on each run instead.

**Rejected — a model that summarises old entries.** It costs money and can drop the reason a
choice was made.

**Rejected — a 25-line limit.** 8 of this repo's own 13 entries were longer. 40 catches the
build diaries without flagging ordinary entries.
