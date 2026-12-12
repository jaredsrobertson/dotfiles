import QtQuick
import Quickshell.Io
import "../../globals"

// Self-contained power profile chips: Quiet / Balanced / Performance
// Usage: PowerProfileChips { width: parent.width }
Row {
    id: root
    spacing: 4

    Repeater {
        model: [
            { label: "Quiet", value: "power-saver" },
            { label: "Balanced", value: "balanced" },
            { label: "Performance", value: "performance" }
        ]
        Rectangle {
            required property var modelData; required property int index
            width: Math.floor((root.width - 8) / 3) + (index === 2 ? (root.width - 8) % 3 : 0)
            height: 30; radius: Config.radiusControl
            color: SystemState.powerProfile === modelData.value ? Theme.accentAlpha(Config.alphaActiveButton) : Theme.fgAlpha(Config.alphaHover)
            border.color: SystemState.powerProfile === modelData.value ? Theme.accent : "transparent"; border.width: 1
            Text {
                anchors.centerIn: parent; text: modelData.label
                color: SystemState.powerProfile === modelData.value ? Theme.accent : Theme.fg
                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                font.weight: SystemState.powerProfile === modelData.value ? Font.DemiBold : Font.Normal
            }
            MouseArea {
                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                onClicked: { setProfileProcess.targetProfile = modelData.value; setProfileProcess.running = true; }
            }
            Behavior on color { enabled: !SystemState.themeSwitching; ColorAnimation { duration: Config.animFast } }
        }
    }

    Process {
        id: setProfileProcess; property string targetProfile: "balanced"
        command: ["powerprofilesctl", "set", targetProfile]
        onExited: { SystemState.powerProfile = targetProfile }
    }
}
