import QtQuick
import Quickshell
import Quickshell.Io
import "../../../../globals"

Column {
    id: root
    width: parent ? parent.width : 100
    spacing: 4

    property bool btScanning: false

    // Header + Power Toggle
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
            width: 38
            height: 18
            radius: 9
            anchors.verticalCenter: parent.verticalCenter
            color: SystemState.btPowered ? Theme.accent : Theme.fgAlpha(Config.alphaMuted)
            Behavior on color { ColorAnimation { duration: 250 } }

            Rectangle {
                width: 14
                height: 14
                radius: 7
                color: Theme.bg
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

    // Connected devices
    Column {
        width: parent.width
        spacing: 2
        visible: SystemState.btPowered && SystemState.btConnected.length > 0

        Repeater {
            model: SystemState.btConnected.length

            Rectangle {
                id: btConnDelegate
                property var dev: SystemState.btConnected[index]
                width: root.width
                height: 32
                radius: 4
                color: btConnMa.containsMouse ? Theme.fgAlpha(Config.alphaHover) : "transparent"

                Row {
                    anchors.left: parent.left
                    anchors.leftMargin: 6
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 8

                    Text {
                        text: btConnDelegate.dev.icon || "󰂱"
                        color: Theme.accent
                        font.family: Theme.fontFamily
                        font.pixelSize: 14
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    Text {
                        text: btConnDelegate.dev.name || btConnDelegate.dev.mac
                        color: Theme.fg
                        font.family: Theme.fontFamily
                        font.pixelSize: Config.menuTextSize
                        width: root.width - 80
                        elide: Text.ElideRight
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }

                Text {
                    visible: btConnDelegate.dev.battery >= 0
                    text: btConnDelegate.dev.battery + "%"
                    color: btConnDelegate.dev.battery <= 20 ? Theme.red : Theme.fgAlpha(Config.alphaMeta)
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                    anchors.right: btDisconnBtn.left
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                }

                Text {
                    id: btDisconnBtn
                    text: "󰂲"
                    color: btDisconnMa.containsMouse ? Theme.red : Theme.fgAlpha(Config.alphaMuted)
                    font.family: Theme.fontFamily
                    font.pixelSize: 12
                    anchors.right: parent.right
                    anchors.rightMargin: 6
                    anchors.verticalCenter: parent.verticalCenter
                    visible: btConnMa.containsMouse
                    Behavior on color { ColorAnimation { duration: 150 } }

                    MouseArea {
                        id: btDisconnMa
                        anchors.fill: parent
                        anchors.margins: -4
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            btAction.command = ["bluetoothctl", "disconnect", btConnDelegate.dev.mac]
                            btAction.running = true
                            btRefreshTimer.restart()
                        }
                    }
                }

                MouseArea {
                    id: btConnMa
                    anchors.fill: parent
                    hoverEnabled: true
                    z: -1
                }
            }
        }
    }

    // Paired devices
    Column {
        width: parent.width
        spacing: 2
        visible: SystemState.btPowered && btDeviceModel.count > 0

        Repeater {
            model: btDeviceModel.count

            Rectangle {
                id: btPairedDelegate
                property var dev: index < btDeviceModel.count ? btDeviceModel.get(index) : null
                width: root.width
                height: 28
                radius: 4
                color: btPairedMa.containsMouse ? Theme.fgAlpha(Config.alphaHover) : "transparent"

                Row {
                    anchors.left: parent.left
                    anchors.leftMargin: 6
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 8

                    Text {
                        text: btPairedDelegate.dev ? (btPairedDelegate.dev.icon || "󰂱") : "󰂱"
                        color: Theme.fgAlpha(Config.alphaMuted)
                        font.family: Theme.fontFamily
                        font.pixelSize: 12
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    Text {
                        text: btPairedDelegate.dev ? btPairedDelegate.dev.label : ""
                        color: btPairedMa.containsMouse ? Theme.accent : Theme.fgAlpha(Config.alphaSecondary)
                        font.family: Theme.fontFamily
                        font.pixelSize: Config.menuTextSize
                        width: root.width - 60
                        elide: Text.ElideRight
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }

                MouseArea {
                    id: btPairedMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (!btPairedDelegate.dev) return
                        btAction.command = ["bluetoothctl", "connect", btPairedDelegate.dev.mac]
                        btAction.running = true
                        btRefreshTimer.restart()
                    }
                }
            }
        }
    }

    // Scan button
    Text {
        visible: SystemState.btPowered
        text: root.btScanning ? "Scanning..." : "Scan for devices"
        color: btScanMa.containsMouse ? Theme.accent : Theme.fgAlpha(Config.alphaMuted)
        font.family: Theme.fontFamily
        font.pixelSize: 11
        Behavior on color { ColorAnimation { duration: 150 } }

        MouseArea {
            id: btScanMa
            anchors.fill: parent
            anchors.margins: -4
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                root.btScanning = true
                btScan.running = true
                btScanStopTimer.restart()
            }
        }
    }

    // =========================================================================
    // Data + Processes
    // =========================================================================

    ListModel { id: btDeviceModel }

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
                    let name = parts.slice(1).join('|')
                    if (connMacs[mac]) continue
                    let icon = "󰂱"
                    let nl = name.toLowerCase()
                    if (nl.includes("airpod") || nl.includes("headphone") || nl.includes("buds") || nl.includes("ear")) icon = "󰋋"
                    else if (nl.includes("speaker") || nl.includes("sound")) icon = "󰓃"
                    else if (nl.includes("keyboard")) icon = "󰌌"
                    else if (nl.includes("mouse") || nl.includes("trackpad")) icon = "󰍽"
                    else if (nl.includes("controller") || nl.includes("gamepad") || nl.includes("xbox") || nl.includes("dualsense")) icon = "󰊗"
                    else if (nl.includes("phone") || nl.includes("pixel") || nl.includes("galaxy") || nl.includes("iphone")) icon = "󰏲"
                    btDeviceModel.append({ label: name || mac, mac: mac, icon: icon })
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
                    let name = parts[1] || mac
                    let battery = parseInt(parts[2]) || -1
                    let nl = name.toLowerCase()
                    let icon = "󰂱"
                    if (nl.includes("airpod") || nl.includes("headphone") || nl.includes("buds") || nl.includes("ear")) icon = "󰋋"
                    else if (nl.includes("speaker") || nl.includes("sound")) icon = "󰓃"
                    else if (nl.includes("keyboard")) icon = "󰌌"
                    else if (nl.includes("mouse")) icon = "󰍽"
                    else if (nl.includes("controller") || nl.includes("gamepad")) icon = "󰊗"
                    else if (nl.includes("phone")) icon = "󰏲"
                    devices.push({ mac: mac, name: name, battery: battery, icon: icon })
                }
                SystemState.btConnected = devices
                SystemState.btPowered = true
            }
        }
        onExited: function(exitCode) {
            if (exitCode !== 0) btPowerCheck.running = true
        }
    }

    Component.onCompleted: {
        btFetchDevices.running = true
        btFetchConnected.running = true
    }

    Timer {
        id: btRefreshTimer
        interval: 1500
        repeat: false
        onTriggered: {
            btFetchConnected.running = true
            btFetchDevices.running = true
        }
    }

    Timer {
        interval: 5000
        running: true
        repeat: true
        onTriggered: {
            btFetchConnected.running = true
            btFetchDevices.running = true
        }
    }

    Process {
        id: btAction
        onExited: btRefreshTimer.restart()
    }

    Process {
        id: btPowerToggle
        onExited: {
            btRefreshTimer.restart()
            btPowerCheck.running = true
        }
    }

    Process {
        id: btPowerCheck
        command: ["bluetoothctl", "show"]
        stdout: StdioCollector {
            onStreamFinished: {
                SystemState.btPowered = text.includes("Powered: yes")
            }
        }
    }

    Process {
        id: btScan
        command: ["bluetoothctl", "scan", "on"]
        onExited: btFetchDevices.running = true
    }

    Timer {
        id: btScanStopTimer
        interval: 10000
        repeat: false
        onTriggered: {
            btScanStop.running = true
            root.btScanning = false
            btFetchDevices.running = true
        }
    }

    Process {
        id: btScanStop
        command: ["bluetoothctl", "scan", "off"]
    }
}
