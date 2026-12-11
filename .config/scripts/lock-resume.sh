#!/usr/bin/env bash
# hypridle after_sleep_cmd: display on, then replace the locker.
#
# On NVIDIA, a hyprlock that was running across suspend still takes input but
# never repaints (hyprlock #1030) — it looks frozen. A fresh instance renders
# fine. If the session is not locked, this only turns the display on.
"$HOME/.config/scripts/dpms.sh" on

pgrep -x hyprlock >/dev/null || exit 0

pkill -x hyprlock
for _ in {1..20}; do pgrep -x hyprlock >/dev/null || break; sleep 0.05; done
exec setsid -f systemd-cat -t hyprlock hyprlock
