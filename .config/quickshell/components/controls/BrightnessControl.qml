import QtQuick
import Quickshell.Io
import "../../globals"

// Self-contained brightness control: icon + label + percentage + draggable slider
// Usage: BrightnessControl { width: parent.width }
Column {
    id: root
    spacing: 6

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
                SystemState.brightness = b;
                setBrightProcess.targetBright = b; setBrightProcess.running = true;
            }
            onClicked: function(mouse) { setBright(mouse.x) }
            onPositionChanged: function(mouse) { if (pressed) setBright(mouse.x) }
        }
    }

    Process { id: setBrightProcess; property int targetBright: 50; command: ["brightnessctl", "-d", "nvidia_0", "set", targetBright + "%"] }
}
