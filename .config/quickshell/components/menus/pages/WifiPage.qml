import QtQuick
import Quickshell
import Quickshell.Io
import "../../../globals"

Column {
    id: wifiRoot
    width: parent ? parent.width : Config.menuWidth - 2 * Config.menuPadding
    spacing: 6

    // --- Connected Network + Radio Toggle ---
    Row {
        width: parent.width; spacing: 8
        Text {
            text: SystemState.wifiState === "connected" ? "󰤨" : "󰤭"
            color: SystemState.wifiState === "connected" ? Theme.fg : Theme.red
            font.family: Theme.fontFamily; font.pixelSize: Config.menuIconSize
            anchors.verticalCenter: parent.verticalCenter
        }
        Text {
            text: SystemState.wifiState === "connected" ? SystemState.wifiSsid : "Disconnected"
            color: Theme.fg; font.family: Theme.fontFamily; font.pixelSize: Config.menuHeaderSize; font.weight: Font.DemiBold
            anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight
            width: parent.width - 80
        }
        Rectangle {
            id: toggleTrack; width: 38; height: 18; radius: 9; anchors.verticalCenter: parent.verticalCenter
            color: SystemState.isRadioEnabled ? Theme.green : Theme.fgAlpha(Config.alphaMuted)
            Behavior on color { ColorAnimation { duration: 250 } }
            Rectangle {
                width: 14; height: 14; radius: 7; color: Theme.bg
                anchors.verticalCenter: parent.verticalCenter
                x: SystemState.isRadioEnabled ? toggleTrack.width - width - 2 : 2
                Behavior on x { NumberAnimation { duration: Config.animNormal; easing.type: Easing.OutBack } }
            }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: toggleRadioProcess.running = true }
        }
    }

    Text {
        visible: SystemState.wifiState === "connected"
        text: SystemState.wifiSignal + "%  ·  " + SystemState.localIp
        color: Theme.fgAlpha(Config.alphaSecondary); font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
    }

    Rectangle { width: parent.width; height: 1; color: Theme.fgAlpha(Config.alphaSeparator) }

    // --- Scan List ---
    Item {
        width: parent.width; height: 210; clip: true
        ListView {
            id: netList; anchors.fill: parent; spacing: 1; model: networkModel
            focus: true
            keyNavigationEnabled: true
            highlightFollowsCurrentItem: false

            // Keyboard: Enter to connect or toggle password input
            Keys.onReturnPressed: {
                if (netList.currentIndex < 0 || netList.currentIndex >= networkModel.count) return;
                let item = networkModel.get(netList.currentIndex);
                if (item.isSecured) {
                    networkModel.setProperty(netList.currentIndex, "showInput", !item.showInput);
                } else {
                    connectProcess.targetSsid = item.ssid;
                    connectProcess.targetPass = "";
                    connectProcess.running = true;
                }
            }

            delegate: Item {
                id: delegateRoot
                width: ListView.view.width; height: model.showInput ? 60 : 32

                property bool isHighlighted: ListView.isCurrentItem && netList.activeFocus

                Rectangle {
                    anchors.fill: parent; radius: 4
                    color: delegateRoot.isHighlighted ? Theme.fgAlpha(Config.alphaHover) : (ma.containsMouse ? Theme.fgAlpha(Config.alphaHover) : "transparent")
                    Row {
                        anchors.verticalCenter: model.showInput ? undefined : parent.verticalCenter
                        anchors.top: model.showInput ? parent.top : undefined; anchors.topMargin: model.showInput ? 6 : 0
                        anchors.left: parent.left; anchors.right: parent.right; anchors.leftMargin: 6; anchors.rightMargin: 6; spacing: 6
                        Text { text: model.isSecured ? "󰌾" : " "; color: Theme.fgAlpha(Config.alphaMuted); font.family: Theme.fontFamily; font.pixelSize: 12; width: 14; anchors.verticalCenter: parent.verticalCenter }
                        Text { text: model.ssid; color: delegateRoot.isHighlighted ? Theme.accent : Theme.fg; font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize; width: parent.width - 56; elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter }
                        Text { text: model.signal + "%"; color: Theme.fgAlpha(Config.alphaMeta); font.family: Theme.fontFamily; font.pixelSize: 11; anchors.verticalCenter: parent.verticalCenter }
                    }
                    Row {
                        anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
                        anchors.margins: 6; visible: model.showInput; spacing: 6
                        Rectangle {
                            width: parent.width - 46; height: 24; radius: 4; color: Theme.bgAlpha(0.5); border.color: Theme.fgAlpha(Config.alphaBorder)
                            TextInput {
                                id: passInput; anchors.fill: parent; anchors.leftMargin: 8
                                color: Theme.fg; font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                                verticalAlignment: TextInput.AlignVCenter; echoMode: TextInput.Password; clip: true
                                // Enter in password field triggers connect
                                Keys.onReturnPressed: {
                                    connectProcess.targetSsid = model.ssid;
                                    connectProcess.targetPass = passInput.text;
                                    connectProcess.running = true;
                                }
                                // Escape returns focus to the list
                                Keys.onEscapePressed: netList.forceActiveFocus()
                            }
                        }
                        Rectangle {
                            width: 40; height: 24; radius: 4; color: Theme.accent
                            Text { anchors.centerIn: parent; text: "GO"; color: Theme.bg; font.family: Theme.fontFamily; font.pixelSize: 11; font.weight: Font.Bold }
                            MouseArea {
                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    connectProcess.targetSsid = model.ssid;
                                    connectProcess.targetPass = passInput.text;
                                    connectProcess.running = true;
                                }
                            }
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
        Rectangle {
            anchors.bottom: parent.bottom; width: parent.width; height: 48
            visible: netList.contentHeight > netList.height
            gradient: Gradient {
                GradientStop { position: 0.0; color: "transparent" }
                GradientStop { position: 1.0; color: Theme.bgAlpha(Config.menuOpacity) }
            }
        }
    }

    // --- Scan Model + Processes ---
    ListModel { id: networkModel }

    Process {
        id: scanProcess
        command: ["nmcli", "-t", "-e", "yes", "-f", "ACTIVE,SSID,SIGNAL,SECURITY", "dev", "wifi", "list", "ifname", SystemState.wifiDevice]
        stdout: StdioCollector {
            onStreamFinished: {
                networkModel.clear();
                let lines = text.split('\n'); let seen = {};
                for (let i = 0; i < lines.length; i++) {
                    let line = lines[i].trim();
                    if (line === "") continue;

                    // Parse nmcli -t escaped output:
                    //   \: = literal colon within a field
                    //   \\ = literal backslash
                    let parts = [];
                    let current = "";
                    for (let c = 0; c < line.length; c++) {
                        if (line[c] === '\\' && c + 1 < line.length) {
                            if (line[c + 1] === '\\') {
                                current += '\\'; c++;
                            } else if (line[c + 1] === ':') {
                                current += ':'; c++;
                            } else {
                                current += line[c];
                            }
                        } else if (line[c] === ':') {
                            parts.push(current); current = "";
                        } else {
                            current += line[c];
                        }
                    }
                    parts.push(current);

                    if (parts.length >= 4) {
                        let active = parts[0];
                        let ssid = parts[1];
                        let signal = parts[2];
                        let security = parts[3];

                        if (ssid !== "" && ssid !== "--" && !seen[ssid]) {
                            seen[ssid] = true;
                            if (active === "yes") continue;
                            if (ssid === SystemState.wifiSsid) continue;
                            networkModel.append({
                                "ssid": ssid,
                                "signal": parseInt(signal),
                                "security": security,
                                "isSecured": security !== "" && security !== "--" && security !== "open",
                                "showInput": false
                            });
                        }
                    }
                }
            }
        }
    }

    Component.onCompleted: scanProcess.running = true
    Timer { interval: 10000; running: true; repeat: true; onTriggered: scanProcess.running = true }

    // --- Action Processes ---
    Process { id: toggleRadioProcess; command: ["nmcli", "radio", "wifi", SystemState.isRadioEnabled ? "off" : "on"]; onExited: scanProcess.running = true }
    Process {
        id: connectProcess; property string targetSsid: ""; property string targetPass: ""
        command: targetPass === ""
            ? ["nmcli", "dev", "wifi", "connect", targetSsid]
            : ["nmcli", "dev", "wifi", "connect", targetSsid, "password", targetPass]
        onExited: scanProcess.running = true
    }
}
