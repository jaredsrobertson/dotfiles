import QtQuick
import Quickshell.Io
import "../../globals"

BarButton {
    glyph: SystemState.isMuted ? "󰝟" : "󰓃"
    glyphColor: SystemState.isMuted ? Theme.red : Theme.fgAlpha(Config.alphaBarIcon)
    menuPage: "volume"
    onRightClicked: muteProcess.running = true

    Process { id: muteProcess; command: ["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"] }
}
