#!/usr/bin/env bash
# =============================================================================
# migrate-swww-to-awww.sh — Replace all swww references with awww in dotfiles
#
# Usage:
#   migrate-swww-to-awww.sh --dry-run   # Preview changes without modifying
#   migrate-swww-to-awww.sh             # Apply changes
#   migrate-swww-to-awww.sh --revert    # Restore from timestamped backups
# =============================================================================
set -euo pipefail

BACKUP_DIR="$HOME/.local/state/quickshell/backups/swww-migration-$(date +%Y%m%d-%H%M%S)"
DRY_RUN=false
REVERT=false

case "${1:-}" in
    --dry-run) DRY_RUN=true ;;
    --revert)  REVERT=true ;;
esac

# Files containing swww references
FILES=(
    "$HOME/.config/hypr/autostart.conf"
    "$HOME/.local/bin/theme-switch"
    "$HOME/.config/scripts/wallpaper-toggle.sh"
)
OLD_SERVICE="$HOME/.config/systemd/user/swww-daemon.service"
NEW_SERVICE="$HOME/.config/systemd/user/awww-daemon.service"

# ---- Revert mode ----
if $REVERT; then
    # Find most recent backup
    LATEST=$(ls -dt "$HOME/.local/state/quickshell/backups/swww-migration-"* 2>/dev/null | head -1)
    if [[ -z "$LATEST" ]]; then
        echo "No backups found to revert."
        exit 1
    fi
    echo "Reverting from: $LATEST"
    for f in "$LATEST"/*; do
        BASENAME=$(basename "$f")
        # Map flat backup names back to original paths
        case "$BASENAME" in
            autostart.conf)        DEST="$HOME/.config/hypr/autostart.conf" ;;
            theme-switch)          DEST="$HOME/.local/bin/theme-switch" ;;
            wallpaper-toggle.sh)   DEST="$HOME/.config/scripts/wallpaper-toggle.sh" ;;
            swww-daemon.service)   DEST="$HOME/.config/systemd/user/swww-daemon.service" ;;
            *) continue ;;
        esac
        cp "$f" "$DEST"
        echo "  Restored: $DEST"
    done
    # Remove new service if old one was restored
    if [[ -f "$OLD_SERVICE" && -f "$NEW_SERVICE" ]]; then
        rm -f "$NEW_SERVICE"
        echo "  Removed:  $NEW_SERVICE"
    fi
    echo ""
    echo "Revert complete. Run:"
    echo "  systemctl --user disable awww-daemon 2>/dev/null; systemctl --user daemon-reload; systemctl --user enable swww-daemon; systemctl --user start swww-daemon"
    exit 0
fi

# ---- Preview / Apply ----
echo "=== swww → awww migration ==="
echo ""

if $DRY_RUN; then
    echo "DRY RUN — no files will be modified"
    echo ""
fi

# Show what will change in each file
CHANGES=0
for f in "${FILES[@]}"; do
    if [[ ! -f "$f" ]]; then
        echo "SKIP (not found): $f"
        continue
    fi
    MATCHES=$(/usr/bin/grep -c "swww" "$f" 2>/dev/null || true)
    if [[ "$MATCHES" -gt 0 ]]; then
        echo "[$MATCHES hits] $f"
        /usr/bin/grep -n "swww" "$f" | while read -r line; do
            echo "         $line"
        done
        CHANGES=$((CHANGES + MATCHES))
    fi
done

if [[ -f "$OLD_SERVICE" ]]; then
    MATCHES=$(/usr/bin/grep -c "swww" "$OLD_SERVICE" 2>/dev/null || true)
    echo "[$MATCHES hits] $OLD_SERVICE"
    echo "         → rename to: $NEW_SERVICE"
    CHANGES=$((CHANGES + MATCHES + 1))
fi

echo ""
echo "Total: $CHANGES changes"

if $DRY_RUN; then
    echo ""
    echo "Run without --dry-run to apply."
    exit 0
fi

# Backup originals
mkdir -p "$BACKUP_DIR"
for f in "${FILES[@]}"; do
    [[ -f "$f" ]] && cp "$f" "$BACKUP_DIR/$(basename "$f")"
done
[[ -f "$OLD_SERVICE" ]] && cp "$OLD_SERVICE" "$BACKUP_DIR/$(basename "$OLD_SERVICE")"
echo ""
echo "Backups saved to: $BACKUP_DIR"

# Apply replacements
for f in "${FILES[@]}"; do
    [[ -f "$f" ]] || continue
    sed -i 's/swww/awww/g' "$f"
    echo "  Updated: $f"
done

# Handle service file: replace contents + rename
if [[ -f "$OLD_SERVICE" ]]; then
    sed -i 's/swww/awww/g' "$OLD_SERVICE"
    mv "$OLD_SERVICE" "$NEW_SERVICE"
    echo "  Renamed: $OLD_SERVICE → $NEW_SERVICE"
fi

echo ""
echo "Done. Now run:"
echo "  systemctl --user disable swww-daemon 2>/dev/null"
echo "  systemctl --user daemon-reload"
echo "  systemctl --user enable awww-daemon"
echo "  systemctl --user start awww-daemon"
