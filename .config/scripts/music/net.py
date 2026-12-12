"""Keep-alive HTTPS client for JSON APIs.

The daemon lives for the whole session, so connections to api.spotify.com and
friends are pooled and reused: one TLS handshake instead of one per request.
"""

import http.client
import json
import queue
import threading
import urllib.parse

USER_AGENT = "quickshell-music/1.0 (github.com/jaredsrobertson/dotfiles)"
POOL_SIZE = 3

_pools = {}
_pools_lock = threading.Lock()


def _pool(host):
    with _pools_lock:
        return _pools.setdefault(host, queue.LifoQueue())


def request(method, url, headers=None, body=None, form=None, timeout=10):
    """Send a request. Returns (status, data). status 0 = network error.

    data is the parsed JSON body ({} when empty), or {"text": ...} for non-JSON.
    """
    u = urllib.parse.urlsplit(url)
    path = (u.path or "/") + (f"?{u.query}" if u.query else "")
    hdrs = {"Accept": "application/json", "User-Agent": USER_AGENT}
    hdrs.update(headers or {})
    data = None
    if form is not None:
        data = urllib.parse.urlencode(form).encode()
        hdrs["Content-Type"] = "application/x-www-form-urlencoded"
    elif body is not None:
        data = json.dumps(body).encode()
        hdrs["Content-Type"] = "application/json"
    elif method in ("PUT", "POST"):
        data = b""

    pool = _pool(u.netloc)
    for attempt in (0, 1):
        try:
            conn, reused = pool.get_nowait(), True
        except queue.Empty:
            conn, reused = http.client.HTTPSConnection(u.netloc, timeout=timeout), False
        try:
            if conn.sock:
                conn.sock.settimeout(timeout)
            conn.request(method, path, body=data, headers=hdrs)
            resp = conn.getresponse()
            raw = resp.read()
        except (OSError, http.client.HTTPException) as e:
            conn.close()
            if reused and attempt == 0:
                continue        # the server closed an idle pooled socket: retry fresh
            return 0, {"error": {"message": str(e)}}
        if resp.getheader("Connection", "").lower() == "close" or pool.qsize() >= POOL_SIZE:
            conn.close()
        else:
            pool.put(conn)
        if not raw:
            return resp.status, {}
        try:
            return resp.status, json.loads(raw)
        except ValueError:
            return resp.status, {"text": raw.decode(errors="replace")}
    return 0, {"error": {"message": "connection failed"}}
