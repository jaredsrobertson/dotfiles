import QtQuick
import Quickshell
import Quickshell.Io
import "globals"
import "components/bar"
import "components/menus"
import "components/osd"

ShellRoot {
    property bool barVisible: true
    property bool menuVisible: false
    property string menuPage: "all"

    // Preserve UI state across QuickShell hot-reloads (theme switches write Theme.qml → full reload)
    PersistentProperties {
        id: persist
        reloadableId: "shellState"

        property bool pMenuVisible: menuVisible
        property string pMenuPage: menuPage
    }

    Component.onCompleted: {
        // Restore persisted state after reload
        menuVisible = persist.pMenuVisible;
        menuPage = persist.pMenuPage;
        menu.currentPage = menuPage;
        readBarPosition.running = true;
        detectWifiDevice.running = true;
    }

    Bar { visible: barVisible }

    UnifiedMenu {
        id: menu
        visible: menuVisible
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
    // =========================================================================

    // --- Wifi device detection (runs once at startup) ---
    Process {
        id: detectWifiDevice
        command: ["bash", "-c", "nmcli -t -f TYPE,DEVICE device 2>/dev/null | grep '^wifi:' | head -1 | cut -d: -f2"]
        stdout: SplitParser {
            onRead: message => {
                let dev = message.trim();
                if (dev !== "") SystemState.wifiDevice = dev;
                // After detection, start fetching state
                fetchVolume.running = true;
                fetchBrightness.running = true;
                fetchWifiState.running = true;
                fetchWifiDetails.running = true;
                fetchPowerProfile.running = true;
                fetchRadioStatus.running = true;
                fetchNotifications.running = true;
            }
        }
    }

    // --- Audio monitoring ---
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
        command: ["bash", "-c", "pactl subscribe | grep --line-buffered 'sink'"]
        running: true
        stdout: SplitParser { onRead: message => { fetchVolume.running = true } }
    }

    // --- Brightness (slow fallback poll — primary updates come via IPC from media_osd.sh) ---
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
    Timer {
        interval: 5000
        running: true
        repeat: true
        onTriggered: fetchBrightness.running = true
    }

    // --- Network state monitoring ---
    Process {
        id: fetchWifiState
        command: ["bash", "-c", "nmcli -t -f GENERAL.STATE,GENERAL.CONNECTION device show " + SystemState.wifiDevice + " 2>/dev/null"]
        stdout: StdioCollector {
            onStreamFinished: {
                let lines = text.trim().split('\n');
                for (let i = 0; i < lines.length; i++) {
                    let l = lines[i].trim();
                    if (l.startsWith("GENERAL.STATE:"))
                        SystemState.wifiState = l.includes("connected") ? "connected" : "disconnected";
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
    Process {
        id: networkMonitor
        command: ["nmcli", "monitor"]
        running: true
        stdout: SplitParser {
            onRead: message => {
                fetchWifiState.running = true;
                fetchWifiDetails.running = true;
                fetchRadioStatus.running = true;
            }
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
                    // Newest first, cap at 25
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
    // Battery Notifications
    // =========================================================================

    property int lastNotifiedThreshold: -1

    Timer { interval: 60000; running: true; repeat: true; onTriggered: {
        let level = SystemState.battPercent;

        // Reset when charging or above 30%
        if (SystemState.isCharging || level > 30) {
            lastNotifiedThreshold = -1;
            return;
        }

        if (level > 0 && level <= 15 && lastNotifiedThreshold !== 15) {
            batteryNotify.command = ["notify-send", "--urgency=critical", "--app-name=Battery", "Battery Critical", level + "% remaining"];
            batteryNotify.running = true;
            lastNotifiedThreshold = 15;
        } else if (level > 15 && level <= 25 && lastNotifiedThreshold !== 25) {
            batteryNotify.command = ["notify-send", "--app-name=Battery", "Battery Low", level + "% remaining"];
            batteryNotify.running = true;
            lastNotifiedThreshold = 25;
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
        function cycleTheme(): void { themeProcess.command = ["bash", "-c", "theme-switch next"]; themeProcess.running = true; }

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
    }

    Timer { id: barRepositionTimer; interval: 50; repeat: false; onTriggered: barVisible = true }
}
