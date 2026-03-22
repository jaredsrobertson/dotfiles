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


def load_history():
    try:
        return json.loads(HISTORY_FILE.read_text())
    except Exception:
        return []


def save_history(entries):
    """Atomic write — write to temp file then rename to prevent corrupt reads."""
    tmp = HISTORY_FILE.with_suffix(".tmp")
    tmp.write_text(json.dumps(entries[-MAX_ENTRIES:], ensure_ascii=False))
    tmp.rename(HISTORY_FILE)


def main():
    # Initialize history file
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
    strings = []

    for line in proc.stdout:
        stripped = line.strip()

        # Detect start of a Notify method call
        if "member=Notify" in stripped and "method call" in stripped:
            in_notify = True
            strings = []
            continue

        if not in_notify:
            continue

        # Collect string arguments: app_name, app_icon, summary, body
        m = re.match(r'\s*string "(.*)"$', line.rstrip())
        if m:
            # Unescape dbus-monitor string escaping
            val = m.group(1).replace('\\"', '"').replace("\\\\", "\\")
            strings.append(val)

            if len(strings) >= 4:
                app = strings[0]
                summary = strings[2]
                body = strings[3]

                # Skip empty notifications
                if summary or body:
                    history = load_history()
                    history.append(
                        {
                            "app": app,
                            "summary": summary,
                            "body": body,
                            "time": int(time.time()),
                        }
                    )
                    save_history(history)

                in_notify = False
                strings = []

        elif stripped.startswith("array [") or stripped.startswith("array of"):
            # Past the string arguments (now in actions/hints), stop collecting
            in_notify = False
            strings = []


if __name__ == "__main__":
    main()
