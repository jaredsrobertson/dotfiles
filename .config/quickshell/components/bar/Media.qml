import QtQuick
import Quickshell
import Quickshell.Io
import "../../globals"

Item {
    id: root
    width: SystemState.mediaActive ? layout.implicitWidth + 16 : 0
    height: parent.height
    visible: SystemState.mediaActive
    clip: true

    property bool isHovered: hoverMa.containsMouse

    Row {
        id: layout
        anchors.verticalCenter: parent.verticalCenter
        anchors.left: parent.left
        anchors.leftMargin: 8
        spacing: 2

        // Previous
        Item {
            width: 22; height: root.height
            Text {
                anchors.centerIn: parent
                font.family: Theme.fontFamily; font.pixelSize: 16
                color: prevMa.containsMouse ? Theme.accent : Theme.fgAlpha(Config.alphaBarIcon)
                text: "󰒮"
                Behavior on color { enabled: !SystemState.themeSwitching; ColorAnimation { duration: Config.animFast } }
            }
            MouseArea {
                id: prevMa; anchors.fill: parent
                hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                onClicked: prevProcess.running = true
            }
        }

        // Play / Pause
        Item {
            width: 26; height: root.height
            Text {
                anchors.centerIn: parent
                font.family: Theme.fontFamily; font.pixelSize: 20
                color: playMa.containsMouse ? Theme.accent : Theme.fg
                text: SystemState.mediaState === "playing" ? "󰏤" : "󰐊"
                Behavior on color { enabled: !SystemState.themeSwitching; ColorAnimation { duration: Config.animFast } }
            }
            MouseArea {
                id: playMa; anchors.fill: parent
                hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                onClicked: toggleProcess.running = true
            }
        }

        // Next
        Item {
            width: 22; height: root.height
            Text {
                anchors.centerIn: parent
                font.family: Theme.fontFamily; font.pixelSize: 16
                color: nextMa.containsMouse ? Theme.accent : Theme.fgAlpha(Config.alphaBarIcon)
                text: "󰒭"
                Behavior on color { enabled: !SystemState.themeSwitching; ColorAnimation { duration: Config.animFast } }
            }
            MouseArea {
                id: nextMa; anchors.fill: parent
                hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                onClicked: nextProcess.running = true
            }
        }

        // Track info — expands on hover
        Item {
            id: trackInfoContainer
            width: root.isHovered && SystemState.mediaTitle !== "" ? trackInfoText.implicitWidth + 8 : 0
            height: parent.height
            clip: true
            anchors.verticalCenter: parent.verticalCenter

            Behavior on width { NumberAnimation { duration: Config.animNormal; easing.type: Easing.OutQuint } }

            Text {
                id: trackInfoText
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left; anchors.leftMargin: 6
                font.family: Theme.fontFamily; font.pixelSize: 13
                font.weight: Font.DemiBold; color: Theme.fg
                width: Math.min(implicitWidth, 220)
                elide: Text.ElideRight
                opacity: root.isHovered ? 1.0 : 0.0
                text: {
                    if (SystemState.mediaArtist && SystemState.mediaTitle)
                        return SystemState.mediaArtist + " — " + SystemState.mediaTitle;
                    return SystemState.mediaTitle || "";
                }
                Behavior on opacity { NumberAnimation { duration: Config.animNormal } }
            }
        }
    }

    // Hover detection for track info expansion
    MouseArea {
        id: hoverMa
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.NoButton
    }

    // Right-click opens music menu
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.RightButton
        onClicked: ShellBus.call("toggleMusic", "")
    }

    Behavior on width { NumberAnimation { duration: Config.animNormal; easing.type: Easing.OutQuint } }

    // Direct mpc — instant response, no Python in the path
    Process { id: toggleProcess; command: ["python3", Config.scriptsDir + "/mopidy-helper.py", "toggle"]; onExited: ShellBus.call("refreshMedia", "") }
    Process { id: nextProcess; command: ["python3", Config.scriptsDir + "/mopidy-helper.py", "next"]; onExited: ShellBus.call("refreshMedia", "") }
    Process { id: prevProcess; command: ["python3", Config.scriptsDir + "/mopidy-helper.py", "prev"]; onExited: ShellBus.call("refreshMedia", "") }
}
