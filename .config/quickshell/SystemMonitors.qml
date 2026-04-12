import QtQuick
import Quickshell
import Quickshell.Io
import "globals"

// All system monitoring processes and timers extracted from shell.qml.
// Writes to SystemState singleton. Refresh functions exposed for IPC calls.
Item {
    id: root

    // Network speed tracking
    property real _prevRxBytes: -1
    property real _prevTxBytes: -1
    property real _prevNetTimestamp: 0

    // Media art tracking
    property string _lastMediaUri: ""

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
    // Startup — detect WiFi device, then trigger all fetches
    // =========================================================================

    function start() {
        detectWifiDevice.running = true;
    }

    Process {
        id: detectWifiDevice
        command: ["bash", "-c", "nmcli -t -f TYPE,DEVICE device 2>/dev/null | grep '^wifi:' | head -1 | cut -d: -f2"]
        stdout: SplitParser {
            onRead: message => {
                let dev = message.trim();
                if (dev !== "") SystemState.wifiDevice = dev;
                fetchStaticInfo.running = true;
                fetchVolume.running = true;
                fetchMicVolume.running = true;
                fetchBrightness.running = true;
                fetchWifiInfo.running = true;
                fetchPowerProfile.running = true;
                fetchNotifications.running = true;
                fetchTrayItems.running = true;
                fetchPcInfo.running = true;
                fetchBtState.running = true;
                fetchBattDetail.running = true;
                fetchMediaStatus.running = true;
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
    function refreshNotifications(){ fetchNotifications.running = true }
    function refreshTray()         { fetchTrayItems.running = true }
    function refreshPcInfo()       { fetchPcInfo.running = true }
    function refreshBluetooth()    { fetchBtState.running = true }
    function refreshMedia()        { fetchMediaStatus.running = true }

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
        stdout: SplitParser { onRead: message => { if (message.includes("sink")) fetchVolume.running = true; if (message.includes("source")) fetchMicVolume.running = true; } }
    }

    // =========================================================================
    // Brightness
    // =========================================================================

    Process {
        id: fetchBrightness; command: ["brightnessctl", "-m", "-d", "nvidia_0"]
        stdout: SplitParser { onRead: message => { let parts = message.trim().split(","); if (parts.length >= 4) SystemState.brightness = parseInt(parts[3].replace("%", "")); } }
    }
    Process {
        id: brightnessMonitor; command: ["inotifywait", "-m", "-e", "modify", "/sys/class/backlight/nvidia_0/brightness"]; running: true
        stdout: SplitParser { onRead: message => { fetchBrightness.running = true } }
    }

    // =========================================================================
    // Network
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
                if (SystemState.wifiState === "disconnected") { SystemState.wifiSsid = ""; SystemState.wifiSignal = ""; SystemState.localIp = ""; SystemState.netDownSpeed = 0; SystemState.netUpSpeed = 0; _prevRxBytes = -1; _prevTxBytes = -1; _prevNetTimestamp = 0; }
            }
        }
    }
    Timer { id: networkDebounce; interval: 500; repeat: false; onTriggered: fetchWifiInfo.running = true }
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
    // Notifications + Tray
    // =========================================================================

    Process {
        id: fetchNotifications; command: ["cat", "/tmp/notification-history.json"]
        stdout: StdioCollector { onStreamFinished: { try { SystemState.notifications = JSON.parse(text).slice(-25).reverse(); } catch (e) { SystemState.notifications = []; } } }
        onExited: function(ec) { if (ec !== 0) SystemState.notifications = []; }
    }

    Process {
        id: fetchTrayItems; command: ["cat", "/tmp/systray-items.json"]
        stdout: StdioCollector { onStreamFinished: { try { SystemState.trayItems = JSON.parse(text); } catch (e) { SystemState.trayItems = []; } } }
        onExited: function(ec) { if (ec !== 0) SystemState.trayItems = []; }
    }
    Process {
        id: trayMonitor; running: true
        command: ["bash", "-c", "inotifywait -m -e moved_to --format '%f' /tmp/ 2>/dev/null | while IFS= read -r f; do [ \"$f\" = 'systray-items.json' ] && echo update; done"]
        stdout: SplitParser { onRead: message => { fetchTrayItems.running = true } }
    }
    Timer { id: trayStartupPoll; interval: 3000; repeat: true; running: true; property int _polls: 0; onTriggered: { fetchTrayItems.running = true; _polls++; if (_polls >= 5) running = false; } }

    // =========================================================================
    // PC Info + Network Stats (3s poll)
    // =========================================================================

    Process {
        id: fetchPcInfo
        command: ["bash", "-c", "~/.config/scripts/sysinfo.sh " + SystemState.wifiDevice]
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
                        case "swap_used": SystemState.swapUsed = parseInt(v) || 0; break;
                        case "swap_total": SystemState.swapTotal = parseInt(v) || 0; break;
                        case "disk_used": SystemState.diskUsed = parseInt(v) || 0; break;
                        case "disk_total": SystemState.diskTotal = parseInt(v) || 0; break;
                        case "uptime": SystemState.uptime = v; break;
                        case "net_rx_bytes": newRx = parseFloat(v) || 0; break;
                        case "net_tx_bytes": newTx = parseFloat(v) || 0; break;
                        case "net_gateway": SystemState.netGateway = v; break;
                        case "net_dns": SystemState.netDns = v; break;
                        case "net_band": SystemState.netBand = v; break;
                        case "net_freq": SystemState.netFreq = parseInt(v) || 0; break;
                        case "net_link_speed": SystemState.netLinkSpeed = v; break;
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
    Timer { id: pcInfoTimer; interval: 3000; running: true; repeat: true; onTriggered: fetchPcInfo.running = true }

    // =========================================================================
    // Media (Mopidy via mpc + mopidy-helper.py)
    // =========================================================================

    Process {
        id: fetchMediaStatus
        command: ["bash", "-c", "python3 $HOME/.config/scripts/mopidy-helper.py status"]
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
        onExited: function(ec) { if (ec !== 0) { SystemState.mediaState = "stopped"; root._lastMediaUri = ""; } }
    }

    Process { id: fetchAlbumArt; stdout: StdioCollector { onStreamFinished: { let url = text.trim(); if (url) SystemState.mediaArtUrl = url; } } }

    Process {
        id: mpcIdleloop; command: ["mpc", "idleloop", "player", "mixer", "options", "playlist"]; running: true
        stdout: SplitParser { onRead: message => { fetchMediaStatus.running = true } }
        onExited: function() { mpcIdleRetry.start(); }
    }
    Timer { id: mpcIdleRetry; interval: 5000; repeat: false; onTriggered: mpcIdleloop.running = true }
    Timer { id: mediaPositionTimer; interval: 1000; running: SystemState.mediaState === "playing"; repeat: true; onTriggered: { if (SystemState.mediaPosition < SystemState.mediaDuration) SystemState.mediaPosition++; } }
    Timer { id: mediaFullSync; interval: 10000; running: SystemState.mediaState === "playing"; repeat: true; onTriggered: fetchMediaStatus.running = true }

    // =========================================================================
    // Battery Detail (30s poll)
    // =========================================================================

    Process {
        id: fetchBattDetail; command: ["bash", "-c", "~/.config/scripts/battery-detail.sh"]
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
    Timer { interval: 30000; running: true; repeat: true; onTriggered: fetchBattDetail.running = true }

    // =========================================================================
    // Battery Notifications + Calendar Midnight Refresh (60s)
    // =========================================================================

    Timer {
        interval: 60000; running: true; repeat: true
        onTriggered: {
            let level = SystemState.battPercent;
            if (SystemState.isCharging || level > battWarnThreshold) { lastNotifiedThreshold = -1; }
            else if (level > 0 && level <= battCritThreshold && lastNotifiedThreshold !== battCritThreshold) {
                batteryNotify.command = ["notify-send", "--urgency=critical", "--app-name=Battery", "Battery Critical", level + "% remaining (" + SystemState.powerProfile + ")"];
                batteryNotify.running = true; lastNotifiedThreshold = battCritThreshold;
            } else if (level > battCritThreshold && level <= battWarnThreshold && lastNotifiedThreshold !== battWarnThreshold) {
                batteryNotify.command = ["notify-send", "--app-name=Battery", "Battery Low", level + "% remaining (" + SystemState.powerProfile + ")"];
                batteryNotify.running = true; lastNotifiedThreshold = battWarnThreshold;
            }
            let now = new Date();
            if (now.getDate() !== SystemState.todayDate || now.getMonth() + 1 !== SystemState.todayMonth) SystemState.refreshToday();
        }
    }
    Process { id: batteryNotify }

    // =========================================================================
    // Live theme reload
    // =========================================================================

    Process {
        id: reloadThemeProcess
        stdout: SplitParser {
            onRead: message => {
                let eq = message.indexOf('='); if (eq < 0) return;
                let k = message.substring(0, eq).trim(); let v = message.substring(eq + 1).trim();
                let map = { "themeName": "themeName", "themeId": "themeId", "bg": "bg", "fg": "fg", "cursor": "cursor", "selection_bg": "selectionBg", "selection_fg": "selectionFg", "accent": "accent", "accent_alt": "accentAlt", "surface0": "surface0", "surface1": "surface1", "surface2": "surface2", "red": "red", "green": "green", "yellow": "yellow", "blue": "blue", "magenta": "magenta", "cyan": "cyan", "orange": "orange" };
                let prop = map[k]; if (prop) Theme[prop] = v;
            }
        }
    }

    function reloadTheme(themeId) {
        reloadThemeProcess.command = ["python3", "-c",
            "import json,os,sys;d=json.load(open(os.path.expanduser('~/.config/themes/'+sys.argv[1]+'.json')));c=d['colors'];print('themeName='+d['name']);print('themeId='+d['id']);[print(k+'='+v) for k,v in c.items()]",
            themeId
        ];
        reloadThemeProcess.running = true;
    }
}
