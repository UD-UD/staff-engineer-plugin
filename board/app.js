'use strict';

// Everything from the data goes in through textContent: epic files are free text.
function el(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text !== undefined) node.textContent = text;
  return node;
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

// The one column a person sets: an idea with no tasks yet is prioritised, or put
// back, by hand. Every other column is worked out from plans and branches.
const HAND_MOVES = { idea: 'prioritised', prioritised: 'idea' };
const MOVE_LABELS = { idea: 'Prioritise', prioritised: 'Back to ideas' };
// The names `se board prioritise` takes; a file named any other way is not offered.
const EPIC_NAME = /^[A-Za-z0-9_][A-Za-z0-9._-]*$/;
const ERROR_SHOWN_MS = 20000;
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

function card(c, project) {
  const node = el('article', 'card');
  const title = el('p', 'title', [c.epic, c.task].filter(Boolean).join(' / '));
  if (!c.epic) title.append(' ', el('span', 'tag', 'no epic'));
  node.append(title);
  if (c.note) node.append(el('p', 'note', c.note));
  if (!c.task && HAND_MOVES[c.column] && EPIC_NAME.test(c.epic)) {
    const to = HAND_MOVES[c.column];
    node.classList.add('movable');
    node.draggable = true;
    node.addEventListener('dragstart', (event) => {
      dragged = { project: project.path, epic: c.epic, from: c.column };
      event.dataTransfer.effectAllowed = 'move';
      event.dataTransfer.setData('text/plain', c.epic);
    });
    node.addEventListener('dragend', endDrag);
    // The button does what dragging does, for a keyboard or a touch screen.
    const button = el('button', 'move', MOVE_LABELS[c.column]);
    button.type = 'button';
    button.dataset.project = project.path;
    button.dataset.epic = c.epic;
    button.setAttribute('aria-label', MOVE_LABELS[c.column] + ': ' + c.epic);
    button.addEventListener('click', () => move(project.path, c.epic, to));
    node.append(button);
  }
  return node;
}

function endDrag() {
  dragged = null;
  for (const section of document.querySelectorAll('section.drop')) section.classList.remove('drop');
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
    // se names its own command first; on the page that is noise.
    return (answer.error || 'The board refused the change (' + response.status + ').').replace(/^se board \w+: /, '');
  } catch (e) {
    return 'Could not reach the board server.';
  }
}

async function move(projectPath, epic, to) {
  const project = data.projects.find((p) => p.path === projectPath);
  const moved = project && project.cards.find((c) => c.epic === epic && !c.task);
  if (!moved || moved.column === to) return;
  // Shown at once; the fresh read that follows is the truth.
  moved.column = to;
  setChangeError('');
  render();
  setChangeError(await change('/move', { project: projectPath, epic, to }));
  drawn = '';
  await load();
}

function chip(label, count, path, active) {
  const button = el('button', 'chip', label + ' ');
  button.type = 'button';
  button.dataset.path = path;
  button.title = path;
  button.setAttribute('aria-pressed', String(path === active));
  button.append(el('span', 'count', String(count)));
  button.addEventListener('click', () => {
    history.replaceState(null, '', path ? '#' + encodeURIComponent(path) : location.pathname);
    render();
  });
  return button;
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
    if (grouped) nodes.push(el('p', 'group', project.name));
    nodes.push(...cards.map((c) => card(c, project)));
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
  // A redraw replaces every card: the move button in use must get its focus back,
  // or a keyboard user starts from the top of the page after each move.
  const used = document.activeElement;
  const usedMove = used && used.classList.contains('move') ? used.dataset : null;
  for (const section of byId('board').querySelectorAll('section')) {
    renderColumn(section, shown, !active);
  }
  if (usedMove) {
    for (const button of document.querySelectorAll('button.move')) {
      if (button.dataset.project === usedMove.project && button.dataset.epic === usedMove.epic) button.focus();
    }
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
  const accepts = () => dragged && dragged.from !== column;
  section.addEventListener('dragover', (event) => {
    if (!accepts()) return;
    event.preventDefault();
    event.dataTransfer.dropEffect = 'move';
    section.classList.add('drop');
  });
  section.addEventListener('dragleave', (event) => {
    if (!section.contains(event.relatedTarget)) section.classList.remove('drop');
  });
  section.addEventListener('drop', (event) => {
    if (!accepts()) return;
    event.preventDefault();
    const { project, epic } = dragged;
    endDrag();
    move(project, epic, column);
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
