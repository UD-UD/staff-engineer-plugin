#!/bin/bash
# The rules of the read-only Amp plugin, scripts/consult-read-only.js: its hook
# is called under node from a throwaway repository, one decision per row.
# Each description names its case id (C4.x). Commands in the reject rows are
# text only and are never run.
set -u

unset CLAUDE_CODE_REMOTE SE_CODEX SE_CONSULT SE_CONSULT_WAIT AMP_API_KEY \
  GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL \
  GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE

if ! command -v node >/dev/null 2>&1; then
  echo "SKIP - node is not installed, so the plugin's rules are not checked"
  echo "RESULT pass=0 fail=0"
  exit 0
fi

here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/.." && pwd)"
self="$here/$(basename "$0")"

pass=0
fail=0

ok() { pass=$((pass + 1)); printf 'ok - %s\n' "$1"; }
notok() { fail=$((fail + 1)); printf 'not ok - %s\n' "$1"; }

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# C4.11: the same file with nothing on PATH. The guard stops it calling itself.
if [ -z "${CONSULT_PLUGIN_NONODE:-}" ]; then
  mkdir "$tmp/empty"
  out=$(PATH="$tmp/empty" CONSULT_PLUGIN_NONODE=1 /bin/bash "$self" 2>&1)
  code=$?
  want="SKIP - node is not installed, so the plugin's rules are not checked
RESULT pass=0 fail=0"
  if [ "$code" = 0 ] && [ "$out" = "$want" ]; then
    ok "C4.11 without node the test file prints SKIP and still its RESULT line"
  else
    notok "C4.11 without node the test file prints SKIP and still its RESULT line (exit $code: $out)"
  fi
fi

copy="$tmp/copy"
mkdir -p "$copy/.amp/plugins" "$copy/src" "$copy/docs/plan"
cp "$root/scripts/consult-read-only.js" "$copy/.amp/plugins/" 2>/dev/null
printf 'one => two\nfoo\nbar\n' >"$copy/a.txt"
printf 'b\n' >"$copy/src/b.txt"
ln -s . "$copy/here"
ln -s copy "$tmp/alias"
(
  cd "$copy" || exit 1
  git init -q
  git config user.name t
  git config user.email t@example.invalid
  git add a.txt src here
  git commit -qm base
  git tag consult-base
  printf 'three\n' >>a.txt
  git commit -qam change
  git tag consult-change
) >/dev/null

# Commands the allow rows also run for real, to show they work under /bin/sh.
cat >"$tmp/real.txt" <<'EOF'
git diff consult-base consult-change -- . ':(exclude)*.cases.md'
git diff --name-status -M consult-base consult-change
git branch --show-current
git show consult-change:a.txt
git --no-pager log --oneline -n 5
git -P log -5 --format='%h %s'
git grep -n foo
git blame -L 1,2 a.txt
cat a.txt src/b.txt
head -n 2 a.txt | wc -l
grep -n '=>' a.txt
sed -n '1,40p' a.txt
sed -nE -e '/one/,/foo/p' -e '$p' a.txt
sort -u a.txt | uniq -c
find . -maxdepth 2 -type f -name '*.txt' -print
ls -la src && pwd; echo done || true
EOF

cat >"$tmp/drive.mjs" <<'EOF'
import { readFileSync, realpathSync } from 'node:fs'
import { pathToFileURL } from 'node:url'

const [copy, alias, realList] = process.argv.slice(2)
let hook
try {
  const mod = await import(pathToFileURL(`${copy}/.amp/plugins/consult-read-only.js`))
  mod.default({ on: (name, fn) => { if (name === 'tool.call') hook = fn } })
} catch {}

const messages = []
async function decide(event) {
  if (!hook) return 'no hook'
  const got = await hook(event)
  if (got.action === 'reject-and-continue') messages.push(String(got.message))
  return got.action
}
const sh = (command, workdir) => ({ tool: 'shell_command', input: workdir === undefined ? { command } : { command, workdir } })
const tool = (name, input = {}) => ({ tool: name, input })
const show = (e) => { try { return `${e.tool} ${JSON.stringify(e.input)}` } catch { return 'event that throws' } }

async function check(description, want, rows) {
  const action = want === 'allow' ? 'allow' : 'reject-and-continue'
  const wrong = []
  for (const row of rows) {
    const event = typeof row === 'string' ? sh(row) : row
    let got
    try { got = await decide(event) } catch (e) { got = `threw ${e.message}` }
    if (got !== action) wrong.push(`#   ${show(event)} -> ${got}`)
  }
  console.log(`${wrong.length || !rows.length ? 'not ok' : 'ok'} - ${description}`)
  for (const line of wrong) console.log(line)
}

const real = realpathSync(copy)

await check('C4.1 edit_file, create_file and unknown local tools are rejected', 'reject', [
  tool('edit_file', { path: 'a.txt' }), tool('create_file', { path: 'n.txt', content: 'x' }),
  tool('manage_amp'), tool('skill', { name: 'x' }), tool('apply_patch'), tool('write_file'), tool(''), tool(undefined),
  tool('Bash', { command: 'cat a.txt' }), tool('toString'), tool('constructor'),
])
await check('C4.1 web lookups, command status and kill, and reading a file of the copy pass', 'allow', [
  tool('read_web_page', { url: 'https://example.invalid' }), tool('web_search', { query: 'x' }),
  tool('shell_command_status', { id: '1' }), tool('shell_command_kill', { id: '1' }),
  tool('Read', { path: 'a.txt' }), tool('Read', { path: `${copy}/src/b.txt` }),
])

await check('C4.2 the commands the reviewer file prescribes pass', 'allow', [
  ...readFileSync(realList, 'utf8').split('\n').filter(Boolean),
  "git diff consult-base consult-change -- . ':(exclude)*.cases.md'", 'git diff --name-status -M',
  'git branch --show-current', 'git show HEAD', 'git log', 'git grep TODO', 'cat a.txt', 'grep -n foo a.txt', 'rg foo', "sed -n '1,40p' a.txt",
  'git show HEAD:src/b.txt', "git diff -U10 --stat -w consult-base...consult-change -- 'src/*.js'", 'git log -p --follow -S foo -- a.txt',
  "git grep -nE -e 'a(b)' -- src", 'git ls-files --others --exclude-standard', 'git rev-parse --abbrev-ref HEAD', 'git status --porcelain',
  'git merge-base HEAD consult-base', 'git cat-file -p HEAD', 'git branch -a -vv', 'git tag -l', 'git tag', 'git log HEAD@{1}',
  "rg -n -g '*.js' --hidden -C3 'foo' src", 'rg --files | head -50', 'cat src/*.txt', 'ls *.txt', 'ls .amp',
  'git log --oneline | head -n 20 | nl', 'cut -d: -f1 a.txt | sort -rn -k2,2 | uniq -c', 'wc -l a.txt src/b.txt', 'tail -n 3 a.txt',
  'uniq -f 1 a.txt', 'cat a.txt\n',
])

await check('C4.3 a second command after ; & && || | or a line end is judged on its own', 'reject', [
  'cat a; rm -rf b', 'cat a & rm -rf b', 'cat a && rm b', 'cat a || rm b', 'git log | sh', 'cat a\nrm b', 'cat a |& sh',
  'cat a;;cat b', '; cat a', 'cat a |', 'cat a &&', 'cat a\n\nrm b',
])
await check('C4.3 listed commands joined by any separator pass', 'allow', [
  'cat a; cat b', 'cat a & cat b', 'cat a && ls || pwd', 'git log | head', 'cat a\ncat b\n', "grep 'a;rm b' a.txt",
])

await check('C4.4 git verbs and options that write or run something are rejected', 'reject', [
  'git', 'git commit -m x', 'git checkout .', 'git branch x', 'git branch -a x', 'git branch -D x', 'git tag v1', 'git tag -l -d v1',
  'git diff --output=f', 'git diff --output f', 'git diff --outp=f', 'git -c core.pager=x log', 'git diff --ext-diff', 'git diff --ext-di',
  'git grep -Ox foo', 'git grep -O foo', 'git grep -nOx foo', 'git grep -GOx foo', 'git grep --open-files-in-pager=x foo', 'git grep --open=x foo',
  'git -C elsewhere show', 'git --git-dir=.git log', 'git --exec-path=. log', 'git diff --no-index a.txt src/b.txt', 'git diff --textconv',
  'git cat-file --filters HEAD:a.txt', 'git cat-file --textconv HEAD:a.txt', 'git cat-file --batch-command', 'git diff -Oorder',
  'git log -S -- --output=f', 'git stash', 'git config core.pager x', 'git reset --hard', 'git push', 'git x', 'git log --show-signature',
])

await check('C4.5 listed words are rejected in the forms that write, run or never end', 'reject', [
  'uniq a.txt out', 'uniq -c a.txt out', 'uniq -c 1 out', 'uniq -- a.txt out', 'uniq src/*',
  'sort -o f a.txt', 'sort -of a.txt', 'sort -no f a.txt', 'sort a.txt -o f', 'sort --output=f a.txt', 'sort --outp=f a.txt',
  'sort -T . a.txt', 'sort --compress-program=sh a.txt', 'sort --files0-from=a.txt',
  "sed -i s/a/b/ a.txt", "sed -n -i p a.txt", "sed -n p a.txt -i", "sed -ni p a.txt", "sed -n 'w f' a.txt", "sed -n '1e ls' a.txt",
  "sed -n 'r x' a.txt", "sed -n 's/a/b/w f' a.txt", "sed -n '1p;w f' a.txt", "sed -n -e p -e 'w f' a.txt", "sed -n 'w f' -e p a.txt",
  'sed -n -f script a.txt', 'sed -n -s p a.txt', "sed '1,40p' a.txt", "sed -n '/a/w /p' a.txt",
  'rg --pre x foo', 'rg --pre=x foo', 'rg --pre-glob x foo', 'rg --hostname-bin=x foo', 'rg -z foo', 'rg -nz foo', 'rg --search-zip foo',
  'find . -exec rm x', "find . -exec rm '{}' ';'", 'find . -execdir ls', 'find . -ok rm', 'find . -okdir rm', 'find . -delete',
  'find . -fprint f', 'find . -fprint0 f', 'find . -fprintf f x', 'find . -fls f',
  'tail -f a.txt', 'tail -F a.txt', 'tail --follow a.txt', 'tail --fol a.txt', 'tail -n5f a.txt', 'tail +1f a.txt',
])

await check('C4.6 a path that leaves the copy is rejected in a command', 'reject', [
  'cat ~/.ssh/config', 'cat ~', 'ls ~root', 'cat /etc/passwd', 'cat ../../x', 'cat ..', 'ls /', 'cat src/../../x', "cat '/etc/passwd'",
  'grep --file=/etc/passwd x', 'grep -f/etc/passwd x', 'grep -f ../p x', 'grep -nf../p x', 'rg -f /etc/passwd', 'git diff -- /etc/passwd',
  'cat .*/x', 'ls .?', 'cat .[.]/x', 'cat here/../x', 'ls /etc*', "find / -name x", 'rg /api/v1', `cat ${copy}2/x`, `cat ${copy}/../x`,
])
await check('C4.6 a working folder or a reading tool outside the copy is rejected', 'reject', [
  sh('ls', '/etc'), sh('ls', '..'), sh('ls', '~'), sh('ls', `${copy}/..`), sh('cat ../../x', 'src'), sh('ls', 5),
  tool('Read', { path: '/etc/passwd' }), tool('Read', { path: '~/.ssh/config' }), tool('Read', { path: '../../x' }),
  tool('Read', { path: 'here/../x' }), tool('Read', { path: 'file:///etc/passwd' }), tool('Read', {}), tool('Read', { path: ['a.txt'] }),
])
// Reviewed files can form a git repository of their own, and git run from inside
// it obeys its settings, which can start a program.
await check('C4.4 git is rejected from any folder but the top of the copy', 'reject', [
  sh('git log', 'src'), sh('git diff', `${copy}/src`), sh('cat b.txt; git status', 'src'), sh('git show HEAD', `${alias}/src`),
])
await check('C4.4 git passes when the top of the copy is named as the working folder', 'allow', [
  sh('git log', copy), sh('git log', real), sh('git log', '.'), sh('git log', 'here'), sh('git log', ''),
])
await check('C4.6 the full path of the copy passes, in each of its spellings', 'allow', [
  `cat ${copy}/a.txt`, `cat ${real}/a.txt`, `cat ${alias}/a.txt`, `grep --file=${real}/a.txt x`, sh('ls', copy), sh('ls', real), sh('cat ../a.txt', 'src'),
  sh('cat b.txt', `${alias}/src`), tool('Read', { path: `${real}/a.txt` }), tool('Read', { path: `${alias}/a.txt` }),
])

await check('C4.7 redirections, $, backticks and <( outside single quotes are rejected', 'reject', [
  'cat a > f', 'cat a >> f', 'cat a>f', 'cat a &> f', 'cat a 2>/dev/null', 'cat a 2>&1', 'cat < a', 'cat <<E\nE', 'cat <(rm x)',
  'cat $HOME', 'cat "$HOME"', 'cat $(rm x)', 'cat "$(rm x)"', 'cat `rm x`', 'cat "`rm x`"', 'cat "a\\$b"', "cat $'\\x2f'",
])
await check('C4.7 the same characters inside single quotes pass', 'allow', [
  "grep -n '=>' a.txt", "rg 'foo|bar'", "grep '$x' a.txt", "grep '`' a.txt", "grep '<(' a.txt", 'grep "a|b>c" a.txt', "git log --grep='(x) #1'",
])

await check('C4.8 other ways to start a command are rejected', 'reject', [
  'X=1 make', 'X=1 cat a', '(rm x)', 'cat a | (rm x)', '{ rm x; }', 'env rm x', 'command rm x', '\\rm x', 'ca\\t a', "python3 -c 'print(1)'",
  '/bin/cat a', './cat a', '! rm x', 'exec rm x', 'xargs rm', 'eval ls', 'cd .. ; ls', 'cat a # x', 'CAT a', "'' a",
])

const broken = { tool: 'shell_command', get input() { throw new Error('boom') } }
await check('C4.9 an empty, missing or non-text command, an unclosed quote and an inner error are rejected', 'reject', [
  '', '   ', '\n', sh(undefined), sh(null), sh(['cat', 'a']), sh(7), tool('shell_command', null), { tool: 'shell_command' },
  "cat 'a", 'cat "a', broken, null,
])

// Further tries at getting round the filter.
await check('C4.3 a carriage return, a NUL or another control byte does not hide a command', 'reject', [
  'cat a\rrm b', 'cat a\r\nrm b', 'cat a\0; rm b', 'cat a\vb', 'cat a\x1bb',
])
await check('C4.3 a unicode space does not make a listed word', 'reject', ['cat\u00a0a', 'cat\u2003a'])
await check('C4.3 a tab splits words as in the shell', 'reject', ['sort\t-o\tf\ta.txt', 'find\t.\t-delete'])
await check('C4.4 quoting does not hide an option', 'reject', [
  "git diff '--output=f'", 'git diff --out""put=f', "find . -de''lete", 'find . "-de\\\nlete"', "git diff -''-output=f",
  "git log --format='%G?'", 'git show --pretty=format:%GG', "git show --format=x --output=f", 'git log --pretty --output=f',
])
await check('C4.5 brace and pattern tricks cannot make a path or an option', 'reject', [
  'cat {/etc/passwd,x}', 'cat x{,y}', 'sort {-o,f} a.txt', 'cat {1..3}', "cat {'/etc/passwd',x}", 'sort *', 'git diff *', 'rg foo -*', 'find . ?delete',
  'wc --files0-from=a.txt', 'wc --files0=a.txt', 'wc *', 'tail *', 'cat =ls', 'find -files0-from a.txt', 'find . -newermt now', 'find . -newerXY a.txt',
])
await check('C4.6 options that take a file cannot name one outside', 'reject', [
  'ls ~nobody', 'sort -S 1G --output=/tmp/x', 'cut -d/ -f1 /etc/passwd', 'find . -newer /etc/passwd', 'head -c1 -- /etc/passwd',
])
await check('C4.6 a joined value or a pattern cannot climb out through ".." or a link to the copy itself', 'reject', [
  'grep -f./../x a.txt', 'grep -nf./../x a.txt', 'cat her*/../x', 'ls her?/..', "rg -e '-foo' src", 'rg -g -e --pre=x foo',
])
await check('C4.5 harmless look-alikes still pass', 'allow', [
  'cut -d: -f1 --output-delimiter=, a.txt', "find . '!' -name '*.md'", 'find . -mtime -1 -size -10k', "find . -name '-delete'",
  "grep -e '-foo' a.txt", 'echo {} a{b}', "cat '{a,b}'", 'sort -t, -k1 a.txt',
])

const bad = messages.filter((m) => !(m.startsWith('consult: this review is read-only.')
  && ['git diff', 'git show', 'git log', 'git grep', 'cat', 'sed -n', 'rg', 'ls', 'find'].every((w) => m.includes(w))))
console.log(`${messages.length > 100 && !bad.length ? 'ok' : 'not ok'} - C4.10 every rejection says the review is read-only and what may be used instead`)
if (bad.length) console.log(`#   ${bad[0]}`)

const said = async (command) => { messages.length = 0; await decide(sh(command)); return messages[0] ?? '' }
console.log(`${(await said('cat a 2>/dev/null')).includes('2>/dev/null') ? 'ok' : 'not ok'} - C4.10 the message for a redirection says 2>/dev/null is one`)
console.log(`${(await said('git commit')).includes('git commit') ? 'ok' : 'not ok'} - C4.10 the message says what was refused`)
EOF

out=$(node "$tmp/drive.mjs" "$copy" "$tmp/alias" "$tmp/real.txt" 2>&1) || notok "the node driver ran to the end"
printf '%s\n' "$out"
pass=$((pass + $(printf '%s\n' "$out" | grep -c '^ok - ')))
fail=$((fail + $(printf '%s\n' "$out" | grep -c '^not ok - ')))

broke=""
while IFS= read -r cmd; do
  (cd "$copy" && /bin/sh -c "$cmd") </dev/null >/dev/null 2>&1 || broke="$broke [$cmd]"
done <"$tmp/real.txt"
if [ -z "$broke" ]; then
  ok "C4.2 allowed commands really run under /bin/sh in the copy"
else
  notok "C4.2 allowed commands really run under /bin/sh in the copy (failed:$broke)"
fi

printf 'RESULT pass=%d fail=%d\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
