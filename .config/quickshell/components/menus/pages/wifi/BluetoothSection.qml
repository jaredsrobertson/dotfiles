import QtQuick
import Quickshell
import Quickshell.Bluetooth
import "../../../../globals"
import "../../../controls"

// Bluetooth (Bt = BlueZ via Quickshell.Bluetooth): power, connected devices
// with battery, paired devices (click = connect), discovery (click = pair,
// then trust + connect). Pairing has no PIN/confirmation agent: works for
// "just works" devices (mice, headsets, controllers); a device that asks for
// a PIN needs `bluetoothctl` once.
Column {
    id: root
    width: parent ? parent.width : 100
    spacing: 4

    property bool devicesExpanded: false
    property bool showNameless: false   // reveal address-only (unnamed) discovered devices

    readonly property var discovered: Bt.discovered.filter(d => root.showNameless || !Bt.nameless(d))

    // Called by WifiPage when the menu closes: stop discovery.
    function clearDiscovered() { Bt.setScanning(false) }

    // Discovery runs for 15 s per click.
    Timer { id: scanStop; interval: 15000; onTriggered: Bt.setScanning(false) }

    // =========================================================================
    // Header + Power Toggle  (always visible — parallel to wifi header)
    // =========================================================================

    Row {
        width: parent.width
        spacing: 8
        visible: Bt.available

        Text {
            text: Bt.powered ? "󰂯" : "󰂲"
            color: Bt.powered ? Theme.fg : Theme.red
            font.family: Theme.fontFamily; font.pixelSize: Config.menuIconSize
            anchors.verticalCenter: parent.verticalCenter
        }

        Text {
            text: "Bluetooth"
            color: Theme.fg
            font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize; font.weight: Font.DemiBold
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - 70
        }

        Rectangle {
            id: btToggleTrack
            width: 38; height: 18; radius: 9
            anchors.verticalCenter: parent.verticalCenter
            color: Bt.powered ? Theme.accent : Theme.fgAlpha(Config.alphaMuted)
            Behavior on color { enabled: !SystemState.themeSwitching; ColorAnimation { duration: Config.animNormal } }

            Rectangle {
                width: 14; height: 14; radius: 7; color: Theme.bg
                anchors.verticalCenter: parent.verticalCenter
                x: Bt.powered ? btToggleTrack.width - width - 2 : 2
                Behavior on x { NumberAnimation { duration: Config.animNormal; easing.type: Easing.OutBack } }
            }

            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: Bt.setPowered(!Bt.powered) }
        }
    }

    // Connected devices — always visible (parallel to connected wifi network)
    Column {
        width: parent.width; spacing: 2
        visible: Bt.powered && Bt.connected.length > 0

        Repeater {
            model: Bt.connected

            Rectangle {
                id: connDelegate
                required property var modelData
                readonly property int batt: Bt.battery(modelData)
                width: root.width; height: Config.rowHeight; radius: Config.radiusControl
                color: connMa.containsMouse ? Theme.fgAlpha(Config.alphaHover) : "transparent"

                Row {
                    anchors.left: parent.left; anchors.leftMargin: 6
                    anchors.verticalCenter: parent.verticalCenter; spacing: 8
                    Text {
                        text: Bt.glyph(connDelegate.modelData)
                        color: Theme.accent; font.family: Theme.fontFamily; font.pixelSize: 14
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Text {
                        text: Bt.label(connDelegate.modelData)
                        color: Theme.fg; font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                        width: root.width - 80; elide: Text.ElideRight
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }

                Text {
                    visible: connDelegate.batt >= 0
                    text: connDelegate.batt + "%"
                    color: connDelegate.batt <= 20 ? Theme.red : Theme.fgAlpha(Config.alphaMeta)
                    font.family: Theme.fontFamily; font.pixelSize: Config.textMeta
                    anchors.right: disconnBtn.left; anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                }

                Text {
                    id: disconnBtn
                    text: "󰂲"
                    color: disconnMa.containsMouse ? Theme.red : Theme.fgAlpha(Config.alphaMuted)
                    font.family: Theme.fontFamily; font.pixelSize: Config.textSmall
                    anchors.right: parent.right; anchors.rightMargin: 6
                    anchors.verticalCenter: parent.verticalCenter
                    visible: connMa.containsMouse
                    Behavior on color { enabled: !SystemState.themeSwitching; ColorAnimation { duration: Config.animFast } }

                    MouseArea {
                        id: disconnMa
                        anchors.fill: parent; anchors.margins: -4
                        hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: connDelegate.modelData.disconnect()
                    }
                }
                MouseArea { id: connMa; anchors.fill: parent; hoverEnabled: true; z: -1 }
            }
        }
    }

    // =========================================================================
    // Devices (collapsible) — paired + discovered + scan, mirroring "Networks"
    // =========================================================================

    Rectangle { width: parent.width; height: 1; color: Theme.fgAlpha(Config.alphaSeparator); visible: Bt.powered }

    CollapsibleHeader {
        visible: Bt.powered
        label: "Devices"
        trailing: (Bt.paired.length + root.discovered.length).toString()
        expanded: root.devicesExpanded
        onToggled: root.devicesExpanded = !root.devicesExpanded
    }

    Column {
        width: parent.width; spacing: 4
        visible: Bt.powered && root.devicesExpanded

        // Paired devices (not connected): click connects
        Repeater {
            model: Bt.paired

            Rectangle {
                id: pairedDelegate
                required property var modelData
                readonly property bool busy: modelData.state === BluetoothDeviceState.Connecting
                width: root.width; height: Config.rowHeight; radius: Config.radiusControl
                color: pairedMa.containsMouse ? Theme.fgAlpha(Config.alphaHover) : "transparent"
                opacity: busy ? 0.5 : 1.0

                Row {
                    anchors.left: parent.left; anchors.leftMargin: 6
                    anchors.verticalCenter: parent.verticalCenter; spacing: 8
                    Text {
                        text: Bt.glyph(pairedDelegate.modelData)
                        color: Theme.fgAlpha(Config.alphaMuted)
                        font.family: Theme.fontFamily; font.pixelSize: Config.textSmall
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Text {
                        text: Bt.label(pairedDelegate.modelData) + (pairedDelegate.busy ? "  …" : "")
                        color: pairedMa.containsMouse ? Theme.accent : Theme.fgAlpha(Config.alphaSecondary)
                        font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                        width: root.width - 60; elide: Text.ElideRight
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }
                MouseArea {
                    id: pairedMa
                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: if (!pairedDelegate.busy) pairedDelegate.modelData.connect()
                }
            }
        }

        // Discovered (unpaired) — scrollable, capped height. Click = pair/trust/connect.
        Column {
            width: parent.width; spacing: 2
            visible: Bt.scanning || root.discovered.length > 0

            Text {
                text: "Discovered"
                color: Theme.fgAlpha(Config.alphaMeta)
                font.family: Theme.fontFamily; font.pixelSize: Config.textMeta; topPadding: 4
            }

            Item {
                width: parent.width
                height: Math.min(discoveredList.contentHeight, 150)
                clip: true

                ListView {
                    id: discoveredList
                    SmoothScroll { flickable: discoveredList }
                    anchors.fill: parent
                    model: root.discovered
                    spacing: 1; clip: true
                    boundsBehavior: Flickable.StopAtBounds

                    delegate: Rectangle {
                        id: discDelegate
                        required property var modelData
                        readonly property bool busy: modelData.pairing
                        property bool failed: false

                        // Paired -> trust (auto-reconnect) + connect
                        Connections {
                            target: discDelegate.modelData
                            function onPairedChanged() {
                                if (!discDelegate.modelData.paired) return;
                                discDelegate.modelData.trusted = true;
                                discDelegate.modelData.connect();
                            }
                            function onPairingChanged() {
                                if (!discDelegate.modelData.pairing && !discDelegate.modelData.paired) discDelegate.failed = true;
                            }
                        }
                        width: ListView.view.width; height: Config.rowHeight; radius: Config.radiusControl
                        color: discMa.containsMouse ? Theme.fgAlpha(Config.alphaHover) : "transparent"
                        opacity: busy ? 0.5 : 1.0

                        Row {
                            anchors.left: parent.left; anchors.leftMargin: 6
                            anchors.verticalCenter: parent.verticalCenter; spacing: 8
                            Text {
                                text: Bt.glyph(discDelegate.modelData)
                                color: Theme.fgAlpha(Config.alphaSecondary)
                                font.family: Theme.fontFamily; font.pixelSize: Config.textSmall
                                anchors.verticalCenter: parent.verticalCenter
                            }
                            Text {
                                text: Bt.label(discDelegate.modelData)
                                color: discMa.containsMouse ? Theme.accent : Theme.fg
                                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                                width: root.width - 90; elide: Text.ElideRight
                                anchors.verticalCenter: parent.verticalCenter
                            }
                        }
                        Text {
                            text: discDelegate.busy ? "Pairing…" : (discDelegate.failed ? "Failed" : "Pair")
                            color: Theme.fgAlpha(Config.alphaMuted)
                            font.family: Theme.fontFamily; font.pixelSize: Config.textBadge
                            anchors.right: parent.right; anchors.rightMargin: 8
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        MouseArea {
                            id: discMa
                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (discDelegate.busy) return;
                                discDelegate.failed = false;
                                discDelegate.modelData.pair();
                            }
                        }
                    }
                }
            }
        }

        // Show / hide nameless (address-only) devices
        Text {
            text: (root.showNameless ? "󰛐  Hide unnamed devices" : "󰛐  Show unnamed devices")
            color: namelessMa.containsMouse ? Theme.accent : Theme.fgAlpha(Config.alphaMuted)
            font.family: Theme.fontFamily; font.pixelSize: Config.textMeta; topPadding: 4
            Behavior on color { enabled: !SystemState.themeSwitching; ColorAnimation { duration: Config.animFast } }
            MouseArea {
                id: namelessMa
                anchors.fill: parent; anchors.margins: -4
                hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                onClicked: root.showNameless = !root.showNameless
            }
        }

        // Scan button
        Text {
            text: Bt.scanning ? "Scanning…" : "Scan for devices"
            color: scanMa.containsMouse ? Theme.accent : Theme.fgAlpha(Config.alphaMuted)
            font.family: Theme.fontFamily; font.pixelSize: Config.textMeta; topPadding: 2
            Behavior on color { enabled: !SystemState.themeSwitching; ColorAnimation { duration: Config.animFast } }
            MouseArea {
                id: scanMa
                anchors.fill: parent; anchors.margins: -4
                hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                onClicked: { Bt.setScanning(true); scanStop.restart(); }
            }
        }
    }
}
