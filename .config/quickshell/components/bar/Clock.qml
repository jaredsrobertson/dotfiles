import QtQuick
import Quickshell
import Quickshell.Io
import "../../globals"

Item {
    id: root
    width: timeText.implicitWidth + 8
    height: parent.height

    SystemClock { id: sysClock }

    Text {
        id: timeText; anchors.centerIn: parent
        color: Theme.fg; font.family: Theme.fontFamily; font.pixelSize: 16; font.weight: Font.DemiBold
        text: sysClock.hours.toString().padStart(2, '0') + ":" + sysClock.minutes.toString().padStart(2, '0')
    }

    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: openProcess.running = true }
    Process { id: openProcess; command: ["quickshell", "ipc", "call", "shell", "openMenu", "calendar"] }
}
