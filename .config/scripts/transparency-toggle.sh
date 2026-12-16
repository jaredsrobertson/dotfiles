#!/usr/bin/env bash
# =============================================================================
# transparency-toggle.sh — Cycle window transparency modes
#
# Usage:
#   transparency-toggle.sh global    # Cycle all windows: solid → blur → glass → solid
#   transparency-toggle.sh window    # Cycle focused window: solid → blur → glass → solid
#   transparency-toggle.sh global|window solid|blur|glass   # set a mode directly
#
# Global presets live in ~/.config/hypr/transparency.lua, which also applies
# the persisted mode on every config load — so reloads keep the mode and no
# re-apply step exists any more.
#
# Global mode persists across reboots via ~/.local/state/quickshell/
# Per-window overrides are session-scoped (/tmp, cleared on reboot)
#
# `hyprctl keyword` does not exist under the Lua config manager; runtime
# changes go through `hyprctl eval '<lua>'` (250 ms budget) and
# `hyprctl dispatch 'hl.dsp...'`.
# =============================================================================

STATE_DIR="$HOME/.local/state/quickshell"
GLOBAL_STATE="$STATE_DIR/transparency-mode"
WINDOW_STATES="/tmp/hypr-transparency-windows"

mkdir -p "$STATE_DIR"

# Optional 2nd arg: set this mode instead of cycling.
WANT="${2:-}"
case "$WANT" in
    ""|solid|blur|glass) ;;
    *) echo "unknown mode '$WANT' (solid|blur|glass)" >&2; exit 2 ;;
esac

next_mode() {
    [[ -n "$WANT" ]] && { echo "$WANT"; return; }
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
    # State file is already written, so the reload fallback lands on the
    # same mode if eval can't reach the module.
    local out
    out=$(hyprctl eval "require(\"transparency\").apply(\"$1\")" 2>&1)
    if [[ $? -ne 0 || "$out" == *[Ee]rror* ]]; then
        hyprctl reload >/dev/null
    fi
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
        echo "$NEXT" > "$GLOBAL_STATE"
        apply_global "$NEXT"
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
    *)
        echo "Usage: transparency-toggle.sh {global|window} [solid|blur|glass]" >&2
        exit 1
        ;;
esac
