#!/usr/bin/env bash
# =============================================================================
# cliphist-action.sh — Safe clipboard operations for QuickShell
#
# Wraps cliphist pipe operations so QML can pass arguments safely
# via Process { command: [...] } arrays instead of bash -c interpolation.
#
# Usage:
#   cliphist-action.sh paste        <fullLine>
#   cliphist-action.sh delete       <fullLine>
#   cliphist-action.sh delete-image <fullLine> <filepath>
# =============================================================================

case "$1" in
    paste)
        printf '%s' "$2" | cliphist decode | wl-copy
        ;;
    delete)
        printf '%s' "$2" | cliphist delete
        ;;
    delete-image)
        printf '%s' "$2" | cliphist delete
        [[ -n "$3" ]] && rm -f "$3"
        ;;
    *)
        echo "Usage: cliphist-action.sh {paste|delete|delete-image} ..." >&2
        exit 1
        ;;
esac
