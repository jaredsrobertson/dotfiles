#!/usr/bin/env bash
# Screenshot handler — captures, copies to clipboard, notifies via mako
# Click notification to open in satty for editing
# Usage:
#   screenshot.sh region   — select area
#   screenshot.sh screen   — full screen

SCREENSHOT_DIR="$HOME/Pictures/Screenshots"
mkdir -p "$SCREENSHOT_DIR"
FILENAME="Screenshot_$(date '+%Y-%m-%d_%H-%M-%S').png"
FILEPATH="$SCREENSHOT_DIR/$FILENAME"

case "${1:-region}" in
    region)
        grim -g "$(slurp)" "$FILEPATH" || exit 0
        ;;
    screen)
        grim "$FILEPATH" || exit 0
        ;;
esac

# Check if screenshot was actually captured
[[ ! -f "$FILEPATH" ]] && exit 0

# Copy to clipboard
wl-copy < "$FILEPATH"

# Notify with action — runs in background so keybind returns immediately
# notify-send --action blocks until clicked or dismissed
(
    ACTION=$(notify-send \
        --app-name "Screenshot" \
        --action="edit=Edit" \
        "Copied to clipboard" \
        "$FILENAME")

    if [[ "$ACTION" == "edit" ]]; then
        satty --filename "$FILEPATH" --output-filename "$FILEPATH"
    fi
) &
