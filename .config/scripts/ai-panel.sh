#!/usr/bin/env bash
CLASS="ai-browser"

# Already exists — toggle visibility
if hyprctl clients -j | python3 -c "
import json, sys
clients = json.loads(sys.stdin.read())
target = sys.argv[1]
sys.exit(0 if any(c.get('class') == target for c in clients) else 1)
" "$CLASS" 2>/dev/null; then
    hyprctl dispatch togglespecialworkspace ai
    exit 0
fi

# Launch — reuses running Zen instance
MOZ_APP_REMOTINGNAME=ai-browser zen-browser -P "AI" "https://claude.ai" &>/dev/null &

for i in $(seq 1 30); do
    sleep 0.2
    if hyprctl clients -j | python3 -c "
import json, sys
clients = json.loads(sys.stdin.read())
target = sys.argv[1]
sys.exit(0 if any(c.get('class') == target for c in clients) else 1)
" "$CLASS" 2>/dev/null; then
        hyprctl dispatch togglespecialworkspace ai
        exit 0
    fi
done
