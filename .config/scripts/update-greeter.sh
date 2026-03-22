#!/usr/bin/env bash
# =============================================================================
# update-greeter.sh — Update ReGreet login screen theme
# Called by theme-switch via sudo (passwordless via sudoers rule)
#
# Usage: sudo update-greeter.sh <css_file> <wallpaper_file>
#   css_file:       Path to generated CSS to copy to /etc/greetd/regreet.css
#   wallpaper_file: Path to wallpaper image to copy to /usr/share/backgrounds/greet.png
# =============================================================================

CSS_SRC="${1:-}"
WALLPAPER_SRC="${2:-}"
CSS_DEST="/etc/greetd/regreet.css"
WALLPAPER_DEST="/usr/share/backgrounds/greet.png"

if [[ -z "$CSS_SRC" || -z "$WALLPAPER_SRC" ]]; then
    echo "Usage: update-greeter.sh <css_file> <wallpaper_file>" >&2
    exit 1
fi

# Copy CSS
if [[ -f "$CSS_SRC" ]]; then
    cp "$CSS_SRC" "$CSS_DEST"
    chmod 644 "$CSS_DEST"
fi

# Copy wallpaper
if [[ -f "$WALLPAPER_SRC" ]]; then
    mkdir -p /usr/share/backgrounds
    cp "$WALLPAPER_SRC" "$WALLPAPER_DEST"
    chmod 644 "$WALLPAPER_DEST"
fi
