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
        text: SystemState.wifiState === "connected" ? "󰤨" : "󰤭"
        color: SystemState.wifiState === "connected" ? Theme.fgAlpha(Config.alphaBarIcon) : Theme.red
    }

    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: openProcess.running = true }
    Process { id: openProcess; command: ["quickshell", "ipc", "call", "shell", "openMenu", "wifi"] }
}
