// Context budget: what every agent session loads before any work starts.
//
// The root CLAUDE.md is loaded in full at the start of EVERY session, so every
// line in it is paid for even by a session that only answers a question, and
// nothing pushes back as it grows (one se project's went from 18 KB to 122 KB).
// Area knowledge belongs in `.claude/rules/<area>.md`, which Claude Code loads
// only when a file matching its `paths:` list is read or edited. These tests
// keep both halves honest: the root stays small and imports nothing, every
// rule note really is on demand, and no living doc links to a path that moved.
//
// Shipped by the se plugin's `setup` skill. Plain node:test, no dependencies,
// Node >= 22.2 (fs.globSync). Run from anywhere inside the repo:
//   node --test path/to/context-budget.test.mjs
import assert from "node:assert/strict";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { test } from "node:test";

// Claude Code warns at startup when a CLAUDE.md passes 200 lines.
const ROOT_BUDGET_LINES = 200;

function repoRoot(start) {
  let dir = start;
  while (!fs.existsSync(path.join(dir, ".git"))) {
    const parent = path.dirname(dir);
    if (parent === dir) {
      throw new Error(`no .git found above ${start}`);
    }
    dir = parent;
  }
  return dir;
}

const REPO_ROOT = repoRoot(process.cwd());
const ROOT_INSTRUCTIONS = path.join(REPO_ROOT, "CLAUDE.md");
const RULES_DIR = path.join(REPO_ROOT, ".claude", "rules");

function markdownUnder(dir) {
  if (!fs.existsSync(dir)) {
    return [];
  }
  return fs
    .readdirSync(dir, { recursive: true, encoding: "utf8" })
    .filter((entry) => entry.endsWith(".md"))
    .map((entry) => path.join(dir, entry))
    .sort();
}

const ruleFiles = () => markdownUnder(RULES_DIR);

// The docs that describe the project as it is now. docs/plan/ and
// docs/decisions/ (or decisions.md) are history: they may name paths that no longer exist.
function livingDocs() {
  return [
    ...[ROOT_INSTRUCTIONS, path.join(REPO_ROOT, "README.md")].filter((f) =>
      fs.existsSync(f)
    ),
    ...ruleFiles(),
    ...markdownUnder(path.join(REPO_ROOT, "docs", "architecture")),
  ];
}

/**
 * The `paths:` list from a rule's frontmatter, or null when the note would not
 * be scoped. Deliberately strict instead of a YAML parser: the block must open
 * on the first line and hold ONLY a top-level `paths:` key followed by
 * double-quoted list items. Claude Code treats a malformed block, or a `paths`
 * key nested under another key, as no scoping at all — the note then loads in
 * every session — so any other shape is refused, not guessed at. Quoting is
 * required because an unquoted glob starting with `*` is a YAML alias.
 */
function pathsOf(markdown) {
  const frontmatter = /^---\n([\s\S]*?)\n---\n/.exec(markdown);
  if (!frontmatter) {
    return null;
  }
  const [key, ...items] = frontmatter[1].split("\n");
  if (key !== "paths:" || items.length === 0) {
    return null;
  }
  const entries = [];
  for (const line of items) {
    const item = /^ {2}- "([^"\\]+)"$/.exec(line);
    if (!item) {
      return null;
    }
    entries.push(item[1]);
  }
  return entries;
}

/**
 * True when the glob matches at least one real file. A glob naming a renamed
 * folder never fires, so its note silently stops loading. A folder alone does
 * not count: notes load on reading a FILE.
 */
function matchesAFile(glob, cwd = REPO_ROOT) {
  return fs
    .globSync(glob, { cwd, withFileTypes: true })
    .some((entry) => entry.isFile());
}

// A destination is either `<anything but angle brackets>` or a bare path that
// may hold balanced parentheses (`app/(auth)/page.ts`), and may be followed by
// a quoted title. Sticky, so it reads only at the `](` it is pointed at.
const INLINE_LINK =
  /\]\((?:<([^<>\n]*)>|((?:[^()\s]|\([^()\s]*\))+))(?:\s+(?:"[^"]*"|'[^']*'))?\)/y;

/**
 * The target of every inline link, in order; null for a `](` this cannot read,
 * so a link in an unknown shape fails loudly instead of passing unchecked.
 */
function linkTargetsOf(markdown) {
  const prose = markdown.replace(/```[\s\S]*?```/g, "");
  const targets = [];
  let at = prose.indexOf("](");
  while (at !== -1) {
    INLINE_LINK.lastIndex = at;
    const match = INLINE_LINK.exec(prose);
    targets.push(match ? (match[1] ?? match[2]) : null);
    at = prose.indexOf("](", at + 2);
  }
  return targets;
}

// Claude Code expands an `@path` in CLAUDE.md's prose into that file's full
// text at session start — but not inside code.
function importsOutsideCode(markdown) {
  const prose = markdown
    .replace(/```[\s\S]*?```/g, "")
    .replace(/`[^`\n]*`/g, "");
  return [...prose.matchAll(/(?:^|\s)@([^\s)]+)/g)].map((match) => match[1]);
}

// Only an `@path` naming a real file is an import: "ask @alice" or
// "@anthropic-ai/sdk" in prose loads nothing.
function importedFiles(markdown, fromDir) {
  return importsOutsideCode(markdown).filter((target) =>
    [target, target.replace(/[.,;:!?]+$/, "")].some((candidate) => {
      const file = candidate.startsWith("~/")
        ? path.join(os.homedir(), candidate.slice(2))
        : path.resolve(fromDir, candidate);
      return fs.statSync(file, { throwIfNoEntry: false })?.isFile() ?? false;
    })
  );
}

test("the root CLAUDE.md stays within Claude Code's line budget", () => {
  const lines = fs.readFileSync(ROOT_INSTRUCTIONS, "utf8").split("\n");
  const count = lines.at(-1) === "" ? lines.length - 1 : lines.length;
  assert.ok(
    count <= ROOT_BUDGET_LINES,
    `CLAUDE.md is ${count} lines, over ${ROOT_BUDGET_LINES}. It loads in full ` +
      "at the start of every session: move area sections into " +
      ".claude/rules/<area>.md with a paths: list"
  );
});

test("the root CLAUDE.md imports nothing, so its size is its whole cost", () => {
  assert.deepEqual(
    importedFiles(fs.readFileSync(ROOT_INSTRUCTIONS, "utf8"), REPO_ROOT),
    [],
    "CLAUDE.md @-imports a file, which loads it whole at every session start " +
      "and escapes the budget"
  );
});

test("every rule note loads only on demand, via a non-empty paths list", () => {
  for (const file of ruleFiles()) {
    const paths = pathsOf(fs.readFileSync(file, "utf8"));
    assert.ok(
      paths !== null && paths.length > 0,
      `${path.relative(REPO_ROOT, file)} has no \`paths:\` list in the one ` +
        'shape this test trusts (a first-line --- block holding only `paths:` ' +
        'and `  - "glob"` items), so Claude Code may load it in every session'
    );
  }
});

test("every rule note's paths point at files that exist", () => {
  for (const file of ruleFiles()) {
    for (const glob of pathsOf(fs.readFileSync(file, "utf8")) ?? []) {
      assert.ok(
        matchesAFile(glob),
        `${path.relative(REPO_ROOT, file)}: \`${glob}\` matches no file, so ` +
          "the note never loads"
      );
    }
  }
});

test("the root CLAUDE.md names every rule note, and imports none", () => {
  const root = fs.readFileSync(ROOT_INSTRUCTIONS, "utf8");
  for (const file of ruleFiles()) {
    const relative = path.relative(REPO_ROOT, file);
    assert.ok(
      root.includes(relative),
      `CLAUDE.md does not list ${relative}, so an agent working by search ` +
        "alone never learns it exists"
    );
  }
});

// Text moved into `.claude/rules/` keeps links written for the repo root, so
// `./lib/db.ts` then points under `.claude/rules/`. Same for a file renamed
// while the README still names it.
test("every relative link in the living docs resolves", () => {
  for (const file of livingDocs()) {
    for (const target of linkTargetsOf(fs.readFileSync(file, "utf8"))) {
      assert.ok(
        target !== null,
        `${path.relative(REPO_ROOT, file)} has a link this test cannot read; ` +
          "write it as [text](path) or teach linkTargetsOf its shape"
      );
      if (!/^(?:[a-z][a-z0-9+.-]*:|#)/i.test(target)) {
        const resolved = path.resolve(path.dirname(file), target.split("#")[0]);
        assert.ok(
          fs.existsSync(resolved),
          `${path.relative(REPO_ROOT, file)} links to ${target}, which does ` +
            "not exist from that file's folder"
        );
      }
    }
  }
});

// The readers above must be able to fail, or every check built on them passes
// for the wrong reason.
test("the frontmatter reader trusts one shape and refuses the rest", () => {
  assert.deepEqual(pathsOf('---\npaths:\n  - "src/**"\n---\n# note\n'), [
    "src/**",
  ]);
  const refused = {
    "paths nested under another key":
      '---\nmetadata:\n  paths:\n    - "src/**"\n---\n',
    "a second key before paths":
      '---\ndescription: x\npaths:\n  - "src/**"\n---\n',
    "an unclosed quote": '---\npaths:\n  - "src/**\n---\n',
    "an unquoted glob (a YAML alias)": "---\npaths:\n  - **/*.ts\n---\n",
    "a tab-indented item": '---\npaths:\n\t- "src/**"\n---\n',
    "a block that never closes": '---\npaths:\n  - "src/**"\n# note\n',
    "a block not on the first line": '\n---\npaths:\n  - "src/**"\n---\n',
    "an empty list": "---\npaths:\n---\n",
  };
  for (const [shape, markdown] of Object.entries(refused)) {
    assert.equal(pathsOf(markdown), null, `accepted ${shape}`);
  }
});

test("the glob check needs a real file, not just a real start", () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "context-budget-"));
  try {
    fs.mkdirSync(path.join(dir, "a"));
    fs.mkdirSync(path.join(dir, "c"));
    fs.writeFileSync(path.join(dir, "a", "b.txt"), "");
    assert.equal(matchesAFile("a/b.txt", dir), true);
    assert.equal(matchesAFile("*/b.*", dir), true);
    assert.equal(matchesAFile("a/missing/**", dir), false);
    assert.equal(matchesAFile("c", dir), false, "a folder is not a file");
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});

test("the link reader handles titles, parentheses and code, and flags the rest", () => {
  assert.deepEqual(
    linkTargetsOf(
      '[a](x.md "t") [b](app/(auth)/p.ts) [c](<my notes.md>) [d](a b c)\n```\n[e](in-code.md)\n```\n'
    ),
    ["x.md", "app/(auth)/p.ts", "my notes.md", null]
  );
});

test("the import finder sees prose imports and ignores code", () => {
  assert.deepEqual(importsOutsideCode("See @notes.md and @docs/a.md."), [
    "notes.md",
    "docs/a.md.",
  ]);
  assert.deepEqual(
    importsOutsideCode("pin `@scope/pkg`\n```\n@not/this.md\n```\nmail a@b.c"),
    []
  );
});
