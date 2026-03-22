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

    property bool playerctlAvailable: false
    property bool mediaActive: false
    property string artist: ""
    property string title: ""
    property string playbackStatus: "Stopped"

    // Check if playerctl exists before starting monitors
    Process {
        id: checkPlayerctl
        command: ["bash", "-c", "command -v playerctl >/dev/null 2>&1 && echo yes || echo no"]
        stdout: SplitParser {
            onRead: message => {
                root.playerctlAvailable = (message.trim() === "yes");
                if (root.playerctlAvailable) {
                    statusProcess.running = true;
                    metadataProcess.running = true;
                    followProcess.running = true;
                    metadataFollowProcess.running = true;
                }
            }
        }
    }
    Component.onCompleted: checkPlayerctl.running = true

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
        onExited: function(exitCode, exitStatus) {
            // playerctl returns non-zero when no players found — hide media widget
            if (exitCode !== 0) root.mediaActive = false;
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
        running: false
        stdout: SplitParser {
            onRead: message => {
                let s = message.trim();
                root.playbackStatus = s;
                root.mediaActive = (s === "Playing" || s === "Paused");
                if (root.mediaActive) metadataProcess.running = true;
            }
        }
        onExited: function(exitCode, exitStatus) {
            // playerctl --follow exits when last player disappears — retry after delay
            if (root.playerctlAvailable) retryTimer.start();
            root.mediaActive = false;
        }
    }

    Process {
        id: metadataFollowProcess
        command: ["playerctl", "metadata", "--follow", "--format", "{{artist}}|||{{title}}"]
        running: false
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

    // Retry follow processes after they exit (player closed, will reattach when new player starts)
    Timer {
        id: retryTimer; interval: 5000; repeat: false
        onTriggered: {
            if (root.playerctlAvailable) {
                followProcess.running = true;
                metadataFollowProcess.running = true;
            }
        }
    }

    Row {
        id: layout
        anchors.centerIn: parent
        spacing: 6

        Text {
            font.family: Theme.fontFamily; font.pixelSize: Theme.fontSizeIcon
            color: Theme.accent
            text: root.playbackStatus === "Playing" ? "󰏤" : "󰐊"
            anchors.verticalCenter: parent.verticalCenter
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: toggleProcess.running = true }
        }

        Text {
            font.family: Theme.fontFamily; font.pixelSize: Theme.fontSizeSmall
            color: Theme.fgAlpha(0.7); text: "󰒮"
            anchors.verticalCenter: parent.verticalCenter
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: prevProcess.running = true }
        }

        Text {
            font.family: Theme.fontFamily; font.pixelSize: Theme.fontSizeSmall
            color: Theme.fgAlpha(0.7); text: "󰒭"
            anchors.verticalCenter: parent.verticalCenter
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: nextProcess.running = true }
        }

        Text {
            font.family: Theme.fontFamily; font.pixelSize: Theme.fontSizeSmall
            font.weight: Font.DemiBold; color: Theme.fg
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, 200); elide: Text.ElideRight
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
