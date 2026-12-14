#!/usr/bin/env bash
# ocr.sh — select a screen region, copy its text to the clipboard.
# Needs tesseract + tesseract-data-eng.

# A second press while the region picker is open cancels it (no stacked
# overlays).
if pkill -x slurp; then exit 0; fi

region="$(slurp)" || exit 0
text="$(grim -g "$region" - | tesseract - - 2>/dev/null)"
text="${text%$'\n'}"

if [[ -z "${text//[[:space:]]/}" ]]; then
    notify-send --app-name "OCR" "No text found"
    exit 0
fi

printf '%s' "$text" | wl-copy
notify-send --app-name "OCR" "Text copied" "${text:0:120}"
