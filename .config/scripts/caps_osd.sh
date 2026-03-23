#!/usr/bin/env bash
# Debounce — bindl fires twice (press + release), only first gets through
# Uses PID-based lockfile to prevent permanent lockout if script is killed
LOCK="/tmp/caps-osd-lock"

if [ -f "$LOCK" ]; then
    LOCK_PID=$(cat "$LOCK" 2>/dev/null)
    # If the PID that created the lock is still alive, skip
    [ -n "$LOCK_PID" ] && kill -0 "$LOCK_PID" 2>/dev/null && exit 0
    # Stale lock — previous process died, clean up and continue
    rm -f "$LOCK"
fi

echo $$ > "$LOCK"
trap 'rm -f "$LOCK"' EXIT

quickshell ipc call shell toggleOsdCapsLock
sleep 0.3
