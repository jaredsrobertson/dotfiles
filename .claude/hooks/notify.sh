#!/usr/bin/env bash
# Claude Code Notification hook: needs permission / waiting for input.
# Shows as a QuickShell popup + in its notification history. Input: JSON on stdin.
msg="$(jq -r '.message // "Needs your input"' 2>/dev/null)"
dir="$(basename "$PWD")"
notify-send --app-name "Claude Code" --icon utilities-terminal "Claude Code · $dir" "$msg"
exit 0
