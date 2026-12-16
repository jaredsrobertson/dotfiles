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
    agent --check [--voice]     health check (Ollama, model, tool call, voice libs)

REPL: /model NAME, /models, /chat, /tools, /clear.

Run through ~/.local/bin/agent (venv + CUDA lib path). Config:
~/.config/agent/config.toml, overrides in ~/.config/agent/local.toml.

Tools: read_file, list_dir, edit_file, write_file (dotfiles roots only),
run_command (argv whitelist, no shell), remote_command (same whitelist on the
other machine over SSH/Tailscale), claude_code (`claude -p` headless coding job).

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
import datetime as dt
import difflib
import fnmatch
import json
import os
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
        self.deny = [os.path.expanduser(d) for d in cfg["files"]["deny"]]
        c = cfg["commands"]
        self.safe = [shlex.split(x) for x in c["safe"]]
        self.confirm_list = [shlex.split(x) for x in c["confirm"]]
        self.deny_args = c.get("deny_args", [])
        self.claude_dirs = [xpath(d) for d in cfg["claude"]["workdirs"]]
        self.confirm_fn = confirm_fn

    # --- paths ---------------------------------------------------------------
    def path(self, p: str) -> Path:
        rp = xpath(p)
        if not any(rp == r or r in rp.parents for r in self.roots):
            raise Refused(f"{rp} is outside the allowed roots")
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
]


def uwsm_session() -> bool:
    """hypr/session.lua exports DOTFILES_UWSM=1 to the systemd user manager
    when the session runs under uwsm; read it there, since this process may
    be an SSH login without the session's environment."""
    if os.environ.get("DOTFILES_UWSM"):
        return True
    try:
        env = subprocess.run(["systemctl", "--user", "show-environment"], capture_output=True,
                             text=True, timeout=5).stdout
    except Exception:
        return False
    return "DOTFILES_UWSM=1" in env.splitlines()


class Tools:
    def __init__(self, cfg: dict, guard: Guard, log: ActionLog):
        self.cfg, self.g, self.log = cfg, guard, log

    WRITE_TOOLS = ("write_file", "edit_file")

    def new_turn(self):
        self.claude_failed = None  # reason, once claude_code was refused/failed this turn

    def dispatch(self, name: str, args: dict) -> str:
        fn = getattr(self, f"t_{name}", None)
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

    # --- files ---------------------------------------------------------------
    def t_read_file(self, path):
        p = self.g.path(path)
        if p.stat().st_size > 400_000:
            raise Refused("file over 400 KB")
        return p.read_text(errors="replace")

    def t_list_dir(self, path):
        p = self.g.path(path)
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
    def _hypr_exec(self, cmd: str) -> str:
        """Start `cmd` through Hyprland, so it lands on the session's screen
        even when the agent runs over SSH; under uwsm as its own app unit
        (same as keybinds.lua `run`). The Lua long string needs no escaping."""
        if "]==]" in cmd:
            raise Refused("unsupported characters in command")
        if uwsm_session():
            cmd = f"uwsm app -- {cmd}"
        line = f"hl.dsp.exec_cmd([==[{cmd}]==])"
        r = subprocess.run(["hyprctl", "dispatch", line], capture_output=True, text=True, timeout=10,
                           stdin=subprocess.DEVNULL)
        out = (r.stdout + r.stderr).strip()
        if r.returncode or (out and out.lower() != "ok"):
            return f"ERROR: hyprctl: {out or r.returncode}"
        return "ok"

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
        r = subprocess.run(["quickshell", "ipc", "call", "shell", fn, *map(str, args)], capture_output=True,
                           text=True, timeout=10, stdin=subprocess.DEVNULL)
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

Rules:
- Use tools for facts; never invent file contents or command output. Read a file before editing it.
- Small config edits: edit_file. Real coding work, or anything the user asks Claude (Claude Code) to do:
  claude_code with a self-contained task. claude_code workdirs: {claude_dirs}.
- If claude_code is refused or fails, report the reason to the user. Never do that job yourself with other tools.
- Commands are whitelisted and run without a shell. If a tool is REFUSED, say so; do not retry variations to get around it.
- Writes and risky commands ask the user; a decline is final for that action.
- Desktop: open_url for web pages, launch_app for apps ({apps}), music for playing songs or artists by name
  and play/pause/next. "Play X" means music(action=play, query=X), not a browser.
- Replies may be spoken aloud: short, plain sentences, no markdown tables, no code blocks unless asked."""


def machine() -> str:
    """'laptop (NVIDIA ..., 8 GiB VRAM)' — same detection as hypr/hw.lua: a battery means laptop."""
    role = "laptop" if list(Path("/sys/class/power_supply").glob("BAT*")) else "desktop"
    try:
        gpu = subprocess.run(["nvidia-smi", "--query-gpu=name,memory.total", "--format=csv,noheader"],
                             capture_output=True, text=True, timeout=5).stdout.strip().splitlines()[0]
        return f"{role} ({gpu})"
    except Exception:
        return role


def system_prompt(cfg: dict) -> str:
    host = cfg["peer"].get("host")
    peer = f"reach the other machine ({host}) with remote_command." if host else "remote_command is not configured."
    dirs = ", ".join(cfg["claude"]["workdirs"])
    apps = ", ".join(cfg.get("apps", {})) or "none configured"
    return SYSTEM.format(machine=machine(), peer=peer, claude_dirs=dirs, apps=apps)


CHAT_SYSTEM = "You are a helpful assistant running locally. Be concise."


def llm_options(cfg: dict) -> dict:
    n = cfg["llm"].get("num_ctx", 0)
    return {"num_ctx": n} if n else {}


class Agent:
    """tools=None: plain chat (no tools, streamed)."""

    def __init__(self, cfg: dict, tools: Tools | None):
        import ollama  # venv dependency
        self.cfg, self.tools = cfg, tools
        self.client = ollama.Client(host=cfg["llm"]["host"])
        self.reset()

    def reset(self):
        self.messages: list = [{"role": "system", "content": system_prompt(self.cfg) if self.tools else CHAT_SYSTEM}]

    def _trim(self, keep: int = 60):
        if len(self.messages) <= keep:
            return
        rest = self.messages[-keep:]
        while rest and (rest[0]["role"] if isinstance(rest[0], dict) else rest[0].role) != "user":
            rest.pop(0)
        self.messages = [self.messages[0], *rest]

    def ask(self, text: str, on_tool=None) -> str:
        llm = self.cfg["llm"]
        self.messages.append({"role": "user", "content": text})
        self._trim()
        if self.tools is None:
            return self._chat_stream()
        self.tools.new_turn()
        for _ in range(llm["max_steps"]):
            resp = self.client.chat(model=llm["model"], messages=self.messages, tools=TOOLS,
                                    think=llm.get("think", False), options=llm_options(self.cfg))
            msg = resp.message
            self.messages.append(msg)
            if not msg.tool_calls:
                return (msg.content or "").strip()
            for call in msg.tool_calls:
                name, args = call.function.name, dict(call.function.arguments or {})
                if on_tool:
                    on_tool(name, args)
                out = self.tools.dispatch(name, args)
                if on_tool and out.startswith(("REFUSED", "ERROR")):
                    on_tool(name, args, result=out)
                self.messages.append({"role": "tool", "content": out, "tool_name": name})
        return "Stopped: too many tool steps for one request."

    def _chat_stream(self) -> str:
        llm, parts = self.cfg["llm"], []
        for chunk in self.client.chat(model=llm["model"], messages=self.messages, stream=True,
                                      think=llm.get("think", False), options=llm_options(self.cfg)):
            piece = chunk.message.content or ""
            parts.append(piece)
            print(piece, end="", flush=True)
        print()
        text = "".join(parts).strip()
        self.messages.append({"role": "assistant", "content": text})
        return text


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


def voice_missing(cfg: dict) -> list[str]:
    """Voice model files not on disk yet (nothing is downloaded implicitly)."""
    import openwakeword
    v, missing = cfg["voice"], []
    ww_dir = Path(openwakeword.__file__).parent / "resources/models"
    if not list(ww_dir.glob(f"{v['wakeword']}*.onnx")):
        missing.append(f"wake word {v['wakeword']}")
    if not (VOICE_DATA / "voices" / f"{v['tts_voice']}.onnx").exists():
        missing.append(f"Piper voice {v['tts_voice']}")
    try:
        from faster_whisper import download_model
        download_model(v["stt_model"], local_files_only=True, cache_dir=str(VOICE_DATA / "whisper"))
    except Exception:
        missing.append(f"Whisper {v['stt_model']}")
    return missing


def fetch_voice(cfg: dict) -> int:
    """Explicit, user-run download of the three voice models in [voice]."""
    from faster_whisper import download_model
    from openwakeword.utils import download_models
    v = cfg["voice"]
    print(f"wake word: {v['wakeword']}")
    download_models(model_names=[v["wakeword"]])
    print(f"Whisper: {v['stt_model']}")
    download_model(v["stt_model"], cache_dir=str(VOICE_DATA / "whisper"))
    print(f"Piper voice: {v['tts_voice']}")
    vdir = VOICE_DATA / "voices"
    vdir.mkdir(parents=True, exist_ok=True)
    try:
        import piper_tts  # noqa: F401
        mod = "piper_tts.download_voices"
    except ImportError:
        mod = "piper.download_voices"
    r = subprocess.run([sys.executable, "-m", mod, "--download-dir", str(vdir), v["tts_voice"]], cwd=vdir)
    left = voice_missing(cfg)
    print("missing: " + ", ".join(left) if left else "voice models ready")
    return 1 if left or r.returncode else 0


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
    from openwakeword.model import Model
    v = cfg["voice"]
    list_inputs()
    mic = Mic(v, device)
    ww = Model(wakeword_models=[v["wakeword"]], inference_framework="onnx")
    from openwakeword.vad import VAD
    vad = VAD()
    thr = v["threshold"]
    print(f"\nusing {mic.describe()}\nwake word '{v['wakeword']}', threshold {thr}. "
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


class Voice:
    RATE = Mic.RATE
    FRAME = Mic.FRAME

    def __init__(self, cfg: dict, device=None):
        import numpy as np
        import sounddevice as sd
        from faster_whisper import WhisperModel
        from openwakeword.model import Model
        try:
            from piper_tts import PiperVoice
        except ImportError:  # piper-tts < 1.9
            from piper import PiperVoice

        missing = voice_missing(cfg)
        if missing:
            raise RuntimeError(f"voice models missing ({', '.join(missing)}): run `agent --fetch-voice`")

        self.np, self.sd, self.v = np, sd, cfg["voice"]
        self.mic = Mic(self.v, device)
        self.out_dev = self.v["output_device"] or None
        self.ww = Model(wakeword_models=[self.v["wakeword"]], inference_framework="onnx")
        from openwakeword.vad import VAD
        self.vad = VAD()

        wkw = {"download_root": str(VOICE_DATA / "whisper"), "local_files_only": True}
        self.stt = None
        if self.v["stt_device"] == "cuda":
            try:
                self.stt = WhisperModel(self.v["stt_model"], device="cuda", compute_type="float16", **wkw)
                list(self.stt.transcribe(np.zeros(self.RATE, dtype=np.float32))[0])  # loads cuDNN now
            except Exception as e:
                print(f"[voice] CUDA STT failed ({e}); using CPU", file=sys.stderr)
                self.stt = None
        if self.stt is None:
            self.stt = WhisperModel(self.v["stt_model"], device="cpu", compute_type="int8", **wkw)

        self.tts = PiperVoice.load(str(VOICE_DATA / "voices" / f"{self.v['tts_voice']}.onnx"))

    def beep(self, hz=880, ms=120):
        t = self.np.linspace(0, ms / 1000, int(self.RATE * ms / 1000), endpoint=False)
        self.sd.play((0.2 * self.np.sin(2 * self.np.pi * hz * t)).astype(self.np.float32), self.RATE,
                     device=self.out_dev)
        self.sd.wait()

    def wait_wake(self):
        self.ww.reset()
        for _, score in wake_scores(self.ww, self.mic):
            if score >= self.v["threshold"]:
                return score

    def listen(self, start_timeout_s: float = 6.0) -> str:
        """Record one request: starts on speech (Silero VAD, not loudness, so a
        hot or noisy mic still works), ends after [voice].silence_ms without it."""
        np = self.np
        fs = self.FRAME / self.RATE
        quiet_needed = self.v["silence_ms"] / 1000
        on, off = self.v.get("vad_on", 0.5), self.v.get("vad_off", 0.3)
        pre: list = []            # ~0.3 s before speech starts, so the first word isn't clipped
        frames: list = []
        started, quiet, t = False, 0.0, 0.0
        self.vad.reset_states()
        with closing(self.mic.frames()) as mic:
            for frame in mic:
                t += fs
                if t <= 0.25:     # beep tail
                    continue
                p = speech_prob(self.vad, frame)
                if not started:
                    pre = (pre + [frame])[-4:]
                    if p >= on:
                        started, frames = True, pre[:]
                    elif t > start_timeout_s:
                        status(f"no speech within {start_timeout_s:g} s")
                        return ""
                    continue
                frames.append(frame)
                quiet = 0.0 if p >= off else quiet + fs
                if quiet >= quiet_needed or t >= self.v["max_record_s"]:
                    break
        dur = len(frames) * fs
        status(f"recorded {dur:.1f} s, transcribing…")
        audio = np.concatenate(frames).astype(np.float32) / 32768.0
        segs, _ = self.stt.transcribe(audio, language="en", beam_size=1)
        text = " ".join(seg.text.strip() for seg in segs).strip()
        if not text:
            status("transcript empty (mic too loud/noisy? check level in agent --voice-debug)")
        return text

    def say(self, text: str):
        if not text:
            return
        for chunk in self.tts.synthesize(text):
            pcm = self.np.frombuffer(chunk.audio_int16_bytes, dtype=self.np.int16)
            self.sd.play(pcm, chunk.sample_rate, device=self.out_dev)
            self.sd.wait()

    def confirm(self, summary: str) -> bool:
        print(f"\n── confirm (voice) ──\n{summary}", file=sys.stderr)
        self.say(f"Confirm: {summary.splitlines()[0]}. Say confirm to proceed.")
        self.beep(660)
        heard = self.listen().lower().strip(" .!?")
        ok = "confirm" in heard or heard in ("yes", "yes please", "do it", "go ahead")
        print(f"[voice confirm] heard {heard!r} -> {'yes' if ok else 'no'}", file=sys.stderr)
        self.say("OK." if ok else "Cancelled.")
        return ok


# =============================================================================
# Health check
# =============================================================================
NO_MODEL = ("no model set: `ollama pull <name>`, then set [llm].model in ~/.config/agent/local.toml "
            "or pass --model (`agent --models` lists pulled models)")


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
                    reply = agent.ask(text, on_tool=show_tool)
                    if agent.tools is not None:  # chat mode already streamed it
                        print(reply)
                except Exception as e:
                    print(f"error: {e}", file=sys.stderr)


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
    ap.add_argument("--threshold", type=float, help="wake-word threshold (overrides [voice].threshold)")
    a = ap.parse_args()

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
    if not cfg["llm"]["model"]:
        print(NO_MODEL, file=sys.stderr)
        return 2

    log = ActionLog(cfg)
    voice = Voice(cfg, a.device) if a.voice else None
    guard = Guard(cfg, voice.confirm if voice else tty_confirm)
    tools = Tools(cfg, guard, log)

    def make_agent(chat: bool) -> Agent:
        return Agent(cfg, None if chat else tools)

    log.write(tool="session", args={"mode": "voice" if voice else ("chat" if a.chat else "text"),
                                    "model": cfg["llm"]["model"]})

    if voice:
        agent = make_agent(False)
        print(f"[voice] mic {voice.mic.describe()}\n[voice] listening for '{cfg['voice']['wakeword']}' "
              f"(threshold {cfg['voice']['threshold']}; Ctrl-C to quit; no response? agent --voice-debug)",
              file=sys.stderr)
        wake = cfg["voice"]["wakeword"].replace("_", " ")

        while True:
            score = voice.wait_wake()
            voice.beep()
            status(f"wake ({score:.2f}): say your request now; it ends after "
                   f"{cfg['voice']['silence_ms'] / 1000:g} s of quiet")
            heard = voice.listen()
            if not heard:
                voice.beep(440)
                status(f"say '{wake}' again")
                continue
            print(f"\033[36m> {heard}\033[0m", file=sys.stderr)
            log.write(tool="heard", args={"text": heard})
            status("thinking…")
            try:
                reply = agent.ask(heard, on_tool=show_tool)
            except Exception as e:
                reply = f"Error: {e}"
            print(reply)
            voice.say(reply)
            status(f"listening for '{wake}'")

    if a.prompt:
        agent = make_agent(a.chat)
        reply = agent.ask(" ".join(a.prompt), on_tool=show_tool)
        if not a.chat:
            print(reply)
        return 0

    return repl(cfg, make_agent, a.chat)


if __name__ == "__main__":
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        print()
        sys.exit(130)
