import QtQuick
import Quickshell.Io
import "../../globals"

// Self-contained brightness control: icon + label + percentage + draggable slider.
// Usage: BrightnessControl { width: parent.width }
//
// Hardware-agnostic:
//   - Self-hides when there is no controllable backlight (SystemState.hasBacklight).
//   - Routes through brightness.sh (brightnessctl OR ddcutil OR no-op) instead of
//     a hardcoded `brightnessctl -d nvidia_0`.
//   - The actual `set` is DEBOUNCED: the visual fill tracks the drag instantly,
//     but the brightness.sh process only commits ~80ms after the last movement.
//     This is essential for the ddcutil backend, where each i2c write costs 100s
//     of ms — streaming a write per slider pixel would flood/lag the bus. Harmless
//     and still snappy on the brightnessctl backend.
Column {
    id: root
    spacing: 6

    visible: SystemState.hasBacklight
    height: visible ? implicitHeight : 0


    Item {
        width: parent.width; height: brightIcon.implicitHeight
        Text {
            id: brightIcon; text: "󰃠"; color: Theme.fg
            font.family: Theme.fontFamily; font.pixelSize: Config.menuIconSize
            anchors.verticalCenter: parent.verticalCenter
        }
        Text {
            text: "Brightness"; color: Theme.fg
            font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
            anchors.left: brightIcon.right; anchors.leftMargin: 8; anchors.verticalCenter: parent.verticalCenter
        }
        Text {
            text: SystemState.brightness + "%"; color: Theme.fgAlpha(Config.alphaMeta)
            font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
        }
    }

    Slider {
        width: parent.width
        value: SystemState.brightness
        fillColor: Theme.yellow
        minPct: 5
        commitMs: 80
        onMoved: function(v) { SystemState.brightness = v }
        onCommitted: function(v) {
            setBrightProcess.command = ["bash", "-c", "~/.config/scripts/brightness.sh set " + v];
            setBrightProcess.running = true;
        }
    }

    Process { id: setBrightProcess }
}
