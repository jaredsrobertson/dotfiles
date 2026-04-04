#!/usr/bin/env python3
"""
mopidy-helper.py — Mopidy JSON-RPC helper for QuickShell music menu

Commands:
    status                                  Playback state as JSON
    playlists                               List all playlists (includes Liked Songs)
    playlist-tracks URI [OFFSET] [LIMIT]    Tracks in a playlist (paginated, default 50)
    search QUERY                            Search for tracks (Spotify, or resolve YouTube URLs)
    play-track URI                          Clear queue, add track, play
    play-playlist URI [INDEX]               Play from playlist — instant start, background load
    queue-track URI                         Add track to current queue

Talks to Mopidy HTTP API at localhost:6680.
YouTube URLs pasted into search are detected and resolved via mopidy-youtube.
YouTube playback uses mpv directly (Mopidy's stream backend can't handle YT CDN URLs).
"""

import json
import os
import re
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

# PID files for background processes
YT_PID_FILE = "/tmp/yt-audio-mpv.pid"
BG_ADD_PID_FILE = "/tmp/mopidy-bg-add.pid"

# YouTube URL patterns
YT_URL_RE = re.compile(
    r"(?:https?://)?(?:www\.|m\.|music\.)?"
    r"(?:youtube\.com/(?:watch\?(?:.*&)?v=|shorts/|embed/)|youtu\.be/)"
    r"([a-zA-Z0-9_-]{11})"
)


def rpc(method, **params):
    """Send a JSON-RPC request to Mopidy. Returns result or None on error."""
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
            if "error" in data:
                return None
            return data.get("result")
    except Exception:
        return None


def rpc_long(method, timeout=30, **params):
    """Like rpc() but with a longer timeout for slow operations (YouTube lookups)."""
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
            if "error" in data:
                return None
            return data.get("result")
    except Exception:
        return None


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
    """Determine the source backend from a track URI."""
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
    else:
        playlist = rpc("core.playlists.lookup", uri=uri)
        if not playlist or not playlist.get("tracks"):
            return []
        return [t["uri"] for t in playlist["tracks"] if t.get("uri")]


def _kill_pid_file(pid_file):
    """Kill a process tracked by a PID file. Silent on all errors."""
    try:
        with open(pid_file) as f:
            pid = int(f.read().strip())
        os.kill(pid, 15)  # SIGTERM
    except (FileNotFoundError, ValueError, ProcessLookupError, PermissionError, OSError):
        pass
    try:
        os.remove(pid_file)
    except FileNotFoundError:
        pass


def _background_add_tracks(track_uris):
    """Add tracks in batches. Called in forked child process."""
    for i in range(0, len(track_uris), BATCH_SIZE):
        batch = track_uris[i:i + BATCH_SIZE]
        rpc("core.tracklist.add", uris=batch)
        if i + BATCH_SIZE < len(track_uris):
            time.sleep(BATCH_DELAY)


# =========================================================================
# Commands
# =========================================================================

def cmd_status():
    """Get playback status using mpc (fast) + HTTP API only for album art."""

    result = {
        "state": "stopped", "position": 0, "duration": 0,
        "title": "", "artist": "", "album": "", "art_url": "",
        "uri": "", "shuffle": False, "repeat": False, "single": False,
        "source": "",
    }

    # mpc is a fast local socket call — much faster than multiple HTTP requests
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

    # Line 0: artist\ttitle\talbum\turi
    parts = lines[0].split("\t")
    if len(parts) >= 4:
        result["artist"] = parts[0] if parts[0] else ""
        result["title"] = parts[1] if parts[1] else ""
        result["album"] = parts[2] if parts[2] else ""
        result["uri"] = parts[3] if parts[3] else ""

    # Line 1: [playing] #1/14   0:17/3:51 (7%)
    status_line = lines[1] if len(lines) > 1 else ""
    if "[playing]" in status_line:
        result["state"] = "playing"
    elif "[paused]" in status_line:
        result["state"] = "paused"

    time_match = re.search(r'(\d+):(\d+)/(\d+):(\d+)', status_line)
    if time_match:
        pos_min, pos_sec = int(time_match.group(1)), int(time_match.group(2))
        dur_min, dur_sec = int(time_match.group(3)), int(time_match.group(4))
        result["position"] = pos_min * 60 + pos_sec
        result["duration"] = dur_min * 60 + dur_sec

    # Line 2: volume:100%   repeat: off   random: off   single: off   consume: off
    opts_line = lines[2] if len(lines) > 2 else ""
    result["repeat"] = "repeat: on" in opts_line
    result["shuffle"] = "random: on" in opts_line
    result["single"] = "single: on" in opts_line

    uri = result["uri"]
    result["source"] = _detect_source(uri)

    # Album art — direct fetch every time (each invocation is a fresh process)
    if uri:
        images = rpc("core.library.get_images", uris=[uri])
        if images and uri in images and images[uri]:
            best = max(images[uri], key=lambda i: i.get("width", 0))
            art = best.get("uri", "")
            if art.startswith("/"):
                art = f"http://127.0.0.1:6680{art}"
            result["art_url"] = art

    print(json.dumps(result))


def cmd_playlists():
    playlists = rpc("core.playlists.as_list") or []
    result = []

    liked = _load_liked_songs()
    if liked:
        result.append({
            "name": f"Liked Songs ({len(liked)})",
            "uri": LIKED_SONGS_URI,
        })

    for p in playlists:
        if p.get("name"):
            result.append({"name": p.get("name", ""), "uri": p.get("uri", "")})

    print(json.dumps(result))


def cmd_playlist_tracks(uri, offset=0, limit=50):
    if uri == LIKED_SONGS_URI:
        liked = _load_liked_songs()
        page = liked[offset:offset + limit]
        print(json.dumps({
            "tracks": [_format_liked_track(t) for t in page],
            "total": len(liked),
            "offset": offset,
            "has_more": offset + limit < len(liked),
        }))
        return

    playlist = rpc("core.playlists.lookup", uri=uri)
    all_tracks = playlist.get("tracks", []) if playlist else []
    page = all_tracks[offset:offset + limit]
    print(json.dumps({
        "tracks": [_format_mopidy_track(t) for t in page],
        "total": len(all_tracks),
        "offset": offset,
        "has_more": offset + limit < len(all_tracks),
    }))


def cmd_search(query):
    """Search Spotify for tracks. YouTube URLs are detected and resolved directly."""

    # Check for YouTube URL — resolve directly via lookup
    yt_match = YT_URL_RE.search(query)
    if yt_match:
        video_id = yt_match.group(1)
        for uri in [f"yt:video:{video_id}", f"youtube:video/{video_id}"]:
            tracks_map = rpc_long("core.library.lookup", timeout=20, uris=[uri])
            if tracks_map and uri in tracks_map and tracks_map[uri]:
                result = [_format_mopidy_track(t) for t in tracks_map[uri]]
                print(json.dumps(result))
                return
        print(json.dumps([]))
        return

    # Spotify search — single backend, preserve result ordering
    results = rpc("core.library.search", query={"any": [query]}, uris=["spotify:"])
    tracks = []
    if results:
        for r in results:
            for t in (r.get("tracks") or [])[:40]:
                tracks.append(_format_mopidy_track(t))
    print(json.dumps(tracks))


# =========================================================================
# YouTube playback via mpv (bypasses Mopidy — its stream backend has a
# 5s download timeout that YouTube CDN URLs exceed)
# =========================================================================

def _extract_yt_video_id(uri):
    """Extract YouTube video ID from various URI formats."""
    if uri.startswith("yt:video:"):
        return uri[len("yt:video:"):]
    if uri.startswith("youtube:video"):
        return uri.split("/")[-1].split(":")[-1]
    return None


def _play_youtube(uri):
    """Play YouTube audio via mpv — bypasses Mopidy entirely."""
    video_id = _extract_yt_video_id(uri)
    if not video_id:
        return False

    yt_url = f"https://www.youtube.com/watch?v={video_id}"

    _kill_pid_file(YT_PID_FILE)
    rpc("core.playback.stop")

    proc = subprocess.Popen(
        ["mpv", "--no-video", "--really-quiet", "--no-terminal", yt_url],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        stdin=subprocess.DEVNULL,
        start_new_session=True,
    )

    try:
        with open(YT_PID_FILE, "w") as f:
            f.write(str(proc.pid))
    except OSError:
        pass

    return True


# =========================================================================
# Play commands
# =========================================================================

def cmd_play_track(uri):
    _kill_pid_file(YT_PID_FILE)
    _kill_pid_file(BG_ADD_PID_FILE)

    # YouTube — play via mpv
    if uri.startswith("yt:") or uri.startswith("youtube:"):
        if _play_youtube(uri):
            print(json.dumps({"ok": True}))
            return
        print(json.dumps({"ok": False, "error": "mpv playback failed"}))
        return

    # Spotify / other — standard Mopidy path
    rpc("core.tracklist.clear")
    rpc("core.tracklist.add", uris=[uri])
    rpc("core.playback.play")
    print(json.dumps({"ok": True}))


def cmd_play_playlist(uri, start_index=0):
    _kill_pid_file(YT_PID_FILE)
    _kill_pid_file(BG_ADD_PID_FILE)

    all_uris = _get_all_uris(uri)
    if not all_uris:
        print(json.dumps({"error": "Playlist empty or not found"}))
        return

    total = len(all_uris)

    # Step 1: Clear, add target track, play — instant playback
    target_uri = all_uris[start_index] if start_index < total else all_uris[0]
    rpc("core.tracklist.clear")
    rpc("core.tracklist.add", uris=[target_uri])
    rpc("core.playback.play")

    # Step 2: Print result and flush — tells QML we're done
    print(json.dumps({"ok": True, "tracks": total, "loading": True}))
    sys.stdout.flush()

    # Step 3: Fork child to add remaining tracks in background
    if total > 1:
        pid = os.fork()
        if pid == 0:
            # ==========================================================
            # CHILD PROCESS
            # Close inherited stdout/stderr IMMEDIATELY so QuickShell
            # detects parent exit and fires onExited right away.
            # Without this, _loadingPlaylist stays true for ~3 seconds
            # (until child finishes batch-adding), blocking all clicks.
            # ==========================================================
            try:
                sys.stdout.close()
                sys.stderr.close()
            except Exception:
                pass

            devnull = os.open(os.devnull, os.O_RDWR)
            os.dup2(devnull, 0)
            os.dup2(devnull, 1)
            os.dup2(devnull, 2)
            os.close(devnull)

            # Write PID so we can be killed if user clicks another track
            try:
                with open(BG_ADD_PID_FILE, "w") as f:
                    f.write(str(os.getpid()))
            except OSError:
                pass

            try:
                after = all_uris[start_index + 1:]
                before = all_uris[:start_index]
                remaining = after + before
                _background_add_tracks(remaining)
            except Exception:
                pass

            try:
                os.remove(BG_ADD_PID_FILE)
            except FileNotFoundError:
                pass

            os._exit(0)
        # Parent returns immediately


def cmd_queue_track(uri):
    rpc("core.tracklist.add", uris=[uri])
    print(json.dumps({"ok": True}))


# =========================================================================
# Main
# =========================================================================

def main():
    if len(sys.argv) < 2:
        print(json.dumps({"error": "Usage: mopidy-helper.py {status|playlists|playlist-tracks|search|play-track|play-playlist|queue-track} [args]"}))
        sys.exit(1)

    cmd = sys.argv[1]
    try:
        if cmd == "status":
            cmd_status()
        elif cmd == "playlists":
            cmd_playlists()
        elif cmd == "playlist-tracks" and len(sys.argv) >= 3:
            offset = int(sys.argv[3]) if len(sys.argv) >= 4 else 0
            limit = int(sys.argv[4]) if len(sys.argv) >= 5 else 50
            cmd_playlist_tracks(sys.argv[2], offset, limit)
        elif cmd == "search" and len(sys.argv) >= 3:
            cmd_search(" ".join(sys.argv[2:]))
        elif cmd == "play-track" and len(sys.argv) >= 3:
            cmd_play_track(sys.argv[2])
        elif cmd == "play-playlist" and len(sys.argv) >= 3:
            idx = int(sys.argv[3]) if len(sys.argv) >= 4 else 0
            cmd_play_playlist(sys.argv[2], idx)
        elif cmd == "queue-track" and len(sys.argv) >= 3:
            cmd_queue_track(sys.argv[2])
        else:
            print(json.dumps({"error": f"Unknown command: {cmd}"}))
    except Exception as e:
        print(json.dumps({"error": str(e)}))
        sys.exit(1)


if __name__ == "__main__":
    main()
