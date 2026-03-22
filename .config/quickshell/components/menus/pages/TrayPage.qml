import QtQuick
import Quickshell
import Quickshell.Services.SystemTray
import Quickshell.Widgets
import "../../../globals"

Column {
    id: trayRoot
    width: parent ? parent.width : Config.menuWidth - 2 * Config.menuPadding
    spacing: 6

    // --- Header ---
    Text {
        text: "System Tray"; color: Theme.accent
        font.family: Theme.fontFamily; font.pixelSize: Config.menuHeaderSize; font.weight: Font.DemiBold
    }
    Rectangle { width: parent.width; height: 1; color: Theme.fgAlpha(Config.alphaSeparator) }

    // --- Tray Items ---
    Column {
        width: parent.width
        spacing: 1
        visible: SystemTray.items.count > 0

        Repeater {
            model: SystemTray.items

            Rectangle {
                id: trayDelegate
                required property var modelData
                width: trayRoot.width; height: 36; radius: 4
                color: trayMa.containsMouse ? Theme.fgAlpha(Config.alphaHover) : "transparent"

                Row {
                    anchors.fill: parent; anchors.leftMargin: 6; anchors.rightMargin: 6
                    spacing: 10

                    IconImage {
                        source: trayDelegate.modelData.icon
                        implicitSize: 18
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    Text {
                        text: trayDelegate.modelData.title || trayDelegate.modelData.id || ""
                        color: Theme.fg; font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 40; elide: Text.ElideRight
                    }
                }

                MouseArea {
                    id: trayMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    onClicked: function(mouse) {
                        if (mouse.button === Qt.RightButton || trayDelegate.modelData.onlyMenu) {
                            trayDelegate.modelData.display(trayRoot.QsWindow.window, mouse.x, mouse.y);
                        } else {
                            trayDelegate.modelData.activate();
                        }
                    }
                }
            }
        }
    }

    // --- Empty state ---
    Text {
        visible: SystemTray.items.count === 0
        text: "No tray items"; color: Theme.fgAlpha(Config.alphaMeta)
        font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
    }
}
