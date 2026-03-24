import QtQuick
import Quickshell
import Quickshell.Io
import "../../globals"

Item {
    id: root
    width: iconText.implicitWidth + 8
    height: parent.height

    Text {
        id: iconText; anchors.centerIn: parent
        font.family: Theme.fontFamily; font.pixelSize: Theme.fontSizeIcon
        color: SystemState.trayItems.length > 0 ? Theme.fgAlpha(Config.alphaBarIcon) : Theme.fgAlpha(Config.alphaMuted)
        text: "󰅀"
    }

    MouseArea {
        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
        onClicked: openProcess.running = true
    }

    Process { id: openProcess; command: ["quickshell", "ipc", "call", "shell", "openMenu", "tray"] }
}
