#!/usr/bin/env bash
# =============================================================================
# sysinfo.sh — Collect system info for QuickShell PcInfoPage + WifiPage
#
# Outputs key=value pairs, polled by SystemMonitors.qml Timer (3s).
# Hardware-agnostic: CPU temp + network interface auto-adapt per machine.
#
# Usage: sysinfo.sh [net_device] [gpu]
#   net_device: optional, e.g. "wlan0" or "enp5s0" — passed by QML (the primary
#               interface). If omitted, network stats are skipped.
#   gpu:        when "gpu", also emit GPU temp/usage/VRAM (nvidia-smi). QML passes
#               it only while a menu is open — nvidia-smi is the one costly call.
#
# CPU temp source, in priority order:
#   1. k10temp  (AMD)   — prefer Tccd1 die label, fall back to Tctl (temp1)
#   2. coretemp (Intel) — Package id 0 (temp1)
#   3. thermal_zone0    — last-resort generic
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
    echo "cpu_usage=0"
fi
echo "$busy $total" > "$PREV_STAT"

# --- CPU temp (auto-detect hwmon: k10temp -> coretemp -> thermal_zone0) ---
cpu_temp=""
for _hwmon in /sys/class/hwmon/hwmon*/; do
    [[ -f "${_hwmon}name" ]] || continue
    hwname="$(cat "${_hwmon}name" 2>/dev/null)"

    if [[ "$hwname" == "k10temp" ]]; then
        # AMD: find Tccd1 by label, else fall back to temp1 (Tctl)
        tccd_input=""
        for _lbl in "${_hwmon}"temp*_label; do
            [[ -f "$_lbl" ]] || continue
            if [[ "$(cat "$_lbl" 2>/dev/null)" == "Tccd1" ]]; then
                tccd_input="${_lbl%_label}_input"
                break
            fi
        done
        if [[ -n "$tccd_input" && -f "$tccd_input" ]]; then
            cpu_temp=$(( $(cat "$tccd_input") / 1000 ))
        elif [[ -f "${_hwmon}temp1_input" ]]; then
            cpu_temp=$(( $(cat "${_hwmon}temp1_input") / 1000 ))
        fi
        break
    elif [[ "$hwname" == "coretemp" && -f "${_hwmon}temp1_input" ]]; then
        cpu_temp=$(( $(cat "${_hwmon}temp1_input") / 1000 ))
        break
    fi
done
# Generic fallback if no recognized hwmon sensor was found
if [[ -z "$cpu_temp" && -f /sys/class/thermal/thermal_zone0/temp ]]; then
    cpu_temp=$(( $(cat /sys/class/thermal/thermal_zone0/temp) / 1000 ))
fi
[[ -n "$cpu_temp" ]] && echo "cpu_temp=$cpu_temp"

# --- GPU (menu-only — nvidia-smi is the single costly call, ~100-200ms) ---
# Gated behind the "gpu" arg, passed by SystemMonitors only while a menu is
# open. The bar keys off CPU temp, so GPU never needs polling at idle.
if [[ "${2:-}" == "gpu" ]]; then
    # AMD GPU (sysfs — instant). Populates iGPU/dGPU stats so the panel works
    # on the AMD desktop and any future AMD card. nvidia block below is a no-op
    # here (hwmon name != nvidia, nvidia-smi absent).
    for _hwmon in /sys/class/hwmon/hwmon*/; do
        [[ -f "${_hwmon}name" && "$(cat "${_hwmon}name" 2>/dev/null)" == "amdgpu" ]] || continue
        [[ -f "${_hwmon}temp1_input" ]] && echo "gpu_temp=$(( $(cat "${_hwmon}temp1_input") / 1000 ))"
        _dev="$(readlink -f "${_hwmon}device" 2>/dev/null)"
        if [[ -n "$_dev" ]]; then
            [[ -f "$_dev/gpu_busy_percent" ]]   && echo "gpu_usage=$(cat "$_dev/gpu_busy_percent")"
            [[ -f "$_dev/mem_info_vram_used" ]]  && echo "gpu_mem_used=$(( $(cat "$_dev/mem_info_vram_used") / 1048576 ))"
            [[ -f "$_dev/mem_info_vram_total" ]] && echo "gpu_mem_total=$(( $(cat "$_dev/mem_info_vram_total") / 1048576 ))"
        fi
        break
    done
    # GPU temp (sysfs — instant; Nvidia hwmon)
    for _hwmon in /sys/class/hwmon/hwmon*/; do
        if [[ -f "${_hwmon}name" && "$(cat "${_hwmon}name")" == "nvidia" && -f "${_hwmon}temp1_input" ]]; then
            echo "gpu_temp=$(( $(cat "${_hwmon}temp1_input") / 1000 ))"
            break
        fi
    done

    # GPU utilization + VRAM (nvidia-smi — no sysfs alternative)
    if command -v nvidia-smi &>/dev/null; then
        GPU_LINE=$(nvidia-smi --query-gpu=utilization.gpu,memory.used,memory.total --format=csv,noheader,nounits 2>/dev/null)
        if [[ -n "$GPU_LINE" ]]; then
            IFS=', ' read -r gu gmu gmt <<< "$GPU_LINE"
            echo "gpu_usage=${gu// /}"
            echo "gpu_mem_used=${gmu// /}"
            echo "gpu_mem_total=${gmt// /}"
        fi
    fi
fi

# --- RAM + Swap (MiB via free) ---
free -m | awk '
    /^Mem:/  { printf "ram_used=%d\nram_total=%d\n",  $3, $2 }
    /^Swap:/ { printf "swap_used=%d\nswap_total=%d\n", $3, $2 }
'

# --- Disk (root partition, GiB) ---
df -BG / | awk 'NR==2 { gsub("G",""); printf "disk_used=%d\ndisk_total=%d\n", $3, $2 }'

# --- Network stats (only if a device was passed) ---
NET_DEV="${1:-}"
if [[ -n "$NET_DEV" ]]; then
    # Raw cumulative byte counters — QML calculates speed from delta between polls
    RX_FILE="/sys/class/net/$NET_DEV/statistics/rx_bytes"
    TX_FILE="/sys/class/net/$NET_DEV/statistics/tx_bytes"
    [[ -f "$RX_FILE" ]] && echo "net_rx_bytes=$(cat "$RX_FILE")"
    [[ -f "$TX_FILE" ]] && echo "net_tx_bytes=$(cat "$TX_FILE")"

    # Gateway
    GW=$(ip route show default dev "$NET_DEV" 2>/dev/null | awk '{print $3; exit}')
    [[ -n "$GW" ]] && echo "net_gateway=$GW"

    # DNS servers (from resolvectl, fall back to resolv.conf)
    DNS=""
    if command -v resolvectl &>/dev/null; then
        DNS=$(resolvectl dns "$NET_DEV" 2>/dev/null | sed 's/.*: //' | tr ' ' ', ' | sed 's/,$//')
    fi
    if [[ -z "$DNS" ]]; then
        DNS=$(awk '/^nameserver/ {printf "%s, ", $2}' /etc/resolv.conf 2>/dev/null | sed 's/, $//')
    fi
    [[ -n "$DNS" ]] && echo "net_dns=$DNS"

    # Detect link type. Wireless interfaces have /sys/class/net/<dev>/wireless
    if [[ -d "/sys/class/net/$NET_DEV/wireless" ]]; then
        # WiFi frequency + band + link speed via iw
        IW_OUT=$(iw dev "$NET_DEV" link 2>/dev/null)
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
    else
        # Wired: link speed from sysfs (Mbit/s), no band/freq
        SPEED_FILE="/sys/class/net/$NET_DEV/speed"
        if [[ -f "$SPEED_FILE" ]]; then
            SP=$(cat "$SPEED_FILE" 2>/dev/null)
            [[ -n "$SP" && "$SP" -gt 0 ]] 2>/dev/null && echo "net_link_speed=$SP MBit/s"
        fi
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
