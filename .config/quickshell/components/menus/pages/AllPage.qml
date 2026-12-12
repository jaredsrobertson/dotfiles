import QtQuick
import Quickshell
import Quickshell.Io
import "../../../globals"
import "../../controls"

Column {
    id: allRoot
    width: parent ? parent.width : Config.menuWidth - 2 * Config.menuPadding
    spacing: 0

    // --- Toggle state ---
    property bool dndEnabled: false
    property bool caffeineEnabled: false
    property string transparencyMode: "solid"
    property string wallpaperMode: "solid"
    property bool notifsExpanded: false

    // Transparency + wallpaper modes come from watched state files (below),
    // so hotkey changes show up here too.
    Component.onCompleted: {
        fetchDnd.running = true;
        fetchCaffeine.running = true;
    }

    function nextTransparency(mode) {
        // Same cycle as transparency-toggle.sh
        return mode === "solid" ? "blur" : (mode === "blur" ? "glass" : "solid");
    }

    // =========================================================================
    // Header
    // =========================================================================

    Text {
        text: Theme.themeName; color: Theme.accent
        font.family: Theme.fontFamily; font.pixelSize: Config.menuHeaderSize; font.weight: Font.DemiBold
    }
    Item { width: 1; height: 8 }
    Rectangle { width: parent.width; height: 1; color: Theme.fgAlpha(Config.alphaSeparator) }
    Item { width: 1; height: 8 }

    // =========================================================================
    // Toggle Grid (2 columns × 3 rows) — uses ToggleChip component
    // =========================================================================

    Grid {
        id: toggleGrid
        width: parent.width
        columns: 2
        rowSpacing: 6
        columnSpacing: 6
        property real cellW: (width - columnSpacing) / 2

        ToggleChip {
            cellWidth: toggleGrid.cellW
            active: SystemState.isRadioEnabled && SystemState.wifiState === "connected"
            icon: SystemState.wifiState === "connected" ? "󰤨" : "󰤭"
            label: "WiFi"
            sublabel: SystemState.wifiState === "connected" ? SystemState.wifiSsid : (SystemState.isRadioEnabled ? "Disconnected" : "Off")
            onClicked: toggleWifiProcess.running = true
        }

        ToggleChip {
            cellWidth: toggleGrid.cellW
            active: SystemState.btPowered
            icon: SystemState.btPowered ? "󰂯" : "󰂲"
            label: "Bluetooth"
            sublabel: {
                if (!SystemState.btPowered) return "Off";
                if (SystemState.btConnected.length > 0) return SystemState.btConnected[0].name;
                return "No devices";
            }
            onClicked: {
                toggleBtProcess.target = !SystemState.btPowered;
                toggleBtProcess.running = true;
            }
        }

        ToggleChip {
            cellWidth: toggleGrid.cellW
            active: allRoot.dndEnabled
            icon: allRoot.dndEnabled ? "󰂛" : "󰂚"
            label: "DND"
            sublabel: allRoot.dndEnabled ? "Muted" : "Off"
            onClicked: {
                toggleDndProcess.command = ["makoctl", "mode", "-t", "do-not-disturb"];
                toggleDndProcess.running = true;
            }
        }

        ToggleChip {
            cellWidth: toggleGrid.cellW
            active: allRoot.caffeineEnabled
            icon: allRoot.caffeineEnabled ? "󰛊" : "󰾪"
            label: "Keep Awake"
            sublabel: allRoot.caffeineEnabled ? "Screen stays on" : "Off"
            onClicked: {
                if (allRoot.caffeineEnabled) enableIdleProcess.running = true;
                else disableIdleProcess.running = true;
            }
        }

        ToggleChip {
            cellWidth: toggleGrid.cellW
            active: allRoot.transparencyMode !== "solid"
            icon: allRoot.transparencyMode === "blur" ? "󰂵" : (allRoot.transparencyMode === "glass" ? "󰌵" : "󰈈")
            label: "Transparency"
            sublabel: {
                if (allRoot.transparencyMode === "blur") return "Blur";
                if (allRoot.transparencyMode === "glass") return "Glass";
                return "Solid";
            }
            onClicked: {
                allRoot.transparencyMode = allRoot.nextTransparency(allRoot.transparencyMode);
                toggleTransparencyProcess.running = true;
            }
        }

        ToggleChip {
            cellWidth: toggleGrid.cellW
            active: allRoot.wallpaperMode === "image"
            icon: allRoot.wallpaperMode === "image" ? "󰸉" : "󰏘"
            label: "Wallpaper"
            sublabel: allRoot.wallpaperMode === "image" ? "Image" : "Solid color"
            onClicked: {
                allRoot.wallpaperMode = allRoot.wallpaperMode === "image" ? "solid" : "image";
                toggleWallpaperProcess.running = true;
            }
        }
    }

    Item { width: 1; height: 8 }
    Rectangle { width: parent.width; height: 1; color: Theme.fgAlpha(Config.alphaSeparator) }
    Item { width: 1; height: 8 }

    // =========================================================================
    // Sliders — Volume + Brightness
    // (BrightnessControl self-hides when there is no backlight; Column
    //  positioner collapses the gap, so no empty space on desktop.)
    // =========================================================================

    Column {
        width: parent.width; spacing: 10
        VolumeControl { width: parent.width }
        BrightnessControl { width: parent.width }
    }

    // =========================================================================
    // Compact Battery Strip — entire block (incl. its leading separator)
    // gated on hasBattery. The trailing separator below lives outside this
    // Column so the notifications section always has a divider above it,
    // whether or not the battery strip is present (no double divider).
    // =========================================================================

    Column {
        width: parent.width; spacing: 0
        visible: SystemState.hasBattery

        Item { width: 1; height: 8 }
        Rectangle { width: parent.width; height: 1; color: Theme.fgAlpha(Config.alphaSeparator) }
        Item { width: 1; height: 6 }

        Row {
            width: parent.width; spacing: 6

            Text {
                text: SystemState.isCharging ? "󰂄" : (SystemState.battPercent <= 20 ? "󰁻" : "󰁹")
                color: SystemState.isCharging ? Theme.green : (SystemState.battPercent <= 20 ? Theme.red : Theme.fg)
                font.family: Theme.fontFamily; font.pixelSize: 16
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                text: SystemState.battPercent + "%"
                color: SystemState.isCharging ? Theme.green : Theme.fg
                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize; font.weight: Font.DemiBold
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                visible: SystemState.battTimeRemaining !== ""
                text: "·"; color: Theme.fgAlpha(Config.alphaMuted)
                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                visible: SystemState.battTimeRemaining !== ""
                text: SystemState.battTimeRemaining
                color: Theme.fgAlpha(Config.alphaMeta)
                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                visible: SystemState.battPowerDraw !== ""
                text: "·"; color: Theme.fgAlpha(Config.alphaMuted)
                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                visible: SystemState.battPowerDraw !== ""
                text: SystemState.battPowerDraw
                color: Theme.fgAlpha(Config.alphaMeta)
                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                anchors.verticalCenter: parent.verticalCenter
            }
        }
    }

    Item { width: 1; height: 6 }
    Rectangle { width: parent.width; height: 1; color: Theme.fgAlpha(Config.alphaSeparator) }
    Item { width: 1; height: 6 }

    // =========================================================================
    // Notification History (collapsible, last 5)
    // =========================================================================

    CollapsibleHeader {
        label: "󰂚  Notifications"
        trailing: SystemState.notifications.length.toString()
        expanded: allRoot.notifsExpanded
        onToggled: allRoot.notifsExpanded = !allRoot.notifsExpanded
    }

    Column {
        width: parent.width; spacing: 2
        visible: allRoot.notifsExpanded
        clip: true

        Repeater {
            model: Math.min(SystemState.notifications.length, 5)

            Rectangle {
                id: notifDelegate
                property var notif: SystemState.notifications[index]
                width: allRoot.width; height: notifCol.implicitHeight + 10; radius: Config.radiusControl
                color: "transparent"

                Column {
                    id: notifCol
                    anchors.left: parent.left; anchors.leftMargin: 6
                    anchors.right: parent.right; anchors.rightMargin: 6
                    anchors.verticalCenter: parent.verticalCenter; spacing: 1

                    Row {
                        spacing: 6
                        Text {
                            text: notifDelegate.notif ? (notifDelegate.notif.app || "") : ""
                            color: Theme.accent
                            font.family: Theme.fontFamily; font.pixelSize: Config.textBadge; font.weight: Font.DemiBold
                        }
                        Text {
                            text: {
                                if (!notifDelegate.notif || !notifDelegate.notif.time) return "";
                                let d = new Date(notifDelegate.notif.time * 1000);
                                return d.getHours().toString().padStart(2, '0') + ":" +
                                       d.getMinutes().toString().padStart(2, '0');
                            }
                            color: Theme.fgAlpha(Config.alphaMuted)
                            font.family: Theme.fontFamily; font.pixelSize: Config.textBadge
                        }
                    }

                    Text {
                        text: notifDelegate.notif ? (notifDelegate.notif.summary || "") : ""
                        color: Theme.fg
                        font.family: Theme.fontFamily; font.pixelSize: Config.textSmall
                        width: parent.width; elide: Text.ElideRight
                    }

                    Text {
                        visible: notifDelegate.notif && (notifDelegate.notif.body || "") !== ""
                        text: notifDelegate.notif ? (notifDelegate.notif.body || "") : ""
                        color: Theme.fgAlpha(Config.alphaMeta)
                        font.family: Theme.fontFamily; font.pixelSize: Config.textMeta
                        width: parent.width; elide: Text.ElideRight; maximumLineCount: 1
                    }
                }
            }
        }

        Text {
            visible: SystemState.notifications.length === 0
            text: "No recent notifications"
            color: Theme.fgAlpha(Config.alphaMuted)
            font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
        }
    }

    // =========================================================================
    // State Fetch Processes
    // =========================================================================

    Process {
        id: fetchDnd; command: ["makoctl", "mode"]
        stdout: StdioCollector { onStreamFinished: { allRoot.dndEnabled = text.trim().includes("do-not-disturb"); } }
    }
    Process { id: toggleDndProcess; onExited: function(ec) { if (ec === 0) allRoot.dndEnabled = !allRoot.dndEnabled; } }

    Process {
        id: fetchCaffeine
        command: ["bash", "-c", "pgrep -x hypridle >/dev/null 2>&1 && echo running || echo stopped"]
        stdout: SplitParser { onRead: message => { allRoot.caffeineEnabled = message.trim() === "stopped"; } }
    }
    Process { id: disableIdleProcess; command: ["pkill", "-x", "hypridle"]; onExited: { allRoot.caffeineEnabled = true } }
    Process { id: enableIdleProcess; command: ["bash", "-c", "systemd-cat -t hypridle hypridle &"]; onExited: { allRoot.caffeineEnabled = false } }

    // Mode files: watched, so the chips follow hotkeys and theme-switch too.
    // Empty text (mid-truncate write) keeps the previous value. The toggle
    // processes also reload() on exit, which covers a file that did not exist
    // when the watch was set up.
    FileView {
        id: transparencyFile
        path: Config.stateDir + "/transparency-mode"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: { let v = text().trim(); if (v) allRoot.transparencyMode = v; }
        onLoadFailed: allRoot.transparencyMode = "solid"
    }
    Process {
        id: toggleTransparencyProcess
        command: [Config.scriptsDir + "/transparency-toggle.sh", "global"]
        onExited: transparencyFile.reload()
    }

    FileView {
        id: wallpaperModeFile
        path: Config.stateDir + "/wallpaper-mode"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: { let v = text().trim(); if (v) allRoot.wallpaperMode = v; }
        onLoadFailed: allRoot.wallpaperMode = "solid"
    }
    Process {
        id: toggleWallpaperProcess
        command: [Config.scriptsDir + "/wallpaper-toggle.sh"]
        onExited: wallpaperModeFile.reload()
    }

    Process { id: toggleWifiProcess; command: ["nmcli", "radio", "wifi", SystemState.isRadioEnabled ? "off" : "on"] }
    // bluetoothctl power returns after the adapter confirms, so exit 0 means
    // the new state is real: show it now, verify shortly after.
    Process {
        id: toggleBtProcess
        property bool target: true
        command: ["bluetoothctl", "power", target ? "on" : "off"]
        onExited: function(ec) {
            if (ec === 0) SystemState.btPowered = target;
            btRefreshTimer.restart();
        }
    }
    Timer { id: btRefreshTimer; interval: 1000; repeat: false; onTriggered: { btPowerCheck.running = true; } }
    Process {
        id: btPowerCheck; command: ["bluetoothctl", "show"]
        stdout: StdioCollector { onStreamFinished: { SystemState.btPowered = text.includes("Powered: yes"); } }
    }
}
