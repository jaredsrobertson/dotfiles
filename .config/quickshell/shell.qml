import QtQuick
import Quickshell
import Quickshell.Io
import "globals"
import "components/bar"
import "components/menus"
import "components/osd"
import "components/launcher"
import "components/keybinds"
import "components/clipboard"
import "components/themes"
import "components/music"

ShellRoot {
    property bool barVisible: true
    property bool menuVisible: false
    property string menuPage: "all"
    property bool launcherVisible: false
    property string launcherQuery: ""
    property bool keybindsVisible: false
    property bool clipboardVisible: false
    property bool themesVisible: false
    property bool musicVisible: false
    property bool _initialized: false

    // Network speed tracking — previous byte counters + timestamp for delta
    property real _prevRxBytes: -1
    property real _prevTxBytes: -1
    property real _prevNetTimestamp: 0

    // Media art tracking — only fetch art when track URI actually changes
    property string _lastMediaUri: ""

    // Preserve UI state across QuickShell hot-reloads (theme switches write Theme.qml → full reload)
    // NO binding expressions — bindings re-evaluate from defaults during reload and overwrite
    // the restored values. Instead, sync explicitly via onChanged handlers.
    PersistentProperties {
        id: persist
        reloadableId: "shellState"

        property bool pMenuVisible: false
        property string pMenuPage: "all"
        property bool pLauncherVisible: false
        property string pLauncherQuery: ""
        property bool pKeybindsVisible: false
        property bool pClipboardVisible: false
        property bool pThemesVisible: false
        property bool pMusicVisible: false
    }

    onMenuVisibleChanged: { if (_initialized) persist.pMenuVisible = menuVisible }
    onMenuPageChanged: { if (_initialized) persist.pMenuPage = menuPage }
    onLauncherVisibleChanged: { if (_initialized) persist.pLauncherVisible = launcherVisible }
    onLauncherQueryChanged: { if (_initialized) persist.pLauncherQuery = launcherQuery }
    onKeybindsVisibleChanged: { if (_initialized) persist.pKeybindsVisible = keybindsVisible }
    onClipboardVisibleChanged: { if (_initialized) persist.pClipboardVisible = clipboardVisible }
    onThemesVisibleChanged: { if (_initialized) persist.pThemesVisible = themesVisible }
    onMusicVisibleChanged: { if (_initialized) persist.pMusicVisible = musicVisible }

    Component.onCompleted: {
        // Restore persisted state after reload
        menuVisible = persist.pMenuVisible;
        menuPage = persist.pMenuPage;
        if (menuVisible) {
            menu.currentPage = menuPage;
        }
        launcherVisible = persist.pLauncherVisible;
        launcherQuery = persist.pLauncherQuery;
        if (launcherVisible && launcherQuery) {
            launcher.prefill(launcherQuery);
        }
        keybindsVisible = persist.pKeybindsVisible;
        clipboardVisible = persist.pClipboardVisible;
        themesVisible = persist.pThemesVisible;
        musicVisible = persist.pMusicVisible;
        readBarPosition.running = true;
        detectWifiDevice.running = true;
        _initialized = true;
    }

    Bar { visible: barVisible }

    UnifiedMenu {
        id: menu
        visible: menuVisible
    }

    LauncherMenu {
        id: launcher
        visible: launcherVisible
    }

    KeybindsOverlay {
        id: keybindsOverlay
        visible: keybindsVisible
    }

    ClipboardOverlay {
        id: clipboardOverlay
        visible: clipboardVisible
    }

    ThemeOverlay {
        id: themeOverlay
        visible: themesVisible
    }

    MusicMenu {
        id: musicMenu
        visible: musicVisible
    }

    Osd { id: osdPopup }
    Process { id: themeProcess }

    // =========================================================================
    // Persistent State — bar position
    // =========================================================================

    Process {
        id: readBarPosition
        command: ["bash", "-c", "cat $HOME/.local/state/quickshell/bar-position 2>/dev/null || echo top"]
        stdout: SplitParser {
            onRead: message => {
                let pos = message.trim();
                if (pos === "top" || pos === "bottom") Config.barPosition = pos;
            }
        }
    }

    Process {
        id: writeBarPosition
        property string pos: "top"
        command: ["bash", "-c", "mkdir -p $HOME/.local/state/quickshell && echo " + pos + " > $HOME/.local/state/quickshell/bar-position"]
    }

    // =========================================================================
    // Static System Info — fetched once at startup (never changes during session)
    // =========================================================================

    Process {
        id: fetchStaticInfo
        command: ["bash", "-c", "echo kernel=$(uname -r); echo hostname=$(hostname); echo boot_speed=$(systemd-analyze 2>/dev/null | head -1 | sed 's/.*= //'); echo cpu_model=$(sed -n 's/^model name[[:space:]]*: //p' /proc/cpuinfo | head -1 | sed 's/(R)//g;s/(TM)//g;s/  */ /g'); echo gpu_model=$(nvidia-smi --query-gpu=name --format=csv,noheader,nounits 2>/dev/null | sed 's/NVIDIA GeForce //')"]
        stdout: SplitParser {
            onRead: message => {
                let eq = message.indexOf('=');
                if (eq < 0) return;
                let k = message.substring(0, eq);
                let v = message.substring(eq + 1);
                if (k === "kernel") SystemState.kernel = v;
                else if (k === "hostname") SystemState.hostname = v;
                else if (k === "boot_speed") SystemState.bootSpeed = v;
                else if (k === "cpu_model") SystemState.cpuModel = v;
                else if (k === "gpu_model") SystemState.gpuModel = v;
            }
        }
    }

    // =========================================================================
    // Centralized System Monitors — write to SystemState singleton
    //
    // Audio: pactl subscribe, filter in QML (no grep fork)
    // Brightness: inotify on sysfs node (requires inotify-tools)
    // Network: nmcli monitor debounced at 500ms → single combined fetch
    // Media: mpc idleloop + mopidy-helper.py status (art fetched separately on miss)
    // =========================================================================

    // --- Wifi device detection (runs once at startup, triggers all initial fetches) ---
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

    // --- Audio monitoring (no grep — filter in QML) ---
    Process {
        id: fetchVolume
        command: ["wpctl", "get-volume", "@DEFAULT_AUDIO_SINK@"]
        stdout: SplitParser {
            onRead: message => {
                let parts = message.trim().split(" ");
                if (parts.length >= 2) SystemState.volume = Math.round(parseFloat(parts[1]) * 100);
                SystemState.isMuted = message.includes("[MUTED]");
            }
        }
    }
    Process {
        id: fetchMicVolume
        command: ["wpctl", "get-volume", "@DEFAULT_AUDIO_SOURCE@"]
        stdout: SplitParser {
            onRead: message => {
                let parts = message.trim().split(" ");
                if (parts.length >= 2) SystemState.micVolume = Math.round(parseFloat(parts[1]) * 100);
                SystemState.isMicMuted = message.includes("[MUTED]");
            }
        }
    }
    Process {
        id: audioMonitor
        command: ["pactl", "subscribe"]
        running: true
        stdout: SplitParser {
            onRead: message => {
                if (message.includes("sink")) fetchVolume.running = true;
                if (message.includes("source")) fetchMicVolume.running = true;
            }
        }
    }

    // --- Brightness (inotify — requires inotify-tools package) ---
    Process {
        id: fetchBrightness
        command: ["brightnessctl", "-m", "-d", "nvidia_0"]
        stdout: SplitParser {
            onRead: message => {
                let parts = message.trim().split(",");
                if (parts.length >= 4) SystemState.brightness = parseInt(parts[3].replace("%", ""));
            }
        }
    }
    Process {
        id: brightnessMonitor
        command: ["inotifywait", "-m", "-e", "modify", "/sys/class/backlight/nvidia_0/brightness"]
        running: true
        stdout: SplitParser {
            onRead: message => { fetchBrightness.running = true }
        }
    }

    // =========================================================================
    // Network — Combined fetch (state + details + signal + IP + radio)
    // =========================================================================

    Process {
        id: fetchWifiInfo
        command: ["bash", "-c",
            "DEV=" + SystemState.wifiDevice + "; " +
            "nmcli -t -f GENERAL.STATE,GENERAL.CONNECTION device show $DEV 2>/dev/null; " +
            "echo '---SECTION---'; " +
            "nmcli -t -f SIGNAL,ACTIVE device wifi list ifname $DEV 2>/dev/null | grep ':yes$' | cut -d: -f1 | head -1; " +
            "echo '---SECTION---'; " +
            "ip -4 -o addr show $DEV 2>/dev/null | awk '{print $4}' | cut -d/ -f1; " +
            "echo '---SECTION---'; " +
            "nmcli -t radio wifi"
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                let sections = text.split('---SECTION---');

                if (sections.length > 0) {
                    let lines = sections[0].trim().split('\n');
                    for (let i = 0; i < lines.length; i++) {
                        let l = lines[i].trim();
                        if (l.startsWith("GENERAL.STATE:")) {
                            let stateVal = l.split(":").slice(1).join(":");
                            SystemState.wifiState = (stateVal.includes("connected") && !stateVal.includes("disconnected"))
                                ? "connected" : "disconnected";
                        }
                        if (l.startsWith("GENERAL.CONNECTION:")) {
                            let s = l.split(":").slice(1).join(":").trim();
                            if (s && s !== "--") SystemState.wifiSsid = s;
                            else if (s === "--") SystemState.wifiSsid = "";
                        }
                    }
                }

                if (sections.length > 1) {
                    let sig = sections[1].trim();
                    if (sig) SystemState.wifiSignal = sig;
                }

                if (sections.length > 2) {
                    let ip = sections[2].trim();
                    if (ip) SystemState.localIp = ip;
                }

                if (sections.length > 3) {
                    let radio = sections[3].trim();
                    if (radio) SystemState.isRadioEnabled = (radio === "enabled");
                }

                if (SystemState.wifiState === "disconnected") {
                    SystemState.wifiSsid = "";
                    SystemState.wifiSignal = "";
                    SystemState.localIp = "";
                    SystemState.netDownSpeed = 0;
                    SystemState.netUpSpeed = 0;
                    SystemState.netGateway = "";
                    SystemState.netDns = "";
                    SystemState.netBand = "";
                    SystemState.netFreq = 0;
                    SystemState.netLinkSpeed = "";
                    _prevRxBytes = -1;
                    _prevTxBytes = -1;
                    _prevNetTimestamp = 0;
                }
            }
        }
    }

    Timer {
        id: networkDebounce; interval: 500; repeat: false
        onTriggered: fetchWifiInfo.running = true
    }
    Process {
        id: networkMonitor
        command: ["nmcli", "monitor"]
        running: true
        stdout: SplitParser {
            onRead: message => { networkDebounce.restart() }
        }
    }

    // --- Power profile ---
    Process {
        id: fetchPowerProfile
        command: ["powerprofilesctl", "get"]
        stdout: SplitParser { onRead: message => { SystemState.powerProfile = message.trim() } }
    }

    // --- Notification history ---
    Process {
        id: fetchNotifications
        command: ["cat", "/tmp/notification-history.json"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    let parsed = JSON.parse(text);
                    SystemState.notifications = parsed.slice(-25).reverse();
                } catch (e) {
                    SystemState.notifications = [];
                }
            }
        }
        onExited: function(exitCode, exitStatus) {
            if (exitCode !== 0) SystemState.notifications = [];
        }
    }

    // =========================================================================
    // System Tray
    // =========================================================================

    Process {
        id: fetchTrayItems
        command: ["cat", "/tmp/systray-items.json"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    let parsed = JSON.parse(text);
                    SystemState.trayItems = parsed;
                } catch (e) {
                    SystemState.trayItems = [];
                }
            }
        }
        onExited: function(exitCode, exitStatus) {
            if (exitCode !== 0) SystemState.trayItems = [];
        }
    }
    Process {
        id: trayMonitor
        command: ["bash", "-c", "inotifywait -m -e moved_to --format '%f' /tmp/ 2>/dev/null | while IFS= read -r f; do [ \"$f\" = 'systray-items.json' ] && echo update; done"]
        running: true
        stdout: SplitParser {
            onRead: message => { fetchTrayItems.running = true }
        }
    }
    Timer {
        id: trayStartupPoll; interval: 3000; repeat: true; running: true
        property int _polls: 0
        onTriggered: {
            fetchTrayItems.running = true;
            _polls++;
            if (_polls >= 5) running = false;
        }
    }

    // =========================================================================
    // Bluetooth
    // =========================================================================

    Process {
        id: fetchBtState
        command: ["bluetoothctl", "show"]
        stdout: StdioCollector {
            onStreamFinished: {
                SystemState.btPowered = text.includes("Powered: yes");
            }
        }
        onExited: function(exitCode, exitStatus) {
            if (exitCode !== 0) SystemState.btPowered = false;
        }
    }

    // =========================================================================
    // PC Info + Network Stats (polled every 3s)
    // =========================================================================

    Process {
        id: fetchPcInfo
        command: ["bash", "-c", "~/.config/scripts/sysinfo.sh " + SystemState.wifiDevice]
        stdout: StdioCollector {
            onStreamFinished: {
                let now = Date.now() / 1000;
                let newRx = -1;
                let newTx = -1;

                let lines = text.trim().split('\n');
                for (let i = 0; i < lines.length; i++) {
                    let eq = lines[i].indexOf('=');
                    if (eq < 0) continue;
                    let k = lines[i].substring(0, eq);
                    let v = lines[i].substring(eq + 1);
                    switch (k) {
                        case "cpu_usage":      SystemState.cpuUsage = parseInt(v) || 0; break;
                        case "cpu_temp":       SystemState.cpuTemp = parseInt(v) || 0; break;
                        case "gpu_usage":      SystemState.gpuUsage = parseInt(v) || 0; break;
                        case "gpu_temp":       SystemState.gpuTemp = parseInt(v) || 0; break;
                        case "gpu_mem_used":   SystemState.gpuMemUsed = parseInt(v) || 0; break;
                        case "gpu_mem_total":  SystemState.gpuMemTotal = parseInt(v) || 0; break;
                        case "ram_used":       SystemState.ramUsed = parseInt(v) || 0; break;
                        case "ram_total":      SystemState.ramTotal = parseInt(v) || 0; break;
                        case "swap_used":      SystemState.swapUsed = parseInt(v) || 0; break;
                        case "swap_total":     SystemState.swapTotal = parseInt(v) || 0; break;
                        case "disk_used":      SystemState.diskUsed = parseInt(v) || 0; break;
                        case "disk_total":     SystemState.diskTotal = parseInt(v) || 0; break;
                        case "uptime":         SystemState.uptime = v; break;
                        case "net_rx_bytes":   newRx = parseFloat(v) || 0; break;
                        case "net_tx_bytes":   newTx = parseFloat(v) || 0; break;
                        case "net_gateway":    SystemState.netGateway = v; break;
                        case "net_dns":        SystemState.netDns = v; break;
                        case "net_band":       SystemState.netBand = v; break;
                        case "net_freq":       SystemState.netFreq = parseInt(v) || 0; break;
                        case "net_link_speed": SystemState.netLinkSpeed = v; break;
                    }
                }

                if (newRx >= 0 && newTx >= 0 && _prevRxBytes >= 0 && _prevNetTimestamp > 0) {
                    let dt = now - _prevNetTimestamp;
                    if (dt > 0) {
                        let rxDelta = newRx - _prevRxBytes;
                        let txDelta = newTx - _prevTxBytes;
                        if (rxDelta >= 0 && txDelta >= 0) {
                            SystemState.netDownSpeed = rxDelta / dt;
                            SystemState.netUpSpeed = txDelta / dt;
                        }
                    }
                }
                if (newRx >= 0) {
                    _prevRxBytes = newRx;
                    _prevTxBytes = newTx;
                    _prevNetTimestamp = now;
                }
            }
        }
    }

    Timer {
        id: pcInfoTimer; interval: 3000; running: true; repeat: true
        onTriggered: fetchPcInfo.running = true
    }

    // =========================================================================
    // Media Monitoring (Mopidy via mpc + mopidy-helper.py)
    //
    // mpc idleloop: blocks until player/mixer/options/playlist changes
    // fetchMediaStatus: calls mopidy-helper.py status — includes art on cache hit
    // fetchAlbumArt: calls mopidy-helper.py art <uri> — async, only on cache miss
    // mediaPositionTimer: local 1s increment when playing
    // mediaFullSync: periodic re-sync to correct position drift
    // =========================================================================

    Process {
        id: fetchMediaStatus
        command: ["bash", "-c", "python3 $HOME/.config/scripts/mopidy-helper.py status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    let data = JSON.parse(text);

                    // Always update state/track info immediately — never block on art
                    SystemState.mediaState = data.state || "stopped";
                    SystemState.mediaTitle = data.title || "";
                    SystemState.mediaArtist = data.artist || "";
                    SystemState.mediaAlbum = data.album || "";
                    SystemState.mediaUri = data.uri || "";
                    SystemState.mediaPosition = data.position || 0;
                    SystemState.mediaDuration = data.duration || 0;
                    SystemState.mediaShuffle = data.shuffle || false;
                    SystemState.mediaRepeat = data.repeat || false;
                    SystemState.mediaSingle = data.single || false;

                    // Art handling: status includes art_url on cache hit, empty on miss
                    let newUri = data.uri || "";
                    let artUrl = data.art_url || "";

                    if (artUrl) {
                        // Cache hit — art included in status response, use directly
                        SystemState.mediaArtUrl = artUrl;
                    } else if (newUri && newUri !== _lastMediaUri) {
                        // Cache miss + new track — fetch art async (won't block next status)
                        SystemState.mediaArtUrl = "";
                        fetchAlbumArt.command = ["python3", "~/.config/scripts/mopidy-helper.py", "art", newUri];
                        fetchAlbumArt.running = true;
                    }
                    // If same track + no art + already fetched → leave art as-is (don't re-fetch)

                    if (newUri) _lastMediaUri = newUri;

                } catch (e) {
                    SystemState.mediaState = "stopped";
                }
            }
        }
        onExited: function(exitCode, exitStatus) {
            if (exitCode !== 0) SystemState.mediaState = "stopped";
        }
    }

    // Async album art fetch — explicit command, only fires on cache miss
    Process {
        id: fetchAlbumArt
        stdout: StdioCollector {
            onStreamFinished: {
                let url = text.trim();
                if (url) SystemState.mediaArtUrl = url;
            }
        }
    }

    Process {
        id: mpcIdleloop
        command: ["mpc", "idleloop", "player", "mixer", "options", "playlist"]
        running: true
        stdout: SplitParser {
            onRead: message => { fetchMediaStatus.running = true }
        }
        onExited: function(exitCode, exitStatus) {
            mpcIdleRetry.start();
        }
    }

    Timer {
        id: mpcIdleRetry; interval: 5000; repeat: false
        onTriggered: mpcIdleloop.running = true
    }

    // Local position increment (avoids querying Mopidy every second)
    Timer {
        id: mediaPositionTimer; interval: 1000
        running: SystemState.mediaState === "playing"
        repeat: true
        onTriggered: {
            if (SystemState.mediaPosition < SystemState.mediaDuration) {
                SystemState.mediaPosition++;
            }
        }
    }

    // Periodic full sync to correct position drift
    Timer {
        id: mediaFullSync; interval: 10000
        running: SystemState.mediaState === "playing"
        repeat: true
        onTriggered: fetchMediaStatus.running = true
    }

    // =========================================================================
    // Battery Detail (polled every 30s — feeds AllPage + BatteryPage)
    // =========================================================================

    Process {
        id: fetchBattDetail
        command: ["bash", "-c", "~/.config/scripts/battery-detail.sh"]
        stdout: StdioCollector {
            onStreamFinished: {
                let tte = "", ttf = "", rate = "", efull = "", edesign = "";
                let lines = text.trim().split('\n');
                for (let i = 0; i < lines.length; i++) {
                    let eq = lines[i].indexOf('=');
                    if (eq < 0) continue;
                    let k = lines[i].substring(0, eq);
                    let v = lines[i].substring(eq + 1).trim();
                    if (k === "tte") tte = v;
                    else if (k === "ttf") ttf = v;
                    else if (k === "rate") rate = v;
                    else if (k === "efull") efull = v;
                    else if (k === "edesign") edesign = v;
                }

                if (SystemState.isCharging && ttf) SystemState.battTimeRemaining = ttf;
                else if (!SystemState.isCharging && tte) SystemState.battTimeRemaining = tte;
                else SystemState.battTimeRemaining = "";

                if (rate) {
                    let watts = parseFloat(rate);
                    SystemState.battPowerDraw = watts > 0 ? watts.toFixed(1) + " W" : "";
                } else {
                    SystemState.battPowerDraw = "";
                }

                if (efull && edesign) {
                    let full = parseFloat(efull);
                    let design = parseFloat(edesign);
                    if (design > 0) {
                        SystemState.battHealthPercent = Math.round(full / design * 100);
                        SystemState.battEnergyFull = full.toFixed(1);
                        SystemState.battEnergyDesign = design.toFixed(1);
                    }
                }
            }
        }
    }

    Timer {
        id: battDetailTimer; interval: 30000; running: true; repeat: true
        onTriggered: fetchBattDetail.running = true
    }

    // =========================================================================
    // Battery Notifications + Calendar Midnight Refresh (merged 60s timer)
    // =========================================================================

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

    Timer {
        interval: 60000; running: true; repeat: true
        onTriggered: {
            let level = SystemState.battPercent;

            if (SystemState.isCharging || level > battWarnThreshold) {
                lastNotifiedThreshold = -1;
            } else if (level > 0 && level <= battCritThreshold && lastNotifiedThreshold !== battCritThreshold) {
                batteryNotify.command = ["notify-send", "--urgency=critical", "--app-name=Battery",
                    "Battery Critical", level + "% remaining (" + SystemState.powerProfile + ")"];
                batteryNotify.running = true;
                lastNotifiedThreshold = battCritThreshold;
            } else if (level > battCritThreshold && level <= battWarnThreshold && lastNotifiedThreshold !== battWarnThreshold) {
                batteryNotify.command = ["notify-send", "--app-name=Battery",
                    "Battery Low", level + "% remaining (" + SystemState.powerProfile + ")"];
                batteryNotify.running = true;
                lastNotifiedThreshold = battWarnThreshold;
            }

            let now = new Date();
            if (now.getDate() !== SystemState.todayDate ||
                now.getMonth() + 1 !== SystemState.todayMonth) {
                SystemState.refreshToday();
            }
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
                let eq = message.indexOf('=');
                if (eq < 0) return;
                let k = message.substring(0, eq).trim();
                let v = message.substring(eq + 1).trim();
                let map = {
                    "themeName": "themeName", "themeId": "themeId",
                    "bg": "bg", "fg": "fg", "cursor": "cursor",
                    "selection_bg": "selectionBg", "selection_fg": "selectionFg",
                    "accent": "accent", "accent_alt": "accentAlt",
                    "surface0": "surface0", "surface1": "surface1", "surface2": "surface2",
                    "red": "red", "green": "green", "yellow": "yellow",
                    "blue": "blue", "magenta": "magenta", "cyan": "cyan", "orange": "orange"
                };
                let prop = map[k];
                if (prop) Theme[prop] = v;
            }
        }
    }

    // =========================================================================
    // IPC Handler
    // =========================================================================

    IpcHandler {
        target: "shell"

        function toggleBar(): void { barVisible = !barVisible }
        function toggleBarPosition(): void {
            barVisible = false;
            Config.toggleBarPosition();
            writeBarPosition.pos = Config.barPosition;
            writeBarPosition.running = true;
            barRepositionTimer.start();
        }
        function cycleTheme(): void {
            themeProcess.command = ["bash", "-c", "~/.local/bin/theme-switch next"];
            themeProcess.running = true;
        }
        function switchTheme(themeId: string): void {
            themeProcess.command = ["bash", "-c", "~/.local/bin/theme-switch " + themeId];
            themeProcess.running = true;
        }

        function openMenu(page: string): void {
            if (menuVisible && menu.currentPage === page) {
                menuVisible = false;
            } else if (menuVisible) {
                menu.setPage(page);
                menuPage = page;
            } else {
                menu.currentPage = page;
                menuPage = page;
                menuVisible = true;
            }
        }

        function closeMenu(): void { menuVisible = false; }

        function toggleMenu(): void {
            if (menuVisible) {
                menuVisible = false;
            } else {
                menu.currentPage = "all";
                menuPage = "all";
                menuVisible = true;
            }
        }

        function toggleLauncher(): void {
            if (launcherVisible) {
                launcherVisible = false;
            } else {
                launcherQuery = "";
                launcherVisible = true;
            }
        }

        function openLauncherCommands(): void {
            launcher.prefill(":");
            launcherQuery = ":";
            launcherVisible = true;
        }

        function closeLauncher(): void { launcherVisible = false; }

        function toggleKeybinds(): void { keybindsVisible = !keybindsVisible; }
        function closeKeybinds(): void { keybindsVisible = false; }

        function toggleClipboard(): void { clipboardVisible = !clipboardVisible; }
        function closeClipboard(): void { clipboardVisible = false; }

        function toggleThemes(): void { themesVisible = !themesVisible; }
        function closeThemes(): void { themesVisible = false; }

        function toggleMusic(): void { musicVisible = !musicVisible; }
        function closeMusic(): void { musicVisible = false; }
        function refreshMedia(): void { fetchMediaStatus.running = true; }

        function setOsdVolume(vol: int, isMuted: bool): void {
            SystemState.volume = vol;
            SystemState.isMuted = isMuted;
            osdPopup.showVolume(vol, isMuted);
        }

        function setOsdBrightness(bright: int): void {
            SystemState.brightness = bright;
            osdPopup.showBrightness(bright);
        }

        function toggleOsdCapsLock(): void { osdPopup.toggleCapsLock() }

        function refreshVolume(): void { fetchVolume.running = true }
        function refreshMic(): void { fetchMicVolume.running = true }
        function refreshBrightness(): void { fetchBrightness.running = true }
        function refreshWifi(): void { fetchWifiInfo.running = true }
        function refreshPowerProfile(): void { fetchPowerProfile.running = true }
        function refreshNotifications(): void { fetchNotifications.running = true }
        function refreshTray(): void { fetchTrayItems.running = true }
        function refreshPcInfo(): void { fetchPcInfo.running = true }
        function refreshBluetooth(): void { fetchBtState.running = true }

        function refreshAll(): void {
            fetchVolume.running = true;
            fetchMicVolume.running = true;
            fetchBrightness.running = true;
            fetchWifiInfo.running = true;
            fetchPowerProfile.running = true;
            fetchPcInfo.running = true;
        }

        function reloadTheme(themeId: string): void {
            reloadThemeProcess.command = ["python3", "-c",
                "import json,os,sys;d=json.load(open(os.path.expanduser('~/.config/themes/'+sys.argv[1]+'.json')));c=d['colors'];print('themeName='+d['name']);print('themeId='+d['id']);[print(k+'='+v) for k,v in c.items()]",
                themeId
            ];
            reloadThemeProcess.running = true;
        }
    }

    Timer { id: barRepositionTimer; interval: 50; repeat: false; onTriggered: barVisible = true }
}
