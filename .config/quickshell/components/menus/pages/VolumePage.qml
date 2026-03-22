import QtQuick
import Quickshell
import Quickshell.Io
import "../../../globals"

Column {
    width: parent ? parent.width : Config.menuWidth - 2 * Config.menuPadding
    spacing: 10

    // --- Volume ---
    Column {
        width: parent.width; spacing: 6
        Item {
            width: parent.width; height: vpVolIcon.implicitHeight
            Text {
                id: vpVolIcon
                text: SystemState.isMuted ? "󰝟" : "󰓃"
                color: SystemState.isMuted ? Theme.red : Theme.fg
                font.family: Theme.fontFamily; font.pixelSize: Config.menuIconSize
                anchors.verticalCenter: parent.verticalCenter
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: toggleMuteProcess.running = true }
            }
            Text {
                id: vpVolLabel; text: "Volume"; color: Theme.fg
                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                anchors.left: vpVolIcon.right; anchors.leftMargin: 8; anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                id: vpVolValue; text: SystemState.volume + "%"; color: Theme.fgAlpha(Config.alphaMeta)
                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            }
        }
        Item {
            width: parent.width; height: 18
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 5; radius: 3; color: Theme.fgAlpha(Config.alphaTrack)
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

    // --- Brightness ---
    Column {
        width: parent.width; spacing: 6
        Item {
            width: parent.width; height: vpBrightIcon.implicitHeight
            Text {
                id: vpBrightIcon; text: "󰃠"; color: Theme.fg
                font.family: Theme.fontFamily; font.pixelSize: Config.menuIconSize
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                id: vpBrightLabel; text: "Brightness"; color: Theme.fg
                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                anchors.left: vpBrightIcon.right; anchors.leftMargin: 8; anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                id: vpBrightValue; text: SystemState.brightness + "%"; color: Theme.fgAlpha(Config.alphaMeta)
                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            }
        }
        Item {
            width: parent.width; height: 18
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 5; radius: 3; color: Theme.fgAlpha(Config.alphaTrack)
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

    // --- Action Processes ---
    Process { id: toggleMuteProcess; command: ["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"] }
    Process { id: setVolProcess; property int targetVol: 50; command: ["wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@", (targetVol / 100).toFixed(2)] }
    Process { id: setBrightProcess; property int targetBright: 50; command: ["brightnessctl", "-d", "nvidia_0", "set", targetBright + "%"] }
}
