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

    // --- Battery detail ---
    property string battTimeRemaining: ""
    property string battPowerDraw: ""

    Component.onCompleted: {
        fetchDnd.running = true;
        fetchCaffeine.running = true;
        fetchTransparency.running = true;
        fetchWallpaperMode.running = true;
        fetchBattDetail.running = true;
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
    // Toggle Grid (2 columns × 3 rows)
    // =========================================================================

    Grid {
        id: toggleGrid
        width: parent.width
        columns: 2
        rowSpacing: 6
        columnSpacing: 6
        property real cellW: (width - columnSpacing) / 2
        property real textW: cellW - 50

        // --- WiFi ---
        Rectangle {
            width: toggleGrid.cellW; height: 52; radius: 8
            color: SystemState.isRadioEnabled && SystemState.wifiState === "connected"
                ? Theme.accentAlpha(Config.alphaActiveButton)
                : Theme.fgAlpha(Config.alphaHover)
            border.color: SystemState.isRadioEnabled && SystemState.wifiState === "connected"
                ? Theme.accent : "transparent"
            border.width: 1

            Row {
                anchors.left: parent.left; anchors.leftMargin: 10
                anchors.verticalCenter: parent.verticalCenter; spacing: 8

                Text {
                    text: SystemState.wifiState === "connected" ? "󰤨" : "󰤭"
                    color: SystemState.isRadioEnabled && SystemState.wifiState === "connected"
                        ? Theme.accent : Theme.fgAlpha(Config.alphaMuted)
                    font.family: Theme.fontFamily; font.pixelSize: 16
                    anchors.verticalCenter: parent.verticalCenter
                }

                Column {
                    anchors.verticalCenter: parent.verticalCenter; spacing: 1
                    Text {
                        text: "WiFi"
                        color: SystemState.isRadioEnabled && SystemState.wifiState === "connected"
                            ? Theme.accent : Theme.fg
                        font.family: Theme.fontFamily; font.pixelSize: 13; font.weight: Font.DemiBold
                        width: toggleGrid.textW; elide: Text.ElideRight
                    }
                    Text {
                        text: SystemState.wifiState === "connected" ? SystemState.wifiSsid : (SystemState.isRadioEnabled ? "Disconnected" : "Off")
                        color: Theme.fgAlpha(Config.alphaMeta)
                        font.family: Theme.fontFamily; font.pixelSize: 10
                        width: toggleGrid.textW; elide: Text.ElideRight
                    }
                }
            }

            MouseArea {
                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                onClicked: toggleWifiProcess.running = true
            }
            Behavior on color { ColorAnimation { duration: Config.animFast } }
        }

        // --- Bluetooth ---
        Rectangle {
            width: toggleGrid.cellW; height: 52; radius: 8
            color: SystemState.btPowered
                ? Theme.accentAlpha(Config.alphaActiveButton)
                : Theme.fgAlpha(Config.alphaHover)
            border.color: SystemState.btPowered ? Theme.accent : "transparent"
            border.width: 1

            Row {
                anchors.left: parent.left; anchors.leftMargin: 10
                anchors.verticalCenter: parent.verticalCenter; spacing: 8

                Text {
                    text: SystemState.btPowered ? "󰂯" : "󰂲"
                    color: SystemState.btPowered ? Theme.accent : Theme.fgAlpha(Config.alphaMuted)
                    font.family: Theme.fontFamily; font.pixelSize: 16
                    anchors.verticalCenter: parent.verticalCenter
                }

                Column {
                    anchors.verticalCenter: parent.verticalCenter; spacing: 1
                    Text {
                        text: "Bluetooth"
                        color: SystemState.btPowered ? Theme.accent : Theme.fg
                        font.family: Theme.fontFamily; font.pixelSize: 13; font.weight: Font.DemiBold
                        width: toggleGrid.textW; elide: Text.ElideRight
                    }
                    Text {
                        text: {
                            if (!SystemState.btPowered) return "Off";
                            if (SystemState.btConnected.length > 0) return SystemState.btConnected[0].name;
                            return "No devices";
                        }
                        color: Theme.fgAlpha(Config.alphaMeta)
                        font.family: Theme.fontFamily; font.pixelSize: 10
                        width: toggleGrid.textW; elide: Text.ElideRight
                    }
                }
            }

            MouseArea {
                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                onClicked: toggleBtProcess.running = true
            }
            Behavior on color { ColorAnimation { duration: Config.animFast } }
        }

        // --- DND ---
        Rectangle {
            width: toggleGrid.cellW; height: 52; radius: 8
            color: allRoot.dndEnabled
                ? Theme.accentAlpha(Config.alphaActiveButton)
                : Theme.fgAlpha(Config.alphaHover)
            border.color: allRoot.dndEnabled ? Theme.accent : "transparent"
            border.width: 1

            Row {
                anchors.left: parent.left; anchors.leftMargin: 10
                anchors.verticalCenter: parent.verticalCenter; spacing: 8

                Text {
                    text: allRoot.dndEnabled ? "󰂛" : "󰂚"
                    color: allRoot.dndEnabled ? Theme.accent : Theme.fgAlpha(Config.alphaMuted)
                    font.family: Theme.fontFamily; font.pixelSize: 16
                    anchors.verticalCenter: parent.verticalCenter
                }

                Column {
                    anchors.verticalCenter: parent.verticalCenter; spacing: 1
                    Text {
                        text: "DND"
                        color: allRoot.dndEnabled ? Theme.accent : Theme.fg
                        font.family: Theme.fontFamily; font.pixelSize: 13; font.weight: Font.DemiBold
                        width: toggleGrid.textW; elide: Text.ElideRight
                    }
                    Text {
                        text: allRoot.dndEnabled ? "Muted" : "Off"
                        color: Theme.fgAlpha(Config.alphaMeta)
                        font.family: Theme.fontFamily; font.pixelSize: 10
                        width: toggleGrid.textW; elide: Text.ElideRight
                    }
                }
            }

            MouseArea {
                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                onClicked: {
                    toggleDndProcess.command = ["makoctl", "mode", "-t", "do-not-disturb"];
                    toggleDndProcess.running = true;
                }
            }
            Behavior on color { ColorAnimation { duration: Config.animFast } }
        }

        // --- Keep Awake ---
        Rectangle {
            width: toggleGrid.cellW; height: 52; radius: 8
            color: allRoot.caffeineEnabled
                ? Theme.accentAlpha(Config.alphaActiveButton)
                : Theme.fgAlpha(Config.alphaHover)
            border.color: allRoot.caffeineEnabled ? Theme.accent : "transparent"
            border.width: 1

            Row {
                anchors.left: parent.left; anchors.leftMargin: 10
                anchors.verticalCenter: parent.verticalCenter; spacing: 8

                Text {
                    text: allRoot.caffeineEnabled ? "󰛊" : "󰾪"
                    color: allRoot.caffeineEnabled ? Theme.accent : Theme.fgAlpha(Config.alphaMuted)
                    font.family: Theme.fontFamily; font.pixelSize: 16
                    anchors.verticalCenter: parent.verticalCenter
                }

                Column {
                    anchors.verticalCenter: parent.verticalCenter; spacing: 1
                    Text {
                        text: "Keep Awake"
                        color: allRoot.caffeineEnabled ? Theme.accent : Theme.fg
                        font.family: Theme.fontFamily; font.pixelSize: 13; font.weight: Font.DemiBold
                        width: toggleGrid.textW; elide: Text.ElideRight
                    }
                    Text {
                        text: allRoot.caffeineEnabled ? "Screen stays on" : "Off"
                        color: Theme.fgAlpha(Config.alphaMeta)
                        font.family: Theme.fontFamily; font.pixelSize: 10
                        width: toggleGrid.textW; elide: Text.ElideRight
                    }
                }
            }

            MouseArea {
                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                onClicked: {
                    if (allRoot.caffeineEnabled) {
                        enableIdleProcess.running = true;
                    } else {
                        disableIdleProcess.running = true;
                    }
                }
            }
            Behavior on color { ColorAnimation { duration: Config.animFast } }
        }

        // --- Transparency ---
        Rectangle {
            width: toggleGrid.cellW; height: 52; radius: 8
            color: allRoot.transparencyMode !== "solid"
                ? Theme.accentAlpha(Config.alphaActiveButton)
                : Theme.fgAlpha(Config.alphaHover)
            border.color: allRoot.transparencyMode !== "solid" ? Theme.accent : "transparent"
            border.width: 1

            Row {
                anchors.left: parent.left; anchors.leftMargin: 10
                anchors.verticalCenter: parent.verticalCenter; spacing: 8

                Text {
                    text: allRoot.transparencyMode === "blur" ? "󰂵" : (allRoot.transparencyMode === "glass" ? "󰌵" : "󰈈")
                    color: allRoot.transparencyMode !== "solid" ? Theme.accent : Theme.fgAlpha(Config.alphaMuted)
                    font.family: Theme.fontFamily; font.pixelSize: 16
                    anchors.verticalCenter: parent.verticalCenter
                }

                Column {
                    anchors.verticalCenter: parent.verticalCenter; spacing: 1
                    Text {
                        text: "Transparency"
                        color: allRoot.transparencyMode !== "solid" ? Theme.accent : Theme.fg
                        font.family: Theme.fontFamily; font.pixelSize: 13; font.weight: Font.DemiBold
                        width: toggleGrid.textW; elide: Text.ElideRight
                    }
                    Text {
                        text: {
                            if (allRoot.transparencyMode === "blur") return "Blur";
                            if (allRoot.transparencyMode === "glass") return "Glass";
                            return "Solid";
                        }
                        color: Theme.fgAlpha(Config.alphaMeta)
                        font.family: Theme.fontFamily; font.pixelSize: 10
                        width: toggleGrid.textW; elide: Text.ElideRight
                    }
                }
            }

            MouseArea {
                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                onClicked: toggleTransparencyProcess.running = true
            }
            Behavior on color { ColorAnimation { duration: Config.animFast } }
        }

        // --- Wallpaper ---
        Rectangle {
            width: toggleGrid.cellW; height: 52; radius: 8
            color: allRoot.wallpaperMode === "image"
                ? Theme.accentAlpha(Config.alphaActiveButton)
                : Theme.fgAlpha(Config.alphaHover)
            border.color: allRoot.wallpaperMode === "image" ? Theme.accent : "transparent"
            border.width: 1

            Row {
                anchors.left: parent.left; anchors.leftMargin: 10
                anchors.verticalCenter: parent.verticalCenter; spacing: 8

                Text {
                    text: allRoot.wallpaperMode === "image" ? "󰸉" : "󰏘"
                    color: allRoot.wallpaperMode === "image" ? Theme.accent : Theme.fgAlpha(Config.alphaMuted)
                    font.family: Theme.fontFamily; font.pixelSize: 16
                    anchors.verticalCenter: parent.verticalCenter
                }

                Column {
                    anchors.verticalCenter: parent.verticalCenter; spacing: 1
                    Text {
                        text: "Wallpaper"
                        color: allRoot.wallpaperMode === "image" ? Theme.accent : Theme.fg
                        font.family: Theme.fontFamily; font.pixelSize: 13; font.weight: Font.DemiBold
                        width: toggleGrid.textW; elide: Text.ElideRight
                    }
                    Text {
                        text: allRoot.wallpaperMode === "image" ? "Image" : "Solid color"
                        color: Theme.fgAlpha(Config.alphaMeta)
                        font.family: Theme.fontFamily; font.pixelSize: 10
                        width: toggleGrid.textW; elide: Text.ElideRight
                    }
                }
            }

            MouseArea {
                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                onClicked: toggleWallpaperProcess.running = true
            }
            Behavior on color { ColorAnimation { duration: Config.animFast } }
        }
    }

    Item { width: 1; height: 8 }
    Rectangle { width: parent.width; height: 1; color: Theme.fgAlpha(Config.alphaSeparator) }
    Item { width: 1; height: 8 }

    // =========================================================================
    // Sliders — Volume + Brightness
    // =========================================================================

    Column {
        width: parent.width; spacing: 10
        VolumeControl { width: parent.width }
        BrightnessControl { width: parent.width }
    }

    Item { width: 1; height: 8 }
    Rectangle { width: parent.width; height: 1; color: Theme.fgAlpha(Config.alphaSeparator) }
    Item { width: 1; height: 6 }

    // =========================================================================
    // Compact Battery Strip
    // =========================================================================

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
            visible: allRoot.battTimeRemaining !== ""
            text: "·"; color: Theme.fgAlpha(Config.alphaMuted)
            font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
            anchors.verticalCenter: parent.verticalCenter
        }

        Text {
            visible: allRoot.battTimeRemaining !== ""
            text: allRoot.battTimeRemaining
            color: Theme.fgAlpha(Config.alphaMeta)
            font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
            anchors.verticalCenter: parent.verticalCenter
        }

        Text {
            visible: allRoot.battPowerDraw !== ""
            text: "·"; color: Theme.fgAlpha(Config.alphaMuted)
            font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
            anchors.verticalCenter: parent.verticalCenter
        }

        Text {
            visible: allRoot.battPowerDraw !== ""
            text: allRoot.battPowerDraw
            color: Theme.fgAlpha(Config.alphaMeta)
            font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
            anchors.verticalCenter: parent.verticalCenter
        }
    }

    // =========================================================================
    // State Fetch Processes
    // =========================================================================

    // --- DND ---
    Process {
        id: fetchDnd
        command: ["makoctl", "mode"]
        stdout: StdioCollector {
            onStreamFinished: {
                allRoot.dndEnabled = text.trim().includes("do-not-disturb");
            }
        }
    }
    Process {
        id: toggleDndProcess
        onExited: { dndRefreshTimer.restart() }
    }
    Timer { id: dndRefreshTimer; interval: 300; repeat: false; onTriggered: fetchDnd.running = true }

    // --- Caffeine (hypridle kill/restart) ---
    Process {
        id: fetchCaffeine
        command: ["bash", "-c", "pgrep -x hypridle >/dev/null 2>&1 && echo running || echo stopped"]
        stdout: SplitParser {
            onRead: message => {
                allRoot.caffeineEnabled = message.trim() === "stopped";
            }
        }
    }
    Process {
        id: disableIdleProcess
        command: ["pkill", "-x", "hypridle"]
        onExited: { allRoot.caffeineEnabled = true }
    }
    Process {
        id: enableIdleProcess
        command: ["bash", "-c", "hypridle &>/dev/null &"]
        onExited: { allRoot.caffeineEnabled = false }
    }

    // --- Transparency ---
    Process {
        id: fetchTransparency
        command: ["bash", "-c", "cat $HOME/.local/state/quickshell/transparency-mode 2>/dev/null || echo solid"]
        stdout: SplitParser {
            onRead: message => { allRoot.transparencyMode = message.trim() }
        }
    }
    Process {
        id: toggleTransparencyProcess
        command: ["bash", "-c", "~/.config/scripts/transparency-toggle.sh global"]
        onExited: { transparencyRefreshTimer.restart() }
    }
    Timer { id: transparencyRefreshTimer; interval: 500; repeat: false; onTriggered: fetchTransparency.running = true }

    // --- Wallpaper ---
    Process {
        id: fetchWallpaperMode
        command: ["bash", "-c", "cat $HOME/.local/state/quickshell/wallpaper-mode 2>/dev/null || echo solid"]
        stdout: SplitParser {
            onRead: message => { allRoot.wallpaperMode = message.trim() }
        }
    }
    Process {
        id: toggleWallpaperProcess
        command: ["bash", "-c", "~/.config/scripts/wallpaper-toggle.sh"]
        onExited: { wallpaperRefreshTimer.restart() }
    }
    Timer { id: wallpaperRefreshTimer; interval: 800; repeat: false; onTriggered: fetchWallpaperMode.running = true }

    // --- WiFi toggle ---
    Process {
        id: toggleWifiProcess
        command: ["nmcli", "radio", "wifi", SystemState.isRadioEnabled ? "off" : "on"]
    }

    // --- Bluetooth toggle ---
    Process {
        id: toggleBtProcess
        command: ["bluetoothctl", "power", SystemState.btPowered ? "off" : "on"]
        onExited: { btRefreshTimer.restart() }
    }
    Timer {
        id: btRefreshTimer; interval: 1000; repeat: false
        onTriggered: {
            btPowerCheck.running = true;
        }
    }
    Process {
        id: btPowerCheck
        command: ["bluetoothctl", "show"]
        stdout: StdioCollector {
            onStreamFinished: { SystemState.btPowered = text.includes("Powered: yes"); }
        }
    }

    // --- Battery detail ---
    Process {
        id: fetchBattDetail
        command: ["bash", "-c",
            "upower -i $(upower -e 2>/dev/null | /usr/bin/grep BAT | head -1) 2>/dev/null | awk -F: '" +
            "/time to empty/  {gsub(/^ +/,\"\",$2); print \"tte=\" $2} " +
            "/time to full/   {gsub(/^ +/,\"\",$2); print \"ttf=\" $2} " +
            "/energy-rate/    {gsub(/^ +/,\"\",$2); print \"rate=\" $2} " +
            "'"
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                let tte = "", ttf = "", rate = "";
                let lines = text.trim().split('\n');
                for (let i = 0; i < lines.length; i++) {
                    let eq = lines[i].indexOf('=');
                    if (eq < 0) continue;
                    let k = lines[i].substring(0, eq);
                    let v = lines[i].substring(eq + 1).trim();
                    if (k === "tte") tte = v;
                    else if (k === "ttf") ttf = v;
                    else if (k === "rate") rate = v;
                }

                if (SystemState.isCharging && ttf) allRoot.battTimeRemaining = ttf;
                else if (!SystemState.isCharging && tte) allRoot.battTimeRemaining = tte;
                else allRoot.battTimeRemaining = "";

                if (rate) {
                    let watts = parseFloat(rate);
                    allRoot.battPowerDraw = watts > 0 ? watts.toFixed(1) + " W" : "";
                } else {
                    allRoot.battPowerDraw = "";
                }
            }
        }
    }
    Timer { interval: 30000; running: true; repeat: true; onTriggered: fetchBattDetail.running = true }
}
