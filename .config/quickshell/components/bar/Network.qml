import QtQuick
import "../../globals"

BarButton {
    // Connected: wifi -> bars glyph, ethernet -> globe.
    // Not connected (either medium): universal globe-with-slash.
    readonly property bool ethPrimary: Net.primary === "eth"
    readonly property bool connected: ethPrimary ? Net.ethUp : Net.wifiUp

    glyph: connected ? (ethPrimary ? "󰖟" : "󰤨") : "󰖪"
    glyphColor: connected ? Theme.fgAlpha(Config.alphaBarIcon) : Theme.red
    menuPage: "wifi"
}
