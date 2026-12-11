#!/usr/bin/env bash
# setup-autologin.sh — make hyprlock the login screen on THIS machine.
#
#   setup-autologin.sh enable    SDDM autologin + lock at session start
#   setup-autologin.sh disable   back to the SDDM greeter
#
# Per-machine (needs sudo, uses $USER). SDDM stays installed: after logout or a
# session crash the normal greeter appears (Relogin=false).
set -euo pipefail
GATE="$HOME/.config/hypr/.lock-on-login"
CONF=/etc/sddm.conf
STAMP="$(date +%Y%m%d-%H%M%S)"

session_name() {
    local s
    s="$(sudo sed -n 's|^Session=.*/\(.*\)\.desktop$|\1|p' /var/lib/sddm/state.conf 2>/dev/null | head -1)"
    if [[ -z "$s" ]]; then
        for c in hyprland-uwsm hyprland; do
            [[ -f "/usr/share/wayland-sessions/$c.desktop" ]] && { s="$c"; break; }
        done
    fi
    [[ -n "$s" ]] || { echo "no Hyprland session file found" >&2; exit 1; }
    echo "$s"
}

case "${1:-}" in
    enable)
        command -v hyprlock >/dev/null || { echo "hyprlock not installed" >&2; exit 1; }
        SESSION="$(session_name)"
        sudo test -f "$CONF" && sudo cp "$CONF" "$CONF.bak-$STAMP"
        printf '[Autologin]\nUser=%s\nSession=%s\nRelogin=false\n' "$USER" "$SESSION" | sudo tee "$CONF" >/dev/null
        touch "$GATE"
        echo "enabled: autologin as $USER into '$SESSION'; hyprlock locks at session start"
        echo "test before rebooting:  hyprlock   (must show the new screen and unlock)"
        ;;
    disable)
        sudo test -f "$CONF" && sudo cp "$CONF" "$CONF.bak-$STAMP"
        printf '[Autologin]\nSession=%s\n' "$(session_name)" | sudo tee "$CONF" >/dev/null
        rm -f "$GATE"
        echo "disabled: SDDM greeter is the login screen again"
        ;;
    *) echo "usage: setup-autologin.sh {enable|disable}" >&2; exit 1 ;;
esac
