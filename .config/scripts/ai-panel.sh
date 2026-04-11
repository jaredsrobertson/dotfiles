#!/usr/bin/env bash
CLASS="ai-browser"

# Already running — toggle visibility
if hyprctl clients -j | python3 -c "
import json, sys
clients = json.loads(sys.stdin.read())
sys.exit(0 if any(c.get('class') == '$CLASS' for c in clients) else 1)
" 2>/dev/null; then
    hyprctl dispatch togglespecialworkspace ai
    exit 0
fi

# Launch fresh — rule handles placement to special:ai
zen-browser --no-remote -P "AI" --class "$CLASS" \
    "https://claude.ai" &>/dev/null &

# Wait for window to land in special:ai, then show it
for i in $(seq 1 30); do
    sleep 0.2
    if hyprctl clients -j | python3 -c "
import json, sys
clients = json.loads(sys.stdin.read())
sys.exit(0 if any(c.get('class') == '$CLASS' for c in clients) else 1)
" 2>/dev/null; then
        hyprctl dispatch togglespecialworkspace ai
        exit 0
    fi
done
