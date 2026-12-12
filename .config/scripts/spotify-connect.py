#!/usr/bin/env python3
"""Link the music panel to Spotify. Per machine; secrets stay outside the dotfiles.

  spotify-connect.py login    Own developer app (playback, queue, devices, likes).
                              Browser approval; again whenever Spotify expires
                              the login (~6 months).
  spotify-connect.py reader   Mopidy's app (library reads: playlists, Liked
                              Songs, search). Imports client_id/secret from
                              ~/.config/mopidy/credentials.conf if present,
                              else asks; get them at mopidy.com/ext/spotify.
  spotify-connect.py status   What is linked and reachable.

Own app setup, once per Spotify account: developer.spotify.com/dashboard ->
Create app, redirect URI http://127.0.0.1:8898/callback, Web API. Only the
Client ID is used (PKCE flow, no client secret).
"""

import base64
import hashlib
import http.server
import os
import secrets
import subprocess
import sys
import time
import urllib.parse

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from music import net, spotify  # noqa: E402

REDIRECT = "http://127.0.0.1:8898/callback"
SCOPES = ("user-read-playback-state user-modify-playback-state user-read-currently-playing "
          "user-library-read user-library-modify")


def login(client_id):
    verifier = secrets.token_urlsafe(64)
    challenge = base64.urlsafe_b64encode(
        hashlib.sha256(verifier.encode()).digest()).rstrip(b"=").decode()
    state = secrets.token_urlsafe(16)
    result = {}

    class Handler(http.server.BaseHTTPRequestHandler):
        def do_GET(self):
            parts = urllib.parse.urlsplit(self.path)
            if parts.path != "/callback":      # favicon etc.
                self.send_response(404)
                self.end_headers()
                return
            q = urllib.parse.parse_qs(parts.query)
            ok = q.get("state", [""])[0] == state and "code" in q
            if ok:
                result["code"] = q["code"][0]
            else:
                result["error"] = q.get("error", ["state mismatch"])[0]
            self.send_response(200)
            self.send_header("Content-Type", "text/plain")
            self.end_headers()
            self.wfile.write(b"Done. You can close this tab." if ok else b"Login failed.")

        def log_message(self, *args):
            pass

    server = http.server.HTTPServer(("127.0.0.1", 8898), Handler)
    url = f"{spotify.ACCOUNTS}/authorize?" + urllib.parse.urlencode({
        "client_id": client_id, "response_type": "code", "redirect_uri": REDIRECT,
        "scope": SCOPES, "state": state,
        "code_challenge_method": "S256", "code_challenge": challenge,
    })
    print("Opening browser. If it does not open, visit:\n" + url)
    subprocess.Popen(["xdg-open", url], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    server.timeout = 5
    deadline = time.time() + 300
    while not result and time.time() < deadline:
        server.handle_request()
    server.server_close()
    if "code" not in result:
        raise SystemExit(f"login failed: {result.get('error', 'timed out')}")

    status, tok = net.request("POST", f"{spotify.ACCOUNTS}/api/token", form={
        "grant_type": "authorization_code", "code": result["code"],
        "redirect_uri": REDIRECT, "client_id": client_id, "code_verifier": verifier,
    })
    if status != 200 or "access_token" not in tok:
        raise SystemExit(f"token exchange failed: HTTP {status} {tok.get('error')} "
                         f"{tok.get('error_description', '')}")
    spotify.store_player_tokens(tok, client_id)
    return tok.get("scope", "")


def reader():
    cid, secret = spotify.reader_credentials()
    if cid:
        print(f"Found Mopidy credentials ({spotify.MOPIDY_CREDENTIALS} or auth.json).")
    else:
        print("Authenticate at https://mopidy.com/ext/spotify/ and paste the values.")
        cid = input("client_id: ").strip()
        secret = input("client_secret: ").strip()
    if not cid or not secret:
        raise SystemExit("no credentials")
    spotify.update_auth(reader={"client_id": cid, "client_secret": secret})
    spotify._reader_token.invalidate()
    me = spotify._check(*spotify.reader_api("GET", "me"), "Spotify profile")
    spotify.update_auth(user_id=me["id"])
    print(f"reader OK ({me.get('display_name') or me['id']}). "
          f"~/.config/mopidy can be deleted.")


def status():
    auth = spotify.load_auth()
    print("player linked: ", spotify.player_linked())
    print("reader creds:  ", "yes" if spotify.reader_credentials()[0] else "no",
          "(auth.json)" if auth.get("reader") else "")
    print("local client:  ", (spotify.mpris_status() or {}).get("state")
          or "not running / nothing loaded")
    if spotify.player_linked():
        for d in spotify.devices():
            print(f"  device: {d['name']} ({d['type']})"
                  f"{' [this computer]' if d['local'] else ''}{' [active]' if d['active'] else ''}")


def main():
    cmd = sys.argv[1] if len(sys.argv) > 1 else ""
    try:
        if cmd == "login":
            client_id = spotify.load_auth().get("client_id") \
                or input("Client ID from your Spotify app: ").strip()
            if not client_id:
                raise SystemExit("no client ID")
            print("logged in. granted scopes:", login(client_id))
        elif cmd == "reader":
            reader()
        elif cmd == "status":
            status()
        else:
            raise SystemExit(__doc__)
    except spotify.SpotifyError as e:
        raise SystemExit(str(e))


if __name__ == "__main__":
    main()
