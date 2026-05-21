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

    property int _pendingBright: -1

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

    Item {
        width: parent.width; height: 18
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 5; radius: 3
            color: Theme.fgAlpha(Config.alphaTrack)
            Rectangle {
                width: parent.width * (SystemState.brightness / 100); height: parent.height; radius: 3
                color: Theme.yellow
                Behavior on width { NumberAnimation { duration: 100 } }
            }
        }
        MouseArea {
            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
            function setBright(mx) {
                let b = Math.max(5, Math.min(100, Math.round(mx / width * 100)));
                SystemState.brightness = b;     // instant visual
                root._pendingBright = b;         // commit after debounce
                commitTimer.restart();
            }
            onClicked: function(mouse) { setBright(mouse.x) }
            onPositionChanged: function(mouse) { if (pressed) setBright(mouse.x) }
        }
    }

    // Debounced commit — fires once the drag settles
    Timer {
        id: commitTimer; interval: 80; repeat: false
        onTriggered: {
            if (root._pendingBright < 0) return;
            setBrightProcess.command = ["bash", "-c",
                "~/.config/scripts/brightness.sh set " + root._pendingBright];
            setBrightProcess.running = true;
            root._pendingBright = -1;
        }
    }

    Process { id: setBrightProcess }
}
