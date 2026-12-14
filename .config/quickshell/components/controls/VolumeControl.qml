import QtQuick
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
            text: Sound.muted ? "󰝟" : "󰓃"
            color: Sound.muted ? Theme.red : Theme.fg
            font.family: Theme.fontFamily; font.pixelSize: Config.menuIconSize
            anchors.verticalCenter: parent.verticalCenter
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: Sound.toggleMute() }
        }
        Text {
            text: "Volume"; color: Theme.fg
            font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
            anchors.left: volIcon.right; anchors.leftMargin: 8; anchors.verticalCenter: parent.verticalCenter
        }
        Text {
            text: Sound.volume + "%"; color: Theme.fgAlpha(Config.alphaMeta)
            font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
        }
    }

    Slider {
        width: parent.width
        value: Sound.volume
        fillColor: Sound.muted ? Theme.red : Theme.accent
        onMoved: function(v) { Sound.setVolume(v) }
    }
}
