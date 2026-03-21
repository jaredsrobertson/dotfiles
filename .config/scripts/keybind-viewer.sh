#!/usr/bin/env bash
# Keybind viewer — reads keybinds.conf and displays in rofi
# Usage: keybind-viewer.sh

KEYBINDS_FILE="$HOME/.config/hypr/keybinds.conf"

if [[ ! -f "$KEYBINDS_FILE" ]]; then
    notify-send "Keybind Viewer" "keybinds.conf not found"
    exit 1
fi

# Parse keybinds.conf into readable format
# Extracts: bind lines → "MOD + KEY → ACTION"
# Skips: comments, empty lines, submap internals, variables

ENTRIES=""
CURRENT_SECTION=""
IN_SUBMAP=false

while IFS= read -r line; do
    # Trim whitespace
    line=$(echo "$line" | sed 's/^[[:space:]]*//')

    # Track section headers (comments starting with # ===)
    if [[ "$line" =~ ^#[[:space:]]*=+ ]]; then
        continue
    fi

    if [[ "$line" =~ ^#[[:space:]]*(.*) ]] && [[ ! "$line" =~ ^## ]]; then
        section="${BASH_REMATCH[1]}"
        # Only use clean section names
        if [[ "$section" =~ ^[A-Z] ]]; then
            CURRENT_SECTION="$section"
        fi
        continue
    fi

    # Skip submap internals (resize mode keys etc)
    if [[ "$line" == "submap = resize" ]]; then
        IN_SUBMAP=true
        continue
    fi
    if [[ "$line" == "submap = reset" ]]; then
        IN_SUBMAP=false
        continue
    fi
    if $IN_SUBMAP; then
        continue
    fi

    # Skip empty lines, variable declarations, non-bind lines
    [[ -z "$line" ]] && continue
    [[ "$line" == \$* ]] && continue

    # Match bind lines: bind(el|l|m)? = MODS, KEY, DISPATCHER, ARGS
    if [[ "$line" =~ ^bind[elmodags]*[[:space:]]*=[[:space:]]*(.+) ]]; then
        parts="${BASH_REMATCH[1]}"

        # Split on commas
        IFS=',' read -ra FIELDS <<< "$parts"

        # Need at least 3 fields: mods, key, dispatcher
        [[ ${#FIELDS[@]} -lt 3 ]] && continue

        mods=$(echo "${FIELDS[0]}" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
        key=$(echo "${FIELDS[1]}" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
        dispatcher=$(echo "${FIELDS[2]}" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
        args=$(echo "${FIELDS[3]:-}" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')

        # Format modifier names
        mods=$(echo "$mods" | sed 's/\$mod/SUPER/g; s/SUPER/Super/g; s/SHIFT/Shift/g; s/CTRL/Ctrl/g; s/ALT/Alt/g')

        # Clean up key names
        key=$(echo "$key" | sed 's/XF86Audio//; s/XF86MonBrightness//; s/Caps_Lock/CapsLock/')

        # Format the action
        action=""
        case "$dispatcher" in
            exec)       action="$args" ;;
            killactive) action="Kill window" ;;
            togglefloating) action="Toggle floating" ;;
            fullscreen) action="Fullscreen" ;;
            pseudo)     action="Pseudo tile" ;;
            togglesplit) action="Toggle split" ;;
            movefocus)  action="Focus $args" ;;
            swapwindow) action="Swap $args" ;;
            workspace)  action="Workspace $args" ;;
            movetoworkspace) action="Move to workspace $args" ;;
            togglespecialworkspace) action="Scratchpad" ;;
            movewindow) action="Move window (mouse)" ;;
            resizewindow) action="Resize window (mouse)" ;;
            exit)       action="Exit Hyprland" ;;
            *)          action="$dispatcher $args" ;;
        esac

        # Clean up long exec paths
        action=$(echo "$action" | sed '
            s|~/.local/bin/||;
            s|~/.config/scripts/||;
            s|quickshell ipc call shell ||;
            s|bash -c .||;
        ')

        # Build display line
        if [[ -n "$mods" ]]; then
            bind_str="$mods + $key"
        else
            bind_str="$key"
        fi

        # Pad for alignment
        ENTRIES+=$(printf "%-28s  →  %s\n" "$bind_str" "$action")
        ENTRIES+=$'\n'
    fi

done < "$KEYBINDS_FILE"

# Display in rofi
echo -e "$ENTRIES" | rofi -dmenu -i -p "Keybinds" -theme-str '
window { width: 600px; }
listview { lines: 20; }
element { padding: 4px 12px; }
'