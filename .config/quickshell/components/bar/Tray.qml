import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.SystemTray
import "../../globals"

Item {
    id: root
    width: visible ? iconText.implicitWidth : 0
    height: parent.height
    visible: SystemTray.items.count > 0

    Text {
        id: iconText; anchors.centerIn: parent
        font.family: Theme.fontFamily; font.pixelSize: Theme.fontSizeIcon
        color: Theme.fgAlpha(Config.alphaBarIcon); text: "󰇙"
    }

    MouseArea {
        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
        onClicked: openProcess.running = true
    }

    Process { id: openProcess; command: ["quickshell", "ipc", "call", "shell", "openMenu", "tray"] }

    Behavior on width { NumberAnimation { duration: Config.animNormal; easing.type: Easing.OutQuint } }
}
