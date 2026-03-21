#!/usr/bin/env bash
# Rofi power menu — themed replacement for wlogout

OPTIONS="  Lock\n  Suspend\n  Logout\n  Reboot\n  Shutdown"

CHOICE=$(echo -e "$OPTIONS" | rofi -dmenu -i -p "Power" -theme-str '
window { width: 200px; }
listview { lines: 5; }
')

case "$CHOICE" in
    *Lock)      hyprlock ;;
    *Suspend)   systemctl suspend ;;
    *Logout)    hyprctl dispatch exit ;;
    *Reboot)    systemctl reboot ;;
    *Shutdown)  systemctl poweroff ;;
esac
