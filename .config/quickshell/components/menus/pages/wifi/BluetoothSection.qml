import QtQuick
import Quickshell
import Quickshell.Io
import "../../../../globals"

Column {
    id: root
    width: parent ? parent.width : 100
    spacing: 4

    property bool btScanning: false
    property bool devicesExpanded: false
    property bool showNameless: false   // reveal MAC-only (unnamed) discovered devices

    // Cleared by WifiPage on menu close so stale scan results don't linger.
    function clearDiscovered() {
        btDiscoveredModel.clear();
        root.btScanning = false;
    }

    function iconForName(name) {
        var nl = (name || "").toLowerCase()
        if (nl.includes("airpod") || nl.includes("headphone") || nl.includes("buds") || nl.includes("ear")) return "󰋋"
        if (nl.includes("speaker") || nl.includes("sound")) return "󰓃"
        if (nl.includes("keyboard")) return "󰌌"
        if (nl.includes("mouse") || nl.includes("trackpad")) return "󰍽"
        if (nl.includes("controller") || nl.includes("gamepad") || nl.includes("xbox") || nl.includes("dualsense")) return "󰊗"
        if (nl.includes("phone") || nl.includes("pixel") || nl.includes("galaxy") || nl.includes("iphone")) return "󰏲"
        return "󰂱"
    }

    // =========================================================================
    // Header + Power Toggle  (always visible — parallel to wifi header)
    // =========================================================================

    Row {
        width: parent.width
        spacing: 8

        Text {
            text: SystemState.btPowered ? "󰂯" : "󰂲"
            color: SystemState.btPowered ? Theme.fg : Theme.red
            font.family: Theme.fontFamily
            font.pixelSize: Config.menuIconSize
            anchors.verticalCenter: parent.verticalCenter
        }

        Text {
            text: "Bluetooth"
            color: Theme.fg
            font.family: Theme.fontFamily
            font.pixelSize: Config.menuTextSize
            font.weight: Font.DemiBold
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - 70
        }

        Rectangle {
            id: btToggleTrack
            width: 38; height: 18; radius: 9
            anchors.verticalCenter: parent.verticalCenter
            color: SystemState.btPowered ? Theme.accent : Theme.fgAlpha(Config.alphaMuted)
            Behavior on color { ColorAnimation { duration: 250 } }

            Rectangle {
                width: 14; height: 14; radius: 7; color: Theme.bg
                anchors.verticalCenter: parent.verticalCenter
                x: SystemState.btPowered ? btToggleTrack.width - width - 2 : 2
                Behavior on x { NumberAnimation { duration: Config.animNormal; easing.type: Easing.OutBack } }
            }

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    btPowerToggle.command = ["bluetoothctl", "power", SystemState.btPowered ? "off" : "on"]
                    btPowerToggle.running = true
                }
            }
        }
    }

    // Connected devices — always visible (parallel to connected wifi network)
    Column {
        width: parent.width; spacing: 2
        visible: SystemState.btPowered && SystemState.btConnected.length > 0

        Repeater {
            model: SystemState.btConnected.length

            Rectangle {
                id: btConnDelegate
                property var dev: SystemState.btConnected[index]
                width: root.width; height: 32; radius: 4
                color: btConnMa.containsMouse ? Theme.fgAlpha(Config.alphaHover) : "transparent"

                Row {
                    anchors.left: parent.left; anchors.leftMargin: 6
                    anchors.verticalCenter: parent.verticalCenter; spacing: 8
                    Text {
                        text: btConnDelegate.dev.icon || "󰂱"
                        color: Theme.accent; font.family: Theme.fontFamily; font.pixelSize: 14
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Text {
                        text: btConnDelegate.dev.name || btConnDelegate.dev.mac
                        color: Theme.fg; font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                        width: root.width - 80; elide: Text.ElideRight
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }

                Text {
                    visible: btConnDelegate.dev.battery >= 0
                    text: btConnDelegate.dev.battery + "%"
                    color: btConnDelegate.dev.battery <= 20 ? Theme.red : Theme.fgAlpha(Config.alphaMeta)
                    font.family: Theme.fontFamily; font.pixelSize: 11
                    anchors.right: btDisconnBtn.left; anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                }

                Text {
                    id: btDisconnBtn
                    text: "󰂲"
                    color: btDisconnMa.containsMouse ? Theme.red : Theme.fgAlpha(Config.alphaMuted)
                    font.family: Theme.fontFamily; font.pixelSize: 12
                    anchors.right: parent.right; anchors.rightMargin: 6
                    anchors.verticalCenter: parent.verticalCenter
                    visible: btConnMa.containsMouse
                    Behavior on color { ColorAnimation { duration: 150 } }

                    MouseArea {
                        id: btDisconnMa
                        anchors.fill: parent; anchors.margins: -4
                        hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            btAction.command = ["bluetoothctl", "disconnect", btConnDelegate.dev.mac]
                            btAction.running = true; btRefreshTimer.restart()
                        }
                    }
                }

                MouseArea { id: btConnMa; anchors.fill: parent; hoverEnabled: true; z: -1 }
            }
        }
    }

    // =========================================================================
    // Devices (collapsible) — paired + discovered + scan, mirroring "Networks"
    // =========================================================================

    Rectangle { width: parent.width; height: 1; color: Theme.fgAlpha(Config.alphaSeparator); visible: SystemState.btPowered }

    Item {
        width: parent.width; height: 24
        visible: SystemState.btPowered
        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.devicesExpanded = !root.devicesExpanded }

        Text {
            text: "Devices"; color: Theme.fgAlpha(Config.alphaSecondary)
            font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
            anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
        }
        Text {
            text: (btDeviceModel.count + btDiscoveredModel.count).toString()
            color: Theme.fgAlpha(Config.alphaMuted); font.family: Theme.fontFamily; font.pixelSize: 11
            anchors.right: devChevron.left; anchors.rightMargin: 6; anchors.verticalCenter: parent.verticalCenter
        }
        Text {
            id: devChevron; text: root.devicesExpanded ? "󰅃" : "󰅀"
            color: Theme.fgAlpha(Config.alphaMuted); font.family: Theme.fontFamily; font.pixelSize: 14
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
        }
    }

    // Collapsible body — visibility toggle (no height-slide to avoid binding
    // loops from the nested contentHeight-bound discovered ListView).
    Column {
        id: devicesBody
        width: parent.width; spacing: 4
        visible: SystemState.btPowered && root.devicesExpanded

        // Paired devices (not currently connected)
        Column {
            width: parent.width; spacing: 2
            visible: btDeviceModel.count > 0

            Repeater {
                model: btDeviceModel.count

                Rectangle {
                    id: btPairedDelegate
                    property var dev: index < btDeviceModel.count ? btDeviceModel.get(index) : null
                    width: root.width; height: 28; radius: 4
                    color: btPairedMa.containsMouse ? Theme.fgAlpha(Config.alphaHover) : "transparent"

                    Row {
                        anchors.left: parent.left; anchors.leftMargin: 6
                        anchors.verticalCenter: parent.verticalCenter; spacing: 8
                        Text {
                            text: btPairedDelegate.dev ? (btPairedDelegate.dev.icon || "󰂱") : "󰂱"
                            color: Theme.fgAlpha(Config.alphaMuted)
                            font.family: Theme.fontFamily; font.pixelSize: 12
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        Text {
                            text: btPairedDelegate.dev ? btPairedDelegate.dev.label : ""
                            color: btPairedMa.containsMouse ? Theme.accent : Theme.fgAlpha(Config.alphaSecondary)
                            font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                            width: root.width - 60; elide: Text.ElideRight
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }

                    MouseArea {
                        id: btPairedMa
                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (!btPairedDelegate.dev) return
                            btAction.command = ["bluetoothctl", "connect", btPairedDelegate.dev.mac]
                            btAction.running = true; btRefreshTimer.restart()
                        }
                    }
                }
            }
        }

        // Discovered (unpaired) — scrollable, capped height. Click = pair/trust/connect.
        Column {
            width: parent.width; spacing: 2
            visible: root.btScanning || btDiscoveredModel.count > 0

            Text {
                text: "Discovered"
                color: Theme.fgAlpha(Config.alphaMeta)
                font.family: Theme.fontFamily; font.pixelSize: 11; topPadding: 4
            }

            Item {
                width: parent.width
                height: Math.min(discoveredList.contentHeight, 150)
                clip: true

                ListView {
                    id: discoveredList
                    anchors.fill: parent
                    model: btDiscoveredModel
                    spacing: 1; clip: true
                    boundsBehavior: Flickable.StopAtBounds

                    delegate: Rectangle {
                        width: ListView.view.width; height: 30; radius: 4
                        color: discMa.containsMouse ? Theme.fgAlpha(Config.alphaHover) : "transparent"
                        opacity: model.pairing ? 0.5 : 1.0

                        Row {
                            anchors.left: parent.left; anchors.leftMargin: 6
                            anchors.verticalCenter: parent.verticalCenter; spacing: 8
                            Text {
                                text: model.icon || "󰂱"
                                color: Theme.fgAlpha(Config.alphaSecondary)
                                font.family: Theme.fontFamily; font.pixelSize: 12
                                anchors.verticalCenter: parent.verticalCenter
                            }
                            Text {
                                text: model.label
                                color: discMa.containsMouse ? Theme.accent : Theme.fg
                                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                                width: root.width - 90; elide: Text.ElideRight
                                anchors.verticalCenter: parent.verticalCenter
                            }
                        }

                        Text {
                            text: model.pairing ? "Pairing…" : "Pair"
                            color: Theme.fgAlpha(Config.alphaMuted)
                            font.family: Theme.fontFamily; font.pixelSize: 10
                            anchors.right: parent.right; anchors.rightMargin: 8
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        MouseArea {
                            id: discMa
                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (model.pairing) return
                                btDiscoveredModel.setProperty(index, "pairing", true)
                                btPairProcess.command = ["bash", Config.scriptsDir + "/bt-pair.sh", model.mac]
                                btPairProcess.running = true
                                btPairRefresh.restart()
                            }
                        }
                    }
                }
            }
        }

        // Show / hide nameless (MAC-only) devices
        Text {
            text: (root.showNameless ? "󰛐  Hide unnamed devices" : "󰛐  Show unnamed devices")
            color: namelessMa.containsMouse ? Theme.accent : Theme.fgAlpha(Config.alphaMuted)
            font.family: Theme.fontFamily; font.pixelSize: 11; topPadding: 4
            Behavior on color { ColorAnimation { duration: 150 } }

            MouseArea {
                id: namelessMa
                anchors.fill: parent; anchors.margins: -4
                hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                onClicked: { root.showNameless = !root.showNameless; btFetchDiscovered.running = true }
            }
        }

        // Scan button
        Text {
            text: root.btScanning ? "Scanning…" : "Scan for devices"
            color: btScanMa.containsMouse ? Theme.accent : Theme.fgAlpha(Config.alphaMuted)
            font.family: Theme.fontFamily; font.pixelSize: 11; topPadding: 2
            Behavior on color { ColorAnimation { duration: 150 } }

            MouseArea {
                id: btScanMa
                anchors.fill: parent; anchors.margins: -4
                hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                onClicked: {
                    root.btScanning = true
                    btDiscoveredModel.clear()
                    btScan.running = true
                    btScanStopTimer.restart()
                }
            }
        }
    }

    // =========================================================================
    // Data + Processes
    // =========================================================================

    ListModel { id: btDeviceModel }      // paired, not connected
    ListModel { id: btDiscoveredModel }  // discovered, not paired

    // True when a device's advertised name is absent or just its MAC
    // (dash- or colon-formatted), i.e. it broadcast no friendly name.
    function _isNameless(name, mac) {
        if (!name) return true
        let n = name.replace(/[-:]/g, "").toLowerCase()
        let m = mac.replace(/[-:]/g, "").toLowerCase()
        return n === m
    }

    Process {
        id: btFetchDevices
        command: ["bash", "-c",
            "bluetoothctl devices Paired 2>/dev/null | while read _ mac name; do echo \"$mac|$name\"; done"]
        stdout: StdioCollector {
            onStreamFinished: {
                btDeviceModel.clear()
                let connMacs = {}
                for (let c = 0; c < SystemState.btConnected.length; c++)
                    connMacs[SystemState.btConnected[c].mac] = true
                let lines = text.trim().split('\n')
                for (let i = 0; i < lines.length; i++) {
                    let parts = lines[i].split('|')
                    if (parts.length < 2 || !parts[0]) continue
                    let mac = parts[0]
                    let name = parts.slice(1).join('|').replace(/\x1b\[[0-9;]*[mGK]/g, '').trim()
                    if (connMacs[mac]) continue
                    btDeviceModel.append({ label: name || mac, mac: mac, icon: root.iconForName(name) })
                }
            }
        }
    }

    Process {
        id: btFetchDiscovered
        command: ["bash", "-c",
            "PAIRED=$(bluetoothctl devices Paired 2>/dev/null | awk '{print $2}'); " +
            "bluetoothctl devices 2>/dev/null | while read _ mac name; do " +
            "echo \"$PAIRED\" | /usr/bin/grep -q \"$mac\" && continue; " +
            "echo \"$mac|$name\"; done"]
        stdout: StdioCollector {
            onStreamFinished: {
                let pairingMacs = {}
                for (let i = 0; i < btDiscoveredModel.count; i++) {
                    let d = btDiscoveredModel.get(i)
                    if (d.pairing) pairingMacs[d.mac] = true
                }
                btDiscoveredModel.clear()
                let lines = text.trim().split('\n')
                for (let i = 0; i < lines.length; i++) {
                    let parts = lines[i].split('|')
                    if (parts.length < 2 || !parts[0]) continue
                    let mac = parts[0]
                    // Strip any embedded ANSI escape (some BLE names carry it) + trim.
                    let name = parts.slice(1).join('|').replace(/\x1b\[[0-9;]*[mGK]/g, '').trim()
                    let nameless = root._isNameless(name, mac)
                    if (nameless && !root.showNameless) continue
                    let label = nameless ? mac : name
                    btDiscoveredModel.append({
                        label: label, mac: mac, icon: root.iconForName(name),
                        pairing: pairingMacs[mac] === true
                    })
                }
            }
        }
    }

    Process {
        id: btFetchConnected
        command: ["bash", "-c",
            "for mac in $(bluetoothctl devices Connected 2>/dev/null | awk '{print $2}'); do " +
            "NAME=$(bluetoothctl info $mac 2>/dev/null | /usr/bin/grep -m1 'Name:' | sed 's/.*Name: //'); " +
            "BATT=$(upower -e 2>/dev/null | /usr/bin/grep -i $mac | head -1 | xargs upower -i 2>/dev/null | " +
            "/usr/bin/grep percentage | awk '{print $2}' | tr -d '%'); " +
            "echo \"$mac|$NAME|${BATT:--1}\"; done"]
        stdout: StdioCollector {
            onStreamFinished: {
                let devices = []
                let lines = text.trim().split('\n')
                for (let i = 0; i < lines.length; i++) {
                    let parts = lines[i].split('|')
                    if (parts.length < 2 || !parts[0]) continue
                    let mac = parts[0]
                    let name = (parts[1] || mac).replace(/\x1b\[[0-9;]*[mGK]/g, '').trim()
                    let battery = parseInt(parts[2]) || -1
                    devices.push({ mac: mac, name: name, battery: battery, icon: root.iconForName(name) })
                }
                SystemState.btConnected = devices
                SystemState.btPowered = true
            }
        }
        onExited: function(exitCode) { if (exitCode !== 0) btPowerCheck.running = true }
    }

    Component.onCompleted: { btFetchDevices.running = true; btFetchConnected.running = true }

    Timer { id: btRefreshTimer; interval: 1500; repeat: false; onTriggered: { btFetchConnected.running = true; btFetchDevices.running = true } }
    Timer { interval: 5000; running: true; repeat: true; onTriggered: { btFetchConnected.running = true; btFetchDevices.running = true } }

    Process { id: btAction; onExited: btRefreshTimer.restart() }
    Process { id: btPowerToggle; onExited: { btRefreshTimer.restart(); btPowerCheck.running = true } }
    Process {
        id: btPowerCheck; command: ["bluetoothctl", "show"]
        stdout: StdioCollector { onStreamFinished: { SystemState.btPowered = text.includes("Powered: yes") } }
    }

    Process {
        id: btPairProcess
        onExited: { btFetchConnected.running = true; btFetchDevices.running = true; btFetchDiscovered.running = true }
    }
    Timer { id: btPairRefresh; interval: 4000; repeat: false; onTriggered: { btFetchConnected.running = true; btFetchDevices.running = true; btFetchDiscovered.running = true } }

    Process {
        id: btScan
        command: ["bluetoothctl", "--timeout", "10", "scan", "on"]
        onExited: { root.btScanning = false; btFetchDiscovered.running = true }
    }
    Timer { id: btScanPoll; interval: 1500; repeat: true; running: root.btScanning; onTriggered: btFetchDiscovered.running = true }
    Timer { id: btScanStopTimer; interval: 10000; repeat: false; onTriggered: { root.btScanning = false; btFetchDiscovered.running = true } }
}
