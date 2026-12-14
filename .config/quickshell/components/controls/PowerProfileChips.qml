import QtQuick
import "../../globals"

// Power mode chips: Low Power / Balanced / Max Power (scripts/power-mode.sh).
// Each mode sets CPU/firmware profile, panel refresh, blur, nvidia-powerd and
// the scx mode together. While Gaming is on, Max Power shows as active;
// picking a mode ends Gaming.
// Usage: PowerProfileChips { width: parent.width }
Row {
    id: root
    spacing: 4

    Repeater {
        model: [
            { label: "Low Power", value: "low" },
            { label: "Balanced",  value: "balanced" },
            { label: "Max Power", value: "max" }
        ]
        Rectangle {
            required property var modelData; required property int index
            readonly property bool selected: Power.mode === modelData.value
            width: Math.floor((root.width - 8) / 3) + (index === 2 ? (root.width - 8) % 3 : 0)
            height: 30; radius: Config.radiusControl
            color: selected ? Theme.accentAlpha(Config.alphaActiveButton) : Theme.fgAlpha(Config.alphaHover)
            border.color: selected ? Theme.accent : "transparent"; border.width: 1
            opacity: Power.busy && !selected ? 0.6 : 1.0
            Text {
                anchors.centerIn: parent; text: modelData.label
                color: parent.selected ? Theme.accent : Theme.fg
                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                font.weight: parent.selected ? Font.DemiBold : Font.Normal
            }
            MouseArea {
                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                onClicked: Power.setMode(modelData.value)
            }
            Behavior on color { enabled: !SystemState.themeSwitching; ColorAnimation { duration: Config.animFast } }
        }
    }
}
