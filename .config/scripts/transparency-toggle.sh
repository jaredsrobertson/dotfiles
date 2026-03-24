#!/usr/bin/env bash
# =============================================================================
# transparency-toggle.sh — Cycle window transparency modes
#
# Usage:
#   transparency-toggle.sh global    # Cycle all windows: solid → blur → glass → solid
#   transparency-toggle.sh window    # Cycle focused window: solid → blur → glass → solid
#   transparency-toggle.sh apply     # Re-apply current global mode (used after hyprctl reload)
#
# Global mode persists across reboots via ~/.local/state/quickshell/
# Per-window overrides are session-scoped (/tmp, cleared on reboot)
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
            hyprctl keyword decoration:active_opacity 1.0
            hyprctl keyword decoration:inactive_opacity 1.0
            hyprctl keyword decoration:blur:enabled false
            ;;
        blur)
            hyprctl keyword decoration:active_opacity 0.97
            hyprctl keyword decoration:inactive_opacity 0.90
            hyprctl keyword decoration:blur:enabled true
            hyprctl keyword decoration:blur:xray true
            hyprctl keyword decoration:blur:passes 2
            ;;
        glass)
            hyprctl keyword decoration:active_opacity 0.95
            hyprctl keyword decoration:inactive_opacity 0.85
            hyprctl keyword decoration:blur:enabled false
            hyprctl keyword decoration:blur:xray false
            hyprctl keyword decoration:blur:passes 1
            ;;
    esac
}

apply_window() {
    local mode="$1"
    case "$mode" in
        solid)
            hyprctl dispatch setprop active opaque 1
            ;;
        blur)
            hyprctl dispatch setprop active opaque 0
            hyprctl dispatch setprop active opacity 0.90 override 0.80 override 1.0 override
            ;;
        glass)
            hyprctl dispatch setprop active opaque 0
            hyprctl dispatch setprop active opacity 0.94 override 0.86 override 1.0 override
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
        # Used after hyprctl reload or on boot to restore transparency settings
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
