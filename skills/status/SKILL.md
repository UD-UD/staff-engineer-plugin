---
name: status
description: Status - "where was I", "what's in flight", "resume work", "which worktrees", or picking work back up after a break, reboot, or context switch. Runs the plugin's deterministic `se` board and helps act on what it reports.
---

# Status Board (thin wrapper)

The board is deterministic — never re-derive by hand what the script prints.

`se` is the view of worktrees and sessions; a worktree that is a card shows its
id. Questions about what is planned, ready or in review are answered by
`se board`, and "what should I work on" by `se board next` (the `board` skill).

1. Run `se` (on PATH when the plugin is installed; fallback:
   `"${CLAUDE_PLUGIN_ROOT}/scripts/se"`). Show its output to the user verbatim.
2. Everything it prints comes from durable on-disk state (git, TODO
   checklists in `docs/plan/` and `docs/plan/archive/`, session transcripts
   and the memory folder under `~/.claude/projects/`), so it
   is correct even right after a reboot. The `● running` markers are a live
   overlay only.
3. Your job is what the script can't do — act on its anomaly lines when the
   user wants:
   - merged-but-not-torn-down → safe teardown (worktree skill, step 5);
     several at once go in one `se teardown <a> <b> …`.
   - plan drafts waiting → `se plans` names them; offer to start the
     worktree for one (worktree skill, step 4).
   - MERGED with unticked plan items → the checklist and the merge disagree.
     Check each open item against what actually landed: tick the ones that
     shipped (with a one-line note), and report any that really did not —
     before the teardown, never after, since the merged plan file is the
     record of what was built.
   - no plan file → offer `/se:plan`.
   - handed to the cloud (the line carries the session's link when one is
     kept) → once the cloud session has handed it back, run `se pickup` in
     that worktree (the `handoff` skill, step 6).
   - `context:` findings (a `CLAUDE.md` past 200 lines, a memory index past
     its cutoff, index lines naming missing notes, notes the index omits) →
     `se context` shows the detail; propose the fix, change nothing unasked.
   - finished plans not filed → nothing to do now: the next `/se:pr` files
     them. A plan whose branch is gone with open items → ask the user
     whether it is done; never move or tick it on a guess.
   - stale worktrees → ask if abandoned; never tear down on your own.
   - a dirty worktree with no saved session → its sessions may live under a
     different encoded dir (path was moved/renamed, or sessions were started
     in a subdirectory). Ground truth: the `"cwd"` field inside jsonls under
     `~/.claude/projects/*/`, or `~/.claude/history.jsonl` which maps every
     prompt to {project, sessionId}.
4. To resume a session other than the most recent one in a worktree:
   `cd <worktree> && claude --resume` opens that directory's session picker
   (`--fork-session` revisits one without advancing it).
5. At a stage gate the user may also be choosing what to do with the
   session's context; offer the options in this order and stop at the first
   that fits:
   - continue in this session — the next stage needs this one's reasoning
     verbatim, and there is room.
   - `/compact` with an instruction naming what the next stage needs —
     relevant context, but the window is filling.
   - a fresh session from the plan file — nothing here matters to what's
     next, the TODO checklist is the hand-off.
