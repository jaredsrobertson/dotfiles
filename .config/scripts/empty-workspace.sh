#!/usr/bin/env bash
# Switch to the first empty workspace (1-10), filling gaps first
WS=$(hyprctl workspaces -j | python3 -c "
import json, sys
used = {w['id'] for w in json.loads(sys.stdin.read()) if 1 <= w['id'] <= 10}
for i in range(1, 11):
    if i not in used:
        print(i)
        break
")
[ -n "$WS" ] && hyprctl dispatch workspace "$WS"
