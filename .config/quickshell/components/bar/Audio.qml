import QtQuick
import Quickshell
import Quickshell.Io
import "../../globals"

Item {
    id: root
    width: iconText.implicitWidth
    height: parent.height

    property int volume: 0
    property bool isMuted: false

    Process { id: updateVol; command: ["wpctl", "get-volume", "@DEFAULT_AUDIO_SINK@"]
        stdout: SplitParser { onRead: message => { let parts = message.trim().split(" "); if (parts.length >= 2) root.volume = Math.round(parseFloat(parts[1]) * 100); root.isMuted = message.includes("[MUTED]"); } } }
    Process { id: monitorProcess; command: ["bash", "-c", "pactl subscribe | grep --line-buffered 'sink'"]; running: true
        stdout: SplitParser { onRead: message => { updateVol.running = true; } } }
    Component.onCompleted: updateVol.running = true

    Text {
        id: iconText; anchors.centerIn: parent
        font.family: Theme.fontFamily; font.pixelSize: Theme.fontSizeIcon
        color: root.isMuted ? (Theme.red || "#ff5555") : (Theme.fg || "#ffffff")
        text: root.isMuted ? "󰝟" : "󰓃"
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
