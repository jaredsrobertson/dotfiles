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

ShellRoot {
    property bool barVisible: true
    property bool menuVisible: false
    property string menuPage: "all"
    property bool launcherVisible: false
    property string launcherPage: "apps"
    property string launcherQuery: ""
    property bool keybindsVisible: false
    property bool clipboardVisible: false
    property bool _initialized: false

    // Preserve UI state across QuickShell hot-reloads (theme switches write Theme.qml → full reload)
    // NO binding expressions — bindings re-evaluate from defaults during reload and overwrite
    // the restored values. Instead, sync explicitly via onChanged handlers.
    PersistentProperties {
        id: persist
        reloadableId: "shellState"

        property bool pMenuVisible: false
        property string pMenuPage: "all"
        property bool pLauncherVisible: false
        property string pLauncherPage: "apps"
        property string pLauncherQuery: ""
        property bool pKeybindsVisible: false
        property bool pClipboardVisible: false
    }

    onMenuVisibleChanged: { if (_initialized) persist.pMenuVisible = menuVisible }
    onMenuPageChanged: { if (_initialized) persist.pMenuPage = menuPage }
    onLauncherVisibleChanged: { if (_initialized) persist.pLauncherVisible = launcherVisible }
    onLauncherPageChanged: { if (_initialized) persist.pLauncherPage = launcherPage }
    onLauncherQueryChanged: { if (_initialized) persist.pLauncherQuery = launcherQuery }
    onKeybindsVisibleChanged: { if (_initialized) persist.pKeybindsVisible = keybindsVisible }
    onClipboardVisibleChanged: { if (_initialized) persist.pClipboardVisible = clipboardVisible }

    Component.onCompleted: {
        // Restore persisted state after reload
        menuVisible = persist.pMenuVisible;
        menuPage = persist.pMenuPage;
        if (menuVisible) {
            menu.currentPage = menuPage;
        }
        launcherVisible = persist.pLauncherVisible;
        launcherPage = persist.pLauncherPage;
        launcherQuery = persist.pLauncherQuery;
        if (launcherVisible) {
            launcher.setPage(launcherPage);
            if (launcherQuery) launcher.prefill(launcherQuery);
        }
        keybindsVisible = persist.pKeybindsVisible;
        clipboardVisible = persist.pClipboardVisible;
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
    // Centralized System Monitors — write to SystemState singleton
    //
    // Audio: pactl subscribe, filter in QML (no grep fork)
    // Brightness: inotify on sysfs node (requires inotify-tools)
    // Network: nmcli monitor debounced at 500ms
    // =========================================================================

    // --- Wifi device detection (runs once at startup) ---
    Process {
        id: detectWifiDevice
        command: ["bash", "-c", "nmcli -t -f TYPE,DEVICE device 2>/dev/null | grep '^wifi:' | head -1 | cut -d: -f2"]
        stdout: SplitParser {
            onRead: message => {
                let dev = message.trim();
                if (dev !== "") SystemState.wifiDevice = dev;
                fetchVolume.running = true;
                fetchBrightness.running = true;
                fetchWifiState.running = true;
                fetchWifiDetails.running = true;
                fetchPowerProfile.running = true;
                fetchRadioStatus.running = true;
                fetchNotifications.running = true;
                fetchTrayItems.running = true;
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
        id: audioMonitor
        command: ["pactl", "subscribe"]
        running: true
        stdout: SplitParser {
            onRead: message => {
                if (message.includes("sink")) fetchVolume.running = true;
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

    // --- Network state monitoring (debounced — 500ms batching) ---
    Process {
        id: fetchWifiState
        command: ["bash", "-c", "nmcli -t -f GENERAL.STATE,GENERAL.CONNECTION device show " + SystemState.wifiDevice + " 2>/dev/null"]
        stdout: StdioCollector {
            onStreamFinished: {
                let lines = text.trim().split('\n');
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
        }
    }
    Process {
        id: fetchWifiDetails
        command: ["bash", "-c", "nmcli -t -f SIGNAL,ACTIVE device wifi list ifname " + SystemState.wifiDevice + " 2>/dev/null | grep ':yes$' | cut -d: -f1 | head -1 && ip -4 -o addr show " + SystemState.wifiDevice + " 2>/dev/null | awk '{print $4}' | cut -d/ -f1"]
        stdout: StdioCollector {
            onStreamFinished: {
                let lines = text.trim().split('\n');
                if (lines.length >= 1) SystemState.wifiSignal = lines[0].trim();
                if (lines.length >= 2) SystemState.localIp = lines[1].trim();
            }
        }
    }
    Timer {
        id: networkDebounce; interval: 500; repeat: false
        onTriggered: {
            fetchWifiState.running = true;
            fetchWifiDetails.running = true;
            fetchRadioStatus.running = true;
        }
    }
    Process {
        id: networkMonitor
        command: ["nmcli", "monitor"]
        running: true
        stdout: SplitParser {
            onRead: message => { networkDebounce.restart() }
        }
    }

    // --- Radio status ---
    Process {
        id: fetchRadioStatus
        command: ["nmcli", "-t", "radio", "wifi"]
        stdout: SplitParser {
            onRead: message => {
                let s = message.trim();
                if (s !== "") SystemState.isRadioEnabled = (s === "enabled");
            }
        }
    }

    // --- Power profile ---
    Process {
        id: fetchPowerProfile
        command: ["powerprofilesctl", "get"]
        stdout: SplitParser { onRead: message => { SystemState.powerProfile = message.trim() } }
    }

    // --- Notification history (reads from notification-logger.py JSON output) ---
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
    // System Tray (reads from systray-monitor.py JSON output)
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
        command: ["inotifywait", "-m", "-e", "close_write,moved_to", "/tmp/systray-items.json"]
        running: true
        stdout: SplitParser {
            onRead: message => { fetchTrayItems.running = true }
        }
    }


    // =========================================================================
    // Battery Notifications — thresholds adjust by power profile
    // Performance drains faster → warn earlier
    // =========================================================================

    property int lastNotifiedThreshold: -1

    // Dynamic thresholds based on power profile
    readonly property int battWarnThreshold: {
        switch (SystemState.powerProfile) {
            case "performance": return 35;
            case "balanced":    return 25;
            default:            return 20;  // power-saver
        }
    }
    readonly property int battCritThreshold: {
        switch (SystemState.powerProfile) {
            case "performance": return 20;
            case "balanced":    return 15;
            default:            return 10;  // power-saver
        }
    }

    Timer { interval: 60000; running: true; repeat: true; onTriggered: {
        let level = SystemState.battPercent;

        // Reset when charging or above warning threshold
        if (SystemState.isCharging || level > battWarnThreshold) {
            lastNotifiedThreshold = -1;
            return;
        }

        if (level > 0 && level <= battCritThreshold && lastNotifiedThreshold !== battCritThreshold) {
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
    }}
    Process { id: batteryNotify }

    // =========================================================================
    // Calendar Midnight Refresh
    // =========================================================================

    Timer {
        interval: 60000; running: true; repeat: true
        onTriggered: {
            let now = new Date();
            if (now.getDate() !== SystemState.todayDate ||
                now.getMonth() + 1 !== SystemState.todayMonth) {
                SystemState.refreshToday();
            }
        }
    }

    // =========================================================================
    // Live theme reload — reads JSON, sets Theme properties via IPC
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
            // Persist to disk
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

        // --- Right-side settings menu ---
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

        // --- Center launcher menu ---
        function toggleLauncher(): void {
            if (launcherVisible) {
                launcherVisible = false;
            } else {
                launcher.setPage("apps");
                launcherPage = "apps";
                launcherQuery = "";
                launcherVisible = true;
            }
        }

        function openLauncherPage(page: string): void {
            launcher.setPage(page);
            launcherPage = page;
            launcherQuery = "";
            launcherVisible = true;
        }

        function openLauncherCommands(): void {
            launcher.setPage("apps");
            launcher.prefill(":");
            launcherPage = "apps";
            launcherQuery = ":";
            launcherVisible = true;
        }

        function closeLauncher(): void { launcherVisible = false; }

        // --- Keybinds overlay ---
        function toggleKeybinds(): void { keybindsVisible = !keybindsVisible; }
        function closeKeybinds(): void { keybindsVisible = false; }

        // --- Clipboard overlay ---
        function toggleClipboard(): void { clipboardVisible = !clipboardVisible; }
        function closeClipboard(): void { clipboardVisible = false; }

        // --- OSD ---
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

        // Exposed for menu pages to trigger re-fetches after actions
        function refreshVolume(): void { fetchVolume.running = true }
        function refreshBrightness(): void { fetchBrightness.running = true }
        function refreshWifi(): void { fetchWifiState.running = true; fetchWifiDetails.running = true; fetchRadioStatus.running = true }
        function refreshPowerProfile(): void { fetchPowerProfile.running = true }
        function refreshNotifications(): void { fetchNotifications.running = true }
        function refreshTray(): void { fetchTrayItems.running = true }

        // --- Live theme reload (avoids QS hot-reload) ---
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
