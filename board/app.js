'use strict';

// Everything from the data goes in through textContent: epic files are free text.
function el(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text !== undefined) node.textContent = text;
  return node;
}

function button(className, text) {
  const node = el('button', className, text);
  node.type = 'button';
  return node;
}

function chevron(d) {
  const svg = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
  svg.setAttribute('viewBox', '0 0 12 12');
  svg.setAttribute('aria-hidden', 'true');
  const path = document.createElementNS('http://www.w3.org/2000/svg', 'path');
  path.setAttribute('d', d);
  svg.append(path);
  return svg;
}

const byId = (id) => document.getElementById(id);
let data = null;
let fetchFailed = false;
let drawn = '';

// The chosen project lives in the hash so a reload keeps it. By path, because
// two repositories can share a folder name.
function chosenPath() {
  try {
    return decodeURIComponent(location.hash.slice(1));
  } catch (e) {
    return '';
  }
}

const COLUMN_NAMES = {
  idea: 'Idea', prioritised: 'Prioritised', ready: 'Engineering ready',
  progress: 'In progress', review: 'In review', done: 'Done', epic: 'Epic',
};
// The one column a person sets: an idea with no tasks yet is prioritised, or put
// back, by hand. Every other column is worked out from plans and branches.
const HAND_MOVES = { idea: 'prioritised', prioritised: 'idea' };
const MOVE_LABELS = { idea: 'Prioritise', prioritised: 'Back to ideas' };
// The names `se board prioritise` takes; a file named any other way is not offered.
const EPIC_NAME = /^[A-Za-z0-9_][A-Za-z0-9._-]*$/;
const ERROR_SHOWN_MS = 20000;
const COPIED_SHOWN_MS = 2000;
let dragged = null;
let changeError = '';
let changeErrorTimer = 0;

// A refused change is said once, then makes way for the board's standing notices.
function setChangeError(message) {
  clearTimeout(changeErrorTimer);
  changeError = message;
  if (message) {
    changeErrorTimer = setTimeout(() => {
      changeError = '';
      renderHeader();
    }, ERROR_SHOWN_MS);
  }
}

const cardName = (c) => [c.epic, c.task].filter(Boolean).join(' / ');
// The id outlives a card's column and name; a card without one has only its names.
const cardKey = (c) => c.id || cardName(c);

// A redraw replaces every card, so a button is found again by what it does.
function mark(node, project, c, act) {
  node.dataset.project = project.path;
  node.dataset.card = cardKey(c);
  node.dataset.act = act;
}

function cardButton(project, key, act) {
  return [...byId('board').querySelectorAll('button[data-act]')].find((b) =>
    b.dataset.project === project && b.dataset.card === key && b.dataset.act === act);
}

// Quoted only when a shell would read it as more than one plain word.
function shellWord(text) {
  return /^[\w/.~:@%+,=-]+$/.test(text) ? text : "'" + text.replace(/'/g, "'\\''") + "'";
}

const resumeCommand = (session) =>
  'cd ' + shellWord(session.path) + ' && claude --resume ' + shellWord(session.id);

function copyButton(session) {
  const label = 'Copy resume command';
  const node = button('copy', label);
  let timer = 0;
  node.addEventListener('click', async () => {
    let said = 'Copied';
    try {
      await navigator.clipboard.writeText(resumeCommand(session));
    } catch (e) {
      said = 'Could not copy';
    }
    node.textContent = said;
    clearTimeout(timer);
    timer = setTimeout(() => { node.textContent = label; }, COPIED_SHOWN_MS);
  });
  return node;
}

const CLOUD_ID = /^session_[A-Za-z0-9]+$/;

// The address is built here from the id; the one in the data is never followed.
function cloudParts(cloud) {
  if (!cloud || !CLOUD_ID.test(cloud.id)) return [];
  const link = el('a', '', 'Open the cloud session');
  link.href = 'https://claude.ai/code/' + cloud.id;
  link.target = '_blank';
  link.rel = 'noopener noreferrer';
  return cloud.date ? [el('span', '', 'In the cloud since ' + cloud.date), link] : [link];
}

// The word says the state; the colour only repeats it.
function waveState(wave) {
  if (wave.done === wave.total) return 'Done';
  return wave.done > 0 ? 'In progress' : 'Waiting';
}

const waveSteps = (wave) => wave.done + ' of ' + wave.total + ' steps';
const stateClass = (state) => 'wave ' + state.toLowerCase().replace(' ', '-');

function waveCard(c, wave) {
  const state = waveState(wave);
  const node = el('div', stateClass(state));
  const head = el('p', 'wave-head');
  head.append(el('span', 'dot'), el('span', 'wave-id', c.id + '.' + wave.n), el('span', 'state', state));
  const bar = el('progress');
  bar.max = wave.total || 1;
  bar.value = wave.done;
  // The words above already say how far it is.
  bar.setAttribute('aria-hidden', 'true');
  node.append(head);
  if (wave.title) node.append(el('p', 'wave-title', wave.title), el('p', 'wave-steps', waveSteps(wave)), bar);
  else node.append(el('p', 'wave-steps', 'Wave ' + wave.n + ' · ' + waveSteps(wave)), bar);
  return node;
}

function arrow(c, project, act, place, disabled) {
  const node = button('arrow');
  node.append(chevron(act === 'up' ? 'M2.5 7.5 6 4l3.5 3.5' : 'M2.5 4.5 6 8l3.5-3.5'));
  node.setAttribute('aria-label', 'Move ' + c.id + ' ' + act);
  node.disabled = disabled;
  mark(node, project, c, act);
  node.addEventListener('click', () => rank(project.path, c.id, place));
  return node;
}

// place is the card's rank among its project's Prioritised cards, 0 elsewhere.
function card(c, project, place, ranked) {
  const node = el('article', 'card');
  node.dataset.project = project.path;
  if (c.id) {
    node.dataset.id = c.id;
    const head = el('div', 'card-head');
    if (place) {
      const badge = el('span', 'rank');
      badge.append(el('span', 'unseen', 'Place '), String(place));
      head.append(badge);
    }
    head.append(el('span', 'id', c.id));
    if (place) {
      const arrows = el('span', 'arrows');
      arrows.append(arrow(c, project, 'up', place - 1, place === 1),
        arrow(c, project, 'down', place + 1, place === ranked));
      head.append(arrows);
    }
    node.append(head);
  }

  const title = c.id ? button('title', cardName(c)) : el('p', 'title', cardName(c));
  if (!c.epic) title.append(' ', el('span', 'tag', 'no epic'));
  if (c.id) {
    mark(title, project, c, 'open');
    title.addEventListener('click', () => openCard(project, c));
  }
  node.append(title);
  if (c.note) node.append(el('p', 'note', c.note));

  if (c.column === 'progress' && c.waves.length) {
    const waves = el('div', 'waves');
    waves.append(...c.waves.map((wave) => waveCard(c, wave)));
    node.append(waves);
  }
  if (c.column === 'progress' && c.session) {
    const line = el('div', 'session');
    const copy = copyButton(c.session);
    mark(copy, project, c, 'copy');
    line.append(el('span', '', 'Session ' + c.session.id.slice(0, 8)), copy);
    node.append(line);
  }

  const cloud = cloudParts(c.cloud);
  if (cloud.length) {
    const line = el('div', 'session');
    line.append(...cloud);
    node.append(line);
  }

  const movable = c.by === 'hand' && !c.task && Boolean(HAND_MOVES[c.column]) && EPIC_NAME.test(c.epic);
  const sortable = c.column === 'prioritised' && Boolean(c.id);
  if (movable || sortable) {
    node.classList.add('movable');
    node.draggable = true;
    node.addEventListener('dragstart', (event) => {
      dragged = { project: project.path, epic: c.epic, id: c.id, from: c.column, hand: movable };
      event.dataTransfer.effectAllowed = 'move';
      event.dataTransfer.setData('text/plain', cardKey(c));
    });
    node.addEventListener('dragend', endDrag);
  }
  if (movable) {
    // The button does what dragging does, for a keyboard or a touch screen.
    const to = HAND_MOVES[c.column];
    const toggle = button('move', MOVE_LABELS[c.column]);
    mark(toggle, project, c, 'move');
    toggle.setAttribute('aria-label', MOVE_LABELS[c.column] + ': ' + c.epic);
    toggle.addEventListener('click', () => move(project.path, c.epic, to));
    node.append(toggle);
  }
  return node;
}

function clearMarks() {
  for (const node of document.querySelectorAll('.drop, .drop-before, .drop-after')) {
    node.classList.remove('drop', 'drop-before', 'drop-after');
  }
}

function endDrag() {
  dragged = null;
  clearMarks();
}

function accepts(column) {
  if (!dragged || (dragged.from === column && column !== 'prioritised')) return false;
  return dragged.from === 'prioritised' && column === 'prioritised' ? Boolean(dragged.id) : dragged.hand;
}

// Where a card dropped at height y lands among its own project's Prioritised
// cards, or null over another project's: an order never spans projects.
function dropSpot(section, y) {
  const nodes = [...section.querySelector('.cards').children];
  const extents = new Map();
  for (const node of nodes) {
    const project = node.dataset.project;
    if (project === dragged.project) continue;
    const box = node.getBoundingClientRect();
    const extent = extents.get(project) || { top: box.top, bottom: box.bottom };
    extents.set(project, { top: Math.min(extent.top, box.top), bottom: Math.max(extent.bottom, box.bottom) });
  }
  if ([...extents.values()].some((e) => y >= e.top && y <= e.bottom)) return null;
  const others = nodes.filter((n) =>
    n.dataset.project === dragged.project && n.dataset.id && n.dataset.id !== dragged.id);
  let index = others.findIndex((n) => {
    const box = n.getBoundingClientRect();
    return y < box.top + box.height / 2;
  });
  if (index < 0) index = others.length;
  return { place: index + 1, before: others[index], after: others[others.length - 1] };
}

// "" when the server made the change, else why it did not.
async function change(path, body) {
  try {
    const response = await fetch(path, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(body),
    });
    if (response.ok) return '';
    const answer = await response.json().catch(() => ({}));
    return inPageWords(answer.error || 'The board refused the change (' + response.status + ').');
  } catch (e) {
    return 'Could not reach the board server.';
  }
}

// se names its own command first; on the page that is noise.
const inPageWords = (message) => message.replace(/^se board \w+: /, '');

// Put a card at a place among its project's ranked Prioritised cards.
function reorder(project, moved, place) {
  project.cards.splice(project.cards.indexOf(moved), 1);
  const others = project.cards.filter((c) => c.column === 'prioritised' && c.id);
  const at = place <= others.length ? project.cards.indexOf(others[place - 1]) : project.cards.length;
  project.cards.splice(at, 0, moved);
}

// Shown at once; the fresh read that follows is the truth.
async function send(path, body) {
  setChangeError('');
  render();
  setChangeError(await change(path, body));
  drawn = '';
  await load();
}

async function move(projectPath, epic, to, place) {
  const project = data.projects.find((p) => p.path === projectPath);
  const moved = project && project.cards.find((c) => c.epic === epic && !c.task);
  if (!moved || moved.column === to) return;
  moved.column = to;
  if (place) reorder(project, moved, place);
  await send('/move', { project: projectPath, epic, to, ...(place && { place }) });
}

async function rank(projectPath, id, place) {
  const project = data.projects.find((p) => p.path === projectPath);
  const ranked = project ? project.cards.filter((c) => c.column === 'prioritised' && c.id) : [];
  const moved = ranked.find((c) => c.id === id);
  if (!moved || ranked.indexOf(moved) + 1 === place) return;
  reorder(project, moved, place);
  await send('/rank', { project: projectPath, id, place });
}

function chip(label, count, path, active) {
  const node = button('chip', label + ' ');
  node.dataset.path = path;
  node.title = path;
  node.setAttribute('aria-pressed', String(path === active));
  node.append(el('span', 'count', String(count)));
  node.addEventListener('click', () => {
    history.replaceState(null, '', path ? '#' + encodeURIComponent(path) : location.pathname);
    render();
  });
  return node;
}

function renderColumn(section, projects, grouped) {
  const column = section.dataset.column;
  const nodes = [];
  let count = 0;
  for (const project of projects) {
    const cards = project.cards.filter((c) => c.column === column);
    const older = column === 'done' ? project.older : 0;
    if (!cards.length && !older) continue;
    count += cards.length;
    if (grouped) {
      const group = el('p', 'group', project.name);
      group.dataset.project = project.path;
      nodes.push(group);
    }
    const ranked = column === 'prioritised' ? cards.filter((c) => c.id) : [];
    nodes.push(...cards.map((c) => card(c, project, ranked.indexOf(c) + 1, ranked.length)));
    if (older) {
      nodes.push(el('p', 'older', 'and ' + older + ' earlier finished plan' + (older === 1 ? '' : 's')));
    }
  }
  section.querySelector('h2 .count').textContent = String(count);
  section.querySelector('.cards').replaceChildren(...nodes);
}

function renderBoard() {
  const projects = data.projects;
  const withCards = projects.filter((p) => p.cards.length);
  // A project with only earlier plans has no chip but still has a line under Done.
  const onBoard = projects.filter((p) => p.cards.length || p.older);
  const hash = chosenPath();
  const active = onBoard.some((p) => p.path === hash) ? hash : '';

  const total = withCards.reduce((sum, p) => sum + p.cards.length, 0);
  const chips = withCards.map((p) => chip(p.name, p.cards.length, p.path, active));
  if (chips.length) chips.unshift(chip('All', total, '', active));
  const focused = document.activeElement && document.activeElement.dataset.path;
  byId('chips').replaceChildren(...chips);
  const refocus = chips.find((c) => c.dataset.path === focused);
  if (refocus) refocus.focus();

  const shown = active ? onBoard.filter((p) => p.path === active) : onBoard;
  byId('board').hidden = !projects.length;
  byId('empty').hidden = projects.length > 0 || data.error !== '';
  // A redraw replaces every card: the button in use must get its focus back,
  // or a keyboard user starts from the top of the page after each change.
  const used = document.activeElement;
  const usedCard = used && used.dataset.act && byId('board').contains(used) ? { ...used.dataset } : null;
  for (const section of byId('board').querySelectorAll('section')) {
    renderColumn(section, shown, !active);
  }
  if (usedCard) {
    // A card that reached the top or bottom has that arrow disabled.
    const otherArrow = { up: 'down', down: 'up' }[usedCard.act];
    const again = [usedCard.act, otherArrow, 'open']
      .map((act) => cardButton(usedCard.project, usedCard.card, act))
      .find((b) => b && !b.disabled);
    if (again) again.focus();
  }

  // The projects a new idea can go to, with the one picked kept across redraws.
  const writable = projects.filter((p) => !p.error);
  const picker = byId('idea-project');
  const picked = picker.value;
  picker.replaceChildren(...writable.map((p) => {
    const option = el('option', '', p.name);
    option.value = p.path;
    return option;
  }));
  if (writable.some((p) => p.path === picked)) picker.value = picked;
  picker.hidden = writable.length < 2;
  byId('idea-project-label').hidden = picker.hidden;
  byId('add-open').hidden = !writable.length;

  const rest = [];
  const idle =projects.filter((p) => !p.error && !p.cards.length && !p.older).map((p) => p.name);
  if (!active && idle.length) rest.push(el('p', '', 'Nothing on the board: ' + idle.join(', ')));
  for (const p of projects.filter((p) => p.error)) {
    rest.push(el('p', '', 'Could not read ' + p.name + ': ' + p.error));
  }
  byId('rest').replaceChildren(...rest);
}

function renderHeader() {
  const time = data ? /T(\d\d:\d\d)/.exec(data.read_at) : null;
  byId('read-at').textContent = time ? 'read at ' + time[1] : '';
  let message = '';
  if (changeError) {
    message = changeError;
  } else if (fetchFailed) {
    message = 'Could not reach the board server.' + (data ? ' Showing the last board read.' : '');
  } else if (data && data.error) {
    message = 'The last read failed: ' + data.error +
      (data.projects.length ? '. Showing the last good board.' : '');
  }
  byId('notice').textContent = message;
  byId('notice').hidden = !message;
}

function render() {
  renderHeader();
  if (data) renderBoard();
}

async function load() {
  try {
    const response = await fetch('/data');
    if (!response.ok) throw new Error(response.status);
    data = await response.json();
    fetchFailed = false;
  } catch (e) {
    fetchFailed = true;
  }
  renderHeader();
  // Redrawing an unchanged board would drop a text selection every 30 seconds,
  // and redrawing under a card being dragged would drop the card.
  const next = data ? JSON.stringify([data.projects, data.error]) : '';
  if (next !== drawn && !dragged) {
    drawn = next;
    render();
  }
}

// --- the card panel ---

// A repository path inside a line of plan text. A plan names files such as
// `scripts/se` in its file list, so a folder or a file ending is enough there. In
// prose that would link words like "priority/rank" and private files under .se/.
const PATH_WORD = /[\w.@-]+(?:\/[\w.@-]+)*\/?/g;
const FILE_ENDING = /[\w-]\.[A-Za-z][A-Za-z0-9]{1,4}$/;
const isPath = (word, strict) => strict
  // In prose a dotted word is as often a site (claude.ai) as a file, so a folder is needed too.
  ? word.includes('/') && FILE_ENDING.test(word) && !word.split('/').some((part) => part.startsWith('.'))
  : word.includes('/') || FILE_ENDING.test(word);

function fileLink(path, link) {
  if (!link || !link.startsWith('https://github.com/')) return el('span', 'path', path);
  const node = el('a', 'path', path);
  node.href = link + path.split('/').map(encodeURIComponent).join('/');
  node.target = '_blank';
  node.rel = 'noopener noreferrer';
  return node;
}

// Text with its paths made into links, or into the path style when there is no link base.
function withPaths(text, link, strict) {
  const nodes = [];
  let from = 0;
  for (const match of text.matchAll(PATH_WORD)) {
    const word = match[0].replace(/\.+$/, '');
    if (!isPath(word, strict)) continue;
    nodes.push(text.slice(from, match.index), fileLink(word, link));
    from = match.index + word.length;
  }
  nodes.push(text.slice(from));
  return nodes;
}

// The two marks plan text keeps: **words** and `words`.
const MARKS = /(\*\*.+?\*\*|`[^`]+`)/;

// paths says whether to pick out paths, and strict which rule decides what one is.
function inline(text, link, paths = Boolean(link), strict = true) {
  return text.split(MARKS).flatMap((piece, i) => {
    // split puts the captured marks at the odd places.
    if (i % 2 === 0) return paths ? withPaths(piece, link, strict) : [piece];
    const bold = piece.startsWith('**');
    const node = el(bold ? 'strong' : 'code');
    const words = piece.slice(bold ? 2 : 1, bold ? -2 : -1);
    node.append(...inline(words, link, paths, strict));
    return [node];
  });
}

// named says the list items are rows that lead with a file, as in "Files in the plan".
function prose(blocks, link, paths, named) {
  const node = el('div', 'prose');
  node.append(...blocks.map((block) => {
    const filled = (tag, text) => {
      const child = el(tag);
      child.append(...inline(text, link, paths));
      return child;
    };
    if (block.kind !== 'list') return filled('p', block.text);
    const list = el('ul');
    list.append(...block.items.map((item) => {
      if (!named) return filled('li', item);
      const [first, ...rest] = item.split(' · ');
      const row = el('li');
      row.append(...inline(first, link, paths, false),
        ...inline(rest.map((cell) => ' · ' + cell).join(''), link, paths));
      return row;
    }));
    return list;
  }));
  return node;
}

function part(heading, ...nodes) {
  // Not a <section>: those are styled as the board's columns.
  const node = el('div', 'part');
  node.append(el('h3', '', heading), ...nodes);
  return node;
}

function stepList(steps, link) {
  const list = el('ul', 'steps');
  list.append(...steps.map((step) => {
    const item = el('li', step.done ? 'ticked' : '');
    const box = el('span', 'box', step.done ? '✓' : '');
    box.setAttribute('aria-hidden', 'true');
    const text = el('span');
    text.append(...inline(step.text, link));
    item.append(box, el('span', 'unseen', step.done ? 'Done: ' : 'Not done: '), text);
    return item;
  }));
  return list;
}

function panelWave(d, wave, open) {
  const state = waveState(wave);
  const node = el('details', stateClass(state));
  node.open = open;
  const head = el('summary', 'wave-head');
  head.append(el('span', 'dot'), el('span', 'wave-id', d.id + '.' + wave.n),
    el('span', 'wave-name', wave.title || 'Wave ' + wave.n), el('span', 'state', state + ' · ' + waveSteps(wave)));
  node.append(head, stepList(wave.steps, d.link));
  return node;
}

function panelDecision(d, decision) {
  const node = el('details', 'decision');
  const title = el('summary', 'decision-title');
  const words = el('span');
  // No links inside a summary: a click there opens and closes it.
  words.append(...inline(decision.title, '', false));
  title.append(words);
  node.append(title, prose(decision.text, d.link));
  if (d.link) {
    const file = fileLink(decision.path, d.link);
    file.className = 'open-file';
    file.textContent = 'Open the file';
    node.append(file);
  }
  return node;
}

// A closed row that opens like a wave's.
function fold(heading, body) {
  const node = el('details', 'fold');
  node.append(el('summary', 'wave-head', heading), body);
  return node;
}

function fileRows(files, link) {
  const list = el('ul', 'files');
  list.append(...files.map(({ path, kind }) => {
    const row = el('li');
    // A pattern such as docs/*.md names no one file to open.
    row.append(fileLink(path, path.includes('*') ? '' : link));
    if (kind) row.append(el('span', 'tag', kind));
    return row;
  }));
  return list;
}

function filesHeading(files) {
  const counts = ['new', 'changed']
    .map((kind) => [files.filter((file) => file.kind === kind).length, kind])
    .filter(([count]) => count)
    .map(([count, kind]) => count + ' ' + kind);
  return 'Files in the plan · ' + files.length + (files.length === 1 ? ' file' : ' files')
    + (counts.length ? ' (' + counts.join(', ') + ')' : '');
}

function cardParts(d) {
  const parts = [];
  const top = el('div');
  top.append(el('h2', 'card-title', d.title || cardName(d)));
  if (d.note && d.note !== d.title) top.append(el('p', 'note', d.note));
  parts.push(top);

  if (d.next) {
    const box = part('Next step', el('p', '', d.next.text));
    box.classList.add('next');
    if (d.id && d.next.key !== 'none' && d.next.key !== 'wait') {
      const say = el('p', 'say', 'In a session, say ');
      say.append(el('code', '', 'work on ' + d.id));
      box.append(say);
    }
    parts.push(box);
  }
  if (d.session) {
    const resume = el('div', 'resume');
    resume.append(el('code', '', resumeCommand(d.session)), copyButton(d.session));
    parts.push(resume);
  }
  const cloud = cloudParts(d.cloud);
  if (cloud.length) {
    const line = el('p', 'session');
    line.append(...cloud);
    parts.push(line);
  }
  if (d.idea.length) parts.push(part('The idea', prose(d.idea, d.link)));

  if (d.plain.length) parts.push(part('What this does', prose(d.plain, d.link)));

  const planned = d.waves.length || d.steps.length || d.filesText.length || d.tests.length
    || d.plain.length || d.checks.length;
  if (!planned && d.column !== 'epic') {
    parts.push(el('p', 'unplanned',
      'No plan yet. The plan, its waves, the decisions and the tests show here as the work produces them.'));
  }
  if (d.tasks.length) {
    parts.push(part('Tasks', ...d.tasks.map((task) => {
      const row = el('p', 'task');
      row.append(el('span', 'id', task.id), el('span', '', task.task),
        el('span', 'state', COLUMN_NAMES[task.column] || task.column));
      return row;
    })));
  }
  if (d.waves.length) {
    // Only the wave being worked on starts open.
    const current = d.waves.find((wave) => waveState(wave) !== 'Done');
    parts.push(part('Waves', ...d.waves.map((wave) => panelWave(d, wave, wave === current))));
  }
  if (d.steps.length) parts.push(part('Steps', stepList(d.steps, d.link)));
  if (d.checks.length) {
    parts.push(part('How we will know it works', prose([{ kind: 'list', items: d.checks }], d.link)));
  } else if (d.tests.length) {
    parts.push(fold('Test plan', prose(d.tests, d.link, true)));
  }
  if (d.files.length) {
    parts.push(fold(filesHeading(d.files), fileRows(d.files, d.link)));
  } else if (d.filesText.length) {
    parts.push(fold('Files in the plan', prose(d.filesText, d.link, true, true)));
  }
  if (d.decisions.length) {
    parts.push(part('Decisions taken', ...d.decisions.map((decision) => panelDecision(d, decision))));
  }
  const paths = (heading, list) => {
    if (!list.length) return;
    parts.push(part(heading, ...list.map((path) => {
      const line = el('p', 'line');
      line.append(fileLink(path, d.link));
      return line;
    })));
  };
  paths('Architecture docs', d.docs);
  paths('Tests added', d.testFiles);

  // An epic has no pull request of its own: its tasks do.
  if (d.pr) {
    const text = 'Number ' + d.pr.number + ', ' + d.pr.state.toLowerCase();
    let shown = el('span', '', text);
    if (d.pr.url.startsWith('https://')) {
      shown = el('a', '', text);
      shown.href = d.pr.url;
      shown.target = '_blank';
      shown.rel = 'noopener noreferrer';
    }
    const line = el('p');
    line.append(shown);
    parts.push(part('Pull request', line));
  } else if (d.column !== 'epic') {
    parts.push(part('Pull request', el('p', '', 'Not opened yet')));
  }
  return parts;
}

let panelFor = null;
// Counts openings, so a slow answer for a closed panel is dropped.
let panelAsked = 0;

function showColumn(column) {
  byId('card-column').dataset.column = column;
  byId('card-column').textContent = COLUMN_NAMES[column] || column;
}

async function openCard(project, c) {
  const asked = ++panelAsked;
  panelFor = { project: project.path, key: cardKey(c) };
  byId('card-id').textContent = c.id;
  showColumn(c.column);
  byId('card-body').replaceChildren(el('p', 'quiet', 'Reading the card…'));
  byId('card').showModal();
  byId('card').scrollTop = 0;

  let parts;
  try {
    const response = await fetch('/card?project=' + encodeURIComponent(project.path) +
      '&id=' + encodeURIComponent(c.id));
    const answer = await response.json();
    if (asked !== panelAsked) return;
    if (response.ok) {
      showColumn(answer.column);
      parts = cardParts(answer);
    } else {
      parts = [el('p', 'failed', inPageWords(answer.error || 'The board could not read this card.'))];
    }
  } catch (e) {
    parts = [el('p', 'failed', 'Could not reach the board server.')];
  }
  if (asked === panelAsked) byId('card-body').replaceChildren(...parts);
}

byId('card-close').addEventListener('click', () => byId('card').close());
// The board may have been redrawn since the panel opened, so the title is looked up again.
byId('card').addEventListener('close', () => {
  panelAsked += 1;
  const title = panelFor && cardButton(panelFor.project, panelFor.key, 'open');
  if (title) title.focus();
});

// Held for the life of the page: it is how the server knows a window is open.
const events = new EventSource('/events');
let dropped = false;
events.onerror = () => { dropped = true; };
events.onopen = () => {
  if (dropped) load();
  dropped = false;
};

for (const section of document.querySelectorAll('#board section')) {
  const column = section.dataset.column;
  if (!HAND_MOVES[column]) continue;
  section.addEventListener('dragover', (event) => {
    clearMarks();
    if (!accepts(column)) return;
    if (column === 'prioritised') {
      const spot = dropSpot(section, event.clientY);
      if (!spot) return;
      if (spot.before) spot.before.classList.add('drop-before');
      else if (spot.after) spot.after.classList.add('drop-after');
    }
    event.preventDefault();
    event.dataTransfer.dropEffect = 'move';
    section.classList.add('drop');
  });
  section.addEventListener('dragleave', (event) => {
    if (!section.contains(event.relatedTarget)) clearMarks();
  });
  section.addEventListener('drop', (event) => {
    if (!accepts(column)) return;
    const spot = column === 'prioritised' ? dropSpot(section, event.clientY) : null;
    if (column === 'prioritised' && !spot) return;
    event.preventDefault();
    const { project, epic, id, from } = dragged;
    endDrag();
    if (from === column) rank(project, id, spot.place);
    // With no other card to sit among, there is no place to ask for.
    else move(project, epic, column, spot && spot.after ? spot.place : undefined);
  });
}

// The dialog element keeps focus inside itself and closes on Escape, so neither
// is written here. Focus goes back to the plus by hand: a browser that does not
// focus a clicked button would otherwise leave it nowhere.
byId('add').addEventListener('close', () => byId('add-open').focus());

function showAddError(message) {
  byId('add-error').textContent = message;
  byId('add-error').hidden = !message;
}

byId('add-open').addEventListener('click', () => {
  // A new idea goes to the project being looked at, unless another is picked.
  const picker = byId('idea-project');
  const looking = chosenPath();
  if ([...picker.options].some((option) => option.value === looking)) picker.value = looking;
  showAddError('');
  byId('add').showModal();
  byId('idea').focus();
});

byId('add-cancel').addEventListener('click', () => byId('add').close());

byId('add-form').addEventListener('submit', async (event) => {
  event.preventDefault();
  const text = byId('idea').value.trim();
  if (!text) return;
  byId('add-save').disabled = true;
  // A refusal stays in the dialog, beside the words it is about.
  const error = await change('/add', {
    project: byId('idea-project').value,
    text,
    details: byId('idea-details').value,
  });
  byId('add-save').disabled = false;
  showAddError(error);
  if (error) return;
  byId('add-form').reset();
  byId('add').close();
  drawn = '';
  await load();
});

window.addEventListener('hashchange', render);
document.addEventListener('visibilitychange', () => {
  if (!document.hidden) load();
});
setInterval(load, 30000);
load();
