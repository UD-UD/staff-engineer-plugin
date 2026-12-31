# Consult an outside reviewer: Amp by default, Codex on request

## In plain words

When Amp is set up on your machine, se asks Amp to review your code instead of
Claude reviewing its own family's work. Amp looks at a throwaway copy of the
change, never at your real files, and cannot edit anything there. Codex is no
longer offered by itself; it runs only when you ask for it by name. Without
Amp, reviews work as they do today. We will know it works when a real review
of this very branch comes back from Amp with your files untouched.

## Problem

The owner, 2026-12-31: "I want to have the reviewer run on amp", "Amp reviewer
uses amp's oracle", then "Remove se codex, replace it se peer, peer will call
amp and codex, by default amp, and if I say codex then codex", then, told that
an agent named `peer` already exists, "name it something else". The name
agreed is **consult**.

Today the first review of a change is done by the Claude `staff-reviewer`
agent, the same model family that built the change. Codex is offered as a
second opinion in four skills (review, pr, plan, debug) and reads the live
folder, git-ignored files included.

Done means: with Amp installed and logged in, the review skill's first review
comes from Amp working in a throwaway copy; a second opinion on a plan and a
diagnosis in debugging are offered from Amp; Codex runs only when the owner
names it; `se codex` is gone and `se consult` stands in its place; with no
Amp, nothing changes for the user.

## What the trial showed (2026-12-31, Amp CLI build of that day)

- `amp -x` with "ask the oracle" in the prompt sent the change to a reviewing
  helper through its `Task` tool and reported both planted defects with file
  and line: 33 seconds, exit 0, the toy repository untouched.
- `--stream-json` ends with one record of type `result` holding `result` (the
  final text), `is_error` and `subtype`. Other records name the model.
- A plugin file in the copy's own `.amp/plugins/` loaded by itself
  (`amp plugins list` showed it active with `tool.call`). Its hook rejected
  `create_file`: "Tool rejected by plugin: …". Nothing in the owner's Amp
  settings was changed.
- With the server unreachable, `amp -x` exited 1 with a message on stderr.
- Amp attaches the open editor file to every message unless `--no-ide` is
  passed. It runs tools without asking. This build has no `review` command.
- Amp's docs: plugin hooks also fire for tool calls made by a `Task` helper;
  the `Task` call itself cannot be hooked.

## What Wave 0 showed (2026-12-31, one real Amp run, one real Codex run)

- **Login check.** `amp usage` answers in under a second: exit 0 when logged
  in; exit 1 with "Invalid or missing API key. Run 'amp login'" on a refused
  key; exit 1 with "Cannot reach Amp servers" when offline. With nothing
  saved, `amp account list` prints "No saved accounts." without using the
  network. So `se consult` can tell "not logged in" from "cannot reach Amp".
  `amp usage` prints account details: its output is never shown.
- **The hook covers the helper.** Asked to act as the oracle, Amp's `Task`
  helper tried four things: `create_file`, `touch` and `python3` were each
  rejected by the plugin, `git diff` went through, and the copy was unchanged
  (34 seconds, exit 0). The hook saw every one of them, with `event.tool` and
  `event.input.command`.
- **Codex reviews a copy.** `codex exec review -c sandbox_mode='"read-only"'
  --base base -o <file>` accepted the tag as the base, found the planted
  defect and exited 0 (22 seconds).
- **Paths.** Codex cites files by the copy's full temporary path. The runner
  takes the copy's path (both spellings, `/var/…` and `/private/var/…`) out of
  the answer, so findings name the project's own paths.

## Owner's decisions this plan starts from

- Only when Amp is installed and logged in; otherwise the Claude reviewer.
- Amp works on a throwaway copy of the commit.
- By default no model or mode is passed to Amp, and which model ran is neither
  looked up nor reported. A model is passed only when the owner names one.
- Amp reviews by default, with a notice line and no question each time.
- Codex stays as a second engine, used only when the owner says so.
- The existing `peer` agent and its ruling on removed guard tests stay as
  they are.

## Assumptions

- "Ask the oracle" keeps reaching Amp's reviewing helper in `amp -x`. If it
  stops, the review still comes from Amp's main agent; the report's last line
  says whether the oracle was consulted.
- A logged-in Amp answers `amp usage` with exit 0 (seen); what a logged-out
  one answers is checked in step 1.
- Cloud sessions have no Amp, so they keep the Claude reviewer.

## Approach

### 1. `se consult` replaces `se codex`

Zero model calls, like every `se` verb. One line per engine:
`amp: ready (<version>)`, `amp: not installed`, `amp: installed but not logged
in — run amp login`, `amp: installed but not answering` (offline, or no answer
within ten seconds), and the same four for `codex`, so a stuck Codex never holds
up a review that only needs Amp. `se consult` exits 0 when Amp, the default, is
ready; `se consult codex` exits 0 when Codex is ready.
`SE_CONSULT=off` prints `consult: off (SE_CONSULT=off)` and exits 1 without
looking. An existing `SE_CODEX=off` still keeps Codex off, so nobody who
turned Codex off is surprised. `se codex` is removed.

### 2. `scripts/consult`, the runner

Its own script, so `se` itself still makes no model calls. bash 3.2 plus
python3's standard library.

```
consult review   [--base <ref>] [--head <ref> | --uncommitted] [--asked "<one line>"]
consult plan     <snapshot file>
consult diagnose <input file>
common: [--with amp|codex] [--model <name>] [-o <answer file>]
```

It works on the repository it is run in.

1. Refuses, exit 1, when the chosen engine is not ready (asks `se consult`).
2. Builds the copy in a new folder outside the repository: a fresh git
   repository with neutral author details and no remote, on a branch named as
   the real one (the reviewer finds the plan by branch name).
   - `review`: two commits, tagged `consult-base` and `consult-change`: the
     merge base with the base branch and the head, or for `--uncommitted` HEAD
     and the working tree. The base branch is the one on origin when there is
     one, as `se` already works it out. No difference is a failure with a
     reason, never a review. When commits are reviewed and uncommitted edits
     exist, one line says they are left out.
   - `plan`: one commit of HEAD. `diagnose`: one commit of the working tree,
     so the failing code is there. Both get the given file as
     `CONSULT-INPUT.md`.
   - The working tree means staged, unstaged, deleted and untracked files that
     are not ignored, without untracked files under `scratchpad/`.
   - Never copied, from either commit: `.se/`, `.amp/`, every `*.cases.md`
     under a `docs/plan/`, git-ignored files, and links that point outside the
     repository. Tracked files are copied even when an ignore rule matches.
   - The real index and working tree are not touched, and nothing in the copy
     or in the engine's environment names the real folder.
3. Amp: places the read-only plugin in the copy's `.amp/plugins/` (kept out of
   its git status), checks with `amp plugins list` that it is active, then
   runs `amp -x --stream-json --visibility private --no-ide --no-notifications`
   in the copy with the prompt on stdin. No `--mode`, no `--model` unless
   `--model` was given.
   Codex: the commands the skills use today (`codex exec review … --base
   consult-base`, `codex exec -s read-only …`), run in the copy.
4. Time limit `SE_CONSULT_WAIT`, 900 seconds by default and for any value that
   is not a whole number above zero; at the limit the engine and everything it
   started is stopped, by force if it ignores the request.
5. The answer is the final `result` text only, with the copy's own path taken
   out so that findings cite the project's paths. The raw stream is never kept
   or printed, since it names the model.
6. Afterwards the copy must be as it was just before the run (same head, same
   status). If not, the run fails: a review of altered code is not a review.
7. The copy is deleted on every way out, signals included, also while it is
   still being built.
8. Exit 0: the answer's path is printed. Without `-o` it is a new file each
   time, `scratchpad/consult-<kind>-<date and time>.md`, so two runs never
   share one. Exit 1: `consult: failed: <reason>` on stderr and no answer file
   (an old `-o` file is removed first). A reason never repeats raw engine
   output that could name a model or an account. Exit 2: wrong usage.

The review prompt is the body of `agents/staff-reviewer.md` without its
frontmatter, so there is one source for what a review looks for, plus the
scope (`git diff consult-base consult-change -- . ':(exclude)*.cases.md'`),
the one line of what was asked for when given, "ask the oracle to review the
change and use its answer" for Amp, and that the review is read-only. Nothing
from the knowledge store, the case lists, the session's reasoning or an
earlier review is ever put in.

### 3. The read-only plugin

`scripts/consult-read-only.js`, placed only in the copy. It rejects
`edit_file` and `create_file`. It lets a `shell_command` through only when
every piece of it (split on `;`, `&`, `&&`, `||`, `|` and line ends, minding
quotes) starts with a word on a short read-only list (`git` with reading verbs
such as diff, show, log, status, grep, blame, ls-files, `branch
--show-current`; `ls`, `cat`, `head`, `tail`, `wc`, `grep`, `rg`, `sed -n` with
a print-only script, `sort`, `uniq` with one file, `cut`, `nl`, `find`), carries
no option that writes or runs something (`--output`, `-c`, `-C`, `--ext-diff`,
`-O`, `sort -o`, `sed -i`, `rg --pre`, `find -exec` and the like), and has no
unquoted `>`, `<(`, no `$` and no backtick outside single quotes. A path that
leaves the copy (absolute elsewhere, `~`, `..`) is rejected, in a command, in
its working folder and in a reading tool. Anything it does not recognise, and
any error inside the plugin, is a rejection with a message naming what is
allowed. Web lookups pass; any other local tool it does not know is rejected.
So Amp cannot run tests or the project's code.

### 4. The skills

- **review**: "Fresh eyes" consults Amp first when `se consult` exits 0, also
  for code this session did not write. One notice line says Amp works in a
  private copy of the repository's tracked files, and that what it reads goes
  to Amp's servers as a private thread.
  The runner runs in the background; each finding in its answer must pass
  "Verification before reporting" against the reviewed commit, and what does
  not is dropped with a count. "Not Amp this time" is honoured. When Codex is
  named and not ready, the user is told so and nobody else is put in its
  place silently. On failure: `Consult failed: <reason>`, then the
  `staff-reviewer` agent. Not ready: the `staff-reviewer` agent, as today. A
  scope the runner cannot build (a pull request by number) goes to the
  `staff-reviewer` agent with one line saying why. The "Codex second opinion"
  section shrinks to "With Codex, on request": only when the user names Codex,
  `consult review --with codex`, findings tagged `[codex]` as an addendum.
- **pr**: step 1 as now, through `review`. Step 3 offers the sin check alone.
- **plan**: the sin check offer gains "+ consult Amp for a second opinion (Amp
  gets the plan and a copy of the repository's tracked files)" when
  `se consult` exits 0; `consult plan <snapshot>`; its points join the sins'
  act / accept / reject round tagged `[amp]`. Codex only by name.
- **debug**: the diagnosis offer becomes "Consult Amp for a diagnosis?";
  `consult diagnose <redacted input>`. Codex only by name.
- **check-sins**: takes a consult result path where it took a Codex one.

### 5. Decision record

A new entry replaces 2026-10-06 "Optional Codex second opinion via the CLI"
(which gets its `**Replaced by:**` line) and says it overturns one sentence of
2026-12-04, "Claude reviewers always run".

## Alternatives

- **Skill wording only, no runner**: the session would build the copy and
  call Amp by hand each time. Mechanical work, easy to get wrong once, and
  the one mistake is Amp running in the live folder.
- **Amp wrapped in a Claude agent**: puts Claude between the owner and the
  reviewer again, and lets it filter the findings.
- **Amp in the live folder with only a prompt saying "read-only"**: Amp runs
  tools without asking; rejected by the owner's "throwaway copies".
- **Name `peer`**: taken by the 0.7.0 agent; the owner said to use another.

## Files

| File | New or changed | Why |
|---|---|---|
| `scripts/consult` | new | the runner: copy, engine, time limit, answer |
| `scripts/consult-read-only.js` | new | the plugin that keeps Amp from editing or running code |
| `scripts/se` | changed | `consult` verb in place of `codex`; help text |
| `skills/review/SKILL.md` | changed | Amp first, Codex by name only |
| `skills/pr/SKILL.md` | changed | the Codex half of step 3 goes |
| `skills/plan/SKILL.md` | changed | second opinion from Amp |
| `skills/debug/SKILL.md` | changed | diagnosis from Amp |
| `skills/check-sins/SKILL.md` | changed | consult result in place of Codex result |
| `agents/staff-reviewer.md` | changed only if needed | stays the one source of the review instructions |
| `tests/test-consult.sh` | new | the runner, with stand-in `amp` and `codex` |
| `tests/test-consult-plugin.sh` | new | the plugin's rules, under node when present |
| `tests/test-consult-review.sh` | new | what the review and pull request skills now say |
| `tests/test-consult-offers.sh` | new | what the plan, debug and sin-check skills now say |
| `tests/test-consult-docs.sh` | new | what the README, limits page and decision log now say |
| `tests/test-se.sh` | changed | the `se codex` checks become `se consult` checks |
| `README.md`, `docs/status-and-limitations.md`, `CHANGELOG.md` | changed | say what is true now |
| `docs/decisions/2026-12-31-consult-an-outside-reviewer-amp-by-default.md` | new | the decision and what it replaces |
| `docs/decisions/2026-10-06-optional-codex-second-opinion-via-the-cli-detected.md` | changed | one `**Replaced by:**` line |

## Test plan

- With Amp ready, a review comes back from Amp and names real problems in the change.
  - End to end, once, for real (step 9); everywhere else a stand-in `amp` first on PATH that records its arguments, folder and prompt and prints a canned stream. A test file stops when the stand-in is not first on PATH.
- Amp never sees the real folder, the knowledge store, the case lists or ignored files.
  - Integration: the stand-in lists its folder; fixtures hold a `.se/`, a `.cases.md`, an ignored `.env`, an untracked file, a remote.
- Amp cannot change files or run the project's code in its copy.
  - Unit, under node: the plugin's decision for each tool and for a table of shell commands. Integration: a stand-in that edits its copy makes the run fail.
- Nobody learns which model ran unless the owner named one.
  - Integration: no `--mode` or `--model` in the stand-in's arguments; a canned stream with a model name never reaches the answer file or the output.
- When Amp fails or takes too long, the user is told and Claude reviews instead.
  - Integration: non-zero exit, error result, no result record, the time limit, not logged in; each gives exit 1, a reason, no answer file, the copy deleted, no process left.
- Without Amp, and in cloud sessions, a review works as it does today.
  - Skill wording checks; `se consult` with no `amp` on PATH.
- Codex runs only when asked for by name.
  - Skill wording checks; `consult --with codex` with a stand-in `codex`.
- The owner's real files are the same before and after every run.
  - Integration: status and head of the fixture repository compared.

## Non-goals

- The `inquisitor` (sin check) and the `peer` agent stay on Claude.
- No change to how findings are ranked, reported or put on a page.
- No Amp in the builders, and no use of Amp's other features.
- No version bump; a release is its own step on the owner's word.
- Submodules are not copied.

## Risks

- **Amp's interface is young.** A changed output shape or wording makes the
  runner fail loudly, and the Claude reviewer runs. It never reports "no
  findings" for a failed run.
- **The plugin not loading would leave Amp unrestricted.** The runner checks
  it is active before the run and refuses otherwise.
- **The shell list is a filter, not a sandbox.** It is fail-closed, and the
  copy has no remote and none of the ignored files, but it runs with the
  owner's account on the owner's Mac.
- **Every consult leaves a private thread** in the owner's Amp account
  holding what Amp read, and uses Amp credits.
- **Codex is given less than before** (no ignored files in its copy). Its
  sandbox stops writes, not reads, so it can still open files outside the copy;
  the user is told so before each run.
- **`se codex` disappears**: anything calling it breaks. The changelog says so.

## TODO

Wave 0: Try what is still unknown
- [x] 1. Find out, on a toy repository: what a logged-out Amp answers to the login check; whether the plugin's hook also stops the oracle helper's edits and a shell command off the list; whether Codex reviews `base` to `change` inside a copy. One real Amp run and one real Codex run → verify: the three answers are written into this plan. Done 2026-12-31: all three answered above; no blocker.

Wave 1 (parallel): The runner and the ready check
- [x] 2. `se consult` says which engines are ready, honours both off switches, and `se codex` is gone → verify: new checks fail first, then pass; no other `se` check changes
- [x] 3. The runner builds the copy, runs the chosen engine inside it under a time limit, keeps only the final answer, and fails loudly → verify: `tests/test-consult.sh` red first, then green
- [x] 4. The read-only plugin rejects edits and every shell command off the short list → verify: `tests/test-consult-plugin.sh` red first, then green

Wave 2 (parallel): The skills consult Amp
- [x] 5. The review and pull request skills consult Amp first, fall back to the Claude reviewer, and use Codex only by name → verify: wording checks red first, then green
- [x] 6. The plan, debug and sin-check skills offer Amp where they offered Codex → verify: wording checks red first, then green

Wave 3: Docs and the decision
- [x] 7. README, the limits page and the changelog say what is true now; the new decision entry replaces the Codex one → verify: `se decisions check` passes; no living doc names `se codex`

Wave 4: Real runs and the whole suite
- [x] 8. One real Amp review of this branch and one real Codex run, both through the runner → verify: exit code, time, and unchanged status and head recorded here for both, but not the findings, since reviewers read this file Done 2026-12-31 on this branch (21 files, about 3,500 lines added), both at the same time: Amp exit 0 in 594 seconds, Codex exit 0 in 113 seconds; head, status, index and every tracked file the same before and after; both copies deleted.
- [x] 9. Whole suite locally, `se cases`, `se decisions check` → verify: `bash tests/run.sh` with no failures. Done 2026-12-31 on a Mac: 32 test files, no failures, every case named in a test, decision log ok.

A release (version bump, tag) is its own step after the merge, on the owner's word.
