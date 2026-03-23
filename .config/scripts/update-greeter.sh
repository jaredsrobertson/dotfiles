#!/usr/bin/env bash
# =============================================================================
# update-greeter.sh — Update SDDM login screen theme
# Called by theme-switch via sudo (passwordless via sudoers rule)
#
# Usage: sudo update-greeter.sh <theme_conf> <wallpaper_file>
#   theme_conf:     Path to generated theme.conf with colors
#   wallpaper_file: Path to wallpaper image for login screen
# =============================================================================

THEME_DIR="/usr/share/sddm/themes/hypr-greeter"
CONF_DEST="$THEME_DIR/theme.conf"
WALLPAPER_DEST="$THEME_DIR/wallpaper.png"

CONF_SRC="${1:-}"
WALLPAPER_SRC="${2:-}"

if [[ -z "$CONF_SRC" || -z "$WALLPAPER_SRC" ]]; then
    echo "Usage: update-greeter.sh <theme_conf> <wallpaper_file>" >&2
    exit 1
fi

# Ensure theme directory exists
mkdir -p "$THEME_DIR"

# Copy theme.conf
if [[ -f "$CONF_SRC" ]]; then
    cp "$CONF_SRC" "$CONF_DEST"
    chmod 644 "$CONF_DEST"
fi

# Copy wallpaper
if [[ -f "$WALLPAPER_SRC" ]]; then
    cp "$WALLPAPER_SRC" "$WALLPAPER_DEST"
    chmod 644 "$WALLPAPER_DEST"
fi
