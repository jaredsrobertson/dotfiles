"""mpv IPC controller for YouTube playback."""

import json
import os
import socket
import subprocess
import re

YT_PID_FILE = "/tmp/yt-audio-mpv.pid"
YT_ID_FILE = "/tmp/yt-audio-current-id"   # video being started (mpv not ready yet)
MPV_SOCKET = "/tmp/mpv-yt-socket"

YT_URL_RE = re.compile(
    r"(?:https?://)?(?:www\.|m\.|music\.)?"
    r"(?:youtube\.com/(?:watch\?(?:.*&)?v=|shorts/|embed/)|youtu\.be/)"
    r"([a-zA-Z0-9_-]{11})"
)


def _mpv_command(cmd_list):
    try:
        s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        s.settimeout(1)
        s.connect(MPV_SOCKET)
        payload = json.dumps({"command": cmd_list}) + "\n"
        s.sendall(payload.encode())
        data = b""
        while True:
            chunk = s.recv(4096)
            if not chunk:
                break
            data += chunk
            if b"\n" in chunk:
                break
        s.close()
        for line in data.decode().strip().split("\n"):
            try:
                resp = json.loads(line)
                if "error" in resp and resp["error"] == "success":
                    return resp
                if "error" in resp:
                    return None
                return resp
            except json.JSONDecodeError:
                continue
        return None
    except (ConnectionRefusedError, FileNotFoundError, OSError, socket.timeout):
        return None


def get_property(prop):
    resp = _mpv_command(["get_property", prop])
    if resp and "data" in resp:
        return resp["data"]
    return None


def is_active():
    try:
        with open(YT_PID_FILE) as f:
            pid = int(f.read().strip())
        os.kill(pid, 0)
        return True
    except (FileNotFoundError, ValueError):
        return False
    except ProcessLookupError:
        try:
            os.remove(YT_PID_FILE)
        except FileNotFoundError:
            pass
        try:
            os.remove(MPV_SOCKET)
        except FileNotFoundError:
            pass
        return False


def is_ready():
    return is_active() and get_property("pid") is not None


def pending_video_id():
    try:
        with open(YT_ID_FILE) as f:
            return f.read().strip()
    except OSError:
        return ""


def video_id_from_path(path):
    m = YT_URL_RE.search(path or "")
    return m.group(1) if m else ""


def wait_ready(timeout=4.0):
    import time
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if is_ready():
            return True
        time.sleep(0.1)
    return False


def playlist():
    """mpv's own playlist: [{'filename', 'current'?...}]. Empty if not ready."""
    return get_property("playlist") or []


def append_youtube(uri):
    """Queue a video behind the current one; starts playback if nothing is."""
    if not is_active():
        return play_youtube(uri)
    video_id = extract_video_id(uri)
    if not video_id or not wait_ready():
        return False
    url = f"https://www.youtube.com/watch?v={video_id}"
    return _mpv_command(["loadfile", url, "append-play"]) is not None


def kill():
    kill_pid_file(YT_PID_FILE)
    try:
        os.remove(YT_ID_FILE)
    except FileNotFoundError:
        pass
    try:
        os.remove(MPV_SOCKET)
    except FileNotFoundError:
        pass


def kill_pid_file(pid_file):
    try:
        with open(pid_file) as f:
            pid = int(f.read().strip())
        os.kill(pid, 15)
    except (FileNotFoundError, ValueError, ProcessLookupError, PermissionError, OSError):
        pass
    try:
        os.remove(pid_file)
    except FileNotFoundError:
        pass


def extract_video_id(uri):
    if uri.startswith("yt:video:"):
        return uri[len("yt:video:"):]
    if uri.startswith("youtube:video"):
        return uri.split("/")[-1].split(":")[-1]
    return None


def trigger_qs_refresh():
    try:
        subprocess.Popen(
            ["quickshell", "ipc", "call", "shell", "refreshMedia"],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
            start_new_session=True,
        )
    except Exception:
        pass


def play_youtube(uri):
    """Launch mpv for YouTube URI. Returns True on success."""
    from .client import rpc

    video_id = extract_video_id(uri)
    if not video_id:
        return False
    yt_url = f"https://www.youtube.com/watch?v={video_id}"
    kill()
    rpc("core.playback.stop")
    try:
        os.remove(MPV_SOCKET)
    except FileNotFoundError:
        pass
    import time
    proc = subprocess.Popen(
        # bestaudio: without it yt-dlp resolves the top video format too
        # (4K), which is slower to start and pure waste with --no-video.
        ["mpv", "--no-video", "--really-quiet", "--no-terminal",
         "--ytdl-format=bestaudio/best",
         # visionos client: YouTube attaches no pre-roll ad to it, so yt-dlp
         # reports no "available at" delay and mpv skips its 5 s wait.
         "--ytdl-raw-options-append=extractor-args=youtube:player_client=visionos",
         f"--input-ipc-server={MPV_SOCKET}", yt_url],
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        stdin=subprocess.DEVNULL, start_new_session=True,
    )
    try:
        with open(YT_PID_FILE, "w") as f:
            f.write(str(proc.pid))
        with open(YT_ID_FILE, "w") as f:
            f.write(video_id)
    except OSError:
        pass
    for _ in range(10):
        if os.path.exists(MPV_SOCKET):
            break
        time.sleep(0.05)
    return True
