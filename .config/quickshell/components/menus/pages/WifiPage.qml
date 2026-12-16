import QtQuick
import Quickshell
import "../../../globals"
import "../../controls"
import "wifi"

// Network: Wi-Fi / primary link, speed test + DNS when online, Bluetooth.
Column {
    id: wifiRoot
    width: parent ? parent.width : Config.menuWidth - 2 * Config.menuPadding
    spacing: Config.gapItem

    // Set by UnifiedMenu: current page and menu shown. Gates the Wi-Fi scan,
    // DNS lookup and Bluetooth discovery.
    property bool pageActive: false

    WifiSection { active: wifiRoot.pageActive }

    // Connection details — whenever online (eth or wifi)
    Column {
        width: parent.width
        spacing: Config.gapItem
        visible: Net.online

        Separator { gap: Config.gapTight }
        SpeedTest {}
        DnsControl { active: wifiRoot.pageActive }
    }

    Separator { gap: Config.gapTight }

    BluetoothSection { active: wifiRoot.pageActive }
}
