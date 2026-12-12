"""Lyrics from LRCLIB (lrclib.net, free, no key): synced LRC when available.

Results (misses included, for a day) are cached on disk per artist + title.
"""

import hashlib
import json
import os
import re
import time
import urllib.parse

from . import net

API = "https://lrclib.net/api"
CACHE_DIR = os.path.expanduser("~/.cache/music/lyrics")
MISS_TTL = 86400

_TAG = re.compile(r"\[(\d+):(\d+(?:\.\d+)?)\]")
# "(Official Video)", "[HD]", "(Lyrics)", "(Remastered 2011)", "(feat. X)" …
_NOISE = re.compile(r"\s*[\(\[][^\)\]]*(official|video|audio|lyric|visuali[sz]er|hd|4k|"
                    r"remaster|feat\.|ft\.|live|mv)[^\)\]]*[\)\]]", re.I)
_SUFFIX = re.compile(r"\s+-\s+(\d{4}\s+)?remaster(ed)?.*$|\s+-\s+.*(version|mix|edit)$", re.I)


def parse_lrc(text):
    """[[ms, line], ...] sorted; a line with several time tags appears once per tag."""
    lines = []
    for raw in (text or "").splitlines():
        tags = _TAG.findall(raw)
        if not tags:
            continue
        words = _TAG.sub("", raw).strip()
        for m, s in tags:
            lines.append([int((int(m) * 60 + float(s)) * 1000), words])
    lines.sort(key=lambda x: x[0])
    return lines


def clean(title, artist, source):
    """Best-guess (title, artist) for a lookup. YouTube titles are often 'Artist - Song'."""
    title = _NOISE.sub("", title or "").strip()
    if source == "yt" and " - " in title:
        left, right = title.split(" - ", 1)
        artist, title = left.strip(), right.strip()
    elif source == "yt":
        artist = re.sub(r"\s*(- Topic|VEVO)$", "", artist or "", flags=re.I).strip()
    title = _SUFFIX.sub("", title).strip()
    return title, (artist or "").split(",")[0].strip()


def _result(d):
    synced = parse_lrc(d.get("syncedLyrics"))
    return {"found": True, "instrumental": bool(d.get("instrumental")),
            "synced": synced, "plain": "" if synced else (d.get("plainLyrics") or "")}


def _get(path, **query):
    return net.request("GET", f"{API}/{path}?" + urllib.parse.urlencode(query), timeout=8)


def _lookup(title, artist, album, duration, ctitle, cartist):
    if album and duration:
        status, d = _get("get", track_name=title, artist_name=artist,
                         album_name=album, duration=int(duration))
        if status == 200 and (d.get("syncedLyrics") or d.get("plainLyrics") or d.get("instrumental")):
            return _result(d)
    status, hits = _get("search", track_name=ctitle, artist_name=cartist)
    if status == 0:
        raise ConnectionError("lrclib.net unreachable")
    if status != 200 or not isinstance(hits, list) or not hits:
        return None

    def score(h):
        off = abs((h.get("duration") or 0) - duration) if duration else 0
        return (0 if h.get("syncedLyrics") else 1, off > 4, off)

    best = min(hits, key=score)
    if duration and abs((best.get("duration") or 0) - duration) > 15:
        return None                       # probably another song with the same name
    return _result(best)


def get(title, artist, album="", duration=0, source="spotify"):
    ctitle, cartist = clean(title, artist, source)
    if not ctitle:
        return {"found": False}
    key = hashlib.sha1(f"{cartist.lower()}\n{ctitle.lower()}".encode()).hexdigest()
    path = os.path.join(CACHE_DIR, key + ".json")
    try:
        with open(path) as f:
            cached = json.load(f)
        if cached.get("found") or time.time() - cached.get("ts", 0) < MISS_TTL:
            return cached
    except (OSError, ValueError):
        pass
    try:
        res = _lookup(title, artist, album, duration, ctitle, cartist) or {"found": False}
    except ConnectionError as e:
        return {"found": False, "error": str(e)}      # offline: don't cache the miss
    res["ts"] = int(time.time())
    try:
        os.makedirs(CACHE_DIR, exist_ok=True)
        with open(path, "w") as f:
            json.dump(res, f)
    except OSError:
        pass
    return res
