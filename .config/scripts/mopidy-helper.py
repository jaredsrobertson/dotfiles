#!/usr/bin/env python3
"""
mopidy-helper.py — Mopidy JSON-RPC helper for QuickShell music menu

Thin dispatcher importing from mopidy/ package modules:
    client.py     — JSON-RPC communication
    mpv.py        — mpv IPC for YouTube playback
    cache.py      — Album art cache + YouTube history
    formatters.py — Track formatting + playlist helpers
"""

import json
import os
import re
import subprocess
import sys
import time

# Add script directory to path for package import
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from mopidy.client import rpc
from mopidy import mpv
from mopidy import cache
from mopidy.formatters import (
    LIKED_SONGS_URI, BG_ADD_PID_FILE,
    detect_source, format_liked_track, format_mopidy_track,
    load_liked_songs, get_all_uris, get_mpc_options,
    background_add_tracks,
)


def cmd_status():
    if mpv.is_active():
        if not mpv.is_ready():
            print(json.dumps({
                "state": "playing", "title": "Loading...", "artist": "",
                "album": "", "art_url": "", "uri": "yt:active",
                "position": 0, "duration": 0, "shuffle": False,
                "repeat": False, "single": False, "source": "yt",
            }))
            return

        paused = mpv.get_property("pause")
        title = mpv.get_property("media-title") or ""
        position = mpv.get_property("time-pos") or 0
        duration = mpv.get_property("duration") or 0
        idle = mpv.get_property("idle-active")

        if idle:
            mpv.kill()
        else:
            path = mpv.get_property("path") or ""
            art_url = ""
            vid_match = mpv.YT_URL_RE.search(path)
            if vid_match:
                art_url = f"https://img.youtube.com/vi/{vid_match.group(1)}/hqdefault.jpg"

            shuffle, repeat, single = get_mpc_options()

            print(json.dumps({
                "state": "paused" if paused else "playing",
                "title": title, "artist": "", "album": "",
                "art_url": art_url, "uri": "yt:active",
                "position": int(position), "duration": int(duration),
                "shuffle": shuffle, "repeat": repeat, "single": single,
                "source": "yt",
            }))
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
    else:
        subprocess.run(["mpc", "toggle"], capture_output=True, timeout=3)


def cmd_next():
    if mpv.is_active():
        mpv.kill()
    subprocess.run(["mpc", "next"], capture_output=True, timeout=3)


def cmd_prev():
    if mpv.is_active():
        mpv.kill()
    subprocess.run(["mpc", "prev"], capture_output=True, timeout=3)


def cmd_seek(seconds):
    if mpv.is_ready():
        mpv._mpv_command(["seek", seconds, "absolute"])
        mpv.trigger_qs_refresh()
    else:
        subprocess.run(["mpc", "seek", str(seconds)], capture_output=True, timeout=3)


def cmd_stop():
    if mpv.is_active():
        mpv.kill()
    subprocess.run(["mpc", "stop"], capture_output=True, timeout=3)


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


def cmd_yt_search(query):
    yt_match = mpv.YT_URL_RE.search(query)
    if yt_match:
        video_id = yt_match.group(1)
        for uri in [f"yt:video:{video_id}", f"youtube:video/{video_id}"]:
            tracks_map = rpc("core.library.lookup", timeout=20, uris=[uri])
            if tracks_map and uri in tracks_map and tracks_map[uri]:
                result = [format_mopidy_track(t) for t in tracks_map[uri]]
                for r in result:
                    r["source"] = "yt"
                print(json.dumps(result))
                return
        print(json.dumps([]))
        return

    for uri_scheme in ["youtube:", "yt:"]:
        results = rpc("core.library.search", timeout=20,
                       query={"any": [query]}, uris=[uri_scheme])
        tracks = []
        if results:
            for r in results:
                for t in (r.get("tracks") or [])[:20]:
                    entry = format_mopidy_track(t)
                    entry["source"] = "yt"
                    tracks.append(entry)
        if tracks:
            print(json.dumps(tracks))
            return
    print(json.dumps([]))


def cmd_search(query):
    yt_match = mpv.YT_URL_RE.search(query)
    if yt_match:
        cmd_yt_search(query)
        return
    cmd_spotify_search(query)


def cmd_queue(limit=50):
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
    mpv.kill_pid_file(BG_ADD_PID_FILE)
    if uri.startswith("yt:") or uri.startswith("youtube:"):
        ok = mpv.play_youtube(uri)
        print(json.dumps({"ok": ok, **({"error": "mpv failed"} if not ok else {})}))
        return
    rpc("core.tracklist.clear")
    rpc("core.tracklist.add", uris=[uri])
    rpc("core.playback.play")
    print(json.dumps({"ok": True}))


def cmd_play_playlist(uri, start_index=0):
    mpv.kill()
    mpv.kill_pid_file(BG_ADD_PID_FILE)
    all_uris = get_all_uris(uri)
    if not all_uris:
        print(json.dumps({"error": "Playlist empty or not found"}))
        return
    total = len(all_uris)
    target_uri = all_uris[start_index] if start_index < total else all_uris[0]
    rpc("core.tracklist.clear")
    rpc("core.tracklist.add", uris=[target_uri])
    rpc("core.playback.play")
    print(json.dumps({"ok": True, "tracks": total, "loading": True}))
    sys.stdout.flush()
    if total > 1:
        pid = os.fork()
        if pid == 0:
            try:
                sys.stdout.close(); sys.stderr.close()
            except Exception:
                pass
            devnull = os.open(os.devnull, os.O_RDWR)
            os.dup2(devnull, 0); os.dup2(devnull, 1); os.dup2(devnull, 2)
            os.close(devnull)
            try:
                with open(BG_ADD_PID_FILE, "w") as f:
                    f.write(str(os.getpid()))
            except OSError:
                pass
            try:
                background_add_tracks(all_uris[start_index + 1:] + all_uris[:start_index])
            except Exception:
                pass
            try:
                os.remove(BG_ADD_PID_FILE)
            except FileNotFoundError:
                pass
            os._exit(0)


def cmd_queue_track(uri):
    rpc("core.tracklist.add", uris=[uri])
    print(json.dumps({"ok": True}))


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
            sys.argv[2], int(sys.argv[3]) if len(sys.argv) >= 4 else 0
        ) if len(sys.argv) >= 3 else None,
        "queue-track": lambda: cmd_queue_track(sys.argv[2]) if len(sys.argv) >= 3 else None,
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
