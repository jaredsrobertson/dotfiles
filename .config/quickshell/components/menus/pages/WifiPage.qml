import QtQuick
import Quickshell
import "../../../globals"
import "wifi"

Column {
    id: wifiRoot
    width: parent ? parent.width : Config.menuWidth - 2 * Config.menuPadding
    spacing: 6

    Component.onDestruction: if (btSection) btSection.clearDiscovered()

    WifiSection { width: parent.width }

    // Connection details (DNS + Speed Test)
    Column {
        width: parent.width
        spacing: 6
        visible: SystemState.wifiState === "connected"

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
