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
        text: "󰍛"
        color: {
            if (SystemState.cpuTemp >= 90) return Theme.red;
            if (SystemState.cpuTemp >= 75) return Theme.yellow;
            return Theme.fgAlpha(Config.alphaBarIcon);
        }
        Behavior on color { ColorAnimation { duration: Config.animNormal } }
    }

    MouseArea {
        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
        onClicked: openProcess.running = true
    }
    Process { id: openProcess; command: ["quickshell", "ipc", "call", "shell", "openMenu", "pcinfo"] }
}
