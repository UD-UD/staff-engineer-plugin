// Keeps Amp's review read-only: it rejects edits, and every shell command that
// is not plainly reading inside the copy. The runner places this file at
// <copy>/.amp/plugins/. It is a filter, not a sandbox, so whatever it does not
// understand is refused.
import { lstatSync, realpathSync } from 'node:fs'
import { dirname, join, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'

// A temporary folder on a Mac has two spellings, so compare resolved paths only.
const ROOT = realpathSync(resolve(dirname(fileURLToPath(import.meta.url)), '../..'))

const HEADER = 'consult: this review is read-only.'
const MAY = 'Use reading commands such as git diff, git show, git log, git grep, cat, sed -n, rg, ls, find, on paths inside this copy.'

class Refused extends Error {}
const refuse = (what) => { throw new Refused(what) }
const need = (ok, what) => { if (!ok) refuse(what) }

// ---- paths

function follow(path) {
  try { return realpathSync(path) } catch {
    let link = false
    try { link = lstatSync(path).isSymbolicLink() } catch {}
    need(!link, 'a link that leads nowhere')
    return path
  }
}

// Walked part by part, because ".." after a link is not what the text suggests.
function inside(path, from) {
  let at = path.startsWith('/') ? '/' : from
  for (const part of path.split('/')) {
    if (part === '' || part === '.') continue
    at = part === '..' ? dirname(at) : follow(join(at, part))
  }
  need(at === ROOT || at.startsWith(`${ROOT}/`),
    'a path outside the copy (a pattern that only looks like one, such as /api/v1, counts too)')
  return at
}

function judgePath({ text, bare }, from) {
  const values = [text]
  if (text.startsWith('-')) {
    if (text.includes('=')) values.push(text.slice(text.indexOf('=') + 1))
    // -f/etc/passwd, -nf./../x: the value may start after any of the letters.
    const letters = text.match(/^-[A-Za-z0-9]*/)[0].length
    for (let k = 2; k <= letters; k++) values.push(text.slice(k))
  }
  for (const value of values) {
    need(!value.startsWith('~'), 'a path under a home folder (~)')
    // The shell's ".*" also matches "..", and a pattern before ".." may match a
    // link to the copy itself.
    need(!/[*?[]/.test(bare) || !value.split('/').some((p) => p === '..' || (p.startsWith('.') && /[*?[]/.test(p))),
      'a pattern with ".." or one that starts with a dot')
    inside(value, from)
  }
}

// ---- the shell text

// Pieces between separators, each a list of words. A word keeps its text without
// quotes, and "bare": the same with quoted characters blanked to "_".
function split(command) {
  need(!/[\x00-\x08\x0b-\x1f\x7f]/.test(command), 'a control character')
  const s = command.replace(/[ \t\n]+$/, '')
  const pieces = []
  let words = []
  let word = null
  const add = (c, quoted) => {
    word ??= { text: '', bare: '' }
    word.text += c
    word.bare += quoted ? '_'.repeat(c.length) : c
  }
  const endWord = () => {
    if (!word) return
    need(!['!', '{', '}'].includes(word.bare), `"${word.bare}"`)
    need(!(word.bare.includes('{') && /,|\.\./.test(word.bare)), 'brace expansion')
    need(!word.bare.startsWith('='), 'a word starting with =')
    words.push(word)
    word = null
  }
  const endPiece = () => {
    endWord()
    need(words.length, 'an empty command')
    pieces.push(words)
    words = []
  }
  const substitution = (c) => need(c !== '$' && c !== '`', '$ or a backtick outside single quotes')

  for (let i = 0; i < s.length; i++) {
    const c = s[i]
    if (c === "'") {
      const end = s.indexOf("'", i + 1)
      need(end >= 0, 'an unclosed quote')
      add(s.slice(i + 1, end), true)
      i = end
    } else if (c === '"') {
      add('', true)
      for (i++; s[i] !== '"'; i++) {
        need(i < s.length, 'an unclosed quote')
        substitution(s[i])
        if (s[i] === '\\' && s[i + 1] === '\n') i++ // the shell drops both
        else if (s[i] === '\\' && (s[i + 1] === '"' || s[i + 1] === '\\')) add(s[++i], true)
        else add(s[i], true)
      }
    } else if (c === ' ' || c === '\t') endWord()
    else if (';&|\n'.includes(c)) {
      endPiece()
      if ((c === '&' || c === '|') && s[i + 1] === c) i++
    } else {
      substitution(c)
      need(c !== '>' && c !== '<', 'redirection (2>/dev/null and 2>&1 too)')
      need(c !== '(' && c !== ')', 'a bracket outside quotes')
      need(c !== '\\', 'a backslash outside quotes')
      need(!(c === '#' && !word), 'a comment')
      add(c, false)
    }
  }
  endPiece()
  return pieces
}

// ---- what each word allows

const set = (text) => new Set(text.split(' '))

const GIT_VERBS = set('diff show log status grep blame ls-files ls-tree cat-file rev-parse rev-list merge-base shortlog describe name-rev diff-tree branch tag')
const GIT_BRANCH = set('--show-current --list -a -r -v -vv')
const GIT_LONG = set(`abbrev abbrev-commit abbrev-ref after all author before branches break cached check color
  color-words committer count date decorate deleted diff-filter dirstat exclude exclude-standard exit-code
  extended-regexp files-with-matches find-copies find-renames first-parent fixed-strings follow format full-name
  function-context graph grep heading ignore-all-space ignore-blank-lines ignore-case ignore-space-at-eol
  ignore-space-change is-ancestor left-right line-number max-count merges modified name-only name-status
  no-color no-ext-diff no-merges no-patch no-renames no-textconv numstat oneline others patch patch-with-stat
  perl-regexp porcelain pretty quiet relative remotes reverse short shortstat show-current show-function
  show-toplevel since staged stage stat summary tags topo-order unified until untracked verify word-diff
  word-regexp`.split(/\s+/).join(' '))
const RG_LONG = set(`after-context before-context case-sensitive color context count count-matches files
  files-with-matches files-without-match fixed-strings glob heading hidden iglob ignore-case invert-match json
  line-number max-count max-depth multiline no-filename no-heading no-ignore only-matching pcre2 regexp
  smart-case sort stats type type-not vimgrep with-filename word-regexp`.split(/\s+/).join(' '))
const SORT_LONG = set('reverse numeric-sort unique ignore-case human-numeric-sort version-sort key field-separator')
const FIND_ALONE = set('-print -print0 -prune -empty -not -a -o -and -or -L -xdev -depth -ls')
const FIND_WITH_VALUE = set('-name -iname -path -ipath -type -maxdepth -mindepth -size -mtime -mmin -newer -regex -iregex -perm')

const longName = (arg) => arg.slice(2).split('=')[0]
const isOption = (arg) => arg.length > 1 && arg.startsWith('-')

function git(args) {
  let i = 0
  while (args[i] === '--no-pager' || args[i] === '-P') i++
  const verb = args[i]
  const rest = args.slice(i + 1)
  need(GIT_VERBS.has(verb), `git ${verb ?? 'without a verb'}`)
  if (verb === 'branch') return need(rest.every((a) => GIT_BRANCH.has(a)), 'git branch with a name or another option')
  if (verb === 'tag') return need(rest.every((a) => a === '-l' || a === '--list'), 'git tag with a name or another option')
  // Letters that take the rest of the word as their value. In git grep, -G and
  // -S are not among them, so -GOx would be -G -O x.
  const takesRest = verb === 'grep' ? 'e' : 'SGLe'
  for (const arg of rest) {
    need(!arg.includes('%G'), 'a format that checks signatures (%G)') // it runs gpg
    if (!isOption(arg) || arg === '--' || /^-\d+$/.test(arg)) continue
    if (arg.startsWith('--')) { need(GIT_LONG.has(longName(arg)), `git ${verb} ${arg}`); continue }
    for (let j = 1; j < arg.length && !takesRest.includes(arg[j]); j++) {
      need('abcdhilmnopqrstuvwzABCDEFHIMNPRUW'.includes(arg[j]), `git ${verb} ${arg}`)
      while (/[\d%]/.test(arg[j + 1] ?? '')) j++
    }
  }
}

// Only print scripts: addresses followed by p, = or q.
const ADDRESS = String.raw`(?:\d+|\$|/(?:\\.|[^/\\\n;])*/)`
const COMMAND = String.raw`\s*(?:${ADDRESS}(?:\s*,\s*(?:${ADDRESS}|\+\d+))?)?\s*[p=q]\s*`
const SED_SCRIPT = new RegExp(`^${COMMAND}(?:[;\\n]${COMMAND})*;?$`)

// Returns the places of the scripts, which are not paths. Options must all come
// first: GNU and BSD sed disagree about one that follows a file or script.
function sed(args) {
  const scripts = []
  let quiet = false
  let i = 0
  for (; i < args.length && isOption(args[i]); i++) {
    const m = args[i].match(/^-([nEr]*)(?:e(.*))?$/s)
    need(m, `sed ${args[i]}`)
    quiet ||= m[1].includes('n')
    if (m[2] === undefined) continue
    if (m[2]) need(SED_SCRIPT.test(m[2]), 'a sed script that does more than print')
    else scripts.push(++i)
  }
  const usedE = i > 0 && args.slice(0, i).some((a) => /^-[nEr]*e/.test(a))
  if (!usedE) scripts.push(i++)
  need(quiet, 'sed without -n')
  need(scripts.every((n) => SED_SCRIPT.test(args[n] ?? '')), 'a sed script that does more than print')
  need(!args.slice(i).some(isOption), 'a sed option after a script or file')
  return scripts
}

function sort(args) {
  for (const arg of args.filter(isOption)) {
    const ok = arg.startsWith('--') ? SORT_LONG.has(longName(arg)) : /^-[nrufhVbgMscCdiRz]*(?:[kt].*)?$/.test(arg)
    need(ok, `sort ${arg}`)
  }
}

function rg(args) {
  for (const arg of args.filter((a) => isOption(a) && a !== '--')) {
    const ok = arg.startsWith('--') ? RG_LONG.has(longName(arg)) : /^-[niSswxFlcvoHINuPUqhpL0.]*(?:[egtTABCmMdj].*)?$/.test(arg)
    need(ok, `rg ${arg}`)
  }
}

function find(args) {
  for (let i = 0; i < args.length; i++) {
    if (FIND_WITH_VALUE.has(args[i])) i++ // find takes the next word, whatever it is
    else need(!isOption(args[i]) || FIND_ALONE.has(args[i]), `find ${args[i]}`)
  }
}

// A second file name is where uniq writes.
function uniq(args) {
  let files = 0
  for (let i = 0; i < args.length; i++) {
    const arg = args[i]
    const valued = arg.match(/^-[cdui]*[fsw](\d*)$/)
    if (valued) { if (!valued[1] && /^\d+$/.test(args[i + 1] ?? '')) i++ }
    else if (isOption(arg)) need(/^(-[cdui]+|--(count|repeated|unique|ignore-case|(skip-fields|skip-chars|check-chars)=\d+))$/.test(arg), `uniq ${arg}`)
    else files++
  }
  need(files <= 1, 'uniq with more than one file')
}

const tail = (args) => need(!args.some((a) => /^(-[^-]*[fF]|--f|\+.*[fF])/.test(a)), 'tail that follows a file')
const wc = (args) => need(!args.some((a) => a.startsWith('--f')), 'wc reading a list of files')
const any = () => {}

const WORDS = { git, sed, sort, rg, find, uniq, tail, wc, ls: any, cat: any, head: any, grep: any, cut: any, nl: any, pwd: any, echo: any, true: any }
// A pattern such as * can turn into a file named like an option.
const NO_LEADING_PATTERN = set('git sed sort rg find tail wc')

function judgeCommand(command, from) {
  need(typeof command === 'string', 'a command that is not text')
  for (const [first, ...words] of split(command)) {
    const name = first.text
    need(Object.hasOwn(WORDS, name), `the command ${name}`)
    // Reviewed files can form a git repository of their own, whose settings git
    // would obey when started from inside it.
    need(name !== 'git' || from === ROOT, 'git from a folder other than the top of the copy')
    for (const { text, bare } of words) {
      const pattern = /[*?[]/.test(bare)
      need(!(name === 'uniq' && pattern), 'a pattern for uniq')
      need(!(NO_LEADING_PATTERN.has(name) && pattern && (/^[*?[]/.test(bare) || text.startsWith('-'))),
        'a pattern that could turn into an option (quote it, or name the folder first)')
    }
    const scripts = WORDS[name](words.map((w) => w.text)) ?? []
    words.forEach((word, i) => { if (!scripts.includes(i)) judgePath(word, from) })
  }
}

// ---- the hook

function judge({ tool, input }) {
  if (['read_web_page', 'web_search', 'shell_command_status', 'shell_command_kill'].includes(tool)) return
  if (tool === 'Read') {
    const path = input?.path
    need(typeof path === 'string' && path && !/^[a-z][\w+.-]*:\/\//i.test(path), 'reading something that is not a file path')
    need(!path.startsWith('~'), 'a path under a home folder (~)')
    inside(path, ROOT)
    return
  }
  need(tool === 'shell_command', `the tool ${tool}`)
  const workdir = input?.workdir ?? ''
  need(typeof workdir === 'string' && !workdir.startsWith('~'), 'that working folder')
  judgeCommand(input?.command, inside(workdir, ROOT))
}

export default function (amp) {
  amp.on('tool.call', async (event) => {
    try {
      judge(event)
      return { action: 'allow' }
    } catch (error) {
      const what = error instanceof Refused ? error.message : 'something the plugin could not read'
      return { action: 'reject-and-continue', message: `${HEADER} Refused: ${what}. ${MAY}` }
    }
  })
}
