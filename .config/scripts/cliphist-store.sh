#!/usr/bin/env bash
# cliphist-store.sh — clipboard history writer for `wl-paste --watch`.
#
# Skips secrets: password managers (KeePassXC, Firefox/Zen, KWallet) mark a
# copied password with the x-kde-passwordManagerHint MIME type. Those entries,
# and a CLIPBOARD_STATE of "sensitive" (newer wl-clipboard), never reach the
# history file. stdin (the clipboard data) is drained either way.

if [[ "${CLIPBOARD_STATE:-}" == sensitive ]] \
    || wl-paste --list-types 2>/dev/null | grep -qxF x-kde-passwordManagerHint; then
    cat >/dev/null
    exit 0
fi

exec cliphist store
