"""The panel's player: routes every command to the active backend, pushes status.

Backends, in order of precedence:
    mpv           YouTube (its playlist is the YouTube queue)
    Spotify Connect device elsewhere (phone, speaker): Web API, polled
    Spotify client on this computer: MPRIS, change-driven via playerctl -F

Status is recomputed only when something changes (mpv observer, playerctl
follow, a command) or, for a remote device, on a slow poll; it is pushed to
QuickShell as an event. Each new track that plays is logged to history.
"""

import json
import os
import random
import subprocess
import sys
import threading
import time

from . import history, lyrics, mpv as mpvmod, spotify, volume, youtube

REMOTE_POLL_PLAYING = 3        # seconds
REMOTE_POLL_PAUSED = 15
TRANSFER_GRACE = 8             # seconds Spotify's API may still report the old device
PREFS_FILE = os.path.expanduser("~/.local/state/music/prefs.json")
LOADING_TIMEOUT = 20


def _notify(message):
    """Playback errors: the panel may be closed (media keys), so tell the desktop."""
    try:
        subprocess.Popen(["notify-send", "-a", "Music", "Music", message],
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    except OSError:
        pass


def _log(*args):
    print("music-daemon:", *args, file=sys.stderr, flush=True)


class Player:
    def __init__(self, emit):
        self._emit = emit
        self.history = history.History()
        self.volume = volume.load()
        self.remote = None              # Connect device playing elsewhere: {"id", "name", ...}
        self._loading = None            # {"prev": uri, "until": t} after a play request
        self._spotify_queue = []        # uris of the last Spotify queue sent to the panel
        self._liked = {}                # track uri -> bool (None while asking)
        self._transfer_until = 0        # after a device switch: trust it, poll fast
        self._links = {}                # track uri -> {"artists": [...], "album": {...}}
        self._routed_uri = ""           # last Spotify track routed into the Music output
        self._route_try = 0.0           # last routing attempt (retried until the stream exists)
        self._route_tries = {}          # uri -> failed attempts
        self._sink_seen = None          # Music sink index the stored volume was applied to
        self.like_error = ""
        self._last = {}
        self._dirty = threading.Event()
        self.mpv = mpvmod.Mpv(self.touch)
        for target in (self._status_loop, self._follow_spotify, self._discover_remote):
            threading.Thread(target=target, daemon=True).start()
        self.touch()

    def touch(self):
        self._dirty.set()

    # ── status ───────────────────────────────────────────────────────────

    def _follow_spotify(self):
        while True:
            try:
                p = subprocess.Popen(spotify.follow_command(), stdout=subprocess.PIPE,
                                     stderr=subprocess.DEVNULL, text=True)
                for _ in p.stdout:
                    self.touch()
                p.wait()
            except OSError:
                pass
            time.sleep(3)

    def _discover_remote(self):
        """Is Spotify's active session on another device (phone, speaker)?

        Run at start and whenever the panel asks for status (it opens), so a
        switch made in the Spotify app or on the phone is picked up.
        """
        if not spotify.player_linked() or self.mpv.active():
            return
        try:
            st = spotify.remote_state()
        except spotify.SpotifyError:
            return
        if st and st["device"]["id"] and not st["device"]["local"]:
            self.remote = st["device"]
        elif st and st["device"]["local"]:
            self.remote = None
        self.touch()

    def refresh(self):
        self._discover_remote()
        return self.status()

    def _status_loop(self):
        while True:
            timeout = None
            if self.remote:
                timeout = REMOTE_POLL_PLAYING if self._last.get("state") == "playing" \
                    else REMOTE_POLL_PAUSED
            if self._loading or time.time() < self._transfer_until:
                timeout = 1
            self._dirty.wait(timeout)
            time.sleep(0.04)            # coalesce bursts (mpv sends several changes at once)
            self._dirty.clear()
            try:
                st = self.status()
            except Exception as e:      # never let the loop die
                _log("status failed:", repr(e))
                continue
            self._last = st
            self._emit("status", st)
            self._log_history(st)

    def _stopped(self):
        return {"state": "stopped", "title": "", "artist": "", "album": "", "art_url": "",
                "uri": "", "position": 0, "duration": 0, "shuffle": False,
                "repeat": False, "single": False, "source": ""}

    def _yt_fallback(self, vid):
        h = self.history.find(f"yt:video:{vid}")
        return {"name": h["name"], "artist": h.get("artist", "")} if h else None

    def _mpv_status(self):
        pending = self.mpv.pending
        vid = mpvmod.video_id(self.mpv.get("path") or "") or pending
        meta = youtube.meta(vid, self._yt_fallback)
        duration = self.mpv.get("duration") or 0
        loading = bool(pending) or not duration
        title = meta.get("name") or ("" if loading else self.mpv.get("media-title") or "")
        loop = self.mpv.get("loop-playlist")
        return {
            "state": "paused" if self.mpv.get("pause") and not loading else "playing",
            "loading": loading,
            "title": title or "Loading…", "artist": meta.get("artist", ""), "album": "",
            "art_url": youtube.thumb(vid, "hqdefault"),
            "uri": f"yt:video:{vid}" if vid else "",
            "position": self.mpv.get("time-pos") or 0, "duration": duration,
            "shuffle": False, "repeat": loop not in (None, False, "no"), "single": False,
            "source": "yt", "can_reorder": True,
        }

    def _spotify_status(self):
        local = spotify.mpris_status()
        if self.remote:
            # The desktop client mirrors remote playback over MPRIS ("Playing"
            # while the phone plays), so in remote mode the API decides.
            try:
                rs = spotify.remote_state()
            except spotify.SpotifyError:
                return local or self._stopped()
            if time.time() < self._transfer_until and (not rs or rs["device"]["id"] != self.remote["id"]):
                # Just switched: the API still reports the old device. Show the
                # one picked (with whatever track info there is) until it agrees.
                st = dict(rs or local or self._stopped())
                st["source"] = "spotify"
                st["device"] = dict(self.remote)
                return st
            if rs and rs["device"]["id"] and not rs["device"]["local"]:
                self._transfer_until = 0
                self.remote = rs["device"]      # follows device switches made elsewhere
                return rs
            self.remote = None                  # back on this computer, or no session
        return local or self._stopped()

    def status(self):
        st = self._mpv_status() if self.mpv.active() else self._spotify_status()
        if self._loading:
            done = (st["state"] == "playing" and not st.get("loading")
                    and st["uri"] != self._loading["prev"])
            if done or time.time() > self._loading["until"]:
                self._loading = None
        st["loading"] = bool(st.get("loading") or self._loading)
        st.setdefault("can_reorder", False)
        st["liked"] = self._liked_state(st)
        st["links"] = st.pop("links", None) or self._links_state(st)
        sink = volume.music_sink()
        st["music_sink"] = sink is not None
        if sink is not None and sink != self._sink_seen:
            self._sink_seen = sink           # new or recreated Music output: give it the music volume
            threading.Thread(target=volume.set_music_output, args=(self.volume,), daemon=True).start()
        if (sink is not None and st["source"] == "spotify" and not self.remote
                and st["uri"] != self._routed_uri and time.time() - self._route_try > 4.5
                and self._route_tries.get(st["uri"], 0) < 12):
            self._route_try = time.time()
            threading.Thread(target=self._route, args=(st["uri"],), daemon=True).start()
        st.pop("context", None)
        dev = st.pop("device", None)
        if self.remote and st["source"] == "spotify" and dev:
            st["device"] = {"name": dev["name"], "type": dev["type"], "remote": True}
            st["volume"] = dev.get("volume") if dev.get("volume") is not None else self.volume
        else:
            st["device"] = {"name": "This computer", "type": "Computer", "remote": False}
            st["volume"] = self.volume
        return st

    def _liked_state(self, st):
        """True/False for a Spotify track, None if unknown (YouTube, not yet asked)."""
        uri = st.get("uri") or ""
        if st.get("source") != "spotify" or not uri.startswith("spotify:track:"):
            return None
        if uri not in self._liked:
            self._liked[uri] = None
            threading.Thread(target=self._ask_liked, args=(uri,), daemon=True).start()
        return self._liked[uri]

    def _links_state(self, st):
        """Artists + album (with URIs) of a Spotify track; fetched once per track."""
        uri = st.get("uri") or ""
        if st.get("source") != "spotify" or not uri.startswith("spotify:track:"):
            return None
        if uri not in self._links:
            self._links[uri] = None
            threading.Thread(target=self._ask_links, args=(uri,), daemon=True).start()
        return self._links[uri]

    def _ask_links(self, uri):
        try:
            self._links[uri] = spotify.track_links(uri)
        except spotify.SpotifyError:
            return
        self.touch()

    def _ask_liked(self, uri):
        try:
            self._liked[uri] = spotify.liked(uri)
        except spotify.SpotifyError as e:
            self.like_error = str(e)
            return                      # stays None: the heart shows as unknown
        self.touch()

    def _log_history(self, st):
        if st["state"] != "playing" or st["loading"] or not st["uri"] or not st["title"]:
            return
        if st["uri"] == (self.history.items(limit=1) or [{}])[0].get("uri"):
            return
        image = st["art_url"]
        if st["source"] == "yt":
            image = youtube.thumb(mpvmod.video_id(st["uri"]), "default")
        self.history.add({"name": st["title"], "artist": st["artist"], "album": st["album"],
                          "uri": st["uri"], "image": image, "source": st["source"]})
        self._emit("recent", None)

    # ── helpers ──────────────────────────────────────────────────────────

    def _target(self):
        """Spotify device to play on: the remote one in use, else this computer."""
        return self.remote["id"] if self.remote else spotify.local_device_id()

    def _route(self, uri):
        """Route Spotify into the Music output. The track counts as done only
        once its stream was there (it may not exist yet, e.g. after a PipeWire
        restart); otherwise retry every 5 s, for up to a minute per track."""
        if volume.route_to_music("spotify"):
            self._routed_uri = uri
            return
        tries = self._route_tries.get(uri, 0) + 1
        self._route_tries = {uri: tries}
        if tries < 12:
            time.sleep(5)
            self.touch()

    def _pin(self):
        """Spotify client volume to set at play start (this computer only):
        100 into the Music output, else the music volume itself."""
        if self.remote:
            return None
        return 100 if volume.music_sink() is not None else self.volume

    def _current_uri(self):
        """What is playing right now (not the last pushed status, which can lag)."""
        if self.mpv.active():
            vid = mpvmod.video_id(self.mpv.get("path") or "") or self.mpv.pending
            return f"yt:video:{vid}" if vid else ""
        local = spotify.mpris_status()
        if local and not self.remote:
            return local["uri"]
        return self._last.get("uri", "")

    def _start_loading(self):
        self._loading = {"prev": self._current_uri(), "until": time.time() + LOADING_TIMEOUT}
        self.touch()

    def _guard(self, fn):
        try:
            return fn()
        except spotify.SpotifyError as e:
            self._loading = None
            self.touch()
            _notify(str(e))
            raise

    def _pause_spotify(self):
        local = spotify.mpris_status()
        if local and local["state"] == "playing":
            spotify.mpris_pause()
        elif self.remote and self._last.get("state") == "playing":
            try:
                spotify.control("pause", self.remote["id"])
            except spotify.SpotifyError:
                pass

    # ── commands: playback ───────────────────────────────────────────────

    def play(self, uri):
        if uri.startswith("yt:"):
            vid = mpvmod.video_id(uri)
            if not vid:
                raise ValueError(f"not a YouTube uri: {uri}")
            self._pause_spotify()
            self._start_loading()
            self.mpv.play(vid, self.volume, volume.music_sink() is not None)
        else:
            self.mpv.kill()
            self._start_loading()
            self._guard(lambda: spotify.play({"uris": [uri]}, self._target(), self._pin()))
        self.touch()

    def play_context(self, context, track_uri=None, index=0, shuffle=False, total=0):
        self.mpv.kill()
        self._start_loading()

        def go():
            dev = self._target()
            if shuffle:
                start = random.randrange(total) if total > 0 else 0
                spotify.play_context(context, dev, None, start, self._pin())
            else:
                spotify.play_context(context, dev, track_uri, index, self._pin())
            if shuffle or track_uri is None:      # Shuffle / Play buttons set the mode
                try:
                    spotify.set_shuffle(shuffle, dev)
                except spotify.SpotifyError:
                    pass
        self._guard(go)
        self.touch()

    def play_uris(self, uris, index=0):
        """A list of tracks from one of them (artist top songs)."""
        self.mpv.kill()
        self._start_loading()
        self._guard(lambda: spotify.play_uris(uris, index, self._target(), self._pin()))
        self.touch()

    def toggle(self):
        if self.mpv.active():
            self.mpv.command("cycle", "pause")
        elif self.remote:
            playing = self._last.get("state") == "playing"
            self._guard(lambda: spotify.control("pause" if playing else "play", self.remote["id"]))
        elif spotify.mpris_status():
            spotify.mpris_toggle()
        else:
            last = self.history.items(limit=1)      # nothing loaded: resume the last track
            if last:
                self.play(last[0]["uri"])
        self.touch()

    def next(self):
        if self.mpv.active():
            pos = self.mpv.get("playlist-pos")
            count = self.mpv.get("playlist-count") or 0
            if pos is not None and pos + 1 < count:
                self.mpv.command("playlist-next")
            else:
                self.mpv.kill()                       # end of the YouTube queue
        elif self.remote:
            self._guard(lambda: spotify.control("next", self.remote["id"]))
        else:
            spotify.mpris_next()
        self.touch()

    def prev(self):
        if self.mpv.active():
            pos = self.mpv.get("playlist-pos") or 0
            if pos > 0 and (self.mpv.get("time-pos") or 0) < 3:
                self.mpv.command("playlist-prev")
            else:
                self.mpv.command("seek", 0, "absolute")
        elif self.remote:
            self._guard(lambda: spotify.control("previous", self.remote["id"]))
        else:
            spotify.mpris_prev()
        self.touch()

    def seek(self, seconds):
        seconds = max(0, float(seconds))
        if self.mpv.active():
            self.mpv.command("seek", seconds, "absolute")
        elif self.remote:
            self._guard(lambda: spotify.control("seek", self.remote["id"],
                                                position_ms=int(seconds * 1000)))
        else:
            spotify.mpris_seek(seconds)
        self.touch()

    def shuffle(self):
        if self.mpv.active():
            self.mpv.command("playlist-shuffle")
        elif self.remote:
            on = not self._last.get("shuffle")
            self._guard(lambda: spotify.set_shuffle(on, self.remote["id"]))
        else:
            spotify.mpris_shuffle()
        self.touch()

    def repeat(self):
        if self.mpv.active():
            on = self.mpv.get("loop-playlist") not in (None, False, "no")
            self.mpv.set("loop-playlist", "no" if on else "inf")
        elif self.remote:
            state = "off" if self._last.get("repeat") else "context"
            self._guard(lambda: spotify.control("repeat", self.remote["id"], state=state))
        else:
            spotify.mpris_repeat()
        self.touch()

    def set_volume(self, v):
        v = max(0, min(100, int(v)))
        if self.remote and not self.mpv.active():
            self._guard(lambda: spotify.control("volume", self.remote["id"], volume_percent=v))
        else:
            self.volume = v
            volume.save(v)
            if volume.music_sink() is not None and volume.set_music_output(v):
                pass                          # players stay at 100 inside the Music output
            else:
                if self.mpv.active():
                    self.mpv.set("volume", v)
                volume.set_spotify_stream(v)  # keep the local client level in step
        self.touch()

    # ── commands: queue ──────────────────────────────────────────────────

    def queue(self, limit=50):
        if self.mpv.active():
            tracks = []
            for i, it in enumerate(self.mpv.playlist()[:limit]):
                vid = mpvmod.video_id(it.get("filename", ""))
                meta = youtube.meta(vid, self._yt_fallback)
                tracks.append({
                    "name": meta.get("name") or it.get("title") or it.get("filename", ""),
                    "artist": meta.get("artist", ""), "album": "",
                    "uri": f"yt:video:{vid}" if vid else "",
                    "image": youtube.thumb(vid, "default"), "source": "yt",
                    "position": i + 1, "is_current": bool(it.get("current") or it.get("playing")),
                })
            return {"tracks": tracks, "total": len(tracks), "reorder": True}
        if spotify.player_linked() and (self.remote or spotify.mpris_status()):
            q = spotify.queue(limit)
            self._spotify_queue = [t["uri"] for t in q["tracks"]]
            return q
        return {"tracks": [], "total": 0, "reorder": False}

    def queue_add(self, uri):
        if uri.startswith("yt:"):
            vid = mpvmod.video_id(uri)
            if not self.mpv.active():
                self._pause_spotify()
                self._start_loading()
            self.mpv.append(vid, self.volume, volume.music_sink() is not None)
        else:
            self._guard(lambda: spotify.queue_add(uri, self._target()))
        self.touch()

    def queue_play(self, position, uri=""):
        """Jump to queue entry `position` (1-based)."""
        if self.mpv.active():
            self.mpv.set("playlist-pos", int(position) - 1)
        else:
            following = []
            if uri in self._spotify_queue:
                following = self._spotify_queue[self._spotify_queue.index(uri) + 1:]
            self._start_loading()
            self._guard(lambda: spotify.jump_to(uri, following, self._target(), self._pin()))
        self.touch()

    def queue_move(self, frm, to):
        """Reorder the YouTube queue (1-based final positions). Spotify has no API for it."""
        if not self.mpv.active():
            raise ValueError("only the YouTube queue can be reordered")
        if not self.mpv.move(int(frm) - 1, int(to) - 1):
            raise ValueError("mpv refused the move")
        self.touch()

    # ── commands: library ────────────────────────────────────────────────

    def like(self, uri="", on=None):
        """Like / unlike a track (default: the current one, toggled)."""
        uri = uri or self._last.get("uri", "")
        if not uri.startswith("spotify:track:"):
            raise ValueError("only Spotify tracks can be liked")
        if on is None:
            on = not self._liked.get(uri)
        self._guard(lambda: spotify.set_liked(uri, bool(on)))
        self._liked[uri] = bool(on)
        self.touch()
        self._emit("library", None)
        return bool(on)

    # ── commands: Spotify Connect ────────────────────────────────────────

    def devices(self):
        devs = spotify.devices()
        # Spotify's own "active" flag is the truth; nothing active = this computer.
        any_active = any(d["active"] for d in devs)
        for d in devs:
            d["current"] = d["active"] if any_active else d["local"]
        return devs

    def transfer(self, device_id):
        devs = {d["id"]: d for d in spotify.devices()}
        dev = devs.get(device_id)
        if device_id == "local" or (dev and dev["local"]):
            local = self._guard(spotify.local_device_id)
            self._guard(lambda: spotify.transfer(local))
            self.remote = None
            self._transfer_until = 0
            try:
                spotify.player_api("PUT", "me/player/volume",
                                   volume_percent=self.volume, device_id=local)
            except spotify.SpotifyError:
                pass
        else:
            if not dev:
                raise ValueError("device is gone")
            self.mpv.kill()                   # the music moves off this computer
            self._guard(lambda: spotify.transfer(device_id))
            self.remote = {"id": device_id, "name": dev["name"], "type": dev["type"],
                           "local": False, "volume": dev.get("volume")}
            self._transfer_until = time.time() + TRANSFER_GRACE
        self.touch()

    # ── commands: browse ─────────────────────────────────────────────────

    def prefs(self):
        try:
            with open(PREFS_FILE) as f:
                return json.load(f)
        except (OSError, ValueError):
            return {}

    def set_pref(self, key, value):
        p = self.prefs()
        p[key] = value
        os.makedirs(os.path.dirname(PREFS_FILE), exist_ok=True)
        with open(PREFS_FILE + ".tmp", "w") as f:
            json.dump(p, f)
        os.replace(PREFS_FILE + ".tmp", PREFS_FILE)
        return p

    def recent(self, source=None, limit=200):
        return self.history.items(source or None, int(limit))

    def lyrics(self, title, artist, album="", duration=0, source="spotify"):
        return lyrics.get(title, artist, album, float(duration or 0), source)
