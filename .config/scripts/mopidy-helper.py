#!/usr/bin/env python3
"""
mopidy-helper.py — Mopidy JSON-RPC helper for QuickShell music menu

Commands:
    status                                  Playback state as JSON (mpv-aware, art cached)
    playlists                               List all playlists (includes Liked Songs)
    playlist-tracks URI [OFFSET] [LIMIT]    Tracks in a playlist (paginated, default 50)
    search QUERY                            Search for tracks (Spotify, or resolve YouTube URLs)
    spotify-search QUERY                    Search Spotify only
    yt-search QUERY                         Search YouTube (text or URL)
    play-track URI                          Clear queue, add track, play
    play-playlist URI [INDEX]               Play from playlist — instant start, background load
    queue-track URI                         Add track to current queue
    queue [LIMIT]                           List current tracklist from current position
    yt-history                              List recently played YouTube tracks
    yt-history-add NAME URI [ARTIST]        Add entry to YouTube history
    toggle                                  Play/pause (routes to mpv or Mopidy)
    next                                    Next track (kills mpv if active, then mpc next)
    prev                                    Previous track (kills mpv if active, then mpc prev)
    seek SECONDS                            Seek to position (routes to mpv or Mopidy)
    stop                                    Stop all playback (mpv + Mopidy)

Architecture:
    - Mopidy controls Spotify/local playback via JSON-RPC + mpc (MPD protocol)
    - YouTube plays through mpv with an IPC socket for full transport control
    - All commands route automatically to the correct backend
    - Album art URLs are cached per track URI in /tmp to avoid repeated Mopidy→Spotify API calls
    - After mpv transport commands, a QuickShell IPC refresh is triggered since mpc idleloop
      only monitors Mopidy state changes
"""

import json
import os
import re
import socket
import subprocess
import sys
import time
import urllib.request

MOPIDY_URL = "http://127.0.0.1:6680/mopidy/rpc"
LIKED_SONGS_CACHE = os.path.expanduser("~/.cache/mopidy-rmpc/liked_songs.json")
LIKED_SONGS_URI = "rmpc:liked-songs"
BATCH_SIZE = 100
BATCH_DELAY = 0.1
_req_id = 0

# PID / socket files
YT_PID_FILE = "/tmp/yt-audio-mpv.pid"
BG_ADD_PID_FILE = "/tmp/mopidy-bg-add.pid"
MPV_SOCKET = "/tmp/mpv-yt-socket"

# Album art cache — avoids re-fetching from Mopidy→Spotify API every 10s poll
ART_CACHE_FILE = "/tmp/mopidy-art-cache.json"

# YouTube history — persisted across sessions
YT_HISTORY_FILE = os.path.expanduser("~/.cache/mopidy-helper/yt-history.json")
YT_HISTORY_MAX = 25

# YouTube URL patterns
YT_URL_RE = re.compile(
    r"(?:https?://)?(?:www\.|m\.|music\.)?"
    r"(?:youtube\.com/(?:watch\?(?:.*&)?v=|shorts/|embed/)|youtu\.be/)"
    r"([a-zA-Z0-9_-]{11})"
)


# =========================================================================
# Album art cache — per-URI, disk-backed in /tmp (tmpfs = RAM-speed I/O)
# =========================================================================

def _get_cached_art(uri):
    """Return cached art URL for a track URI, or None if not cached."""
    try:
        with open(ART_CACHE_FILE) as f:
            return json.load(f).get(uri)
    except Exception:
        return None


def _cache_art(uri, art_url):
    """Store art URL in the disk cache. Keeps last 200 entries.
    Does NOT cache empty/failed results — allows retry on next poll."""
    if not art_url:
        return
    cache = {}
    try:
        with open(ART_CACHE_FILE) as f:
            cache = json.load(f)
    except Exception:
        pass
    cache[uri] = art_url
    if len(cache) > 200:
        keys = list(cache.keys())
        for k in keys[: len(keys) - 200]:
            del cache[k]
    try:
        with open(ART_CACHE_FILE, "w") as f:
            json.dump(cache, f)
    except Exception:
        pass


def _fetch_art_url(uri):
    """Fetch album art URL from Mopidy. Uses cache, falls back to RPC with short timeout."""
    if not uri:
        return ""
    cached = _get_cached_art(uri)
    if cached is not None:
        return cached

    images = rpc_fast("core.library.get_images", uris=[uri])
    art_url = ""
    if images and uri in images and images[uri]:
        best = max(images[uri], key=lambda i: i.get("width", 0))
        art = best.get("uri", "")
        if art.startswith("/"):
            art = f"http://127.0.0.1:6680{art}"
        art_url = art

    _cache_art(uri, art_url)
    return art_url


# =========================================================================
# YouTube history — persistent JSON file in ~/.cache
# =========================================================================

def _load_yt_history():
    """Load YouTube play history from disk."""
    try:
        with open(YT_HISTORY_FILE) as f:
            return json.load(f)
    except Exception:
        return []


def _save_yt_history_entry(name, uri, artist=""):
    """Add an entry to YouTube history. Deduplicates by URI, keeps last 25."""
    history = _load_yt_history()
    entry = {
        "name": name,
        "artist": artist,
        "uri": uri,
        "timestamp": int(time.time()),
    }
    # Remove existing entry with same URI
    history = [h for h in history if h.get("uri") != uri]
    history.insert(0, entry)
    history = history[:YT_HISTORY_MAX]
    try:
        os.makedirs(os.path.dirname(YT_HISTORY_FILE), exist_ok=True)
        with open(YT_HISTORY_FILE, "w") as f:
            json.dump(history, f)
    except Exception:
        pass


# =========================================================================
# mpv IPC — control YouTube playback via Unix socket
# =========================================================================

def _mpv_command(cmd_list):
    """Send a command to mpv via its IPC socket. Returns parsed response or None."""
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


def _mpv_get_property(prop):
    """Get a property from mpv. Returns the value or None."""
    resp = _mpv_command(["get_property", prop])
    if resp and "data" in resp:
        return resp["data"]
    return None


def _is_mpv_active():
    """Check if mpv YouTube playback process is running (PID-based, fast).
    Cleans up stale PID/socket files if the process has exited."""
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


def _is_mpv_ready():
    """Check if mpv's IPC socket is responsive (PID alive + socket working)."""
    if not _is_mpv_active():
        return False
    return _mpv_get_property("pid") is not None


def _kill_mpv():
    """Kill mpv and clean up PID file + socket."""
    _kill_pid_file(YT_PID_FILE)
    try:
        os.remove(MPV_SOCKET)
    except FileNotFoundError:
        pass


def _trigger_qs_refresh():
    """Tell QuickShell to re-fetch media status. Fire-and-forget.
    Needed after mpv commands because mpc idleloop only monitors Mopidy."""
    try:
        subprocess.Popen(
            ["quickshell", "ipc", "call", "shell", "refreshMedia"],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            start_new_session=True,
        )
    except Exception:
        pass


# =========================================================================
# Mopidy JSON-RPC
# =========================================================================

def rpc(method, **params):
    """JSON-RPC to Mopidy (10s timeout)."""
    global _req_id
    _req_id += 1
    payload = {"jsonrpc": "2.0", "id": _req_id, "method": method}
    if params:
        payload["params"] = params
    req = urllib.request.Request(
        MOPIDY_URL,
        data=json.dumps(payload).encode(),
        headers={"Content-Type": "application/json"},
    )
    try:
        with urllib.request.urlopen(req, timeout=10) as resp:
            data = json.loads(resp.read())
            return data.get("result") if "error" not in data else None
    except Exception:
        return None


def rpc_fast(method, **params):
    """JSON-RPC with 3s timeout. For non-critical lookups (album art)
    where returning quickly with no data beats blocking the status response."""
    global _req_id
    _req_id += 1
    payload = {"jsonrpc": "2.0", "id": _req_id, "method": method}
    if params:
        payload["params"] = params
    req = urllib.request.Request(
        MOPIDY_URL,
        data=json.dumps(payload).encode(),
        headers={"Content-Type": "application/json"},
    )
    try:
        with urllib.request.urlopen(req, timeout=3) as resp:
            data = json.loads(resp.read())
            return data.get("result") if "error" not in data else None
    except Exception:
        return None


def rpc_long(method, timeout=30, **params):
    """JSON-RPC with long timeout for slow operations (YouTube lookups)."""
    global _req_id
    _req_id += 1
    payload = {"jsonrpc": "2.0", "id": _req_id, "method": method}
    if params:
        payload["params"] = params
    req = urllib.request.Request(
        MOPIDY_URL,
        data=json.dumps(payload).encode(),
        headers={"Content-Type": "application/json"},
    )
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            data = json.loads(resp.read())
            return data.get("result") if "error" not in data else None
    except Exception:
        return None


# =========================================================================
# Helpers
# =========================================================================

def _load_liked_songs():
    try:
        with open(LIKED_SONGS_CACHE) as f:
            return json.load(f).get("tracks", [])
    except Exception:
        return []


def _format_liked_track(t):
    artists = t.get("artists", [])
    artist = ", ".join(artists) if isinstance(artists, list) else str(artists)
    return {
        "name": t.get("name", ""),
        "artist": artist,
        "uri": t.get("uri", ""),
        "duration": (t.get("length") or 0) // 1000,
        "source": _detect_source(t.get("uri", "")),
    }


def _format_mopidy_track(t):
    artists = t.get("artists", [])
    artist = (
        ", ".join(a.get("name", "") for a in artists if a.get("name"))
        if artists else ""
    )
    uri = t.get("uri", "")
    return {
        "name": t.get("name", ""),
        "artist": artist,
        "uri": uri,
        "duration": (t.get("length") or 0) // 1000,
        "source": _detect_source(uri),
    }


def _detect_source(uri):
    if not uri:
        return ""
    if uri.startswith("spotify:"):
        return "spotify"
    if uri.startswith("yt:") or uri.startswith("youtube:"):
        return "yt"
    return ""


def _get_all_uris(uri):
    if uri == LIKED_SONGS_URI:
        return [t["uri"] for t in _load_liked_songs() if t.get("uri")]
    playlist = rpc("core.playlists.lookup", uri=uri)
    if not playlist or not playlist.get("tracks"):
        return []
    return [t["uri"] for t in playlist["tracks"] if t.get("uri")]


def _kill_pid_file(pid_file):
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


def _background_add_tracks(track_uris):
    for i in range(0, len(track_uris), BATCH_SIZE):
        batch = track_uris[i : i + BATCH_SIZE]
        rpc("core.tracklist.add", uris=batch)
        if i + BATCH_SIZE < len(track_uris):
            time.sleep(BATCH_DELAY)


def _extract_yt_video_id(uri):
    if uri.startswith("yt:video:"):
        return uri[len("yt:video:"):]
    if uri.startswith("youtube:video"):
        return uri.split("/")[-1].split(":")[-1]
    return None


def _get_mpc_options():
    """Read shuffle/repeat/single from mpc status."""
    try:
        out = subprocess.run(
            ["mpc", "status"], capture_output=True, text=True, timeout=2
        ).stdout
        for line in out.split("\n"):
            if "random:" in line:
                return (
                    "random: on" in line,
                    "repeat: on" in line,
                    "single: on" in line,
                )
    except Exception:
        pass
    return False, False, False


# =========================================================================
# Commands
# =========================================================================

def cmd_status():
    """Get playback status. mpv-aware, art cached."""

    # --- mpv active? ---
    if _is_mpv_active():
        if not _is_mpv_ready():
            print(json.dumps({
                "state": "playing", "title": "Loading...", "artist": "",
                "album": "", "art_url": "", "uri": "yt:active",
                "position": 0, "duration": 0, "shuffle": False,
                "repeat": False, "single": False, "source": "yt",
            }))
            return

        paused = _mpv_get_property("pause")
        title = _mpv_get_property("media-title") or ""
        position = _mpv_get_property("time-pos") or 0
        duration = _mpv_get_property("duration") or 0
        idle = _mpv_get_property("idle-active")

        if idle:
            _kill_mpv()
            # Fall through to Mopidy status
        else:
            path = _mpv_get_property("path") or ""
            art_url = ""
            vid_match = YT_URL_RE.search(path)
            if vid_match:
                art_url = f"https://img.youtube.com/vi/{vid_match.group(1)}/hqdefault.jpg"

            shuffle, repeat, single = _get_mpc_options()

            print(json.dumps({
                "state": "paused" if paused else "playing",
                "title": title, "artist": "", "album": "",
                "art_url": art_url, "uri": "yt:active",
                "position": int(position), "duration": int(duration),
                "shuffle": shuffle, "repeat": repeat, "single": single,
                "source": "yt",
            }))
            return

    # --- Mopidy status via mpc ---
    result = {
        "state": "stopped", "position": 0, "duration": 0,
        "title": "", "artist": "", "album": "", "art_url": "",
        "uri": "", "shuffle": False, "repeat": False, "single": False,
        "source": "",
    }

    try:
        mpc_out = subprocess.run(
            ["mpc", "-f", "%artist%\t%title%\t%album%\t%file%"],
            capture_output=True, text=True, timeout=3,
        ).stdout.strip()
    except Exception:
        print(json.dumps(result))
        return

    lines = mpc_out.split("\n")
    if len(lines) < 2:
        print(json.dumps(result))
        return

    parts = lines[0].split("\t")
    if len(parts) >= 4:
        result["artist"] = parts[0] or ""
        result["title"] = parts[1] or ""
        result["album"] = parts[2] or ""
        result["uri"] = parts[3] or ""

    status_line = lines[1] if len(lines) > 1 else ""
    if "[playing]" in status_line:
        result["state"] = "playing"
    elif "[paused]" in status_line:
        result["state"] = "paused"

    time_match = re.search(r"(\d+):(\d+)/(\d+):(\d+)", status_line)
    if time_match:
        result["position"] = int(time_match.group(1)) * 60 + int(time_match.group(2))
        result["duration"] = int(time_match.group(3)) * 60 + int(time_match.group(4))

    opts_line = lines[2] if len(lines) > 2 else ""
    result["repeat"] = "repeat: on" in opts_line
    result["shuffle"] = "random: on" in opts_line
    result["single"] = "single: on" in opts_line
    result["source"] = _detect_source(result["uri"])
    result["art_url"] = _fetch_art_url(result["uri"])

    print(json.dumps(result))


def cmd_toggle():
    if _is_mpv_ready():
        _mpv_command(["cycle", "pause"])
        _trigger_qs_refresh()
    else:
        subprocess.run(["mpc", "toggle"], capture_output=True, timeout=3)


def cmd_next():
    if _is_mpv_active():
        _kill_mpv()
    subprocess.run(["mpc", "next"], capture_output=True, timeout=3)


def cmd_prev():
    if _is_mpv_active():
        _kill_mpv()
    subprocess.run(["mpc", "prev"], capture_output=True, timeout=3)


def cmd_seek(seconds):
    if _is_mpv_ready():
        _mpv_command(["seek", seconds, "absolute"])
        _trigger_qs_refresh()
    else:
        subprocess.run(["mpc", "seek", str(seconds)], capture_output=True, timeout=3)


def cmd_stop():
    if _is_mpv_active():
        _kill_mpv()
    subprocess.run(["mpc", "stop"], capture_output=True, timeout=3)


def cmd_playlists():
    playlists = rpc("core.playlists.as_list") or []
    result = []
    liked = _load_liked_songs()
    if liked:
        result.append({"name": f"Liked Songs ({len(liked)})", "uri": LIKED_SONGS_URI})
    for p in playlists:
        if p.get("name"):
            result.append({"name": p["name"], "uri": p.get("uri", "")})
    print(json.dumps(result))


def cmd_playlist_tracks(uri, offset=0, limit=50):
    if uri == LIKED_SONGS_URI:
        liked = _load_liked_songs()
        page = liked[offset : offset + limit]
        print(json.dumps({
            "tracks": [_format_liked_track(t) for t in page],
            "total": len(liked), "offset": offset,
            "has_more": offset + limit < len(liked),
        }))
        return
    playlist = rpc("core.playlists.lookup", uri=uri)
    all_tracks = playlist.get("tracks", []) if playlist else []
    page = all_tracks[offset : offset + limit]
    print(json.dumps({
        "tracks": [_format_mopidy_track(t) for t in page],
        "total": len(all_tracks), "offset": offset,
        "has_more": offset + limit < len(all_tracks),
    }))


def cmd_search(query):
    """Legacy combined search — searches Spotify, resolves YouTube URLs."""
    yt_match = YT_URL_RE.search(query)
    if yt_match:
        video_id = yt_match.group(1)
        for uri in [f"yt:video:{video_id}", f"youtube:video/{video_id}"]:
            tracks_map = rpc_long("core.library.lookup", timeout=20, uris=[uri])
            if tracks_map and uri in tracks_map and tracks_map[uri]:
                print(json.dumps([_format_mopidy_track(t) for t in tracks_map[uri]]))
                return
        print(json.dumps([]))
        return
    results = rpc("core.library.search", query={"any": [query]}, uris=["spotify:"])
    tracks = []
    if results:
        for r in results:
            for t in (r.get("tracks") or [])[:40]:
                tracks.append(_format_mopidy_track(t))
    print(json.dumps(tracks))


def cmd_spotify_search(query):
    """Search Spotify only."""
    results = rpc("core.library.search", query={"any": [query]}, uris=["spotify:"])
    tracks = []
    if results:
        for r in results:
            for t in (r.get("tracks") or [])[:40]:
                tracks.append(_format_mopidy_track(t))
    print(json.dumps(tracks))


def cmd_yt_search(query):
    """Search YouTube — resolves URLs or searches by text."""
    yt_match = YT_URL_RE.search(query)
    if yt_match:
        video_id = yt_match.group(1)
        for uri in [f"yt:video:{video_id}", f"youtube:video/{video_id}"]:
            tracks_map = rpc_long("core.library.lookup", timeout=20, uris=[uri])
            if tracks_map and uri in tracks_map and tracks_map[uri]:
                result = [_format_mopidy_track(t) for t in tracks_map[uri]]
                for r in result:
                    r["source"] = "yt"
                print(json.dumps(result))
                return
        print(json.dumps([]))
        return

    # Text search via mopidy-youtube — try both URI schemes
    for uri_scheme in ["youtube:", "yt:"]:
        results = rpc_long("core.library.search", timeout=20,
                           query={"any": [query]}, uris=[uri_scheme])
        tracks = []
        if results:
            for r in results:
                for t in (r.get("tracks") or [])[:20]:
                    entry = _format_mopidy_track(t)
                    entry["source"] = "yt"
                    tracks.append(entry)
        if tracks:
            print(json.dumps(tracks))
            return
    print(json.dumps([]))


def cmd_queue(limit=50):
    """Get current tracklist from current position via mpc."""
    try:
        # Get current position from mpc status
        status = subprocess.run(
            ["mpc", "status"], capture_output=True, text=True, timeout=3
        ).stdout
        current = 0
        total = 0
        for line in status.split("\n"):
            m = re.search(r"#(\d+)/(\d+)", line)
            if m:
                current = int(m.group(1))
                total = int(m.group(2))

        if total == 0:
            print(json.dumps({"tracks": [], "current": 0, "total": 0}))
            return

        # Get playlist entries via mpc
        playlist_out = subprocess.run(
            ["mpc", "-f", "%artist%\t%title%\t%file%", "playlist"],
            capture_output=True, text=True, timeout=5,
        ).stdout.strip()

        if not playlist_out:
            print(json.dumps({"tracks": [], "current": current, "total": total}))
            return

        playlist_lines = playlist_out.split("\n")
        tracks = []
        start = max(0, current - 1)  # mpc is 1-indexed
        end = min(start + limit, len(playlist_lines))
        for i in range(start, end):
            line = playlist_lines[i]
            if not line.strip():
                continue
            parts = line.split("\t")
            tracks.append({
                "name": parts[1] if len(parts) > 1 else parts[0],
                "artist": parts[0] if len(parts) > 1 else "",
                "uri": parts[2] if len(parts) > 2 else "",
                "position": i + 1,  # mpc 1-indexed
                "is_current": (i + 1) == current,
            })

        print(json.dumps({
            "tracks": tracks,
            "current": current,
            "total": total,
            "has_more": end < len(playlist_lines),
        }))
    except Exception as e:
        print(json.dumps({"tracks": [], "current": 0, "total": 0, "error": str(e)}))


def cmd_yt_history():
    """Print YouTube play history as JSON array."""
    print(json.dumps(_load_yt_history()))


def cmd_yt_history_add(name, uri, artist=""):
    """Add an entry to YouTube play history."""
    _save_yt_history_entry(name, uri, artist)
    print(json.dumps({"ok": True}))


def _play_youtube(uri):
    video_id = _extract_yt_video_id(uri)
    if not video_id:
        return False
    yt_url = f"https://www.youtube.com/watch?v={video_id}"
    _kill_mpv()
    rpc("core.playback.stop")
    try:
        os.remove(MPV_SOCKET)
    except FileNotFoundError:
        pass
    proc = subprocess.Popen(
        ["mpv", "--no-video", "--really-quiet", "--no-terminal",
         f"--input-ipc-server={MPV_SOCKET}", yt_url],
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        stdin=subprocess.DEVNULL, start_new_session=True,
    )
    try:
        with open(YT_PID_FILE, "w") as f:
            f.write(str(proc.pid))
    except OSError:
        pass
    for _ in range(10):
        if os.path.exists(MPV_SOCKET):
            break
        time.sleep(0.05)
    return True


def cmd_play_track(uri):
    _kill_mpv()
    _kill_pid_file(BG_ADD_PID_FILE)
    if uri.startswith("yt:") or uri.startswith("youtube:"):
        ok = _play_youtube(uri)
        print(json.dumps({"ok": ok, **({"error": "mpv failed"} if not ok else {})}))
        return
    rpc("core.tracklist.clear")
    rpc("core.tracklist.add", uris=[uri])
    rpc("core.playback.play")
    print(json.dumps({"ok": True}))


def cmd_play_playlist(uri, start_index=0):
    _kill_mpv()
    _kill_pid_file(BG_ADD_PID_FILE)
    all_uris = _get_all_uris(uri)
    if not all_uris:
        print(json.dumps({"error": "Playlist empty or not found"}))
        return
    total = len(all_uris)
    target_uri = all_uris[start_index] if start_index < total else all_uris[0]
    rpc("core.tracklist.clear")
    rpc("core.tracklist.add", uris=[target_uri])
    rpc("core.playback.play")
    print(json.dumps({"ok": True, "tracks": total, "loading": True}))
    sys.stdout.flush()
    if total > 1:
        pid = os.fork()
        if pid == 0:
            try:
                sys.stdout.close(); sys.stderr.close()
            except Exception:
                pass
            devnull = os.open(os.devnull, os.O_RDWR)
            os.dup2(devnull, 0); os.dup2(devnull, 1); os.dup2(devnull, 2)
            os.close(devnull)
            try:
                with open(BG_ADD_PID_FILE, "w") as f:
                    f.write(str(os.getpid()))
            except OSError:
                pass
            try:
                _background_add_tracks(all_uris[start_index + 1:] + all_uris[:start_index])
            except Exception:
                pass
            try:
                os.remove(BG_ADD_PID_FILE)
            except FileNotFoundError:
                pass
            os._exit(0)


def cmd_queue_track(uri):
    rpc("core.tracklist.add", uris=[uri])
    print(json.dumps({"ok": True}))


def main():
    if len(sys.argv) < 2:
        print(json.dumps({"error": "No command"}))
        sys.exit(1)
    cmd = sys.argv[1]
    try:
        if cmd == "status": cmd_status()
        elif cmd == "playlists": cmd_playlists()
        elif cmd == "playlist-tracks" and len(sys.argv) >= 3:
            cmd_playlist_tracks(sys.argv[2], int(sys.argv[3]) if len(sys.argv) >= 4 else 0, int(sys.argv[4]) if len(sys.argv) >= 5 else 50)
        elif cmd == "search" and len(sys.argv) >= 3: cmd_search(" ".join(sys.argv[2:]))
        elif cmd == "spotify-search" and len(sys.argv) >= 3: cmd_spotify_search(" ".join(sys.argv[2:]))
        elif cmd == "yt-search" and len(sys.argv) >= 3: cmd_yt_search(" ".join(sys.argv[2:]))
        elif cmd == "play-track" and len(sys.argv) >= 3: cmd_play_track(sys.argv[2])
        elif cmd == "play-playlist" and len(sys.argv) >= 3: cmd_play_playlist(sys.argv[2], int(sys.argv[3]) if len(sys.argv) >= 4 else 0)
        elif cmd == "queue-track" and len(sys.argv) >= 3: cmd_queue_track(sys.argv[2])
        elif cmd == "queue": cmd_queue(int(sys.argv[2]) if len(sys.argv) >= 3 else 50)
        elif cmd == "yt-history": cmd_yt_history()
        elif cmd == "yt-history-add" and len(sys.argv) >= 4:
            cmd_yt_history_add(sys.argv[2], sys.argv[3], sys.argv[4] if len(sys.argv) >= 5 else "")
        elif cmd == "toggle": cmd_toggle()
        elif cmd == "next": cmd_next()
        elif cmd == "prev": cmd_prev()
        elif cmd == "seek" and len(sys.argv) >= 3: cmd_seek(int(sys.argv[2]))
        elif cmd == "stop": cmd_stop()
        else: print(json.dumps({"error": f"Unknown: {cmd}"}))
    except Exception as e:
        print(json.dumps({"error": str(e)}))
        sys.exit(1)

if __name__ == "__main__":
    main()
