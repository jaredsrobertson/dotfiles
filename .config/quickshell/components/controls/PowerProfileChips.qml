import QtQuick
import "../../globals"

// Power mode chips: Low Power / Balanced / Max Power (scripts/power-mode.sh).
// Each mode sets CPU/firmware profile, panel refresh, blur, nvidia-powerd and
// the scx mode together. While Gaming is on, Max Power shows as active;
// picking a mode ends Gaming.
Row {
    id: root
    width: parent ? parent.width : 0
    spacing: Config.gapItem

    Repeater {
        model: [
            { label: "Low Power", value: "low" },
            { label: "Balanced",  value: "balanced" },
            { label: "Max Power", value: "max" }
        ]
        ActionButton {
            required property var modelData
            width: (root.width - 2 * root.spacing) / 3
            text: modelData.label
            active: Power.mode === modelData.value
            busy: Power.busy && !active
            opacity: busy ? Config.alphaDisabled : 1
            onClicked: Power.setMode(modelData.value)
        }
    }
}
