"""Music volume: only the panel's players, never the system output.

One stored level, applied to whichever player is active:
    mpv (YouTube)          mpv's own volume property (and --volume at start)
    Spotify, this computer the client's own PipeWire stream (pactl sink-input);
                           the client mirrors its stream volume as its slider
    Spotify, other device  that device's volume (Web API), not stored here
"""

import json
import os
import subprocess

FILE = os.path.expanduser("~/.local/state/music/volume")
DEFAULT = 80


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


def _spotify_inputs():
    try:
        out = subprocess.run(["pactl", "-f", "json", "list", "sink-inputs"],
                             capture_output=True, text=True, timeout=2).stdout
        inputs = json.loads(out or "[]")
    except (OSError, subprocess.SubprocessError, ValueError):
        return []
    found = []
    for si in inputs:
        props = si.get("properties") or {}
        names = {str(props.get("application.name", "")).lower(),
                 str(props.get("application.process.binary", "")).lower()}
        if "spotify" in names:
            found.append(si.get("index"))
    return [i for i in found if i is not None]


def set_spotify_stream(v):
    """Set the local Spotify client's stream volume. False if it has no stream."""
    ids = _spotify_inputs()
    for idx in ids:
        subprocess.run(["pactl", "set-sink-input-volume", str(idx), f"{int(v)}%"],
                       capture_output=True, timeout=2)
    return bool(ids)
