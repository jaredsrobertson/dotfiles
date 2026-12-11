#!/usr/bin/env python3
"""Link the music player to your own Spotify developer app.

  spotify-connect.py login     browser approval; needed once, then again
                               whenever Spotify expires the login (~6 months)
  spotify-connect.py status    is it linked, is the client reachable

Setup, once per Spotify account: developer.spotify.com/dashboard -> Create app,
redirect URI http://127.0.0.1:8898/callback, Web API. Only the Client ID is
used (PKCE flow, no client secret). Tokens are stored outside the dotfiles tree.
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from mopidy import spotify


def main():
    cmd = sys.argv[1] if len(sys.argv) > 1 else ""
    try:
        if cmd == "login":
            client_id = spotify.load_auth().get("client_id") \
                or input("Client ID from your Spotify app: ").strip()
            if not client_id:
                raise SystemExit("no client ID")
            print("logged in. granted scopes:", spotify.login(client_id))
        elif cmd == "status":
            print("linked:   ", spotify.linked())
            print("client:   ", spotify.app_state() or "not running / nothing loaded")
            if spotify.linked():
                print("device id:", "found" if spotify._local_device() else "none (app closed)")
        else:
            raise SystemExit(__doc__)
    except spotify.SpotifyError as e:
        raise SystemExit(str(e))


if __name__ == "__main__":
    main()
