#!/usr/bin/env bash
# =============================================================================
# ai-panel.sh — Toggle the AI browser on its special workspace
#
# LUA MIGRATION FIX
# -----------------
# `hyprctl dispatch togglespecialworkspace ai` is dead. Under the Lua config
# manager hyprctl dispatch evaluates `return hl.dispatch(<your text>)`, and
# `togglespecialworkspace ai` is not valid Lua — it fails to load every time.
# The dispatcher is now hl.dsp.workspace.toggle_special("ai").
#
# Also swapped the two inline python3 interpreters for jq. Python startup is
# ~40-60ms each and this ran two of them per keypress; jq is ~5ms. That is
# real, felt latency on a toggle keybind.
# =============================================================================

CLASS="ai-browser"
WS="ai"

toggle() {
    hyprctl dispatch 'hl.dsp.workspace.toggle_special("'"$WS"'")' >/dev/null
}

exists() {
    hyprctl clients -j | jq -e --arg c "$CLASS" 'any(.[]; .class == $c)' >/dev/null 2>&1
}

# Already running — just toggle visibility
if exists; then
    toggle
    exit 0
fi

# Launch — reuses running Zen instance
# Own systemd unit under uwsm (DOTFILES_UWSM is set by hypr/session.lua).
# shellcheck disable=SC2086
${DOTFILES_UWSM:+uwsm app --} env MOZ_APP_REMOTINGNAME=ai-browser zen-browser -P "AI" "https://claude.ai" &>/dev/null &

# Wait for the window to map, then reveal it. The window rule places it on
# special:ai silently, so this toggle is what actually shows it.
for _ in $(seq 1 30); do
    sleep 0.2
    if exists; then
        toggle
        exit 0
    fi
done

exit 1
