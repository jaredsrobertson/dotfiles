#!/usr/bin/env bash
# Session-start lock for autologin setups: hyprlock is the login screen.
# First entry in autostart.lua. No-op unless setup-autologin.sh enabled it.
#
# Fail closed: if hyprlock dies during startup (twice), end the session so the
# SDDM greeter takes over — never leave an autologged-in desktop unlocked.
[[ -f "$HOME/.config/hypr/.lock-on-login" ]] || exit 0

for attempt in 1 2; do
    start=$SECONDS
    systemd-cat -t hyprlock hyprlock && exit 0        # unlocked normally
    (( SECONDS - start >= 3 )) && exit 0              # ran, then was replaced/killed later
    sleep 0.5
done

logger -t login-lock "hyprlock failed at session start — ending session"
uwsm check is-active >/dev/null 2>&1 && exec uwsm stop
hyprctl dispatch 'hl.dsp.exit()'
