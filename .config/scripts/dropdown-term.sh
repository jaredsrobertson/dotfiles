#!/usr/bin/env bash
# =============================================================================
# dropdown-term.sh — Toggle a dropdown terminal scratchpad
#
# LUA MIGRATION FIX
# -----------------
#   togglespecialworkspace dropdown        -> hl.dsp.workspace.toggle_special("dropdown")
#   movetoworkspacesilent special:dropdown -> hl.dsp.window.move({ workspace = ..., follow = false })
#
# Placement is done by the window rule (workspace = "special:dropdown silent"),
# not by moving the active window after launch: that move hit whatever was
# focused, e.g. the AI browser, which then lived on special:dropdown.
#
# Also replaced python3 with jq, and replaced the blind `sleep 0.3` with a
# poll — on a cold start 300ms was sometimes not enough (the move landed on
# the wrong window), and when kitty was warm it was 300ms of dead air.
# =============================================================================

TITLE="dropdown-term"
WS="dropdown"

toggle() {
    hyprctl dispatch 'hl.dsp.workspace.toggle_special("'"$WS"'")' >/dev/null
}

exists() {
    hyprctl clients -j | jq -e --arg t "$TITLE" 'any(.[]; .title == $t)' >/dev/null 2>&1
}

if exists; then
    toggle
    exit 0
fi

kitty --title "$TITLE" &

# The window rule places it on special:dropdown silently; reveal once mapped.
for _ in $(seq 1 25); do
    sleep 0.1
    if exists; then
        toggle
        exit 0
    fi
done

exit 1
