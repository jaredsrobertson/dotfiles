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
