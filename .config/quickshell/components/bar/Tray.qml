import QtQuick
import "../../globals"

BarButton {
    glyph: "󰅀"
    menuPage: "tray"
    glyphColor: SystemState.trayItems.length > 0
        ? Theme.fgAlpha(Config.alphaBarIcon)
        : Theme.fgAlpha(Config.alphaMuted)
}
