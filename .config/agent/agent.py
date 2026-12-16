#!/usr/bin/env python3
"""
agent.py — local "manager" agent: Ollama LLM + tools + optional voice.

    agent                       text REPL (works over SSH)
    agent "restart quickshell"  one request, then exit
    agent --voice               wake word -> speech -> agent -> speech
    agent --check               health check (Ollama, model, tool call, voice libs)

Run through ~/.local/bin/agent (venv + CUDA lib path). Config:
~/.config/agent/config.toml, overrides in ~/.config/agent/local.toml.

Tools: read_file, list_dir, edit_file, write_file (dotfiles roots only),
run_command (argv whitelist, no shell), laptop_command (same whitelist over
SSH/Tailscale), claude_code (`claude -p` headless coding job).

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
import tomllib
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
        rp = xpath(p)
        if not rp.is_dir():
            raise Refused(f"{rp} is not a directory")
        if not any(rp == r or r in rp.parents for r in self.claude_dirs):
            raise Refused(f"{rp} is not under a [claude].workdirs entry")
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
    _fn("laptop_command", "Run a whitelisted command on the laptop over SSH (Tailscale). Same whitelist.",
        {"command": S}, ["command"]),
    _fn("claude_code", "Hand a coding job to Claude Code (headless). Use for real code changes in a project, "
        "not for small config edits you can do with edit_file. Returns Claude's summary.",
        {"task": {"type": "string", "description": "complete, self-contained instructions"},
         "workdir": {"type": "string", "description": "project directory"}},
        ["task", "workdir"]),
]


class Tools:
    def __init__(self, cfg: dict, guard: Guard, log: ActionLog):
        self.cfg, self.g, self.log = cfg, guard, log

    def dispatch(self, name: str, args: dict) -> str:
        fn = getattr(self, f"t_{name}", None)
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

    def t_laptop_command(self, command):
        argv = shlex.split(command)
        tier = self.g.classify(argv)
        lp = self.cfg["laptop"]
        target = f"{lp['user']}@{lp['host']}" if lp.get("user") else lp["host"]
        if tier == "confirm" and not self.g.ask(f"Run on {target}: {command}"):
            raise Refused("user declined")
        remote = 'PATH="$HOME/.local/bin:$PATH" ' + shlex.join(expand_argv(argv, remote=True))
        ssh = ["ssh", "-o", "BatchMode=yes", "-o", f"ConnectTimeout={lp['connect_timeout']}", target, remote]
        return self._run(ssh, self.cfg["commands"]["timeout"])

    # --- Claude Code -----------------------------------------------------------
    def t_claude_code(self, task, workdir):
        c = self.cfg["claude"]
        wd = self.g.workdir(workdir)
        if not shutil.which(c["bin"]):
            return f"ERROR: `{c['bin']}` not found on PATH"
        if not self.g.ask(f"Claude Code job in {wd}:\n{task}"):
            raise Refused("user declined")
        argv = [c["bin"], "-p", task, "--output-format", "json",
                "--permission-mode", c["permission_mode"],
                "--allowedTools", c["allowed_tools"], "--max-turns", str(c["max_turns"])]
        r = subprocess.run(argv, cwd=wd, capture_output=True, text=True, timeout=c["timeout"],
                           stdin=subprocess.DEVNULL)
        try:
            j = json.loads(r.stdout)
            return (f"exit {r.returncode}, turns {j.get('num_turns')}, cost ${j.get('total_cost_usd', 0):.2f}\n"
                    f"{j.get('result', '')}")
        except json.JSONDecodeError:
            return f"exit {r.returncode}\n{r.stdout}\n{r.stderr}"


# =============================================================================
# Agent loop
# =============================================================================
SYSTEM = """You are the local manager agent on Jared's CachyOS + Hyprland desktop (Ryzen 9800X3D, RTX 3080 Ti).
Dotfiles: bare git repo ~/.dotfiles with work tree ~ (`dotfiles status` etc. via run_command).
Layout: ~/.config/hypr/*.lua (Hyprland Lua config, hosts/ per machine), ~/.config/quickshell/ (bar, QML),
~/.config/scripts/, ~/.local/bin/theme-switch, ~/bootstrap.sh. Hyprland reloads on save; check `hyprctl configerrors`.
QuickShell runs as user unit `quickshell`. The laptop shares the same dotfiles; reach it with laptop_command.

Rules:
- Use tools for facts; never invent file contents or command output. Read a file before editing it.
- Small config edits: edit_file. Real coding work in a project: claude_code with a self-contained task.
- Commands are whitelisted and run without a shell. If a tool is REFUSED, say so; do not retry variations to get around it.
- Writes and risky commands ask the user; a decline is final for that action.
- Replies may be spoken aloud: short, plain sentences, no markdown tables, no code blocks unless asked."""


class Agent:
    def __init__(self, cfg: dict, tools: Tools):
        import ollama  # venv dependency
        self.cfg, self.tools = cfg, tools
        self.client = ollama.Client(host=cfg["llm"]["host"])
        self.messages: list = [{"role": "system", "content": SYSTEM}]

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
        for _ in range(llm["max_steps"]):
            resp = self.client.chat(model=llm["model"], messages=self.messages, tools=TOOLS,
                                    think=llm.get("think", False),
                                    options={"num_ctx": llm["num_ctx"]})
            msg = resp.message
            self.messages.append(msg)
            if not msg.tool_calls:
                return (msg.content or "").strip()
            for call in msg.tool_calls:
                name, args = call.function.name, dict(call.function.arguments or {})
                if on_tool:
                    on_tool(name, args)
                out = self.tools.dispatch(name, args)
                self.messages.append({"role": "tool", "content": out, "tool_name": name})
        return "Stopped: too many tool steps for one request."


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


def show_tool(name, args):
    brief = args.get("command") or args.get("path") or args.get("workdir") or ""
    print(f"\033[2m· {name} {brief}\033[0m", file=sys.stderr)


# =============================================================================
# Voice: openWakeWord -> faster-whisper -> agent -> Piper
# =============================================================================
class Voice:
    RATE = 16000
    FRAME = 1280  # 80 ms, what openWakeWord expects

    def __init__(self, cfg: dict):
        import numpy as np
        import sounddevice as sd
        from faster_whisper import WhisperModel
        from openwakeword.model import Model
        try:
            from piper_tts import PiperVoice
        except ImportError:  # piper-tts < 1.9
            from piper import PiperVoice

        self.np, self.sd, self.v = np, sd, cfg["voice"]
        self.in_dev = self.v["input_device"] or None
        self.out_dev = self.v["output_device"] or None
        self.ww = Model(wakeword_models=[self.v["wakeword"]], inference_framework="onnx")

        self.stt = None
        if self.v["stt_device"] == "cuda":
            try:
                self.stt = WhisperModel(self.v["stt_model"], device="cuda", compute_type="float16")
                list(self.stt.transcribe(np.zeros(self.RATE, dtype=np.float32))[0])  # loads cuDNN now
            except Exception as e:
                print(f"[voice] CUDA STT failed ({e}); using CPU", file=sys.stderr)
                self.stt = None
        if self.stt is None:
            self.stt = WhisperModel(self.v["stt_model"], device="cpu", compute_type="int8")

        voice_dir = HOME / ".local/share/agent/voices"
        self.tts = PiperVoice.load(str(voice_dir / f"{self.v['tts_voice']}.onnx"))

    def beep(self, hz=880, ms=120):
        t = self.np.linspace(0, ms / 1000, int(self.RATE * ms / 1000), endpoint=False)
        self.sd.play((0.2 * self.np.sin(2 * self.np.pi * hz * t)).astype(self.np.float32), self.RATE,
                     device=self.out_dev)
        self.sd.wait()

    def wait_wake(self):
        self.ww.reset()
        with self.sd.InputStream(samplerate=self.RATE, channels=1, dtype="int16",
                                 blocksize=self.FRAME, device=self.in_dev) as s:
            while True:
                frame, _ = s.read(self.FRAME)
                if max(self.ww.predict(frame[:, 0]).values()) >= self.v["threshold"]:
                    return

    def listen(self, start_timeout_s: float = 6.0) -> str:
        np, frames = self.np, []
        fs = self.FRAME / self.RATE
        quiet_needed = self.v["silence_ms"] / 1000
        floor, started, quiet, t = None, False, 0.0, 0.0
        with self.sd.InputStream(samplerate=self.RATE, channels=1, dtype="int16",
                                 blocksize=self.FRAME, device=self.in_dev) as s:
            while t < self.v["max_record_s"]:
                frame, _ = s.read(self.FRAME)
                frame = frame[:, 0].copy()
                t += fs
                rms = float(np.sqrt(np.mean(frame.astype(np.float32) ** 2)))
                if floor is None:
                    floor = rms
                    continue
                loud = rms > max(3 * floor, 400)
                if not started:
                    floor = 0.9 * floor + 0.1 * rms if not loud else floor
                    if loud:
                        started = True
                    elif t > start_timeout_s:
                        return ""
                if started:
                    frames.append(frame)
                    quiet = 0.0 if loud else quiet + fs
                    if quiet >= quiet_needed:
                        break
        if not frames:
            return ""
        audio = np.concatenate(frames).astype(np.float32) / 32768.0
        segs, _ = self.stt.transcribe(audio, language="en", vad_filter=True, beam_size=1)
        return " ".join(seg.text.strip() for seg in segs).strip()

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
def check(cfg: dict, voice: bool) -> int:
    import ollama
    ok = True

    def res(name, good, detail=""):
        nonlocal ok
        ok &= good
        print(f"  {'ok ' if good else 'FAIL'} {name}{': ' + detail if detail else ''}")

    llm = cfg["llm"]
    try:
        c = ollama.Client(host=llm["host"])
        names = [m.model for m in c.list().models]
        res("ollama reachable", True, llm["host"])
        res("model pulled", llm["model"] in names or f"{llm['model']}:latest" in names, llm["model"])
        r = c.chat(model=llm["model"], think=False, options={"num_ctx": 4096},
                   messages=[{"role": "user", "content": "Check the uptime using a tool."}],
                   tools=[TOOLS[4]])
        calls = r.message.tool_calls or []
        res("tool call", bool(calls), f"{calls[0].function.name}({dict(calls[0].function.arguments)})" if calls
            else (r.message.content or "")[:80])
        ps = c.ps().models
        if ps:
            m = ps[0]
            res("on GPU", m.size_vram >= m.size, f"{m.size_vram / 2**30:.1f}/{m.size / 2**30:.1f} GiB in VRAM")
    except Exception as e:
        res("ollama", False, str(e))

    res("claude on PATH", bool(shutil.which(cfg["claude"]["bin"])))
    lp = cfg["laptop"]
    r = subprocess.run(["ssh", "-o", "BatchMode=yes", "-o", "ConnectTimeout=5", lp["host"], "true"],
                       capture_output=True, text=True)
    print(f"  {'ok ' if r.returncode == 0 else 'warn'} ssh {lp['host']}"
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
def main() -> int:
    ap = argparse.ArgumentParser(description="local manager agent")
    ap.add_argument("prompt", nargs="*", help="one request; omit for a REPL")
    ap.add_argument("--voice", action="store_true", help="wake-word voice loop")
    ap.add_argument("--check", action="store_true", help="health check and exit")
    ap.add_argument("--model", help="override [llm].model")
    a = ap.parse_args()

    cfg = load_config()
    if a.model:
        cfg["llm"]["model"] = a.model
    if a.check:
        return check(cfg, voice=a.voice)

    log = ActionLog(cfg)
    voice = Voice(cfg) if a.voice else None
    guard = Guard(cfg, voice.confirm if voice else tty_confirm)
    agent = Agent(cfg, Tools(cfg, guard, log))
    log.write(tool="session", args={"mode": "voice" if voice else "text", "model": cfg["llm"]["model"]})

    if voice:
        print(f"[voice] listening for '{cfg['voice']['wakeword']}' (Ctrl-C to quit)", file=sys.stderr)
        while True:
            voice.wait_wake()
            voice.beep()
            heard = voice.listen()
            if not heard:
                continue
            print(f"> {heard}", file=sys.stderr)
            log.write(tool="heard", args={"text": heard})
            try:
                reply = agent.ask(heard, on_tool=show_tool)
            except Exception as e:
                reply = f"Error: {e}"
            print(reply)
            voice.say(reply)

    if a.prompt:
        print(agent.ask(" ".join(a.prompt), on_tool=show_tool))
        return 0

    print(f"agent · {cfg['llm']['model']} · Ctrl-D to quit", file=sys.stderr)
    while True:
        try:
            text = input("\033[36m›\033[0m ").strip()
        except EOFError:
            print()
            return 0
        if not text:
            continue
        try:
            print(agent.ask(text, on_tool=show_tool))
        except Exception as e:
            print(f"error: {e}", file=sys.stderr)


if __name__ == "__main__":
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        print()
        sys.exit(130)
