import QtQuick
import Quickshell
import Quickshell.Io
import "../../../globals"

Column {
    width: parent ? parent.width : Config.menuWidth - 2 * Config.menuPadding
    spacing: 10

    // --- Battery Status ---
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

    // --- Power Profile ---
    Row {
        width: parent.width; spacing: 4
        Repeater {
            model: [
                { label: "Quiet", value: "power-saver" },
                { label: "Balanced", value: "balanced" },
                { label: "Performance", value: "performance" }
            ]
            Rectangle {
                required property var modelData; required property int index
                width: Math.floor((parent.width - 8) / 3) + (index === 2 ? (parent.width - 8) % 3 : 0); height: 30; radius: 6
                color: SystemState.powerProfile === modelData.value ? Theme.accentAlpha(Config.alphaActiveButton) : Theme.fgAlpha(Config.alphaHover)
                border.color: SystemState.powerProfile === modelData.value ? Theme.accent : "transparent"; border.width: 1
                Text {
                    anchors.centerIn: parent; text: modelData.label
                    color: SystemState.powerProfile === modelData.value ? Theme.accent : Theme.fg
                    font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                    font.weight: SystemState.powerProfile === modelData.value ? Font.DemiBold : Font.Normal
                }
                MouseArea {
                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                    onClicked: { setProfileProcess.targetProfile = modelData.value; setProfileProcess.running = true; }
                }
                Behavior on color { ColorAnimation { duration: Config.animFast } }
            }
        }
    }

    // --- Action ---
    Process {
        id: setProfileProcess; property string targetProfile: "balanced"
        command: ["powerprofilesctl", "set", targetProfile]
        onExited: { SystemState.powerProfile = targetProfile }
    }
}
