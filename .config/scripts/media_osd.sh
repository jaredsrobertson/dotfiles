#!/usr/bin/env bash
# Hardware action → read new value → pipe to QuickShell IPC
# IPC handlers in shell.qml update both OSD and SystemState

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
        brightnessctl -d nvidia_0 set 5%+
        BRIGHT=$(brightnessctl -m -d nvidia_0 | awk -F, '{print $4}' | tr -d '%')
        quickshell ipc call shell setOsdBrightness "$BRIGHT"
        ;;
    bright_down)
        brightnessctl -d nvidia_0 set 5%-
        BRIGHT=$(brightnessctl -m -d nvidia_0 | awk -F, '{print $4}' | tr -d '%')
        quickshell ipc call shell setOsdBrightness "$BRIGHT"
        ;;
    *)
        echo "Usage: media_osd.sh {vol_up|vol_down|vol_mute|mic_mute|bright_up|bright_down}" >&2
        exit 1
        ;;
esac
