import QtQuick
import "../../globals"

// Nerd Font glyph on the icon scale.  Glyph { text: "󰓃"; size: Config.iconSm }
Text {
    property int size: Config.iconMd
    color: Theme.fg
    font.family: Theme.fontFamily
    font.pixelSize: size
}
