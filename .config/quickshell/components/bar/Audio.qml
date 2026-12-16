import QtQuick
import "../../globals"

// Volume page; right-click = mute.
BarButton {
    glyph: Sound.muted ? "󰝟" : "󰓃"
    glyphColor: Sound.muted ? Theme.red : Theme.fgAlpha(Config.alphaBarIcon)
    menuPage: "volume"
    onRightClicked: Sound.toggleMute()
}
