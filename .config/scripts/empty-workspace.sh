#!/usr/bin/env bash
# =============================================================================
# empty-workspace.sh — Switch to the first empty workspace (1-10), gaps first
#
# LUA MIGRATION FIX
#   hyprctl dispatch workspace N  ->  hl.dsp.focus({ workspace = N })
#
# The whole find-first-gap step is now one jq expression instead of a python3
# interpreter spawn.
# =============================================================================

WS=$(hyprctl workspaces -j | jq -r '
    [.[] | select(.id >= 1 and .id <= 10) | .id] as $used
    | first(range(1; 11) | select(. as $i | $used | index($i) | not))
    // empty
')

[ -n "$WS" ] && hyprctl dispatch 'hl.dsp.focus({ workspace = '"$WS"' })' >/dev/null
exit 0
