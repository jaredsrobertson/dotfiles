#!/usr/bin/env python3
"""music-daemon.py — backend of the QuickShell music panel.

Started and kept alive by quickshell/globals/Music.qml. Speaks JSON lines:

    stdin   {"id": 7, "cmd": "play", "args": {"uri": "spotify:track:…"}}
    stdout  {"id": 7, "ok": true, "data": …}     reply
            {"id": 7, "ok": false, "error": "…"}
            {"event": "status", "data": {…}}      pushed on every player change
            {"event": "recent"}                   history changed
            {"event": "library"}                  a track was liked / unliked

Player commands run one at a time, in order (a fast next-next-next must not
race); browsing requests run in parallel. Exits when stdin closes (QuickShell
quit or reloaded); a playing mpv keeps playing and is re-adopted on restart.
"""

import json
import os
import sys
import threading
from concurrent.futures import ThreadPoolExecutor

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from music import spotify, youtube                  # noqa: E402
from music.player import Player                     # noqa: E402

_out_lock = threading.Lock()


def send(obj):
    line = json.dumps(obj, separators=(",", ":"), ensure_ascii=False)
    with _out_lock:
        sys.stdout.write(line + "\n")
        sys.stdout.flush()


player = Player(lambda event, data: send({"event": event, "data": data}))

CONTROL = {
    "toggle": player.toggle, "next": player.next, "prev": player.prev,
    "seek": player.seek, "shuffle": player.shuffle, "repeat": player.repeat,
    "set_volume": player.set_volume, "play": player.play,
    "play_context": player.play_context, "queue_add": player.queue_add,
    "queue_play": player.queue_play, "queue_move": player.queue_move,
    "transfer": player.transfer, "like": player.like, "play_uris": player.play_uris,
    "set_pref": player.set_pref,
}
BROWSE = {
    "status": player.refresh, "queue": player.queue, "devices": player.devices,
    "recent": player.recent, "lyrics": player.lyrics,
    "playlists": spotify.playlists, "playlist_tracks": spotify.playlist_tracks,
    "search": spotify.search, "yt_search": youtube.search,
    "playlist_filter": spotify.playlist_filter,
    "artist_page": spotify.artist_page, "album_page": spotify.album_page,
    "prefs": player.prefs,
}

control_lane = ThreadPoolExecutor(max_workers=1)
browse_lane = ThreadPoolExecutor(max_workers=6)


def run(rid, fn, args):
    try:
        data = fn(**args)
        reply = {"id": rid, "ok": True, "data": data}
    except Exception as e:        # report every failure to the caller; keep serving
        reply = {"id": rid, "ok": False, "error": str(e) or type(e).__name__}
    if rid is not None:
        send(reply)


def main():
    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        try:
            req = json.loads(line)
            cmd, args, rid = req["cmd"], req.get("args") or {}, req.get("id")
        except (ValueError, KeyError, TypeError):
            continue
        if cmd in CONTROL:
            control_lane.submit(run, rid, CONTROL[cmd], args)
        elif cmd in BROWSE:
            browse_lane.submit(run, rid, BROWSE[cmd], args)
        elif rid is not None:
            send({"id": rid, "ok": False, "error": f"unknown command: {cmd}"})


if __name__ == "__main__":
    main()
