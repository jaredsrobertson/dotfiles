import QtQuick
import Quickshell
import Quickshell.Io
import "../../globals"

PanelWindow {
    id: root
    visible: Theme.wifiMenuVisible
    
    // 1. Anchor to the absolute full screen
    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }
    
    // 2. Ignore the Bar's reserved space so we can overlap the screen edge perfectly
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"

    // --- STATE TRACKERS ---
    property bool isRadioEnabled: true
    property string currentActiveSsid: ""

    // 3. Invisible background that catches clicks and closes the menu
    MouseArea {
        anchors.fill: parent
        onClicked: Theme.wifiMenuVisible = false
    }

    // --- PROCESSES (Unchanged) ---
    Process {
        id: radioStatusProcess
        command: ["nmcli", "-t", "radio", "wifi"]
        stdout: SplitParser {
            onRead: message => {
                let status = message.trim();
                if (status !== "") root.isRadioEnabled = (status === "enabled");
            }
        }
    }

    Process {
        id: toggleRadioProcess
        command: ["nmcli", "radio", "wifi", root.isRadioEnabled ? "off" : "on"]
        onExited: {
            radioStatusProcess.running = true;
            if (root.isRadioEnabled) {
                networkModel.clear();
                root.currentActiveSsid = "";
            } else {
                rescanTimer.running = true;
            }
        }
    }

    Process {
        id: scanProcess
        command: ["nmcli", "-t", "-f", "ACTIVE,SSID,SIGNAL,SECURITY", "dev", "wifi", "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                networkModel.clear()
                root.currentActiveSsid = ""
                let lines = text.split('\n')
                let seen = {}
                
                for (let i = 0; i < lines.length; i++) {
                    let line = lines[i].trim()
                    if (line === "") continue
                    
                    let parts = line.split(':')
                    if (parts.length >= 4) {
                        let security = parts.pop()
                        let signal = parts.pop()
                        let ssid = parts.slice(1).join(':').replace(/\\:/g, ':')
                        let active = parts[0]
                        
                        if (ssid !== "" && ssid !== "--" && !seen[ssid]) {
                            seen[ssid] = true
                            let isActive = (active === "yes")
                            if (isActive) root.currentActiveSsid = ssid
                            
                            networkModel.append({
                                "ssid": ssid,
                                "signal": parseInt(signal),
                                "security": security,
                                "isSecured": security !== "" && security !== "--",
                                "isActive": isActive,
                                "showInput": false
                            })
                        }
                    }
                }
            }
        }
    }

    Process {
        id: connectProcess
        property string targetSsid: ""
        property string targetPass: ""
        
        command: targetPass === "" ? 
                 ["nmcli", "dev", "wifi", "connect", targetSsid] : 
                 ["nmcli", "dev", "wifi", "connect", targetSsid, "password", targetPass]
                 
        stdout: StdioCollector {
            onStreamFinished: {
                Theme.wifiMenuVisible = false; 
                scanProcess.running = true;    
            }
        }
    }

    // --- EVENT-DRIVEN TRIGGERS ---

    // Sleeps until D-Bus announces a change (e.g., Connection successful, Radio disabled)
    Process {
        id: menuMonitorProcess
        command: ["nmcli", "monitor"]
        // Only run the listener when the menu is actually open!
        running: root.visible 
        
        stdout: SplitParser {
            onRead: message => {
                // Instantly update UI on any hardware/connection change
                radioStatusProcess.running = true;
                scanProcess.running = true;
            }
        }
    }

    // A gentle, 15-second background refresh just to update percentage 
    // values for signal strength, since those don't trigger major D-Bus events.
    Timer {
        id: signalRefreshTimer
        interval: 15000 
        running: root.visible
        repeat: true
        onTriggered: scanProcess.running = true
    }

    // Trigger updates every time the window is opened
    onVisibleChanged: {
        if (visible) {
            radioStatusProcess.running = true;
            scanProcess.running = true;
        }
    }

    // Pre-fetch the network list the exact second the shell boots
    Component.onCompleted: {
        radioStatusProcess.running = true;
        scanProcess.running = true;
    }

    // --- THE ACTUAL MENU UI ---
    Item {
        width: 300
        height: Math.min(layoutCol.implicitHeight + 24, 450)
        
        // Anchor to the top right of the full screen, accounting for the Bar size
        anchors {
            top: parent.top
            right: parent.right
        }
        // 28px Bar + 5px gap = 33px
        anchors.topMargin: 37
        anchors.rightMargin: 5

        // Menu Background
        Rectangle {
            anchors.fill: parent
            color: Qt.rgba(Theme.active.bg.r, Theme.active.bg.g, Theme.active.bg.b, 1.0)
            // ADDED: 1px Solid White Border
            border.color: "#ffffff"
            border.width: 1
            radius: 8

            // Swallow clicks inside the menu so they don't trigger the close background
            MouseArea {
                anchors.fill: parent
            }

            Column {
                id: layoutCol
                anchors.fill: parent
                anchors.margins: 12
                spacing: 12

                // HEADER
                Item {
                    width: parent.width
                    height: 24

                    Text {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 50
                        elide: Text.ElideRight
                        color: Theme.active.fg
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                        
                        text: !root.isRadioEnabled ? "Wi-Fi: Off" : 
                              (root.currentActiveSsid !== "" ? "Connected: " + root.currentActiveSsid : "Wi-Fi: Disconnected")
                    }

                    // Added an ID to the track to prevent teardown null errors
                    Rectangle {
                        id: toggleTrack
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        width: 40
                        height: 20
                        radius: 10
                        color: root.isRadioEnabled ? Theme.active.charge : Qt.rgba(Theme.active.fg.r, Theme.active.fg.g, Theme.active.fg.b, 0.3)
                        
                        Behavior on color { ColorAnimation { duration: 250 } }

                        Rectangle {
                            width: 16
                            height: 16
                            radius: 8
                            color: Theme.active.bg
                            anchors.verticalCenter: parent.verticalCenter
                            // Swapped 'parent.width' for 'toggleTrack.width'
                            x: root.isRadioEnabled ? toggleTrack.width - width - 2 : 2
                            Behavior on x { NumberAnimation { duration: 200; easing.type: Easing.OutBack } }
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: toggleRadioProcess.running = true
                        }
                    }
                }

                Rectangle {
                    width: parent.width
                    height: 1
                    color: Qt.rgba(Theme.active.fg.r, Theme.active.fg.g, Theme.active.fg.b, 0.1)
                }

                // NETWORK LIST
                ListView {
                    id: networkList
                    width: parent.width
                    implicitHeight: Math.min(contentHeight, 350)
                    spacing: 8
                    clip: true
                    model: ListModel { id: networkModel }

                    delegate: Item {
                        width: ListView.view.width
                        height: model.showInput ? 64 : 32

                        Rectangle {
                            anchors.fill: parent
                            color: mouseArea.containsMouse && !model.isActive ? Qt.rgba(Theme.active.fg.r, Theme.active.fg.g, Theme.active.fg.b, 0.1) : "transparent"
                            radius: 4

                            Row {
                                anchors.top: parent.top
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.margins: 8
                                
                                Text {
                                    text: model.isActive ? "✓ " + model.ssid : model.ssid
                                    color: model.isActive ? Theme.active.charge : Theme.active.fg
                                    font.pixelSize: 13
                                    width: parent.width - 40
                                    elide: Text.ElideRight
                                }
                                Text {
                                    text: model.signal + "%"
                                    color: Qt.rgba(Theme.active.fg.r, Theme.active.fg.g, Theme.active.fg.b, 0.5)
                                    font.pixelSize: 11
                                }
                            }

                            Row {
                                anchors.bottom: parent.bottom
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.margins: 8
                                visible: model.showInput
                                spacing: 8

                                Rectangle {
                                    width: parent.width - 50
                                    height: 24
                                    color: Qt.rgba(0, 0, 0, 0.3)
                                    radius: 4
                                    border.color: Qt.rgba(Theme.active.fg.r, Theme.active.fg.g, Theme.active.fg.b, 0.2)
                                    
                                    TextInput {
                                        id: passInput
                                        anchors.fill: parent
                                        anchors.leftMargin: 8
                                        color: Theme.active.fg
                                        verticalAlignment: TextInput.AlignVCenter
                                        echoMode: TextInput.Password
                                        clip: true
                                    }
                                }

                                Rectangle {
                                    width: 42
                                    height: 24
                                    color: Theme.active.accent
                                    radius: 4
                                    
                                    Text {
                                        anchors.centerIn: parent
                                        text: "GO"
                                        color: Theme.active.bg
                                        font.pixelSize: 11
                                        font.weight: Font.Bold
                                    }
                                    
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            connectProcess.targetSsid = model.ssid
                                            connectProcess.targetPass = passInput.text
                                            connectProcess.running = true
                                        }
                                    }
                                }
                            }

                            MouseArea {
                                id: mouseArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: model.isActive ? Qt.ArrowCursor : Qt.PointingHandCursor
                                z: -1 
                                
                                onClicked: {
                                    if (model.isActive) return;
                                    if (model.isSecured) {
                                        networkModel.setProperty(index, "showInput", !model.showInput)
                                    } else {
                                        connectProcess.targetSsid = model.ssid
                                        connectProcess.targetPass = ""
                                        connectProcess.running = true
                                    }
                                }
                            }
                        }
                        Behavior on height { NumberAnimation { duration: 150; easing.type: Easing.OutExpo } }
                    }
                }
            }
        }
    }
}