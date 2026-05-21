#!/usr/bin/env bash
# =============================================================================
# host-detect.sh — Detect machine type and point host.conf at the right file.
#
#   battery present  => laptop  => host.conf -> hosts/laptop.conf
#   no battery       => desktop => host.conf -> hosts/desktop.conf
#
# The symlink target is RELATIVE (hosts/<host>.conf) so it is identical on
# every machine regardless of $USER / $HOME — never hardcodes a username.
# Run once per machine; the symlink persists across reboots. Re-running is
# safe (idempotent). Prints the detected host name on stdout.
# =============================================================================
set -euo pipefail

HYPR_DIR="$HOME/.config/hypr"
LINK="$HYPR_DIR/host.conf"

# compgen in an `if` condition does NOT trip `set -e` on no-match.
if compgen -G "/sys/class/power_supply/BAT*" > /dev/null 2>&1; then
    HOST="laptop"
else
    HOST="desktop"
fi

mkdir -p "$HYPR_DIR"
ln -sfn "hosts/$HOST.conf" "$LINK"

echo "$HOST"
