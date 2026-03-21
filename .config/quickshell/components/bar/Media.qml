import QtQuick
import Quickshell
import Quickshell.Io
import "../../globals"

Item {
    id: root

    width: mediaActive ? layout.implicitWidth : 0
    height: parent.height
    visible: mediaActive
    clip: true

    property bool mediaActive: false
    property string artist: ""
    property string title: ""
    property string playbackStatus: "Stopped"

    // Poll playerctl status — lightweight, runs only when output changes
    Process {
        id: statusProcess
        command: ["playerctl", "status"]
        stdout: SplitParser {
            onRead: message => {
                let s = message.trim();
                root.playbackStatus = s;
                root.mediaActive = (s === "Playing" || s === "Paused");
            }
        }
    }

    Process {
        id: metadataProcess
        command: ["playerctl", "metadata", "--format", "{{artist}}|||{{title}}"]
        stdout: SplitParser {
            onRead: message => {
                let parts = message.trim().split("|||");
                if (parts.length >= 2) {
                    root.artist = parts[0];
                    root.title = parts[1];
                } else if (parts.length === 1) {
                    root.artist = "";
                    root.title = parts[0];
                }
            }
        }
    }

    // Event-driven: playerctl --follow fires on any MPRIS event
    Process {
        id: followProcess
        command: ["playerctl", "status", "--follow"]
        running: true
        stdout: SplitParser {
            onRead: message => {
                let s = message.trim();
                root.playbackStatus = s;
                root.mediaActive = (s === "Playing" || s === "Paused");
                if (root.mediaActive) {
                    metadataProcess.running = true;
                }
            }
        }
    }

    // Also follow metadata changes
    Process {
        id: metadataFollowProcess
        command: ["playerctl", "metadata", "--follow", "--format", "{{artist}}|||{{title}}"]
        running: true
        stdout: SplitParser {
            onRead: message => {
                let parts = message.trim().split("|||");
                if (parts.length >= 2) {
                    root.artist = parts[0];
                    root.title = parts[1];
                } else if (parts.length === 1) {
                    root.artist = "";
                    root.title = parts[0];
                }
            }
        }
    }

    Component.onCompleted: {
        statusProcess.running = true;
        metadataProcess.running = true;
    }

    Row {
        id: layout
        anchors.centerIn: parent
        spacing: 6

        // Play/pause icon
        Text {
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSizeIcon
            color: Theme.accent
            text: root.playbackStatus === "Playing" ? "󰏤" : "󰐊"
            anchors.verticalCenter: parent.verticalCenter

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: toggleProcess.running = true
            }
        }

        // Previous
        Text {
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.fgAlpha(0.7)
            text: "󰒮"
            anchors.verticalCenter: parent.verticalCenter

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: prevProcess.running = true
            }
        }

        // Next
        Text {
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.fgAlpha(0.7)
            text: "󰒭"
            anchors.verticalCenter: parent.verticalCenter

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: nextProcess.running = true
            }
        }

        // Track info
        Text {
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSizeSmall
            font.weight: Font.DemiBold
            color: Theme.fg
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, 200)
            elide: Text.ElideRight
            text: {
                if (root.artist && root.title) return root.artist + " — " + root.title;
                if (root.title) return root.title;
                return "";
            }
        }
    }

    Behavior on width { NumberAnimation { duration: Config.animNormal; easing.type: Easing.OutQuint } }

    Process { id: toggleProcess; command: ["playerctl", "play-pause"] }
    Process { id: nextProcess;   command: ["playerctl", "next"] }
    Process { id: prevProcess;   command: ["playerctl", "previous"] }
}
