#!/usr/bin/env bash
# =============================================================================
# screen-record.sh — Toggle screen recording with gpu-screen-recorder
#
# Usage:
#   screen-record.sh region   # Select area to record (or stop if active)
#   screen-record.sh screen   # Record full screen (or stop if active)
# =============================================================================

RECORDING_DIR="$HOME/Videos/Recordings"
PIDFILE="/tmp/gpu-screen-recorder.pid"

mkdir -p "$RECORDING_DIR"

stop_recording() {
    if [[ -f "$PIDFILE" ]]; then
        local pid
        pid=$(cat "$PIDFILE")
        if kill -0 "$pid" 2>/dev/null; then
            kill -INT "$pid"
            # Wait for the process to finish writing
            for i in {1..20}; do
                kill -0 "$pid" 2>/dev/null || break
                sleep 0.1
            done
            # Escalate if still alive
            if kill -0 "$pid" 2>/dev/null; then
                kill -TERM "$pid" 2>/dev/null
                sleep 1
                kill -0 "$pid" 2>/dev/null && kill -KILL "$pid" 2>/dev/null
            fi
            rm -f "$PIDFILE"
            notify-send --app-name="Recording" -t 3000 \
                "󰻃 Recording saved" "$RECORDING_DIR"
            return 0
        fi
        rm -f "$PIDFILE"
    fi
    return 1
}

# If already recording, stop regardless of mode
if stop_recording; then
    exit 0
fi

FILENAME="Recording_$(date '+%Y-%m-%d_%H-%M-%S').mp4"
FILEPATH="$RECORDING_DIR/$FILENAME"

case "${1:-region}" in
    region)
        GEOMETRY=$(slurp 2>/dev/null) || exit 0
        notify-send --app-name="Recording" -t 2000 \
            "󰑊 Recording region" "Press bind again to stop"
        gpu-screen-recorder -w "$GEOMETRY" -f 60 -a default_output -o "$FILEPATH" &
        echo $! > "$PIDFILE"
        disown
        ;;
    screen)
        notify-send --app-name="Recording" -t 2000 \
            "󰑊 Recording screen" "Press bind again to stop"
        gpu-screen-recorder -w screen -f 60 -q ultra -a default_output -o "$FILEPATH" &
        echo $! > "$PIDFILE"
        disown
        ;;
    *)
        echo "Usage: screen-record.sh {region|screen}" >&2
        exit 1
        ;;
esac
