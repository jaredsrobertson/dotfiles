import QtQuick
import Quickshell
import "../../../globals"
import "wifi"

Column {
    id: wifiRoot
    width: parent ? parent.width : Config.menuWidth - 2 * Config.menuPadding
    spacing: 6

    // Online over either medium — drives the connection-details visibility so
    // an ethernet desktop still shows Speed Test + DNS.
    readonly property bool online: (SystemState.primaryNet === "eth" && SystemState.ethState === "connected")
                                   || SystemState.wifiState === "connected"

    Component.onDestruction: if (btSection) btSection.clearDiscovered()

    WifiSection { width: parent.width }

    // Connection details (DNS + Speed Test) — shown whenever online (eth or wifi)
    Column {
        width: parent.width
        spacing: 6
        visible: wifiRoot.online

        Item { width: 1; height: 4 }
        Rectangle { width: parent.width; height: 1; color: Theme.fgAlpha(Config.alphaSeparator) }
        Item { width: 1; height: 6 }

        SpeedTest { width: parent.width }

        Item { width: 1; height: 6 }

        DnsControl { width: parent.width }
    }

    Item { width: 1; height: 2 }
    Rectangle { width: parent.width; height: 1; color: Theme.fgAlpha(Config.alphaSeparator) }
    Item { width: 1; height: 4 }

    BluetoothSection { id: btSection; width: parent.width }
}
