#!/usr/bin/env python3
"""The one local project board: page, data, events, ping, one card's details, and
the changes the page may make (a new idea, its priority, the Prioritised order)."""
import argparse
import errno
import json
import os
import re
import select
import signal
import subprocess
import sys
import threading
import time
from collections import namedtuple
from datetime import datetime
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs

BOARD_DIR = os.path.dirname(os.path.abspath(__file__))
PLUGIN_ROOT = os.path.dirname(BOARD_DIR)
# A read runs git and gh in every project, so answers are kept for a minute:
# one gh call per project per minute, however often the page asks.
# The environment override exists so tests need not wait out the cache.
CACHE_SECONDS = float(os.environ.get("SE_BOARD_CACHE_SECONDS", "60"))
RUN_TIMEOUT_SECONDS = 60
WRITE_TIMEOUT_SECONDS = 20
PING_SECONDS = 2
MAX_BODY_BYTES = 16384
MAX_IDEA_CHARS = 200
MAX_DETAILS_CHARS = 2000
# The same rule `se board prioritise` applies: one file name, never a path.
EPIC_NAME = re.compile(r"[A-Za-z0-9_][A-Za-z0-9._-]*")
MOVES = {"prioritised": "prioritise", "idea": "deprioritise"}
CARD_ID = re.compile(r"[A-Za-z][A-Za-z0-9]{0,5}-[0-9]{1,6}")
CARD_FIELDS = ("column", "epic", "task", "note", "id", "by")
CLOUD_ID = re.compile(r"session_[A-Za-z0-9]+")
BAD_PLACE = "a place is a number from 1 to 999"
LIST_ITEM = re.compile(r"\s*(?:[-*]|\d+\.)\s+(.*)")
TABLE_ROW = re.compile(r"\s*\|")
TABLE_SEPARATOR = re.compile(r"\s*\|(?=.*-)[-|: ]*")
# The space keeps "#21", wrapped to the start of a line, from reading as a heading.
HEADING = re.compile(r"#+\s+(.*)")
STEP_NUMBER = re.compile(r"\d+\.\s+")
VERIFY = re.compile(r"\s*(?:→|->)\s*verify:\s*")
# A plain check is a list item with no indent; an indented one is the builder's how-to.
CHECK = re.compile(r"(?:[-*]|\d+\.)\s+(.*)")
# A file ending: a dot and 2 to 5 letters or digits, first a letter.
FILE_ENDING = re.compile(r"\.[A-Za-z][A-Za-z0-9]{1,4}$")
FILE_KIND = re.compile(r"\b(?:(create|created|new|add|added)|change|changed|modify|modified|update|updated|edit|edited)\b",
                       re.IGNORECASE)
# A backticked span, with the first word of a bracket that directly follows it.
TICKED = re.compile(r"`([^`]+)`(?=(?:\s*\(\s*(\w+))?)")

STATIC = {
    "/": ("index.html", "text/html; charset=utf-8"),
    "/app.js": ("app.js", "text/javascript; charset=utf-8"),
    "/style.css": ("style.css", "text/css; charset=utf-8"),
}
EVENT_STREAM = "text/event-stream"
SECURITY_HEADERS = (
    ("X-Content-Type-Options", "nosniff"),
    ("X-Frame-Options", "DENY"),
    ("Referrer-Policy", "no-referrer"),
    ("Cache-Control", "no-store"),
    ("Content-Security-Policy",
     "default-src 'none'; script-src 'self'; style-src 'self'; "
     "connect-src 'self'; base-uri 'none'; form-action 'none'"),
)

Request = namedtuple("Request", "method path host origin content_type body")
# body None means "hold this connection open": only the adapter can do that.
Response = namedtuple("Response", "status content_type body")


def plugin_version():
    with open(os.path.join(PLUGIN_ROOT, ".claude-plugin", "plugin.json"), encoding="utf-8") as f:
        return json.load(f)["version"]


def number(text):
    # isdigit alone also says yes to "²", which int() refuses.
    return int(text) if text.isascii() and text.isdigit() else 0


def new_project(name, path, epics=0, tasks=0, error=""):
    return {"name": name, "path": path, "epics": epics, "tasks": tasks,
            "older": 0, "error": error, "cards": []}


def new_card(fields):
    card = dict(zip(CARD_FIELDS, fields))
    if not card["by"]:
        # A record with no "by" field: an idea with no task was always movable by hand.
        hand = not card["task"] and card["column"] in MOVES
        card["by"] = "hand" if hand else "work"
    return dict(card, next=None, waves=[], session=None)


def add_detail(card, kind, f):
    """Put a NEXT, WAVE, SESSION or CLOUD record, less its id, on a card."""
    if kind == "NEXT":
        card["next"] = {"key": f[0], "text": f[1]}
    elif kind == "WAVE":
        card["waves"].append({"n": number(f[0]), "done": number(f[1]), "total": number(f[2]),
                              "title": f[3]})
    elif kind == "SESSION":
        card["session"] = {"id": f[0], "path": f[1]}
    elif kind == "CLOUD" and CLOUD_ID.fullmatch(f[0]):
        # Only a card handed to the cloud has the key at all.
        card["cloud"] = {"id": f[0], "url": f[1], "date": f[2]}


def parse_records(text):
    projects = []
    current = None
    for line in text.split("\n"):
        kind, *rest = line.split("\t")
        f = rest + [""] * len(CARD_FIELDS)
        if kind == "META":
            current = new_project(f[0], f[1], number(f[2]), number(f[3]))
            projects.append(current)
        elif kind == "ERROR":
            projects.append(new_project(os.path.basename(f[0].rstrip("/")), f[0], error=f[1]))
            current = None
        elif kind == "CARD" and current:
            current["cards"].append(new_card(f))
        elif kind in ("NEXT", "WAVE", "SESSION", "CLOUD") and current and current["cards"]:
            card = current["cards"][-1]
            if f[0] == card["id"]:
                add_detail(card, kind, f[1:])
        elif kind == "OLDER" and current:
            current["older"] = number(f[0])
    return projects


def shape_blocks(lines):
    """A section's source lines as paragraphs and lists. The files are wrapped
    by hand, so a line end means nothing by itself."""
    blocks = []
    running = False  # may the next line continue the last paragraph or item?

    def item(text):
        if not blocks or blocks[-1]["kind"] != "list":
            blocks.append({"kind": "list", "items": []})
        blocks[-1]["items"].append(text)

    for at, line in enumerate(lines):
        listed_as = LIST_ITEM.match(line)
        heading = HEADING.match(line)
        if not line.strip():
            running = False
            continue
        if TABLE_ROW.match(line):
            # The separator, and the header row above it, carry no content.
            if TABLE_SEPARATOR.fullmatch(line) or (
                    at + 1 < len(lines) and TABLE_SEPARATOR.fullmatch(lines[at + 1])):
                running = False
                continue
            cells = [cell.strip() for cell in line.strip().split("|")]
            item(" · ".join(cell for cell in cells if cell))
        elif listed_as:
            item(listed_as.group(1).strip())
        elif heading:
            words = heading.group(1).replace("**", "").strip()
            blocks.append({"kind": "text", "text": "**%s**" % words})
            running = False
            continue
        elif not running or line.startswith("**"):
            blocks.append({"kind": "text", "text": line.strip()})
        elif blocks[-1]["kind"] == "list":
            blocks[-1]["items"][-1] += " " + line.strip()
        else:
            blocks[-1]["text"] += " " + line.strip()
        running = True
    return blocks


def shape_step(done, text):
    """A plan's step apart from its build note and its verify clause."""
    number = STEP_NUMBER.match(text)
    number = number.group() if number else ""
    rest, note, depth = text[len(number):], "", 0
    if rest.startswith("("):
        for at, char in enumerate(rest):
            depth += {"(": 1, ")": -1}.get(char, 0)
            if not depth:
                note, rest = rest[1:at], rest[at + 1:].lstrip()
                break
    rest, verify = (VERIFY.split(rest, maxsplit=1) + [""])[:2]
    return {"done": done, "text": (number + rest).rstrip(), "verify": verify, "note": note}


def plain_checks(lines):
    """The test plan's top-level list items, without what is indented as a list under them."""
    checks, running = [], False
    for line in lines:
        line = line.rstrip()
        item = CHECK.match(line)
        if item:
            checks.append(item.group(1))
            running = True
        elif running and line[:1].isspace() and not LIST_ITEM.match(line) and not TABLE_ROW.match(line):
            checks[-1] += " " + line.strip()
        else:
            running = False
    return checks


def path_in(word):
    """The path a word names, or "" when it names none."""
    word = word.lstrip("`([{\"'").rstrip("`.,;:!?)]}\"'")
    if word.startswith("**") and word.endswith("**"):
        word = word[2:-2].strip("`")
    if not any(char.isalnum() for char in word):
        return ""
    return word if "/" in word or FILE_ENDING.search(word) else ""


def paths_in(text):
    return [path for path in map(path_in, re.split(r"[\s,]+", text)) if path]


def plan_files(blocks):
    """Each file the plan's rows name, once, with whether the row says new or changed.
    A section written as prose has no rows, so its backticks are read instead."""
    files = {}
    for row in (item for block in blocks if block["kind"] == "list" for item in block["items"]):
        cell, cells, _ = row.partition(" · ")
        if cells:
            paths = paths_in(cell)
        else:
            paths = paths_in(" ".join(re.findall(r"`([^`]+)`", row))) or paths_in(row)[:1]
        # A path such as new.js must not decide the kind.
        said = FILE_KIND.search(" ".join(word for word in re.split(r"[\s,]+", row) if not path_in(word)))
        kind = "" if not said else "new" if said.group(1) else "changed"
        for path in paths:
            files.setdefault(path, kind)
    if not files:
        for text in (block["text"] for block in blocks if block["kind"] == "text"):
            for ticked, first in TICKED.findall(text):
                said = FILE_KIND.fullmatch(first)
                kind = "" if not said else "new" if said.group(1) else "changed"
                for path in paths_in(ticked):
                    files.setdefault(path, kind)
    return [{"path": path, "kind": kind} for path, kind in files.items()]


def parse_card(text):
    """The records of `se board card` as the panel's JSON."""
    card = dict.fromkeys(CARD_FIELDS + ("title",), "")
    card.update(next=None, session=None, pr=None, link=None, idea=[], tasks=[], waves=[],
                steps=[], plain=[], checks=[], files=[], filesText=[], tests=[], decisions=[], docs=[],
                testFiles=[])
    lists = {"IDEA": "idea", "PLAIN": "plain", "FILES": "filesText", "TEST": "tests", "DOC": "docs",
             "TESTFILE": "testFiles"}
    wave_steps, decisions = {}, {}
    for line in text.split("\n"):
        kind, *rest = line.split("\t")
        f = rest + [""] * len(CARD_FIELDS)
        if kind == "CARD":
            card.update(zip(CARD_FIELDS, f))
        elif kind in ("NEXT", "SESSION", "CLOUD"):
            add_detail(card, kind, f[1:])
        elif kind == "WAVE":
            add_detail(card, kind, f[1:])
            wave = card["waves"][-1]
            wave["steps"] = wave_steps[wave["n"]] = []
        elif kind == "STEP":
            # A step outside every wave has no wave number; 0 is a real wave.
            steps = wave_steps.get(number(f[0]), card["steps"]) if f[0] else card["steps"]
            steps.append(shape_step(f[1] == "x", f[2]))
        elif kind == "TITLE":
            card["title"] = f[0]
        elif kind in lists:
            card[lists[kind]].append(f[0])
        elif kind == "TASK":
            card["tasks"].append(dict(zip(("id", "task", "column", "note"), f)))
        elif kind == "PR":
            card["pr"] = {"number": number(f[0]), "state": f[1], "url": f[2]}
        elif kind == "LINK":
            card["link"] = f[0]
        elif kind == "DECISION":
            decisions[f[0]] = {"path": f[0], "title": f[1], "text": []}
            card["decisions"].append(decisions[f[0]])
        elif kind == "DTEXT" and f[0] in decisions:
            decisions[f[0]]["text"].append(f[1])
    # Only a plan with plain words is written with its checks apart from the how-to.
    if card["plain"]:
        card["checks"] = plain_checks(card["tests"])
    for name in ("idea", "plain", "filesText", "tests"):
        card[name] = shape_blocks(card[name])
    card["files"] = plan_files(card["filesText"])
    for decision in card["decisions"]:
        decision["text"] = shape_blocks(decision["text"])
    return card


def run_read(se, args, cwd):
    """Run one `se board` read; return (records, "") or (None, why it failed)."""
    try:
        # Its own process group: on timeout the git and gh children must die too,
        # or they keep the pipes open and the wait never ends.
        proc = subprocess.Popen(
            [se, "board"] + args, cwd=cwd,
            stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
            start_new_session=True)
        try:
            out, err = proc.communicate(timeout=RUN_TIMEOUT_SECONDS)
        except subprocess.TimeoutExpired:
            os.killpg(proc.pid, signal.SIGKILL)
            proc.communicate()
            return None, "se board took longer than %d seconds" % RUN_TIMEOUT_SECONDS
    except OSError as e:
        return None, "could not run se: %s" % e
    if proc.returncode != 0:
        return None, why_failed(err, proc.returncode)
    return out.decode("utf-8", "replace"), ""


def why_failed(stderr, status):
    lines = stderr.decode("utf-8", "replace").strip().split("\n")
    return lines[-1] or "se board exited with status %d" % status


def run_write(se, project, args):
    """Run one `se board` change inside a project; return "" or why it was refused."""
    try:
        done = subprocess.run(
            [se, "board"] + args, cwd=project, stdin=subprocess.DEVNULL,
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=WRITE_TIMEOUT_SECONDS)
    except (OSError, subprocess.TimeoutExpired) as e:
        return "could not run se: %s" % e
    return why_failed(done.stderr, done.returncode) if done.returncode else ""


class Context:
    def __init__(self, port, se, version):
        self.port = port
        self.se = se
        self.version = version
        self.pages = 0
        self.pages_lock = threading.Lock()
        self._data_lock = threading.Lock()
        self._data = None
        self._data_at = 0.0
        self.write_lock = threading.Lock()

    def count_page(self, delta):
        with self.pages_lock:
            self.pages += delta

    def data(self):
        with self._data_lock:
            if self._data is None or time.monotonic() - self._data_at >= CACHE_SECONDS:
                records, error = run_read(self.se, ["--all", "--records"], os.path.expanduser("~"))
                now = datetime.now().isoformat(timespec="seconds")
                if records is not None:
                    self._data = {"read_at": now, "error": "", "projects": parse_records(records)}
                else:
                    # read_at stays that of the projects shown, so stale data never looks fresh.
                    last = self._data or {"read_at": now, "projects": []}
                    self._data = dict(last, error=error)
                self._data_at = time.monotonic()
            return self._data

    def forget(self):
        """Make the next read a fresh one: a change must show at once."""
        with self._data_lock:
            self._data_at = float("-inf")


def reply(status, payload):
    return Response(status, "application/json", json.dumps(payload).encode("utf-8"))


def listed(ctx, project):
    # Only a project the board already shows: the page never names a folder of its own.
    return project in [p["path"] for p in ctx.data()["projects"] if not p["error"]]


def is_card_id(value):
    return isinstance(value, str) and CARD_ID.fullmatch(value) is not None


def is_place(value):
    # type() rather than isinstance: true is not a place.
    return type(value) is int and 1 <= value <= 999


def change(request, ctx, path, hosts):
    """The page's changes. Everything else about a card is worked out, not set."""
    # Any site's page can post to this port, but none can fake where it came from.
    if request.origin not in ["http://" + host for host in hosts]:
        return reply(403, {"error": "wrong origin"})
    if request.content_type.split(";")[0].strip().lower() != "application/json":
        return reply(415, {"error": "send JSON"})
    try:
        body = json.loads(request.body.decode("utf-8"))
    except ValueError:
        body = None
    if not isinstance(body, dict):
        return reply(400, {"error": "not a JSON object"})
    project = body.get("project")
    if not listed(ctx, project):
        return reply(400, {"error": "unknown project"})
    if path == "/add":
        text = body.get("text")
        text = " ".join(text.split()) if isinstance(text, str) else ""
        # A control character or half a character cannot be handed to a command.
        if not text or len(text) > MAX_IDEA_CHARS or not text.isprintable():
            return reply(400, {"error": "an idea is 1 to %d characters" % MAX_IDEA_CHARS})
        details = body.get("details", "")
        lines = details.replace("\r", "").split("\n") if isinstance(details, str) else None
        if lines is None or len(details) > MAX_DETAILS_CHARS or not all(l.isprintable() for l in lines):
            return reply(400, {"error": "details are at most %d characters" % MAX_DETAILS_CHARS})
        # After "--" every word is the idea, so its text can never be read as an option.
        args = ["add", "--details", "\n".join(lines), "--", text]
        if not details.strip():
            args = ["add", "--", text]
        runs = [args]
    elif path == "/rank":
        card_id, place = body.get("id"), body.get("place")
        if not is_card_id(card_id):
            return reply(400, {"error": "not a card id"})
        if not is_place(place):
            return reply(400, {"error": BAD_PLACE})
        runs = [["rank", card_id, str(place)]]
    else:
        epic, to = body.get("epic"), body.get("to")
        if (not isinstance(epic, str) or not EPIC_NAME.fullmatch(epic)
                or not isinstance(to, str) or to not in MOVES):
            return reply(400, {"error": "only an idea can be moved, and only to or from Prioritised"})
        if "place" in body and not is_place(body["place"]):
            return reply(400, {"error": BAD_PLACE})
        runs = [[MOVES[to], epic]]
        if to == "prioritised" and "place" in body:
            runs.append(["rank", epic, str(body["place"])])
    with ctx.write_lock:
        for args in runs:
            error = run_write(ctx.se, project, args)
            if error:
                return reply(400, {"error": error})
            # Forgotten after each step: a later refusal does not undo an earlier one.
            ctx.forget()
    return reply(200, {"ok": True})


def show_card(request, ctx):
    query = parse_qs(request.path.partition("?")[2])
    project, card_id = query.get("project", [""])[0], query.get("id", [""])[0]
    if not listed(ctx, project):
        return reply(400, {"error": "unknown project"})
    if not is_card_id(card_id):
        return reply(400, {"error": "not a card id"})
    records, error = run_read(ctx.se, ["card", "--records", card_id], project)
    if records is None:
        return reply(400, {"error": error})
    return reply(200, parse_card(records))


def handle(request, ctx):
    # A site that points its own name at 127.0.0.1 would otherwise read the board.
    hosts = ("127.0.0.1:%d" % ctx.port, "localhost:%d" % ctx.port)
    if request.host not in hosts:
        return reply(403, {"error": "wrong host"})
    path = request.path.split("?", 1)[0]
    if request.method == "POST" and path in ("/add", "/move", "/rank"):
        return change(request, ctx, path, hosts)
    if request.method != "GET":
        return reply(405, {"error": "not allowed"})
    if path == "/ping":
        return reply(200, {"app": "se-board", "version": ctx.version,
                           "pid": os.getpid(), "pages": ctx.pages, "root": PLUGIN_ROOT})
    if path == "/data":
        return reply(200, ctx.data())
    if path == "/card":
        return show_card(request, ctx)
    if path == "/events":
        return Response(200, EVENT_STREAM, None)
    if path in STATIC:
        name, content_type = STATIC[path]
        with open(os.path.join(BOARD_DIR, name), "rb") as f:
            return Response(200, content_type, f.read())
    return reply(404, {"error": "not found"})


class Handler(BaseHTTPRequestHandler):
    def __getattr__(self, name):
        # Every method reaches handle(), so all of them get 405 rather than 501.
        if name.startswith("do_"):
            return self.serve
        raise AttributeError(name)

    def serve(self):
        ctx = self.server.ctx
        length = number(self.headers.get("Content-Length", ""))
        if length > MAX_BODY_BYTES:
            response = reply(413, {"error": "too large"})
        else:
            body = self.rfile.read(length) if self.command == "POST" else b""
            response = handle(Request(
                self.command, self.path, self.headers.get("Host", ""),
                self.headers.get("Origin", ""), self.headers.get("Content-Type", ""), body), ctx)
        self.send_response(response.status)
        self.send_header("Content-Type", response.content_type)
        if response.body is None:
            self.stream(ctx)
            return
        self.send_header("Content-Length", str(len(response.body)))
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(response.body)

    def stream(self, ctx):
        # Counted before the headers leave, so a connected page is never uncounted.
        ctx.count_page(1)
        try:
            self.end_headers()
            # A window that outlives the server must be back before `open` looks for it.
            self.wfile.write(b"retry: 1000\n: hello\n\n")
            while True:
                # Watching for the close notices a gone page at once; a failed
                # write alone can take two ping intervals.
                if select.select([self.connection], [], [], PING_SECONDS)[0]:
                    if not self.connection.recv(1024):
                        break
                else:
                    self.wfile.write(b": ping\n\n")
        except OSError:
            pass
        finally:
            ctx.count_page(-1)

    def end_headers(self):
        for name, value in SECURITY_HEADERS:
            self.send_header(name, value)
        super().end_headers()

    def log_message(self, format, *args):
        pass


class Server(ThreadingHTTPServer):
    daemon_threads = True
    # Open event streams never end by themselves; shutting down must not wait for them.
    block_on_close = False


def main():
    version = plugin_version()
    parser = argparse.ArgumentParser(description="The se project board server.")
    parser.add_argument("--port", type=int, default=7373)
    parser.add_argument("--se", default=os.path.join(PLUGIN_ROOT, "scripts", "se"))
    parser.add_argument("--version", action="version", version=version)
    args = parser.parse_args()
    # The port is the lock: a second board cannot bind, so there is never a second one.
    try:
        server = Server(("127.0.0.1", args.port), Handler)
    except OSError as e:
        if e.errno != errno.EADDRINUSE:
            raise
        print("se board: port %d is already in use" % args.port, file=sys.stderr)
        sys.exit(3)
    server.ctx = Context(args.port, os.path.abspath(args.se), version)
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
    server.serve_forever()


if __name__ == "__main__":
    main()
