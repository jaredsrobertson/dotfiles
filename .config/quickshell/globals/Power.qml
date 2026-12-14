pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower

// Power modes, Gaming, Stay awake, GPU restart — front end to
// scripts/power-mode.sh (which owns the real state) and power-helper.
//
//   Power.setMode("low" | "balanced" | "max")
//   Power.setGaming(true | false)
//   Power.stayAwake = true          (IdleInhibitor in Bar.qml)
//   Power.restartGpu()              reboot into the other MUX mode
//
// Unplug rule: Stay awake off; Gaming off; Max Power -> Balanced.
Singleton {
    id: root

    property string mode: "balanced"     // low | balanced | max
    property bool gaming: false
    property bool stayAwake: false       // session only, not persisted
    property string mux: ""              // hybrid | discrete
    property bool muxSwitchable: false   // LenovoLegionLinux loaded
    property bool busy: false

    readonly property string script: Config.scriptsDir + "/power-mode.sh"

    function setMode(m) {
        if (busy || (m === mode && !gaming)) return;
        mode = m; gaming = false;            // optimistic; status re-read after
        run([script, m]);
    }

    function setGaming(on) {
        if (busy || on === gaming) return;
        gaming = on;
        if (on) mode = "max";
        run([script, on ? "gaming-on" : "gaming-off"]);
    }

    function restartGpu() {
        if (!muxSwitchable) return;
        run(["sudo", "-n", "/usr/local/bin/power-helper", "mux", mux === "hybrid" ? "discrete" : "hybrid"]);
    }

    function refresh() { readStatus.running = true }

    function run(cmd) {
        busy = true;
        runner.command = cmd;
        runner.running = true;
    }

    Process {
        id: runner
        onExited: { root.busy = false; root.refresh(); }
    }

    Process {
        id: readStatus
        command: [root.script, "status"]
        stdout: SplitParser {
            onRead: line => {
                let i = line.indexOf("=");
                if (i < 0) return;
                let k = line.slice(0, i), v = line.slice(i + 1).trim();
                if (k === "mode") root.mode = v;
                else if (k === "gaming") root.gaming = v === "1";
                else if (k === "mux") root.mux = v;
                else if (k === "mux_switchable") root.muxSwitchable = v === "1";
            }
        }
    }

    Connections {
        target: UPower
        function onOnBatteryChanged() {
            if (!UPower.onBattery) return;
            root.stayAwake = false;
            if (root.gaming || root.mode === "max") {
                root.gaming = false;
                root.run([root.script, "unplugged"]);
            }
        }
    }

    Component.onCompleted: refresh()
}
