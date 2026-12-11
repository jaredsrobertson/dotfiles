#!/usr/bin/env bash
# hypridle after_sleep_cmd: replace the locker, with the panel dark meanwhile.
#
# On NVIDIA, a hyprlock that was running across suspend still takes input but
# never repaints (hyprlock #1030) — it looks frozen. A fresh instance renders
# fine. Between the old locker dying and the new one drawing, Hyprland shows
# its red "lockscreen died" screen; it cannot be configured away, so the panel
# is kept off for that moment. If the session is not locked, this only turns
# the display on.
DPMS="$HOME/.config/scripts/dpms.sh"
SETTLE=0.6      # seconds for the new hyprlock to draw its first frame

pgrep -x hyprlock >/dev/null || { "$DPMS" on; exit 0; }

trap '"$DPMS" on' EXIT          # whatever happens, never leave the panel off
"$DPMS" off
pkill -x hyprlock
for _ in {1..20}; do pgrep -x hyprlock >/dev/null || break; sleep 0.05; done
setsid -f systemd-cat -t hyprlock hyprlock
sleep "$SETTLE"
