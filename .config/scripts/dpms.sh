#!/usr/bin/env bash
# DPMS wrapper so hypridle.conf never has to embed Lua braces in a hyprlang value.
# NOTE: hl.dsp.dpms takes a TABLE. Passing a bare string means "toggle".
#
#   on | off   plain DPMS
#   cycle      off -> on, then nudge hyprlock. Used after resume: on NVIDIA the
#              locker keeps accepting input but stops repainting if the panel
#              was already "on" when the system suspended (lid close, manual
#              suspend). A real off->on transition makes the compositor issue
#              fresh frames; SIGUSR2 makes hyprlock refresh its widgets.
dpms() { hyprctl dispatch "hl.dsp.dpms({ action = \"$1\" })" >/dev/null; }

case "${1:-on}" in
    on|off) dpms "$1" ;;
    cycle)
        dpms off
        sleep 0.5
        dpms on
        sleep 0.2
        pkill -USR2 -x hyprlock 2>/dev/null || true
        ;;
    *) echo "usage: dpms.sh {on|off|cycle}" >&2; exit 1 ;;
esac
