import QtQuick
import "../../globals"

// Keyboard-hint footer shared by every overlay: same size, color and distance
// from the panel bottom. Format: "key action  ·  key action".
Text {
    anchors.bottom: parent.bottom
    anchors.bottomMargin: Config.panelBottom
    anchors.horizontalCenter: parent.horizontalCenter
    color: Theme.fgAlpha(Config.alphaMuted)
    font.family: Theme.fontFamily
    font.pixelSize: Config.textMeta
}
