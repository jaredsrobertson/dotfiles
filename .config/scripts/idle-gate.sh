#!/usr/bin/env bash
# =============================================================================
# idle-gate.sh — Home/Away idle profiles + charge limit while the screen is off
#
# hypridle.conf has fixed listeners for BOTH profiles; each one runs through
# this gate, which only lets the matching profile's action through:
#   Away (default):            dim 5 min, lock 7, screen off 15, suspend 30
#   Home (AC + trusted Wi-Fi): dim 55 min, lock + screen off 60, suspend 2 h
#
#   idle-gate.sh dim     <home|away>    brightness.sh dim, remembers it did
#   idle-gate.sh undim                  restore brightness only if dimmed
#   idle-gate.sh lock    <home|away>    loginctl lock-session
#   idle-gate.sh off     <home|away>    screen off (+ charge limit on AC)
#   idle-gate.sh lockoff <home|away>    lock, then screen off (Home: same minute)
#   idle-gate.sh on                     screen on  (+ charge limit off)
#   idle-gate.sh suspend <home|away>    systemctl suspend
#   idle-gate.sh sleep                  before suspend: charge limit on AC
#   idle-gate.sh wake                   after resume:   charge limit off
#   idle-gate.sh trust                  toggle trust for the current Wi-Fi
#   idle-gate.sh status                 key=value lines for QuickShell
#
# Trusted networks: NetworkManager connection UUIDs (not names, so a fake
# network with your SSID doesn't count), one per line, in a local untracked
# file — the dotfiles repo is public. Ethernet is never trusted.
#
# Desktop (no battery) counts as AC, so a trusted Wi-Fi gives it Home too.
#
# Charge limit = Lenovo conservation mode via power-helper (sudo -n). Set when
# the display goes off while on AC (idle screen-off, lid close, suspend),
# cleared when it comes back, so overnight charging stops at the cap.
# =============================================================================

set -u

S="$HOME/.config/scripts"
TRUST_FILE="$HOME/.local/state/quickshell/trusted-networks"
RUN_DIR="${XDG_RUNTIME_DIR:-/tmp}"
DIM_MARK="$RUN_DIR/idle-dimmed"
OFF_MARK="$RUN_DIR/idle-screen-off"

# AC = a Mains supply online, or no system battery at all (desktop).
# Peripheral batteries (mouse, controller) have scope=Device and don't count.
on_ac() {
    local s battery=false
    for s in /sys/class/power_supply/*; do
        case "$(cat "$s/type" 2>/dev/null)" in
            Mains)   [[ "$(cat "$s/online" 2>/dev/null)" == 1 ]] && return 0 ;;
            Battery) [[ "$(cat "$s/scope" 2>/dev/null)" == Device ]] || battery=true ;;
        esac
    done
    ! $battery
}

wifi_uuid() {
    nmcli -t -f UUID,TYPE connection show --active 2>/dev/null \
        | awk -F: '$2 == "802-11-wireless" { print $1; exit }'
}

trusted() {
    local u; u="$(wifi_uuid)"
    [[ -n "$u" && -f "$TRUST_FILE" ]] && grep -qx -- "$u" "$TRUST_FILE"
}

profile() { on_ac && trusted && echo home || echo away; }

is() { [[ "$(profile)" == "$1" ]]; }

# power-helper is installed on laptops only (bootstrap); skip the sudo call
# elsewhere so it doesn't log a failed auth every idle step.
charge_limit() {
    [[ -x /usr/local/bin/power-helper ]] || return 0
    sudo -n /usr/local/bin/power-helper conservation "$1" >/dev/null 2>&1
}

screen_off() { "$S/dpms.sh" off; touch "$OFF_MARK"; on_ac && charge_limit 1; }

toggle_trust() {
    local u; u="$(wifi_uuid)"
    [[ -n "$u" ]] || exit 1
    mkdir -p "${TRUST_FILE%/*}"
    if [[ -f "$TRUST_FILE" ]] && grep -qx -- "$u" "$TRUST_FILE"; then
        grep -vx -- "$u" "$TRUST_FILE" > "$TRUST_FILE.tmp"
        mv "$TRUST_FILE.tmp" "$TRUST_FILE"
    else
        echo "$u" >> "$TRUST_FILE"
    fi
}

case "${1:-}" in
    dim)     is "${2:-}" && { "$S/brightness.sh" dim; touch "$DIM_MARK"; } ;;
    undim)   [[ -e "$DIM_MARK" ]] && { rm -f "$DIM_MARK"; "$S/brightness.sh" restore; } ;;
    lock)    is "${2:-}" && loginctl lock-session ;;
    off)     is "${2:-}" && screen_off ;;
    lockoff) is "${2:-}" && { loginctl lock-session; sleep 1; screen_off; } ;;
    on)      [[ -e "$OFF_MARK" ]] && { rm -f "$OFF_MARK"; "$S/dpms.sh" on; charge_limit 0; } ;;
    suspend) is "${2:-}" && systemctl suspend ;;
    sleep)   on_ac && charge_limit 1 ;;
    wake)    charge_limit 0 ;;
    trust)   toggle_trust ;;
    status)
        echo "profile=$(profile)"
        [[ -n "$(wifi_uuid)" ]] && echo "wifi=1" || echo "wifi=0"
        trusted && echo "trusted=1" || echo "trusted=0"
        ;;
    *) echo "usage: idle-gate.sh dim|lock|off|lockoff|suspend <home|away> | undim|on|sleep|wake|trust|status" >&2; exit 2 ;;
esac
exit 0
