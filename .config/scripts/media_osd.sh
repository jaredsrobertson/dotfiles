#!/usr/bin/env bash
# Hardware key -> apply -> read back -> QuickShell IPC (updates OSD + SystemState).
#
# Brightness routes through brightness.sh (backend-agnostic). With no
# controllable backlight the keys are silent no-ops (no fake OSD bar).

BRIGHTNESS="$HOME/.config/scripts/brightness.sh"
SINK="@DEFAULT_AUDIO_SINK@"

# One wpctl read: "Volume: 0.45 [MUTED]" -> setOsdVolume 45 true
volume_osd() {
    local out vol muted=false
    out=$(wpctl get-volume "$SINK")
    vol=$(awk '{print int($2 * 100 + 0.5)}' <<< "$out")
    [[ "$out" == *MUTED* ]] && muted=true
    quickshell ipc call shell setOsdVolume "$vol" "$muted"
}

# One brightness.sh run: up/down print the new value (nothing if no backend)
brightness_osd() {
    local pct
    pct=$("$BRIGHTNESS" "$1" 5)
    [[ -n "$pct" ]] || exit 0
    quickshell ipc call shell setOsdBrightness "$pct"
}

case "$1" in
    vol_up)      wpctl set-volume -l 1.0 "$SINK" 5%+; volume_osd ;;
    vol_down)    wpctl set-volume "$SINK" 5%-;        volume_osd ;;
    vol_mute)    wpctl set-mute "$SINK" toggle;       volume_osd ;;
    mic_mute)    wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle ;;
    bright_up)   brightness_osd up ;;
    bright_down) brightness_osd down ;;
    *)
        echo "Usage: media_osd.sh {vol_up|vol_down|vol_mute|mic_mute|bright_up|bright_down}" >&2
        exit 1
        ;;
esac
