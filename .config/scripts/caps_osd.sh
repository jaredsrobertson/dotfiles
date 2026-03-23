#!/usr/bin/env bash
# Debounce — bindl fires twice (press + release), only first gets through
LOCK="/tmp/caps-osd-lock"
[ -f "$LOCK" ] && exit 0
touch "$LOCK"
quickshell ipc call shell toggleOsdCapsLock
(sleep 0.3 && rm -f "$LOCK") &
