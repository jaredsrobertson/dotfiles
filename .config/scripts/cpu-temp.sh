#!/usr/bin/env bash
# =============================================================================
# cpu-temp.sh — single hwmon CPU-temp read for the bar glyph color.
#
# ~1ms. Replaces the full sysinfo.sh idle poll (which spawned CPU/RAM/disk/net/
# uptime work every 30s just to keep one glyph's color current). The full
# sysinfo.sh now runs only while a menu is open.
#
# Source priority (mirrors sysinfo.sh): k10temp Tccd1 -> coretemp -> thermal_zone0
# Output: a single integer (degrees C), or nothing if no sensor found.
# =============================================================================
cpu_temp=""
for _hwmon in /sys/class/hwmon/hwmon*/; do
    [[ -f "${_hwmon}name" ]] || continue
    hwname="$(cat "${_hwmon}name" 2>/dev/null)"

    if [[ "$hwname" == "k10temp" ]]; then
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
if [[ -z "$cpu_temp" && -f /sys/class/thermal/thermal_zone0/temp ]]; then
    cpu_temp=$(( $(cat /sys/class/thermal/thermal_zone0/temp) / 1000 ))
fi
[[ -n "$cpu_temp" ]] && echo "$cpu_temp"
