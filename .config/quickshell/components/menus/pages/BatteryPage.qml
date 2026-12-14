import QtQuick
import Quickshell
import Quickshell.Io
import "../../../globals"
import "../../controls"

Column {
    id: battRoot
    width: parent ? parent.width : Config.menuWidth - 2 * Config.menuPadding
    spacing: 10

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
            visible: SystemState.battTimeRemaining !== ""
            Text {
                text: SystemState.isCharging ? "Time to full" : "Time remaining"
                color: Theme.fgAlpha(Config.alphaSecondary)
                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                text: SystemState.battTimeRemaining
                color: Theme.fg; font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            }
        }

        // Power draw
        Item {
            width: parent.width; height: 22
            visible: SystemState.battPowerDraw !== ""
            Text {
                text: "Power draw"
                color: Theme.fgAlpha(Config.alphaSecondary)
                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                text: SystemState.battPowerDraw
                color: Theme.fg; font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            }
        }

        // Battery health
        Item {
            width: parent.width; height: 22
            visible: SystemState.battHealthPercent >= 0
            Text {
                text: "Battery health"
                color: Theme.fgAlpha(Config.alphaSecondary)
                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                text: SystemState.battHealthPercent + "%"
                color: {
                    if (SystemState.battHealthPercent >= 80) return Theme.fg;
                    if (SystemState.battHealthPercent >= 50) return Theme.yellow;
                    return Theme.red;
                }
                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            }
        }

        // Capacity detail
        Item {
            width: parent.width; height: 22
            visible: SystemState.battEnergyFull !== "" && SystemState.battEnergyDesign !== ""
            Text {
                text: "Capacity"
                color: Theme.fgAlpha(Config.alphaSecondary)
                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                text: SystemState.battEnergyFull + " / " + SystemState.battEnergyDesign + " Wh"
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

    // Idle profile: what happens when the laptop is left alone
    Text {
        width: parent.width
        text: {
            if (Power.stayAwake || Power.gaming) return "Idle: stays awake";
            return Power.idleProfile === "home"
                ? "Idle: Home  ·  lock at 60 min  ·  sleep at 2 h"
                : "Idle: Away  ·  lock at 7 min  ·  sleep at 30 min";
        }
        color: Theme.fgAlpha(Config.alphaMeta)
        font.family: Theme.fontFamily; font.pixelSize: Config.textSmall
        elide: Text.ElideRight
    }

    Grid {
        id: powerToggles
        width: parent.width
        columns: 2
        rowSpacing: 6
        columnSpacing: 6
        property real cellW: (width - columnSpacing) / 2

        ToggleChip {
            cellWidth: powerToggles.cellW
            active: Power.gaming
            icon: "󰊴"
            label: "Gaming"
            sublabel: Power.gaming ? "Max Power · VRR · DND" : "Off"
            onClicked: Power.setGaming(!Power.gaming)
        }

        ToggleChip {
            cellWidth: powerToggles.cellW
            active: Power.stayAwake
            icon: Power.stayAwake ? "󰅶" : "󰾪"
            label: "Stay Awake"
            sublabel: Power.stayAwake ? "Until unplugged" : "Off"
            onClicked: Power.stayAwake = !Power.stayAwake
        }
    }

    // GPU MUX: reboot into the other mode. Two clicks (the second within 4 s)
    // because it restarts the laptop.
    ToggleChip {
        id: gpuRestart
        visible: Power.muxSwitchable
        cellWidth: parent.width
        property bool armed: false
        readonly property string target: Power.mux === "hybrid" ? "Discrete" : "Hybrid"
        active: armed
        icon: "󰢮"
        label: "Restart in " + target
        sublabel: armed ? "Click again to restart now"
                        : (target === "Discrete" ? "NVIDIA renders + drives the display" : "Intel display, NVIDIA sleeps · better battery")
        onClicked: {
            if (armed) { armed = false; Power.restartGpu(); }
            else { armed = true; disarm.restart(); }
        }
        Timer { id: disarm; interval: 4000; onTriggered: gpuRestart.armed = false }
    }
}
