"""mpv for YouTube audio: process, JSON IPC commands, change observer.

mpv's playlist is the YouTube queue. One observer connection watches the
properties the panel shows and calls on_change() on every change, so the
daemon pushes status instead of polling. A daemon restart (QuickShell reload)
re-adopts an mpv that is still playing.
"""

import json
import os
import socket
import subprocess
import threading
import time

SOCKET = os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/tmp"), "music-mpv.sock")
OBSERVED = ["pause", "duration", "path", "playlist-pos", "playlist-count",
            "loop-playlist", "volume"]


def _connect(timeout=1.0):
    s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    s.settimeout(timeout)
    s.connect(SOCKET)
    return s


def video_id(text):
    """11-char video id from a yt:video:ID uri or any YouTube URL."""
    from .youtube import URL_RE
    if not text:
        return ""
    if text.startswith("yt:video:"):
        return text[len("yt:video:"):]
    m = URL_RE.search(text)
    return m.group(1) if m else ""


def _url(vid):
    return f"https://www.youtube.com/watch?v={vid}"


class Mpv:
    def __init__(self, on_change):
        self._on_change = on_change
        self._proc = None
        self._lock = threading.Lock()
        self._req = 0
        self._gen = 0                # observer generation (one per mpv process)
        self.pending = ""            # video id that was started but is not playing yet
        if self.command("get_property", "pid") is not None:
            self._observe()          # adopt an mpv left playing by a previous daemon

    # ── IPC ──────────────────────────────────────────────────────────────

    def command(self, *args):
        """Run one command; returns its data (True when there is none), None on error."""
        with self._lock:
            self._req += 1
            rid = self._req
        try:
            s = _connect()
        except OSError:
            return None
        try:
            s.sendall((json.dumps({"command": list(args), "request_id": rid}) + "\n").encode())
            buf = b""
            while True:
                chunk = s.recv(65536)
                if not chunk:
                    return None
                buf += chunk
                while b"\n" in buf:
                    line, buf = buf.split(b"\n", 1)
                    try:
                        msg = json.loads(line)
                    except ValueError:
                        continue
                    if msg.get("request_id") != rid:
                        continue        # an event broadcast, not our reply
                    if msg.get("error") != "success":
                        return None
                    return msg.get("data", True)
        except OSError:
            return None
        finally:
            s.close()

    def get(self, prop):
        return self.command("get_property", prop)

    def set(self, prop, value):
        return self.command("set_property", prop, value)

    # ── state ────────────────────────────────────────────────────────────

    def active(self):
        if self._proc is not None and self._proc.poll() is None:
            return True
        return os.path.exists(SOCKET) and self.get("pid") is not None

    def ready(self):
        """Audio is actually running (stream resolved, duration known)."""
        return bool(self.get("duration"))

    def playlist(self):
        return self.get("playlist") or []

    # ── control ──────────────────────────────────────────────────────────

    def play(self, vid, volume, music_sink=False):
        self.kill()
        try:
            os.remove(SOCKET)
        except FileNotFoundError:
            pass
        self.pending = vid
        self._gen += 1
        self._proc = subprocess.Popen(
            ["mpv", "--no-video", "--really-quiet", "--no-terminal", "--idle=no",
             # bestaudio: otherwise yt-dlp also resolves the top video format (4K)
             "--ytdl-format=bestaudio/best",
             # visionos client: YouTube attaches no pre-roll ad to it, so yt-dlp
             # reports no "available at" delay and mpv skips its 5 s wait.
             "--ytdl-raw-options-append=extractor-args=youtube:player_client=visionos",
             # "qs-music": EasyEffects leaves it alone (preset blocklist), so it
             # stays in the Music output; the loopback then goes through EasyEffects.
             "--audio-client-name=qs-music",
             *(["--audio-device=pipewire/music", "--volume=100"] if music_sink
               else [f"--volume={int(volume)}"]),
             f"--input-ipc-server={SOCKET}", _url(vid)],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
            stdin=subprocess.DEVNULL, start_new_session=True,
        )
        for _ in range(40):
            if os.path.exists(SOCKET):
                break
            time.sleep(0.025)
        self._observe()
        return True

    def append(self, vid, volume, music_sink=False):
        if not self.active():
            return self.play(vid, volume, music_sink)
        return self.command("loadfile", _url(vid), "append-play") is not None

    def move(self, frm, to):
        """Move entry frm to final index to (0-based)."""
        if frm == to:
            return True
        # mpv's playlist-move takes the index of the entry to insert *before*
        target = to + 1 if to > frm else to
        return self.command("playlist-move", frm, target) is not None

    def kill(self):
        self.pending = ""
        if self.command("quit") is None and self._proc is not None:
            self._proc.kill()
        if self._proc is not None:
            try:
                self._proc.wait(timeout=2)
            except subprocess.TimeoutExpired:
                self._proc.kill()
        self._proc = None

    # ── observer ─────────────────────────────────────────────────────────

    def _observe(self):
        threading.Thread(target=self._observe_loop, args=(self._gen,), daemon=True).start()

    def _observe_loop(self, gen):
        s = None
        for _ in range(100):                 # mpv creates the socket shortly after start
            try:
                s = _connect(timeout=None)
                break
            except OSError:
                if self._proc is not None and self._proc.poll() is not None:
                    break
                time.sleep(0.05)
        if s is None:
            if gen == self._gen:
                self.pending = ""
            self._on_change()
            return
        try:
            for i, prop in enumerate(OBSERVED, 1):
                s.sendall((json.dumps({"command": ["observe_property", i, prop]}) + "\n").encode())
            buf = b""
            while True:
                chunk = s.recv(65536)
                if not chunk:
                    break
                buf += chunk
                changed = False
                while b"\n" in buf:
                    line, buf = buf.split(b"\n", 1)
                    try:
                        msg = json.loads(line)
                    except ValueError:
                        continue
                    ev = msg.get("event")
                    if (ev == "property-change" and msg.get("name") == "duration"
                            and msg.get("data") and gen == self._gen):
                        self.pending = ""
                    if ev in ("property-change", "playback-restart", "seek", "end-file", "file-loaded"):
                        changed = True
                if changed:
                    self._on_change()
        except OSError:
            pass
        finally:
            s.close()
        if gen == self._gen:
            self.pending = ""
        self._on_change()                    # mpv exited: end of the YouTube queue
