#!/usr/bin/env bash
# =============================================================================
# power-mode.sh — Power modes, Gaming, and the unplug rule
#
#   power-mode.sh low|balanced|max   switch mode (ends Gaming if it was on)
#   power-mode.sh gaming-on          Max Power + Gaming extras + DND, unloads
#                                    Ollama models, pauses the voice agent
#   power-mode.sh gaming-off         back to the mode before Gaming, DND off
#   power-mode.sh unplugged          Gaming off; Max Power -> Balanced
#   power-mode.sh restore            login: re-apply the saved mode (no reload)
#   power-mode.sh status             key=value lines for QuickShell (Power.qml)
#
# Each mode sets every layer at once:
#   | layer                 | low         | balanced | max                  |
#   | power-profiles-daemon | power-saver | balanced | performance          |
#   | firmware profile      | low-power   | balanced | max-power (Extreme)  |
#   | nvidia-powerd         | stopped     | stopped  | running              |
#   | scx_lavd mode         | powersave   | auto     | auto (gaming: gaming)|
#   | panel / blur / anim   | 60 Hz, off, faster (hypr/power.lua)           |
#
# Root steps go through /usr/local/bin/power-helper (sudo -n, passwordless
# rule installed by bootstrap). If the helper isn't installed those steps are
# skipped and the rest still works.
#
# State: ~/.local/state/quickshell/power-mode (persists), gaming flag and the
# pre-Gaming mode in $XDG_RUNTIME_DIR (cleared at logout/reboot).
# =============================================================================

set -u

STATE_DIR="$HOME/.local/state/quickshell"
MODE_FILE="$STATE_DIR/power-mode"
RUN_DIR="${XDG_RUNTIME_DIR:-/tmp}"
GAMING_FILE="$RUN_DIR/gaming-mode"
PREV_FILE="$RUN_DIR/gaming-prev-mode"

# Laptop-only helper (bootstrap installs it only with a battery). Absent ->
# skip quietly instead of a failed sudo auth per call.
helper() {
    [[ -x /usr/local/bin/power-helper ]] || return 0
    sudo -n /usr/local/bin/power-helper "$@" >/dev/null 2>&1
}

current_mode() {
    local m
    m="$(head -n1 "$MODE_FILE" 2>/dev/null)"
    case "$m" in low|balanced|max) echo "$m" ;; *) echo balanced ;; esac
}

write_mode() {
    mkdir -p "$STATE_DIR"
    printf '%s\n' "$1" > "$MODE_FILE.tmp" && mv "$MODE_FILE.tmp" "$MODE_FILE"
}

# Apply every non-Hyprland layer for a mode.
apply_system() {
    local mode="$1" ppd scx
    case "$mode" in
        low)      ppd=power-saver; scx=powersave ;;
        balanced) ppd=balanced;    scx=auto ;;
        max)      ppd=performance; scx=auto ;;
    esac
    [[ -e "$GAMING_FILE" ]] && scx=gaming

    powerprofilesctl set "$ppd" 2>/dev/null
    # Firmware Extreme on top of ppd's "performance". The firmware may refuse
    # it on battery; ppd's performance stays in effect then.
    [[ "$mode" == max ]] && helper profile max-power

    if [[ "$mode" == max ]]; then helper powerd on; else helper powerd off; fi
    helper scx "$scx"
}

reload_hypr() { hyprctl reload >/dev/null 2>&1; }

# Tell QuickShell to re-read the mode (Power.qml only reads it after its own
# switches): keeps the bar/panel right when the CLI or the agent switches.
notify_shell() {
    command -v quickshell >/dev/null 2>&1 || return 0
    quickshell ipc call shell refreshPowerProfile >/dev/null 2>&1 &
}

# Do-not-disturb flag read by QuickShell (globals/Notifs.qml)
dnd() { printf '%s\n' "$1" > "${XDG_RUNTIME_DIR:-/tmp}/notifications-dnd"; }

set_mode() {
    local new="$1" old reload=false
    old="$(current_mode)"

    # Picking a mode by hand ends Gaming.
    if [[ -e "$GAMING_FILE" ]]; then
        rm -f "$GAMING_FILE" "$PREV_FILE"
        dnd 0
        reload=true
    fi

    write_mode "$new"
    apply_system "$new"
    # Hyprland side only differs for Low Power (60 Hz, no blur, faster anims).
    [[ "$old" != "$new" && ( "$old" == low || "$new" == low ) ]] && reload=true
    # if, not `$reload && …`: as the last command a false test made the
    # script exit 1 after a successful switch.
    if $reload; then reload_hypr; fi
    notify_shell
    return 0
}

# Gaming: unload every Ollama model so the game gets the whole GPU. The local
# agent sees $GAMING_FILE, unloads Whisper and pauses voice until it's gone.
free_gpu() {
    command -v ollama >/dev/null 2>&1 || return 0
    local m
    for m in $(ollama ps 2>/dev/null | awk 'NR > 1 { print $1 }'); do
        ollama stop "$m" >/dev/null 2>&1
    done
}

gaming_on() {
    [[ -e "$GAMING_FILE" ]] && return
    current_mode > "$PREV_FILE"
    touch "$GAMING_FILE"
    free_gpu
    dnd 1
    write_mode max
    apply_system max
    reload_hypr
    notify_shell
}

gaming_off() {
    [[ -e "$GAMING_FILE" ]] || return
    local prev
    prev="$(head -n1 "$PREV_FILE" 2>/dev/null)"
    case "$prev" in low|balanced|max) ;; *) prev=balanced ;; esac
    rm -f "$GAMING_FILE" "$PREV_FILE"
    dnd 0
    write_mode "$prev"
    apply_system "$prev"
    reload_hypr
    notify_shell
}

status() {
    echo "mode=$(current_mode)"
    [[ -e "$GAMING_FILE" ]] && echo "gaming=1" || echo "gaming=0"
    # MUX: Intel iGPU visible on PCI = Hybrid. Switchable from Linux when the
    # LenovoLegionLinux module is installed (power-helper loads it on demand).
    [[ -e /sys/bus/pci/devices/0000:00:02.0 ]] && echo "mux=hybrid" || echo "mux=discrete"
    modinfo -n legion_laptop >/dev/null 2>&1 && echo "mux_switchable=1" || echo "mux_switchable=0"
}

case "${1:-}" in
    low|balanced|max) set_mode "$1" ;;
    gaming-on)        gaming_on ;;
    gaming-off)       gaming_off ;;
    unplugged)
        gaming_off
        [[ "$(current_mode)" == max ]] && set_mode balanced
        ;;
    restore)          rm -f "$GAMING_FILE" "$PREV_FILE"; apply_system "$(current_mode)" ;;
    status)           status ;;
    *) echo "usage: power-mode.sh low|balanced|max|gaming-on|gaming-off|unplugged|restore|status" >&2; exit 2 ;;
esac
