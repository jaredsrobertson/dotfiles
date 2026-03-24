#!/usr/bin/env bash
# =============================================================================
# systray-action.sh — Dispatch tray item actions via DBus
#
# Usage:
#   systray-action.sh activate   <bus_name> <obj_path>
#   systray-action.sh secondary  <bus_name> <obj_path>
#   systray-action.sh menu-click <bus_name> <menu_path> <item_id>
# =============================================================================

case "$1" in
    activate)
        dbus-send --session --type=method_call \
            --dest="$2" "$3" \
            org.kde.StatusNotifierItem.Activate \
            int32:0 int32:0 2>/dev/null
        ;;
    secondary)
        dbus-send --session --type=method_call \
            --dest="$2" "$3" \
            org.kde.StatusNotifierItem.SecondaryActivate \
            int32:0 int32:0 2>/dev/null
        ;;
    menu-click)
        # Event(id: int32, eventId: string, data: variant, timestamp: uint32)
        TIMESTAMP=$(date +%s)
        gdbus call --session \
            --dest "$2" \
            --object-path "$3" \
            --method com.canonical.dbusmenu.Event \
            "$4" "clicked" "<int32 0>" "$TIMESTAMP" &>/dev/null
        ;;
    *)
        echo "Usage: systray-action.sh {activate|secondary|menu-click} ..." >&2
        exit 1
        ;;
esac
