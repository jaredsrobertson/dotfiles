import QtQuick
import Quickshell
import Quickshell.Io
import "../../../globals"

Column {
    id: wifiRoot
    width: parent ? parent.width : Config.menuWidth - 2 * Config.menuPadding
    spacing: 6

    // --- State ---
    property bool scanListExpanded: false
    property bool btScanning: false

    // =========================================================================
    // WiFi — Connected Network + Radio Toggle
    // =========================================================================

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

    // =========================================================================
    // Connection Details (visible when connected)
    // =========================================================================

    Column {
        width: parent.width; spacing: 0
        visible: SystemState.wifiState === "connected"

        Item { width: 1; height: 4 }
        Rectangle { width: parent.width; height: 1; color: Theme.fgAlpha(Config.alphaSeparator) }
        Item { width: 1; height: 6 }

        // --- Live Speed ---
        Row {
            width: parent.width; spacing: 0

            Row {
                width: parent.width / 2; spacing: 6
                Text {
                    text: "󰁅"; color: Theme.green
                    font.family: Theme.fontFamily; font.pixelSize: 14
                    anchors.verticalCenter: parent.verticalCenter
                }
                Text {
                    text: SystemState.formatSpeed(SystemState.netDownSpeed)
                    color: Theme.fg; font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                    anchors.verticalCenter: parent.verticalCenter
                }
            }

            Row {
                width: parent.width / 2; spacing: 6
                Text {
                    text: "󰁝"; color: Theme.accent
                    font.family: Theme.fontFamily; font.pixelSize: 14
                    anchors.verticalCenter: parent.verticalCenter
                }
                Text {
                    text: SystemState.formatSpeed(SystemState.netUpSpeed)
                    color: Theme.fg; font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
        }

        Item { width: 1; height: 6 }

        // --- Band + Link Speed ---
        Item {
            width: parent.width; height: 22
            visible: SystemState.netBand !== "" || SystemState.netLinkSpeed !== ""
            Text {
                text: "Band"; color: Theme.fgAlpha(Config.alphaSecondary)
                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                text: {
                    let parts = [];
                    if (SystemState.netBand) parts.push(SystemState.netBand);
                    if (SystemState.netFreq > 0) parts.push(SystemState.netFreq + " MHz");
                    if (SystemState.netLinkSpeed) parts.push(SystemState.netLinkSpeed);
                    return parts.join("  ·  ");
                }
                color: Theme.fg; font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                width: parent.width * 0.65; horizontalAlignment: Text.AlignRight; elide: Text.ElideRight
            }
        }

        // --- Gateway ---
        Item {
            width: parent.width; height: 22
            visible: SystemState.netGateway !== ""
            Text {
                text: "Gateway"; color: Theme.fgAlpha(Config.alphaSecondary)
                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                text: SystemState.netGateway
                color: Theme.fg; font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            }
        }

        // --- DNS ---
        Item {
            width: parent.width; height: 22
            visible: SystemState.netDns !== ""
            Text {
                text: "DNS"; color: Theme.fgAlpha(Config.alphaSecondary)
                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                text: SystemState.netDns
                color: Theme.fg; font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                width: parent.width * 0.65; horizontalAlignment: Text.AlignRight; elide: Text.ElideRight
            }
        }
    }

    // =========================================================================
    // Available Networks (collapsible)
    // =========================================================================

    Rectangle { width: parent.width; height: 1; color: Theme.fgAlpha(Config.alphaSeparator) }

    Item {
        width: parent.width; height: 24

        MouseArea {
            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
            onClicked: wifiRoot.scanListExpanded = !wifiRoot.scanListExpanded
        }

        Text {
            text: "Networks"
            color: Theme.fgAlpha(Config.alphaSecondary)
            font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
            anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
        }

        Text {
            text: networkModel.count.toString()
            color: Theme.fgAlpha(Config.alphaMuted)
            font.family: Theme.fontFamily; font.pixelSize: 11
            anchors.right: expandChevron.left; anchors.rightMargin: 6
            anchors.verticalCenter: parent.verticalCenter
        }

        Text {
            id: expandChevron
            text: wifiRoot.scanListExpanded ? "󰅃" : "󰅀"
            color: Theme.fgAlpha(Config.alphaMuted)
            font.family: Theme.fontFamily; font.pixelSize: 14
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
        }
    }

    Item {
        width: parent.width
        height: wifiRoot.scanListExpanded ? Math.min(netList.contentHeight, 180) : 0
        clip: true
        visible: wifiRoot.scanListExpanded

        Behavior on height { NumberAnimation { duration: Config.animNormal; easing.type: Easing.OutQuint } }

        ListView {
            id: netList; anchors.fill: parent; spacing: 1; model: networkModel
            focus: true
            keyNavigationEnabled: true
            highlightFollowsCurrentItem: false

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
                                Keys.onReturnPressed: {
                                    connectProcess.targetSsid = model.ssid;
                                    connectProcess.targetPass = passInput.text;
                                    connectProcess.running = true;
                                }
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
            anchors.bottom: parent.bottom; width: parent.width; height: 24
            visible: netList.contentHeight > netList.height
            gradient: Gradient {
                GradientStop { position: 0.0; color: "transparent" }
                GradientStop { position: 1.0; color: Theme.bgAlpha(Config.menuOpacity) }
            }
        }
    }

    // =========================================================================
    // Bluetooth Section
    // =========================================================================

    Item { width: 1; height: 2 }
    Rectangle { width: parent.width; height: 1; color: Theme.fgAlpha(Config.alphaSeparator) }
    Item { width: 1; height: 4 }

    // --- BT Header + Power Toggle ---
    Row {
        width: parent.width; spacing: 8
        Text {
            text: SystemState.btPowered ? "󰂯" : "󰂲"
            color: SystemState.btPowered ? Theme.fg : Theme.red
            font.family: Theme.fontFamily; font.pixelSize: Config.menuIconSize
            anchors.verticalCenter: parent.verticalCenter
        }
        Text {
            text: "Bluetooth"
            color: Theme.fg; font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize; font.weight: Font.DemiBold
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - 70
        }
        Rectangle {
            id: btToggleTrack; width: 38; height: 18; radius: 9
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
                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                onClicked: {
                    btPowerToggle.command = ["bluetoothctl", "power", SystemState.btPowered ? "off" : "on"];
                    btPowerToggle.running = true;
                }
            }
        }
    }

    // --- Connected BT devices ---
    Column {
        width: parent.width; spacing: 2
        visible: SystemState.btPowered && SystemState.btConnected.length > 0

        Repeater {
            model: SystemState.btConnected.length

            Rectangle {
                id: btConnDelegate
                property var dev: SystemState.btConnected[index]
                width: wifiRoot.width; height: 32; radius: 4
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
                        width: wifiRoot.width - 80; elide: Text.ElideRight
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
                        id: btDisconnMa; anchors.fill: parent; anchors.margins: -4
                        hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            btAction.command = ["bluetoothctl", "disconnect", btConnDelegate.dev.mac];
                            btAction.running = true;
                            btRefreshTimer.restart();
                        }
                    }
                }

                MouseArea { id: btConnMa; anchors.fill: parent; hoverEnabled: true; z: -1 }
            }
        }
    }

    // --- Paired BT devices (not connected) ---
    Column {
        width: parent.width; spacing: 2
        visible: SystemState.btPowered && btDeviceModel.count > 0

        Repeater {
            model: btDeviceModel.count

            Rectangle {
                id: btPairedDelegate
                property var dev: index < btDeviceModel.count ? btDeviceModel.get(index) : null
                width: wifiRoot.width; height: 28; radius: 4
                color: btPairedMa.containsMouse ? Theme.fgAlpha(Config.alphaHover) : "transparent"

                Row {
                    anchors.left: parent.left; anchors.leftMargin: 6
                    anchors.verticalCenter: parent.verticalCenter; spacing: 8

                    Text {
                        text: btPairedDelegate.dev ? (btPairedDelegate.dev.icon || "󰂱") : "󰂱"
                        color: Theme.fgAlpha(Config.alphaMuted); font.family: Theme.fontFamily; font.pixelSize: 12
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Text {
                        text: btPairedDelegate.dev ? btPairedDelegate.dev.label : ""
                        color: btPairedMa.containsMouse ? Theme.accent : Theme.fgAlpha(Config.alphaSecondary)
                        font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                        width: wifiRoot.width - 60; elide: Text.ElideRight
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }

                MouseArea {
                    id: btPairedMa; anchors.fill: parent; hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (!btPairedDelegate.dev) return;
                        btAction.command = ["bluetoothctl", "connect", btPairedDelegate.dev.mac];
                        btAction.running = true;
                        btRefreshTimer.restart();
                    }
                }
            }
        }
    }

    // --- BT Scan button ---
    Text {
        visible: SystemState.btPowered
        text: wifiRoot.btScanning ? "Scanning..." : "Scan for devices"
        color: btScanMa.containsMouse ? Theme.accent : Theme.fgAlpha(Config.alphaMuted)
        font.family: Theme.fontFamily; font.pixelSize: 11
        Behavior on color { ColorAnimation { duration: 150 } }
        MouseArea {
            id: btScanMa; anchors.fill: parent; anchors.margins: -4
            hoverEnabled: true; cursorShape: Qt.PointingHandCursor
            onClicked: {
                wifiRoot.btScanning = true;
                btScan.running = true;
                btScanStopTimer.restart();
            }
        }
    }

    // =========================================================================
    // WiFi Data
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
                    let line = lines[i].trim();
                    if (line === "") continue;

                    let parts = [];
                    let current = "";
                    for (let c = 0; c < line.length; c++) {
                        if (line[c] === '\\' && c + 1 < line.length) {
                            if (line[c + 1] === '\\') { current += '\\'; c++; }
                            else if (line[c + 1] === ':') { current += ':'; c++; }
                            else { current += line[c]; }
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

    Component.onCompleted: { scanProcess.running = true; btFetchDevices.running = true; btFetchConnected.running = true; }
    Timer { interval: 10000; running: true; repeat: true; onTriggered: scanProcess.running = true }

    // --- WiFi Action Processes ---
    Process { id: toggleRadioProcess; command: ["nmcli", "radio", "wifi", SystemState.isRadioEnabled ? "off" : "on"]; onExited: scanProcess.running = true }
    Process {
        id: connectProcess; property string targetSsid: ""; property string targetPass: ""
        command: targetPass === ""
            ? ["nmcli", "dev", "wifi", "connect", targetSsid]
            : ["nmcli", "dev", "wifi", "connect", targetSsid, "password", targetPass]
        onExited: scanProcess.running = true
    }

    // =========================================================================
    // Bluetooth Data
    // =========================================================================

    ListModel { id: btDeviceModel }

    Process {
        id: btFetchDevices
        command: ["bash", "-c",
            "bluetoothctl devices Paired 2>/dev/null | while read _ mac name; do " +
            "  echo \"$mac|$name\"; " +
            "done"
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                btDeviceModel.clear();
                let lines = text.trim().split('\n');
                let connMacs = {};
                for (let c = 0; c < SystemState.btConnected.length; c++) {
                    connMacs[SystemState.btConnected[c].mac] = true;
                }
                for (let i = 0; i < lines.length; i++) {
                    let parts = lines[i].split('|');
                    if (parts.length < 2 || !parts[0]) continue;
                    let mac = parts[0];
                    let name = parts.slice(1).join('|');
                    if (connMacs[mac]) continue;
                    let icon = "󰂱";
                    let nameLower = name.toLowerCase();
                    if (nameLower.includes("airpod") || nameLower.includes("headphone") || nameLower.includes("buds") || nameLower.includes("ear")) icon = "󰋋";
                    else if (nameLower.includes("speaker") || nameLower.includes("sound")) icon = "󰓃";
                    else if (nameLower.includes("keyboard")) icon = "󰌌";
                    else if (nameLower.includes("mouse") || nameLower.includes("trackpad")) icon = "󰍽";
                    else if (nameLower.includes("controller") || nameLower.includes("gamepad") || nameLower.includes("xbox") || nameLower.includes("dualsense")) icon = "󰊗";
                    else if (nameLower.includes("phone") || nameLower.includes("pixel") || nameLower.includes("galaxy") || nameLower.includes("iphone")) icon = "󰏲";
                    btDeviceModel.append({ label: name || mac, mac: mac, icon: icon });
                }
            }
        }
    }

    Process {
        id: btFetchConnected
        command: ["bash", "-c",
            "for mac in $(bluetoothctl devices Connected 2>/dev/null | awk '{print $2}'); do " +
            "  NAME=$(bluetoothctl info $mac 2>/dev/null | /usr/bin/grep -m1 'Name:' | sed 's/.*Name: //'); " +
            "  BATT=$(upower -e 2>/dev/null | /usr/bin/grep -i $mac | head -1 | xargs upower -i 2>/dev/null | /usr/bin/grep percentage | awk '{print $2}' | tr -d '%'); " +
            "  echo \"$mac|$NAME|${BATT:--1}\"; " +
            "done"
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                let devices = [];
                let lines = text.trim().split('\n');
                for (let i = 0; i < lines.length; i++) {
                    let parts = lines[i].split('|');
                    if (parts.length < 2 || !parts[0]) continue;
                    let mac = parts[0]; let name = parts[1] || mac;
                    let battery = parseInt(parts[2]) || -1;
                    let nameLower = name.toLowerCase();
                    let icon = "󰂱";
                    if (nameLower.includes("airpod") || nameLower.includes("headphone") || nameLower.includes("buds") || nameLower.includes("ear")) icon = "󰋋";
                    else if (nameLower.includes("speaker") || nameLower.includes("sound")) icon = "󰓃";
                    else if (nameLower.includes("keyboard")) icon = "󰌌";
                    else if (nameLower.includes("mouse")) icon = "󰍽";
                    else if (nameLower.includes("controller") || nameLower.includes("gamepad")) icon = "󰊗";
                    else if (nameLower.includes("phone")) icon = "󰏲";
                    devices.push({ mac: mac, name: name, battery: battery, icon: icon });
                }
                SystemState.btConnected = devices;
                SystemState.btPowered = true;
            }
        }
        onExited: function(exitCode, exitStatus) {
            if (exitCode !== 0) btPowerCheck.running = true;
        }
    }

    Timer { id: btRefreshTimer; interval: 1500; repeat: false; onTriggered: { btFetchConnected.running = true; btFetchDevices.running = true; } }
    Timer { interval: 5000; running: true; repeat: true; onTriggered: { btFetchConnected.running = true; btFetchDevices.running = true; } }

    // --- BT Action Processes ---
    Process { id: btAction; onExited: btRefreshTimer.restart() }
    Process { id: btPowerToggle; onExited: { btRefreshTimer.restart(); btPowerCheck.running = true; } }
    Process {
        id: btPowerCheck
        command: ["bluetoothctl", "show"]
        stdout: StdioCollector { onStreamFinished: { SystemState.btPowered = text.includes("Powered: yes"); } }
    }
    Process { id: btScan; command: ["bluetoothctl", "scan", "on"]; onExited: btFetchDevices.running = true }
    Timer { id: btScanStopTimer; interval: 10000; repeat: false; onTriggered: { btScanStop.running = true; wifiRoot.btScanning = false; btFetchDevices.running = true; } }
    Process { id: btScanStop; command: ["bluetoothctl", "scan", "off"] }
}
