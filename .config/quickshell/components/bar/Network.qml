import QtQuick
import Quickshell
import Quickshell.Io
import "../../globals"

Item {
    id: root
    width: iconText.implicitWidth + 8
    height: parent.height

    // Primary-interface-aware glyph:
    //   eth connected  -> wired glyph
    //   wifi connected  -> wifi glyph
    //   disconnected    -> red slashed glyph (matches the active medium)
    readonly property bool ethPrimary: SystemState.primaryNet === "eth"
    readonly property bool connected: ethPrimary
        ? (SystemState.ethState === "connected")
        : (SystemState.wifiState === "connected")

    Text {
        id: iconText; anchors.centerIn: parent
        font.family: Theme.fontFamily; font.pixelSize: Theme.fontSizeIcon
        text: {
            if (root.ethPrimary) return root.connected ? "󰈁" : "󰈂";
            return root.connected ? "󰤨" : "󰤭";
        }
        color: root.connected ? Theme.fgAlpha(Config.alphaBarIcon) : Theme.red
    }

    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: openProcess.running = true }
    Process { id: openProcess; command: ["quickshell", "ipc", "call", "shell", "openMenu", "wifi"] }
}
