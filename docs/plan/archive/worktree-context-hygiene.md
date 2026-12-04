# se: keep project knowledge from drifting (owner-approved ideas 3–7)

**APPROVED by the owner 2026-12-04 — "Go ahead with all recommendation":** Q1 plans are
filed into `docs/plan/archive/` as part of the PR; Q2 `SE_CODEX` has two values only,
`off|ask`; Q3 budgets are Claude Code's own (200 lines; 200 lines / 25 KB); Q4 work happens
in a new worktree `context-hygiene` (branch `worktree-context-hygiene`) off fresh
`origin/main` (95a17d2, 0.3.1). Plain-English version:
https://claude.ai/artifact/47TQMiingASo3SdfzpV7Hb

**Owner addition 2026-12-04 — "Lets build it and also make sure the se plugin is installable
in claude cloud sessions":** item 8 below, built first (Wave 0) so every later wave is tested on
Linux too. "Lets build it" is the go-ahead to create the worktree and start; the wave gates
still apply.

**Handover to the session that builds it** (the fancy-chat session that wrote this cannot
create a worktree in this repo):
1. Copy this file to `docs/plan/worktree-context-hygiene.md` and end it with the `## TODO`
   below (waves as listed). Add the 2026-12-04 decision to `docs/decisions.md`.
2. Baseline: `bash tests/run.sh` (this repo's only baseline entry); record the count.
3. Ask the owner which model the builders use before dispatching wave 1 (owner rule: they
   pick it each time). Builders never commit; nothing is committed or pushed unless the owner
   asks in that message; no AI attribution anywhere; every review runs on Claude reviewers,
   never Codex; plain English to the owner; stop for the owner's go-ahead after every wave.

## Problem

fancy-chat (an se project) needed a four-commit clean-up mid-work (its PR #60):

- root `CLAUDE.md` grew 18 → 122 KB (1,503 lines, 46.5k tokens every session) with nobody
  noticing, although `PRINCIPLES.md` §8 already said "never let it grow into a manual";
- memory notes still said "in flight" for work merged months earlier;
- 34 finished plans sit beside the live ones in `docs/plan/`;
- the README and design docs described removed features and recommended unsafe commands;
- Codex kept being offered after the owner chose Claude-only reviews.

se states the right rules but nothing measures them, nothing tidies when work ends, and
review never looks at the docs. Goal: make each drift visible, or handled, when it happens.

Owner chose ideas 3–7 ("3-7 looks good", 2026-12-04); not 1 (command guards) or 2 (owner-only
baseline commands).

### Facts this plan rests on (Claude Code docs, memory.md / hooks.md, checked 2026-12-04)

- `MEMORY.md`: the first **200 lines or 25 KB**, whichever comes first, load at session start;
  the rest silently does not. One memory folder per git repo (all worktrees share it);
  relocatable with the `autoMemoryDirectory` setting.
- `.claude/rules/**/*.md` (recursive): without `paths:` they load at launch; with `paths:`,
  when a matching file is read or edited.
- `@path` imports in CLAUDE.md load in full at launch, are ignored inside code, max depth 4.
- Claude Code warns at startup when a CLAUDE.md passes **200 lines**.
- SessionStart hook stdout is injected at startup, resume, clear, compact and fork — so
  `PRINCIPLES.md` is paid again after every compaction — and is capped at 10,000 characters.
- settings `env` applies "to every session and its subprocesses" (Bash-tool reach is inferred,
  verified live in step 5).

### Cloud-session facts (code.claude.com docs, checked 2026-12-04)

- **Repo settings do NOT install plugins in Anthropic-hosted cloud sessions.**
  `extraKnownMarketplaces` + `enabledPlugins` in a committed `.claude/settings.json` need the
  workspace trust dialog, which a cloud session never shows (cloud-environments.md "What
  carries over from your setup"; plugins/loading.md "Trust check … for repository plugins").
  Nothing installs and nothing asks.
- **The documented route is the claude.ai account:** claude.ai/customize/plugins → Add → Add
  marketplace → `UD-UD/staff-engineer-plugin` (public repo, accepted as `owner/repo`).
  Account plugins "download when you start a session" (plugins/loading.md "Synced plugins").
  A local `/plugin install` does NOT add it to the account. Not documented: pinning a ref there.
- A setup script may run `claude plugin marketplace add` + `claude plugin install` (install.md
  "Install from your shell"); whether `claude` is on PATH at setup time is not documented.
- Cloud sandbox: **Ubuntu 24.04, GNU userland, runs as root, HOME=/root, no `~/.claude` of the
  owner's**; has python3, git, gh, jq, ripgrep. `CLAUDE_CODE_REMOTE=true` in cloud sessions,
  unset locally (hooks.md). Plugins are copied to a cache: nothing outside the plugin root.
- `claude plugin validate <path> [--strict]` checks the manifests (exit 0/1/2). The docs name
  `"."` for a root plugin source; ours is `"./"` — let validate decide, change only if it fails.
- **This repo's CI runs only on `macos-latest`**: Linux has never run the suite.
- Found while checking: `bin/se`'s `mtime_epoch` tries BSD `stat -f %m` first. On GNU stat
  `-f` means "file system" and `%m` is read as a file name, so it prints file-system details
  and exits non-zero, and the GNU fallback's number is appended after them: the board's
  session-age arithmetic gets garbage on Linux. (Reasoned from GNU stat's options, not yet run
  — Docker was not running. The Linux run in step 0 settles it.)
- `hooks/scripts/se-path-nudge.sh` tells the user to link `se` into their terminal's PATH. In
  a cloud session there is no terminal of theirs, and each session is a fresh machine, so it
  would print the same misleading hint at every cloud session start.

### Assumptions (confirm)

- A1. Plans are filed into `docs/plan/archive/` **on the branch, as part of the PR** — se
  never commits to main, so teardown cannot do it. `se` then reads archived plans too.
- A2. `se` lists the memory notes that name a finished branch; the agent updates them
  (judgement). Nothing is deleted without the user.
- A3. The Codex setting is `SE_CODEX=off|ask` (default `ask` = today), set in settings `env`.
  The Claude reviewers always run; Codex was only ever an extra opinion. No `always` value.
- A4. Budgets are Claude Code's own: 200 lines for CLAUDE.md, 200 lines / 25 KB for MEMORY.md.
- A5. Idea 7 saves ~2.3 KB of 7.3 KB (~550 tokens per session start and per compaction), not
  the ~2,000 tokens estimated in conversation. Worth doing, small.

## Approach

### 3. Start-up size watch

**New verb `se context`**: reports what this repo loads at every session start — root
`CLAUDE.md` (lines, bytes) plus its `@imports` outside code, `CLAUDE.local.md`, every
`.claude/rules/**/*.md` without `paths:`, and the memory index (lines and bytes against the
200 / 25 KB cutoff, honouring `autoMemoryDirectory`). Also memory-index integrity: index lines
pointing at a missing file; note files the index does not list. (`[[name]]` links with no note
are **not** flagged — Claude Code's memory guidance says they mark notes worth writing later.)
Exit 1 when anything is over its limit or broken. Parsing in an inline python3 helper, like
`wt_json_py`; memory folder from the existing `session_dir` of the main checkout.

- `se status`: one summary line under the header, and the same findings as anomalies — one
  function, two callers, the `safe_to_teardown` pattern, so board and verb never disagree.
  Red: memory index past the cutoff (notes silently unloaded), broken index lines. Yellow:
  CLAUDE.md past 200 lines, unscoped rule notes, unlisted notes.
- `review` skill + `staff-reviewer`: when the diff touches `CLAUDE.md`, `CLAUDE.local.md` or
  `.claude/rules/`, run `se context` and report what it flags.
- `setup`: ships `skills/setup/templates/context-budget.test.mjs` — fancy-chat's test made
  generic (node:test, no dependencies, Node ≥ 22): root ≤ 200 lines, no `@imports`, every rule
  note scoped by valid `paths:` that match real files, every relative link in the living docs
  resolves. Setup wires it into the project's own suite so CI enforces it, or writes the
  equivalent in the project's runner. The shim template gains the "area notes, loaded on
  demand" section and the `.gitignore` exceptions `.claude/rules/` and `.claude/settings.json`
  need. "Slim the CLAUDE.md" moves area sections into `.claude/rules/<area>.md` with `paths:`.
- `retro`: a navigation finding goes to the matching area note, never the root shim unless it
  is an always-on rail. `PRINCIPLES.md` §8 says the same in one line.

Considered: prose only (rejected — §8 already says it, and the file grew 7×); a guard refusing
commits that grow CLAUDE.md (rejected — the owner did not choose guards, and the template test
already enforces it in CI).

### 4. End-of-work tidy-up

- **Plan filing**: the `pr` skill moves `docs/plan/<branch>.md` to `docs/plan/archive/` in the
  branch's last commit before opening the PR; the plan stays editable there. `plan_file_named`
  falls back to `docs/plan/archive/`, so the board's progress column, the "merged with unticked
  items" anomaly and the teardown gate keep working. `docs/plan/` then holds live plans only.
  `worktree`, `setup`, `review`, `check-sins`, `staff-reviewer` and README wording follow.
  Rejected: teardown moving it (a commit on main); leaving plans in place (status quo).
- **Plans already finished** (owner, 2026-12-04: "keep the plans, se should move them to
  archived"): plans are never deleted, only filed. The board counts plans in `docs/plan/` whose
  branch is merged or no longer exists ("N finished plans not filed"), and the `pr` step files
  those too, in the same last commit as its own — so the backlog clears on the next PR without
  any commit on main. A plan whose branch is gone but whose checklist is still open is listed,
  not moved: the owner decides.
- **Memory notes**: after a successful teardown, `se teardown` prints the notes in the project's
  memory folder that name the branch or worktree. The `worktree` skill's teardown step then
  marks each finished (merged, date, PR) and moves its index line out of any "in flight"
  group, asking before deleting anything.
- **Memory links**: the integrity checks in `se context`, shown on every board.

### 5. Review checks the docs against the change

- `staff-reviewer` and `review` gain a **docs drift** item after contract breaks: list what the
  diff removes or renames — files (`git diff --name-status -M`), commands (package scripts,
  CLI verbs and flags, make targets), settings, environment variables — and grep the living
  docs (README, CLAUDE.md, `.claude/rules/`, `docs/architecture/`; not `docs/plan/` or
  `decisions.md`, which record history) for each. For docs the diff itself edits, check every
  command they name exists. Leftovers are reported with doc:line.
- The deterministic share — dead paths in living docs — is the template test's link check, run
  in CI on every change, not only when someone asks for a review.

Considered: an `se drift` verb doing the greps. Rejected for now: what hurt fancy-chat was
mostly meaning (a README describing a removed product, unsafe advice, a command that exists but
crashes), which no grep finds; dead paths are already covered in CI. Revisit if reviews miss
mechanical leftovers.

### 6. Codex as one setting

`se codex` reads `SE_CODEX` before probing the CLI: `off` prints `codex: off (SE_CODEX=off)`
and exits 1; unset or `ask` is today's behaviour; any other value prints an error and exits 1
(no offer — fails closed). All five skills already offer Codex only on `codex: ready` and
otherwise say nothing, so this one check governs every offer with no skill edits. README
documents `"env": {"SE_CODEX": "off"}` in user or project settings. Setting it in the owner's
own settings is a separate owner action.

The 2026-10-06 decision (offer Codex when ready) stands as the default; this only adds an off
switch.

### 7. Shorter session-start text

`PRINCIPLES.md` keeps all ten numbered sections and every rule, but drops procedure the skills
already hold: §4's TODO-file and builder-wave paragraphs (in `plan`), §8's layout list (in
`setup`) and worktree mechanics (in `worktree`); §5's deviation procedure is tightened. Target
≤ 5.0 KB (from 7.3). `PRINCIPLES-SUBAGENT.md` ≤ 1.3 KB (from 1.6). `tests/test-manifest.sh`
gains both budgets so neither regrows, and asserts each stays under the hook's 10,000-character
cap. The PR maps every moved sentence to its home.

Prior decision 2026-09-21 rejected "rewriting PRINCIPLES.md wholesale for positive phrasing"
because the file is load-bearing and injected every session. Honoured: no rule is rephrased,
numbering is kept, only duplicated procedure leaves — and "injected every session (and every
compaction)" is the reason to do it.

### 8. Installable in cloud sessions (owner addition, 2026-12-04)

The install itself is an account action only the owner can take (claude.ai/customize/plugins,
add the marketplace `UD-UD/staff-engineer-plugin`). The plugin's job is to **work** once it is
there, on a Linux machine with no `~/.claude` history:

- **Linux in CI:** `.github/workflows/test.yml` runs `bash tests/run.sh` on `ubuntu-24.04`
  as well as `macos-latest` (a matrix). This is the lasting guard: every later change is
  tested on the cloud's OS. Any test that fails only on Linux is fixed in the code, or in a
  test helper's macOS-only command, never by skipping it on Linux.
- **`mtime_epoch`:** try GNU `stat -c %Y` first, BSD `stat -f %m` second (BSD rejects `-c`
  with no output, so the order is safe both ways). A test asserts the board's session age is
  a number plus a unit.
- **PATH hint:** `se-path-nudge.sh` exits silently when `CLAUDE_CODE_REMOTE=true`; its test
  gains that case.
- **Manifests:** `claude plugin validate . --strict` passes (fix `"./"` only if it fails).
  `tests/test-manifest.sh` asserts every hook command and skill reference to the plugin's own
  files uses `${CLAUDE_PLUGIN_ROOT}` (nothing outside the plugin root, which the cache drops).
- **README "Cloud sessions" section:** the claude.ai account route, step by step; that the
  repo-settings route does not install in Anthropic-hosted cloud sessions (and why); that the
  `se` terminal board is for the owner's own machine (cloud sessions use `/se:status`).

Rejected: having `setup` write `extraKnownMarketplaces` into projects' settings, because the
docs say Anthropic-hosted cloud sessions ignore it; a setup-script install, because the docs
do not say `claude` is on PATH then, so it could not be shown to work. Either is a follow-up if
the account route proves insufficient.

### 9. Hand work to the cloud and back (owner addition, 2026-12-04)

**Problem.** The owner leaves the workstation, and the machine goes off. The work must carry on
in a Claude cloud session (claude.ai/code, web or phone) and come back afterwards. The docs
(2026-12-04) say:
- The cloud clones the **pushed** branch, so unpushed commits and uncommitted changes stay
  behind.
- The CLI cannot move a running conversation to the cloud; `--teleport` only pulls one back.
- The cloud cannot see `~/.claude`: user memory, user settings, local plugins.
- The cloud tells Claude to add a `Claude-Session:` trailer to commits, which breaks the
  no-attribution rule.

Leaving today means pushing, writing down where you stopped, starting the cloud with the right
instructions, and on return pulling without clobbering anything, all by hand.

**Owner decisions:**
- Machine-off is the case; Remote Control gets one README line.
- Open work leaves as a normal commit the owner sees, then a push. No WIP commit, no bundle
  upload.
- se starts the cloud itself only if `claude --cloud` hands back a link. Otherwise it gives the
  command.
- Built here, in this worktree ("Build the handoff work here only").

**Spike (done):**
- `claude --cloud` without a terminal exits 1: "--cloud requires an interactive terminal". So
  `se` prints the command to run in a terminal before leaving, plus the claude.ai route for the
  phone.
- The binary's settings schema has `attribution.commit`, `.pr` and `.sessionUrl`. The docs name
  `sessionUrl: false` as the switch for the trailer.
- Still unknown, and settled live in the round trip: whether `--cloud` works from a linked
  worktree, and whether se loads in the cloud. The second needs this branch merged and the
  marketplace added on claude.ai.

**Approach — the plan file is the bridge.** The handoff note replaces the conversation. It goes
under `## Handoffs` at the end of the plan, as `### Handoff → cloud, YYYY-MM-DD` (or
`→ local`), with fixed headings:
- **Done**, **Next**, **Open questions**;
- **Only in this conversation**: decisions made in chat and not yet written down, and facts from
  memory the cloud cannot read.

No `- [ ]` lines, because `se` would count them as TODO.

- **`se handoff`.** Refuses on the base branch or a detached HEAD, a dirty tree (it lists the
  files), no plan, no `origin`, or no Handoff note dated today pointing the right way: `→ cloud`
  locally, `→ local` in a cloud session (`CLAUDE_CODE_REMOTE=true`). Then it pushes with
  `git push -u origin <branch>` and never forces; a rejected push says to `se pickup` first.
  Locally it prints the commit the cloud starts from, the `claude --cloud "<prompt>"` command,
  and the phone route (claude.ai/code → repo, branch, paste the prompt). The prompt is complete
  on its own: read the plan's last Handoff note, stay on this branch, and leave a `→ local` note
  and push before stopping. In the cloud it prints "on your machine, in this branch's worktree:
  `se pickup`". It warns when the project's `.claude/settings.json` lacks the attribution
  switches.
- **`se pickup`** (local). Refuses on a dirty tree or in a cloud session. It fetches the branch
  and acts on what it finds:
  - nothing new → says so;
  - behind → `git merge --ff-only`, listing the commits;
  - ahead → nothing to pick up;
  - diverged → refuses, listing both sides, and moves nothing.

  Then it prints the last Handoff note.
- **Board.** When a plan's last Handoff heading points `→ cloud`, the worktree gets the line
  "handed to the cloud <date> → `se pickup` when back". It reads the file only, no network.
- **`/se:handoff` skill.** Writes the note (judgement), commits the open work and the note after
  the owner sees the message (the commit skill's rules), then runs `se handoff` and relays the
  command. In the cloud, the same skill writes `→ local` and pushes.
- **Cloud-safe edges.**
  - `worktree` refuses in a cloud session: work on the branch the session was handed.
  - `status` offers `se pickup`.
  - `setup` writes `"attribution": {"commit": "", "pr": "", "sessionUrl": false}` into the
    project's `.claude/settings.json`.
  - This repo gets the same file, for the live round trip.

**Rejected:**
- Docs only: the forgotten push is found from the phone, too late.
- Full automation (a cloud SessionStart hook, scheduled check-ins, teleport wrappers): more
  moving parts, and the prompt already names the note.
- Faking a terminal so `se` can run `claude --cloud` itself: that attaches a full-screen
  interface the session cannot drive.

**Non-goals:** moving the live conversation; syncing `~/.claude`; wrapping `--teleport`;
multi-repo; Desktop's "Continue in cloud"; Remote Control support beyond one README line; any
PRINCIPLES.md change (it is at 6,244 of 6,400 bytes).

**Risks:**
- Diverged work: `se pickup` refuses and moves nothing.
- A thin note: fixed headings, and the skill lists chat-only decisions.
- The cloud cutting its own branch: the prompt says to stay on the branch, and cloud-mode
  `se handoff` refuses a branch with no plan.
- The cloud can push any branch: branch protection on `main` is advised in the README.
- One-time account setup by the owner: Claude GitHub App on the repo; the marketplace on
  claude.ai after merge.

## Files touched

- `bin/se` — `se context`; status line and anomalies; archived-plan lookup; teardown lists
  memory notes; `SE_CODEX`.
- `tests/test-se.sh` — fixture repos and fake HOME for each of the above.
- `tests/test-manifest.sh` — PRINCIPLES budgets.
- `skills/setup/SKILL.md`, new `skills/setup/templates/context-budget.test.mjs`.
- `skills/retro/SKILL.md`, `skills/review/SKILL.md`, `agents/staff-reviewer.md`,
  `skills/pr/SKILL.md`, `skills/worktree/SKILL.md`, `skills/check-sins/SKILL.md`,
  `skills/status/SKILL.md`, `agents/builder.md` (plan path wording).
- `PRINCIPLES.md`, `PRINCIPLES-SUBAGENT.md`.
- `README.md`, `CHANGELOG.md` (Unreleased), `docs/decisions.md`.
- Item 8: `.github/workflows/test.yml`, `hooks/scripts/se-path-nudge.sh`,
  `tests/test-se-path-nudge.sh`, `bin/se` (`mtime_epoch` only), any test helper Linux exposes,
  `README.md` (cloud section), `.claude-plugin/marketplace.json` only if validate fails.

## Non-goals

- Ideas 1 and 2 (command guards, owner-only baseline commands).
- Changing any project that uses se (fancy-chat's docs, memory, settings). The owner's
  `SE_CODEX=off` and re-filing fancy-chat's 34 old plans are separate, asked-for actions.
- Deleting memory notes automatically; flagging `[[links]]` that have no note yet.
- An `se drift` verb; semantic doc checks beyond the reviewer's.
- Trimming the 12 skill descriptions (~3.1 KB, also loaded at start, under Claude Code's own
  cap) — a follow-up if wanted.
- A release or version bump — done on its own release branch, as for 0.3.0 and 0.3.1.
  (Overridden by the owner, 2026-12-04: "make it ready for release with versions and tags";
  0.4.0 is released from this branch.)
- Adding the marketplace to the owner's claude.ai account, or starting a cloud session: owner
  actions. fancy-chat's own cloud-sessions branch is untouched.

## Risks

- **Moving plans at PR time** breaks anything that only looks in `docs/plan/<branch>.md`.
  Every reference is listed above; tests prove the board and the teardown gate read an
  archived plan.
- **Budgets noisy** for a project that wants a bigger CLAUDE.md: the board flags, never blocks.
- **Memory folder elsewhere** (`autoMemoryDirectory`, an unusual project-folder name): read the
  setting; print nothing when the folder is absent rather than guess.
- **A rule lost in the PRINCIPLES trim**: numbering kept; the reviewer checks each moved
  sentence has a home.
- **`SE_CODEX` not reaching commands** the Bash tool runs: verified live in step 5 before
  documenting it.
- **Reaching the owner's machine**: nothing changes there until a release and a plugin update;
  fancy-chat keeps 0.3.0's behaviour until then.
- **Cloud proof needs the owner.** CI proves Linux; only a real cloud session proves the
  account route installs it and the hooks fire. The account route reads the repo's default
  branch, so that check comes after merge. Unknown until then: whether account-synced plugins
  also load in local sessions beside the local install (a doubled `se`); the owner checks
  `/plugin` once.
- **Linux may expose more than `stat`.** Unknown size; each fix is small and in the code. If
  it grows past a few lines, stop and tell the owner before wave 1.

## Steps

Wave 0 (first, alone — it touches `bin/se`, which waves 1 and 2 also touch):
0. Cloud readiness (item 8) → verify: `claude plugin validate . --strict` exits 0; nudge test
   red then green for `CLAUDE_CODE_REMOTE=true`; the full suite passes on Linux — in an
   `ubuntu:24.04` container (`docker run --rm -v "$PWD":/w -w /w ubuntu:24.04 bash -c
   'apt-get update -qq && apt-get install -y -qq git python3 >/dev/null && bash tests/run.sh'`;
   ask the owner to start Docker Desktop if it is not running), seen failing on the `stat`
   line first; the CI matrix names both OSes. The CI run itself happens when the owner allows
   a push.

Wave 1 (parallel — disjoint files):
1. `se context` verb, its board line and anomalies → verify: fixture tests seen red, then
   green; run read-only on fancy-chat: its main flags CLAUDE.md (1,503 lines), the PR #60
   branch flags 256 lines (still over Claude Code's 200), memory index 129/200 lines,
   16/25 KB, no broken lines.
2. PRINCIPLES trim + size budgets in the manifest test → verify: budget test red on today's
   files, green after; table of moved sentence → home.
3. `setup` template test, shim, slim step; `retro` routing → verify: template fails on
   fancy-chat main's CLAUDE.md and passes on the PR #60 branch once its root is under 200
   lines (or with the number set to its own budget); manifest test green.
4. Docs-drift item in `staff-reviewer` and `review`; `se context` call when the diff touches
   instructions → verify: reviewer on a fixture branch that deletes a file the README names
   reports README:line.

Wave 2:
5. `bin/se`: `SE_CODEX`, archived-plan lookup, the "finished plans not filed" count,
   teardown memory listing → verify: tests for off / ask / unknown (no codex CLI needed for
   off), board + teardown gate on an archived plan, the count on a fixture with a merged
   branch, a deleted branch and an open-checklist plan, teardown listing with a fake HOME; one live check that `env` from a project
   settings file reaches `se codex` in a session.
6. Skill and README wording for plan filing, memory follow-up and SE_CODEX (`pr`, `worktree`,
   `check-sins`, `status`, `builder`, README) → verify: grep finds no instruction that only
   looks in `docs/plan/<branch>.md`; manifest test green.

Wave 3:
7. `docs/decisions.md` entry (written at approval, finalised here), CHANGELOG Unreleased,
   full suite `bash tests/run.sh`, whole-branch Claude review → verify: suite count ≥ baseline
   plus new tests, 0 failures; review findings fixed or put to the owner.

## TODO

Baseline (2026-12-04, `bash tests/run.sh` at 95a17d2): pass=291 fail=0.

Wave 0
- [x] 0. Cloud readiness: Linux CI matrix, `mtime_epoch` GNU-first, nudge silent when
      `CLAUDE_CODE_REMOTE=true`, `${CLAUDE_PLUGIN_ROOT}` manifest assertion, `plugin validate
      --strict`, README "Cloud sessions"
      → verify: validate exits 0; nudge test red then green; suite green in `ubuntu:24.04`
      (seen failing on `stat` first); CI matrix names both OSes
      — Linux proof, 2026-12-04: a real Claude cloud session (Linux, GNU bash 5.2.21, node
        22) ran the suite at `0dd6c65`: 455/0 with `CLAUDE_CODE_REMOTE` cleared. The 14 short
        of macOS are the pty picker checks, which skipped because their probe used BSD
        `script` syntax that util-linux rejects. They now use `-c` where it exists, against
        this item's own rule ("never by skipping it on Linux"), and `run.sh` shows skips. With
        the flag inherited it was 42 red, so the tests now clear it, plus `SE_CODEX` and
        `GIT_AUTHOR_*`/`GIT_COMMITTER_*`, all of which the README tells the owner to set. The
        CI run on the PR is the first Linux run of those 14.
      — done: `stat` GNU-first + session-age test; nudge quiet in cloud (red on the old
        script, green on the new); manifest check 10 (plugin paths via
        `${CLAUDE_PLUGIN_ROOT}`, fixture reports exactly 3); CI matrix. macOS 303/0.
      — found: `validate --strict` fails only on "claude.ai refuses a plugin with files in its
        bin/ folder" — the account route this item relies on. A symlink left in bin/ is
        refused too (tried on a scratch copy).
      — owner, 2026-12-04, "keep both": `bin/se` → `scripts/se`; new SessionStart hook
        `se-on-path.sh` adds `scripts/` to the session PATH via `CLAUDE_ENV_FILE` (test red,
        then 8/8 green, incl. bash 3.2 and sh, a quoted plugin root, re-runs); manifest check
        11 (no bin/); skills, nudge, README follow. validate --strict exits 0.
      — owner: "test both paths" — live headless sessions with only this plugin and no `se`
        otherwise on PATH (the runner refuses if one is): plain `se` resolves to
        `scripts/se`, and `/se:status` with the hook removed prints the board through the
        skill's full path ("command not found: se" first) — both local and with
        `CLAUDE_CODE_REMOTE=true`. First attempt was invalid: the inherited PATH still held
        the installed se 0.3.0's bin/, so the fallback never ran; the runner now strips it.
      — owner: skip the local Docker run; the Ubuntu CI job proves Linux once a push is allowed.
      — README "Cloud sessions" section, the relink note, layout. macOS suite 316/0.

Wave 1 (parallel)
Owner, 2026-12-04, after Wave 0: "Fix everything and then notify me" — the wave gates are
waived for the rest of this plan; nothing committed or pushed. Builders' model not picked, so
the main session builds instead of dispatching builders.

- [x] 1. `se context` verb, board line, anomalies
      → verify: fixture tests red then green; read-only run on fancy-chat matches the numbers
      — 19 new assertions red, then green (test-se.sh 170/0). fancy-chat main: CLAUDE.md
        1,503 lines (exit 1); PR #60 branch (`worktree-context-diet`): 256 lines; memory index
        133/200 lines, 16.8/25 KB (grown from the plan's 129/16), no broken lines.
      — autoMemoryDirectory: read from local, then user settings. The binary's code path
        can include project settings, but its own setting description says they are
        "Ignored if set in projectSettings … for security"; an automated security review
        then flagged teardown splicing that path into a `sed` program (GNU sed's `e` flag
        runs commands). Fixed both: project settings ignored, paths printed as data; tests
        for each (the `|` one red against the old line, green now).
- [x] 2. PRINCIPLES trim + size budgets in the manifest test
      → verify: budget test red, then green; moved-sentence → home table
      — PRINCIPLES.md 7,288 → 6,244 bytes; digest 1,606 → 1,521. **Short of the plan's 5.0 /
        1.3 KB targets**: the named procedure measured ~1.3 KB, not 2.3; reaching 5.0 would
        mean cutting rules, which the 2026-09-21 decision forbids. Budgets set at 6,400 /
        1,550 (red on the old files, green now), plus the 10,000-character cap and §1–§10.
      — moved sentence → home: §4 TODO checklist in `docs/plan/<branch>.md` → `plan` skill
        ("End the plan file with a `## TODO` checklist"); §4 parallel Sonnet builders, wave
        by wave → `plan` skill ("Execute with parallel builders"); §5 "approved deviation
        … `se debt` lists the ledger" → kept as one line in §5, `se debt` in README; §8 layout
        details (what each folder holds, decision log order) → `setup` skill "What each piece
        is for"; §8 `.claude/worktrees/<name>`, EnterWorktree / `claude --worktree`,
        baseline at creation → `worktree` skill; digest's scratchpad-guard mechanics → the
        guard's own refusal message. §8 gained the area-notes line (item 3).
- [x] 3. `setup` template test, shim, slim step; `retro` routing
      → verify: template fails on fancy-chat main, passes on PR #60 branch; manifest test green
      — template fails on fancy-chat main (1,503 lines) and on PR #60 only for 256 > 200;
        10/10 there with the budget set to 300. Found and fixed: the link reader did not
        know `[x](<path>)`. `tests/test-context-budget-template.sh` proves each of the 7
        failure messages on fixtures (8/8); CI installs Node 22 for it.
- [x] 4. Docs-drift item in `staff-reviewer` and `review`; `se context` on instruction diffs
      → verify: reviewer on a fixture branch reports README:line
      — headless session with only this branch's plugin delegated to `se:staff-reviewer`
        on a branch deleting `docs/setup.md` and renaming `tools/deploy.sh`: reported
        README.md:3 and README.md:5, and checked `make test` still exists.

Wave 2
- [x] 5. `bin/se`: `SE_CODEX`, archived-plan lookup, "finished plans not filed", teardown
      memory listing
      → verify: off/ask/unknown tests; board + gate on archived plan; count fixture; fake-HOME
      teardown listing; live check that settings `env` reaches `se codex`
      — 19 new assertions red, then green (test-se.sh 196/0). Added a read-only `se plans`
        verb (file / ask lines) so the `pr` step reads a list instead of parsing the board;
        `memory_dir` is now one function for `se context` and teardown. A plan whose branch
        still has a worktree is skipped (the per-worktree lines cover it). Live: a fixture's
        `.claude/settings.json` `{"env":{"SE_CODEX":"off"}}` → `se codex` in a headless
        session printed `codex: off (SE_CODEX=off)`, rc=1.
- [x] 6. Skill + README wording (`pr`, `worktree`, `check-sins`, `status`, `builder`, README)
      → verify: no instruction only looks in `docs/plan/<branch>.md`; manifest test green
      — `pr` files plans in its last commit at the existing open-PR gate; `worktree` teardown
        step 5 updates memory notes; archive fallback in `check-sins`, `review`,
        `staff-reviewer`, `status`; `builder` unchanged (it never looks a plan up). Every
        remaining `docs/plan/<branch>.md` mention creates a plan or names the archive beside
        it. Suite 385/0.

Wave 3
- [x] 7. decisions entry finalised, CHANGELOG Unreleased, full suite, whole-branch Claude review
      → verify: count ≥ 291 + new tests, 0 failures; findings fixed or put to the owner
      — Suite 389/0 (baseline 291). Claude staff-reviewer found 3 should-fix + 2 consider;
        all fixed, each with a test that is red against the old code:
        `plan_backlog` flattened branch names per plan × branch in subshells (`se plans`
        on fancy-chat 5.8 s → 0.4 s, same 27 lines); teardown matched a bare worktree
        name inside other words (now whole words, and the worktree by `worktrees/<name>`);
        the template counted `@alice` as an import (now only `@` targets that are files);
        README layout line gained `context · plans`; the template's Node skip fails in CI.
        Put to the owner: the PRINCIPLES 5.0 / 1.3 KB targets were not met (6.1 / 1.5 KB,
        budgets set there) — needs their OK. Not ticked elsewhere: item 0 waits on CI.

Wave 4 — handoff (approach §9; owner: "Build the handoff work here only")
- [x] 8. Spike: `claude --cloud` without a terminal; the attribution keys
      → verify: answers written into §9
      — `--cloud` needs an interactive terminal (exit 1), so se prints the command; keys are
        `attribution.commit` / `.pr` / `.sessionUrl`. Worktree + se-in-cloud left to item 12.
- [x] 9. `se handoff`, `se pickup`, board line — test-first
      → verify: red then green for every refusal, the push, fast-forward, ahead, diverged,
        cloud mode, the attribution warning, the board line appearing and clearing
      — 58 assertions, red (unknown verb) then green; test-se.sh 257/0. Untracked files are
        listed one by one (`--untracked-files=all`). The phone route names owner/repo for a
        GitHub origin. The cloud prompt also forbids AI attribution, for a cloud with no se.
- [x] 10. `/se:handoff` skill; `worktree` refuses in a cloud session; `status` offers pickup;
      `setup` writes the attribution switches; this repo's `.claude/settings.json`
      → verify: manifest test green (new skill included); a headless cloud-like run
        (`CLAUDE_CODE_REMOTE=true`) of the worktree skill refuses
      — Headless run: refused, said why, no worktree or branch created. Found on the way: the
        owner's global ~/.gitignore has `/.claude`, and git cannot re-include files under an
        ignored directory, so setup's `.claude/*` + `!.claude/rules/` lines committed
        nothing on such a machine (probe: no files visible). Setup now leads with
        `!/.claude/`; this repo's .gitignore does the same for its settings file.
- [x] 11. README "Leaving your desk", decisions, CHANGELOG, full suite, Claude review
      → verify: suite green; findings fixed or put to the owner
      — Suite 469/0; `claude plugin validate . --strict` passes. Claude staff-reviewer: 1
        blocker, 3 should-fix, 2 consider. Fixed, each with a test red against the old
        code:
        - the attribution check read the file on disk, not HEAD's (an ignored copy
          silenced it);
        - pickup could overwrite an ignored local file (`--no-overwrite-ignore`);
        - the direction was matched anywhere in the heading (now the word after the arrow);
        - every push failure blamed the cloud, and fetch errors were dropped;
        - pushes use a full refspec;
        - detached-HEAD and failed-fetch tests added.
        Put to the owner: this branch commits `.claude/settings.json`, which will replace
        their ignored, uncommitted one in the main checkout (3 allow rules) on the first
        pull after merge.
- [ ] 12. Live round trip with the owner (after merge + marketplace): hand off, cloud ticks
      an item and pushes, `se pickup` here
      → verify: item ticked locally, note reads `→ local`, no `Claude-Session:` trailer
      — First round trip done before the merge, owner present (the cloud had no se plugin):
        `se handoff` pushed `0dd6c65` with no attribution warning; the owner started the
        cloud; it followed the note, pushed `0676219`; `se pickup` fast-forwarded and printed
        the cloud's note. No trailer. Found and fixed:
        - tests inherited `CLAUDE_CODE_REMOTE`;
        - the 14-count gap was hidden skips;
        - the cloud checkout had no `origin` (it added one itself);
        - the commit's author was `Claude <noreply@anthropic.com>`. Owner: set
          `GIT_AUTHOR_*` / `GIT_COMMITTER_*` on claude.ai, and `se` warns on both sides.
          `0676219` stays as it is.

        Still open: the same trip with se installed from claude.ai after merge.

## Handoffs

### Handoff → cloud, 2026-12-04
**Done:** items 1–11 built and committed (`ce66dc6`); the local suite is 469/0 on macOS. This
handoff is a first live round trip before the merge: the cloud has no se plugin yet (claude.ai
still serves `main`, which has `bin/`), but this repo's own `scripts/se` is on disk.

**Next (for the cloud session):** change no code. On this Ubuntu machine:
1. Run `bash tests/run.sh` and record every file's PASS/FAIL line and the total. If anything
   fails, record the failing test names and their first error lines; do not fix them.
2. Record the output of `echo "$CLAUDE_CODE_REMOTE"`, `uname -sr`, `bash --version | head -1`,
   `node --version`, `command -v se || echo none`, `bash scripts/se help | head -2`, and
   whether any `/se:` skills are available in this session.
3. Write the `### Handoff → local, <date>` note under this one with those results (Done, Next,
   Open questions, Only in this conversation), commit it alone, and push this branch.

**Open questions:** none for the cloud. The owner decides the PRINCIPLES size budget and the
main checkout's settings file (see item 11).

**Only in this conversation:** the owner forbids AI attribution in commits and PRs: no
`Co-Authored-By`, no `Claude-Session:` trailer. This repo's `.claude/settings.json` switches the
trailer off, and the commit you make is the test of that. Do not open a PR, merge, or touch
`main`; stay on `worktree-context-hygiene`.

### Handoff → local, 2026-12-04
**Done:** no code changed. On the cloud's Ubuntu machine, at `0dd6c65`:
- `bash tests/run.sh` as the session runs it: **413 pass, 42 fail** (rc 1).
  - PASS: context-budget-template 9/0, git-guard 21/0, manifest 107/0, scratchpad-guard
    33/0, se-on-path 8/0.
  - FAIL: se-path-nudge 12/5, se 223/37.
  - Nudge failures: "fresh HOME: prints ln -s (got: )", "fresh HOME: links the plugin root's
    scripts/se", "plugin-only se on PATH still nudges", "read-only HOME: still prints the
    nudge", "~/.local/bin on PATH: printed target is ~/.local/bin".
  - test-se.sh failures: every `se handoff` / `se pickup` case that expects local mode, e.g.
    "handoff: asks for today's note (missing: ### Handoff → cloud, 2026-12-04)", "handoff:
    succeeds once everything is in place (expected exit 0, got 1)", "pickup: fast-forwards to
    the cloud's work (expected exit 0, got 1)", "board: the cloud line clears once the note
    points back (unexpectedly present: handed to the cloud)", "handoff (cloud): refuses until
    the note points back (expected exit 1, got 0)".
- Cause: the cloud sets `CLAUDE_CODE_REMOTE=true` and the tests inherit it, so the nudge goes
  quiet and handoff/pickup take the cloud branch. The same suite with
  `env -u CLAUDE_CODE_REMOTE bash tests/run.sh`: **455 pass, 0 fail**, every file PASS
  (se-path-nudge 17/0, se 260/0). Linux itself breaks nothing.
- Environment: `CLAUDE_CODE_REMOTE=true`; `Linux 6.18.44-fc-v1252`; `GNU bash, version
  5.2.21(1)-release (x86_64-pc-linux-gnu)`; node `v22.23.5`; `command -v se` → `none`;
  `bash scripts/se help | head -2` → "se — deterministic status board for
  worktree-per-feature development." / "Part of the staff-engineer (se) Claude Code plugin.
  No LLM involved:". No `/se:` skills in this session (plugin not installed here, as expected
  before merge).
- The cloud checkout had no `origin` remote; the session added
  `https://github.com/UD-UD/staff-engineer-plugin` and fetched this branch by hand.
- This commit is the attribution test: the cloud's harness also told the session not to add
  attribution lines, so check it on pickup with `git log -1 --format=%B`.

**Next (local):**
1. `se pickup`; confirm this commit has no `Co-Authored-By` or `Claude-Session:` line.
2. Decide the test fix: each test that depends on local mode should clear
   `CLAUDE_CODE_REMOTE` itself (e.g. `unset CLAUDE_CODE_REMOTE` at the top of
   `tests/test-se.sh` and `tests/test-se-path-nudge.sh`, or in `tests/run.sh`), so the suite
   is green inside a cloud session too. Test-first: today's 42 failures are the red.
3. Items 0 and 12 stay open (CI run; live round trip after merge).

**Open questions:**
- Local count was 469 on macOS; here it is 455 with the variable cleared. No skips are
  printed and no test checks the OS, so the 14 are unexplained — compare per-file counts on
  macOS.
- The push may be refused: when this session attached the repo, the service said pushes would
  be refused (Claude GitHub App access). If this note is not on `origin`, the cloud session's
  push failed — see the session.

**Only in this conversation:** nothing beyond the above.
