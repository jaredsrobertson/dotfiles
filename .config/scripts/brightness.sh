#!/usr/bin/env bash
# =============================================================================
# brightness.sh — Hardware-agnostic brightness control
#
# Backends, auto-detected in priority order:
#   1. brightnessctl  — if any /sys/class/backlight/* device exists (laptops,
#                       and desktops with a DDC-exposing panel that the kernel
#                       backlight driver picked up)
#   2. ddcutil        — DDC/CI over i2c for external desktop monitors
#   3. no-op          — headless / no controllable backlight
#
# Subcommands:
#   has               exit 0 if a backend is available, 1 otherwise
#                     (drives SystemState.hasBacklight)
#   get               print current brightness 0-100
#   set <pct>         set absolute brightness 0-100
#   up   [step]       increase by step% (default 5), print new brightness 0-100
#   down [step]       decrease by step% (default 5), print new brightness 0-100
#                     and write it to $XDG_RUNTIME_DIR/quickshell-osd-brightness
#                     (the QuickShell OSD); nothing with no backend
#   dim               save current, drop to 10% (idle warning)
#   restore           restore the value saved by `dim`
#
# Why dim/restore are explicit: brightnessctl has -s/-r (save/restore) built in,
# but ddcutil does not. To keep one interface across both backends we manage the
# saved value ourselves in a state file. brightnessctl path still uses its own
# -s/-r so behaviour is unchanged on the laptop.
#
# ddcutil note: i2c writes are slow (100s of ms). Callers must NOT stream `set`
# on every slider pixel — commit on release only. BrightnessControl.qml does this.
# =============================================================================
set -euo pipefail

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/quickshell"
DIM_SAVE="$STATE_DIR/brightness-dim-save"

# ddcutil tuning: VCP feature 0x10 = luminance on virtually all monitors.
DDC_VCP="10"

# --- Backend detection --------------------------------------------------------
# Returns: "brightnessctl" | "ddcutil" | "none"
# The ddcutil probe (`ddcutil detect`) scans i2c and is slow, and this script
# runs per keypress / slider commit, so its answer is cached for the session
# in $XDG_RUNTIME_DIR (cleared at logout/reboot). After plugging in a DDC
# monitor mid-session: rm "$XDG_RUNTIME_DIR/brightness-backend"
BACKEND_CACHE="${XDG_RUNTIME_DIR:-/tmp}/brightness-backend"
OSD_FILE="${XDG_RUNTIME_DIR:-/tmp}/quickshell-osd-brightness"

detect_backend() {
    if compgen -G "/sys/class/backlight/*" > /dev/null 2>&1 \
       && command -v brightnessctl > /dev/null 2>&1; then
        echo "brightnessctl"; return
    fi
    if [[ -s "$BACKEND_CACHE" ]]; then
        cat "$BACKEND_CACHE"; return
    fi
    local found="none"
    if command -v ddcutil > /dev/null 2>&1 \
       && ddcutil --brief detect 2>/dev/null | grep -q "I2C bus"; then
        found="ddcutil"
    fi
    echo "$found" > "$BACKEND_CACHE" 2>/dev/null || true
    echo "$found"
}

BACKEND="$(detect_backend)"

# --- Backlight device (brightnessctl) -------------------------------------------
# Hybrid laptops expose two: the GPU driving the panel (intel_backlight /
# amdgpu_bl*) and a dead one from the other GPU (nvidia_0). brightnessctl's
# default pick is whichever it lists first, so prefer the iGPU's when present.
# One device (Discrete mode, desktops) -> no -d, brightnessctl's default.
BL=()
if [[ "$BACKEND" == "brightnessctl" ]]; then
    for _bl in /sys/class/backlight/intel_backlight /sys/class/backlight/amdgpu_bl*; do
        [[ -e "$_bl" ]] && { BL=(-d "${_bl##*/}"); break; }
    done
fi

# --- get ----------------------------------------------------------------------
get_pct() {
    case "$BACKEND" in
        brightnessctl)
            # -m machine-readable: name,class,current,percent,max
            brightnessctl "${BL[@]}" -m 2>/dev/null | awk -F, '{print $4}' | tr -d '%'
            ;;
        ddcutil)
            # "VCP 10 C <cur> <max>"
            ddcutil getvcp "$DDC_VCP" --brief 2>/dev/null | awk '{printf "%d", ($4>0)?($4*100/$5):0}'
            ;;
        none) echo 0 ;;
    esac
}

set_pct() {
    local pct="$1"
    (( pct < 1 )) && pct=1
    (( pct > 100 )) && pct=100
    case "$BACKEND" in
        brightnessctl) brightnessctl "${BL[@]}" set "${pct}%" >/dev/null 2>&1 || true ;;
        ddcutil)       ddcutil setvcp "$DDC_VCP" "$pct" >/dev/null 2>&1 || true ;;
        none)          : ;;
    esac
}

# --- dispatch -----------------------------------------------------------------
CMD="${1:-get}"
STEP="${2:-5}"

case "$CMD" in
    has)
        [[ "$BACKEND" != "none" ]] && exit 0 || exit 1
        ;;
    get)
        get_pct
        ;;
    set)
        [[ "$BACKEND" == "none" ]] && exit 0
        set_pct "${2:-50}"
        ;;
    up|down)
        [[ "$BACKEND" == "none" ]] && exit 0
        sign="+"; [[ "$CMD" == "down" ]] && sign="-"
        if [[ "$BACKEND" == "brightnessctl" ]]; then
            # -m set prints the device line after the change: one call, no re-read
            new="$(brightnessctl "${BL[@]}" -m set "${STEP}%${sign}" 2>/dev/null \
                | awk -F, '{gsub("%","",$4); print $4}' || true)"
        else
            cur="$(get_pct)"; cur="${cur:-50}"
            delta=$STEP; [[ "$sign" == "-" ]] && delta=$(( -STEP ))
            new=$(( cur + delta )); (( new < 1 )) && new=1; (( new > 100 )) && new=100
            set_pct "$new"
        fi
        [[ -n "$new" ]] || exit 0
        echo "$new"
        # QuickShell OSD channel (components/osd/Osd.qml watches it). Only the
        # keys use up/down, so idle dim/restore and the slider never show it.
        echo "$new" > "$OSD_FILE" 2>/dev/null || true
        ;;
    dim)
        [[ "$BACKEND" == "none" ]] && exit 0
        if [[ "$BACKEND" == "brightnessctl" ]]; then
            brightnessctl "${BL[@]}" -s set 10% >/dev/null 2>&1 || true
        else
            mkdir -p "$STATE_DIR"
            get_pct > "$DIM_SAVE"
            set_pct 10
        fi
        ;;
    restore)
        [[ "$BACKEND" == "none" ]] && exit 0
        if [[ "$BACKEND" == "brightnessctl" ]]; then
            brightnessctl "${BL[@]}" -r >/dev/null 2>&1 || true
        else
            if [[ -f "$DIM_SAVE" ]]; then
                set_pct "$(cat "$DIM_SAVE")"
                rm -f "$DIM_SAVE"
            fi
        fi
        ;;
    *)
        echo "Usage: brightness.sh {has|get|set <pct>|up [step]|down [step]|dim|restore}" >&2
        exit 1
        ;;
esac
