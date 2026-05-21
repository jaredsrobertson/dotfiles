import QtQuick
import Quickshell
import Quickshell.Io
import "../../globals"

Item {
    id: root
    visible: SystemState.hasBattery
    width: visible ? battText.implicitWidth + 8 : 0
    height: parent.height

    Text {
        id: battText; anchors.centerIn: parent
        font.family: Theme.fontFamily; font.pixelSize: 16; font.weight: Font.DemiBold
        text: SystemState.battPercent.toString()
        color: {
            if (SystemState.isCharging) return Theme.green;
            if (SystemState.isBattLow) return Theme.red;
            return Theme.fg;
        }
        Behavior on color { ColorAnimation { duration: Config.animNormal } }
    }

    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: openProcess.running = true }
    Process { id: openProcess; command: ["quickshell", "ipc", "call", "shell", "openMenu", "battery"] }
}
