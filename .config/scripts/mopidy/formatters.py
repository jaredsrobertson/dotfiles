"""Track formatting and utility functions."""

import os
import json
import subprocess
import time

LIKED_SONGS_CACHE = os.path.expanduser("~/.cache/mopidy-rmpc/liked_songs.json")
LIKED_SONGS_URI = "rmpc:liked-songs"


def detect_source(uri):
    if not uri:
        return ""
    if uri.startswith("spotify:"):
        return "spotify"
    if uri.startswith("yt:") or uri.startswith("youtube:"):
        return "yt"
    return ""


def format_liked_track(t):
    artists = t.get("artists", [])
    artist = ", ".join(artists) if isinstance(artists, list) else str(artists)
    return {
        "name": t.get("name", ""),
        "artist": artist,
        "uri": t.get("uri", ""),
        "duration": (t.get("length") or 0) // 1000,
        "source": detect_source(t.get("uri", "")),
    }


def format_mopidy_track(t):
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
        "source": detect_source(uri),
    }


def load_liked_songs():
    try:
        with open(LIKED_SONGS_CACHE) as f:
            return json.load(f).get("tracks", [])
    except Exception:
        return []


LIKED_MAX_AGE = 3600                      # refresh the local list when older (seconds)
LIKED_REFRESH_LOCK = "/tmp/mopidy-liked-refresh.lock"


def liked_songs_stale():
    try:
        return time.time() - os.path.getmtime(LIKED_SONGS_CACHE) > LIKED_MAX_AGE
    except OSError:
        return True


def refresh_liked_songs():
    """Rewrite the local Liked Songs list from Spotify (via mopidy). Returns the count.

    mopidy_rmpc only refreshes this file when an MPD client asks for Liked Songs,
    which the panel never does, so the helper keeps it fresh itself. One lookup,
    about 1 Spotify request per 50 tracks. An empty result never overwrites the file.
    """
    from .client import rpc

    try:      # one refresh at a time; a lock older than 5 min is a dead run
        if time.time() - os.path.getmtime(LIKED_REFRESH_LOCK) < 300:
            return 0
    except OSError:
        pass
    open(LIKED_REFRESH_LOCK, "w").close()
    try:
        result = rpc("core.library.lookup", timeout=120, uris=["spotify:your:tracks"]) or {}
        tracks = result.get("spotify:your:tracks") or []
        if not tracks:
            return 0
        data = {
            "timestamp": time.time(),
            "count": len(tracks),
            "tracks": [
                {
                    "uri": t.get("uri", ""),
                    "name": t.get("name", ""),
                    "artists": [a.get("name", "") for a in t.get("artists") or []],
                    "album": (t.get("album") or {}).get("name"),
                    "length": t.get("length"),
                }
                for t in tracks
            ],
        }
        os.makedirs(os.path.dirname(LIKED_SONGS_CACHE), exist_ok=True)
        tmp = LIKED_SONGS_CACHE + ".tmp"
        with open(tmp, "w") as f:
            json.dump(data, f)
        os.replace(tmp, LIKED_SONGS_CACHE)
        return len(tracks)
    finally:
        try:
            os.remove(LIKED_REFRESH_LOCK)
        except OSError:
            pass


def get_all_uris(uri):
    from .client import rpc

    if uri == LIKED_SONGS_URI:
        return [t["uri"] for t in load_liked_songs() if t.get("uri")]
    playlist = rpc("core.playlists.lookup", uri=uri)
    if not playlist or not playlist.get("tracks"):
        return []
    return [t["uri"] for t in playlist["tracks"] if t.get("uri")]


def get_mpc_options():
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
