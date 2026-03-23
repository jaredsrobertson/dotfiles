#!/usr/bin/env python3
"""
notification-logger.py — Capture DBus notifications and maintain JSON history.

Monitors org.freedesktop.Notifications.Notify method calls via dbus-monitor,
writes a rolling JSON history file read by QuickShell's notification panel.

Started by Hyprland autostart. Runs as a long-lived daemon.
"""
import json
import os
import re
import subprocess
import sys
import time
from pathlib import Path

HISTORY_FILE = Path("/tmp/notification-history.json")
MAX_ENTRIES = 25

# Regex for a complete single-line string: string "..."
RE_FULL_STRING = re.compile(r'^\s*string "(.*)"$')
# Regex for the start of a multiline string: string "... (no closing quote)
RE_STRING_START = re.compile(r'^\s*string "(.*)')
# Non-string argument types that signal we've passed the string args
STOP_MARKERS = ("array [", "array of", "int32", "uint32", "byte", "dict entry")


def load_history():
    try:
        return json.loads(HISTORY_FILE.read_text())
    except Exception:
        return []


def save_history(entries):
    """Atomic write — temp file then rename to prevent corrupt reads."""
    tmp = HISTORY_FILE.with_suffix(".tmp")
    tmp.write_text(json.dumps(entries[-MAX_ENTRIES:], ensure_ascii=False))
    tmp.rename(HISTORY_FILE)


def unescape(val: str) -> str:
    """Unescape dbus-monitor string escaping."""
    return val.replace('\\"', '"').replace("\\\\", "\\")


def main():
    if not HISTORY_FILE.exists():
        HISTORY_FILE.write_text("[]")

    proc = subprocess.Popen(
        [
            "dbus-monitor",
            "--session",
            "interface='org.freedesktop.Notifications',member='Notify',type='method_call'",
        ],
        stdout=subprocess.PIPE,
        text=True,
        bufsize=1,
    )

    in_notify = False
    strings: list[str] = []

    # State for accumulating multiline strings
    in_multiline = False
    multiline_buf: list[str] = []

    for line in proc.stdout:
        raw = line.rstrip("\n")
        stripped = raw.strip()

        # Detect start of a Notify method call
        if "member=Notify" in stripped and "method call" in stripped:
            in_notify = True
            strings = []
            in_multiline = False
            multiline_buf = []
            continue

        if not in_notify:
            continue

        # If we're accumulating a multiline string, check for closing quote
        if in_multiline:
            if raw.endswith('"') and not raw.endswith('\\"'):
                # Closing line — strip trailing quote and finalize
                multiline_buf.append(raw[:-1])
                strings.append(unescape("\n".join(multiline_buf)))
                in_multiline = False
                multiline_buf = []
            else:
                # Middle line — accumulate
                multiline_buf.append(raw)

            # Check if we have enough strings after completing this one
            if not in_multiline and len(strings) >= 4:
                _flush_notification(strings)
                in_notify = False
                strings = []
            continue

        # Check for stop markers (past the string args into actions/hints)
        if any(stripped.startswith(m) for m in STOP_MARKERS):
            in_notify = False
            strings = []
            continue

        # Try complete single-line string
        m = RE_FULL_STRING.match(raw)
        if m:
            strings.append(unescape(m.group(1)))
            if len(strings) >= 4:
                _flush_notification(strings)
                in_notify = False
                strings = []
            continue

        # Try start of multiline string
        m = RE_STRING_START.match(raw)
        if m:
            in_multiline = True
            multiline_buf = [m.group(1)]
            continue


def _flush_notification(strings: list[str]):
    """Write a notification entry from the first 4 collected string args."""
    app = strings[0]
    # strings[1] is app_icon, skip
    summary = strings[2]
    body = strings[3]

    if not summary and not body:
        return

    history = load_history()
    history.append({
        "app": app,
        "summary": summary,
        "body": body,
        "time": int(time.time()),
    })
    save_history(history)


if __name__ == "__main__":
    main()
