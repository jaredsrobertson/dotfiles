import QtQuick
import Quickshell
import Quickshell.Io
import "../../globals"

Item {
    id: root
    width: icon.implicitWidth + 8
    height: parent.height

    Text {
        id: icon; anchors.centerIn: parent
        font.family: Theme.fontFamily; font.pixelSize: Theme.fontSizeIcon
        color: Theme.fgAlpha(Config.alphaBarIcon); text: "󰍜"
    }

    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: openProcess.running = true }
    Process { id: openProcess; command: ["quickshell", "ipc", "call", "shell", "openMenu", "all"] }
}
