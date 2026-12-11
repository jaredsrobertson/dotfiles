"""Album art cache and YouTube history persistence."""

import json
import os
import time

ART_CACHE_FILE = "/tmp/mopidy-art-cache.json"
YT_HISTORY_FILE = os.path.expanduser("~/.cache/mopidy-helper/yt-history.json")
YT_HISTORY_MAX = 25


# =========================================================================
# Album art cache
# =========================================================================

def get_cached_art(uri):
    try:
        with open(ART_CACHE_FILE) as f:
            return json.load(f).get(uri)
    except Exception:
        return None


def cache_art(uri, art_url):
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


def fetch_art_url(uri):
    """Fetch art URL, using cache first, then Mopidy API."""
    from .client import rpc

    if not uri:
        return ""
    cached = get_cached_art(uri)
    if cached is not None:
        return cached

    images = rpc("core.library.get_images", timeout=3, uris=[uri])
    art_url = ""
    if images and uri in images and images[uri]:
        best = max(images[uri], key=lambda i: i.get("width", 0))
        art = best.get("uri", "")
        if art.startswith("/"):
            art = f"http://127.0.0.1:6680{art}"
        art_url = art

    cache_art(uri, art_url)
    return art_url


# =========================================================================
# YouTube history
# =========================================================================

def load_yt_history():
    try:
        with open(YT_HISTORY_FILE) as f:
            return json.load(f)
    except Exception:
        return []


def save_yt_history_entry(name, uri, artist=""):
    history = load_yt_history()
    entry = {
        "name": name,
        "artist": artist,
        "uri": uri,
        "timestamp": int(time.time()),
    }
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
# YouTube metadata (video id -> title/channel)
#
# mpv only knows a title once the stream has loaded, and never the channel.
# Search results are remembered here so the player and queue can label a
# video immediately.
# =========================================================================

YT_META_FILE = "/tmp/yt-meta-cache.json"
YT_META_MAX = 300


def remember_yt_meta(entries):
    meta = {}
    try:
        with open(YT_META_FILE) as f:
            meta = json.load(f)
    except Exception:
        pass
    for e in entries:
        vid = (e.get("uri") or "").rsplit(":", 1)[-1]
        if vid and e.get("name"):
            meta.pop(vid, None)
            meta[vid] = {"name": e["name"], "artist": e.get("artist", "")}
    for k in list(meta.keys())[: max(0, len(meta) - YT_META_MAX)]:
        del meta[k]
    try:
        with open(YT_META_FILE, "w") as f:
            json.dump(meta, f)
    except Exception:
        pass


def yt_meta(video_id):
    """{'name', 'artist'} for a video id, from search cache then history."""
    if not video_id:
        return {}
    try:
        with open(YT_META_FILE) as f:
            hit = json.load(f).get(video_id)
        if hit:
            return hit
    except Exception:
        pass
    for h in load_yt_history():
        if (h.get("uri") or "").endswith(video_id):
            return {"name": h.get("name", ""), "artist": h.get("artist", "")}
    return {}
