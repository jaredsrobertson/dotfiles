import QtQuick
import Quickshell
import Quickshell.Io
import "globals"

// System polling that has no D-Bus service: brightness, power profile, PC info
// + net speed (sysinfo.sh), CPU temp, battery detail and warnings, calendar
// rollover. Writes to SystemState. Audio = Sound, network = Net, Bluetooth =
// Bt, notifications = Notifs (globals/).
Item {
    id: root

    // Set true by shell.qml while a menu is open; gates the costly nvidia-smi
    // GPU poll (in sysinfo.sh) so it never runs when nothing displays it.
    property bool menuActive: false
    property bool gpuActive: false   // true only while the PcInfo page is open
    onMenuActiveChanged: if (menuActive) fetchPcInfo.running = true
    onGpuActiveChanged: if (gpuActive) fetchPcInfo.running = true

    // Network speed tracking
    property real _prevRxBytes: -1
    property real _prevTxBytes: -1
    property real _prevNetTimestamp: 0

    // One-time startup fan-out guard
    property bool _started: false

    // Battery notification state
    property int lastNotifiedThreshold: -1
    readonly property int battWarnThreshold: {
        switch (Power.mode) {
            case "max":      return 35;
            case "balanced": return 25;
            default:            return 20;
        }
    }
    readonly property int battCritThreshold: {
        switch (Power.mode) {
            case "max":      return 20;
            case "balanced": return 15;
            default:            return 10;
        }
    }

    // =========================================================================
    // Startup — detect capabilities + interfaces, then fan out all fetches once
    // =========================================================================

    function start() {
        detectCapabilities.running = true;
        _fanOutStartupFetches();
    }

    // Net speed deltas restart when the primary interface changes.
    Connections {
        target: Net
        function onDeviceChanged() {
            root._prevRxBytes = -1; root._prevTxBytes = -1; root._prevNetTimestamp = 0;
            SystemState.netDownSpeed = 0; SystemState.netUpSpeed = 0;
        }
    }

    function _fanOutStartupFetches() {
        if (_started) return;
        _started = true;
        fetchStaticInfo.running = true;
        fetchBrightness.running = true;
        fetchPowerProfile.running = true;
        fetchPcInfo.running = true;
        fetchBattDetail.running = true;
    }

    // --- Capability detection (battery + backlight) ---
    Process {
        id: detectCapabilities
        command: ["bash", "-c",
            "compgen -G '/sys/class/power_supply/BAT*' >/dev/null 2>&1 && echo battery=1 || echo battery=0; " +
            "~/.config/scripts/brightness.sh has && echo backlight=1 || echo backlight=0"]
        stdout: StdioCollector {
            onStreamFinished: {
                let lines = text.trim().split('\n');
                for (let i = 0; i < lines.length; i++) {
                    let l = lines[i].trim();
                    if (l === "battery=1") SystemState.hasBattery = true;
                    else if (l === "battery=0") SystemState.hasBattery = false;
                    else if (l === "backlight=1") SystemState.hasBacklight = true;
                    else if (l === "backlight=0") SystemState.hasBacklight = false;
                }
            }
        }
    }

    // =========================================================================
    // Refresh functions (called by shell.qml IPC handler)
    // =========================================================================

    function refreshBrightness()   { fetchBrightness.running = true }
    function refreshPowerProfile() { fetchPowerProfile.running = true }
    function refreshPcInfo()       { fetchPcInfo.running = true }

    function refreshAll() {
        fetchBrightness.running = true;
        fetchPowerProfile.running = true; fetchPcInfo.running = true;
    }

    // =========================================================================
    // Static Info (once at startup)
    // =========================================================================

    Process {
        id: fetchStaticInfo
        command: ["bash", "-c", "echo kernel=$(uname -r); echo hostname=$(hostname); echo boot_speed=$(systemd-analyze 2>/dev/null | head -1 | sed 's/.*= //'); echo cpu_model=$(sed -n 's/^model name[[:space:]]*: //p' /proc/cpuinfo | head -1 | sed 's/(R)//g;s/(TM)//g;s/  */ /g'); echo gpu_model=$(sed -n 's/^Model:[[:space:]]*//p' /proc/driver/nvidia/gpus/*/information 2>/dev/null | head -1 | sed 's/NVIDIA GeForce //')"]
        stdout: SplitParser {
            onRead: message => {
                let eq = message.indexOf('='); if (eq < 0) return;
                let k = message.substring(0, eq); let v = message.substring(eq + 1);
                if (k === "kernel") SystemState.kernel = v;
                else if (k === "hostname") SystemState.hostname = v;
                else if (k === "boot_speed") SystemState.bootSpeed = v;
                else if (k === "cpu_model") SystemState.cpuModel = v;
                else if (k === "gpu_model") SystemState.gpuModel = v;
            }
        }
    }

    // =========================================================================
    // Brightness (via brightness.sh — backend-agnostic)
    // =========================================================================

    Process {
        id: fetchBrightness; command: [Config.scriptsDir + "/brightness.sh", "get"]
        stdout: SplitParser { onRead: message => { let v = parseInt(message.trim()); if (!isNaN(v)) SystemState.brightness = v; } }
    }
    // Backlight sysfs watcher — only meaningful when a brightnessctl-style
    // backlight exists. Gated on hasBacklight so it never spins on a desktop
    // with no /sys/class/backlight device. Picks the first backlight device
    // dynamically rather than hardcoding nvidia_0.
    Process {
        id: brightnessMonitor
        running: SystemState.hasBacklight
        command: ["bash", "-c",
            "DEV=$(ls /sys/class/backlight/ 2>/dev/null | head -1); " +
            "[ -z \"$DEV\" ] && exit 0; " +
            "exec inotifywait -m -e modify \"/sys/class/backlight/$DEV/brightness\""]
        stdout: SplitParser { onRead: message => { fetchBrightness.running = true } }
    }

    // =========================================================================
    // Power Profile
    // =========================================================================

    Process { id: fetchPowerProfile; command: ["powerprofilesctl", "get"]; stdout: SplitParser { onRead: message => { SystemState.powerProfile = message.trim() } } }

    // =========================================================================
    // PC Info + Network Stats (3s poll)
    // =========================================================================

    Process {
        id: fetchPcInfo
        command: [Config.scriptsDir + "/sysinfo.sh", Net.device].concat(root.gpuActive ? ["gpu"] : [])
        stdout: StdioCollector {
            onStreamFinished: {
                let now = Date.now() / 1000; let newRx = -1; let newTx = -1;
                let lines = text.trim().split('\n');
                for (let i = 0; i < lines.length; i++) {
                    let eq = lines[i].indexOf('='); if (eq < 0) continue;
                    let k = lines[i].substring(0, eq); let v = lines[i].substring(eq + 1);
                    switch (k) {
                        case "cpu_usage": SystemState.cpuUsage = parseInt(v) || 0; break;
                        case "cpu_temp": SystemState.cpuTemp = parseInt(v) || 0; break;
                        case "gpu_asleep": SystemState.gpuAsleep = v === "1"; break;
                        case "gpu_usage": SystemState.gpuUsage = parseInt(v) || 0; break;
                        case "gpu_temp": SystemState.gpuTemp = parseInt(v) || 0; break;
                        case "gpu_mem_used": SystemState.gpuMemUsed = parseInt(v) || 0; break;
                        case "gpu_mem_total": SystemState.gpuMemTotal = parseInt(v) || 0; break;
                        case "ram_used": SystemState.ramUsed = parseInt(v) || 0; break;
                        case "ram_total": SystemState.ramTotal = parseInt(v) || 0; break;
                        case "disk_used": SystemState.diskUsed = parseInt(v) || 0; break;
                        case "disk_total": SystemState.diskTotal = parseInt(v) || 0; break;
                        case "uptime": SystemState.uptime = v; break;
                        case "net_rx_bytes": newRx = parseFloat(v) || 0; break;
                        case "net_tx_bytes": newTx = parseFloat(v) || 0; break;
                    }
                }
                if (newRx >= 0 && newTx >= 0 && _prevRxBytes >= 0 && _prevNetTimestamp > 0) {
                    let dt = now - _prevNetTimestamp;
                    if (dt > 0) { let rxD = newRx - _prevRxBytes; let txD = newTx - _prevTxBytes; if (rxD >= 0 && txD >= 0) { SystemState.netDownSpeed = rxD / dt; SystemState.netUpSpeed = txD / dt; } }
                }
                if (newRx >= 0) { _prevRxBytes = newRx; _prevTxBytes = newTx; _prevNetTimestamp = now; }
            }
        }
    }
    // Full PC info polls only while a menu is open (3s).
    Timer { id: pcInfoTimer; interval: 3000; running: root.menuActive; repeat: true; onTriggered: fetchPcInfo.running = true }

    // Cheap CPU-temp-only poll keeps the bar glyph color current at idle
    // (~1ms vs the full sysinfo.sh). Fires immediately so the bar has a temp
    // at boot.
    Process {
        id: fetchCpuTemp; command: [Config.scriptsDir + "/cpu-temp.sh"]
        stdout: SplitParser { onRead: message => { let v = parseInt(message.trim()); if (!isNaN(v)) SystemState.cpuTemp = v; } }
    }
    Timer { id: cpuTempTimer; interval: 30000; running: true; repeat: true; triggeredOnStart: true; onTriggered: fetchCpuTemp.running = true }

    // =========================================================================
    // Battery Detail (30s poll) — gated on hasBattery
    // =========================================================================

    Process {
        id: fetchBattDetail; command: [Config.scriptsDir + "/battery-detail.sh"]
        stdout: StdioCollector {
            onStreamFinished: {
                let tte = "", ttf = "", rate = "", efull = "", edesign = "";
                let lines = text.trim().split('\n');
                for (let i = 0; i < lines.length; i++) {
                    let eq = lines[i].indexOf('='); if (eq < 0) continue;
                    let k = lines[i].substring(0, eq); let v = lines[i].substring(eq + 1).trim();
                    if (k === "tte") tte = v; else if (k === "ttf") ttf = v;
                    else if (k === "rate") rate = v; else if (k === "efull") efull = v;
                    else if (k === "edesign") edesign = v;
                }
                SystemState.battTimeRemaining = SystemState.isCharging ? (ttf || "") : (tte || "");
                if (rate) { let w = parseFloat(rate); SystemState.battPowerDraw = w > 0 ? w.toFixed(1) + " W" : ""; } else SystemState.battPowerDraw = "";
                if (efull && edesign) { let full = parseFloat(efull); let design = parseFloat(edesign); if (design > 0) { SystemState.battHealthPercent = Math.round(full / design * 100); SystemState.battEnergyFull = full.toFixed(1); SystemState.battEnergyDesign = design.toFixed(1); } }
            }
        }
    }
    Timer { interval: 30000; running: SystemState.hasBattery; repeat: true; onTriggered: fetchBattDetail.running = true }

    // =========================================================================
    // Battery Notifications + Calendar Midnight Refresh (60s)
    // The 60s timer always runs (calendar refresh is host-agnostic); only the
    // battery-notification block inside is guarded on hasBattery.
    // =========================================================================

    Timer {
        interval: 60000; running: true; repeat: true
        onTriggered: {
            if (SystemState.hasBattery) {
                let level = SystemState.battPercent;
                if (SystemState.isCharging || level > battWarnThreshold) { lastNotifiedThreshold = -1; }
                else if (level > 0 && level <= battCritThreshold && lastNotifiedThreshold !== battCritThreshold) {
                    batteryNotify.command = ["notify-send", "--urgency=critical", "--app-name=Battery", "Battery Critical", level + "% remaining (" + Power.mode + ")"];
                    batteryNotify.running = true; lastNotifiedThreshold = battCritThreshold;
                } else if (level > battCritThreshold && level <= battWarnThreshold && lastNotifiedThreshold !== battWarnThreshold) {
                    batteryNotify.command = ["notify-send", "--app-name=Battery", "Battery Low", level + "% remaining (" + Power.mode + ")"];
                    batteryNotify.running = true; lastNotifiedThreshold = battWarnThreshold;
                }
            }
            let now = new Date();
            if (now.getDate() !== SystemState.todayDate || now.getMonth() + 1 !== SystemState.todayMonth) SystemState.refreshToday();
        }
    }
    Process { id: batteryNotify }

}
