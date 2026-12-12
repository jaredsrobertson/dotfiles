import QtQuick
import Quickshell
import Quickshell.Io
import "globals"

// All system monitoring processes and timers extracted from shell.qml.
// Writes to SystemState singleton. Refresh functions exposed for IPC calls.
//
// Hardware-agnostic startup sequence:
//   start() -> detectCapabilities (battery/backlight) + detectInterfaces (wifi/eth)
//   detectInterfaces sets primary iface, then the one-time _started guard fans
//   out all the remaining startup fetches exactly once. nmcli monitor re-runs
//   detectInterfaces on change (debounced) WITHOUT re-fanning the startup fetches.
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

    // Media art tracking
    property string _lastMediaUri: ""
    property int _idleLoadingPolls: 0

    // One-time startup fan-out guard
    property bool _started: false

    // Battery notification state
    property int lastNotifiedThreshold: -1
    readonly property int battWarnThreshold: {
        switch (SystemState.powerProfile) {
            case "performance": return 35;
            case "balanced":    return 25;
            default:            return 20;
        }
    }
    readonly property int battCritThreshold: {
        switch (SystemState.powerProfile) {
            case "performance": return 20;
            case "balanced":    return 15;
            default:            return 10;
        }
    }

    // =========================================================================
    // Startup — detect capabilities + interfaces, then fan out all fetches once
    // =========================================================================

    function start() {
        detectCapabilities.running = true;
        detectInterfaces.running = true;
    }

    function _fanOutStartupFetches() {
        if (_started) return;
        _started = true;
        fetchStaticInfo.running = true;
        fetchVolume.running = true;
        fetchMicVolume.running = true;
        fetchBrightness.running = true;
        fetchWifiInfo.running = true;
        fetchPowerProfile.running = true;
        fetchPcInfo.running = true;
        fetchBtState.running = true;
        fetchBattDetail.running = true;
        fetchMediaStatus.running = true;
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

    // --- Interface detection (wifi + ethernet, pick primary) ---
    // Primary rule: a connected ethernet wins; else wifi; else none.
    // Always records wifiDevice (even when eth is primary) so the WiFi panel
    // scan still works on a machine that has both.
    Process {
        id: detectInterfaces
        command: ["bash", "-c",
            "nmcli -t -f TYPE,DEVICE,STATE device 2>/dev/null"]
        stdout: StdioCollector {
            onStreamFinished: {
                let wifiDev = "", ethDev = "", ethState = "", ethConnected = false, wifiConnected = false;
                let lines = text.trim().split('\n');
                for (let i = 0; i < lines.length; i++) {
                    let parts = lines[i].split(':');
                    if (parts.length < 3) continue;
                    let type = parts[0], dev = parts[1], state = parts[2];
                    let conn = (state.indexOf("connected") >= 0 && state.indexOf("disconnected") < 0);
                    if (type === "wifi" && wifiDev === "") {
                        wifiDev = dev;
                        if (conn) wifiConnected = true;
                    } else if (type === "ethernet" && ethDev === "") {
                        ethDev = dev;
                        ethState = conn ? "connected" : "disconnected";
                        if (conn) ethConnected = true;
                    }
                }
                if (wifiDev !== "") SystemState.wifiDevice = wifiDev;
                SystemState.ethDevice = ethDev;
                SystemState.ethState = ethState;

                // Primary: connected ethernet > wifi > none
                let prevDevice = SystemState.netDevice;
                if (ethConnected) {
                    SystemState.primaryNet = "eth";
                    SystemState.netDevice = ethDev;
                } else if (wifiDev !== "") {
                    SystemState.primaryNet = "wifi";
                    SystemState.netDevice = wifiDev;
                } else {
                    SystemState.primaryNet = "none";
                    SystemState.netDevice = "";
                }

                // Reset speed delta tracking if the primary interface changed
                if (SystemState.netDevice !== prevDevice) {
                    _prevRxBytes = -1; _prevTxBytes = -1; _prevNetTimestamp = 0;
                    SystemState.netDownSpeed = 0; SystemState.netUpSpeed = 0;
                }

                // Fan out the rest of startup exactly once
                _fanOutStartupFetches();
            }
        }
    }

    // =========================================================================
    // Refresh functions (called by shell.qml IPC handler)
    // =========================================================================

    function refreshVolume()       { fetchVolume.running = true }
    function refreshMic()          { fetchMicVolume.running = true }
    function refreshBrightness()   { fetchBrightness.running = true }
    function refreshWifi()         { fetchWifiInfo.running = true }
    function refreshPowerProfile() { fetchPowerProfile.running = true }
    function refreshNotifications(){ notificationsFile.reload() }
    function refreshPcInfo()       { fetchPcInfo.running = true }
    function refreshBluetooth()    { fetchBtState.running = true }
    function refreshMedia()        { requestMediaStatus() }

    function refreshAll() {
        fetchVolume.running = true; fetchMicVolume.running = true;
        fetchBrightness.running = true; fetchWifiInfo.running = true;
        fetchPowerProfile.running = true; fetchPcInfo.running = true;
    }

    // =========================================================================
    // Static Info (once at startup)
    // =========================================================================

    Process {
        id: fetchStaticInfo
        command: ["bash", "-c", "echo kernel=$(uname -r); echo hostname=$(hostname); echo boot_speed=$(systemd-analyze 2>/dev/null | head -1 | sed 's/.*= //'); echo cpu_model=$(sed -n 's/^model name[[:space:]]*: //p' /proc/cpuinfo | head -1 | sed 's/(R)//g;s/(TM)//g;s/  */ /g'); echo gpu_model=$(nvidia-smi --query-gpu=name --format=csv,noheader,nounits 2>/dev/null | sed 's/NVIDIA GeForce //')"]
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
    // Audio
    // =========================================================================

    Process {
        id: fetchVolume; command: ["wpctl", "get-volume", "@DEFAULT_AUDIO_SINK@"]
        stdout: SplitParser { onRead: message => { let parts = message.trim().split(" "); if (parts.length >= 2) SystemState.volume = Math.round(parseFloat(parts[1]) * 100); SystemState.isMuted = message.includes("[MUTED]"); } }
    }
    Process {
        id: fetchMicVolume; command: ["wpctl", "get-volume", "@DEFAULT_AUDIO_SOURCE@"]
        stdout: SplitParser { onRead: message => { let parts = message.trim().split(" "); if (parts.length >= 2) SystemState.micVolume = Math.round(parseFloat(parts[1]) * 100); SystemState.isMicMuted = message.includes("[MUTED]"); } }
    }
    Process {
        id: audioMonitor; command: ["pactl", "subscribe"]; running: true
        stdout: SplitParser { onRead: message => { if (message.includes("sink")) volDebounce.restart(); if (message.includes("source")) micDebounce.restart(); } }
    }
    Timer { id: volDebounce; interval: 80; repeat: false; onTriggered: fetchVolume.running = true }
    Timer { id: micDebounce; interval: 80; repeat: false; onTriggered: fetchMicVolume.running = true }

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
    // Network — connection detail for the primary interface
    // =========================================================================

    Process {
        id: fetchWifiInfo
        command: ["bash", "-c", "DEV=" + SystemState.wifiDevice + "; nmcli -t -f GENERAL.STATE,GENERAL.CONNECTION device show $DEV 2>/dev/null; echo '---SECTION---'; nmcli -t -f SIGNAL,ACTIVE device wifi list ifname $DEV 2>/dev/null | grep ':yes$' | cut -d: -f1 | head -1; echo '---SECTION---'; ip -4 -o addr show $DEV 2>/dev/null | awk '{print $4}' | cut -d/ -f1; echo '---SECTION---'; nmcli -t radio wifi"]
        stdout: StdioCollector {
            onStreamFinished: {
                let sections = text.split('---SECTION---');
                if (sections.length > 0) {
                    let lines = sections[0].trim().split('\n');
                    for (let i = 0; i < lines.length; i++) {
                        let l = lines[i].trim();
                        if (l.startsWith("GENERAL.STATE:")) { let sv = l.split(":").slice(1).join(":"); SystemState.wifiState = (sv.includes("connected") && !sv.includes("disconnected")) ? "connected" : "disconnected"; }
                        if (l.startsWith("GENERAL.CONNECTION:")) { let s = l.split(":").slice(1).join(":").trim(); if (s && s !== "--") SystemState.wifiSsid = s; else if (s === "--") SystemState.wifiSsid = ""; }
                    }
                }
                if (sections.length > 1) { let sig = sections[1].trim(); if (sig) SystemState.wifiSignal = sig; }
                if (sections.length > 2) { let ip = sections[2].trim(); if (ip) SystemState.localIp = ip; }
                if (sections.length > 3) { let radio = sections[3].trim(); if (radio) SystemState.isRadioEnabled = (radio === "enabled"); }
                if (SystemState.wifiState === "disconnected") { SystemState.wifiSsid = ""; SystemState.wifiSignal = ""; SystemState.localIp = ""; if (SystemState.primaryNet === "wifi") { SystemState.netDownSpeed = 0; SystemState.netUpSpeed = 0; _prevRxBytes = -1; _prevTxBytes = -1; _prevNetTimestamp = 0; } }
            }
        }
    }
    // nmcli monitor re-runs interface detection (debounced) so the primary
    // interface + glyph stay correct when a cable is plugged/unplugged or wifi
    // connects. detectInterfaces is idempotent and does NOT re-fan startup.
    Timer { id: networkDebounce; interval: 500; repeat: false; onTriggered: { detectInterfaces.running = true; fetchWifiInfo.running = true; } }
    Process { id: networkMonitor; command: ["nmcli", "monitor"]; running: true; stdout: SplitParser { onRead: message => { networkDebounce.restart() } } }

    // =========================================================================
    // Power Profile + Bluetooth
    // =========================================================================

    Process { id: fetchPowerProfile; command: ["powerprofilesctl", "get"]; stdout: SplitParser { onRead: message => { SystemState.powerProfile = message.trim() } } }
    Process {
        id: fetchBtState
        command: ["bluetoothctl", "show"]
        stdout: StdioCollector {
            onStreamFinished: { SystemState.btPowered = text.includes("Powered: yes"); }
        }
        onExited: function(ec) { if (ec !== 0) SystemState.btPowered = false; }
    }

    // =========================================================================
    // Notifications
    // =========================================================================

    // notification-logger.py writes its JSON atomically (tmp + rename). FileView
    // watches the file and its directory, so a rename-replace or first creation
    // fires fileChanged -> reload. (System tray is native: SystemTray service.)
    // A failed parse keeps the previous value rather than blanking the UI.
    FileView {
        id: notificationsFile
        path: "/tmp/notification-history.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: { try { SystemState.notifications = JSON.parse(text()).slice(-25).reverse(); } catch (e) {} }
        onLoadFailed: SystemState.notifications = []
    }

    // =========================================================================
    // PC Info + Network Stats (3s poll)
    // =========================================================================

    Process {
        id: fetchPcInfo
        command: ["bash", "-c", "~/.config/scripts/sysinfo.sh '" + SystemState.netDevice + "'" + (root.gpuActive ? " gpu" : "")]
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
    // Media (Mopidy via mpc + mopidy-helper.py)
    // =========================================================================

    Process {
        id: fetchMediaStatus
        command: ["python3", Config.scriptsDir + "/mopidy-helper.py", "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    let data = JSON.parse(text);
                    SystemState.mediaState = data.state || "stopped";
                    SystemState.mediaTitle = data.title || ""; SystemState.mediaArtist = data.artist || "";
                    SystemState.mediaAlbum = data.album || ""; SystemState.mediaUri = data.uri || "";
                    SystemState.mediaPosition = data.position || 0; SystemState.mediaDuration = data.duration || 0;
                    SystemState.mediaShuffle = data.shuffle || false; SystemState.mediaRepeat = data.repeat || false;
                    SystemState.mediaSingle = data.single || false;
                    // Loading ends when the backend reports real playback; a
                    // "stopped" answer right after a click is left to the guard
                    // timer (the request may simply not have landed yet).
                    if (data.loading === true) { SystemState.mediaLoading = true; root._idleLoadingPolls = 0; }
                    else if (SystemState.mediaState === "playing") { SystemState.mediaLoading = false; root._idleLoadingPolls = 0; }
                    else if (SystemState.mediaLoading && ++root._idleLoadingPolls >= 6) {
                        // ~6s of "stopped" after a play request: it failed, stop spinning
                        SystemState.mediaLoading = false; root._idleLoadingPolls = 0;
                    }
                    if (data.loading === true && !data.art_url) SystemState.mediaArtUrl = "";
                    let newUri = data.uri || ""; let artUrl = data.art_url || "";
                    if (artUrl) { SystemState.mediaArtUrl = artUrl; }
                    else if (newUri && newUri !== _lastMediaUri) {
                        SystemState.mediaArtUrl = "";
                        fetchAlbumArt.command = ["python3", Config.scriptsDir + "/mopidy-helper.py", "art", newUri];
                        fetchAlbumArt.running = true;
                    }
                    if (newUri) _lastMediaUri = newUri;
                } catch (e) { SystemState.mediaState = "stopped"; root._lastMediaUri = ""; }
            }
        }
        onExited: function(ec) {
            if (ec !== 0) { SystemState.mediaState = "stopped"; root._lastMediaUri = ""; }
            if (root._mediaStatusPending) { root._mediaStatusPending = false; root.requestMediaStatus(); }
        }
    }

    // Status requests are batched: one click fires refreshMedia, the mpc
    // idleloop and the playerctl follower within a few ms, and each fetch is a
    // Python start. Triggers inside 60 ms become one run; a trigger landing
    // mid-fetch queues exactly one re-run (running=true on a running Process
    // is a no-op, which used to drop that update).
    property bool _mediaStatusPending: false
    // start(), not restart(): a burst of triggers can't keep pushing it back.
    function requestMediaStatus() { if (!mediaStatusBatch.running) mediaStatusBatch.start() }
    Timer {
        id: mediaStatusBatch; interval: 60; repeat: false
        onTriggered: {
            if (fetchMediaStatus.running) root._mediaStatusPending = true;
            else fetchMediaStatus.running = true;
        }
    }

    Process { id: fetchAlbumArt; stdout: StdioCollector { onStreamFinished: { let url = text.trim(); if (url) SystemState.mediaArtUrl = url; } } }

    Process {
        id: mpcIdleloop; command: ["mpc", "idleloop", "player", "mixer", "options", "playlist"]; running: true
        stdout: SplitParser { onRead: message => { root.requestMediaStatus() } }
        onExited: function() { mpcIdleRetry.start(); }
    }
    Timer { id: mpcIdleRetry; interval: 5000; repeat: false; onTriggered: mpcIdleloop.running = true }
    // Official Spotify client (the Spotify audio engine): refresh on track / state change.
    Process {
        id: spotifyFollow; running: true
        command: ["playerctl", "-p", "spotify", "-F", "metadata", "--format", "{{status}} {{mpris:trackid}} {{shuffle}} {{loop}}"]
        stdout: SplitParser { onRead: message => { root.requestMediaStatus() } }
        onExited: function() { spotifyFollowRetry.start(); }
    }
    Timer { id: spotifyFollowRetry; interval: 5000; repeat: false; onTriggered: spotifyFollow.running = true }
    Timer { id: mediaPositionTimer; interval: 1000; running: SystemState.mediaState === "playing"; repeat: true; onTriggered: { if (SystemState.mediaPosition < SystemState.mediaDuration) SystemState.mediaPosition++; } }
    // While something is loading: poll every second, give up after 30s.
    Timer { id: mediaLoadingPoll; interval: 1000; repeat: true; running: SystemState.mediaLoading; onTriggered: root.requestMediaStatus() }
    Timer { id: mediaLoadingGuard; interval: 30000; repeat: false; running: SystemState.mediaLoading; onTriggered: SystemState.mediaLoading = false }
    Timer { id: mediaFullSync; interval: 10000; running: SystemState.mediaState === "playing"; repeat: true; onTriggered: root.requestMediaStatus() }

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
                    batteryNotify.command = ["notify-send", "--urgency=critical", "--app-name=Battery", "Battery Critical", level + "% remaining (" + SystemState.powerProfile + ")"];
                    batteryNotify.running = true; lastNotifiedThreshold = battCritThreshold;
                } else if (level > battCritThreshold && level <= battWarnThreshold && lastNotifiedThreshold !== battWarnThreshold) {
                    batteryNotify.command = ["notify-send", "--app-name=Battery", "Battery Low", level + "% remaining (" + SystemState.powerProfile + ")"];
                    batteryNotify.running = true; lastNotifiedThreshold = battWarnThreshold;
                }
            }
            let now = new Date();
            if (now.getDate() !== SystemState.todayDate || now.getMonth() + 1 !== SystemState.todayMonth) SystemState.refreshToday();
        }
    }
    Process { id: batteryNotify }

    // =========================================================================
    // Live theme reload
    // =========================================================================

    // theme-switch writes resolved-colors.json (tmp + rename, post --accent
    // override) in the same ~1 ms commit as kitty, wallpaper and Hyprland, so
    // QuickShell follows a file watch instead of an IPC process + jq. All
    // colors are assigned in one JS block, so they land on the same frame.
    // themeSwitching pauses every color Behavior for the switch: everything
    // snaps together instead of easing over 80-250 ms.
    readonly property var _themeKeys: ({
        "themeName": "themeName", "themeId": "themeId", "bg": "bg", "fg": "fg",
        "cursor": "cursor", "selection_bg": "selectionBg", "selection_fg": "selectionFg",
        "accent": "accent", "accent_alt": "accentAlt",
        "surface0": "surface0", "surface1": "surface1", "surface2": "surface2",
        "red": "red", "green": "green", "yellow": "yellow", "blue": "blue",
        "magenta": "magenta", "cyan": "cyan", "orange": "orange"
    })

    FileView {
        id: themeColorsFile
        path: Config.stateDir + "/resolved-colors.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            let c;
            try { c = JSON.parse(text()); } catch (e) { return; }
            if (!c || !c.themeId) return;
            SystemState.themeSwitching = true;
            for (let k in root._themeKeys) {
                if (c[k] !== undefined) Theme[root._themeKeys[k]] = c[k];
            }
            themeSwitchingEnd.restart();
        }
    }
    // Long enough for the new colors to render before hover easing returns.
    Timer { id: themeSwitchingEnd; interval: 300; repeat: false; onTriggered: SystemState.themeSwitching = false }

    // Kept for the IPC entry point (shell.qml reloadTheme); the watch above
    // normally makes this unnecessary.
    function reloadTheme(themeId) { themeColorsFile.reload() }
}
