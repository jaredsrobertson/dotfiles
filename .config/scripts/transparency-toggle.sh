#!/usr/bin/env bash
# =============================================================================
# transparency-toggle.sh — Cycle window transparency modes
#
# Usage:
#   transparency-toggle.sh global    # Cycle all windows: solid → blur → glass → solid
#   transparency-toggle.sh window    # Cycle focused window: solid → blur → glass → solid
#   transparency-toggle.sh apply     # Re-apply current global mode (used after reload)
#
# Global mode persists across reboots via ~/.local/state/quickshell/
# Per-window overrides are session-scoped (/tmp, cleared on reboot)
#
# LUA MIGRATION NOTE
# ------------------
# `hyprctl keyword` DOES NOT EXIST under the Lua config manager — the command
# is not registered at all, so every call silently did nothing. The replacement
# is `hyprctl eval '<lua>'`, which runs against the live config state.
#
# Each mode is now ONE eval call instead of up to five keyword calls: hl.config
# takes the whole nested table at once. Note eval has a 250 ms execution budget,
# which these trivially fit inside.
#
# `hyprctl dispatch` is now a wrapper for hl.dispatch(...), so setprop becomes
# hl.dsp.window.set_prop({ prop = ..., value = ... }). Omitting the `window`
# field targets the active window, matching the old `setprop active ...`.
# =============================================================================

STATE_DIR="$HOME/.local/state/quickshell"
GLOBAL_STATE="$STATE_DIR/transparency-mode"
WINDOW_STATES="/tmp/hypr-transparency-windows"

mkdir -p "$STATE_DIR"

next_mode() {
    local current="$1"
    case "$current" in
        solid) echo "blur" ;;
        blur)  echo "glass" ;;
        glass) echo "solid" ;;
        *)     echo "blur" ;;
    esac
}

notify_mode() {
    local mode="$1" scope="$2"
    local icon label
    case "$mode" in
        solid) icon="󰈈"; label="Solid" ;;
        blur)  icon="󰂵"; label="Blur" ;;
        glass) icon="󰌵"; label="Glass" ;;
    esac
    notify-send --app-name="Transparency" --urgency=low -t 1500 \
        "$icon $scope: $label"
}

apply_global() {
    local mode="$1"
    case "$mode" in
        solid)
            hyprctl eval 'hl.config({ decoration = {
                active_opacity = 1.0,
                inactive_opacity = 1.0,
                blur = { enabled = false },
            } })' >/dev/null
            ;;
        blur)
            hyprctl eval 'hl.config({ decoration = {
                active_opacity = 0.97,
                inactive_opacity = 0.90,
                blur = { enabled = true, xray = true, passes = 2 },
            } })' >/dev/null
            ;;
        glass)
            hyprctl eval 'hl.config({ decoration = {
                active_opacity = 0.95,
                inactive_opacity = 0.85,
                blur = { enabled = false, xray = false, passes = 1 },
            } })' >/dev/null
            ;;
    esac
}

apply_window() {
    local mode="$1"
    case "$mode" in
        solid)
            hyprctl dispatch 'hl.dsp.window.set_prop({ prop = "opaque", value = "1" })' >/dev/null
            ;;
        blur)
            hyprctl dispatch 'hl.dsp.window.set_prop({ prop = "opaque", value = "0" })' >/dev/null
            hyprctl dispatch 'hl.dsp.window.set_prop({ prop = "opacity", value = "0.90 override 0.80 override 1.0 override" })' >/dev/null
            ;;
        glass)
            hyprctl dispatch 'hl.dsp.window.set_prop({ prop = "opaque", value = "0" })' >/dev/null
            hyprctl dispatch 'hl.dsp.window.set_prop({ prop = "opacity", value = "0.94 override 0.86 override 1.0 override" })' >/dev/null
            ;;
    esac
}

case "${1:-global}" in
    global)
        CURRENT=$(cat "$GLOBAL_STATE" 2>/dev/null || echo "solid")
        NEXT=$(next_mode "$CURRENT")
        apply_global "$NEXT"
        echo "$NEXT" > "$GLOBAL_STATE"
        # Clear per-window state file
        rm -f "$WINDOW_STATES"
        notify_mode "$NEXT" "Global"
        ;;
    window)
        ADDR=$(hyprctl activewindow -j | jq -r '.address' 2>/dev/null)
        if [[ -z "$ADDR" || "$ADDR" == "null" ]]; then
            exit 0
        fi

        # Read this window's current override mode
        CURRENT="solid"
        if [[ -f "$WINDOW_STATES" ]]; then
            CURRENT=$(command grep "^${ADDR}=" "$WINDOW_STATES" 2>/dev/null | cut -d= -f2)
            [[ -z "$CURRENT" ]] && CURRENT="solid"
        fi

        NEXT=$(next_mode "$CURRENT")
        apply_window "$NEXT"

        # Update state file
        touch "$WINDOW_STATES"
        command grep -v "^${ADDR}=" "$WINDOW_STATES" > "${WINDOW_STATES}.tmp" 2>/dev/null || true
        echo "${ADDR}=${NEXT}" >> "${WINDOW_STATES}.tmp"
        mv "${WINDOW_STATES}.tmp" "$WINDOW_STATES"

        CLASS=$(hyprctl activewindow -j | jq -r '.class' 2>/dev/null | head -c 20)
        notify_mode "$NEXT" "$CLASS"
        ;;
    apply)
        # Silent re-apply of current global mode (no notification, no mode change)
        # Used after a config reload or on boot to restore transparency settings
        CURRENT=$(cat "$GLOBAL_STATE" 2>/dev/null || echo "solid")
        if [[ "$CURRENT" != "solid" ]]; then
            apply_global "$CURRENT"
        fi
        ;;
    *)
        echo "Usage: transparency-toggle.sh {global|window|apply}" >&2
        exit 1
        ;;
esac
