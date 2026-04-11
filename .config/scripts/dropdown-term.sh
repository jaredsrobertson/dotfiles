#!/usr/bin/env bash
# =============================================================================
# dropdown-term.sh — Toggle a dropdown terminal scratchpad
#
# If dropdown terminal exists, toggle special workspace visibility.
# If not, spawn one and move to special workspace.
# =============================================================================

TITLE="dropdown-term"

if hyprctl clients -j | python3 -c "
import json, sys
clients = json.loads(sys.stdin.read())
sys.exit(0 if any(c.get('title') == '$TITLE' for c in clients) else 1)
" 2>/dev/null; then
    hyprctl dispatch togglespecialworkspace dropdown
else
    kitty --title "$TITLE" &
    sleep 0.3
    hyprctl dispatch movetoworkspacesilent special:dropdown
    hyprctl dispatch togglespecialworkspace dropdown
fi
