"""Mopidy JSON-RPC client."""

import json

# urllib.request is imported inside rpc(): ~20 ms, and many helper commands
# (MPRIS / mpv transport) never call Mopidy.

MOPIDY_URL = "http://127.0.0.1:6680/mopidy/rpc"
_req_id = 0


def rpc(method, timeout=10, **params):
    """JSON-RPC to Mopidy.
    timeout=3  for non-critical (art lookups).
    timeout=10 for normal operations (default).
    timeout=20-30 for slow operations (YouTube lookups)."""
    import urllib.request

    global _req_id
    _req_id += 1
    payload = {"jsonrpc": "2.0", "id": _req_id, "method": method}
    if params:
        payload["params"] = params
    req = urllib.request.Request(
        MOPIDY_URL,
        data=json.dumps(payload).encode(),
        headers={"Content-Type": "application/json"},
    )
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            data = json.loads(resp.read())
            return data.get("result") if "error" not in data else None
    except Exception:
        return None
