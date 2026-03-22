#!/usr/bin/env bash
# wallpaper-toggle.sh — Toggle between solid bg and image wallpaper
# State tracked in /tmp/theme-wallpaper-mode (persists until reboot)

STATE_FILE="/tmp/theme-wallpaper-mode"
SOLID="/tmp/theme-wallpaper-solid.png"
IMAGE="/tmp/theme-wallpaper-image.png"

# Read current mode (default: solid)
CURRENT=$(cat "$STATE_FILE" 2>/dev/null || echo "solid")

if [[ "$CURRENT" == "solid" && -f "$IMAGE" ]]; then
    swww img "$IMAGE" \
        --transition-type fade \
        --transition-duration 0.5 \
        --transition-fps 60
    echo "image" > "$STATE_FILE"
elif [[ -f "$SOLID" ]]; then
    swww img "$SOLID" \
        --transition-type fade \
        --transition-duration 0.5 \
        --transition-fps 60
    echo "solid" > "$STATE_FILE"
fi
