import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.SystemTray
import Quickshell.Widgets
import "../../../globals"

Column {
    id: allPageRoot
    width: parent ? parent.width : Config.menuWidth - 2 * Config.menuPadding
    spacing: 0

    // --- Theme Name ---
    Text {
        text: Theme.themeName; color: Theme.accent
        font.family: Theme.fontFamily; font.pixelSize: Config.menuHeaderSize; font.weight: Font.DemiBold
    }
    Item { width: 1; height: 8 }
    Rectangle { width: parent.width; height: 1; color: Theme.fgAlpha(Config.alphaSeparator) }
    Item { width: 1; height: 8 }

    // --- Network Info ---
    Column {
        width: parent.width; spacing: 4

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
                color: Theme.fg; font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize; font.weight: Font.DemiBold
                anchors.verticalCenter: parent.verticalCenter
            }
        }
        Text {
            visible: SystemState.wifiState === "connected"
            text: SystemState.wifiSignal + "%  ·  " + SystemState.localIp
            color: Theme.fgAlpha(Config.alphaSecondary); font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
        }
    }

    Item { width: 1; height: 8 }
    Rectangle { width: parent.width; height: 1; color: Theme.fgAlpha(Config.alphaSeparator) }
    Item { width: 1; height: 8 }

    // --- Volume + Brightness ---
    Column {
        width: parent.width; spacing: 10

        // Volume
        Column {
            width: parent.width; spacing: 6
            Item {
                width: parent.width; height: volIcon.implicitHeight
                Text {
                    id: volIcon
                    text: SystemState.isMuted ? "󰝟" : "󰓃"
                    color: SystemState.isMuted ? Theme.red : Theme.fg
                    font.family: Theme.fontFamily; font.pixelSize: Config.menuIconSize
                    anchors.verticalCenter: parent.verticalCenter
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: toggleMuteProcess.running = true }
                }
                Text {
                    id: volLabel; text: "Volume"; color: Theme.fg
                    font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                    anchors.left: volIcon.right; anchors.leftMargin: 8; anchors.verticalCenter: parent.verticalCenter
                }
                Text {
                    id: volValue; text: SystemState.volume + "%"; color: Theme.fgAlpha(Config.alphaMeta)
                    font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                }
            }
            Item {
                width: parent.width; height: 18
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 5; radius: 3; color: Theme.fgAlpha(Config.alphaTrack)
                    Rectangle { width: parent.width * (Math.min(SystemState.volume, 100) / 100); height: parent.height; radius: 3; color: SystemState.isMuted ? Theme.red : Theme.accent; Behavior on width { NumberAnimation { duration: 100 } } }
                }
                MouseArea {
                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                    function setVol(mx) {
                        let v = Math.max(0, Math.min(100, Math.round(mx / width * 100)));
                        SystemState.volume = v;
                        setVolProcess.targetVol = v; setVolProcess.running = true;
                    }
                    onClicked: function(mouse) { setVol(mouse.x) }
                    onPositionChanged: function(mouse) { if (pressed) setVol(mouse.x) }
                }
            }
        }

        // Brightness
        Column {
            width: parent.width; spacing: 6
            Item {
                width: parent.width; height: brightIcon.implicitHeight
                Text {
                    id: brightIcon; text: "󰃠"; color: Theme.fg
                    font.family: Theme.fontFamily; font.pixelSize: Config.menuIconSize
                    anchors.verticalCenter: parent.verticalCenter
                }
                Text {
                    id: brightLabel; text: "Brightness"; color: Theme.fg
                    font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                    anchors.left: brightIcon.right; anchors.leftMargin: 8; anchors.verticalCenter: parent.verticalCenter
                }
                Text {
                    id: brightValue; text: SystemState.brightness + "%"; color: Theme.fgAlpha(Config.alphaMeta)
                    font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                }
            }
            Item {
                width: parent.width; height: 18
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 5; radius: 3; color: Theme.fgAlpha(Config.alphaTrack)
                    Rectangle { width: parent.width * (SystemState.brightness / 100); height: parent.height; radius: 3; color: Theme.yellow; Behavior on width { NumberAnimation { duration: 100 } } }
                }
                MouseArea {
                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                    function setBright(mx) {
                        let b = Math.max(5, Math.min(100, Math.round(mx / width * 100)));
                        SystemState.brightness = b;
                        setBrightProcess.targetBright = b; setBrightProcess.running = true;
                    }
                    onClicked: function(mouse) { setBright(mouse.x) }
                    onPositionChanged: function(mouse) { if (pressed) setBright(mouse.x) }
                }
            }
        }
    }

    Item { width: 1; height: 8 }
    Rectangle { width: parent.width; height: 1; color: Theme.fgAlpha(Config.alphaSeparator) }
    Item { width: 1; height: 8 }

    // --- Battery + Power Profile ---
    Column {
        width: parent.width; spacing: 10

        Row {
            width: parent.width; spacing: 8
            Text {
                text: SystemState.isCharging ? "󰂄" : (SystemState.battPercent <= 20 ? "󰁻" : "󰁹")
                color: SystemState.isCharging ? Theme.green : (SystemState.battPercent <= 20 ? Theme.red : Theme.fg)
                font.family: Theme.fontFamily; font.pixelSize: 18; anchors.verticalCenter: parent.verticalCenter
            }
            Text { text: SystemState.battPercent + "%"; color: SystemState.isCharging ? Theme.green : Theme.fg; font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize; font.weight: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter }
            Text { text: "·"; color: Theme.fgAlpha(Config.alphaMuted); font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize; anchors.verticalCenter: parent.verticalCenter }
            Text { text: SystemState.isCharging ? "Charging" : "On battery"; color: Theme.fgAlpha(Config.alphaMeta); font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize; anchors.verticalCenter: parent.verticalCenter }
        }

        Row {
            width: parent.width; spacing: 4
            Repeater {
                model: [
                    { label: "Quiet", value: "power-saver" },
                    { label: "Balanced", value: "balanced" },
                    { label: "Performance", value: "performance" }
                ]
                Rectangle {
                    required property var modelData; required property int index
                    width: Math.floor((parent.width - 8) / 3) + (index === 2 ? (parent.width - 8) % 3 : 0); height: 30; radius: 6
                    color: SystemState.powerProfile === modelData.value ? Theme.accentAlpha(Config.alphaActiveButton) : Theme.fgAlpha(Config.alphaHover)
                    border.color: SystemState.powerProfile === modelData.value ? Theme.accent : "transparent"; border.width: 1
                    Text {
                        anchors.centerIn: parent; text: modelData.label
                        color: SystemState.powerProfile === modelData.value ? Theme.accent : Theme.fg
                        font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                        font.weight: SystemState.powerProfile === modelData.value ? Font.DemiBold : Font.Normal
                    }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { setProfileProcess.targetProfile = modelData.value; setProfileProcess.running = true; } }
                    Behavior on color { ColorAnimation { duration: Config.animFast } }
                }
            }
        }
    }

    // --- System Tray (compact icons, hidden when empty) ---
    Column {
        width: parent.width
        visible: SystemTray.items.count > 0

        Item { width: 1; height: 8 }
        Rectangle { width: parent.width; height: 1; color: Theme.fgAlpha(Config.alphaSeparator) }
        Item { width: 1; height: 8 }

        Flow {
            width: parent.width; spacing: 8

            Repeater {
                model: SystemTray.items

                Rectangle {
                    id: allTrayDelegate
                    required property var modelData
                    width: 30; height: 30; radius: 6
                    color: allTrayMa.containsMouse ? Theme.fgAlpha(Config.alphaHover) : "transparent"

                    IconImage {
                        anchors.centerIn: parent
                        source: allTrayDelegate.modelData.icon
                        implicitSize: 18
                    }

                    MouseArea {
                        id: allTrayMa; anchors.fill: parent; hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        onClicked: function(mouse) {
                            if (mouse.button === Qt.RightButton || allTrayDelegate.modelData.onlyMenu) {
                                allTrayDelegate.modelData.display(allPageRoot.QsWindow.window, mouse.x, mouse.y);
                            } else {
                                allTrayDelegate.modelData.activate();
                            }
                        }
                    }
                }
            }
        }
    }

    // --- Notification History ---
    Item { width: 1; height: 8 }
    Rectangle { width: parent.width; height: 1; color: Theme.fgAlpha(Config.alphaSeparator) }
    Item { width: 1; height: 6 }

    Item {
        width: parent.width; height: notifHeader.implicitHeight
        Text {
            id: notifHeader; text: "Notifications"
            color: Theme.fgAlpha(Config.alphaSecondary); font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
            anchors.verticalCenter: parent.verticalCenter
        }
        Text {
            visible: SystemState.notifications.length > 0
            text: SystemState.notifications.length.toString()
            color: Theme.fgAlpha(Config.alphaMuted); font.family: Theme.fontFamily; font.pixelSize: 11
            anchors.right: clearBtn.left; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter
        }
        Text {
            id: clearBtn
            visible: SystemState.notifications.length > 0
            text: "󰅖"; color: Theme.fgAlpha(Config.alphaMuted)
            font.family: Theme.fontFamily; font.pixelSize: 14
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            MouseArea {
                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                onClicked: clearNotifProcess.running = true
            }
        }
    }
    Item { width: 1; height: 4 }

    Item {
        width: parent.width
        height: SystemState.notifications.length > 0 ? Math.min(notifList.contentHeight, 138) : emptyNotif.implicitHeight + 8

        Text {
            id: emptyNotif
            visible: SystemState.notifications.length === 0
            text: "No notifications"; color: Theme.fgAlpha(Config.alphaMuted)
            font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
        }

        ListView {
            id: notifList
            anchors.fill: parent
            visible: SystemState.notifications.length > 0
            model: SystemState.notifications
            spacing: 1; clip: true
            boundsBehavior: Flickable.StopAtBounds

            delegate: Rectangle {
                required property var modelData
                required property int index
                width: ListView.view.width; height: 44; radius: 4
                color: notifMa.containsMouse ? Theme.fgAlpha(Config.alphaHover) : "transparent"

                Column {
                    anchors.left: parent.left; anchors.right: copyBtn.left
                    anchors.rightMargin: 6; anchors.verticalCenter: parent.verticalCenter
                    spacing: 2

                    Text {
                        width: parent.width; elide: Text.ElideRight; maximumLineCount: 1
                        font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize; font.weight: Font.DemiBold
                        color: Theme.fg
                        text: {
                            let app = modelData.app || "";
                            let summary = modelData.summary || "";
                            if (app && summary) return app + " — " + summary;
                            return summary || app || "Notification";
                        }
                    }
                    Text {
                        width: parent.width; elide: Text.ElideRight; maximumLineCount: 1
                        font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                        color: Theme.fgAlpha(Config.alphaSecondary)
                        visible: (modelData.body || "") !== ""
                        text: modelData.body || ""
                    }
                }

                Text {
                    id: copyBtn
                    text: "󰆏"; color: Theme.fgAlpha(Config.alphaMuted)
                    font.family: Theme.fontFamily; font.pixelSize: 14
                    anchors.right: parent.right; anchors.rightMargin: 4
                    anchors.verticalCenter: parent.verticalCenter
                    MouseArea {
                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            let txt = ((modelData.summary || "") + "\n" + (modelData.body || "")).trim();
                            copyProcess.command = ["wl-copy", "--", txt];
                            copyProcess.running = true;
                        }
                    }
                }

                MouseArea { id: notifMa; anchors.fill: parent; hoverEnabled: true; z: -1 }
            }
        }

        Rectangle {
            anchors.bottom: parent.bottom; width: parent.width; height: 20
            visible: notifList.contentHeight > notifList.height && SystemState.notifications.length > 0
            gradient: Gradient {
                GradientStop { position: 0.0; color: "transparent" }
                GradientStop { position: 1.0; color: Theme.bgAlpha(Config.menuOpacity) }
            }
        }
    }

    // --- Action Processes ---
    Process { id: toggleMuteProcess; command: ["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"] }
    Process { id: setVolProcess; property int targetVol: 50; command: ["wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@", (targetVol / 100).toFixed(2)] }
    Process { id: setBrightProcess; property int targetBright: 50; command: ["brightnessctl", "-d", "nvidia_0", "set", targetBright + "%"] }
    Process { id: setProfileProcess; property string targetProfile: "balanced"; command: ["powerprofilesctl", "set", targetProfile]; onExited: { SystemState.powerProfile = targetProfile } }
    Process { id: copyProcess }
    Process { id: clearNotifProcess; command: ["bash", "-c", "echo '[]' > /tmp/notification-history.json"]; onExited: { SystemState.notifications = [] } }
}
