#!/usr/bin/env bash
# Claude Code PostToolUse hook (Edit|Write): syntax-check the edited file.
# Exit 2 feeds the error back to Claude so it fixes it in the same turn.
# Syntax errors only — style warnings stay out of the loop.
f="$(jq -r '.tool_input.file_path // empty' 2>/dev/null)"
[[ -n "$f" && -f "$f" ]] || exit 0

fail() { printf 'Syntax check failed for %s:\n%s\n' "$f" "$1" >&2; exit 2; }

case "$f" in
    *.qml)
        q=/usr/lib/qt6/bin/qmllint; [[ -x $q ]] || exit 0
        out="$("$q" "$f" 2>&1 | grep -iE 'syntax error|expected token|unexpected token')" \
            && fail "$out" ;;
    *.lua)
        command -v luac >/dev/null || exit 0
        out="$(luac -p "$f" 2>&1)" || fail "$out" ;;
    *.py)
        out="$(python3 -m py_compile "$f" 2>&1)" || fail "$out" ;;
    *.fish)
        out="$(fish --no-execute "$f" 2>&1)" || fail "$out" ;;
    *.sh|*/.local/bin/*|*/.config/system/*)
        head -1 "$f" | grep -q '^#!.*sh' || exit 0
        out="$(bash -n "$f" 2>&1)" || fail "$out"
        command -v shellcheck >/dev/null || exit 0
        out="$(shellcheck -S error "$f" 2>&1)" || fail "$out" ;;
    *.json)
        out="$(jq empty "$f" 2>&1)" || fail "$out" ;;
esac
exit 0
