"""Recently played: every track that played in the panel's players.

Logged by the daemon on each track change (so playlist auto-advance counts),
Spotify and YouTube alike. Plays started on another device while this computer
was not following them are not seen.
"""

import json
import os
import threading
import time

FILE = os.path.expanduser("~/.local/state/music/recent.json")
OLD_YT_FILE = os.path.expanduser("~/.cache/mopidy-helper/yt-history.json")
MAX = 200


class History:
    def __init__(self):
        self._lock = threading.Lock()
        self._items = self._load()

    def _load(self):
        try:
            with open(FILE) as f:
                return json.load(f)
        except (OSError, ValueError):
            pass
        try:                                  # one-time import of the old YouTube history
            with open(OLD_YT_FILE) as f:
                old = json.load(f)
            return [{"name": h.get("name", ""), "artist": h.get("artist", ""), "album": "",
                     "uri": h.get("uri", ""), "image": "", "source": "yt",
                     "ts": h.get("timestamp", 0)} for h in old if h.get("uri")]
        except (OSError, ValueError):
            return []

    def _save(self):
        os.makedirs(os.path.dirname(FILE), exist_ok=True)
        with open(FILE + ".tmp", "w") as f:
            json.dump(self._items, f)
        os.replace(FILE + ".tmp", FILE)

    def add(self, entry):
        uri = entry.get("uri")
        if not uri:
            return False
        with self._lock:
            if self._items and self._items[0].get("uri") == uri:
                return False
            self._items = [i for i in self._items if i.get("uri") != uri]
            self._items.insert(0, {**entry, "ts": int(time.time())})
            del self._items[MAX:]
            try:
                self._save()
            except OSError:
                pass
            return True

    def items(self, source=None, limit=MAX):
        with self._lock:
            items = [i for i in self._items if not source or i.get("source") == source]
            return items[:limit]

    def find(self, uri):
        with self._lock:
            return next((i for i in self._items if i.get("uri") == uri), None)
