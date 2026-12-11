#!/usr/bin/env bash
# Wrapper so hypridle.conf never has to embed Lua braces in a hyprlang value.
# NOTE: hl.dsp.dpms takes a TABLE. Passing a bare string means "toggle".
case "${1:-on}" in
    on)  hyprctl dispatch 'hl.dsp.dpms({ action = "on" })'  >/dev/null ;;
    off) hyprctl dispatch 'hl.dsp.dpms({ action = "off" })' >/dev/null ;;
    *)   echo "usage: dpms.sh {on|off}" >&2; exit 1 ;;
esac
