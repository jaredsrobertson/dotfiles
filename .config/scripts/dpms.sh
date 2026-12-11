#!/usr/bin/env bash
# DPMS wrapper so hypridle.conf never has to embed Lua braces in a hyprlang value.
# NOTE: hl.dsp.dpms takes a TABLE. Passing a bare string means "toggle".
case "${1:-on}" in
    on|off) hyprctl dispatch "hl.dsp.dpms({ action = \"$1\" })" >/dev/null ;;
    *)      echo "usage: dpms.sh {on|off}" >&2; exit 1 ;;
esac
