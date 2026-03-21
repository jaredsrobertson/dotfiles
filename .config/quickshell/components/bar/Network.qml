import QtQuick
import Quickshell
import Quickshell.Io
import "../../globals"

Item {
    id: root
    width: iconText.implicitWidth
    height: parent.height

    property string wifiState: "disconnected"

    Process { id: updateStatus; command: ["nmcli", "-t", "-f", "STATE", "g"]
        stdout: SplitParser { onRead: message => { let s = message.trim(); if (s !== "") root.wifiState = s.startsWith("connected") ? "connected" : s; } } }
    Process { id: monitorProcess; command: ["nmcli", "monitor"]; running: true
        stdout: SplitParser { onRead: message => { updateStatus.running = true; } } }
    Component.onCompleted: updateStatus.running = true

    Text {
        id: iconText; anchors.centerIn: parent
        font.family: Theme.fontFamily; font.pixelSize: Theme.fontSizeIcon
        text: root.wifiState === "connected" ? "󰤨" : "󰤭"
        color: root.wifiState === "connected" ? (Theme.fg || "#ffffff") : (Theme.red || "#ff5555")
    }

    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: openProcess.running = true }
    Process { id: openProcess; command: ["quickshell", "ipc", "call", "shell", "openMenu", "wifi"] }
}
