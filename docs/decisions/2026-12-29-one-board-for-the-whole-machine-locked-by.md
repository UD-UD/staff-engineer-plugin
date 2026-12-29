## 2026-12-29 — One board for the whole machine, locked by its port

**Decided.** There is one project board per machine, not one per session or per project.
- Each repository keeps its own board folder, `.se/`, in its main checkout.
- One common file, `~/.se/projects`, lists every repository where `se` has run. Worktrees
  and sessions of one repository are a single line. `se board forget <name>` takes one off.
- One local server (`board/server.py`, standard-library Python, loopback only) serves one
  page for all listed projects. The port is the lock: a second server cannot bind.
- `se board open` is the only thing that opens the page, as a tab in the default browser, and
  it opens one only when the server reports no page connected. The page holds a stream open
  to the server for as long as it is open; that stream is how "a tab is open" is known.
  Nothing opens at session start.
- The page reads everything and changes two things: a new idea, and an idea's priority. The
  server takes a change only as JSON posted from its own page (it checks `Origin` and answers
  no preflight), only for a project already on its list, and hands it to `se board`.

**Why.** The owner runs several sessions across several projects at once and asked for "only
one board across multiple session and projects", not "5 boards popping up for 5 sessions".
Any design where a session owns its board fails that by construction, so ownership sits with
the machine and every session only asks for the board.

**Rejected.** A static HTML file written on demand: it cannot refresh, and it cannot tell
whether a window is already open, so each call opens another tab. A lock file holding a
process id: a crash leaves it behind and needs cleanup rules; a bound port is released by the
system. The page polling and the server remembering the last poll: browsers slow timers in
background tabs to once a minute, so the answer would lag by a minute after a window closes.
One page on claude.ai that sessions republish: it refreshes only when a model run updates it.
All epics in one home folder: cloud sessions and other machines could never see them.

**Known gap.** Right after the machine wakes from sleep the page's stream takes a few seconds
to reconnect, and `se board open` in that gap opens a second tab.
