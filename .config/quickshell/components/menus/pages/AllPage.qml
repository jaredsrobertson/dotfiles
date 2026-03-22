import QtQuick
import Quickshell
import Quickshell.Io
import "../../../globals"

Column {
    width: parent ? parent.width : Config.menuWidth - 2 * Config.menuPadding
    spacing: 0

    // --- Theme Name ---
    Text {
        text: Theme.themeName; color: Theme.accent
        font.family: Theme.fontFamily; font.pixelSize: Config.menuHeaderSize; font.weight: Font.DemiBold
    }
    Item { width: 1; height: 8 }
    Rectangle { width: parent.width; height: 1; color: Theme.fgAlpha(0.08) }
    Item { width: 1; height: 8 }

    // --- Network Info ---
    Column {
        width: parent.width; spacing: 4

        Row {
            width: parent.width; spacing: 8
            Text {
                text: SystemState.wifiState === "connected" ? "󰤨" : "󰤭"
                color: SystemState.wifiState === "connected" ? Theme.fg : Theme.red
                font.family: Theme.fontFamily; font.pixelSize: Config.menuIconSize
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                text: SystemState.wifiState === "connected" ? SystemState.wifiSsid : "Disconnected"
                color: Theme.fg; font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize; font.weight: Font.DemiBold
                anchors.verticalCenter: parent.verticalCenter
            }
        }
        Text {
            visible: SystemState.wifiState === "connected"
            text: SystemState.wifiSignal + "%  ·  " + SystemState.localIp
            color: Theme.fgAlpha(0.6); font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
        }
    }

    Item { width: 1; height: 8 }
    Rectangle { width: parent.width; height: 1; color: Theme.fgAlpha(0.08) }
    Item { width: 1; height: 8 }

    // --- Volume + Brightness ---
    Column {
        width: parent.width; spacing: 10

        // Volume
        Column {
            width: parent.width; spacing: 6
            Row {
                width: parent.width
                Text {
                    text: SystemState.isMuted ? "󰝟" : "󰓃"
                    color: SystemState.isMuted ? Theme.red : Theme.fg
                    font.family: Theme.fontFamily; font.pixelSize: Config.menuIconSize
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: toggleMuteProcess.running = true }
                }
                Item { width: 8; height: 1 }
                Text { text: "Volume"; color: Theme.fg; font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize; anchors.verticalCenter: parent.verticalCenter }
                Item { width: parent.width - 130; height: 1 }
                Text { text: SystemState.volume + "%"; color: Theme.fgAlpha(0.4); font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize; anchors.verticalCenter: parent.verticalCenter }
            }
            Item {
                width: parent.width; height: 18
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 5; radius: 3; color: Theme.fgAlpha(0.12)
                    Rectangle { width: parent.width * (Math.min(SystemState.volume, 100) / 100); height: parent.height; radius: 3; color: SystemState.isMuted ? Theme.red : Theme.accent; Behavior on width { NumberAnimation { duration: 100 } } }
                }
                MouseArea {
                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                    onClicked: function(mouse) {
                        let v = Math.max(0, Math.min(100, Math.round(mouse.x / width * 100)));
                        SystemState.volume = v;
                        setVolProcess.targetVol = v; setVolProcess.running = true;
                    }
                }
            }
        }

        // Brightness
        Column {
            width: parent.width; spacing: 6
            Row {
                width: parent.width
                Text { text: "󰃠"; color: Theme.fg; font.family: Theme.fontFamily; font.pixelSize: Config.menuIconSize }
                Item { width: 8; height: 1 }
                Text { text: "Brightness"; color: Theme.fg; font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize; anchors.verticalCenter: parent.verticalCenter }
                Item { width: parent.width - 140; height: 1 }
                Text { text: SystemState.brightness + "%"; color: Theme.fgAlpha(0.4); font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize; anchors.verticalCenter: parent.verticalCenter }
            }
            Item {
                width: parent.width; height: 18
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 5; radius: 3; color: Theme.fgAlpha(0.12)
                    Rectangle { width: parent.width * (SystemState.brightness / 100); height: parent.height; radius: 3; color: Theme.yellow; Behavior on width { NumberAnimation { duration: 100 } } }
                }
                MouseArea {
                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                    onClicked: function(mouse) {
                        let b = Math.max(5, Math.min(100, Math.round(mouse.x / width * 100)));
                        SystemState.brightness = b;
                        setBrightProcess.targetBright = b; setBrightProcess.running = true;
                    }
                }
            }
        }
    }

    Item { width: 1; height: 8 }
    Rectangle { width: parent.width; height: 1; color: Theme.fgAlpha(0.08) }
    Item { width: 1; height: 8 }

    // --- Battery + Power Profile ---
    Column {
        width: parent.width; spacing: 10

        Row {
            width: parent.width; spacing: 8
            Text {
                text: SystemState.isCharging ? "󰂄" : (SystemState.battPercent <= 20 ? "󰁻" : "󰁹")
                color: SystemState.isCharging ? Theme.green : (SystemState.battPercent <= 20 ? Theme.red : Theme.fg)
                font.family: Theme.fontFamily; font.pixelSize: 18; anchors.verticalCenter: parent.verticalCenter
            }
            Text { text: SystemState.battPercent + "%"; color: SystemState.isCharging ? Theme.green : Theme.fg; font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize; font.weight: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter }
            Text { text: "·"; color: Theme.fgAlpha(0.25); font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize; anchors.verticalCenter: parent.verticalCenter }
            Text { text: SystemState.isCharging ? "Charging" : "On battery"; color: Theme.fgAlpha(0.4); font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize; anchors.verticalCenter: parent.verticalCenter }
        }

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
                    color: SystemState.powerProfile === modelData.value ? Theme.accentAlpha(0.2) : Theme.fgAlpha(0.06)
                    border.color: SystemState.powerProfile === modelData.value ? Theme.accent : "transparent"; border.width: 1
                    Text {
                        anchors.centerIn: parent; text: modelData.label
                        color: SystemState.powerProfile === modelData.value ? Theme.accent : Theme.fg
                        font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                        font.weight: SystemState.powerProfile === modelData.value ? Font.DemiBold : Font.Normal
                    }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { setProfileProcess.targetProfile = modelData.value; setProfileProcess.running = true; } }
                    Behavior on color { ColorAnimation { duration: Config.animFast } }
                }
            }
        }
    }

    // --- Action Processes ---
    Process { id: toggleMuteProcess; command: ["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"] }
    Process { id: setVolProcess; property int targetVol: 50; command: ["wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@", (targetVol / 100).toFixed(2)] }
    Process { id: setBrightProcess; property int targetBright: 50; command: ["brightnessctl", "-d", "nvidia_0", "set", targetBright + "%"] }
    Process { id: setProfileProcess; property string targetProfile: "balanced"; command: ["powerprofilesctl", "set", targetProfile]; onExited: { SystemState.powerProfile = targetProfile } }
}
