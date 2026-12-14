"""Music volume and routing: only the panel's players, never the system output.

With the "Music" output (pipewire.conf.d/50-music-sink.conf, a loopback sink
named `music`): Spotify and the panel's mpv (client name "qs-music") play into
it at 100 %, and the music volume is the volume of its onward stream
("music.output"). Visualizers record the sink's monitor, which is before that
volume, so they don't shrink when the music is turned down, and they hear
only music.

Without it (fallback), one stored level is applied per player:
    mpv                    mpv's own volume property (and --volume at start)
    Spotify, this computer the client's own PipeWire stream (pactl sink-input)
Spotify on another device always uses that device's volume (Web API).
"""

import json
import os
import subprocess
import time

FILE = os.path.expanduser("~/.local/state/music/volume")
DEFAULT = 80
MUSIC_SINK = "music"
MUSIC_OUT = "music.output"
APPS = {"spotify", "qs-music"}         # streams that belong in the Music output


def load():
    try:
        with open(FILE) as f:
            return max(0, min(100, int(f.read().strip())))
    except (OSError, ValueError):
        return DEFAULT


def save(v):
    os.makedirs(os.path.dirname(FILE), exist_ok=True)
    with open(FILE, "w") as f:
        f.write(str(int(v)))


def _pactl_list(what):
    try:
        out = subprocess.run(["pactl", "-f", "json", "list", what],
                             capture_output=True, text=True, timeout=2).stdout
        return json.loads(out or "[]")
    except (OSError, subprocess.SubprocessError, ValueError):
        return []


def _pactl(*args):
    subprocess.run(["pactl", *args], capture_output=True, timeout=2)


def _app(si):
    props = si.get("properties") or {}
    names = {str(props.get("application.name", "")).lower(),
             str(props.get("application.process.binary", "")).lower()}
    return next((n for n in names if n in APPS), "")


_sink_cache = [0.0, None]


def music_sink():
    """Index of the Music sink, or None (checked at most every 10 s)."""
    if time.time() - _sink_cache[0] > 10:
        sinks = _pactl_list("sinks")
        _sink_cache[:] = [time.time(), next((x.get("index") for x in sinks
                                             if x.get("name") == MUSIC_SINK), None)]
    return _sink_cache[1]


def route_to_music(app=None):
    """Move Spotify / qs-music streams into the Music output at 100 %.
    True when a stream of `app` (any, if None) was found. PipeWire remembers
    the target per app, so this is mostly a one-off."""
    sink = music_sink()
    if sink is None:
        return False
    found = False
    for si in _pactl_list("sink-inputs"):
        name = _app(si)
        if not name:
            continue
        found = found or app is None or name == app
        if si.get("sink") != sink:
            _pactl("move-sink-input", str(si.get("index")), MUSIC_SINK)
        _pactl("set-sink-input-volume", str(si.get("index")), "100%")
    return found


def set_music_output(v):
    """Music volume = the Music output's onward stream."""
    for si in _pactl_list("sink-inputs"):
        if (si.get("properties") or {}).get("node.name") == MUSIC_OUT:
            _pactl("set-sink-input-volume", str(si.get("index")), f"{int(v)}%")
            return True
    return False


def _spotify_inputs():
    return [si.get("index") for si in _pactl_list("sink-inputs")
            if _app(si) == "spotify" and si.get("index") is not None]


def set_spotify_stream(v):
    """Fallback (no Music output): set the local Spotify client's stream volume."""
    ids = _spotify_inputs()
    for idx in ids:
        _pactl("set-sink-input-volume", str(idx), f"{int(v)}%")
    return bool(ids)
