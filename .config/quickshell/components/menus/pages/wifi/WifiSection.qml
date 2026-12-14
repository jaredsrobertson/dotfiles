import QtQuick
import Quickshell
import Quickshell.Io
import "../../../../globals"
import "../../../controls"

Column {
    id: root
    width: parent ? parent.width : 100
    spacing: 6

    property bool scanListExpanded: false

    // Reflects the PRIMARY interface (ethernet wins over wifi) so an
    // ethernet-only machine no longer reads "Disconnected" in the header.
    readonly property bool ethUp: SystemState.primaryNet === "eth" && SystemState.ethState === "connected"
    readonly property bool wifiUp: SystemState.wifiState === "connected"
    readonly property bool anyUp: ethUp || wifiUp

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
            text: root.wifiUp ? SystemState.wifiSsid : (root.ethUp ? "Ethernet" : "Disconnected")
            color: Theme.fg; font.family: Theme.fontFamily; font.pixelSize: Config.menuHeaderSize; font.weight: Font.DemiBold
            anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight
            width: parent.width - 80
        }
        Rectangle {
            id: toggleTrack; width: 38; height: 18; radius: 9; anchors.verticalCenter: parent.verticalCenter
            color: SystemState.isRadioEnabled ? Theme.green : Theme.fgAlpha(Config.alphaMuted)
            Behavior on color { enabled: !SystemState.themeSwitching; ColorAnimation { duration: Config.animNormal } }
            Rectangle {
                width: 14; height: 14; radius: 7; color: Theme.bg
                anchors.verticalCenter: parent.verticalCenter
                x: SystemState.isRadioEnabled ? toggleTrack.width - width - 2 : 2
                Behavior on x { NumberAnimation { duration: Config.animNormal; easing.type: Easing.OutBack } }
            }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: toggleRadioProcess.running = true }
        }
    }

    // Wifi signal + IP — wifi-specific, so only when wifi is the live link
    Text {
        visible: root.wifiUp
        text: SystemState.wifiSignal + "%  ·  " + SystemState.localIp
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
    // Available Networks (collapsible)
    // =========================================================================

    Rectangle { width: parent.width; height: 1; color: Theme.fgAlpha(Config.alphaSeparator) }

    CollapsibleHeader {
        label: "Networks"
        trailing: networkModel.count.toString()
        expanded: root.scanListExpanded
        onToggled: root.scanListExpanded = !root.scanListExpanded
    }

    Item {
        width: parent.width
        height: root.scanListExpanded ? Math.min(netList.contentHeight, 180) : 0
        clip: true; visible: root.scanListExpanded
        Behavior on height { NumberAnimation { duration: Config.animNormal; easing.type: Easing.OutQuint } }

        ListView {
            id: netList; anchors.fill: parent; spacing: 1; model: networkModel
            focus: true; keyNavigationEnabled: true; highlightFollowsCurrentItem: false

            delegate: Item {
                id: delegateRoot
                width: ListView.view.width; height: model.showInput ? 60 : 32
                property bool isHighlighted: ListView.isCurrentItem && netList.activeFocus

                Rectangle {
                    anchors.fill: parent; radius: Config.radiusControl
                    color: delegateRoot.isHighlighted ? Theme.fgAlpha(Config.alphaHover) : (ma.containsMouse ? Theme.fgAlpha(Config.alphaHover) : "transparent")
                    Row {
                        anchors.verticalCenter: model.showInput ? undefined : parent.verticalCenter
                        anchors.top: model.showInput ? parent.top : undefined; anchors.topMargin: model.showInput ? 6 : 0
                        anchors.left: parent.left; anchors.right: parent.right; anchors.leftMargin: 6; anchors.rightMargin: 6; spacing: 6
                        Text { text: model.isSecured ? "󰌾" : " "; color: Theme.fgAlpha(Config.alphaMuted); font.family: Theme.fontFamily; font.pixelSize: Config.textSmall; width: 14; anchors.verticalCenter: parent.verticalCenter }
                        Text { text: model.ssid; color: delegateRoot.isHighlighted ? Theme.accent : Theme.fg; font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize; width: parent.width - 56; elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter }
                        Text { text: model.signal + "%"; color: Theme.fgAlpha(Config.alphaMeta); font.family: Theme.fontFamily; font.pixelSize: Config.textMeta; anchors.verticalCenter: parent.verticalCenter }
                    }
                    Row {
                        anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
                        anchors.margins: 6; visible: model.showInput; spacing: 6
                        Rectangle {
                            width: parent.width - 46; height: 24; radius: Config.radiusSmall; color: Theme.bgAlpha(0.5); border.color: Theme.fgAlpha(Config.alphaBorder)
                            TextInput {
                                id: passInput; anchors.fill: parent; anchors.leftMargin: 8
                                color: Theme.fg; font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                                verticalAlignment: TextInput.AlignVCenter; echoMode: TextInput.Password; clip: true
                                Keys.onReturnPressed: { connectProcess.targetSsid = model.ssid; connectProcess.targetPass = passInput.text; connectProcess.running = true; }
                                Keys.onEscapePressed: netList.forceActiveFocus()
                            }
                        }
                        Rectangle {
                            width: 40; height: 24; radius: Config.radiusSmall; color: Theme.accent
                            Text { anchors.centerIn: parent; text: "GO"; color: Theme.bg; font.family: Theme.fontFamily; font.pixelSize: Config.textMeta; font.weight: Font.Bold }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { connectProcess.targetSsid = model.ssid; connectProcess.targetPass = passInput.text; connectProcess.running = true; } }
                        }
                    }
                    MouseArea {
                        id: ma; anchors.fill: parent; hoverEnabled: true; z: -1; cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            netList.currentIndex = index;
                            if (model.isSecured) networkModel.setProperty(index, "showInput", !model.showInput);
                            else { connectProcess.targetSsid = model.ssid; connectProcess.targetPass = ""; connectProcess.running = true; }
                        }
                    }
                }
                Behavior on height { NumberAnimation { duration: 150; easing.type: Easing.OutExpo } }
            }
        }
    }

    // =========================================================================
    // Data + Processes
    // =========================================================================

    ListModel { id: networkModel }

    Process {
        id: scanProcess
        command: ["nmcli", "-t", "-e", "yes", "-f", "ACTIVE,SSID,SIGNAL,SECURITY", "dev", "wifi", "list", "ifname", SystemState.wifiDevice]
        stdout: StdioCollector {
            onStreamFinished: {
                networkModel.clear();
                let lines = text.split('\n'); let seen = {};
                for (let i = 0; i < lines.length; i++) {
                    let line = lines[i].trim(); if (line === "") continue;
                    let parts = []; let current = "";
                    for (let c = 0; c < line.length; c++) {
                        if (line[c] === '\\' && c + 1 < line.length) { if (line[c + 1] === '\\') { current += '\\'; c++; } else if (line[c + 1] === ':') { current += ':'; c++; } else { current += line[c]; } }
                        else if (line[c] === ':') { parts.push(current); current = ""; } else { current += line[c]; }
                    }
                    parts.push(current);
                    if (parts.length >= 4) {
                        let active = parts[0]; let ssid = parts[1]; let signal = parts[2]; let security = parts[3];
                        if (ssid !== "" && ssid !== "--" && !seen[ssid]) {
                            seen[ssid] = true;
                            if (active === "yes" || ssid === SystemState.wifiSsid) continue;
                            networkModel.append({ "ssid": ssid, "signal": parseInt(signal), "security": security, "isSecured": security !== "" && security !== "--" && security !== "open", "showInput": false });
                        }
                    }
                }
            }
        }
    }

    Component.onCompleted: scanProcess.running = true
    Timer { interval: 10000; running: true; repeat: true; onTriggered: scanProcess.running = true }

    Process { id: toggleRadioProcess; command: ["nmcli", "radio", "wifi", SystemState.isRadioEnabled ? "off" : "on"]; onExited: scanProcess.running = true }
    Process {
        id: connectProcess; property string targetSsid: ""; property string targetPass: ""
        command: targetPass === "" ? ["nmcli", "dev", "wifi", "connect", targetSsid] : ["nmcli", "dev", "wifi", "connect", targetSsid, "password", targetPass]
        onExited: scanProcess.running = true
    }
}
