"""Spotify: Web API (two tokens) + MPRIS for the official client.

Audio plays in the official Spotify client: librespot-based players are refused
decryption keys for this account (librespot #1649).

Two Web API tokens, because Spotify's Feb 2026 Development Mode rules stop new
personal apps from reading playlists they don't own (403) and cap search at 10:

    reader  Mopidy's app (auth.mopidy.com, client credentials from
            mopidy.com/ext/spotify). Library reads: playlists, playlist
            tracks, Liked Songs, search. Mopidy itself is not installed.
    player  Own developer app (PKCE, client ID only; spotify-connect.py login).
            Playback, queue, devices / Spotify Connect, volume.

Status, pause, skip, seek, shuffle and repeat of the local client go through
MPRIS (playerctl): local, instant, no quota.

Secrets: ~/.local/state/spotify-connect/auth.json (mode 600, never in dotfiles).
"""

import configparser
import json
import re
from concurrent.futures import ThreadPoolExecutor
import os
import socket
import subprocess
import threading
import time
import urllib.parse

from . import net

AUTH_FILE = os.path.expanduser("~/.local/state/spotify-connect/auth.json")
MOPIDY_CREDENTIALS = os.path.expanduser("~/.config/mopidy/credentials.conf")
ACCOUNTS = "https://accounts.spotify.com"
READER_TOKEN_URL = "https://auth.mopidy.com/spotify/token"
API = "https://api.spotify.com/v1"
PLAYER = "spotify"                      # MPRIS name of the official client
APP_CMD = ["spotify-launcher"]
DEVICE_WAIT = 20                        # seconds to wait for a cold-started client
LIKED = "spotify:liked"                 # panel-side URI for Liked Songs


class SpotifyError(Exception):
    pass


# ── secrets ──────────────────────────────────────────────────────────────

_auth_lock = threading.Lock()


def load_auth():
    try:
        with open(AUTH_FILE) as f:
            return json.load(f)
    except (OSError, ValueError):
        return {}


def save_auth(auth):
    os.makedirs(os.path.dirname(AUTH_FILE), mode=0o700, exist_ok=True)
    fd = os.open(AUTH_FILE + ".tmp", os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w") as f:
        json.dump(auth, f)
    os.replace(AUTH_FILE + ".tmp", AUTH_FILE)


def update_auth(**fields):
    with _auth_lock:
        auth = load_auth()
        auth.update(fields)
        save_auth(auth)


def store_player_tokens(tok, client_id=None):
    fields = {
        "access_token": tok["access_token"],
        "expires_at": time.time() + int(tok.get("expires_in", 3600)),
    }
    if tok.get("refresh_token"):
        fields["refresh_token"] = tok["refresh_token"]
    if client_id:
        fields["client_id"] = client_id
    update_auth(**fields)


def reader_credentials():
    """(client_id, client_secret) for Mopidy's app: auth.json, else mopidy's credentials.conf."""
    r = load_auth().get("reader") or {}
    if r.get("client_id") and r.get("client_secret"):
        return r["client_id"], r["client_secret"]
    cp = configparser.ConfigParser()
    try:
        cp.read(MOPIDY_CREDENTIALS)
        cid = cp.get("spotify", "client_id", fallback="").strip()
        sec = cp.get("spotify", "client_secret", fallback="").strip()
    except configparser.Error:
        cid = sec = ""
    return (cid, sec) if cid and sec else (None, None)


def player_linked():
    return bool(load_auth().get("refresh_token"))


# ── tokens ───────────────────────────────────────────────────────────────

class _Token:
    def __init__(self, fetch):
        self._fetch = fetch
        self._lock = threading.Lock()
        self._value = None
        self._expires = 0

    def get(self):
        with self._lock:
            if not self._value or time.time() > self._expires - 60:
                self._value, self._expires = self._fetch()
            return self._value

    def invalidate(self):
        with self._lock:
            self._value = None


def _fetch_player():
    auth = load_auth()
    if not auth.get("refresh_token"):
        raise SpotifyError("Spotify not linked: run spotify-connect.py login")
    if auth.get("access_token") and time.time() < auth.get("expires_at", 0) - 60:
        return auth["access_token"], auth["expires_at"]
    status, tok = net.request("POST", f"{ACCOUNTS}/api/token", form={
        "grant_type": "refresh_token",
        "refresh_token": auth["refresh_token"],
        "client_id": auth["client_id"],
    })
    if status != 200 or "access_token" not in tok:
        raise SpotifyError("Spotify login expired: run spotify-connect.py login")
    store_player_tokens(tok)
    return tok["access_token"], time.time() + int(tok.get("expires_in", 3600))


def _fetch_reader():
    import base64
    cid, secret = reader_credentials()
    if not cid:
        raise SpotifyError("No Mopidy Spotify credentials: run spotify-connect.py reader")
    basic = base64.b64encode(f"{cid}:{secret}".encode()).decode()
    status, tok = net.request("POST", READER_TOKEN_URL,
                              headers={"Authorization": f"Basic {basic}"},
                              form={"grant_type": "client_credentials"})
    if status != 200 or "access_token" not in tok:
        raise SpotifyError("Mopidy Spotify credentials rejected: re-authenticate at "
                           "mopidy.com/ext/spotify, then spotify-connect.py reader")
    return tok["access_token"], time.time() + int(tok.get("expires_in", 3600))


_player_token = _Token(_fetch_player)
_reader_token = _Token(_fetch_reader)


def _call(token, method, path, body=None, **query):
    url = path if path.startswith("https://") else f"{API}/{path}"
    query = {k: v for k, v in query.items() if v is not None}
    if query:
        url += ("&" if "?" in url else "?") + urllib.parse.urlencode(query)
    for attempt in (0, 1):
        status, data = net.request(method, url, body=body,
                                   headers={"Authorization": f"Bearer {token.get()}"})
        if status == 401 and attempt == 0:
            token.invalidate()
            continue
        return status, data


def player_api(method, path, body=None, **query):
    return _call(_player_token, method, path, body, **query)


def reader_api(method, path, body=None, **query):
    return _call(_reader_token, method, path, body, **query)


def error_text(status, data):
    err = data.get("error") if isinstance(data, dict) else None
    msg = err.get("message") if isinstance(err, dict) else err
    if status == 0:
        return f"network error ({msg})" if msg else "network error"
    return f"HTTP {status} {msg}" if msg else f"HTTP {status}"


def _check(status, data, what):
    if not 200 <= status < 300:
        raise SpotifyError(f"{what}: {error_text(status, data)}")
    return data


# ── formatting ───────────────────────────────────────────────────────────

def _image(images, min_width=60):
    """Smallest image at least min_width wide (lists come largest first)."""
    images = [i for i in (images or []) if i.get("url")]
    if not images:
        return ""
    sized = [i for i in images if (i.get("width") or 0) >= min_width]
    if sized:
        return min(sized, key=lambda i: i["width"])["url"]
    return images[0]["url"]


def format_track(t, position=None):
    album = t.get("album") or {}
    out = {
        "name": t.get("name") or "",
        "artist": ", ".join(a.get("name", "") for a in t.get("artists") or []),
        "album": album.get("name") or "",
        "uri": t.get("uri") or "",
        "duration": int((t.get("duration_ms") or 0) / 1000),
        "image": _image(album.get("images")),
        "source": "spotify",
    }
    if position is not None:
        out["position"] = position
    return out


def _art(images):
    return _image(images, min_width=300)


# ── library (reader token) ───────────────────────────────────────────────

def user_id():
    uid = load_auth().get("user_id")
    if uid:
        return uid
    me = _check(*reader_api("GET", "me"), "Spotify profile")
    update_auth(user_id=me["id"])
    return me["id"]


def playlists():
    uid = user_id()
    status, liked = reader_api("GET", "me/tracks", limit=1)
    out = [{
        "name": "Liked Songs", "uri": LIKED, "owner": "",
        "total": liked.get("total", 0) if status == 200 else 0, "image": "",
    }]
    path, query = "me/playlists", {"limit": 50}
    while path:
        data = _check(*reader_api("GET", path, **query), "Spotify playlists")
        for p in data.get("items") or []:
            if not p or not p.get("uri"):
                continue
            owner = p.get("owner") or {}
            name = owner.get("display_name") or ""
            if owner.get("id") == uid or name == owner.get("id"):
                name = ""          # yours, or an unreadable user ID: show nothing
            tracks = p.get("tracks") or p.get("items") or {}
            out.append({
                "name": p.get("name") or "", "uri": p["uri"], "owner": name,
                "total": tracks.get("total", 0), "image": _image(p.get("images")),
            })
        path, query = data.get("next"), {}
    return out


_TRACK_FIELDS = "total,items(is_local,track(uri,name,duration_ms,artists(name),album(name,images)))"
_ITEM_FIELDS = "total,items(is_local,item(uri,name,duration_ms,artists(name),album(name,images)))"


def playlist_tracks(uri, offset=0, limit=50):
    if uri == LIKED:
        data = _check(*reader_api("GET", "me/tracks", offset=offset, limit=limit),
                      "Liked Songs")
        items = [i.get("track") for i in data.get("items") or []]
    else:
        pid = uri.rsplit(":", 1)[-1]
        status, data = reader_api("GET", f"playlists/{pid}/tracks",
                                  offset=offset, limit=limit, fields=_TRACK_FIELDS)
        if status in (403, 404, 410):     # Spotify's newer /items path
            status, data = reader_api("GET", f"playlists/{pid}/items",
                                      offset=offset, limit=limit, fields=_ITEM_FIELDS)
        _check(status, data, "Playlist tracks")
        items = [i.get("track") or i.get("item") for i in data.get("items") or []]
    tracks = [format_track(t, offset + i) for i, t in enumerate(items)
              if t and t.get("uri") and t.get("name")]
    total = data.get("total", 0)
    return {"tracks": tracks, "total": total, "offset": offset,
            "has_more": offset + limit < total}


def _search_raw(query, types, limit):
    status, data = reader_api("GET", "search", q=query, type=types, limit=limit)
    if status == 400 and limit > 10:          # app capped at 10 per type
        return _search_raw(query, types, 10)
    return _check(status, data, "Spotify search")


def _norm(text):
    """Lowercase, no punctuation, no version noise ("Remastered 2011", "Live")."""
    text = (text or "").lower()
    text = re.sub(r"\s+-\s+.*(remaster|version|mix|edit|live|mono|stereo).*$", "", text)
    text = re.sub(r"\s*[\(\[][^\)\]]*(remaster|version|live|mono|stereo|deluxe|edition)[^\)\]]*[\)\]]", "", text)
    return re.sub(r"[^\w\s]", "", text).strip()


def _release_tag(album):
    kind = album.get("album_type") or ""
    if kind == "single":
        return "EP" if (album.get("total_tracks") or 1) >= 4 else "Single"
    return {"album": "Album", "compilation": "Compilation"}.get(kind, "Album")


def _year(album):
    return (album.get("release_date") or "")[:4]


def format_release(al):
    """Album / single / EP row for lists."""
    artists = ", ".join(x.get("name", "") for x in al.get("artists") or [])
    tag = _release_tag(al)
    return {"kind": "album", "name": al.get("name") or "", "uri": al.get("uri") or "",
            "tag": tag, "subtitle": " · ".join(x for x in (artists, _year(al)) if x),
            "image": _image(al.get("images")), "artist": artists, "album": "",
            "duration": 0, "source": "spotify", "total": al.get("total_tracks") or 0,
            "position": 0, "popularity": 0}


def _track_row(t, position=0):
    return {**format_track(t, position), "kind": "track", "tag": "", "subtitle": "",
            "total": 0, "popularity": t.get("popularity") or 0}


def _match(query, name):
    """How well a result name matches the query: 0..100."""
    q, n = _norm(query), _norm(name)
    if not q or not n:
        return 0
    if n == q:
        return 100
    if n.startswith(q):
        return 75
    words = q.split()
    if all(w in n.split() for w in words):
        return 60
    if all(w in n for w in words):
        return 45
    return 15


def search(query):
    """One list, best first: songs, artists, albums/singles/EPs and playlists
    ranked together by name match, Spotify popularity and Spotify's own order."""
    data = _search_raw(query, "track,artist,album,playlist", 20)
    scored = []

    def add(row, name, rank, count, popularity, kind_bonus=0, extra_text=""):
        match = max(_match(query, name), _match(query, f"{name} {extra_text}") - 15)
        order = 15 * (1 - rank / max(count, 1))          # Spotify's order within its type
        scored.append((match + 0.45 * popularity + order + kind_bonus, row))

    tracks = [t for t in (data.get("tracks") or {}).get("items") or [] if t and t.get("uri")]
    for i, t in enumerate(tracks):
        add(_track_row(t), t.get("name"), i, len(tracks), t.get("popularity") or 0,
            extra_text=" ".join(a.get("name", "") for a in t.get("artists") or []))
    artists = [a for a in (data.get("artists") or {}).get("items") or [] if a and a.get("uri")]
    for i, a in enumerate(artists):
        row = {"kind": "artist", "name": a.get("name") or "", "uri": a["uri"], "tag": "Artist",
               "subtitle": "", "image": _image(a.get("images")), "artist": "", "album": "",
               "duration": 0, "source": "spotify", "total": 0, "position": 0,
               "popularity": a.get("popularity") or 0}
        exact = _match(query, a.get("name")) == 100
        add(row, a.get("name"), i, len(artists), a.get("popularity") or 0, 15 if exact else -5)
    albums = [al for al in (data.get("albums") or {}).get("items") or [] if al and al.get("uri")]
    for i, al in enumerate(albums):
        # Search albums carry no popularity: borrow a middle value, Spotify's order decides
        add(format_release(al), al.get("name"), i, len(albums), 40,
            extra_text=" ".join(x.get("name", "") for x in al.get("artists") or []))
    playlists = [p for p in (data.get("playlists") or {}).get("items") or [] if p and p.get("uri")]
    for i, p in enumerate(playlists):
        owner = (p.get("owner") or {}).get("display_name") or ""
        row = {"kind": "playlist", "name": p.get("name") or "", "uri": p["uri"], "tag": "Playlist",
               "subtitle": f"by {owner}" if owner else "", "image": _image(p.get("images")),
               "artist": "", "album": "", "duration": 0, "source": "spotify",
               "total": (p.get("tracks") or p.get("items") or {}).get("total", 0),
               "position": 0, "popularity": 0}
        add(row, p.get("name"), i, len(playlists), 25, -10)
    scored.sort(key=lambda x: -x[0])
    return [row for _, row in scored]


# ── artist and album pages ───────────────────────────────────────────────

_page_cache = {}                # uri -> (time, data)
PAGE_TTL = 600


def _cached(uri, build):
    with _all_lock:
        hit = _page_cache.get(uri)
        if hit and time.time() - hit[0] < PAGE_TTL:
            return hit[1]
    data = build()
    with _all_lock:
        _page_cache[uri] = (time.time(), data)
    return data


def _top_tracks(aid, name):
    """Top 20: Spotify's top tracks (max 10) merged with an artist-filtered search
    (features included), one entry per song, ordered by popularity."""
    found = []
    status, data = reader_api("GET", f"artists/{aid}/top-tracks", market="from_token")
    if status != 200:
        status, data = reader_api("GET", f"artists/{aid}/top-tracks", market="US")
    if status == 200:
        found += data.get("tracks") or []
    offset = 0
    while offset < 75:
        status, data = reader_api("GET", "search", q=f'artist:"{name}"', type="track",
                                  limit=50, offset=offset)
        items = (data.get("tracks") or {}).get("items") or [] if status == 200 else []
        found += [t for t in items if t]
        if len(items) < 20:
            break
        offset += len(items)
    best = {}
    for t in found:
        if not t.get("uri") or not any(a.get("id") == aid for a in t.get("artists") or []):
            continue
        key = _norm(t.get("name"))
        if key not in best or (t.get("popularity") or 0) > (best[key].get("popularity") or 0):
            best[key] = t
    top = sorted(best.values(), key=lambda t: -(t.get("popularity") or 0))[:20]
    return [_track_row(t, i) for i, t in enumerate(top)]


def _releases(aid):
    """Albums, singles, EPs (no compilations or appears-on), newest first, deduplicated."""
    out, seen, path, query = [], set(), f"artists/{aid}/albums", {"include_groups": "album,single", "limit": 50}
    for _ in range(4):
        data = _check(*reader_api("GET", path, **query), "Artist releases")
        for al in data.get("items") or []:
            if not al or not al.get("uri"):
                continue
            key = (_norm(al.get("name")), _release_tag(al))
            if key in seen:                       # same release, other market
                continue
            seen.add(key)
            out.append(al)
        path, query = data.get("next"), {}
        if not path:
            break
    out.sort(key=lambda al: al.get("release_date") or "", reverse=True)
    return [format_release(al) for al in out]


def artist_page(uri):
    aid = uri.rsplit(":", 1)[-1]

    def build():
        a = _check(*reader_api("GET", f"artists/{aid}"), "Artist")
        return {
            "artist": {"name": a.get("name") or "", "uri": uri,
                       "image": _image(a.get("images"), 160)},
            "tracks": _top_tracks(aid, a.get("name") or ""),
            "releases": _releases(aid),
        }
    return _cached(uri, build)


def album_page(uri):
    aid = uri.rsplit(":", 1)[-1]

    def build():
        al = _check(*reader_api("GET", f"albums/{aid}"), "Album")
        image = _image(al.get("images"))
        items = list((al.get("tracks") or {}).get("items") or [])
        nxt = (al.get("tracks") or {}).get("next")
        while nxt:
            page = _check(*reader_api("GET", nxt), "Album tracks")
            items += page.get("items") or []
            nxt = page.get("next")
        tracks = []
        for i, t in enumerate(x for x in items if x and x.get("uri")):
            row = _track_row({**t, "album": {"name": al.get("name"), "images": al.get("images")}}, i)
            row["image"] = image
            tracks.append(row)
        artists = al.get("artists") or []
        return {
            "album": {"name": al.get("name") or "", "uri": uri, "tag": _release_tag(al),
                      "artist": ", ".join(x.get("name", "") for x in artists),
                      "artist_uri": (artists[0].get("uri") if artists else "") or "",
                      "year": _year(al), "image": _image(al.get("images"), 160),
                      "total": len(tracks)},
            "tracks": tracks,
        }
    return _cached(uri, build)


def track_links(uri):
    """Artists and album of a track, for clickable names under the cover."""
    tid = uri.rsplit(":", 1)[-1]
    t = _check(*reader_api("GET", f"tracks/{tid}"), "Track")
    album = t.get("album") or {}
    return {"artists": [{"name": a.get("name", ""), "uri": a.get("uri", "")}
                        for a in t.get("artists") or [] if a.get("uri")],
            "album": {"name": album.get("name", ""), "uri": album.get("uri", "")}}


# ── whole playlist (for filtering) ───────────────────────────────────────

_all_cache = {}                 # uri -> (time, tracks)
_all_lock = threading.Lock()
ALL_TTL = 600


def invalidate(uri):
    with _all_lock:
        _all_cache.pop(uri, None)


def playlist_all(uri):
    with _all_lock:
        hit = _all_cache.get(uri)
        if hit and time.time() - hit[0] < ALL_TTL:
            return hit[1]
    first = playlist_tracks(uri, 0, 50)
    offsets = range(50, first["total"], 50)
    with ThreadPoolExecutor(max_workers=6) as pool:
        pages = list(pool.map(lambda o: playlist_tracks(uri, o, 50)["tracks"], offsets))
    tracks = first["tracks"] + [t for page in pages for t in page]
    with _all_lock:
        _all_cache[uri] = (time.time(), tracks)
    return tracks


def playlist_filter(uri, query, limit=300):
    """Tracks of a playlist whose name/artist/album contain every word of query."""
    words = [w for w in query.lower().split() if w]
    tracks = playlist_all(uri)
    if not words:
        return tracks[:limit]
    hits = []
    for t in tracks:
        hay = f"{t['name']} {t['artist']} {t['album']}".lower()
        if all(w in hay for w in words):
            hits.append(t)
            if len(hits) >= limit:
                break
    return hits


# ── likes (player token: user-library-read / -modify) ────────────────────

_RELOGIN = "Liking needs one re-login: run spotify-connect.py login"


def liked(uri):
    status, data = player_api("GET", "me/library/contains", uris=uri)
    if status in (401, 403):
        raise SpotifyError(_RELOGIN)
    _check(status, data, "Spotify library")
    return bool(data[0]) if isinstance(data, list) and data else False


def set_liked(uri, on):
    status, data = player_api("PUT" if on else "DELETE", "me/library", uris=uri)
    if status in (401, 403):
        raise SpotifyError(_RELOGIN)
    _check(status, data, "Spotify library")
    invalidate(LIKED)


# ── MPRIS (the official client on this computer) ─────────────────────────

def _playerctl(*args, timeout=2):
    try:
        r = subprocess.run(["playerctl", "-p", PLAYER, *args],
                           capture_output=True, text=True, timeout=timeout)
        return r.stdout.strip() if r.returncode == 0 else ""
    except (OSError, subprocess.SubprocessError):
        return ""


_FIELDS = ["status", "artist", "title", "album", "mpris:artUrl",
           "mpris:length", "position", "mpris:trackid", "shuffle", "loop"]


def mpris_status():
    """Local client status in the daemon's format, or None if nothing is loaded."""
    # Trailing "." keeps empty last fields from being stripped with the newline.
    out = _playerctl("metadata", "--format",
                     "\t".join("{{%s}}" % f for f in _FIELDS) + "\t.")
    parts = out.split("\t")
    if len(parts) < len(_FIELDS) + 1 or parts[0].lower() not in ("playing", "paused"):
        return None
    v = dict(zip(_FIELDS, parts))

    def usec(x):
        try:
            return int(x) / 1_000_000
        except ValueError:
            return 0

    track_id = v["mpris:trackid"].rsplit("/", 1)[-1].rsplit(":", 1)[-1]
    return {
        "state": v["status"].lower(),
        "title": v["title"], "artist": v["artist"], "album": v["album"],
        "art_url": v["mpris:artUrl"],
        "uri": f"spotify:track:{track_id}" if track_id else "",
        "position": usec(v["position"]), "duration": usec(v["mpris:length"]),
        "shuffle": v["shuffle"].lower() in ("true", "on"),
        "repeat": v["loop"].lower() in ("playlist", "track"),
        "single": v["loop"].lower() == "track",
        "source": "spotify",
    }


def follow_command():
    """playerctl command that prints a line on every local client change."""
    return ["playerctl", "-p", PLAYER, "-F", "metadata", "--format",
            "{{status}} {{mpris:trackid}} {{shuffle}} {{loop}}"]


def mpris_toggle():
    _playerctl("play-pause")


def mpris_pause():
    _playerctl("pause")


def mpris_next():
    _playerctl("next")


def mpris_prev():
    _playerctl("previous")


def mpris_seek(seconds):
    _playerctl("position", str(int(seconds)))


def mpris_shuffle():
    _playerctl("shuffle", "Toggle")


def mpris_repeat():
    current = _playerctl("loop").lower()
    _playerctl("loop", "None" if current in ("playlist", "track") else "Playlist")


# ── devices / Spotify Connect (player token) ─────────────────────────────

def _client_running():
    try:
        return subprocess.run(["pgrep", "-x", "spotify"], capture_output=True).returncode == 0
    except OSError:
        return False


def _find_local(devs):
    """This computer's Spotify device among raw API devices, or None.

    The client names its device after the hostname or the OS ("CachyOS"), so
    the name alone is not enough: the ID is learned and stored in auth.json
    (a single Computer device while the client runs here, or the device that
    appears when the panel starts the client).
    """
    computers = [d for d in devs if d.get("type") == "Computer" and d.get("id")]
    host = socket.gethostname().lower()
    stored = load_auth().get("local_device_id")
    for d in computers:
        if d["id"] == stored:
            return d
    for d in computers:
        if d.get("name", "").lower() == host:
            return d
    if len(computers) == 1 and _client_running():
        update_auth(local_device_id=computers[0]["id"])
        return computers[0]
    return None


def _raw_devices():
    data = _check(*player_api("GET", "me/player/devices"), "Spotify devices")
    return data.get("devices") or []


def devices():
    raw = _raw_devices()
    local = _find_local(raw)
    out = []
    for d in raw:
        if not d.get("id"):
            continue
        out.append({
            "id": d["id"], "name": d.get("name") or "", "type": d.get("type") or "",
            "active": bool(d.get("is_active")), "volume": d.get("volume_percent"),
            "local": local is not None and d["id"] == local["id"],
        })
    # This computer first even when the client is closed (it starts on demand).
    if not any(d["local"] for d in out):
        out.insert(0, {"id": "local", "name": socket.gethostname(), "type": "Computer",
                       "active": False, "volume": None, "local": True})
    out.sort(key=lambda d: (not d["local"], d["name"].lower()))
    return out


def is_local_id(device_id):
    stored = load_auth().get("local_device_id")
    return bool(device_id) and device_id == stored


def local_device_id(start=True):
    """ID of this computer's client; starts the client if needed."""
    raw = _raw_devices()
    dev = _find_local(raw)
    if dev:
        return dev["id"]
    if not start:
        return None
    before = {d.get("id") for d in raw}
    try:
        subprocess.Popen(APP_CMD, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                         stdin=subprocess.DEVNULL, start_new_session=True)
    except OSError as e:
        raise SpotifyError(f"cannot start Spotify app: {e}")
    deadline = time.time() + DEVICE_WAIT
    while time.time() < deadline:
        time.sleep(1)
        raw = _raw_devices()
        dev = _find_local(raw)
        if dev:
            return dev["id"]
        new = [d for d in raw if d.get("type") == "Computer" and d.get("id") not in before]
        if len(new) == 1:                     # the client we just started
            update_auth(local_device_id=new[0]["id"])
            return new[0]["id"]
    raise SpotifyError("Spotify app did not come online")


def transfer(device_id):
    _check(*player_api("PUT", "me/player", {"device_ids": [device_id], "play": True}),
           "Spotify transfer")


def remote_state():
    """me/player as a status dict, or None when no device has a session."""
    status, data = player_api("GET", "me/player", additional_types="track")
    if status == 204 or not data or "device" not in data:
        return None
    _check(status, data, "Spotify player")
    item = data.get("item") or {}
    album = item.get("album") or {}
    dev = data.get("device") or {}
    repeat = data.get("repeat_state") or "off"
    return {
        "state": "playing" if data.get("is_playing") else "paused",
        "title": item.get("name") or "",
        "artist": ", ".join(a.get("name", "") for a in item.get("artists") or []),
        "album": album.get("name") or "",
        "art_url": _art(album.get("images")),
        "uri": item.get("uri") or "",
        "position": (data.get("progress_ms") or 0) / 1000,
        "duration": (item.get("duration_ms") or 0) / 1000,
        "shuffle": bool(data.get("shuffle_state")),
        "repeat": repeat != "off", "single": repeat == "track",
        "source": "spotify",
        "context": (data.get("context") or {}).get("uri") or "",
        "links": {"artists": [{"name": a.get("name", ""), "uri": a.get("uri", "")}
                              for a in item.get("artists") or [] if a.get("uri")],
                  "album": {"name": album.get("name", ""), "uri": album.get("uri", "")}},
        "device": {"id": dev.get("id") or "", "name": dev.get("name") or "",
                   "type": dev.get("type") or "",
                   "local": dev.get("type") == "Computer" and (
                       is_local_id(dev.get("id")) or
                       (dev.get("name") or "").lower() == socket.gethostname().lower()),
                   "volume": dev.get("volume_percent")},
    }


# ── playback (player token) ──────────────────────────────────────────────

def play(body, device_id, volume=None):
    _check(*player_api("PUT", "me/player/play", body, device_id=device_id), "Spotify play")
    if volume is not None:
        # Spotify keeps its own per-device volume, which drifts (seen at 33%):
        # pin it to the panel's music volume.
        player_api("PUT", "me/player/volume", volume_percent=int(volume), device_id=device_id)


def play_context(context_uri, device_id, track_uri=None, index=0, volume=None):
    """Play a playlist/collection from a track; the rest follows natively."""
    if context_uri == LIKED:
        context_uri = f"spotify:user:{user_id()}:collection"
    if context_uri.startswith("spotify:artist:"):       # artists take no offset
        play({"context_uri": context_uri}, device_id, volume)
        return
    offset = {"uri": track_uri} if track_uri else {"position": index}
    try:
        play({"context_uri": context_uri, "offset": offset}, device_id, volume)
    except SpotifyError:
        if not track_uri:
            raise
        # Track URI not found in the context (relinked track): use the index.
        play({"context_uri": context_uri, "offset": {"position": index}}, device_id, volume)


def play_uris(uris, index, device_id, volume=None):
    play({"uris": list(uris)[:100], "offset": {"position": int(index)}}, device_id, volume)


def control(action, device_id, **query):
    """Remote device control: pause, play, next, previous, seek, shuffle, repeat, volume."""
    method, path = {
        "pause": ("PUT", "me/player/pause"), "play": ("PUT", "me/player/play"),
        "next": ("POST", "me/player/next"), "previous": ("POST", "me/player/previous"),
        "seek": ("PUT", "me/player/seek"), "shuffle": ("PUT", "me/player/shuffle"),
        "repeat": ("PUT", "me/player/repeat"), "volume": ("PUT", "me/player/volume"),
    }[action]
    _check(*player_api(method, path, device_id=device_id, **query), f"Spotify {action}")


def set_shuffle(state, device_id):
    control("shuffle", device_id, state="true" if state else "false")


def queue_add(uri, device_id):
    _check(*player_api("POST", "me/player/queue", uri=uri, device_id=device_id),
           "Spotify queue")


def queue(limit=50):
    """Current track + what plays next."""
    data = _check(*player_api("GET", "me/player/queue"), "Spotify queue")
    items = ([data["currently_playing"]] if data.get("currently_playing") else []) \
        + (data.get("queue") or [])
    tracks = [{**format_track(t, i + 1), "is_current": i == 0}
              for i, t in enumerate(items[:limit]) if t]
    return {"tracks": tracks, "total": len(tracks), "reorder": False}


def jump_to(uri, following, device_id, volume=None):
    """Play a queue entry directly (the API has no "skip to N").

    Inside the current context: restart the context at that track, so the rest
    of the playlist still follows. Otherwise play it plus what was queued after it.
    """
    state = remote_state() or {}
    ctx = state.get("context")
    if ctx and not ctx.startswith("spotify:artist:"):
        try:
            play({"context_uri": ctx, "offset": {"uri": uri}}, device_id, volume)
            return
        except SpotifyError:
            pass
    play({"uris": [uri, *following][:100]}, device_id, volume)
