import QtQuick
import Quickshell.Io
import "../../globals"

// Brightness via brightness.sh (brightnessctl, ddcutil or no-op); hidden with
// no controllable backlight. The fill follows the drag at once; the write is
// debounced 80 ms, since a ddcutil i2c write costs 100s of ms.
LevelControl {
    visible: SystemState.hasBacklight
    glyph: "󰃠"
    label: "Brightness"
    value: SystemState.brightness
    valueText: SystemState.brightness + "%"
    fillColor: Theme.yellow
    minPct: 5
    commitMs: 80
    onMoved: function(v) { SystemState.brightness = v }
    onCommitted: function(v) {
        setBright.command = [Config.scriptsDir + "/brightness.sh", "set", String(v)];
        setBright.running = true;
    }

    Process { id: setBright }
}
