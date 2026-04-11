"""Track formatting and utility functions."""

import os
import json
import subprocess
import re
import time

LIKED_SONGS_CACHE = os.path.expanduser("~/.cache/mopidy-rmpc/liked_songs.json")
LIKED_SONGS_URI = "rmpc:liked-songs"
BATCH_SIZE = 100
BATCH_DELAY = 0.1
BG_ADD_PID_FILE = "/tmp/mopidy-bg-add.pid"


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


def background_add_tracks(track_uris):
    from .client import rpc

    for i in range(0, len(track_uris), BATCH_SIZE):
        batch = track_uris[i : i + BATCH_SIZE]
        rpc("core.tracklist.add", uris=batch)
        if i + BATCH_SIZE < len(track_uris):
            time.sleep(BATCH_DELAY)
