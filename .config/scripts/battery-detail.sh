#!/usr/bin/env bash
# =============================================================================
# battery-detail.sh — Parse upower battery info into key=value pairs
#
# Called by shell.qml every 30s. Outputs:
#   tte=3 hours 12 minutes     (time to empty)
#   ttf=1 hour 5 minutes       (time to full, when charging)
#   rate=12.5                   (energy-rate in watts)
#   efull=72.3                  (energy-full in Wh)
#   edesign=80.0                (energy-full-design in Wh)
#
# Replaces duplicate inline awk in AllPage.qml + BatteryPage.qml
# =============================================================================

BAT=$(upower -e 2>/dev/null | /usr/bin/grep BAT | head -1)
[[ -z "$BAT" ]] && exit 0

upower -i "$BAT" 2>/dev/null | awk -F: '
    /time to empty/      { gsub(/^ +/,"",$2); print "tte=" $2 }
    /time to full/       { gsub(/^ +/,"",$2); print "ttf=" $2 }
    /energy-rate/        { gsub(/^ +/,"",$2); print "rate=" $2 }
    /energy-full:/       { gsub(/^ +| Wh/,"",$2); print "efull=" $2 }
    /energy-full-design/ { gsub(/^ +| Wh/,"",$2); print "edesign=" $2 }
'
