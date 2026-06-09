import QtQuick
import "../../globals"

BarButton {
    // Connected: wifi -> bars glyph, ethernet -> globe.
    // Not connected (either medium): universal globe-with-slash.
    readonly property bool ethPrimary: SystemState.primaryNet === "eth"
    readonly property bool connected: ethPrimary
        ? (SystemState.ethState === "connected")
        : (SystemState.wifiState === "connected")

    glyph: connected ? (ethPrimary ? "󰖟" : "󰤨") : "󰖪"
    glyphColor: connected ? Theme.fgAlpha(Config.alphaBarIcon) : Theme.red
    menuPage: "wifi"
}
