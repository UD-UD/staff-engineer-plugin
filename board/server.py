#!/usr/bin/env python3
"""The one local project board: page, data, events, ping, and the two changes
the page may make (a new idea, and an idea's priority)."""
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


def parse_records(text):
    projects = []
    current = None
    for line in text.split("\n"):
        kind, *rest = line.split("\t")
        f = rest + [""] * 4
        if kind == "META":
            current = new_project(f[0], f[1], number(f[2]), number(f[3]))
            projects.append(current)
        elif kind == "ERROR":
            projects.append(new_project(os.path.basename(f[0].rstrip("/")), f[0], error=f[1]))
            current = None
        elif kind == "CARD" and current:
            current["cards"].append(dict(zip(("column", "epic", "task", "note"), f)))
        elif kind == "OLDER" and current:
            current["older"] = number(f[0])
    return projects


def run_se(se):
    """Return (records, "") or (None, why it failed)."""
    try:
        # Its own process group: on timeout the git and gh children must die too,
        # or they keep the pipes open and the wait never ends.
        proc = subprocess.Popen(
            [se, "board", "--all", "--records"], cwd=os.path.expanduser("~"),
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
                records, error = run_se(self.se)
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


def change(request, ctx, path, hosts):
    """The page's two changes. Everything else about a card is worked out, not set."""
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
    # Only a project the board already shows: the page never names a folder of its own.
    project = body.get("project")
    if project not in [p["path"] for p in ctx.data()["projects"] if not p["error"]]:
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
    else:
        epic, to = body.get("epic"), body.get("to")
        if (not isinstance(epic, str) or not EPIC_NAME.fullmatch(epic)
                or not isinstance(to, str) or to not in MOVES):
            return reply(400, {"error": "only an idea can be moved, and only to or from Prioritised"})
        args = [MOVES[to], epic]
    with ctx.write_lock:
        error = run_write(ctx.se, project, args)
    if error:
        return reply(400, {"error": error})
    ctx.forget()
    return reply(200, {"ok": True})


def handle(request, ctx):
    # A site that points its own name at 127.0.0.1 would otherwise read the board.
    hosts = ("127.0.0.1:%d" % ctx.port, "localhost:%d" % ctx.port)
    if request.host not in hosts:
        return reply(403, {"error": "wrong host"})
    path = request.path.split("?", 1)[0]
    if request.method == "POST" and path in ("/add", "/move"):
        return change(request, ctx, path, hosts)
    if request.method != "GET":
        return reply(405, {"error": "not allowed"})
    if path == "/ping":
        return reply(200, {"app": "se-board", "version": ctx.version,
                           "pid": os.getpid(), "pages": ctx.pages, "root": PLUGIN_ROOT})
    if path == "/data":
        return reply(200, ctx.data())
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
