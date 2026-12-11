#!/usr/bin/env python3
"""
mopidy-helper.py — Mopidy JSON-RPC helper for QuickShell music menu

Thin dispatcher importing from mopidy/ package modules:
    client.py     — JSON-RPC communication
    mpv.py        — mpv IPC for YouTube playback
    spotify.py    — Spotify playback through the official client
    cache.py      — Album art cache + YouTube history
    formatters.py — Track formatting + playlist helpers
"""

import json
import os
import re
import subprocess
import sys

# Add script directory to path for package import
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from mopidy.client import rpc
from mopidy import mpv
from mopidy import cache
from mopidy import spotify
from mopidy.formatters import (
    LIKED_SONGS_URI,
    detect_source, format_liked_track, format_mopidy_track,
    load_liked_songs, get_all_uris, get_mpc_options,
    liked_songs_stale, refresh_liked_songs,
)


def _is_yt(uri):
    return uri.startswith("yt:") or uri.startswith("youtube:")


def _spotify_active():
    """The official Spotify client is the current player (YouTube/mpv wins if running)."""
    return not mpv.is_active() and bool(spotify.app_state())


def _fail(message):
    """Report a playback error to the caller and to the user (the panel shows no errors)."""
    print(json.dumps({"ok": False, "error": message}))
    try:
        subprocess.Popen(["notify-send", "-a", "Music", "Music", message],
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    except OSError:
        pass


def cmd_status():
    if mpv.is_active():
        if not mpv.is_ready():
            meta = cache.yt_meta(mpv.pending_video_id())
            print(json.dumps({
                "state": "playing", "loading": True,
                "title": meta.get("name") or "Loading\u2026",
                "artist": meta.get("artist", ""),
                "album": "", "art_url": "", "uri": "yt:active",
                "position": 0, "duration": 0, "shuffle": False,
                "repeat": False, "single": False, "source": "yt",
            }))
            return

        paused = mpv.get_property("pause")
        position = mpv.get_property("time-pos") or 0
        duration = mpv.get_property("duration") or 0
        idle = mpv.get_property("idle-active")

        if idle:
            mpv.kill()
        else:
            path = mpv.get_property("path") or ""
            video_id = mpv.video_id_from_path(path)
            meta = cache.yt_meta(video_id)
            # media-title is just "watch?v=..." until the stream has loaded
            title = meta.get("name") or mpv.get_property("media-title") or ""
            art_url = f"https://img.youtube.com/vi/{video_id}/hqdefault.jpg" if video_id else ""

            shuffle, repeat, single = get_mpc_options()

            print(json.dumps({
                "state": "paused" if paused else "playing",
                "loading": not duration,
                "title": title, "artist": meta.get("artist", ""), "album": "",
                "art_url": art_url, "uri": "yt:active",
                "position": int(position), "duration": int(duration),
                "shuffle": shuffle, "repeat": repeat, "single": single,
                "source": "yt",
            }))
            return

    sp = spotify.status()
    if sp:
        print(json.dumps(sp))
        return

    result = {
        "state": "stopped", "position": 0, "duration": 0,
        "title": "", "artist": "", "album": "", "art_url": "",
        "uri": "", "shuffle": False, "repeat": False, "single": False,
        "source": "",
    }

    try:
        mpc_out = subprocess.run(
            ["timeout", "2", "mpc", "-f", "%artist%\t%title%\t%album%\t%file%"],
            capture_output=True, text=True, timeout=3,
        ).stdout.strip()
    except Exception:
        print(json.dumps(result))
        return

    lines = mpc_out.split("\n")
    if len(lines) < 2:
        print(json.dumps(result))
        return

    parts = lines[0].split("\t")
    if len(parts) >= 4:
        result["artist"] = parts[0] or ""
        result["title"] = parts[1] or ""
        result["album"] = parts[2] or ""
        result["uri"] = parts[3] or ""

    status_line = lines[1] if len(lines) > 1 else ""
    if "[playing]" in status_line:
        result["state"] = "playing"
    elif "[paused]" in status_line:
        result["state"] = "paused"

    time_match = re.search(r"(\d+):(\d+)/(\d+):(\d+)", status_line)
    if time_match:
        result["position"] = int(time_match.group(1)) * 60 + int(time_match.group(2))
        result["duration"] = int(time_match.group(3)) * 60 + int(time_match.group(4))

    opts_line = lines[2] if len(lines) > 2 else ""
    result["repeat"] = "repeat: on" in opts_line
    result["shuffle"] = "random: on" in opts_line
    result["single"] = "single: on" in opts_line
    result["source"] = detect_source(result["uri"])
    result["art_url"] = cache.fetch_art_url(result["uri"])

    print(json.dumps(result))


def cmd_art(uri):
    print(cache.fetch_art_url(uri))


def cmd_toggle():
    if mpv.is_ready():
        mpv._mpv_command(["cycle", "pause"])
        mpv.trigger_qs_refresh()
    elif _spotify_active():
        spotify.toggle()
    else:
        subprocess.run(["mpc", "toggle"], capture_output=True, timeout=3)


def _mpv_playlist_step(delta):
    """Move within mpv's queue. False if mpv is not playing or is at the edge."""
    if not mpv.is_ready():
        return False
    pos = mpv.get_property("playlist-pos")
    count = mpv.get_property("playlist-count") or 0
    if pos is None or not (0 <= pos + delta < count):
        return False
    mpv._mpv_command(["playlist-next" if delta > 0 else "playlist-prev"])
    mpv.trigger_qs_refresh()
    return True


def cmd_next():
    if _mpv_playlist_step(+1):
        return
    if mpv.is_active():
        mpv.kill()          # end of the YouTube queue
        return
    if _spotify_active():
        spotify.next_track()
    else:
        subprocess.run(["mpc", "next"], capture_output=True, timeout=3)


def cmd_prev():
    if _mpv_playlist_step(-1):
        return
    if mpv.is_ready():
        # first item of a YouTube queue: restart it rather than drop to mopidy
        mpv._mpv_command(["seek", 0, "absolute"])
        mpv.trigger_qs_refresh()
        return
    if mpv.is_active():
        mpv.kill()
        return
    if _spotify_active():
        spotify.prev_track()
    else:
        subprocess.run(["mpc", "prev"], capture_output=True, timeout=3)


def cmd_seek(seconds):
    if mpv.is_ready():
        mpv._mpv_command(["seek", seconds, "absolute"])
        mpv.trigger_qs_refresh()
    elif _spotify_active():
        spotify.seek(seconds)
        mpv.trigger_qs_refresh()
    else:
        subprocess.run(["mpc", "seek", str(seconds)], capture_output=True, timeout=3)


def cmd_stop():
    if mpv.is_active():
        mpv.kill()
    if spotify.app_state() == "playing":
        spotify.pause()
    subprocess.run(["mpc", "stop"], capture_output=True, timeout=3)


def cmd_shuffle():
    if _spotify_active():
        spotify.set_shuffle("Toggle")
    else:
        subprocess.run(["mpc", "random"], capture_output=True, timeout=3)


def cmd_repeat():
    if _spotify_active():
        spotify.toggle_repeat()
    else:
        subprocess.run(["mpc", "repeat"], capture_output=True, timeout=3)


def cmd_playlists():
    playlists = rpc("core.playlists.as_list") or []
    result = []
    liked = load_liked_songs()
    if liked:
        result.append({"name": f"Liked Songs ({len(liked)})", "uri": LIKED_SONGS_URI})
    for p in playlists:
        if p.get("name"):
            result.append({"name": p["name"], "uri": p.get("uri", "")})
    print(json.dumps(result))
    if liked_songs_stale():
        # Detached, output discarded: the panel must not wait on (or inherit) it.
        subprocess.Popen(
            [sys.executable, os.path.abspath(__file__), "liked-refresh"],
            stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL, start_new_session=True,
        )


def cmd_liked_refresh():
    print(json.dumps({"ok": True, "tracks": refresh_liked_songs()}))


def cmd_playlist_tracks(uri, offset=0, limit=50):
    if uri == LIKED_SONGS_URI:
        liked = load_liked_songs()
        page = liked[offset : offset + limit]
        print(json.dumps({
            "tracks": [format_liked_track(t) for t in page],
            "total": len(liked), "offset": offset,
            "has_more": offset + limit < len(liked),
        }))
        return
    playlist = rpc("core.playlists.lookup", uri=uri)
    all_tracks = playlist.get("tracks", []) if playlist else []
    page = all_tracks[offset : offset + limit]
    print(json.dumps({
        "tracks": [format_mopidy_track(t) for t in page],
        "total": len(all_tracks), "offset": offset,
        "has_more": offset + limit < len(all_tracks),
    }))


def cmd_spotify_search(query):
    results = rpc("core.library.search", query={"any": [query]}, uris=["spotify:"])
    tracks = []
    if results:
        for r in results:
            for t in (r.get("tracks") or [])[:40]:
                tracks.append(format_mopidy_track(t))
    print(json.dumps(tracks))


def _ytdlp_json(args, timeout=20):
    """Run yt-dlp, return parsed JSON or None."""
    try:
        out = subprocess.run(
            ["yt-dlp", "--no-warnings", "-J", *args],
            capture_output=True, text=True, timeout=timeout,
        ).stdout
        return json.loads(out) if out.strip() else None
    except (OSError, subprocess.SubprocessError, ValueError):
        return None


def _yt_entry(e):
    return {
        "name": e.get("title") or "",
        "artist": e.get("channel") or e.get("uploader") or "",
        "uri": f"yt:video:{e.get('id', '')}",
        "duration": int(e.get("duration") or 0),
        "source": "yt",
    }


def cmd_yt_search(query):
    # Search goes straight to yt-dlp (the same tool mpv plays through). The
    # Mopidy-YouTube backend is not involved: its search breaks on Mopidy 4.
    yt_match = mpv.YT_URL_RE.search(query)
    if yt_match:
        video_id = yt_match.group(1)
        info = _ytdlp_json(["--no-playlist", "--skip-download",
                            f"https://www.youtube.com/watch?v={video_id}"])
        results = [_yt_entry(info)] if info and info.get("id") else []
        cache.remember_yt_meta(results)
        print(json.dumps(results))
        return

    data = _ytdlp_json(["--flat-playlist", f"ytsearch20:{query}"])
    entries = (data or {}).get("entries") or []
    results = [_yt_entry(e) for e in entries if e and e.get("id")]
    cache.remember_yt_meta(results)
    print(json.dumps(results))


def cmd_search(query):
    yt_match = mpv.YT_URL_RE.search(query)
    if yt_match:
        cmd_yt_search(query)
        return
    cmd_spotify_search(query)


def _mpv_queue(limit):
    """Queue view while YouTube (mpv) is the active player."""
    items = mpv.playlist()
    tracks, current = [], 0
    for i, it in enumerate(items[:limit]):
        vid = mpv.video_id_from_path(it.get("filename", ""))
        meta = cache.yt_meta(vid)
        is_current = bool(it.get("current") or it.get("playing"))
        if is_current:
            current = i + 1
        tracks.append({
            "name": meta.get("name") or it.get("title") or it.get("filename", ""),
            "artist": meta.get("artist", ""),
            "uri": f"yt:video:{vid}" if vid else "",
            "position": i + 1,
            "is_current": is_current,
        })
    return {"tracks": tracks, "current": current, "total": len(items),
            "has_more": len(items) > limit}


def cmd_queue(limit=50):
    if mpv.is_ready():
        print(json.dumps(_mpv_queue(limit)))
        return
    if _spotify_active() and spotify.linked():
        print(json.dumps(spotify.queue(limit)))
        return
    try:
        status = subprocess.run(
            ["mpc", "status"], capture_output=True, text=True, timeout=3
        ).stdout
        current = 0
        total = 0
        for line in status.split("\n"):
            m = re.search(r"#(\d+)/(\d+)", line)
            if m:
                current = int(m.group(1))
                total = int(m.group(2))

        if total == 0:
            print(json.dumps({"tracks": [], "current": 0, "total": 0}))
            return

        playlist_out = subprocess.run(
            ["mpc", "-f", "%artist%\t%title%\t%file%", "playlist"],
            capture_output=True, text=True, timeout=5,
        ).stdout.strip()

        if not playlist_out:
            print(json.dumps({"tracks": [], "current": current, "total": total}))
            return

        playlist_lines = playlist_out.split("\n")
        tracks = []
        start = max(0, current - 1)
        end = min(start + limit, len(playlist_lines))
        for i in range(start, end):
            line = playlist_lines[i]
            if not line.strip():
                continue
            parts = line.split("\t")
            tracks.append({
                "name": parts[1] if len(parts) > 1 else parts[0],
                "artist": parts[0] if len(parts) > 1 else "",
                "uri": parts[2] if len(parts) > 2 else "",
                "position": i + 1,
                "is_current": (i + 1) == current,
            })

        print(json.dumps({
            "tracks": tracks, "current": current, "total": total,
            "has_more": end < len(playlist_lines),
        }))
    except Exception as e:
        print(json.dumps({"tracks": [], "current": 0, "total": 0, "error": str(e)}))


def cmd_yt_history():
    print(json.dumps(cache.load_yt_history()))


def cmd_yt_history_add(name, uri, artist=""):
    cache.save_yt_history_entry(name, uri, artist)
    print(json.dumps({"ok": True}))


def cmd_play_track(uri):
    mpv.kill()
    if _is_yt(uri):
        if spotify.app_state() == "playing":
            spotify.pause()
        ok = mpv.play_youtube(uri)
        print(json.dumps({"ok": ok, **({"error": "mpv failed"} if not ok else {})}))
        return
    try:
        spotify.play_track(uri)
        print(json.dumps({"ok": True}))
    except spotify.SpotifyError as e:
        _fail(str(e))


def cmd_play_playlist(uri, start_index=0, shuffle=False):
    """Play a playlist in the Spotify client, starting at the clicked track.

    The client gets the playlist itself as context, so the rest of the playlist
    follows natively: nothing is queued track by track.
    """
    mpv.kill()
    all_uris = get_all_uris(uri)
    # Start by track URI when known: the local Liked Songs list can lag Spotify's.
    target_uri = all_uris[start_index] if start_index < len(all_uris) else None
    try:
        if uri == LIKED_SONGS_URI:
            spotify.play_liked(target_uri, start_index)
        else:
            spotify.play_context(uri, target_uri, start_index)
        if shuffle:
            spotify.set_shuffle("On")
        print(json.dumps({"ok": True, "tracks": len(all_uris)}))
    except spotify.SpotifyError as e:
        _fail(str(e))


def cmd_queue_track(uri):
    # YouTube plays through mpv, so its queue lives in mpv's playlist.
    if _is_yt(uri):
        print(json.dumps({"ok": mpv.append_youtube(uri)}))
        return
    try:
        spotify.queue_add(uri)
        print(json.dumps({"ok": True}))
    except spotify.SpotifyError as e:
        _fail(str(e))


def cmd_play_position(position):
    """Jump to queue entry N (1-based) in whichever player is active."""
    if mpv.is_ready():
        mpv._mpv_command(["set_property", "playlist-pos", position - 1])
        mpv.trigger_qs_refresh()
    elif _spotify_active():
        spotify.skip_to(position)
    else:
        subprocess.run(["mpc", "play", str(position)], capture_output=True, timeout=3)


def main():
    if len(sys.argv) < 2:
        print(json.dumps({"error": "No command"}))
        sys.exit(1)

    cmd = sys.argv[1]
    dispatch = {
        "status": lambda: cmd_status(),
        "art": lambda: cmd_art(sys.argv[2]) if len(sys.argv) >= 3 else None,
        "playlists": lambda: cmd_playlists(),
        "playlist-tracks": lambda: cmd_playlist_tracks(
            sys.argv[2], int(sys.argv[3]) if len(sys.argv) >= 4 else 0,
            int(sys.argv[4]) if len(sys.argv) >= 5 else 50
        ) if len(sys.argv) >= 3 else None,
        "search": lambda: cmd_search(" ".join(sys.argv[2:])) if len(sys.argv) >= 3 else None,
        "spotify-search": lambda: cmd_spotify_search(" ".join(sys.argv[2:])) if len(sys.argv) >= 3 else None,
        "yt-search": lambda: cmd_yt_search(" ".join(sys.argv[2:])) if len(sys.argv) >= 3 else None,
        "play-track": lambda: cmd_play_track(sys.argv[2]) if len(sys.argv) >= 3 else None,
        "play-playlist": lambda: cmd_play_playlist(
            sys.argv[2], int(sys.argv[3]) if len(sys.argv) >= 4 else 0,
            len(sys.argv) >= 5 and sys.argv[4] == "shuffle",
        ) if len(sys.argv) >= 3 else None,
        "queue-track": lambda: cmd_queue_track(sys.argv[2]) if len(sys.argv) >= 3 else None,
        "play-position": lambda: cmd_play_position(int(sys.argv[2])) if len(sys.argv) >= 3 else None,
        "queue": lambda: cmd_queue(int(sys.argv[2]) if len(sys.argv) >= 3 else 50),
        "yt-history": lambda: cmd_yt_history(),
        "yt-history-add": lambda: cmd_yt_history_add(
            sys.argv[2], sys.argv[3], sys.argv[4] if len(sys.argv) >= 5 else ""
        ) if len(sys.argv) >= 4 else None,
        "toggle": lambda: cmd_toggle(),
        "next": lambda: cmd_next(),
        "prev": lambda: cmd_prev(),
        "seek": lambda: cmd_seek(int(sys.argv[2])) if len(sys.argv) >= 3 else None,
        "stop": lambda: cmd_stop(),
        "liked-refresh": lambda: cmd_liked_refresh(),
        "shuffle": lambda: cmd_shuffle(),
        "repeat": lambda: cmd_repeat(),
    }

    try:
        handler = dispatch.get(cmd)
        if handler:
            handler()
        else:
            print(json.dumps({"error": f"Unknown: {cmd}"}))
    except Exception as e:
        print(json.dumps({"error": str(e)}))
        sys.exit(1)


if __name__ == "__main__":
    main()
