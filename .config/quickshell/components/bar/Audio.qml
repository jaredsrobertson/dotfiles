import QtQuick
import Quickshell
import Quickshell.Io
import "../../globals"

Item {
    id: root
    width: iconText.implicitWidth + 8
    height: parent.height

    Text {
        id: iconText; anchors.centerIn: parent
        font.family: Theme.fontFamily; font.pixelSize: Theme.fontSizeIcon
        color: SystemState.isMuted ? Theme.red : Theme.fgAlpha(Config.alphaBarIcon)
        text: SystemState.isMuted ? "󰝟" : "󰓃"
    }

    MouseArea {
        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: function(mouse) {
            if (mouse.button === Qt.RightButton) muteProcess.running = true;
            else openProcess.running = true;
        }
    }
    Process { id: muteProcess; command: ["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"] }
    Process { id: openProcess; command: ["quickshell", "ipc", "call", "shell", "openMenu", "volume"] }
}
