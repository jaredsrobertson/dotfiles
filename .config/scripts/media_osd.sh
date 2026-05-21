#!/usr/bin/env bash
# Hardware action -> read new value -> pipe to QuickShell IPC
# IPC handlers in shell.qml update both OSD and SystemState
#
# Brightness routes through brightness.sh (backend-agnostic). On machines with
# no controllable backlight, brightness.sh `has` fails and we skip the OSD
# entirely so the hardware keys are silent no-ops instead of showing a fake bar.

BRIGHTNESS="$HOME/.config/scripts/brightness.sh"

case "$1" in
    vol_up)
        wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ 5%+
        VOL=$(wpctl get-volume @DEFAULT_AUDIO_SINK@ | awk '{print int($2 * 100)}')
        quickshell ipc call shell setOsdVolume "$VOL" false
        ;;
    vol_down)
        wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-
        VOL=$(wpctl get-volume @DEFAULT_AUDIO_SINK@ | awk '{print int($2 * 100)}')
        quickshell ipc call shell setOsdVolume "$VOL" false
        ;;
    vol_mute)
        wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle
        VOL=$(wpctl get-volume @DEFAULT_AUDIO_SINK@ | awk '{print int($2 * 100)}')
        IS_MUTED=$(wpctl get-volume @DEFAULT_AUDIO_SINK@ | grep -q MUTED && echo true || echo false)
        quickshell ipc call shell setOsdVolume "$VOL" "$IS_MUTED"
        ;;
    mic_mute)
        wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle
        ;;
    bright_up)
        "$BRIGHTNESS" has || exit 0
        "$BRIGHTNESS" up 5
        BRIGHT=$("$BRIGHTNESS" get)
        quickshell ipc call shell setOsdBrightness "$BRIGHT"
        ;;
    bright_down)
        "$BRIGHTNESS" has || exit 0
        "$BRIGHTNESS" down 5
        BRIGHT=$("$BRIGHTNESS" get)
        quickshell ipc call shell setOsdBrightness "$BRIGHT"
        ;;
    *)
        echo "Usage: media_osd.sh {vol_up|vol_down|vol_mute|mic_mute|bright_up|bright_down}" >&2
        exit 1
        ;;
esac
