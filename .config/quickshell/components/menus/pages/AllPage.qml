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

    Component.onCompleted: {
        fetchDnd.running = true;
        fetchCaffeine.running = true;
        fetchTransparency.running = true;
        fetchWallpaperMode.running = true;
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
            onClicked: toggleBtProcess.running = true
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
            onClicked: toggleTransparencyProcess.running = true
        }

        ToggleChip {
            cellWidth: toggleGrid.cellW
            active: allRoot.wallpaperMode === "image"
            icon: allRoot.wallpaperMode === "image" ? "󰸉" : "󰏘"
            label: "Wallpaper"
            sublabel: allRoot.wallpaperMode === "image" ? "Image" : "Solid color"
            onClicked: toggleWallpaperProcess.running = true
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

    Item {
        width: parent.width; height: 24

        MouseArea {
            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
            onClicked: allRoot.notifsExpanded = !allRoot.notifsExpanded
        }

        Text {
            text: "󰂚  Notifications"
            color: Theme.fgAlpha(Config.alphaSecondary)
            font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
            anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
        }

        Text {
            text: SystemState.notifications.length.toString()
            color: Theme.fgAlpha(Config.alphaMuted)
            font.family: Theme.fontFamily; font.pixelSize: 11
            anchors.right: notifChevron.left; anchors.rightMargin: 6
            anchors.verticalCenter: parent.verticalCenter
        }

        Text {
            id: notifChevron
            text: allRoot.notifsExpanded ? "󰅃" : "󰅀"
            color: Theme.fgAlpha(Config.alphaMuted)
            font.family: Theme.fontFamily; font.pixelSize: 14
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
        }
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
                width: allRoot.width; height: notifCol.implicitHeight + 10; radius: 4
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
                            font.family: Theme.fontFamily; font.pixelSize: 10; font.weight: Font.DemiBold
                        }
                        Text {
                            text: {
                                if (!notifDelegate.notif || !notifDelegate.notif.time) return "";
                                let d = new Date(notifDelegate.notif.time * 1000);
                                return d.getHours().toString().padStart(2, '0') + ":" +
                                       d.getMinutes().toString().padStart(2, '0');
                            }
                            color: Theme.fgAlpha(Config.alphaMuted)
                            font.family: Theme.fontFamily; font.pixelSize: 10
                        }
                    }

                    Text {
                        text: notifDelegate.notif ? (notifDelegate.notif.summary || "") : ""
                        color: Theme.fg
                        font.family: Theme.fontFamily; font.pixelSize: 12
                        width: parent.width; elide: Text.ElideRight
                    }

                    Text {
                        visible: notifDelegate.notif && (notifDelegate.notif.body || "") !== ""
                        text: notifDelegate.notif ? (notifDelegate.notif.body || "") : ""
                        color: Theme.fgAlpha(Config.alphaMeta)
                        font.family: Theme.fontFamily; font.pixelSize: 11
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
    Process { id: toggleDndProcess; onExited: { dndRefreshTimer.restart() } }
    Timer { id: dndRefreshTimer; interval: 300; repeat: false; onTriggered: fetchDnd.running = true }

    Process {
        id: fetchCaffeine
        command: ["bash", "-c", "pgrep -x hypridle >/dev/null 2>&1 && echo running || echo stopped"]
        stdout: SplitParser { onRead: message => { allRoot.caffeineEnabled = message.trim() === "stopped"; } }
    }
    Process { id: disableIdleProcess; command: ["pkill", "-x", "hypridle"]; onExited: { allRoot.caffeineEnabled = true } }
    Process { id: enableIdleProcess; command: ["bash", "-c", "hypridle &>/dev/null &"]; onExited: { allRoot.caffeineEnabled = false } }

    Process {
        id: fetchTransparency
        command: ["bash", "-c", "cat $HOME/.local/state/quickshell/transparency-mode 2>/dev/null || echo solid"]
        stdout: SplitParser { onRead: message => { allRoot.transparencyMode = message.trim() } }
    }
    Process {
        id: toggleTransparencyProcess
        command: ["bash", "-c", "~/.config/scripts/transparency-toggle.sh global"]
        onExited: { transparencyRefreshTimer.restart() }
    }
    Timer { id: transparencyRefreshTimer; interval: 500; repeat: false; onTriggered: fetchTransparency.running = true }

    Process {
        id: fetchWallpaperMode
        command: ["bash", "-c", "cat $HOME/.local/state/quickshell/wallpaper-mode 2>/dev/null || echo solid"]
        stdout: SplitParser { onRead: message => { allRoot.wallpaperMode = message.trim() } }
    }
    Process {
        id: toggleWallpaperProcess; command: ["bash", "-c", "~/.config/scripts/wallpaper-toggle.sh"]
        onExited: { wallpaperRefreshTimer.restart() }
    }
    Timer { id: wallpaperRefreshTimer; interval: 800; repeat: false; onTriggered: fetchWallpaperMode.running = true }

    Process { id: toggleWifiProcess; command: ["nmcli", "radio", "wifi", SystemState.isRadioEnabled ? "off" : "on"] }
    Process { id: toggleBtProcess; command: ["bluetoothctl", "power", SystemState.btPowered ? "off" : "on"]; onExited: { btRefreshTimer.restart() } }
    Timer { id: btRefreshTimer; interval: 1000; repeat: false; onTriggered: { btPowerCheck.running = true; } }
    Process {
        id: btPowerCheck; command: ["bluetoothctl", "show"]
        stdout: StdioCollector { onStreamFinished: { SystemState.btPowered = text.includes("Powered: yes"); } }
    }
}
