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
#               A runtime-suspended NVIDIA GPU (Hybrid laptop) is not touched:
#               emits gpu_asleep=1 instead, since hwmon/nvidia-smi would wake it.
#
# CPU temp comes from cpu-temp.sh (k10temp -> coretemp -> thermal_zone0).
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

# --- CPU temp (single source of truth: cpu-temp.sh) ---
cpu_temp="$("${BASH_SOURCE[0]%/*}/cpu-temp.sh" 2>/dev/null)"
[[ -n "$cpu_temp" ]] && echo "cpu_temp=$cpu_temp"

# --- GPU (menu-only — nvidia-smi is the single costly call, ~100-200ms) ---
# Gated behind the "gpu" arg, passed by SystemMonitors only while a menu is
# open. The bar keys off CPU temp, so GPU never needs polling at idle.
if [[ "${2:-}" == "gpu" ]]; then
    # NVIDIA display controller's runtime-PM state (bash reads, no spawns).
    _nv_status=""
    for _pci in /sys/bus/pci/devices/*; do
        read -r _v < "$_pci/vendor" 2>/dev/null || continue
        [[ "$_v" == "0x10de" ]] || continue
        read -r _c < "$_pci/class" 2>/dev/null || continue
        [[ "$_c" == 0x03* ]] || continue
        read -r _nv_status < "$_pci/power/runtime_status" 2>/dev/null
        break
    done
    if [[ "$_nv_status" == "suspended" ]]; then
        echo "gpu_asleep=1"
    elif command -v nvidia-smi &>/dev/null; then
        echo "gpu_asleep=0"
        # Nvidia path (desktop 3080 Ti, laptop 4070).
        # Temp from hwmon (instant), util+VRAM from nvidia-smi (no sysfs equiv).
        for _hwmon in /sys/class/hwmon/hwmon*/; do
            if [[ -f "${_hwmon}name" && "$(cat "${_hwmon}name")" == "nvidia" && -f "${_hwmon}temp1_input" ]]; then
                echo "gpu_temp=$(( $(cat "${_hwmon}temp1_input") / 1000 ))"
                break
            fi
        done
        GPU_LINE=$(nvidia-smi --query-gpu=utilization.gpu,memory.used,memory.total --format=csv,noheader,nounits 2>/dev/null)
        if [[ -n "$GPU_LINE" ]]; then
            IFS=', ' read -r gu gmu gmt <<< "$GPU_LINE"
            echo "gpu_usage=${gu// /}"
            echo "gpu_mem_used=${gmu// /}"
            echo "gpu_mem_total=${gmt// /}"
        fi
    else
        # AMD path (future AMD-only machine, or iGPU-only fallback). sysfs, instant.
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
    fi
fi

# --- RAM + Swap (MiB via free) ---
free -m | awk '
    /^Mem:/  { printf "ram_used=%d\nram_total=%d\n",  $3, $2 }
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

    # (net detail — gateway/dns/band/freq/linkspeed — removed: collected but
    #  never rendered by any QuickShell page. rx/tx bytes above feed the
    #  bar's live speed and are kept.)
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
