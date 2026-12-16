import QtQuick
import Quickshell
import "../../../globals"
import "../../controls"

// CPU / GPU / memory / disk meters + system details (SystemMonitors polls
// sysinfo.sh every 3 s while the menu is open; GPU only on this page).
Column {
    id: pcRoot
    width: parent ? parent.width : Config.menuWidth - 2 * Config.menuPadding
    spacing: Config.gapItem

    function tempColor(t, warn, hot) { return t >= hot ? Theme.red : (t >= warn ? Theme.yellow : Theme.fgAlpha(Config.alphaMeta)) }
    function gb(mb) { return (mb / 1024).toFixed(1) }

    LevelControl {
        interactive: false
        glyph: "󰻠"; label: "CPU"
        extraText: SystemState.cpuTemp + "°C"
        extraColor: pcRoot.tempColor(SystemState.cpuTemp, 75, 90)
        valueText: SystemState.cpuUsage + "%"
        value: SystemState.cpuUsage
        note: SystemState.cpuModel
    }

    LevelControl {
        interactive: false
        glyph: "󰢮"; label: "GPU"
        extraText: SystemState.gpuAsleep ? "asleep" : SystemState.gpuTemp + "°C"
        extraColor: SystemState.gpuAsleep ? Theme.fgAlpha(Config.alphaMeta) : pcRoot.tempColor(SystemState.gpuTemp, 70, 85)
        valueText: SystemState.gpuAsleep ? "" : SystemState.gpuUsage + "%"
        value: SystemState.gpuAsleep ? 0 : SystemState.gpuUsage
        fillColor: Theme.accentAlt
        note: {
            let parts = [];
            if (SystemState.gpuModel) parts.push(SystemState.gpuModel);
            if (!SystemState.gpuAsleep && SystemState.gpuMemTotal > 0)
                parts.push("VRAM  " + pcRoot.gb(SystemState.gpuMemUsed) + " / " + pcRoot.gb(SystemState.gpuMemTotal) + " GB");
            return parts.join("  ·  ");
        }
    }

    Separator { gap: Config.gapTight }

    LevelControl {
        interactive: false
        glyph: "󰍛"; label: "Memory"
        valueText: pcRoot.gb(SystemState.ramUsed) + " / " + pcRoot.gb(SystemState.ramTotal) + " GB"
        value: SystemState.ramTotal > 0 ? 100 * SystemState.ramUsed / SystemState.ramTotal : 0
        fillColor: Theme.blue
    }

    LevelControl {
        readonly property real pct: SystemState.diskTotal > 0 ? SystemState.diskUsed / SystemState.diskTotal : 0
        interactive: false
        glyph: "󰋊"; label: "/"
        valueText: SystemState.diskUsed + " / " + SystemState.diskTotal + " GB"
        value: 100 * pct
        fillColor: pct >= 0.9 ? Theme.red : (pct >= 0.75 ? Theme.yellow : Theme.cyan)
    }

    Separator { gap: Config.gapTight }

    Column {
        width: parent.width
        InfoRow { label: "Uptime"; value: SystemState.uptime }
        InfoRow { label: "Boot"; value: SystemState.bootSpeed; visible: value !== "" }
        InfoRow { label: "Kernel"; value: SystemState.kernel }
        InfoRow { label: "Host"; value: SystemState.hostname }
    }
}
