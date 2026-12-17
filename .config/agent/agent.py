#!/usr/bin/env python3
"""
agent.py — local "manager" agent: Ollama LLM + tools + optional voice.

    agent                       text REPL (works over SSH)
    agent "restart quickshell"  one request, then exit
    agent --chat ["…"]          plain chat, no tools (streamed)
    agent --model NAME          any of the above with another model
    agent --models              list pulled models
    agent --voice               wake word -> speech -> agent -> speech
    agent --fetch-voice         download the voice models (only on request)
    agent --voice-debug         live mic level + wake-word score (--device N, --threshold X)
    agent --devices             list audio inputs
    agent --ptt                 push-to-talk: wake the running `agent --voice` (keybind)
    agent -f FILE ["question"]  attach a PDF/image/text file (repeatable)
    agent --index               index [knowledge] folders for search_notes (embeddings)
    agent --check [--voice]     health check (Ollama, model, tool call, voice libs)

REPL: /model NAME, /models, /chat, /tools, /clear.

Run through ~/.local/bin/agent (venv + CUDA lib path). Config:
~/.config/agent/config.toml, overrides in ~/.config/agent/local.toml.

Tools: read_file, list_dir, edit_file, write_file (dotfiles roots only),
run_command (argv whitelist, no shell), shell (any bash, keyboard y/N every
time), remote_command (whitelist, other machine over SSH/Tailscale),
claude_code (`claude -p` headless coding job), open_url, launch_app, music,
ui (QuickShell panels), theme, desktop (workspaces, volume, brightness, power,
lock), look_at_screen, timer, memory, web_search.

Guardrails, enforced here, not by the model:
  * paths: resolved (symlinks followed) and checked against [files] roots/deny
  * commands: argv prefix must be in [commands].safe or .confirm; else refused
  * confirm tier, every file write and every Claude Code job: y/N first.
    No TTY and no voice -> refused (a cron/script run can't approve).
  * every tool call -> ~/.local/state/agent/actions.jsonl; file writes back up
    the old version to ~/.local/state/agent/backups/ first.
"""

from __future__ import annotations

import argparse
import atexit
import datetime as dt
import difflib
import fnmatch
import functools
import json
import os
import re
import shlex
import shutil
import subprocess
import sys
import time
import tomllib
from contextlib import closing
from pathlib import Path

HOME = Path.home()
CFG_DIR = Path(os.environ.get("AGENT_CONFIG_DIR", HOME / ".config/agent"))
OUT_LIMIT = 12_000  # chars of tool output handed back to the model


# =============================================================================
# Config
# =============================================================================
def _merge(base: dict, over: dict) -> dict:
    for k, v in over.items():
        if isinstance(v, dict) and isinstance(base.get(k), dict):
            _merge(base[k], v)
        else:
            base[k] = v
    return base


def load_config() -> dict:
    with open(CFG_DIR / "config.toml", "rb") as f:
        cfg = tomllib.load(f)
    local = CFG_DIR / "local.toml"
    if local.exists():
        with open(local, "rb") as f:
            _merge(cfg, tomllib.load(f))
    return cfg


def xpath(p: str) -> Path:
    """Expand ~ and resolve symlinks, so a link can't escape the roots."""
    return Path(os.path.expanduser(p)).resolve()


def clip(s: str, n: int = OUT_LIMIT) -> str:
    return s if len(s) <= n else s[: n // 2] + f"\n…[{len(s) - n} chars cut]…\n" + s[-n // 2:]


# =============================================================================
# Action log
# =============================================================================
class ActionLog:
    def __init__(self, cfg: dict):
        self.dir = xpath(cfg["log"]["dir"])
        (self.dir / "backups").mkdir(parents=True, exist_ok=True)
        self.path = self.dir / "actions.jsonl"

    def write(self, **rec):
        rec = {"ts": dt.datetime.now().isoformat(timespec="seconds"), **rec}
        if isinstance(rec.get("output"), str):
            rec["output"] = rec["output"][:2000]
        with open(self.path, "a") as f:
            f.write(json.dumps(rec, default=str) + "\n")

    def backup(self, path: Path) -> Path | None:
        if not path.exists():
            return None
        stamp = dt.datetime.now().strftime("%Y%m%d-%H%M%S")
        dst = self.dir / "backups" / stamp / path.relative_to(path.anchor)
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(path, dst)
        return dst


# =============================================================================
# Guard: paths, command whitelist, confirmation
# =============================================================================
class Refused(Exception):
    pass


class Guard:
    def __init__(self, cfg: dict, confirm_fn):
        self.roots = [xpath(r) for r in cfg["files"]["roots"]]
        # read-only extras: documents the user hands over (read_file, list_dir, read_document)
        self.read_roots = [xpath(r) for r in cfg["files"].get("read_roots", [])]
        self.deny = [os.path.expanduser(d) for d in cfg["files"]["deny"]]
        c = cfg["commands"]
        self.safe = [shlex.split(x) for x in c["safe"]]
        self.confirm_list = [shlex.split(x) for x in c["confirm"]]
        self.deny_args = c.get("deny_args", [])
        self.claude_dirs = [xpath(d) for d in cfg["claude"]["workdirs"]]
        self.confirm_fn = confirm_fn

    # --- paths ---------------------------------------------------------------
    def path(self, p: str, read: bool = False) -> Path:
        rp = xpath(p)
        roots = self.roots + (self.read_roots if read else [])
        if not any(rp == r or r in rp.parents for r in roots):
            raise Refused(f"{rp} is outside the allowed roots" + ("" if read else " for writing"))
        s = str(rp)
        for pat in self.deny:
            if fnmatch.fnmatch(s, pat) or fnmatch.fnmatch(s, pat.rstrip("/*")):
                raise Refused(f"{rp} is on the deny list")
        return rp

    def workdir(self, p: str) -> Path:
        """Allowed Claude Code cwd. May not exist yet (created after the confirm)."""
        rp = xpath(p)
        if not any(rp == r or r in rp.parents for r in self.claude_dirs):
            allowed = ", ".join(str(d) for d in self.claude_dirs)
            raise Refused(f"Claude Code workdir {rp} is not under [claude].workdirs ({allowed})")
        if rp.exists() and not rp.is_dir():
            raise Refused(f"{rp} exists and is not a directory")
        return rp

    # --- commands --------------------------------------------------------------
    def classify(self, argv: list[str]) -> str:
        """'safe' | 'confirm'; raises Refused otherwise."""
        if not argv:
            raise Refused("empty command")
        for a in argv:
            if any(fnmatch.fnmatch(a, pat) for pat in self.deny_args):
                raise Refused(f"argument {a!r} is denied")

        def match(lst):
            return any(argv[: len(p)] == p for p in lst)

        # confirm wins over safe when both match (longer, riskier prefix)
        if match(self.confirm_list):
            return "confirm"
        if match(self.safe):
            return "safe"
        raise Refused(f"`{shlex.join(argv)}` is not whitelisted (config.toml [commands])")

    def ask(self, summary: str) -> bool:
        return self.confirm_fn(summary)


def expand_argv(argv: list[str], remote: bool = False) -> list[str]:
    """`dotfiles ...` -> bare-repo git; ~/.local/bin tools resolved locally."""
    if argv and argv[0] == "dotfiles":
        if remote:  # ssh starts in $HOME
            return ["git", "--git-dir=.dotfiles", "--work-tree=.", *argv[1:]]
        return ["git", f"--git-dir={HOME}/.dotfiles", f"--work-tree={HOME}", *argv[1:]]
    if argv and not remote and not shutil.which(argv[0]):
        local = HOME / ".local/bin" / argv[0]
        if local.exists():
            return [str(local), *argv[1:]]
    return argv


# =============================================================================
# Tools
# =============================================================================
def _fn(name, desc, props, required):
    return {"type": "function", "function": {
        "name": name, "description": desc,
        "parameters": {"type": "object", "properties": props, "required": required}}}


S = {"type": "string"}
# ui panel -> QuickShell IPC call (shell.qml IpcHandler, target "shell")
UI_PANELS = {
    "control_center": ("openMenu", "all"), "wifi": ("openMenu", "wifi"), "volume": ("openMenu", "volume"),
    "battery": ("openMenu", "battery"), "calendar": ("openMenu", "calendar"), "pcinfo": ("openMenu", "pcinfo"),
    "tray": ("openMenu", "tray"), "launcher": ("toggleLauncher",), "clipboard": ("toggleClipboard",),
    "keybinds": ("toggleKeybinds",), "themes": ("toggleThemes",), "bar": ("toggleBar",),
    "overview": None, "close": None,
}
CLOSE_ALL = ("closeMenu", "closeLauncher", "closeKeybinds", "closeClipboard", "closeThemes")
THEME_DIR = HOME / ".config/themes"
# what people say -> power-mode.sh argument
POWER_MODES = {
    "low": "low", "low power": "low", "power saver": "low", "power saving": "low", "saver": "low",
    "eco": "low", "battery": "low", "battery saver": "low", "quiet": "low",
    "balanced": "balanced", "normal": "balanced", "default": "balanced",
    "max": "max", "max power": "max", "maximum": "max", "performance": "max", "high": "max",
    "high performance": "max", "turbo": "max", "extreme": "max",
    "gaming on": "gaming-on", "gaming": "gaming-on", "game": "gaming-on", "game mode": "gaming-on",
    "gaming mode": "gaming-on", "gaming off": "gaming-off",
}
STOP_WORDS = {"stop", "cancel", "never mind", "nevermind", "nothing", "forget it", "stop it", "quiet", "be quiet"}

TOOLS = [
    _fn("read_file", "Read a text file (dotfiles roots only).", {"path": S}, ["path"]),
    _fn("list_dir", "List a directory (dotfiles roots only).", {"path": S}, ["path"]),
    _fn("edit_file", "Replace one exact, unique snippet in a file. Prefer this over write_file for existing files. "
        "The user confirms after seeing the diff.",
        {"path": S, "old": {"type": "string", "description": "exact text, must occur once"}, "new": S},
        ["path", "old", "new"]),
    _fn("write_file", "Create or overwrite a whole file. The user confirms after seeing the diff.",
        {"path": S, "content": S}, ["path", "content"]),
    _fn("run_command", "Run a whitelisted command on this desktop (no shell: no pipes, globs, &&, $VARS). "
        "`dotfiles <git args>` runs git on the dotfiles bare repo.",
        {"command": S}, ["command"]),
    _fn("remote_command", "Run a whitelisted command on the other machine (desktop <-> laptop) over SSH. "
        "Same whitelist.",
        {"command": S}, ["command"]),
    _fn("claude_code", "Hand a coding job to Claude Code (headless). Use for real code changes in a project, "
        "not for small config edits you can do with edit_file. Returns Claude's summary.",
        {"task": {"type": "string", "description": "complete, self-contained instructions"},
         "workdir": {"type": "string", "description": "project directory"}},
        ["task", "workdir"]),
    _fn("open_url", "Open a web page (http/https) in the browser on this machine's screen. "
        "For a site name without a URL, use its homepage, e.g. https://github.com.",
        {"url": S}, ["url"]),
    _fn("launch_app", "Start a desktop app on this machine's screen. Only the names in the system prompt.",
        {"name": S}, ["name"]),
    _fn("music", "Control music (QuickShell music panel: Spotify, YouTube fallback). "
        "play: search and play the best match for `query` (song, artist, album or playlist). "
        "toggle: pause/resume. next, previous. open/close: show/hide the panel. volume: set 0-100.",
        {"action": {"type": "string", "enum": ["play", "toggle", "next", "previous", "open", "close", "volume"]},
         "query": {"type": "string", "description": "for play"},
         "level": {"type": "integer", "description": "for volume, 0-100"}},
        ["action"]),
    _fn("shell", "Run any bash command line (pipes, &&, globs ok) on this machine. The user sees the exact command "
        "and must approve it at the keyboard every time; refused in voice mode. Use run_command instead when the "
        "command is whitelisted.",
        {"command": S}, ["command"]),
    _fn("ui", "Open a QuickShell panel on this screen. control_center, wifi, volume, battery, calendar, pcinfo, "
        "tray: control-center pages. launcher (app launcher), clipboard (history), keybinds (cheat sheet), "
        "themes (theme picker), overview (all workspaces), bar (show/hide the bar). close: close all panels.",
        {"panel": {"type": "string", "enum": list(UI_PANELS)}}, ["panel"]),
    _fn("theme", "Switch the desktop color theme. `name`: a theme from the system prompt, or `next`.",
        {"name": S}, ["name"]),
    _fn("desktop", "Desktop control on this machine. workspace: focus workspace `value`. move_window: move the "
        "active window to workspace `value`. windows: list open windows. volume: output volume `value` 0-100. "
        "mute: toggle output mute. brightness: screen `value` 0-100. power_mode: `value` low|balanced|max|"
        "gaming-on|gaming-off. transparency: window look `value` solid|blur|glass for all windows, or "
        "`window glass` etc. for the focused window only. lock: lock the screen. screen_off: turn displays off.",
        {"action": {"type": "string", "enum": ["workspace", "move_window", "windows", "volume", "mute",
                                               "brightness", "power_mode", "transparency", "lock", "screen_off"]},
         "value": {"type": "string", "description": "number or mode, see action"}},
        ["action"]),
    _fn("look_at_screen", "Take a screenshot of the focused monitor and answer a question about it "
        "(what's on screen, read an error, describe a window).",
        {"question": S}, ["question"]),
    _fn("timer", "Reminders as desktop notifications. set: in `minutes` (may be fractional) or `at` HH:MM "
        "(24 h, next occurrence), with `message`. list: pending ones. cancel: `id` from list, or all.",
        {"action": {"type": "string", "enum": ["set", "list", "cancel"]},
         "minutes": {"type": "number"}, "at": {"type": "string", "description": "HH:MM"},
         "message": S, "id": {"type": "string", "description": "for cancel: an id from list, or all"}},
        ["action"]),
    _fn("memory", "Long-term notes about the user and their setup; the relevant ones are shown to you each turn. "
        "add: save `text` (one short fact or preference, only when the user asks you to remember something "
        "or states a lasting preference). remove: delete the note containing `text`. list: show all notes. "
        "search: notes related to `text` by meaning.",
        {"action": {"type": "string", "enum": ["add", "remove", "list", "search"]}, "text": S}, ["action"]),
    _fn("search_notes", "Search the user's own notes and documents (the [knowledge] folders) by meaning. Returns "
        "matching passages with file and line; read_document/read_file for more.",
        {"query": S}, ["query"]),
    _fn("python", "Run Python 3 code in a sandbox (no network, no access to the user's files, 30 s, numpy available) "
        "for math, unit conversions, dates and data crunching. Print the results you need.",
        {"code": S}, ["code"]),
    _fn("read_document", "Read a file the user points to: PDF (text), image (described or answered by the vision "
        "model, OCR fallback), or text/code. Optional `question` focuses the image description.",
        {"path": S, "question": S}, ["path"]),
    _fn("research", "Research a question on the web: several searches, reads the top pages, returns an answer "
        "with numbered citations and the source list. Slower than web_search (~30-60 s); use it when the user "
        "asks to research/compare/look into something, or a quick search is not enough.",
        {"question": S}, ["question"]),
    _fn("delegate", "Hand a self-contained sub-task to a helper agent with a fresh, empty context and the same "
        "tools (except delegate). Use for big or noisy jobs (read many files, long research, step-by-step "
        "investigation) so this conversation stays short. The task must include every detail the helper needs; "
        "it returns the helper's final answer.",
        {"task": {"type": "string", "description": "complete instructions and what to report back"}}, ["task"]),
    _fn("web_search", "Search the web (DuckDuckGo). Returns titles, URLs and snippets. For facts that may be "
        "recent or that you don't know.",
        {"query": S}, ["query"]),
]


def tool_list(cfg: dict, exclude=()) -> list:
    off = set(exclude)
    if not cfg.get("web", {}).get("search", True):
        off |= {"web_search", "research"}
    if not cfg.get("shell", {}).get("enabled", True):
        off.add("shell")
    if not (cfg.get("embeddings", {}).get("model") and cfg.get("knowledge", {}).get("folders")):
        off.add("search_notes")
    hub = mcp_hub(cfg)
    return [t for t in TOOLS if t["function"]["name"] not in off] + (hub.schemas() if hub else [])


SESSION_KEYS = ("WAYLAND_DISPLAY", "HYPRLAND_INSTANCE_SIGNATURE", "XDG_RUNTIME_DIR", "DBUS_SESSION_BUS_ADDRESS",
                "DOTFILES_UWSM")


@functools.lru_cache(maxsize=1)
def _session_vars() -> tuple:
    try:
        out = subprocess.run(["systemctl", "--user", "show-environment"], capture_output=True,
                             text=True, timeout=5).stdout
    except Exception:
        return ()
    return tuple((k, v) for k, _, v in (ln.partition("=") for ln in out.splitlines()) if k in SESSION_KEYS)


def session_env() -> dict:
    """This process's env plus the graphical session's (from the systemd user
    manager), so grim, notify-send, wpctl and hyprctl reach the desktop even
    when the agent runs over SSH."""
    env = dict(os.environ)
    for k, v in _session_vars():
        if not env.get(k):
            env[k] = v
    return env


def uwsm_session() -> bool:
    """hypr/session.lua exports DOTFILES_UWSM=1 to the systemd user manager
    when the session runs under uwsm; read it there, since this process may
    be an SSH login without the session's environment."""
    return session_env().get("DOTFILES_UWSM") == "1"


def bar_reset():
    if _last_state not in (None, "idle"):
        bar_state("idle")


def theme_ids() -> list[str]:
    return sorted(p.stem for p in THEME_DIR.glob("*.json"))


def _norm(s: str) -> str:
    return "".join(c for c in s.lower() if c.isalnum())


_last_state = None


def bar_state(state: str):
    """QuickShell bar indicator (shell.qml agentState): idle | listening |
    recording | thinking | speaking. Fire-and-forget; no QuickShell, no-op."""
    global _last_state
    if state == _last_state or not shutil.which("quickshell"):
        return
    _last_state = state
    try:
        subprocess.Popen(["quickshell", "ipc", "call", "shell", "agentState", state], stdin=subprocess.DEVNULL,
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, env=session_env())
    except Exception:
        pass


def sandbox_argv(bwrap: str) -> list[str]:
    """bubblewrap: read-only system, empty $HOME//tmp//run, no network, no
    other namespaces; only the Python install itself is mapped back in."""
    pys = sorted({str(Path(p).resolve()) for p in (sys.prefix, sys.base_prefix, sys.exec_prefix)})
    argv = [bwrap, "--ro-bind", "/", "/", "--dev", "/dev", "--proc", "/proc",
            "--tmpfs", "/tmp", "--tmpfs", "/run", "--tmpfs", "/home", "--tmpfs", "/root",
            "--tmpfs", "/mnt", "--tmpfs", "/media", "--tmpfs", "/var"]
    for p in pys:
        argv += ["--ro-bind", p, p]
    return argv + ["--unshare-all", "--die-with-parent", "--new-session", "--clearenv",
                   "--setenv", "HOME", "/tmp", "--setenv", "PATH", "/usr/bin", "--setenv", "LANG", "C.UTF-8",
                   "--chdir", "/tmp", sys.executable, "-I", "-"]


def sandbox_prelude(sb: dict) -> str:
    mem = int(sb.get("memory_mb", 2048)) * 2**20
    cpu = int(sb.get("timeout", 30))
    return (f"import resource as _r\n_r.setrlimit(_r.RLIMIT_AS, ({mem}, {mem}))\n"
            f"_r.setrlimit(_r.RLIMIT_CPU, ({cpu}, {cpu}))\ndel _r\n")


def fetch_text(url: str, limit: int, timeout: float = 10) -> str:
    """Readable text of a web page (HTML only), at most `limit` chars."""
    import urllib.request
    from urllib.parse import urlsplit
    if urlsplit(url).scheme not in ("http", "https"):
        return ""
    req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0 (X11; Linux x86_64) local-agent"})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        if "html" not in (r.headers.get("Content-Type") or "html"):
            return ""
        raw = r.read(3_000_000)
        charset = r.headers.get_content_charset() or "utf-8"
    import lxml.html  # ddgs dependency
    doc = lxml.html.fromstring(raw.decode(charset, errors="replace"))
    for bad in doc.xpath("//script|//style|//noscript|//nav|//footer|//header|//form|//aside"):
        bad.drop_tree()
    main = doc.xpath("//article|//main") or [doc]
    text = " ".join(main[0].text_content().split())
    return text[:limit]


def llm_once(cfg: dict, system: str, user: str, model: str | None = None) -> str:
    """One model call with a fresh context (no tools, no history)."""
    import ollama
    llm = cfg["llm"]
    r = ollama.Client(host=llm["host"]).chat(model=model or llm["model"], think=False, options=llm_options(cfg),
                                             messages=[{"role": "system", "content": system},
                                                       {"role": "user", "content": user}])
    return (r.message.content or "").strip()


def research(cfg: dict, question: str, note=lambda m: None) -> str:
    """Research mode: model writes queries -> DuckDuckGo -> read top pages ->
    model answers from those pages only, citing [n]. Each model call starts
    fresh, so the conversation's context isn't filled with page text."""
    from concurrent.futures import ThreadPoolExecutor

    from ddgs import DDGS
    rc = cfg.get("research", {})
    nq, npages, per = int(rc.get("queries", 3)), int(rc.get("pages", 5)), int(rc.get("chars_per_page", 4000))
    qs = llm_once(cfg, "Write web search queries. Output only the queries, one per line, no numbering.",
                  f"Up to {nq} different short search queries to research: {question}")
    queries = [q.strip(" -*\"'0123456789.") for q in qs.splitlines() if q.strip()][:nq] or [question]
    note("queries: " + " | ".join(queries))
    hits, seen = [], set()
    for q in queries:
        try:
            for r in DDGS().text(q, max_results=6):
                url = r.get("href", "")
                if url and url not in seen:
                    seen.add(url)
                    hits.append(r)
        except Exception as e:
            note(f"search failed for {q!r}: {e}")
    if not hits:
        return "ERROR: no search results"

    def grab(r):
        try:
            return r, fetch_text(r["href"], per)
        except Exception:
            return r, ""
    with ThreadPoolExecutor(max_workers=6) as ex:     # network only; the GPU sees one call at a time
        pages = [(r, t) for r, t in ex.map(grab, hits[: npages * 2]) if len(t) > 300][:npages]
    if not pages:   # sites blocked/JS-only: fall back to the search snippets
        pages = [(r, r.get("body", "")) for r in hits[:npages]]
    note(f"read {len(pages)} pages")
    src = "\n\n".join(f"[{i}] {r.get('title', '')} ({r['href']})\n{t}" for i, (r, t) in enumerate(pages, 1))
    answer = llm_once(cfg, (
        "Answer the question using only the numbered sources. Cite every claim like [1] or [2][3]. If the "
        "sources disagree, say so; if they don't answer it, say what is missing. Be concise."),
        f"Question: {question}\n\nSources:\n{src}")
    refs = "\n".join(f"[{i}] {r.get('title', '')} - {r['href']}" for i, (r, _) in enumerate(pages, 1))
    return f"{answer}\n\nSources:\n{refs}"


# =============================================================================
# Embeddings: meaning search for memory notes and the user's files
# =============================================================================
class Embeddings:
    """Ollama embedding model ([embeddings].model, the user's pick; empty =
    off) + one SQLite file of unit vectors. Brute-force cosine search: fine for
    tens of thousands of chunks, and no extra dependency."""

    def __init__(self, cfg: dict):
        import sqlite3
        self.cfg = cfg
        e = cfg.get("embeddings", {})
        self.model = (e.get("model") or "").strip()
        self.path = xpath(e.get("index", "~/.local/state/agent/index.sqlite"))
        self.path.parent.mkdir(parents=True, exist_ok=True)
        self.db = sqlite3.connect(self.path)
        self.db.executescript("""
            CREATE TABLE IF NOT EXISTS chunks (id INTEGER PRIMARY KEY, kind TEXT, src TEXT, line INTEGER,
                                               text TEXT, model TEXT, vec BLOB);
            CREATE INDEX IF NOT EXISTS chunks_src ON chunks(kind, src);
            CREATE TABLE IF NOT EXISTS files (path TEXT PRIMARY KEY, mtime REAL, model TEXT);""")

    @property
    def on(self) -> bool:
        return bool(self.model)

    def embed(self, texts: list[str]):
        import numpy as np
        import ollama
        if not self.on:
            raise Refused("no embedding model: set [embeddings].model in local.toml (a model you pulled)")
        out = []
        client = ollama.Client(host=self.cfg["llm"]["host"])
        for i in range(0, len(texts), 32):
            out.extend(client.embed(model=self.model, input=texts[i:i + 32]).embeddings)
        v = np.asarray(out, dtype=np.float32)
        return v / (np.linalg.norm(v, axis=1, keepdims=True) + 1e-9)

    def add(self, kind: str, rows: list[tuple[str, int, str]]):
        """rows: (src, line, text)."""
        if not rows:
            return
        vecs = self.embed([t for _, _, t in rows])
        self.db.executemany("INSERT INTO chunks (kind, src, line, text, model, vec) VALUES (?,?,?,?,?,?)",
                            [(kind, s, ln, t, self.model, v.tobytes()) for (s, ln, t), v in zip(rows, vecs)])
        self.db.commit()

    def drop(self, kind: str, src: str | None = None):
        if src is None:
            self.db.execute("DELETE FROM chunks WHERE kind=?", (kind,))
        else:
            self.db.execute("DELETE FROM chunks WHERE kind=? AND src=?", (kind, src))
        self.db.commit()

    def search(self, kind: str, query: str, k: int) -> list[tuple[float, str, int, str]]:
        import numpy as np
        rows = self.db.execute("SELECT src, line, text, vec FROM chunks WHERE kind=? AND model=?",
                               (kind, self.model)).fetchall()
        if not rows:
            return []
        q = self.embed([query])[0]
        m = np.frombuffer(b"".join(r[3] for r in rows), dtype=np.float32).reshape(len(rows), -1)
        if m.shape[1] != q.shape[0]:
            return []
        sims = m @ q
        top = np.argsort(-sims)[:k]
        return [(float(sims[i]), rows[i][0], rows[i][1], rows[i][2]) for i in top]

    # --- memory notes ---------------------------------------------------------------
    def sync_notes(self, notes: list[str]):
        """Keep the 'memory' vectors equal to memory.md (the file stays the truth)."""
        have = {t: m for t, m in self.db.execute("SELECT text, model FROM chunks WHERE kind='memory'")}
        stale = [t for t, m in have.items() if t not in notes or m != self.model]
        for t in stale:
            self.db.execute("DELETE FROM chunks WHERE kind='memory' AND text=?", (t,))
        self.db.commit()
        new = [n for n in notes if n not in have or n in stale]
        self.add("memory", [("memory.md", 0, n) for n in new])

    # --- files (knowledge folders) ---------------------------------------------------
    def index_files(self, files: list[Path], limit: int | None = None, note=lambda m: None) -> tuple[int, int]:
        """Re-embed files whose mtime changed; drop deleted ones. Returns
        (files updated, chunks added). Refused above `limit` new chunks."""
        known = {p: (mt, md) for p, mt, md in self.db.execute("SELECT path, mtime, model FROM files")}
        current = {str(f): f.stat().st_mtime for f in files}
        for gone in set(known) - set(current):
            self.drop("file", gone)
            self.db.execute("DELETE FROM files WHERE path=?", (gone,))
        todo = [f for f in files if known.get(str(f)) != (current[str(f)], self.model)]
        pending = [(f, chunk_file(f)) for f in todo]
        total = sum(len(c) for _, c in pending)
        if limit is not None and total > limit:
            raise Refused(f"{len(todo)} changed files ({total} chunks) need indexing: run `agent --index` first")
        for i, (f, chunks) in enumerate(pending, 1):
            note(f"[{i}/{len(pending)}] {f}")
            self.drop("file", str(f))
            self.add("file", [(str(f), ln, t) for ln, t in chunks])
            self.db.execute("INSERT OR REPLACE INTO files VALUES (?,?,?)", (str(f), current[str(f)], self.model))
        self.db.commit()
        return len(pending), total


def knowledge_files(cfg: dict, guard: "Guard | None" = None) -> list[Path]:
    k = cfg.get("knowledge", {})
    exts = tuple(e.lower() for e in k.get("extensions", [".md", ".txt"]))
    out = []
    for folder in k.get("folders", []):
        root = xpath(folder)
        if not root.is_dir():
            continue
        for dirpath, dirs, names in os.walk(root):
            dirs[:] = [d for d in dirs if not d.startswith(".") and d not in ("node_modules", "__pycache__")]
            for n in names:
                p = Path(dirpath) / n
                if n.startswith(".") or p.suffix.lower() not in exts:
                    continue
                if guard and any(fnmatch.fnmatch(str(p), pat) for pat in guard.deny):
                    continue
                try:
                    if p.stat().st_size <= 5_000_000:
                        out.append(p)
                except OSError:             # broken symlink, permission
                    continue
    return sorted(out)


def knowledge_report(cfg: dict, guard: "Guard | None" = None) -> str:
    """Why `agent --index` found nothing: per-folder counts, and a [knowledge]
    key that TOML put under another table (keys after a [header] belong to it)."""
    k = cfg.get("knowledge", {})
    folders = k.get("folders", [])
    lines = [f"[knowledge].folders as loaded: {folders}", f"extensions: {k.get('extensions')}"]
    for f in folders:
        root = xpath(f)
        if not root.is_dir():
            lines.append(f"  {f} -> {root}: not a directory")
        else:
            n = len(knowledge_files({**cfg, "knowledge": {**k, "folders": [f]}}, guard))
            lines.append(f"  {f} -> {root}: {n} matching files")
    local = CFG_DIR / "local.toml"
    if local.exists():
        def walk(d, path):
            for key, v in d.items():
                if isinstance(v, dict):
                    yield from walk(v, f"{path}.{key}" if path else key)
                elif key == "folders" and path != "knowledge":
                    yield path
        try:
            with open(local, "rb") as fh:
                stray = list(walk(tomllib.load(fh), ""))
        except Exception as e:
            stray, lines = [], lines + [f"local.toml does not parse: {e}"]
        for t in stray:
            lines.append(f"local.toml has `folders` under [{t}], not [knowledge]: move the line right below a "
                         "[knowledge] header")
    if not folders:
        lines.append("set folders under a [knowledge] header in ~/.config/agent/local.toml")
    return "\n".join(lines)


def chunk_file(p: Path, size: int = 1200) -> list[tuple[int, str]]:
    """(start line, text) chunks of ~size chars on paragraph boundaries."""
    if p.suffix.lower() == ".pdf":
        try:
            from pypdf import PdfReader
            text = "\n\n".join((pg.extract_text() or "") for pg in PdfReader(str(p)).pages)
        except Exception:
            return []
    else:
        text = p.read_text(errors="replace")
    chunks, cur, cur_line, line = [], [], 1, 1
    for para in re.split(r"(\n\s*\n)", text):
        if not para.strip():
            line += para.count("\n")
            continue
        if cur and sum(len(c) for c in cur) + len(para) > size:
            chunks.append((cur_line, "\n\n".join(cur)))
            cur, cur_line = [], line
        cur.append(para.strip()[: size * 2])
        line += para.count("\n")
    if cur:
        chunks.append((cur_line, "\n\n".join(cur)))
    return [(ln, f"{p.name}: {t}") for ln, t in chunks]


# =============================================================================
# MCP client: stdio servers from [mcp.servers.*]; only enabled ones load
# =============================================================================
MCP_PROTOCOL = "2025-06-18"


class McpServer:
    """One stdio MCP server: newline-delimited JSON-RPC over the child's
    stdin/stdout. Synchronous; a reader thread routes responses by id."""

    def __init__(self, name: str, spec: dict):
        import queue
        import threading
        self.name, self.spec = name, spec
        self.timeout = float(spec.get("timeout", 60))
        argv = [os.path.expanduser(str(x)) for x in [spec["command"], *spec.get("args", [])]]
        env = {**os.environ, **{k: str(v) for k, v in spec.get("env", {}).items()}}
        logdir = xpath("~/.local/state/agent")
        logdir.mkdir(parents=True, exist_ok=True)
        logf = open(logdir / f"mcp-{name}.log", "ab")
        self.proc = subprocess.Popen(argv, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=logf,
                                     env=env, cwd=HOME, start_new_session=True)
        self.lock, self.next_id, self.waiting = threading.Lock(), 0, {}
        self.queue = queue
        threading.Thread(target=self._read, daemon=True).start()
        self.request("initialize", {"protocolVersion": MCP_PROTOCOL, "capabilities": {},
                                    "clientInfo": {"name": "dotfiles-agent", "version": "1"}})
        self._send({"jsonrpc": "2.0", "method": "notifications/initialized"})
        self.tools, cursor = [], None
        while True:
            r = self.request("tools/list", {"cursor": cursor} if cursor else {})
            self.tools += r.get("tools", [])
            cursor = r.get("nextCursor")
            if not cursor:
                break

    def _send(self, msg: dict):
        with self.lock:
            self.proc.stdin.write((json.dumps(msg) + "\n").encode())
            self.proc.stdin.flush()

    def _read(self):
        for line in self.proc.stdout:
            try:
                msg = json.loads(line)
            except ValueError:
                continue
            if "method" in msg and "id" in msg:      # server -> client request (ping, roots, sampling)
                reply = {"result": {}} if msg["method"] == "ping" else \
                    {"error": {"code": -32601, "message": "not supported by this client"}}
                self._send({"jsonrpc": "2.0", "id": msg["id"], **reply})
            elif "id" in msg and msg["id"] in self.waiting:
                self.waiting[msg["id"]].put(msg)
        for q in list(self.waiting.values()):          # server exited
            q.put({"error": {"message": f"server exited ({self.proc.poll()})"}})

    def request(self, method: str, params: dict, timeout: float | None = None) -> dict:
        with self.lock:
            self.next_id += 1
            rid = self.next_id
        q = self.waiting[rid] = self.queue.Queue()
        try:
            if self.proc.poll() is not None:
                raise RuntimeError(f"server exited ({self.proc.returncode}); see mcp-{self.name}.log")
            self._send({"jsonrpc": "2.0", "id": rid, "method": method, "params": params})
            end = time.time() + (timeout or self.timeout)
            while True:
                try:
                    msg = q.get(timeout=0.5)
                    break
                except self.queue.Empty:
                    if self.proc.poll() is not None:
                        raise RuntimeError(f"server exited ({self.proc.returncode}); see mcp-{self.name}.log")
                    if time.time() > end:
                        self._send({"jsonrpc": "2.0", "method": "notifications/cancelled",
                                    "params": {"requestId": rid, "reason": "timeout"}})
                        raise RuntimeError(f"{method} timed out")
        finally:
            self.waiting.pop(rid, None)
        if "error" in msg:
            raise RuntimeError(msg["error"].get("message", str(msg["error"])))
        return msg.get("result", {})

    def call(self, tool: str, args: dict) -> str:
        r = self.request("tools/call", {"name": tool, "arguments": args})
        out = []
        for c in r.get("content", []):
            if c.get("type") == "text":
                out.append(c["text"])
            elif c.get("type") == "resource":
                out.append(c.get("resource", {}).get("text") or f"[resource {c.get('resource', {}).get('uri')}]")
            else:
                out.append(f"[{c.get('type')} content]")
        if not out and r.get("structuredContent") is not None:
            out.append(json.dumps(r["structuredContent"]))
        text = "\n".join(out) or "(no output)"
        return f"ERROR: {text}" if r.get("isError") else text

    def close(self):
        if self.proc.poll() is None:
            self.proc.terminate()
            try:
                self.proc.wait(3)
            except subprocess.TimeoutExpired:
                self.proc.kill()


class Mcp:
    """Enabled servers, started once per process (the voice loop keeps them).
    Each tool is offered as mcp_<server>_<tool>; [mcp.servers.X].tools limits
    which (small models get lost in long tool lists)."""

    def __init__(self, cfg: dict):
        self.servers, self.tools, self.errors = {}, {}, {}
        for name, spec in cfg.get("mcp", {}).get("servers", {}).items():
            if not spec.get("enabled", False) or not spec.get("command"):
                continue
            try:
                s = McpServer(name, spec)
            except Exception as e:
                self.errors[name] = str(e)
                print(f"\033[2m[mcp] {name}: {e}\033[0m", file=sys.stderr)
                continue
            self.servers[name] = s
            allow = set(spec.get("tools", []))
            for t in s.tools:
                if allow and t["name"] not in allow:
                    continue
                full = re.sub(r"[^A-Za-z0-9_]", "_", f"mcp_{name}_{t['name']}")[:64]
                self.tools[full] = (s, t)
        atexit.register(self.close)

    def schemas(self) -> list:
        return [{"type": "function", "function": {
            "name": full, "description": f"[{s.name} MCP] " + (t.get("description") or "")[:600],
            "parameters": t.get("inputSchema") or {"type": "object", "properties": {}}}}
            for full, (s, t) in self.tools.items()]

    def close(self):
        for s in self.servers.values():
            s.close()


_MCP = None


def mcp_hub(cfg: dict) -> "Mcp | None":
    global _MCP
    if _MCP is None and any(s.get("enabled") for s in cfg.get("mcp", {}).get("servers", {}).values()):
        _MCP = Mcp(cfg)
    return _MCP


GAMING_FLAG = Path(os.environ.get("XDG_RUNTIME_DIR") or "/tmp") / "gaming-mode"   # power-mode.sh


def gaming() -> bool:
    return GAMING_FLAG.exists()


_STEP_SPLIT = re.compile(r"\b(?:and then|then|after that|afterwards|also|plus)\b|[,;]|\band\b", re.I)


def multi_step(text: str) -> bool:
    """Two or more actions in one request ("switch to nord and open the battery
    panel"). Cheap guess; a false positive only costs one self-check."""
    parts = [p for p in _STEP_SPLIT.split(text) if len(p.split()) >= 2]
    return len(parts) >= 2


class Tools:
    def __init__(self, cfg: dict, guard: Guard, log: ActionLog, voice_mode: bool = False):
        self.cfg, self.g, self.log = cfg, guard, log
        self.voice_mode = voice_mode

    WRITE_TOOLS = ("write_file", "edit_file")

    def new_turn(self):
        self.claude_failed = None  # reason, once claude_code was refused/failed this turn
        self.end_turn = None       # set by a tool: final reply, no further model call

    def dispatch(self, name: str, args: dict) -> str:
        fn = getattr(self, f"t_{name}", None)
        if fn is None and name.startswith("mcp_") and (hub := mcp_hub(self.cfg)) and name in hub.tools:
            fn = functools.partial(self._mcp, *hub.tools[name])
        if getattr(self, "claude_failed", None) and name in self.WRITE_TOOLS:
            out = (f"REFUSED: claude_code failed this turn ({self.claude_failed}). Do not do the job with "
                   "other tools: tell the user why Claude Code could not run.")
            self.log.write(tool=name, args=args, status="refused", output=out)
            return out
        if fn is None:
            out, status = f"unknown tool {name}", "error"
        else:
            try:
                out, status = fn(**args), "ok"
            except Refused as e:
                out, status = f"REFUSED: {e}", "refused"
            except TypeError as e:
                out, status = f"bad arguments: {e}", "error"
            except Exception as e:  # tool errors go back to the model, not up
                out, status = f"ERROR: {type(e).__name__}: {e}", "error"
        if name == "claude_code" and (status != "ok" or out.startswith("ERROR")):
            self.claude_failed = out.splitlines()[0][:200]
        self.log.write(tool=name, args=args, status=status, output=out)
        return clip(out)

    def _mcp(self, server: "McpServer", tool: dict, **args) -> str:
        if server.spec.get("confirm", True) and not self.g.ask(
                f"MCP {server.name}.{tool['name']}\n{json.dumps(args, indent=1)[:1500]}"):
            raise Refused("user declined")
        return server.call(tool["name"], args)

    # --- files ---------------------------------------------------------------
    def t_read_file(self, path):
        p = self.g.path(path, read=True)
        if p.stat().st_size > 400_000:
            raise Refused("file over 400 KB")
        return p.read_text(errors="replace")

    def t_list_dir(self, path):
        p = self.g.path(path, read=True)
        return "\n".join(sorted(f"{c.name}/" if c.is_dir() else c.name for c in p.iterdir()))

    def _write(self, p: Path, new: str, why: str) -> str:
        old = p.read_text() if p.exists() else ""
        if old == new:
            return "no change"
        diff = "".join(difflib.unified_diff(old.splitlines(True), new.splitlines(True),
                                            f"a/{p}", f"b/{p}", n=2))
        if not self.g.ask(f"{why} {p}\n{diff}"):
            raise Refused("user declined")
        bak = self.log.backup(p)
        tmp = p.with_name(f".{p.name}.agent-tmp")
        p.parent.mkdir(parents=True, exist_ok=True)
        tmp.write_text(new)
        if p.exists():
            shutil.copymode(p, tmp)
        tmp.replace(p)
        return f"written {p}" + (f" (backup {bak})" if bak else " (new file)")

    def t_edit_file(self, path, old, new):
        p = self.g.path(path)
        text = p.read_text()
        n = text.count(old)
        if n != 1:
            return f"old text found {n} times; must be exactly once. Read the file and use a longer snippet."
        return self._write(p, text.replace(old, new, 1), "Edit")

    def t_write_file(self, path, content):
        p = self.g.path(path)
        return self._write(p, content, "Write" if p.exists() else "Create")

    # --- commands ------------------------------------------------------------
    def _run(self, argv, timeout, cwd=None):
        r = subprocess.run(argv, capture_output=True, text=True, timeout=timeout, cwd=cwd,
                           stdin=subprocess.DEVNULL)
        out = (r.stdout + (("\n[stderr]\n" + r.stderr) if r.stderr.strip() else "")).strip()
        return f"exit {r.returncode}\n{out}"

    def t_run_command(self, command):
        argv = shlex.split(command)
        tier = self.g.classify(argv)
        if tier == "confirm" and not self.g.ask(f"Run on desktop: {command}"):
            raise Refused("user declined")
        return self._run(expand_argv(argv), self.cfg["commands"]["timeout"])

    def t_remote_command(self, command):
        argv = shlex.split(command)
        tier = self.g.classify(argv)
        lp = self.cfg["peer"]
        if not lp.get("host"):
            return "ERROR: no [peer].host set in ~/.config/agent/local.toml"
        target = f"{lp['user']}@{lp['host']}" if lp.get("user") else lp["host"]
        if tier == "confirm" and not self.g.ask(f"Run on {target}: {command}"):
            raise Refused("user declined")
        remote = 'PATH="$HOME/.local/bin:$PATH" ' + shlex.join(expand_argv(argv, remote=True))
        ssh = ["ssh", "-o", "BatchMode=yes", "-o", f"ConnectTimeout={lp['connect_timeout']}", target, remote]
        return self._run(ssh, self.cfg["commands"]["timeout"])

    # --- desktop: browser, apps, music -----------------------------------------
    @staticmethod
    def _sess(argv, timeout=10, **kw):
        """Run a desktop-session command (with the session's env, see session_env)."""
        return subprocess.run(argv, capture_output=True, text=True, timeout=timeout, stdin=subprocess.DEVNULL,
                              env=session_env(), **kw)

    def _hypr_exec(self, cmd: str) -> str:
        """Start `cmd` through Hyprland, so it lands on the session's screen
        even when the agent runs over SSH; under uwsm as its own app unit
        (same as keybinds.lua `run`). The Lua long string needs no escaping."""
        if "]==]" in cmd:
            raise Refused("unsupported characters in command")
        if uwsm_session():
            cmd = f"uwsm app -- {cmd}"
        return self._dispatch(f"hl.dsp.exec_cmd([==[{cmd}]==])")

    def _dispatch(self, line: str, done: str = "ok") -> str:
        """hyprctl dispatch with a Lua dispatcher expression (Hyprland Lua config)."""
        r = self._sess(["hyprctl", "dispatch", line])
        out = (r.stdout + r.stderr).strip()
        if r.returncode or (out and out.lower() != "ok"):
            return f"ERROR: hyprctl: {out or r.returncode}"
        return done

    def t_open_url(self, url):
        from urllib.parse import urlsplit
        url = url.strip()
        u = urlsplit(url)
        if u.scheme not in ("http", "https") or not u.netloc or any(c.isspace() or ord(c) < 32 for c in url):
            raise Refused(f"not an http(s) URL: {url!r}")
        out = self._hypr_exec(f"{self.cfg['web']['browser']} {shlex.quote(url)}")
        return f"opened {url}" if out == "ok" else out

    def t_launch_app(self, name):
        apps = {k.lower(): v for k, v in self.cfg.get("apps", {}).items()}
        cmd = apps.get(name.strip().lower())
        if not cmd:
            raise Refused(f"unknown app {name!r}; configured: {', '.join(apps)}")
        out = self._hypr_exec(cmd)
        return f"started {name}" if out == "ok" else out

    def _qs(self, fn, *args) -> str:
        r = self._sess(["quickshell", "ipc", "call", "shell", fn, *map(str, args)])
        if r.returncode:
            raise RuntimeError(f"quickshell ipc {fn}: {(r.stderr or r.stdout).strip() or r.returncode}")
        return r.stdout.strip()

    def t_music(self, action, query="", level=None):
        if action == "play":
            if not query.strip():
                return "ERROR: play needs a query"
            self._qs("musicPlay", query.strip())
            status = ""
            for _ in range(30):            # search + start, usually 1-3 s
                time.sleep(0.5)
                status = self._qs("musicStatus")
                if not status.startswith("searching"):
                    break
            if status.startswith("error"):
                return f"ERROR: {status[7:]}"
            return status or "requested (no status from the music panel)"
        if action == "volume":
            if level is None:
                return "ERROR: volume needs level 0-100"
            level = max(0, min(100, int(level)))
            self._qs("musicVolume", level)
            return f"volume {level}"
        fn = {"toggle": "mediaToggle", "next": "mediaNext", "previous": "mediaPrev",
              "open": "openMusic", "close": "closeMusic"}.get(action)
        if not fn:
            return f"ERROR: unknown action {action}"
        self._qs(fn)
        return f"{action}: ok"

    # --- shell (any command, keyboard confirm every time) ------------------------
    def t_shell(self, command):
        if self.voice_mode:
            raise Refused("shell needs a keyboard confirm and is off in voice mode; tell the user to run "
                          "the request from `agent` in a terminal")
        if not tty_confirm(f"Run with bash on this machine (not whitelisted, full shell):\n  {command}"):
            raise Refused("user declined")
        r = subprocess.run(["bash", "-c", command], capture_output=True, text=True, cwd=HOME,
                           timeout=self.cfg["shell"]["timeout"], stdin=subprocess.DEVNULL)
        out = (r.stdout + (("\n[stderr]\n" + r.stderr) if r.stderr.strip() else "")).strip()
        return f"exit {r.returncode}\n{out}"

    # --- QuickShell panels, theme, desktop ---------------------------------------
    def t_ui(self, panel):
        key = panel.strip().lower().replace(" ", "_").replace("-", "_")
        key = {"all": "control_center", "menu": "control_center", "bluetooth": "control_center"}.get(key, key)
        if key not in UI_PANELS:
            raise Refused(f"unknown panel {panel!r}; panels: {', '.join(UI_PANELS)}")
        if key == "close":
            for fn in (*CLOSE_ALL, "closeMusic"):
                self._qs(fn)
            return "closed panels"
        if key == "overview":
            r = self._sess(["quickshell", "ipc", "-c", "overview", "call", "overview", "toggle"])
            return "overview toggled" if r.returncode == 0 else f"ERROR: {(r.stderr or r.stdout).strip()}"
        fn, *args = UI_PANELS[key]
        self._qs(fn, *args)
        return f"{key}: ok"

    def t_theme(self, name):
        n = _norm(name)
        if n in ("next", "another", "random", "cycle"):
            self._qs("cycleTheme")
            return "switched to the next theme"
        ids = theme_ids()
        hits = [i for i in ids if _norm(i) == n] or [i for i in ids if n and n in _norm(i)]
        if len(hits) != 1:
            raise Refused(f"no single theme matches {name!r}; themes: {', '.join(ids) or 'none found'}")
        self._qs("switchTheme", hits[0])
        return f"theme {hits[0]}"

    def t_desktop(self, action, value=""):
        value = str(value if value is not None else "").strip().lower()
        scripts = HOME / ".config/scripts"

        def num(lo, hi):
            try:
                v = round(float(value.rstrip("%")))
            except ValueError:
                raise Refused(f"{action} needs a number {lo}-{hi}") from None
            if not lo <= v <= hi:
                raise Refused(f"{action} {v} is outside {lo}-{hi}")
            return v

        def ran(r, msg):
            if not r.returncode:
                return msg
            out = (r.stderr + r.stdout).strip()
            return f"ERROR: `{shlex.join(r.args)}` exited {r.returncode}" + (f": {out[:500]}" if out else " (no output)")

        sink = "@DEFAULT_AUDIO_SINK@"
        if action == "workspace":
            n = num(1, 20)
            return self._dispatch(f"hl.dsp.focus({{ workspace = {n} }})", f"on workspace {n}")
        if action == "move_window":
            n = num(1, 20)
            return self._dispatch(f"hl.dsp.window.move({{ workspace = {n} }})", f"window moved to workspace {n}")
        if action == "windows":
            r = self._sess(["hyprctl", "clients", "-j"])
            if r.returncode:
                return ran(r, "")
            rows = sorted(json.loads(r.stdout or "[]"), key=lambda c: (c.get("workspace", {}).get("id", 0)))
            return "\n".join(f"{'*' if c.get('focusHistoryID') == 0 else ' '} ws {c['workspace']['name']}: "
                             f"{c.get('class', '?')} - {c.get('title', '')[:80]}" for c in rows) or "no windows"
        if action == "volume":
            n = num(0, 100)
            return ran(self._sess(["wpctl", "set-volume", "-l", "1.0", sink, f"{n / 100:.2f}"]), f"volume {n}%")
        if action == "mute":
            r = self._sess(["wpctl", "set-mute", sink, "toggle"])
            return ran(r, self._sess(["wpctl", "get-volume", sink]).stdout.strip())
        if action == "brightness":
            n = num(0, 100)
            return ran(self._sess([str(scripts / "brightness.sh"), "set", str(n)]), f"brightness {n}%")
        if action == "power_mode":
            mode = POWER_MODES.get(value.replace("_", " ").replace("-", " ").strip())
            if not mode:
                raise Refused(f"unknown power mode {value!r}: low, balanced, max, gaming-on, gaming-off")
            r = self._sess([str(scripts / "power-mode.sh"), mode], timeout=60)
            if mode == "gaming-on" and not r.returncode:
                # power-mode.sh unloaded the LLM to free the GPU: answer without
                # another model call (which would load it straight back).
                self.end_turn = "Gaming mode is on. I unloaded the AI models and paused voice; say it again " \
                    "after gaming, or turn gaming mode off from the battery panel."
            st = self._sess([str(scripts / "power-mode.sh"), "status"]).stdout
            now = dict(ln.split("=", 1) for ln in st.split() if "=" in ln)
            state = f"mode={now.get('mode', '?')}, gaming={now.get('gaming', '?')}"
            if shutil.which("powerprofilesctl"):   # the system layer, not just the saved state
                state += f", power-profiles-daemon={self._sess(['powerprofilesctl', 'get']).stdout.strip() or '?'}"
            return ran(r, f"power mode set: {state}") + ("" if not r.returncode else f" (now {state})")
        if action == "transparency":
            words = value.replace(",", " ").split()
            scope = "window" if "window" in words or "focused" in words or "this" in words else "global"
            mode = next((w for w in words if w in ("solid", "blur", "glass")),
                        "solid" if {"opaque", "off", "none"} & set(words) else None)
            if not mode:
                raise Refused("transparency needs solid, blur or glass (add `window` for the focused window only)")
            r = self._sess([str(scripts / "transparency-toggle.sh"), scope, mode], timeout=20)
            return ran(r, f"transparency {mode} ({'focused window' if scope == 'window' else 'all windows'})")
        if action == "lock":
            return ran(self._sess(["loginctl", "lock-session"]), "locked")
        if action == "screen_off":
            return ran(self._sess([str(scripts / "dpms.sh"), "off"]), "screens off")
        return f"ERROR: unknown action {action}"

    def t_look_at_screen(self, question):
        import tempfile
        mons = self._sess(["hyprctl", "monitors", "-j"])
        try:
            out = next((m["name"] for m in json.loads(mons.stdout or "[]") if m.get("focused")), None)
        except json.JSONDecodeError:
            out = None
        fd, path = tempfile.mkstemp(prefix="agent-screen-", suffix=".png")
        os.close(fd)
        try:
            r = self._sess(["grim", *(["-o", out] if out else []), path], timeout=20)
            if r.returncode:
                return f"ERROR: grim: {(r.stderr or r.stdout).strip()}"
            return self._image(path, question, "screen")
        finally:
            os.unlink(path)

    def _image(self, path, question: str, what: str) -> str:
        """Vision model on an image file; tesseract OCR if the model has no vision."""
        import ollama
        llm = self.cfg["llm"]
        model = llm.get("vision_model") or llm["model"]
        client = ollama.Client(host=llm["host"])
        caps = getattr(client.show(model), "capabilities", None)
        if caps is None or "vision" in caps:
            resp = client.chat(model=model, think=False, options=llm_options(self.cfg),
                               messages=[{"role": "user", "content": question, "images": [str(path)]}])
            return f"[{what}, {model}] {(resp.message.content or '').strip()}"
        why = f"{model} has no vision; set [llm].vision_model"
        if not shutil.which("tesseract"):
            return f"ERROR: {why} (no tesseract for an OCR fallback)"
        t = subprocess.run(["tesseract", str(path), "-"], capture_output=True, text=True, timeout=60)
        return f"({why}) Text in the {what}, OCR:\n{t.stdout.strip() or '(none)'}"

    # --- documents, python sandbox -------------------------------------------------
    IMAGE_EXT = (".png", ".jpg", ".jpeg", ".webp", ".gif", ".bmp")

    def t_read_document(self, path, question=""):
        p = self.g.path(path, read=True)
        if not p.is_file():
            return f"ERROR: {p} is not a file"
        ext = p.suffix.lower()
        if ext in self.IMAGE_EXT:
            return self._image(p, question or "Describe this image in detail, including any text in it.", "image")
        if ext == ".pdf":
            return self._pdf(p)
        if p.stat().st_size > 2_000_000:
            raise Refused("file over 2 MB")
        data = p.read_bytes()
        try:
            if b"\0" in data[:4096]:
                raise UnicodeDecodeError("utf-8", b"", 0, 1, "NUL")
            return data.decode("utf-8")
        except UnicodeDecodeError:
            return f"ERROR: {p.name} looks binary; supported: PDF, images, text"

    def _pdf(self, p: Path) -> str:
        pages = int(self.cfg.get("documents", {}).get("max_pages", 50))
        try:
            from pypdf import PdfReader
            r = PdfReader(str(p))
            n = len(r.pages)
            text = "\n\n".join(f"[page {i + 1}]\n{(pg.extract_text() or '').strip()}"
                               for i, pg in enumerate(r.pages[:pages]))
        except ImportError:
            if not shutil.which("pdftotext"):
                return "ERROR: no PDF reader (pypdf not installed, no pdftotext)"
            n = None
            text = subprocess.run(["pdftotext", "-l", str(pages), "-layout", str(p), "-"], capture_output=True,
                                  text=True, timeout=60).stdout
        if not text.replace("[page", "").strip(" \n0123456789]"):
            return f"{p.name}: no text layer (scanned PDF?). Try an image of the page."
        more = f" (first {pages} of {n} pages)" if n and n > pages else ""
        return f"{p.name}{more}:\n{text}"

    def t_python(self, code):
        sb = self.cfg.get("python", {})
        bwrap = shutil.which("bwrap")
        if not bwrap:
            raise Refused("bubblewrap (bwrap) is not installed: no sandbox, so no python tool "
                          "(re-run ~/.config/scripts/setup-agent.sh)")
        r = subprocess.run(sandbox_argv(bwrap), input=sandbox_prelude(sb) + code, capture_output=True, text=True,
                           timeout=int(sb.get("timeout", 30)) + 5)
        out = (r.stdout + (("\n[stderr]\n" + r.stderr) if r.stderr.strip() else "")).strip()
        return f"exit {r.returncode}\n{out or '(no output: print() what you need)'}"

    # --- timers (systemd user timers -> notification) ----------------------------
    def t_timer(self, action, minutes=None, at="", message="", id=""):
        if action == "set":
            now = dt.datetime.now()
            if at:
                hh, mm = (int(x) for x in at.strip().split(":")[:2])
                due = now.replace(hour=hh, minute=mm, second=0, microsecond=0)
                if due <= now:
                    due += dt.timedelta(days=1)
            elif minutes is not None:
                due = now + dt.timedelta(minutes=float(minutes))
            else:
                return "ERROR: set needs minutes or at (HH:MM)"
            secs = max(1, round((due - now).total_seconds()))
            msg = " ".join((message or "Timer").split())[:200]
            tid = f"{int(time.time() * 1000) % 10**8:08d}"
            r = self._sess(["systemd-run", "--user", "--quiet", f"--unit=agent-timer-{tid}", f"--on-active={secs}s",
                            "--timer-property=AccuracySec=1s", f"--description={due:%a %H:%M} {msg}",
                            "notify-send", "-a", "Agent", "-u", "critical", "-i", "alarm-symbolic", "Reminder", msg])
            if r.returncode:
                return f"ERROR: systemd-run: {(r.stderr or r.stdout).strip()}"
            return f"reminder {tid} set for {due:%H:%M}" + (f" ({due:%a})" if due.date() != now.date() else "")
        pending = self._timers()
        if action == "list":
            return "\n".join(f"{t}: {d}" for t, d in pending) or "no reminders"
        if action == "cancel":
            ids = [t for t, _ in pending] if id.strip().lower() == "all" else [id.strip()]
            if not ids or not all(i.isdigit() for i in ids):
                return "ERROR: cancel needs an id from list, or all" if ids else "no reminders"
            for i in ids:
                self._sess(["systemctl", "--user", "stop", f"agent-timer-{i}.timer"])
            return f"cancelled {', '.join(ids)}"
        return f"ERROR: unknown action {action}"

    def _timers(self) -> list[tuple[str, str]]:
        r = self._sess(["systemctl", "--user", "list-units", "--type=timer", "--plain", "--no-legend",
                        "agent-timer-*"])
        out = []
        for line in r.stdout.splitlines():
            parts = line.split(None, 4)
            if len(parts) == 5 and parts[2] == "active":
                out.append((parts[0].removeprefix("agent-timer-").removesuffix(".timer"), parts[4]))
        return out

    # --- memory, web ---------------------------------------------------------------
    def t_memory(self, action, text=""):
        path = memory_path(self.cfg)
        notes = read_notes(self.cfg)
        text = " ".join(text.split())
        if action == "list":
            return "\n".join(f"- {n}" for n in notes) or "no notes"
        if action == "search":
            e = self.emb()
            e.sync_notes(notes)
            hits = e.search("memory", text, int(self.cfg.get("memory", {}).get("top_k", 8)))
            return "\n".join(f"- {t} (match {sc:.2f})" for sc, _, _, t in hits) or "no notes"
        if action == "add":
            if not text:
                return "ERROR: add needs text"
            if len(text) > 300:
                raise Refused("one short fact per note (max 300 chars)")
            notes.append(text)
        elif action == "remove":
            hits = [n for n in notes if text and text.lower() in n.lower()]
            if len(hits) != 1:
                return f"ERROR: {len(hits)} notes contain {text!r}; be more specific"
            notes.remove(hits[0])
        else:
            return f"ERROR: unknown action {action}"
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text("".join(f"- {n}\n" for n in notes))
        if self.cfg.get("embeddings", {}).get("model"):
            try:
                self.emb().sync_notes(notes)
            except Exception as e:      # the note is saved either way
                return f"{action}: ok ({len(notes)} notes; embedding failed: {e})"
        return f"{action}: ok ({len(notes)} notes)"

    def emb(self) -> "Embeddings":
        if getattr(self, "_emb", None) is None:
            self._emb = Embeddings(self.cfg)
        return self._emb

    def t_search_notes(self, query):
        e = self.emb()
        files = knowledge_files(self.cfg, self.g)
        if not files:
            return "ERROR: no files to search\n" + knowledge_report(self.cfg, self.g)
        e.index_files(files, limit=int(self.cfg.get("knowledge", {}).get("auto_index_chunks", 300)))
        hits = e.search("file", query, int(self.cfg.get("knowledge", {}).get("top_k", 6)))
        return "\n\n".join(f"{src}:{ln} (match {sc:.2f})\n{t}" for sc, src, ln, t in hits) or "no matches"

    def t_web_search(self, query):
        try:
            from ddgs import DDGS
        except ImportError:
            return "ERROR: ddgs not installed (re-run ~/.config/scripts/setup-agent.sh)"
        n = int(self.cfg["web"].get("search_results", 5))
        res = DDGS().text(query, max_results=n)
        return "\n\n".join(f"{r.get('title', '')}\n{r.get('href', '')}\n{r.get('body', '')}" for r in res) \
            or "no results"

    # --- research, sub-agents -------------------------------------------------------
    def t_research(self, question):
        return research(self.cfg, question, note=lambda m: print(f"\033[2m  · research: {m}\033[0m",
                                                                  file=sys.stderr))

    def t_delegate(self, task):
        parent = getattr(self, "agent", None)
        sub = Agent(self.cfg, self, system=SUB_SYSTEM.format(base=system_prompt(self.cfg)), exclude=("delegate",))
        if parent is not None:
            sub.cancel = parent.cancel          # barge-in stops the helper too
        on_tool = getattr(self, "on_tool", None)

        def sub_tool(name, args, result=None):
            if on_tool:
                on_tool(f"sub:{name}", args, result=result)

        saved = (self.claude_failed, self.end_turn, getattr(self, "agent", None), on_tool)
        steps = int(self.cfg.get("subagents", {}).get("max_steps", 15))
        try:
            sub.cfg = {**self.cfg, "llm": {**self.cfg["llm"], "max_steps": steps}}
            reply = sub.ask(task, on_tool=sub_tool)
        finally:
            self.claude_failed, self.end_turn, self.agent, self.on_tool = saved
        return f"[helper agent's answer]\n{reply}"

    # --- Claude Code -----------------------------------------------------------
    def t_claude_code(self, task, workdir):
        c = self.cfg["claude"]
        wd = self.g.workdir(workdir)
        if not shutil.which(c["bin"]):
            return f"ERROR: `{c['bin']}` not found on PATH (install: curl -fsSL https://claude.ai/install.sh | bash)"
        new = "" if wd.exists() else " (new directory)"
        if not self.g.ask(f"Claude Code job in {wd}{new}:\n{task}"):
            raise Refused("user declined")
        wd.mkdir(parents=True, exist_ok=True)
        argv = [c["bin"], "-p", task, "--output-format", "json",
                "--permission-mode", c["permission_mode"],
                "--allowedTools", c["allowed_tools"], "--max-turns", str(c["max_turns"])]
        r = subprocess.run(argv, cwd=wd, capture_output=True, text=True, timeout=c["timeout"],
                           stdin=subprocess.DEVNULL)
        try:
            j = json.loads(r.stdout)
        except json.JSONDecodeError:
            return f"ERROR: claude exited {r.returncode}\n{r.stdout}\n{r.stderr}".strip()
        head = "ERROR: " if r.returncode or j.get("is_error") else ""
        return (f"{head}claude exit {r.returncode}, turns {j.get('num_turns')}, "
                f"cost ${j.get('total_cost_usd') or 0:.2f}\n{j.get('result', '')}")


# =============================================================================
# Agent loop
# =============================================================================
SYSTEM = """You are the local manager agent on Jared's CachyOS + Hyprland {machine}.
Dotfiles: bare git repo ~/.dotfiles with work tree ~ (`dotfiles status` etc. via run_command).
Layout: ~/.config/hypr/*.lua (Hyprland Lua config, hosts/ per machine), ~/.config/quickshell/ (bar, QML),
~/.config/scripts/, ~/.local/bin/theme-switch, ~/bootstrap.sh. Hyprland reloads on save; check `hyprctl configerrors`.
QuickShell runs as user unit `quickshell`. Desktop and laptop share the same dotfiles; {peer}
Now: {now}.

Rules:
- Use tools for facts; never invent file contents or command output. Read a file before editing it.
- Small config edits: edit_file. Real coding work, or anything the user asks Claude (Claude Code) to do:
  claude_code with a self-contained task. claude_code workdirs: {claude_dirs}.
- If claude_code is refused or fails, report the reason to the user. Never do that job yourself with other tools.
- Commands: run_command for whitelisted ones (no shell). {shell}
  If a tool is REFUSED or returns ERROR, tell the user the reason it gave; do not retry variations or
  guess commands (run_command/shell) to get around it.
- Writes and risky commands ask the user; a decline is final for that action.
- Desktop: open_url for web pages, launch_app for apps ({apps}), music for playing songs or artists by name
  and play/pause/next ("Play X" means music(action=play, query=X), not a browser), ui for QuickShell panels,
  theme ({themes}), desktop for workspaces/volume/brightness/power mode/window transparency/lock, look_at_screen for what's on
  screen, timer for reminders ("remind me in 10 minutes to ..."). {web}
- memory: save only lasting facts or preferences the user wants remembered.
- research for "research / look into / compare" questions (slow, cited); delegate big multi-step side jobs
  to a helper agent so this conversation stays short. Pass on research citations when the user reads them.
- search_notes: the user's own notes/documents ("what did I write about ..."); memory search for saved facts.
- python: any calculation, unit/date math or data crunching: compute it, never guess numbers.
- read_document: files the user mentions (PDF, image, text); [Attached: path] in a message means read it.
- Replies may be spoken aloud: short, plain sentences, no markdown, no lists or code blocks unless asked.
{notes}"""


@functools.lru_cache(maxsize=1)
def machine() -> str:
    """'laptop (NVIDIA ..., 8 GiB VRAM)' — same detection as hypr/hw.lua: a battery means laptop."""
    role = "laptop" if list(Path("/sys/class/power_supply").glob("BAT*")) else "desktop"
    try:
        gpu = subprocess.run(["nvidia-smi", "--query-gpu=name,memory.total", "--format=csv,noheader"],
                             capture_output=True, text=True, timeout=5).stdout.strip().splitlines()[0]
        return f"{role} ({gpu})"
    except Exception:
        return role


def memory_path(cfg: dict) -> Path:
    return xpath(cfg.get("memory", {}).get("file", "~/.local/state/agent/memory.md"))


def read_notes(cfg: dict) -> list[str]:
    p = memory_path(cfg)
    if not p.exists():
        return []
    return [ln[2:].strip() for ln in p.read_text().splitlines() if ln.startswith("- ") and ln[2:].strip()]


def pick_notes(cfg: dict, query: str) -> list[str]:
    """Notes for the system prompt within [memory].max_chars: by meaning when
    an embedding model is set (most relevant to this request, plus the newest
    few), else newest first."""
    notes = read_notes(cfg)
    budget = int(cfg.get("memory", {}).get("max_chars", 2000))
    order = list(reversed(notes))
    if query and cfg.get("embeddings", {}).get("model") and len(notes) > 5:
        try:
            e = Embeddings(cfg)
            e.sync_notes(notes)
            ranked = [t for _, _, _, t in e.search("memory", query, len(notes))]
            order = list(dict.fromkeys(order[:3] + ranked))
        except Exception as ex:
            print(f"\033[2m[memory] meaning search off: {ex}\033[0m", file=sys.stderr)
    out = []
    for n in order:
        budget -= len(n) + 3
        if budget < 0:
            break
        out.append(n)
    return [n for n in notes if n in out]          # file order


def system_prompt(cfg: dict, query: str = "") -> str:
    host = cfg["peer"].get("host")
    peer = f"reach the other machine ({host}) with remote_command." if host else "remote_command is not configured."
    dirs = ", ".join(cfg["claude"]["workdirs"])
    apps = ", ".join(cfg.get("apps", {})) or "none configured"
    names = {t["function"]["name"] for t in tool_list(cfg)}
    shell = ("Anything else: shell (the user approves each command at the keyboard; not in voice mode)."
             if "shell" in names else "No shell tool.")
    web = "web_search for current facts you don't know." if "web_search" in names else ""
    notes = [f"- {n}" for n in pick_notes(cfg, query)]
    notes_txt = ("\nSaved notes (memory tool):\n" + "\n".join(notes)) if notes else ""
    return SYSTEM.format(machine=machine(), peer=peer, claude_dirs=dirs, apps=apps, shell=shell, web=web,
                         themes=", ".join(theme_ids()) or "none found", notes=notes_txt,
                         now=dt.datetime.now().strftime("%A %Y-%m-%d %H:%M"))


SUB_SYSTEM = """{base}

You are a helper agent: the main agent handed you one task. Do it with tools, then reply with a complete,
self-contained report of the result (facts, file paths, numbers, what failed). Do not ask questions back."""

CHAT_SYSTEM = "You are a helpful assistant running locally. Be concise."


def llm_options(cfg: dict) -> dict:
    n = cfg["llm"].get("num_ctx", 0)
    return {"num_ctx": n} if n else {}


class Agent:
    """tools=None: plain chat (no tools). Replies stream to on_text."""

    def __init__(self, cfg: dict, tools: Tools | None, system: str | None = None, exclude=()):
        import threading

        import ollama  # venv dependency
        self.cfg, self.tools = cfg, tools
        self.system_text, self.exclude = system, tuple(exclude)
        self.client = ollama.Client(host=cfg["llm"]["host"])
        self.cancel = threading.Event()   # set by voice barge-in: stop after the current chunk/tool
        self.reset()

    def _system(self, query: str = "") -> dict:
        if self.system_text:
            return {"role": "system", "content": self.system_text}
        return {"role": "system", "content": system_prompt(self.cfg, query) if self.tools else CHAT_SYSTEM}

    def reset(self):
        self.messages: list = [self._system()]

    def _trim(self, keep: int = 60):
        if len(self.messages) <= keep:
            return
        rest = self.messages[-keep:]
        while rest and (rest[0]["role"] if isinstance(rest[0], dict) else rest[0].role) != "user":
            rest.pop(0)
        self.messages = [self.messages[0], *rest]

    def ask(self, text: str, on_tool=None, on_text=None) -> str:
        """One request. Streams reply text to on_text(piece) as it arrives
        (also text a model writes before a tool call); returns the final reply."""
        llm = self.cfg["llm"]
        self.cancel.clear()
        self.messages[0] = self._system(text)  # fresh notes (relevant to this request), time
        self.messages.append({"role": "user", "content": text})
        self._trim()
        if self.tools is not None:
            self.tools.new_turn()
            self.tools.agent, self.tools.on_tool = self, on_tool     # for delegate
        tools = tool_list(self.cfg, self.exclude) if self.tools is not None else None
        nudged = False
        # Plan + self-check, only for multi-step requests: a planning hint now,
        # and before the answer one check round ("is every part done?"). The
        # first answer is not streamed then, so nothing is said twice.
        check = (bool(tools) and self.system_text is None            # not in helper agents
                 and self.cfg.get("agent", {}).get("self_check", True) and multi_step(text))
        if check:
            self.messages[-1]["content"] = (text + "\n\n(This request has several parts. Plan them, then do every "
                                            "part with tools before you answer.)")
        used_tools = False
        for step in range(llm["max_steps"]):
            content, calls = self._stream(tools, None if check else on_text)
            if check and not calls and used_tools and not self.cancel.is_set():
                check = False
                self.messages.append({"role": "assistant", "content": content})
                self.messages.append({"role": "user", "content": (
                    "(Self-check: compare each part of my request with the tool results above. If a part is not "
                    "done or failed without being reported, do it now with tools. Then give the final answer in "
                    "one or two sentences.)")})
                print("\033[2m[agent] self-check\033[0m", file=sys.stderr)
                continue
            if check and not calls and not used_tools:
                check = False          # answered without tools: nothing to check; say it now
                if on_text and content:
                    on_text(content)
            if not calls and not content.strip() and not self.cancel.is_set() and step > 0 and not nudged:
                # Some models stop with an empty turn after a tool result (all of it
                # went to hidden thinking). Nudge once instead of ending silently.
                nudged = True
                print("\033[2m[agent] empty reply after a tool; asking the model to continue\033[0m", file=sys.stderr)
                self.messages.append({"role": "user", "content": "(Continue: finish the remaining steps of my "
                                      "request with tools, then answer in one or two sentences.)"})
                continue
            self.messages.append({"role": "assistant", "content": content, **({"tool_calls": calls} if calls else {})})
            if not calls or self.cancel.is_set():
                if not content.strip() and not self.cancel.is_set():
                    content = "Sorry, the model gave no answer. Please ask again."
                    if on_text:
                        on_text(content)
                return content.strip()
            for call in calls:
                if self.cancel.is_set():
                    out = "cancelled by the user"
                else:
                    name, args = call.function.name, dict(call.function.arguments or {})
                    if on_tool:
                        on_tool(name, args)
                    out = self.tools.dispatch(name, args)
                    if on_tool and out.startswith(("REFUSED", "ERROR")):
                        on_tool(name, args, result=out)
                self.messages.append({"role": "tool", "content": out, "tool_name": call.function.name})
            used_tools = True
            if self.cancel.is_set():
                return ""
            if getattr(self.tools, "end_turn", None):
                reply = self.tools.end_turn
                self.messages.append({"role": "assistant", "content": reply})
                if on_text:
                    on_text(reply)
                return reply
        return "Stopped: too many tool steps for one request."

    def _stream(self, tools, on_text) -> tuple[str, list]:
        llm, parts, calls = self.cfg["llm"], [], []
        kw = {"tools": tools} if tools else {}
        for chunk in self.client.chat(model=llm["model"], messages=self.messages, stream=True,
                                      think=llm.get("think", False), options=llm_options(self.cfg), **kw):
            m = chunk.message
            if m.tool_calls:
                calls.extend(m.tool_calls)
            if m.content:
                parts.append(m.content)
                if on_text:
                    on_text(m.content)
            if self.cancel.is_set():
                break
        return "".join(parts), calls


# =============================================================================
# Confirmation front-ends
# =============================================================================
def tty_confirm(summary: str) -> bool:
    if not sys.stdin.isatty():
        print(f"[refused, no TTY to confirm] {summary.splitlines()[0]}", file=sys.stderr)
        return False
    print(f"\n\033[33m── confirm ──\033[0m\n{summary}")
    try:
        return input("Allow? [y/N] ").strip().lower() in ("y", "yes")
    except EOFError:
        return False


def show_tool(name, args, result=None):
    if result is not None:  # refusals/errors: show the reason, not just the call
        print(f"\033[31m  ↳ {result.splitlines()[0][:300]}\033[0m", file=sys.stderr)
        return
    brief = args.get("command") or args.get("path") or args.get("workdir") or ""
    print(f"\033[2m· {name} {brief}\033[0m", file=sys.stderr)


# =============================================================================
# Voice: openWakeWord -> faster-whisper -> agent -> Piper
# =============================================================================
VOICE_DATA = HOME / ".local/share/agent"


KOKORO_URL = "https://github.com/thewh1teagle/kokoro-onnx/releases/download/model-files-v1.0/"
KOKORO_VOICES = "voices-v1.0.bin"


def tts_engine(v: dict) -> str:
    e = v.get("tts_engine", "piper")
    if e not in ("piper", "kokoro"):
        raise RuntimeError(f"[voice].tts_engine must be piper or kokoro, not {e!r}")
    return e


BUILTIN_WAKE_WORDS = ("hey_jarvis", "alexa", "hey_mycroft", "hey_rhasspy")


class WakeWord:
    """[voice].wake_word: an openWakeWord pre-trained name (hey_jarvis, alexa,
    hey_mycroft, hey_rhasspy) or a path to a custom .onnx model (~ expands),
    e.g. one from the home-assistant-wakewords-collection. The older key
    `wakeword` still works. [voice].wake_phrase overrides the spoken/printed
    name (default: from the model name, "hey_jarvis_v0.1" -> "hey jarvis")."""

    def __init__(self, v: dict):
        name = str(v.get("wake_word") or "").strip()
        legacy = str(v.get("wakeword") or "").strip()
        if legacy and (not name or name == "hey_jarvis"):   # old local.toml key wins over the default
            name = legacy
        name = name or "hey_jarvis"
        self.custom = "/" in name or name.startswith("~") or name.lower().endswith((".onnx", ".tflite"))
        if self.custom:
            self.path = Path(os.path.expanduser(name))
            if self.path.suffix.lower() != ".onnx":
                raise RuntimeError(f"[voice].wake_word {name!r}: only .onnx models are supported")
            self.model = str(self.path)
            stem = self.path.stem
        else:
            self.path, self.model, stem = None, name, name
        stem = re.sub(r"_v\d+(\.\d+)*$", "", stem)          # hey_jarvis_v0.1 -> hey_jarvis
        self.phrase = str(v.get("wake_phrase") or "").strip() or stem.replace("_", " ").replace("-", " ")

    def missing(self) -> str | None:
        if self.custom:
            return None if self.path.is_file() else f"wake word file {self.path} (put the .onnx there)"
        import openwakeword
        ww_dir = Path(openwakeword.__file__).parent / "resources/models"
        return None if list(ww_dir.glob(f"{self.model}*.onnx")) else f"wake word {self.model}"

    def load(self):
        from openwakeword.model import Model
        if self.custom and not self.path.is_file():
            raise RuntimeError(f"wake word file not found: {self.path}")
        return Model(wakeword_models=[self.model], inference_framework="onnx")

    def __str__(self):
        return f"'{self.phrase}'" + (f" ({self.path})" if self.custom else "")


def voice_missing(cfg: dict) -> list[str]:
    """Voice model files not on disk yet (nothing is downloaded implicitly)."""
    v, missing = cfg["voice"], []
    if m := WakeWord(v).missing():
        missing.append(m)
    if tts_engine(v) == "kokoro":
        for f in (v["kokoro_model"], KOKORO_VOICES):
            if not (VOICE_DATA / "kokoro" / f).exists():
                missing.append(f"Kokoro {f}")
    elif not (VOICE_DATA / "voices" / f"{v['tts_voice']}.onnx").exists():
        missing.append(f"Piper voice {v['tts_voice']}")
    try:
        from faster_whisper import download_model
        download_model(v["stt_model"], local_files_only=True, cache_dir=str(VOICE_DATA / "whisper"))
    except Exception:
        missing.append(f"Whisper {v['stt_model']}")
    return missing


def _download(url: str, dst: Path):
    import urllib.request
    tmp = dst.with_name(dst.name + ".part")
    with urllib.request.urlopen(url) as r, open(tmp, "wb") as f:
        total, done = int(r.headers.get("Content-Length") or 0), 0
        while chunk := r.read(1 << 20):
            f.write(chunk)
            done += len(chunk)
            if total:
                print(f"\r  {dst.name} {done / 2**20:.0f}/{total / 2**20:.0f} MiB", end="", flush=True)
    print()
    tmp.replace(dst)


def fetch_voice(cfg: dict) -> int:
    """Explicit, user-run download of the voice models named in [voice]
    (wake word, stt_model, and the voice of tts_engine). Files already
    there are kept."""
    from faster_whisper import download_model
    from openwakeword.utils import download_models
    v = cfg["voice"]
    ww = WakeWord(v)
    if ww.custom:
        print(f"wake word: custom file {ww.path}, nothing to download")
    else:
        print(f"wake word: {ww.model}")
        download_models(model_names=[ww.model])
    print(f"Whisper: {v['stt_model']}")
    download_model(v["stt_model"], cache_dir=str(VOICE_DATA / "whisper"))
    rc = 0
    if tts_engine(v) == "kokoro":
        kdir = VOICE_DATA / "kokoro"
        kdir.mkdir(parents=True, exist_ok=True)
        for f in (v["kokoro_model"], KOKORO_VOICES):
            print(f"Kokoro: {f}")
            if not (kdir / f).exists():
                _download(KOKORO_URL + f, kdir / f)
    else:
        print(f"Piper voice: {v['tts_voice']}")
        vdir = VOICE_DATA / "voices"
        vdir.mkdir(parents=True, exist_ok=True)
        try:
            import piper_tts  # noqa: F401
            mod = "piper_tts.download_voices"
        except ImportError:
            mod = "piper.download_voices"
        rc = subprocess.run([sys.executable, "-m", mod, "--download-dir", str(vdir), v["tts_voice"]],
                            cwd=vdir).returncode
    left = voice_missing(cfg)
    print("missing: " + ", ".join(left) if left else "voice models ready")
    return 1 if left or rc else 0


class Mic:
    """16 kHz mono int16 frames of 80 ms (what openWakeWord wants) from the
    configured input. Devices that can't open at 16 kHz are opened at their
    native rate and resampled. [voice].input_gain scales quiet mics."""
    RATE = 16000
    FRAME = 1280

    def __init__(self, v: dict, device=None):
        import numpy as np
        import sounddevice as sd
        self.np, self.sd = np, sd
        dev = device if device not in (None, "") else (v.get("input_device") or None)
        if isinstance(dev, str) and dev.isdigit():
            dev = int(dev)
        self.dev = dev
        self.gain = float(v.get("input_gain", 1.0))
        info = sd.query_devices(dev, "input")
        self.name, self.index = info["name"], info["index"]
        try:
            sd.check_input_settings(device=dev, samplerate=self.RATE, channels=1, dtype="int16")
            self.rate = self.RATE
        except Exception:
            self.rate = int(info["default_samplerate"])

    def describe(self) -> str:
        rs = "" if self.rate == self.RATE else f", {self.rate} Hz resampled"
        return f"[{self.index}] {self.name}{rs}, gain {self.gain:g}"

    def frames(self):
        from math import gcd
        np = self.np
        block = self.FRAME if self.rate == self.RATE else round(self.FRAME * self.rate / self.RATE)
        g = gcd(self.RATE, self.rate)
        # int16 capture: the format openWakeWord and Whisper are fed, and the
        # one PortAudio's ALSA path to PipeWire handles reliably (float32 came
        # back saturated on the laptop).
        with self.sd.InputStream(samplerate=self.rate, channels=1, dtype="int16",
                                 blocksize=block, device=self.dev) as st:
            while True:
                x, _ = st.read(block)
                x = x[:, 0].copy()
                if self.rate == self.RATE and self.gain == 1.0:
                    yield x
                    continue
                f = x.astype(np.float32)
                if self.rate != self.RATE:
                    from scipy.signal import resample_poly  # openWakeWord dependency
                    f = resample_poly(f, self.RATE // g, self.rate // g)
                yield np.clip(f * self.gain, -32768, 32767).astype(np.int16)


def status(msg: str):
    print(f"\033[2m[voice] {msg}\033[0m", file=sys.stderr, flush=True)


def speech_prob(vad, frame) -> float:
    """Silero VAD (bundled with openWakeWord) on one 80 ms frame: 2 x 40 ms."""
    return float(vad.predict(frame, frame_size=640))


def wake_scores(ww, mic: Mic):
    """(frame, score) for every 80 ms frame: the one wake-word path used by
    both --voice and --voice-debug."""
    with closing(mic.frames()) as frames:
        for frame in frames:
            yield frame, max(ww.predict(frame).values())


def list_inputs():
    import sounddevice as sd
    default_in = sd.default.device[0]
    print("input devices (use the number or name as [voice].input_device or --device):")
    for d in sd.query_devices():
        if d["max_input_channels"] > 0:
            mark = "*" if d["index"] == default_in else " "
            print(f" {mark}[{d['index']:2}] {d['name']}  ({int(d['default_samplerate'])} Hz)")


def voice_debug(cfg: dict, device=None) -> int:
    """Wake-word only: live mic level + score. No Whisper/Piper/LLM needed."""
    import numpy as np
    v = cfg["voice"]
    list_inputs()
    mic = Mic(v, device)
    wake = WakeWord(v)
    ww = wake.load()
    from openwakeword.vad import VAD
    vad = VAD()
    thr = v["threshold"]
    print(f"\nusing {mic.describe()}\nwake word {wake}, threshold {thr}. "
          f"Say it a few times, then talk: 'speech' should pass {v.get('vad_on', 0.5)} while you speak. Ctrl-C to stop.\n")
    peak, quiet_s = 0.0, 0.0
    for frame, score in wake_scores(ww, mic):  # until Ctrl-C
        rms = float(np.sqrt(np.mean((frame.astype(np.float32) / 32768) ** 2))) or 1e-9
        db = 20 * np.log10(rms)
        peak = max(peak, score)
        sp = speech_prob(vad, frame)
        quiet_s = quiet_s + 0.08 if db < -55 else 0.0
        bar = "#" * max(0, min(30, int((db + 60) / 2)))
        sys.stderr.write(f"\r level {db:6.1f} dBFS |{bar:<30}| score {score:4.2f}  max {peak:4.2f}  speech {sp:4.2f} ")
        if score >= thr:
            sys.stderr.write(f"\n  TRIGGER ({score:.2f})\n")
        if quiet_s >= 5:
            sys.stderr.write("\n  ! near-silent for 5 s: wrong device, muted, or mic gain low "
                             "(--device N, [voice].input_device, [voice].input_gain, pavucontrol)\n")
            quiet_s = 0.0
        sys.stderr.flush()


def hotwords(cfg: dict) -> str:
    """Words Whisper should expect: [voice].hotwords + app names + theme names."""
    words = [w.strip() for w in cfg["voice"].get("hotwords", "").split(",")]
    words += list(cfg.get("apps", {})) + [t.replace("-", " ") for t in theme_ids()]
    seen: dict = {}
    for w in words:
        if w and w.lower() not in seen:
            seen[w.lower()] = w
    return ", ".join(seen.values())


class MicFeed:
    """One reader thread for the mic; wake word, recording and barge-in all
    take frames from its queue (oldest dropped when nobody reads)."""

    def __init__(self, mic: Mic):
        import queue
        import threading
        self.q: queue.Queue = queue.Queue(maxsize=64)
        self.Empty, self.Full, self.error = queue.Empty, queue.Full, None
        threading.Thread(target=self._run, args=(mic,), daemon=True).start()

    def _run(self, mic: Mic):
        try:
            for frame in mic.frames():
                while True:
                    try:
                        self.q.put_nowait(frame)
                        break
                    except self.Full:      # nobody reading: drop the oldest
                        try:
                            self.q.get_nowait()
                        except self.Empty:
                            pass
        except Exception as e:
            self.error = e

    def flush(self):
        while True:
            try:
                self.q.get_nowait()
            except self.Empty:
                return

    def get(self, timeout: float = 0.2):
        """Next 80 ms frame, or None after `timeout` (lets callers check flags)."""
        if self.error:
            raise RuntimeError(f"mic stopped: {self.error}")
        try:
            return self.q.get(timeout=timeout)
        except self.Empty:
            return None


class Speaker:
    """Text -> sentences -> TTS -> speakers on its own thread, so the first
    sentence plays while the LLM is still writing the next. stop() cuts it
    off (barge-in)."""
    SPLIT = re.compile(r"(?<=[.!?;:])\s+|\n+")
    MARKUP = re.compile(r"[*_#`>|]+|\[(.*?)\]\(.*?\)")

    def __init__(self, v: dict, np, sd):
        import queue
        import threading
        self.np, self.sd, self.out_dev = np, sd, v["output_device"] or None
        self.speed = float(v.get("tts_speed", 1.0))
        if tts_engine(v) == "kokoro":
            from kokoro_onnx import Kokoro
            kdir = VOICE_DATA / "kokoro"
            self.kokoro = Kokoro(str(kdir / v["kokoro_model"]), str(kdir / KOKORO_VOICES))
            self.kvoice = v["kokoro_voice"]
            self.klang = "en-gb" if self.kvoice[:1] == "b" else "en-us"
        else:
            self.kokoro = None
            try:
                from piper_tts import PiperVoice, SynthesisConfig
            except ImportError:  # piper-tts < 1.9
                from piper import PiperVoice, SynthesisConfig
            self.piper = PiperVoice.load(str(VOICE_DATA / "voices" / f"{v['tts_voice']}.onnx"))
            self.syn = SynthesisConfig(length_scale=1.0 / self.speed)
        self.q: queue.Queue = queue.Queue()
        self.lock = threading.Lock()
        self.idle = threading.Event()
        self.idle.set()
        self.pending, self.gen, self.buf = 0, 0, ""
        threading.Thread(target=self._run, daemon=True).start()

    # --- producer side -------------------------------------------------------
    def feed(self, piece: str):
        self.buf += piece
        parts = self.SPLIT.split(self.buf)
        self.buf = parts.pop()
        if len(self.buf) > 220:            # long clause without punctuation: cut at a comma/space
            cut = max(self.buf.rfind(", ", 0, 200), self.buf.rfind(" ", 0, 200))
            if cut > 40:
                parts.append(self.buf[:cut + 1])
                self.buf = self.buf[cut + 1:]
        for p in parts:
            self._put(p)

    def flush(self):
        buf, self.buf = self.buf, ""
        self._put(buf)

    def say(self, text: str):
        self.feed(text)
        self.flush()

    def _put(self, text: str):
        text = " ".join(self.MARKUP.sub(r"\1", text).split())
        if not any(c.isalnum() for c in text):
            return
        with self.lock:
            self.pending += 1
            self.idle.clear()
            self.q.put((self.gen, text))

    def busy(self) -> bool:
        return not self.idle.is_set()

    def wait(self):
        self.idle.wait()

    def stop(self):
        with self.lock:
            self.gen += 1
            self.buf = ""
        self.sd.stop()

    # --- worker ----------------------------------------------------------------
    def _run(self):
        while True:
            gen, text = self.q.get()
            try:
                if gen == self.gen:
                    self._speak(text, gen)
            except Exception as e:
                status(f"TTS error: {e}")
            finally:
                with self.lock:
                    self.pending -= 1
                    if self.pending == 0:
                        self.idle.set()

    def _speak(self, text: str, gen: int):
        if self.kokoro is not None:
            samples, rate = self.kokoro.create(text, voice=self.kvoice, speed=self.speed, lang=self.klang)
            self._play(samples, rate, gen)
            return
        for chunk in self.piper.synthesize(text, syn_config=self.syn):
            if gen != self.gen:
                return
            self._play(self.np.frombuffer(chunk.audio_int16_bytes, dtype=self.np.int16), chunk.sample_rate, gen)

    def _play(self, pcm, rate: int, gen: int):
        if gen != self.gen:
            return
        self.sd.play(pcm, rate, device=self.out_dev)
        stream = self.sd.get_stream()
        while stream.active:
            if gen != self.gen:
                self.sd.stop()
                return
            time.sleep(0.02)


PIDFILE = Path(os.environ.get("XDG_RUNTIME_DIR") or "/tmp") / "agent-voice.pid"


def push_to_talk() -> int:
    """`agent --ptt` (keybind): wake the running voice loop with SIGUSR1."""
    import signal
    try:
        pid = int(PIDFILE.read_text())
        cmd = Path(f"/proc/{pid}/cmdline").read_bytes()
        if b"agent" not in cmd or b"--voice" not in cmd:
            raise ProcessLookupError
        os.kill(pid, signal.SIGUSR1)
        return 0
    except (OSError, ValueError, ProcessLookupError):
        subprocess.run(["notify-send", "-a", "Agent", "Voice agent is not running",
                        "Start it: agent --voice, or systemctl --user start agent-voice"])
        return 1


class Voice:
    RATE = Mic.RATE
    FRAME = Mic.FRAME

    def __init__(self, cfg: dict, device=None):
        import threading

        import numpy as np
        import sounddevice as sd

        missing = voice_missing(cfg)
        if missing:
            raise RuntimeError(f"voice models missing ({', '.join(missing)}): run `agent --fetch-voice`")

        self.np, self.sd, self.v = np, sd, cfg["voice"]
        self.mic = Mic(self.v, device)
        self.out_dev = self.v["output_device"] or None
        self.wake = WakeWord(self.v)
        self.ww = self.wake.load()
        from openwakeword.vad import VAD
        self.vad = VAD()
        self.hotwords = hotwords(cfg) or None
        self.ptt = threading.Event()          # SIGUSR1 from `agent --ptt`
        self.confirming = threading.Event()   # barge-in watcher yields the mic

        self.paused = False                   # gaming mode: Whisper unloaded, wake word ignored
        self.stt = None
        if not gaming():
            self._load_stt()

        self.speaker = Speaker(self.v, np, sd)
        self.feed: MicFeed | None = None    # started by start(): --check only loads models

    def _load_stt(self):
        np = self.np
        self.stt = None
        if self.v["stt_device"] == "cuda":
            try:
                self.stt = self._whisper("cuda")
                list(self.stt.transcribe(np.zeros(self.RATE, dtype=np.float32))[0])  # loads cuDNN now
            except Exception as e:
                print(f"[voice] CUDA STT failed ({e}); using CPU", file=sys.stderr)
                self.stt = None
        if self.stt is None:
            self.stt = self._whisper("cpu")

    def check_gaming(self) -> bool:
        """Gaming mode (power-mode.sh flag): drop Whisper from the GPU and
        ignore the wake word until it ends; then load Whisper again."""
        if gaming():
            if not self.paused:
                import gc
                self.paused, self.stt = True, None
                gc.collect()
                bar_state("idle")
                status("gaming mode: voice paused, Whisper unloaded (resumes when gaming mode ends)")
            return True
        if self.paused:
            self.paused = False
            status("gaming mode off: loading Whisper, voice resumes")
            self._load_stt()
            bar_state("listening")
        return False

    def _whisper(self, device: str):
        from faster_whisper import WhisperModel
        # int8_float16 on CUDA: about half the VRAM of float16, same accuracy in practice
        ct = self.v.get("stt_compute", "int8_float16") if device == "cuda" else "int8"
        self.stt_device = device
        return WhisperModel(self.v["stt_model"], device=device, compute_type=ct,
                            download_root=str(VOICE_DATA / "whisper"), local_files_only=True)

    def transcribe(self, audio) -> str:
        """Whisper; on CUDA out-of-memory (the LLM holds the VRAM) move to CPU
        for the rest of the session and retry once."""
        if self.stt is None:
            self._load_stt()

        def run():
            segs, _ = self.stt.transcribe(audio, language="en", beam_size=int(self.v.get("beam_size", 5)),
                                          hotwords=self.hotwords, condition_on_previous_text=False)
            return " ".join(seg.text.strip() for seg in segs).strip()
        try:
            return run()
        except RuntimeError as e:
            if self.stt_device != "cuda" or "out of memory" not in str(e).lower():
                raise
            status("Whisper ran out of GPU memory (the LLM is using it): switching STT to CPU")
            self.stt = None
            self.stt = self._whisper("cpu")
            return run()

    def start(self):
        import atexit
        import signal
        self.feed = MicFeed(self.mic)
        signal.signal(signal.SIGUSR1, lambda *_: self.ptt.set())
        PIDFILE.write_text(str(os.getpid()))
        atexit.register(lambda: PIDFILE.exists() and PIDFILE.read_text() == str(os.getpid()) and PIDFILE.unlink())

    def beep(self, hz=880, ms=120, vol=0.2):
        t = self.np.linspace(0, ms / 1000, int(self.RATE * ms / 1000), endpoint=False)
        self.sd.play((vol * self.np.sin(2 * self.np.pi * hz * t)).astype(self.np.float32), self.RATE,
                     device=self.out_dev)
        self.sd.wait()

    def _wake(self, frame) -> float:
        return max(self.ww.predict(frame).values())

    def wait_wake(self) -> str:
        """Blocks until the wake word or push-to-talk; returns how."""
        self.ww.reset()
        self.feed.flush()
        self.ptt.clear()
        next_check = 0.0
        while True:
            frame = self.feed.get()
            if time.monotonic() >= next_check:
                next_check = time.monotonic() + 1.0
                was = self.paused
                if self.check_gaming() or was:
                    self.ww.reset()
            if self.paused:
                if self.ptt.is_set():
                    self.ptt.clear()
                    status("push-to-talk ignored: gaming mode is on")
                continue
            if self.ptt.is_set():
                self.ptt.clear()
                return "push-to-talk"
            if frame is not None and (score := self._wake(frame)) >= self.v["threshold"]:
                return f"{score:.2f}"

    def listen(self, start_timeout_s: float = 6.0, quiet: bool = False) -> str:
        """Record one request: starts on speech (Silero VAD, not loudness, so a
        hot or noisy mic still works), ends after [voice].silence_ms without it."""
        np = self.np
        fs = self.FRAME / self.RATE
        quiet_needed = self.v["silence_ms"] / 1000
        on, off = self.v.get("vad_on", 0.5), self.v.get("vad_off", 0.3)
        pre: list = []            # ~0.3 s before speech starts, so the first word isn't clipped
        frames: list = []
        started, silent, t = False, 0.0, 0.0
        self.vad.reset_states()
        self.feed.flush()
        while True:
            frame = self.feed.get(timeout=1.0)
            if frame is None:
                continue
            t += fs
            if t <= 0.25:         # beep tail
                continue
            p = speech_prob(self.vad, frame)
            if not started:
                pre = (pre + [frame])[-4:]
                if p >= on:
                    started, frames = True, pre[:]
                    bar_state("recording")
                elif t > start_timeout_s:
                    if not quiet:
                        status(f"no speech within {start_timeout_s:g} s")
                    return ""
                continue
            frames.append(frame)
            silent = 0.0 if p >= off else silent + fs
            if silent >= quiet_needed or t >= self.v["max_record_s"]:
                break
        status(f"recorded {len(frames) * fs:.1f} s, transcribing…")
        audio = np.concatenate(frames).astype(np.float32) / 32768.0
        text = self.transcribe(audio)
        if not text:
            status("transcript empty (mic too loud/noisy? check level in agent --voice-debug)")
        return text

    def watch(self, busy) -> bool:
        """While busy(): the wake word or push-to-talk interrupts (barge-in).
        True if interrupted."""
        barge = self.v.get("barge_in", True)
        self.ww.reset()
        self.ptt.clear()
        while busy():
            if self.confirming.is_set():     # confirm() is using the mic
                time.sleep(0.05)
                continue
            frame = self.feed.get(timeout=0.05)
            if self.ptt.is_set() or (barge and frame is not None and self._wake(frame) >= self.v["threshold"]):
                self.ptt.clear()
                return True
        return False

    def respond(self, agent: Agent, text: str) -> bool:
        """Ask the agent; speak the reply sentence by sentence as it streams.
        Returns True if the user interrupted (barge-in)."""
        import threading
        sp, out = self.speaker, {}

        def on_text(piece):
            if not agent.cancel.is_set():
                print(piece, end="", flush=True)
                sp.feed(piece)

        def run():
            try:
                out["reply"] = agent.ask(text, on_tool=show_tool, on_text=on_text)
            except Exception as e:
                out["error"] = e
            finally:
                if not agent.cancel.is_set():
                    sp.flush()

        t = threading.Thread(target=run, daemon=True)
        t.start()

        def busy():
            bar_state("speaking" if sp.busy() else "thinking")
            return t.is_alive() or sp.busy()

        if self.watch(busy):
            agent.cancel.set()
            sp.stop()
            print("\n[interrupted]", file=sys.stderr)
            t.join()
            return True
        print()
        if "error" in out:
            print(f"error: {out['error']}", file=sys.stderr)
            self.say(f"Error: {out['error']}")
        return False

    def say(self, text: str):
        if text:
            self.speaker.say(text)
            self.speaker.wait()

    def confirm(self, summary: str) -> bool:
        self.confirming.set()
        try:
            self.speaker.wait()          # let the sentence before the tool call finish
            print(f"\n── confirm (voice) ──\n{summary}", file=sys.stderr)
            self.say(f"Confirm: {summary.splitlines()[0]}. Say confirm to proceed.")
            self.beep(660)
            heard = self.listen().lower().strip(" .!?")
            ok = "confirm" in heard or heard in ("yes", "yes please", "do it", "go ahead")
            print(f"[voice confirm] heard {heard!r} -> {'yes' if ok else 'no'}", file=sys.stderr)
            self.say("OK." if ok else "Cancelled.")
            return ok
        finally:
            self.confirming.clear()


# =============================================================================
# Health check
# =============================================================================
NO_MODEL = ("no model set: `ollama pull <name>`, then set [llm].model in ~/.config/agent/local.toml "
            "or pass --model (`agent --models` lists pulled models)")


def build_index(cfg: dict) -> int:
    e = Embeddings(cfg)
    if not e.on:
        print("set [embeddings].model in ~/.config/agent/local.toml (an embedding model you pulled)", file=sys.stderr)
        return 2
    guard = Guard(cfg, lambda s: False)
    files = knowledge_files(cfg, guard)
    if not files:
        print("no files to index\n" + knowledge_report(cfg, guard), file=sys.stderr)
        return 2
    t = time.time()
    n, chunks = e.index_files(files, note=lambda m: print(f"\r\033[K{m}"[:160], end="", file=sys.stderr, flush=True))
    e.sync_notes(read_notes(cfg))
    print(f"\nindexed {n} changed of {len(files)} files ({chunks} chunks) in {time.time() - t:.0f} s -> {e.path}")
    return 0


def list_mcp(cfg: dict) -> int:
    servers = cfg.get("mcp", {}).get("servers", {})
    if not servers:
        print("no servers: add [mcp.servers.NAME] tables to ~/.config/agent/local.toml")
        return 2
    hub = mcp_hub(cfg)
    for name, spec in servers.items():
        if not spec.get("enabled"):
            print(f"{name}: disabled")
        elif hub and name in hub.servers:
            s = hub.servers[name]
            allow = set(spec.get("tools", []))
            print(f"{name}: {len(s.tools)} tools" + (f", {len(allow)} offered" if allow else "")
                  + (", confirm each call" if spec.get("confirm", True) else ""))
            for t in s.tools:
                mark = "+" if not allow or t["name"] in allow else " "
                desc = (t.get("description") or "").strip().splitlines()
                print(f"  {mark} {t['name']}: {desc[0][:90] if desc else ''}")
        else:
            print(f"{name}: FAILED: {hub.errors.get(name) if hub else '?'} (log ~/.local/state/agent/mcp-{name}.log)")
    return 0


def list_models(cfg: dict) -> int:
    import ollama
    models = ollama.Client(host=cfg["llm"]["host"]).list().models
    if not models:
        print("no models pulled (ollama pull <name>)")
    for m in models:
        mark = "*" if m.model in (cfg["llm"]["model"], f"{cfg['llm']['model']}:latest") else " "
        print(f"{mark} {m.model:40} {m.size / 2**30:6.1f} GiB")
    return 0


def check(cfg: dict, voice: bool) -> int:
    import ollama
    ok = True

    def res(name, good, detail=""):
        nonlocal ok
        ok &= good
        print(f"  {'ok ' if good else 'FAIL'} {name}{': ' + detail if detail else ''}")

    llm = cfg["llm"]
    print(f"  ·   machine: {machine()}")
    try:
        c = ollama.Client(host=llm["host"])
        names = [m.model for m in c.list().models]
        res("ollama reachable", True, f"{llm['host']}, {len(names)} model(s) pulled")
        if not llm["model"]:
            print(f"  warn {NO_MODEL}")
        elif llm["model"] not in names and f"{llm['model']}:latest" not in names:
            res("model pulled", False, f"{llm['model']} (ollama pull {llm['model']})")
        else:
            r = c.chat(model=llm["model"], think=False, options={"num_ctx": 4096},
                       messages=[{"role": "user", "content": "Check the uptime using a tool."}],
                       tools=[TOOLS[4]])
            calls = r.message.tool_calls or []
            res("tool call", bool(calls), f"{llm['model']}: " + (
                f"{calls[0].function.name}({dict(calls[0].function.arguments)})" if calls
                else (r.message.content or "")[:80]))
            ps = c.ps().models
            if ps:
                m = ps[0]
                res("on GPU", m.size_vram >= m.size,
                    f"{m.size_vram / 2**30:.1f}/{m.size / 2**30:.1f} GiB in VRAM")
    except Exception as e:
        res("ollama", False, str(e))

    res("claude on PATH", bool(shutil.which(cfg["claude"]["bin"])))
    host = cfg["peer"].get("host")
    if not host:
        print("  warn [peer].host not set (remote_command off)")
    else:
        r = subprocess.run(["ssh", "-o", "BatchMode=yes", "-o", "ConnectTimeout=5", host, "true"],
                           capture_output=True, text=True)
        print(f"  {'ok ' if r.returncode == 0 else 'warn'} ssh {host}"
              f"{'' if r.returncode == 0 else ': ' + r.stderr.strip()[:120]}")

    if voice:
        try:
            Voice(cfg)
            res("voice stack loads", True)
        except Exception as e:
            res("voice stack", False, f"{type(e).__name__}: {e}")
    return 0 if ok else 1


# =============================================================================
# Main
# =============================================================================
REPL_HELP = """/model NAME  switch model     /models  list pulled models
/tools       agent mode (tools)  /chat  plain chat (no tools)
/clear       forget the conversation       Ctrl-D  quit"""


def run_once(agent: Agent, text: str) -> int:
    """One request in a terminal: reply streams as it's written."""
    bar_state("thinking")
    try:
        agent.ask(text, on_tool=show_tool, on_text=lambda p: print(p, end="", flush=True))
        print()
    finally:
        bar_state("idle")
    return 0


def voice_loop(cfg: dict, voice: Voice, agent: Agent, log: ActionLog) -> int:
    v = cfg["voice"]
    wake = voice.wake.phrase
    follow_s = float(v.get("follow_up_s", 0))
    voice.start()
    print(f"[voice] mic {voice.mic.describe()}\n[voice] listening for '{wake}' or push-to-talk "
          f"(threshold {v['threshold']}; Ctrl-C to quit; no response? agent --voice-debug)", file=sys.stderr)
    mode = "wake"            # wake: wait for the wake word | request: listen now | follow: short window
    while True:
        if mode == "wake":
            bar_state("listening")
            how = voice.wait_wake()
            voice.beep()
            status(f"wake ({how}): say your request; it ends after {v['silence_ms'] / 1000:g} s of quiet")
        elif mode == "request":
            voice.beep()
            status("interrupted: say your request")
        else:
            voice.beep(1320, 60, 0.08)
            status(f"follow-up: {follow_s:g} s to say more without '{wake}'")
        bar_state("listening")
        try:
            heard = voice.listen(start_timeout_s=follow_s if mode == "follow" else 6.0, quiet=mode == "follow")
        except Exception as e:      # STT error: report, keep the loop alive
            status(f"error: {type(e).__name__}: {e}")
            log.write(tool="voice", args={}, status="error", output=str(e))
            voice.beep(440)
            mode = "wake"
            continue
        if not heard:
            if mode != "follow":
                voice.beep(440)
            status(f"listening for '{wake}'")
            mode = "wake"
            continue
        print(f"\033[36m> {heard}\033[0m", file=sys.stderr)
        log.write(tool="heard", args={"text": heard})
        if " ".join(re.sub(r"[^a-z ]", "", heard.lower()).split()) in STOP_WORDS:
            status("ok, cancelled")
            mode = "wake"
            continue
        status("thinking…")
        if voice.respond(agent, heard):
            mode = "request"
            continue
        mode = "follow" if follow_s > 0 and not gaming() else "wake"
        if mode == "wake":
            status(f"listening for '{wake}'")


def repl(cfg: dict, make_agent, chat: bool):
    agent = make_agent(chat)
    while True:
        mode = "chat" if agent.tools is None else "agent"
        print(f"{mode} · {cfg['llm']['model']} · /help", file=sys.stderr)
        while True:
            try:
                text = input("\033[36m›\033[0m ").strip()
            except EOFError:
                print()
                return 0
            if not text:
                continue
            cmd, _, arg = text.partition(" ")
            if cmd == "/help":
                print(REPL_HELP)
            elif cmd == "/models":
                try:
                    list_models(cfg)
                except Exception as e:
                    print(f"error: {e}", file=sys.stderr)
            elif cmd == "/model" and arg:
                cfg["llm"]["model"] = arg.strip()
                break
            elif cmd in ("/chat", "/tools"):
                agent = make_agent(cmd == "/chat")
                break
            elif cmd == "/clear":
                agent.reset()
                print("cleared", file=sys.stderr)
            else:
                try:
                    run_once(agent, text)
                except Exception as e:
                    print(f"\nerror: {e}", file=sys.stderr)


def main() -> int:
    ap = argparse.ArgumentParser(description="local manager agent")
    ap.add_argument("prompt", nargs="*", help="one request; omit for a REPL")
    ap.add_argument("--chat", action="store_true", help="plain chat, no tools")
    ap.add_argument("--voice", action="store_true", help="wake-word voice loop")
    ap.add_argument("--model", help="override [llm].model")
    ap.add_argument("--models", action="store_true", help="list pulled models")
    ap.add_argument("--check", action="store_true", help="health check (add --voice for voice libs)")
    ap.add_argument("--fetch-voice", action="store_true", help="download the voice models in [voice]")
    ap.add_argument("--voice-debug", action="store_true", help="live mic level + wake-word score, no LLM")
    ap.add_argument("--devices", action="store_true", help="list audio input devices")
    ap.add_argument("--device", help="input device number or name (overrides [voice].input_device)")
    ap.add_argument("--ptt", action="store_true", help="push-to-talk: wake the running --voice loop")
    ap.add_argument("--mcp", action="store_true", help="start the enabled MCP servers and list their tools")
    ap.add_argument("--index", action="store_true", help="(re)index the [knowledge] folders for search_notes")
    ap.add_argument("--file", "-f", action="append", default=[], metavar="PATH",
                    help="attach a file (PDF, image, text) to the request; repeatable")
    ap.add_argument("--threshold", type=float, help="wake-word threshold (overrides [voice].threshold)")
    a = ap.parse_args()
    if a.ptt:
        return push_to_talk()

    cfg = load_config()
    if a.model:
        cfg["llm"]["model"] = a.model
    if a.models:
        return list_models(cfg)
    if a.threshold is not None:
        cfg["voice"]["threshold"] = a.threshold
    if a.fetch_voice:
        return fetch_voice(cfg)
    if a.devices:
        list_inputs()
        return 0
    if a.voice_debug:
        return voice_debug(cfg, a.device)
    if a.check:
        return check(cfg, voice=a.voice)
    if a.index:
        return build_index(cfg)
    if a.mcp:
        return list_mcp(cfg)
    if not cfg["llm"]["model"]:
        print(NO_MODEL, file=sys.stderr)
        return 2

    log = ActionLog(cfg)
    voice = Voice(cfg, a.device) if a.voice else None
    guard = Guard(cfg, voice.confirm if voice else tty_confirm)
    tools = Tools(cfg, guard, log, voice_mode=bool(voice))
    atexit.register(bar_reset)

    def make_agent(chat: bool) -> Agent:
        return Agent(cfg, None if chat else tools)

    log.write(tool="session", args={"mode": "voice" if voice else ("chat" if a.chat else "text"),
                                    "model": cfg["llm"]["model"]})

    if voice:
        return voice_loop(cfg, voice, make_agent(False), log)

    if a.file:
        if a.chat:
            print("--file needs agent mode (tools), not --chat", file=sys.stderr)
            return 2
        files = "\n".join(f"[Attached: {Path(f).expanduser().resolve()}]" for f in a.file)
        return run_once(make_agent(False), (" ".join(a.prompt) or "Summarize this.") + "\n" + files)

    if a.prompt:
        return run_once(make_agent(a.chat), " ".join(a.prompt))

    return repl(cfg, make_agent, a.chat)


if __name__ == "__main__":
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        print()
        sys.exit(130)
