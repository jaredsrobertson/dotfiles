import QtQuick
import Quickshell.Services.SystemTray
import "../../globals"

// Referencing SystemTray here (bar loads at shell start) is also what makes
// Quickshell claim the StatusNotifierWatcher name early in the session.
BarButton {
    glyph: "󰅀"
    menuPage: "tray"
    glyphColor: SystemTray.items.values.length > 0
        ? Theme.fgAlpha(Config.alphaBarIcon)
        : Theme.fgAlpha(Config.alphaMuted)
}
