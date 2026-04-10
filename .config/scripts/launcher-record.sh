#!/usr/bin/env bash
# =============================================================================
# launcher-record.sh — Safely append app launch to history
#
# Used by LauncherMenu.qml to record launch history without shell injection.
# Label is passed as $1, never interpolated into a shell command string.
#
# Usage: launcher-record.sh <app_label>
# =============================================================================

HIST="$HOME/.local/state/quickshell/launcher-history"
mkdir -p "$(dirname "$HIST")"
printf '%s\n' "$1" >> "$HIST"
tail -200 "$HIST" > "$HIST.tmp" && mv "$HIST.tmp" "$HIST"
