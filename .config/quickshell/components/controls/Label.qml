import QtQuick
import "../../globals"

// Text on the type scale.  Label { text: "Uptime"; size: Config.textSmall; muted: true }
Text {
    property int size: Config.textBody
    property bool bold: false
    color: Theme.fg
    font.family: Theme.fontFamily
    font.pixelSize: size
    font.weight: bold ? Font.DemiBold : Font.Normal
    elide: Text.ElideRight
}
