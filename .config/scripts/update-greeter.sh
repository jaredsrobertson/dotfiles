#!/usr/bin/env bash
# =============================================================================
# update-greeter.sh — Update SDDM login screen theme (colors only)
# Called by theme-switch via sudo (passwordless via sudoers rule)
#
# Usage: sudo update-greeter.sh <theme_conf>
#   theme_conf: Path to generated theme.conf with colors
# =============================================================================

THEME_DIR="/usr/share/sddm/themes/hypr-greeter"
CONF_DEST="$THEME_DIR/theme.conf"

CONF_SRC="${1:-}"

if [[ -z "$CONF_SRC" ]]; then
    echo "Usage: update-greeter.sh <theme_conf>" >&2
    exit 1
fi

mkdir -p "$THEME_DIR"

if [[ -f "$CONF_SRC" ]]; then
    cp "$CONF_SRC" "$CONF_DEST"
    chmod 644 "$CONF_DEST"
fi
