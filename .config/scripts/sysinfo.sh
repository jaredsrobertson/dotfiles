#!/usr/bin/env bash
# =============================================================================
# sysinfo.sh — Collect system info for QuickShell PcInfoPage + WifiPage
#
# Outputs key=value pairs, polled by shell.qml Timer (3s).
# Designed for CachyOS + Nvidia (RTX 4070 Laptop).
#
# Usage: sysinfo.sh [wifi_device]
#   wifi_device: optional, e.g. "wlan0" — passed by shell.qml to avoid
#                re-detecting every poll. If omitted, network stats are skipped.
#
# Optimizations:
#   - CPU delta via state file (no sleep 0.2)
#   - GPU temp from sysfs (instant, no nvidia-smi for temp)
#   - WiFi device passed as argument (no nmcli re-detection)
#   - kernel/hostname fetched once at startup by shell.qml (not here)
#   - Uptime calculated from /proc/uptime (no process spawn)
# =============================================================================

PREV_STAT="/tmp/sysinfo-cpu-prev"

# --- CPU usage (state-file delta — no sleep) ---
read -r _ u n s i w q st _ < /proc/stat
busy=$((u + n + s + w + q + st))
total=$((busy + i))

if [[ -f "$PREV_STAT" ]]; then
    read -r pb pt < "$PREV_STAT"
    dt=$((total - pt))
    if (( dt > 0 )); then
        echo "cpu_usage=$(( (busy - pb) * 100 / dt ))"
    else
        echo "cpu_usage=0"
    fi
else
    # First poll after boot — no previous data
    echo "cpu_usage=0"
fi
echo "$busy $total" > "$PREV_STAT"

# --- CPU temp (thermal_zone0 = package temp on Intel) ---
if [[ -f /sys/class/thermal/thermal_zone0/temp ]]; then
    echo "cpu_temp=$(( $(cat /sys/class/thermal/thermal_zone0/temp) / 1000 ))"
fi

# --- GPU temp (sysfs — instant, no process spawn) ---
for _hwmon in /sys/class/hwmon/hwmon*/; do
    if [[ -f "${_hwmon}name" && "$(cat "${_hwmon}name")" == "nvidia" && -f "${_hwmon}temp1_input" ]]; then
        echo "gpu_temp=$(( $(cat "${_hwmon}temp1_input") / 1000 ))"
        break
    fi
done

# --- GPU utilization + VRAM (nvidia-smi — no sysfs alternative) ---
if command -v nvidia-smi &>/dev/null; then
    GPU_LINE=$(nvidia-smi --query-gpu=utilization.gpu,memory.used,memory.total --format=csv,noheader,nounits 2>/dev/null)
    if [[ -n "$GPU_LINE" ]]; then
        IFS=', ' read -r gu gmu gmt <<< "$GPU_LINE"
        echo "gpu_usage=${gu// /}"
        echo "gpu_mem_used=${gmu// /}"
        echo "gpu_mem_total=${gmt// /}"
    fi
fi

# --- RAM + Swap (MiB via free) ---
free -m | awk '
    /^Mem:/  { printf "ram_used=%d\nram_total=%d\n",  $3, $2 }
    /^Swap:/ { printf "swap_used=%d\nswap_total=%d\n", $3, $2 }
'

# --- Disk (root partition, GiB) ---
df -BG / | awk 'NR==2 { gsub("G",""); printf "disk_used=%d\ndisk_total=%d\n", $3, $2 }'

# --- Network stats (only if wifi device was passed) ---
WIFI_DEV="${1:-}"
if [[ -n "$WIFI_DEV" ]]; then
    # Raw cumulative byte counters — QML calculates speed from delta between polls
    RX_FILE="/sys/class/net/$WIFI_DEV/statistics/rx_bytes"
    TX_FILE="/sys/class/net/$WIFI_DEV/statistics/tx_bytes"
    [[ -f "$RX_FILE" ]] && echo "net_rx_bytes=$(cat "$RX_FILE")"
    [[ -f "$TX_FILE" ]] && echo "net_tx_bytes=$(cat "$TX_FILE")"

    # Gateway
    GW=$(ip route show default dev "$WIFI_DEV" 2>/dev/null | awk '{print $3; exit}')
    [[ -n "$GW" ]] && echo "net_gateway=$GW"

    # DNS servers (from resolvectl, fall back to resolv.conf)
    DNS=""
    if command -v resolvectl &>/dev/null; then
        DNS=$(resolvectl dns "$WIFI_DEV" 2>/dev/null | sed 's/.*: //' | tr ' ' ', ' | sed 's/,$//')
    fi
    if [[ -z "$DNS" ]]; then
        DNS=$(awk '/^nameserver/ {printf "%s, ", $2}' /etc/resolv.conf 2>/dev/null | sed 's/, $//')
    fi
    [[ -n "$DNS" ]] && echo "net_dns=$DNS"

    # WiFi frequency + band + link speed via iw
    IW_OUT=$(iw dev "$WIFI_DEV" link 2>/dev/null)
    if [[ -n "$IW_OUT" ]]; then
        FREQ=$(echo "$IW_OUT" | awk '/freq:/ {print $2; exit}')
        if [[ -n "$FREQ" ]]; then
            echo "net_freq=$FREQ"
            if (( FREQ >= 5925 )); then
                echo "net_band=6 GHz"
            elif (( FREQ >= 5000 )); then
                echo "net_band=5 GHz"
            elif (( FREQ >= 2400 )); then
                echo "net_band=2.4 GHz"
            fi
        fi
        LINK_SPEED=$(echo "$IW_OUT" | awk '/tx bitrate:/ {print $3 " " $4; exit}')
        [[ -n "$LINK_SPEED" ]] && echo "net_link_speed=$LINK_SPEED"
    fi
fi

# --- Uptime (calculated from /proc/uptime — no process spawn) ---
read -r up _ < /proc/uptime
up=${up%.*}
days=$((up / 86400))
hours=$(( (up % 86400) / 3600 ))
mins=$(( (up % 3600) / 60 ))
printf "uptime="
(( days > 0 )) && printf "%d days, " "$days"
(( hours > 0 )) && printf "%d hours, " "$hours"
printf "%d minutes\n" "$mins"
