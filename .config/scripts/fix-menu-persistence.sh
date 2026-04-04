#!/usr/bin/env bash
# =============================================================================
# fix-menu-persistence.sh — Patch theme-switch and shell.qml
#
# Fixes: QuickShell menus closing during SUPER+T theme cycle
#
# Two changes:
#   1. theme-switch: Replace `hyprctl reload` with targeted color re-source
#      (avoids reconfiguring layer-shell surfaces that kill open menus)
#   2. shell.qml: Add _initialized guard to prevent onChanged handlers from
#      clobbering PersistentProperties during hot-reload restore
#
# Usage: bash fix-menu-persistence.sh [--dry-run]
# =============================================================================
set -euo pipefail

THEME_SWITCH="$HOME/.local/bin/theme-switch"
SHELL_QML="$HOME/.config/quickshell/shell.qml"
DRY_RUN=false

[[ "${1:-}" == "--dry-run" ]] && DRY_RUN=true

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

backup() {
    local file="$1"
    local bak="${file}.bak.$(date +%s)"
    cp "$file" "$bak"
    echo "  Backup: $bak"
}

check_file() {
    if [[ ! -f "$1" ]]; then
        echo "ERROR: $1 not found" >&2
        exit 1
    fi
}

# ---------------------------------------------------------------------------
# Patch 1: theme-switch — replace hyprctl reload with targeted source
# ---------------------------------------------------------------------------

patch_theme_switch() {
    echo "=== Patching theme-switch ==="
    check_file "$THEME_SWITCH"

    # Verify the line we expect to replace exists
    if ! grep -q 'hyprctl reload &>/dev/null &' "$THEME_SWITCH"; then
        echo "  SKIP: 'hyprctl reload' line not found (already patched?)"
        return 0
    fi

    if $DRY_RUN; then
        echo "  [dry-run] Would replace:"
        echo "    - hyprctl reload &>/dev/null &"
        echo "    + hyprctl keyword source ~/.config/hypr/theme/colors.conf &>/dev/null &"
        return 0
    fi

    backup "$THEME_SWITCH"

    sed -i 's|hyprctl reload &>/dev/null &|hyprctl keyword source ~/.config/hypr/theme/colors.conf \&>/dev/null \&|' "$THEME_SWITCH"

    # Verify the patch applied
    if grep -q 'hyprctl keyword source' "$THEME_SWITCH"; then
        echo "  OK: Replaced hyprctl reload with targeted color source"
    else
        echo "  ERROR: Patch failed" >&2
        exit 1
    fi
}

# ---------------------------------------------------------------------------
# Patch 2: shell.qml — add _initialized guard
# ---------------------------------------------------------------------------

patch_shell_qml() {
    echo "=== Patching shell.qml ==="
    check_file "$SHELL_QML"

    # Check if already patched
    if grep -q '_initialized' "$SHELL_QML"; then
        echo "  SKIP: _initialized guard already present"
        return 0
    fi

    # Verify the lines we expect to patch exist
    if ! grep -q 'onMenuVisibleChanged:' "$SHELL_QML"; then
        echo "  ERROR: Expected onMenuVisibleChanged handler not found" >&2
        exit 1
    fi

    if $DRY_RUN; then
        echo "  [dry-run] Would add _initialized property and guard all onChanged handlers"
        return 0
    fi

    backup "$SHELL_QML"

    # --- Add _initialized property after launcherQuery declaration ---
    sed -i '/property string launcherQuery: ""/a\    property bool _initialized: false' "$SHELL_QML"

    # --- Guard all five onChanged handlers ---
    sed -i 's|onMenuVisibleChanged: { persist.pMenuVisible = menuVisible }|onMenuVisibleChanged: { if (_initialized) persist.pMenuVisible = menuVisible }|' "$SHELL_QML"
    sed -i 's|onMenuPageChanged: { persist.pMenuPage = menuPage }|onMenuPageChanged: { if (_initialized) persist.pMenuPage = menuPage }|' "$SHELL_QML"
    sed -i 's|onLauncherVisibleChanged: { persist.pLauncherVisible = launcherVisible }|onLauncherVisibleChanged: { if (_initialized) persist.pLauncherVisible = launcherVisible }|' "$SHELL_QML"
    sed -i 's|onLauncherPageChanged: { persist.pLauncherPage = launcherPage }|onLauncherPageChanged: { if (_initialized) persist.pLauncherPage = launcherPage }|' "$SHELL_QML"
    sed -i 's|onLauncherQueryChanged: { persist.pLauncherQuery = launcherQuery }|onLauncherQueryChanged: { if (_initialized) persist.pLauncherQuery = launcherQuery }|' "$SHELL_QML"

    # --- Set _initialized = true at end of Component.onCompleted ---
    # Find the last line of onCompleted (detectWifiDevice) and add after it
    sed -i '/detectWifiDevice.running = true;/a\        _initialized = true;' "$SHELL_QML"

    # Verify
    local guard_count
    guard_count=$(grep -c '_initialized' "$SHELL_QML")
    if [[ "$guard_count" -ge 7 ]]; then
        echo "  OK: Added _initialized guard ($guard_count references)"
    else
        echo "  WARNING: Expected >= 7 _initialized refs, found $guard_count" >&2
    fi
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

echo ""
echo "Menu Persistence Fix"
echo "--------------------"
$DRY_RUN && echo "(DRY RUN — no files modified)"
echo ""

patch_theme_switch
echo ""
patch_shell_qml

echo ""
if $DRY_RUN; then
    echo "Run without --dry-run to apply changes."
else
    echo "Done. Both files patched."
    echo ""
    echo "To test:"
    echo "  1. Open a menu (click a bar widget or SUPER+F9)"
    echo "  2. Press SUPER+T to cycle theme"
    echo "  3. Menu should stay open and update colors live"
    echo ""
    echo "To revert:"
    echo "  Backups saved as *.bak.<timestamp> next to each file"
fi
