import QtQuick
import Quickshell
import Quickshell.Io
import "../../../globals"
import "../../controls"

Column {
    id: battRoot
    width: parent ? parent.width : Config.menuWidth - 2 * Config.menuPadding
    spacing: 10

    // --- Battery detail state (from upower) ---
    property string timeRemaining: ""
    property string powerDraw: ""
    property int healthPercent: -1
    property string energyFull: ""
    property string energyDesign: ""

    onVisibleChanged: {
        if (visible) fetchBattDetail.running = true;
    }

    // =========================================================================
    // Battery Status
    // =========================================================================

    Row {
        width: parent.width; spacing: 8
        Text {
            text: SystemState.isCharging ? "󰂄" : (SystemState.battPercent <= 20 ? "󰁻" : "󰁹")
            color: SystemState.isCharging ? Theme.green : (SystemState.battPercent <= 20 ? Theme.red : Theme.fg)
            font.family: Theme.fontFamily; font.pixelSize: 18; anchors.verticalCenter: parent.verticalCenter
        }
        Text {
            text: SystemState.battPercent + "%"
            color: SystemState.isCharging ? Theme.green : Theme.fg
            font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize; font.weight: Font.DemiBold
            anchors.verticalCenter: parent.verticalCenter
        }
        Text { text: "·"; color: Theme.fgAlpha(Config.alphaMuted); font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize; anchors.verticalCenter: parent.verticalCenter }
        Text {
            text: SystemState.isCharging ? "Charging" : "On battery"
            color: Theme.fgAlpha(Config.alphaMeta); font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
            anchors.verticalCenter: parent.verticalCenter
        }
    }

    // =========================================================================
    // Battery Details
    // =========================================================================

    Column {
        width: parent.width; spacing: 4

        // Time remaining
        Item {
            width: parent.width; height: 22
            visible: battRoot.timeRemaining !== ""
            Text {
                text: SystemState.isCharging ? "Time to full" : "Time remaining"
                color: Theme.fgAlpha(Config.alphaSecondary)
                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                text: battRoot.timeRemaining
                color: Theme.fg; font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            }
        }

        // Power draw
        Item {
            width: parent.width; height: 22
            visible: battRoot.powerDraw !== ""
            Text {
                text: "Power draw"
                color: Theme.fgAlpha(Config.alphaSecondary)
                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                text: battRoot.powerDraw
                color: Theme.fg; font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            }
        }

        // Battery health
        Item {
            width: parent.width; height: 22
            visible: battRoot.healthPercent >= 0
            Text {
                text: "Battery health"
                color: Theme.fgAlpha(Config.alphaSecondary)
                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                text: battRoot.healthPercent + "%"
                color: {
                    if (battRoot.healthPercent >= 80) return Theme.fg;
                    if (battRoot.healthPercent >= 50) return Theme.yellow;
                    return Theme.red;
                }
                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            }
        }

        // Capacity detail
        Item {
            width: parent.width; height: 22
            visible: battRoot.energyFull !== "" && battRoot.energyDesign !== ""
            Text {
                text: "Capacity"
                color: Theme.fgAlpha(Config.alphaSecondary)
                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                text: battRoot.energyFull + " / " + battRoot.energyDesign + " Wh"
                color: Theme.fgAlpha(Config.alphaMeta)
                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            }
        }
    }

    Rectangle { width: parent.width; height: 1; color: Theme.fgAlpha(Config.alphaSeparator) }

    // =========================================================================
    // Power Profile
    // =========================================================================

    PowerProfileChips { width: parent.width }

    // =========================================================================
    // Battery Detail Fetch (upower -i)
    // =========================================================================

    Process {
        id: fetchBattDetail
        command: ["bash", "-c",
            "upower -i $(upower -e 2>/dev/null | /usr/bin/grep BAT | head -1) 2>/dev/null | awk -F: '" +
            "/time to empty/  {gsub(/^ +/,\"\",$2); print \"tte=\" $2} " +
            "/time to full/   {gsub(/^ +/,\"\",$2); print \"ttf=\" $2} " +
            "/energy-rate/    {gsub(/^ +/,\"\",$2); print \"rate=\" $2} " +
            "/energy-full:/   {gsub(/^ +| Wh/,\"\",$2); print \"efull=\" $2} " +
            "/energy-full-design/ {gsub(/^ +| Wh/,\"\",$2); print \"edesign=\" $2} " +
            "'"
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                let tte = "", ttf = "", rate = "", efull = "", edesign = "";
                let lines = text.trim().split('\n');
                for (let i = 0; i < lines.length; i++) {
                    let eq = lines[i].indexOf('=');
                    if (eq < 0) continue;
                    let k = lines[i].substring(0, eq);
                    let v = lines[i].substring(eq + 1).trim();
                    if (k === "tte") tte = v;
                    else if (k === "ttf") ttf = v;
                    else if (k === "rate") rate = v;
                    else if (k === "efull") efull = v;
                    else if (k === "edesign") edesign = v;
                }

                // Time remaining
                if (SystemState.isCharging && ttf) battRoot.timeRemaining = ttf;
                else if (!SystemState.isCharging && tte) battRoot.timeRemaining = tte;
                else battRoot.timeRemaining = "";

                // Power draw
                if (rate) {
                    let watts = parseFloat(rate);
                    battRoot.powerDraw = watts > 0 ? watts.toFixed(1) + " W" : "";
                } else {
                    battRoot.powerDraw = "";
                }

                // Health
                if (efull && edesign) {
                    let full = parseFloat(efull);
                    let design = parseFloat(edesign);
                    if (design > 0) {
                        battRoot.healthPercent = Math.round(full / design * 100);
                        battRoot.energyFull = full.toFixed(1);
                        battRoot.energyDesign = design.toFixed(1);
                    }
                }
            }
        }
    }

    // Refresh battery details periodically while page is visible
    Timer {
        interval: 30000; running: battRoot.visible; repeat: true
        onTriggered: fetchBattDetail.running = true
    }
}
