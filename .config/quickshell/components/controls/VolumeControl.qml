import QtQuick
import Quickshell.Io
import "../../globals"

// Self-contained volume control: mute icon + label + percentage + draggable slider
// Usage: VolumeControl { width: parent.width }
Column {
    id: root
    spacing: 6

    Item {
        width: parent.width; height: volIcon.implicitHeight
        Text {
            id: volIcon
            text: SystemState.isMuted ? "󰝟" : "󰓃"
            color: SystemState.isMuted ? Theme.red : Theme.fg
            font.family: Theme.fontFamily; font.pixelSize: Config.menuIconSize
            anchors.verticalCenter: parent.verticalCenter
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: toggleMuteProcess.running = true }
        }
        Text {
            text: "Volume"; color: Theme.fg
            font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
            anchors.left: volIcon.right; anchors.leftMargin: 8; anchors.verticalCenter: parent.verticalCenter
        }
        Text {
            text: SystemState.volume + "%"; color: Theme.fgAlpha(Config.alphaMeta)
            font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
        }
    }

    Slider {
        width: parent.width
        value: SystemState.volume
        fillColor: SystemState.isMuted ? Theme.red : Theme.accent
        onMoved: function(v) { SystemState.volume = v }
        onCommitted: function(v) { setVolProcess.targetVol = v; setVolProcess.running = true }
    }

    Process { id: toggleMuteProcess; command: ["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"] }
    Process { id: setVolProcess; property int targetVol: 50; command: ["wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@", (targetVol / 100).toFixed(2)] }
}
