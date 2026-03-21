import QtQuick
import Quickshell
import Quickshell.Services.UPower
import Quickshell.Io
import "../../globals"

Item {
    id: root
    width: battText.implicitWidth
    height: parent.height

    property var device: UPower.displayDevice
    property int battPercent: device ? Math.round(device.percentage * 100) : 0
    property int battState: device ? device.state : UPowerDeviceState.Unknown
    property bool isCharging: battState === UPowerDeviceState.Charging || battState === UPowerDeviceState.FullyCharged
    property bool isLow: battPercent <= 30

    Text {
        id: battText; anchors.centerIn: parent
        font.family: Theme.fontFamily; font.pixelSize: 16; font.weight: Font.DemiBold
        text: root.battPercent.toString()
        color: { if (root.isCharging) return Theme.green; if (root.isLow) return Theme.red; return Theme.fg; }
        Behavior on color { ColorAnimation { duration: Config.animNormal } }
    }

    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: openProcess.running = true }
    Process { id: openProcess; command: ["quickshell", "ipc", "call", "shell", "openMenu", "battery"] }
}
