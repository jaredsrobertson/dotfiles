"""Spotify playback through the official Spotify client.

Open-source Spotify playback (librespot, which mopidy-spotify uses) is refused
decryption keys by Spotify (librespot issue #1649), so the official client is
the audio engine and this module drives it:

    Web API (own developer app, PKCE)  -> start playback, queue
    MPRIS via playerctl (local, free)  -> status, pause, next, prev, seek

Mopidy is still used for search, playlists and Liked Songs listings.
Tokens: ~/.local/state/spotify-connect/auth.json (mode 600, never in dotfiles).
"""

import json
import os
import subprocess
import time
import urllib.parse

# Imported lazily where used: urllib.request/urllib.error (_http), socket
# (_local_device), base64/hashlib/http.server/secrets (login). The helper is a
# fresh process per bar click, and most clicks (toggle/next/prev via MPRIS)
# never touch them; http.server alone costs ~30 ms to import.

AUTH_FILE = os.path.expanduser("~/.local/state/spotify-connect/auth.json")
REDIRECT = "http://127.0.0.1:8898/callback"
SCOPES = "user-read-playback-state user-modify-playback-state user-read-currently-playing"
ACCOUNTS = "https://accounts.spotify.com"
API = "https://api.spotify.com/v1"
PLAYER = "spotify"                      # MPRIS name of the official client
APP_CMD = ["spotify-launcher"]
DEVICE_WAIT = 20                        # seconds to wait for a cold-started app


class SpotifyError(Exception):
    pass


# ── token storage ────────────────────────────────────────────────────────

def load_auth():
    try:
        with open(AUTH_FILE) as f:
            return json.load(f)
    except (OSError, ValueError):
        return {}


def save_auth(auth):
    os.makedirs(os.path.dirname(AUTH_FILE), mode=0o700, exist_ok=True)
    fd = os.open(AUTH_FILE + ".tmp", os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w") as f:
        json.dump(auth, f)
    os.replace(AUTH_FILE + ".tmp", AUTH_FILE)


def linked():
    return bool(load_auth().get("refresh_token"))


# ── Web API ──────────────────────────────────────────────────────────────

def _http(method, url, headers=None, data=None, timeout=10):
    import urllib.error
    import urllib.request
    req = urllib.request.Request(url, data=data, headers=headers or {}, method=method)
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            body, status = r.read(), r.status
    except urllib.error.HTTPError as e:
        body, status = e.read(), e.code
    except Exception as e:
        return 0, {"error": {"message": str(e)}}
    try:
        return status, (json.loads(body) if body else {})
    except ValueError:
        return status, {}


def _token_request(fields):
    return _http(
        "POST", f"{ACCOUNTS}/api/token",
        {"Content-Type": "application/x-www-form-urlencoded"},
        urllib.parse.urlencode(fields).encode(),
    )


def _store_tokens(auth, tok):
    auth["access_token"] = tok["access_token"]
    auth["expires_at"] = time.time() + int(tok.get("expires_in", 3600))
    if tok.get("refresh_token"):
        auth["refresh_token"] = tok["refresh_token"]
    save_auth(auth)


def access_token():
    auth = load_auth()
    if not auth.get("refresh_token"):
        raise SpotifyError("Spotify not linked: run spotify-connect.py login")
    if auth.get("access_token") and time.time() < auth.get("expires_at", 0) - 60:
        return auth["access_token"]
    status, tok = _token_request({
        "grant_type": "refresh_token",
        "refresh_token": auth["refresh_token"],
        "client_id": auth["client_id"],
    })
    if status != 200 or "access_token" not in tok:
        raise SpotifyError("Spotify login expired: run spotify-connect.py login")
    _store_tokens(auth, tok)
    return auth["access_token"]


def api(method, path, body=None, **query):
    url = f"{API}/{path}"
    if query:
        url += "?" + urllib.parse.urlencode(query)
    headers = {"Authorization": f"Bearer {access_token()}"}
    data = None
    if body is not None:
        data = json.dumps(body).encode()
        headers["Content-Type"] = "application/json"
    elif method in ("PUT", "POST"):
        data = b""
    return _http(method, url, headers, data)


def error_text(status, data):
    err = data.get("error") if isinstance(data, dict) else None
    if isinstance(err, dict):
        return f"HTTP {status} {err.get('message')}"
    return f"HTTP {status}"


def _ok(status):
    return 200 <= status < 300


# ── login (authorization code + PKCE; no client secret) ──────────────────

def login(client_id):
    import base64
    import hashlib
    import http.server
    import secrets
    verifier = secrets.token_urlsafe(64)
    challenge = base64.urlsafe_b64encode(
        hashlib.sha256(verifier.encode()).digest()).rstrip(b"=").decode()
    state = secrets.token_urlsafe(16)
    result = {}

    class Handler(http.server.BaseHTTPRequestHandler):
        def do_GET(self):
            parts = urllib.parse.urlsplit(self.path)
            if parts.path != "/callback":      # favicon etc.
                self.send_response(404)
                self.end_headers()
                return
            q = urllib.parse.parse_qs(parts.query)
            ok = q.get("state", [""])[0] == state and "code" in q
            if ok:
                result["code"] = q["code"][0]
            else:
                result["error"] = q.get("error", ["state mismatch"])[0]
            self.send_response(200)
            self.send_header("Content-Type", "text/plain")
            self.end_headers()
            self.wfile.write(b"Done. You can close this tab." if ok else b"Login failed.")

        def log_message(self, *args):
            pass

    server = http.server.HTTPServer(("127.0.0.1", 8898), Handler)
    url = f"{ACCOUNTS}/authorize?" + urllib.parse.urlencode({
        "client_id": client_id, "response_type": "code", "redirect_uri": REDIRECT,
        "scope": SCOPES, "state": state,
        "code_challenge_method": "S256", "code_challenge": challenge,
    })
    print("Opening browser. If it does not open, visit:\n" + url)
    subprocess.Popen(["xdg-open", url], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    server.timeout = 5
    deadline = time.time() + 300
    while not result and time.time() < deadline:
        server.handle_request()
    server.server_close()
    if "code" not in result:
        raise SpotifyError(f"login failed: {result.get('error', 'timed out')}")

    status, tok = _token_request({
        "grant_type": "authorization_code", "code": result["code"],
        "redirect_uri": REDIRECT, "client_id": client_id, "code_verifier": verifier,
    })
    if status != 200 or "access_token" not in tok:
        raise SpotifyError(f"token exchange failed: HTTP {status} {tok.get('error')} "
                           f"{tok.get('error_description', '')}")
    _store_tokens({"client_id": client_id}, tok)
    return tok.get("scope", "")


# ── MPRIS (official client on this machine) ──────────────────────────────

def _playerctl(*args, timeout=2):
    try:
        r = subprocess.run(["playerctl", "-p", PLAYER, *args],
                           capture_output=True, text=True, timeout=timeout)
        return r.stdout.strip() if r.returncode == 0 else ""
    except Exception:
        return ""


def app_state():
    """'playing', 'paused', or '' when the client is closed or has nothing loaded."""
    state = _playerctl("status").lower()
    return state if state in ("playing", "paused") else ""


_FIELDS = ["status", "artist", "title", "album", "mpris:artUrl",
           "mpris:length", "position", "mpris:trackid", "shuffle", "loop"]


def status():
    """Status dict in the helper's format, or None if the client is not playing."""
    # Trailing "." keeps empty last fields from being stripped with the newline.
    out = _playerctl("metadata", "--format",
                     "\t".join("{{%s}}" % f for f in _FIELDS) + "\t.")
    parts = out.split("\t")
    if len(parts) < len(_FIELDS) + 1 or parts[0].lower() not in ("playing", "paused"):
        return None
    v = dict(zip(_FIELDS, parts))

    def usec(x):
        try:
            return int(int(x) / 1_000_000)
        except ValueError:
            return 0

    track_id = v["mpris:trackid"].rsplit("/", 1)[-1]
    return {
        "state": v["status"].lower(),
        "title": v["title"], "artist": v["artist"], "album": v["album"],
        "art_url": v["mpris:artUrl"],
        "uri": f"spotify:track:{track_id}" if track_id else "spotify:active",
        "position": usec(v["position"]), "duration": usec(v["mpris:length"]),
        "shuffle": v["shuffle"].lower() in ("true", "on"),
        "repeat": v["loop"].lower() in ("playlist", "track"),
        "single": v["loop"].lower() == "track",
        "source": "spotify",
    }


def toggle():
    _playerctl("play-pause")


def pause():
    _playerctl("pause")


def next_track():
    _playerctl("next")


def prev_track():
    _playerctl("previous")


def seek(seconds):
    _playerctl("position", str(int(seconds)))


def set_shuffle(mode="Toggle"):
    _playerctl("shuffle", mode)


def toggle_repeat():
    current = _playerctl("loop").lower()
    _playerctl("loop", "None" if current in ("playlist", "track") else "Playlist")


# ── device (the client on this machine) ──────────────────────────────────

def _local_device():
    status_code, data = api("GET", "me/player/devices")
    if status_code != 200:
        raise SpotifyError(f"Spotify devices: {error_text(status_code, data)}")
    computers = [d for d in data.get("devices", []) if d.get("type") == "Computer"]
    import socket
    host = socket.gethostname().lower()
    for d in computers:
        if d.get("name", "").lower() == host:
            return d["id"]
    return computers[0]["id"] if computers else None


def device_id():
    """ID of the local client; starts the client if it is not running."""
    dev = _local_device()
    if dev:
        return dev
    try:
        subprocess.Popen(APP_CMD, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                         stdin=subprocess.DEVNULL, start_new_session=True)
    except OSError as e:
        raise SpotifyError(f"cannot start Spotify app: {e}")
    deadline = time.time() + DEVICE_WAIT
    while time.time() < deadline:
        time.sleep(1)
        dev = _local_device()
        if dev:
            return dev
    raise SpotifyError("Spotify app did not come online")


# ── playback ─────────────────────────────────────────────────────────────

def _play(body):
    dev = device_id()
    status_code, data = api("PUT", "me/player/play", body, device_id=dev)
    if not _ok(status_code):
        raise SpotifyError(f"Spotify play: {error_text(status_code, data)}")
    # Spotify keeps its own per-device volume and it drifts (seen at 33%).
    # Pin it to 100 so loudness is governed by the system volume, like mpv.
    api("PUT", "me/player/volume", volume_percent=100, device_id=dev)


def play_track(uri):
    _play({"uris": [uri]})


def _user_id():
    auth = load_auth()
    if not auth.get("user_id"):
        status_code, me = api("GET", "me")
        if status_code != 200 or not me.get("id"):
            raise SpotifyError(f"Spotify profile: {error_text(status_code, me)}")
        auth = load_auth()
        auth["user_id"] = me["id"]
        save_auth(auth)
    return auth["user_id"]


def play_context(context_uri, track_uri=None, index=0):
    """Play a playlist/album starting at a track; the rest follows natively."""
    offset = {"uri": track_uri} if track_uri else {"position": index}
    try:
        _play({"context_uri": context_uri, "offset": offset})
    except SpotifyError:
        if not track_uri:
            raise
        # Track not found in the context under that URI (relinked track): use the index.
        _play({"context_uri": context_uri, "offset": {"position": index}})


def play_liked(track_uri=None, index=0):
    play_context(f"spotify:user:{_user_id()}:collection", track_uri, index)


def queue_add(uri):
    status_code, data = api("POST", "me/player/queue", uri=uri, device_id=device_id())
    if not _ok(status_code):
        raise SpotifyError(f"Spotify queue: {error_text(status_code, data)}")


def _fmt(item):
    return {
        "name": item.get("name", ""),
        "artist": ", ".join(a.get("name", "") for a in item.get("artists", [])),
        "uri": item.get("uri", ""),
    }


def queue(limit=50):
    """Current track + what plays next, in the helper's queue format."""
    status_code, data = api("GET", "me/player/queue")
    if status_code != 200:
        return {"tracks": [], "current": 0, "total": 0,
                "error": error_text(status_code, data)}
    items = ([data["currently_playing"]] if data.get("currently_playing") else []) \
        + (data.get("queue") or [])
    tracks = [
        {**_fmt(item), "position": i + 1, "is_current": i == 0}
        for i, item in enumerate(items[:limit])
    ]
    return {"tracks": tracks, "current": 1 if tracks else 0,
            "total": len(tracks), "has_more": False}


def skip_to(position):
    """Jump to queue entry N (1 = current). The API has no direct jump; step forward."""
    for _ in range(max(0, min(position - 1, 20))):
        status_code, _data = api("POST", "me/player/next")
        if not _ok(status_code):
            break
        time.sleep(0.15)
