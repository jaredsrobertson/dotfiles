pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Bluetooth

// Bluetooth state from BlueZ over D-Bus (Quickshell.Bluetooth): adapter power,
// discovery, devices with connection state and battery. Replaces bluetoothctl
// + upower polling. Pairing of new devices still goes through
// scripts/bt-pair.sh, which runs a bluetoothctl agent for PIN/confirmation.
Singleton {
    id: root

    function _arr(list) { let a = []; for (let i = 0; i < (list ? list.length : 0); i++) a.push(list[i]); return a }

    readonly property var adapter: Bluetooth.defaultAdapter
    readonly property bool available: !!adapter
    readonly property bool powered: !!(adapter && adapter.enabled)
    function setPowered(on) { if (adapter) adapter.enabled = on }

    readonly property bool scanning: !!(adapter && adapter.discovering)
    function setScanning(on) { if (adapter) adapter.discovering = on }

    readonly property var devices: adapter ? _arr(adapter.devices.values) : []
    readonly property var connected: devices.filter(d => d.connected)
    readonly property var paired: devices.filter(d => !d.connected && (d.paired || d.bonded))
    readonly property var discovered: devices.filter(d => !d.connected && !d.paired && !d.bonded)

    // A device that only advertises its address (no friendly name).
    function nameless(d) {
        let n = (d.deviceName || "").replace(/[-:]/g, "").toLowerCase();
        return n === "" || n === d.address.replace(/[-:]/g, "").toLowerCase();
    }
    function label(d) { return nameless(d) && !d.name ? d.address : (d.name || d.deviceName) }
    function battery(d) { return d.batteryAvailable ? Math.round(d.battery * 100) : -1 }

    // BlueZ icon names (audio-headset, input-mouse, …), then the name.
    function glyph(d) {
        let s = ((d.icon || "") + " " + (d.name || d.deviceName || "")).toLowerCase();
        if (/headset|headphone|airpod|buds|earbud/.test(s)) return "󰋋";
        if (/audio|speaker|sound/.test(s)) return "󰓃";
        if (/keyboard/.test(s)) return "󰌌";
        if (/mouse|trackpad|pointing/.test(s)) return "󰍽";
        if (/gaming|controller|gamepad|xbox|dualsense|joystick/.test(s)) return "󰊗";
        if (/phone|pixel|galaxy|iphone/.test(s)) return "󰏲";
        return "󰂱";
    }
}
