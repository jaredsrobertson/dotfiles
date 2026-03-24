import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import "../../../globals"
import "../../controls"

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
        VolumeControl { width: parent.width }
        BrightnessControl { width: parent.width }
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

        PowerProfileChips { width: parent.width }
    }

    // --- System Tray (compact icons, hidden when empty) ---
    Column {
        width: parent.width
        visible: SystemState.trayItems.length > 0

        Item { width: 1; height: 8 }
        Rectangle { width: parent.width; height: 1; color: Theme.fgAlpha(Config.alphaSeparator) }
        Item { width: 1; height: 8 }

        Flow {
            width: parent.width; spacing: 8

            Repeater {
                model: SystemState.trayItems.length

                Rectangle {
                    id: allTrayDelegate
                    property var itemData: SystemState.trayItems[index]
                    width: 30; height: 30; radius: 6
                    color: allTrayMa.containsMouse ? Theme.fgAlpha(Config.alphaHover) : "transparent"

                    IconImage {
                        anchors.centerIn: parent
                        source: {
                            let name = allTrayDelegate.itemData.icon_name || "";
                            return name !== "" ? "image://icon/" + name : "";
                        }
                        implicitSize: 18
                        visible: (allTrayDelegate.itemData.icon_name || "") !== ""
                    }
                    Text {
                        anchors.centerIn: parent
                        visible: (allTrayDelegate.itemData.icon_name || "") === ""
                        text: "󰇙"; color: Theme.fgAlpha(Config.alphaMuted)
                        font.family: Theme.fontFamily; font.pixelSize: 14
                    }

                    MouseArea {
                        id: allTrayMa; anchors.fill: parent; hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        onClicked: function(mouse) {
                            if (mouse.button === Qt.RightButton || allTrayDelegate.itemData.only_menu) {
                                openTrayMenu.running = true;
                            } else {
                                allTrayActivate.command = [
                                    "bash", "-c",
                                    "~/.config/scripts/systray-action.sh activate '"
                                    + allTrayDelegate.itemData.bus_name + "' '"
                                    + allTrayDelegate.itemData.obj_path + "'"
                                ];
                                allTrayActivate.running = true;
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

    // --- Processes ---
    Process { id: copyProcess }
    Process { id: clearNotifProcess; command: ["bash", "-c", "echo '[]' > /tmp/notification-history.json"]; onExited: { SystemState.notifications = [] } }
    Process { id: allTrayActivate }
    Process { id: openTrayMenu; command: ["quickshell", "ipc", "call", "shell", "openMenu", "tray"] }
}
