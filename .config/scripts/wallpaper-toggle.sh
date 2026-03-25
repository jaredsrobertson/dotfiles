#!/usr/bin/env bash
# wallpaper-toggle.sh — Toggle between solid bg and image wallpaper
# State persisted in ~/.local/state/quickshell/ (survives reboot)

STATE_DIR="$HOME/.local/state/quickshell"
STATE_FILE="$STATE_DIR/wallpaper-mode"
SOLID="/tmp/theme-wallpaper-solid.png"
IMAGE="/tmp/theme-wallpaper-image.png"
LINK="/tmp/theme-wallpaper.png"

mkdir -p "$STATE_DIR"

# Read current mode (default: solid)
CURRENT=$(cat "$STATE_FILE" 2>/dev/null || echo "solid")

if [[ "$CURRENT" == "solid" && -f "$IMAGE" ]]; then
    swww img "$IMAGE" \
        --transition-type fade \
        --transition-duration 0.5 \
        --transition-fps 60
    echo "image" > "$STATE_FILE"
    ln -sf "$IMAGE" "$LINK"
elif [[ -f "$SOLID" ]]; then
    swww img "$SOLID" \
        --transition-type fade \
        --transition-duration 0.5 \
        --transition-fps 60
    echo "solid" > "$STATE_FILE"
    ln -sf "$SOLID" "$LINK"
fi

# Sync blurred wallpaper to SDDM login scre
