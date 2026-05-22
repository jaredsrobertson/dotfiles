import QtQuick
import "../../globals"

BarButton {
    // eth connected -> wired glyph; wifi connected -> wifi glyph;
    // disconnected -> red slashed glyph matching the active medium.
    readonly property bool ethPrimary: SystemState.primaryNet === "eth"
    readonly property bool connected: ethPrimary
        ? (SystemState.ethState === "connected")
        : (SystemState.wifiState === "connected")

    glyph: ethPrimary ? (connected ? "󰈁" : "󰈂") : (connected ? "󰤨" : "󰤭")
    glyphColor: connected ? Theme.fgAlpha(Config.alphaBarIcon) : Theme.red
    menuPage: "wifi"
}
