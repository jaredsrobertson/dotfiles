pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Networking

// Network state from NetworkManager over D-Bus (Quickshell.Networking):
// devices, connection state, Wi-Fi networks, radio switch, connect/forget.
// Replaces nmcli monitor + nmcli parsing in SystemMonitors / WifiSection.
// Only the IPv4 address still comes from `ip` (the service doesn't expose it),
// re-read when the primary device or its connection changes.
//
// Primary link: connected ethernet wins, else Wi-Fi (if the machine has it).
Singleton {
    id: root

    // QML list properties -> plain JS arrays (Array methods not guaranteed).
    function _arr(list) { let a = []; for (let i = 0; i < (list ? list.length : 0); i++) a.push(list[i]); return a }

    readonly property var devices: _arr(Networking.devices.values)
    readonly property var wifi: devices.find(d => d.type === DeviceType.Wifi) || null
    readonly property var wired: devices.find(d => d.type === DeviceType.Wired) || null

    readonly property bool wifiUp: !!(wifi && wifi.connected)
    readonly property bool ethUp: !!(wired && wired.connected)
    readonly property bool online: wifiUp || ethUp
    readonly property string primary: ethUp ? "eth" : (wifi ? "wifi" : "none")
    readonly property string device: ethUp ? wired.name : (wifi ? wifi.name : "")

    // Wi-Fi
    readonly property bool radioOn: Networking.wifiEnabled
    function setRadio(on) { Networking.wifiEnabled = on }

    readonly property var networks: wifi ? _arr(wifi.networks.values) : []
    readonly property var active: networks.find(n => n.connected) || null
    readonly property string ssid: active ? active.name : ""
    readonly property int signal: active ? Math.round(active.signalStrength * 100) : 0

    // Other visible networks, strongest first, one row per SSID.
    readonly property var available: {
        let seen = {}, out = [];
        let sorted = networks.filter(n => !n.connected && n.name !== "")
                             .sort((a, b) => b.signalStrength - a.signalStrength);
        for (let n of sorted) { if (!seen[n.name]) { seen[n.name] = true; out.push(n); } }
        return out;
    }

    // Open (or OWE) networks connect without a password.
    function needsPassword(n) {
        return !n.known && n.security !== WifiSecurityType.Open && n.security !== WifiSecurityType.Owe
    }

    // Scanning is on only while someone looks at the list (WifiSection).
    function setScanning(on) { if (wifi) wifi.scannerEnabled = on }

    // IPv4 of the primary device
    property string ip: ""
    onDeviceChanged: ipDebounce.restart()
    onOnlineChanged: ipDebounce.restart()
    onActiveChanged: ipDebounce.restart()
    Timer {
        id: ipDebounce
        interval: 800            // DHCP lands a moment after "connected"
        onTriggered: {
            if (!root.online || root.device === "") { root.ip = ""; return; }
            ipProc.running = true;
        }
    }
    Process {
        id: ipProc
        command: ["ip", "-4", "-o", "addr", "show", "dev", root.device]
        stdout: StdioCollector {
            onStreamFinished: { let m = text.match(/inet (\d+\.\d+\.\d+\.\d+)/); root.ip = m ? m[1] : ""; }
        }
    }
    Component.onCompleted: ipDebounce.restart()
}
