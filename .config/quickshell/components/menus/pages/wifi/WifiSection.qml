import QtQuick
import Quickshell
import "../../../../globals"
import "../../../controls"

// Wi-Fi + primary connection (Net = NetworkManager via Quickshell.Networking).
Column {
    id: root
    width: parent ? parent.width : 100
    spacing: 6

    property bool scanListExpanded: false

    // Reflects the PRIMARY link (ethernet wins over wifi), like the bar icon.
    readonly property bool ethUp: Net.primary === "eth" && Net.ethUp
    readonly property bool wifiUp: Net.wifiUp
    readonly property bool anyUp: ethUp || wifiUp

    // Scan only while this section exists (the page unloads when hidden).
    Component.onCompleted: Net.setScanning(true)
    Component.onDestruction: Net.setScanning(false)

    // =========================================================================
    // Header — primary connection + wifi radio toggle
    // Glyphs match the bar: wifi bars when on wifi, globe when on ethernet,
    // globe-with-slash when offline (either medium).
    // =========================================================================

    Row {
        width: parent.width; spacing: 8
        Text {
            text: root.wifiUp ? "󰤨" : (root.ethUp ? "󰖟" : "󰖪")
            color: root.anyUp ? Theme.fg : Theme.red
            font.family: Theme.fontFamily; font.pixelSize: Config.menuIconSize
            anchors.verticalCenter: parent.verticalCenter
        }
        Text {
            text: root.wifiUp ? Net.ssid : (root.ethUp ? "Ethernet" : "Disconnected")
            color: Theme.fg; font.family: Theme.fontFamily; font.pixelSize: Config.menuHeaderSize; font.weight: Font.DemiBold
            anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight
            width: parent.width - 80
        }
        Rectangle {
            id: toggleTrack; width: 38; height: 18; radius: 9; anchors.verticalCenter: parent.verticalCenter
            visible: Net.wifi !== null
            color: Net.radioOn ? Theme.green : Theme.fgAlpha(Config.alphaMuted)
            Behavior on color { enabled: !SystemState.themeSwitching; ColorAnimation { duration: Config.animNormal } }
            Rectangle {
                width: 14; height: 14; radius: 7; color: Theme.bg
                anchors.verticalCenter: parent.verticalCenter
                x: Net.radioOn ? toggleTrack.width - width - 2 : 2
                Behavior on x { NumberAnimation { duration: Config.animNormal; easing.type: Easing.OutBack } }
            }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: Net.setRadio(!Net.radioOn) }
        }
    }

    // Wifi signal + IP — wifi-specific, so only when wifi is the live link
    Text {
        visible: root.wifiUp
        text: Net.signal + "%" + (Net.ip ? "  ·  " + Net.ip : "")
        color: Theme.fgAlpha(Config.alphaSecondary); font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
    }

    // Trusted network = Home idle profile while plugged in (idle-gate.sh)
    Item {
        visible: root.wifiUp && Power.onWifi
        width: parent.width; height: 22
        Text {
            text: "Trusted network  ·  longer idle when plugged in"
            color: Theme.fgAlpha(Config.alphaSecondary); font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - trustTrack.width - 8; elide: Text.ElideRight
        }
        Rectangle {
            id: trustTrack; width: 38; height: 18; radius: 9
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            color: Power.wifiTrusted ? Theme.green : Theme.fgAlpha(Config.alphaMuted)
            Behavior on color { enabled: !SystemState.themeSwitching; ColorAnimation { duration: Config.animNormal } }
            Rectangle {
                width: 14; height: 14; radius: 7; color: Theme.bg
                anchors.verticalCenter: parent.verticalCenter
                x: Power.wifiTrusted ? trustTrack.width - width - 2 : 2
                Behavior on x { NumberAnimation { duration: Config.animNormal; easing.type: Easing.OutBack } }
            }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: Power.toggleTrust() }
        }
    }

    // --- Live Speed (primary interface — eth or wifi) ---
    Row {
        width: parent.width; spacing: 0
        visible: root.anyUp

        Row {
            width: parent.width / 2; spacing: 6
            Text { text: "󰁅"; color: Theme.green; font.family: Theme.fontFamily; font.pixelSize: 14; anchors.verticalCenter: parent.verticalCenter }
            Text { text: SystemState.formatSpeed(SystemState.netDownSpeed); color: Theme.fg; font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize; anchors.verticalCenter: parent.verticalCenter }
        }
        Row {
            width: parent.width / 2; spacing: 6
            Text { text: "󰁝"; color: Theme.accent; font.family: Theme.fontFamily; font.pixelSize: 14; anchors.verticalCenter: parent.verticalCenter }
            Text { text: SystemState.formatSpeed(SystemState.netUpSpeed); color: Theme.fg; font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize; anchors.verticalCenter: parent.verticalCenter }
        }
    }

    // =========================================================================
    // Available Networks (collapsible). Known / open: click connects.
    // Secured + unknown: click opens a password field (Enter or GO).
    // =========================================================================

    Rectangle { width: parent.width; height: 1; color: Theme.fgAlpha(Config.alphaSeparator); visible: Net.wifi !== null }

    CollapsibleHeader {
        visible: Net.wifi !== null
        label: "Networks"
        trailing: Net.available.length.toString()
        expanded: root.scanListExpanded
        onToggled: root.scanListExpanded = !root.scanListExpanded
    }

    Item {
        width: parent.width
        height: root.scanListExpanded ? Math.min(netList.contentHeight, 180) : 0
        clip: true; visible: root.scanListExpanded
        Behavior on height { NumberAnimation { duration: Config.animNormal; easing.type: Easing.OutQuint } }

        ListView {
            id: netList; anchors.fill: parent; spacing: 1; model: Net.available
            SmoothScroll { flickable: netList }
            focus: true; keyNavigationEnabled: true; highlightFollowsCurrentItem: false

            delegate: Item {
                id: delegateRoot
                required property var modelData
                required property int index
                readonly property var net: modelData
                readonly property bool secured: Net.needsPassword(net)
                property bool showInput: false
                property bool failed: false
                width: ListView.view.width; height: showInput ? 60 : 32
                property bool isHighlighted: ListView.isCurrentItem && netList.activeFocus

                function join() {
                    failed = false;
                    if (showInput && passInput.text !== "") delegateRoot.net.connectWithPsk(passInput.text);
                    else delegateRoot.net.connect();
                }

                Connections {
                    target: delegateRoot.net
                    function onConnectionFailed(reason) { delegateRoot.failed = true; delegateRoot.showInput = true; }
                }

                Rectangle {
                    anchors.fill: parent; radius: Config.radiusControl
                    color: delegateRoot.isHighlighted ? Theme.fgAlpha(Config.alphaHover) : (ma.containsMouse ? Theme.fgAlpha(Config.alphaHover) : "transparent")
                    Row {
                        anchors.verticalCenter: delegateRoot.showInput ? undefined : parent.verticalCenter
                        anchors.top: delegateRoot.showInput ? parent.top : undefined; anchors.topMargin: delegateRoot.showInput ? 6 : 0
                        anchors.left: parent.left; anchors.right: parent.right; anchors.leftMargin: 6; anchors.rightMargin: 6; spacing: 6
                        Text { text: delegateRoot.secured ? "󰌾" : " "; color: Theme.fgAlpha(Config.alphaMuted); font.family: Theme.fontFamily; font.pixelSize: Config.textSmall; width: 14; anchors.verticalCenter: parent.verticalCenter }
                        Text {
                            text: delegateRoot.net.name + (delegateRoot.net.stateChanging ? "  …" : "") + (delegateRoot.failed ? "  · failed" : "")
                            color: delegateRoot.failed ? Theme.red : (delegateRoot.isHighlighted ? Theme.accent : Theme.fg)
                            font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize; width: parent.width - 56; elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter
                        }
                        Text { text: Math.round(delegateRoot.net.signalStrength * 100) + "%"; color: Theme.fgAlpha(Config.alphaMeta); font.family: Theme.fontFamily; font.pixelSize: Config.textMeta; anchors.verticalCenter: parent.verticalCenter }
                    }
                    Row {
                        anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
                        anchors.margins: 6; visible: delegateRoot.showInput; spacing: 6
                        Rectangle {
                            width: parent.width - 46; height: 24; radius: Config.radiusSmall; color: Theme.bgAlpha(0.5); border.color: Theme.fgAlpha(Config.alphaBorder)
                            TextInput {
                                id: passInput; anchors.fill: parent; anchors.leftMargin: 8
                                color: Theme.fg; font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                                verticalAlignment: TextInput.AlignVCenter; echoMode: TextInput.Password; clip: true
                                Keys.onReturnPressed: delegateRoot.join()
                                Keys.onEscapePressed: netList.forceActiveFocus()
                            }
                        }
                        Rectangle {
                            width: 40; height: 24; radius: Config.radiusSmall; color: Theme.accent
                            Text { anchors.centerIn: parent; text: "GO"; color: Theme.bg; font.family: Theme.fontFamily; font.pixelSize: Config.textMeta; font.weight: Font.Bold }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: delegateRoot.join() }
                        }
                    }
                    MouseArea {
                        id: ma; anchors.fill: parent; hoverEnabled: true; z: -1; cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            netList.currentIndex = delegateRoot.index;
                            if (delegateRoot.secured) { delegateRoot.showInput = !delegateRoot.showInput; if (delegateRoot.showInput) passInput.forceActiveFocus(); }
                            else delegateRoot.join();
                        }
                    }
                }
                Behavior on height { NumberAnimation { duration: 150; easing.type: Easing.OutExpo } }
            }
        }
    }
}
