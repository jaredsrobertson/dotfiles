"""YouTube search (yt-dlp) and video metadata.

mpv only learns a title once the stream has loaded, and never the channel, so
titles seen in search results are remembered here (in memory, the daemon is
long-lived) to label the player and queue immediately.
"""

import json
import re
import subprocess

URL_RE = re.compile(
    r"(?:https?://)?(?:www\.|m\.|music\.)?"
    r"(?:youtube\.com/(?:watch\?(?:.*&)?v=|shorts/|embed/)|youtu\.be/)"
    r"([a-zA-Z0-9_-]{11})"
)
META_MAX = 500

_meta = {}


def thumb(vid, quality="mqdefault"):
    return f"https://i.ytimg.com/vi/{vid}/{quality}.jpg" if vid else ""


def remember(entries):
    for e in entries:
        vid = (e.get("uri") or "").rsplit(":", 1)[-1]
        if vid and e.get("name"):
            _meta.pop(vid, None)
            _meta[vid] = {"name": e["name"], "artist": e.get("artist", "")}
    for k in list(_meta)[: max(0, len(_meta) - META_MAX)]:
        del _meta[k]


def meta(vid, fallback=None):
    """{'name', 'artist'} for a video id; fallback(vid) is asked on a miss."""
    hit = _meta.get(vid)
    if not hit and fallback:
        hit = fallback(vid)
        if hit:
            _meta[vid] = hit
    return hit or {}


def _ytdlp(args, timeout=20):
    try:
        out = subprocess.run(["yt-dlp", "--no-warnings", "-J", *args],
                             capture_output=True, text=True, timeout=timeout).stdout
        return json.loads(out) if out.strip() else None
    except (OSError, subprocess.SubprocessError, ValueError):
        return None


def _entry(e):
    vid = e.get("id", "")
    return {
        "name": e.get("title") or "",
        "artist": e.get("channel") or e.get("uploader") or "",
        "album": "",
        "uri": f"yt:video:{vid}",
        "duration": int(e.get("duration") or 0),
        "image": thumb(vid, "default"),
        "source": "yt",
    }


def search(query):
    m = URL_RE.search(query)
    if m:
        info = _ytdlp(["--no-playlist", "--skip-download",
                       f"https://www.youtube.com/watch?v={m.group(1)}"])
        results = [_entry(info)] if info and info.get("id") else []
    else:
        data = _ytdlp(["--flat-playlist", f"ytsearch20:{query}"])
        results = [_entry(e) for e in (data or {}).get("entries") or [] if e and e.get("id")]
    remember(results)
    return results
