import QtQuick
import Quickshell
import "../../globals"

// Bar mini player: prev / play / next. "Artist — Title" slides out on hover
// and for a few seconds on every track change. Scroll = music volume,
// click the title = music panel, right-click = music panel.
Item {
    id: root
    width: SystemState.mediaActive ? layout.implicitWidth + 16 : 0
    height: parent.height
    visible: SystemState.mediaActive
    clip: true

    property bool isHovered: hoverMa.containsMouse
    property bool reveal: false             // track just changed
    readonly property bool showTitle: (isHovered || reveal) && SystemState.mediaTitle !== ""
                                      && !SystemState.mediaLoading

    Connections {
        target: SystemState
        function onMediaTitleChanged() {
            if (SystemState.mediaTitle !== "" && !SystemState.mediaLoading) { root.reveal = true; revealTimer.restart(); }
        }
        function onMediaLoadingChanged() {
            if (!SystemState.mediaLoading && SystemState.mediaTitle !== "") { root.reveal = true; revealTimer.restart(); }
        }
    }
    Timer { id: revealTimer; interval: 5000; onTriggered: root.reveal = false }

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
                onClicked: Music.prev()
            }
        }

        // Play / Pause
        Item {
            width: 26; height: root.height
            Text {
                anchors.centerIn: parent
                font.family: Theme.fontFamily; font.pixelSize: 20
                color: playMa.containsMouse || SystemState.mediaLoading ? Theme.accent : Theme.fg
                text: SystemState.mediaState === "playing" ? "󰏤" : "󰐊"
                // Loading: pulse until audio really runs
                SequentialAnimation on opacity {
                    running: SystemState.mediaLoading; loops: Animation.Infinite
                    onRunningChanged: if (!running) parent.opacity = 1
                    NumberAnimation { from: 1.0; to: 0.3; duration: 500; easing.type: Easing.InOutQuad }
                    NumberAnimation { from: 0.3; to: 1.0; duration: 500; easing.type: Easing.InOutQuad }
                }
                Behavior on color { enabled: !SystemState.themeSwitching; ColorAnimation { duration: Config.animFast } }
            }
            MouseArea {
                id: playMa; anchors.fill: parent
                hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                onClicked: Music.toggle()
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
                onClicked: Music.next()
            }
        }

        // Track info — expands on hover
        Item {
            id: trackInfoContainer
            width: root.showTitle ? trackInfoText.width + 8 : 0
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
                opacity: root.showTitle ? 1.0 : 0.0
                text: {
                    if (SystemState.mediaArtist && SystemState.mediaTitle)
                        return SystemState.mediaArtist + " — " + SystemState.mediaTitle;
                    return SystemState.mediaTitle || "";
                }
                Behavior on opacity { NumberAnimation { duration: Config.animNormal } }
            }
            MouseArea {
                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                onClicked: ShellBus.call("toggleMusic", "")
            }
        }
    }

    // Hover detection for track info expansion; wheel = music volume
    MouseArea {
        id: hoverMa
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.NoButton
        onWheel: function(wheel) {
            let step = wheel.angleDelta.y > 0 ? 5 : -5;
            Music.setVolume(Math.max(0, Math.min(100, Music.volume + step)));
        }
    }

    // Right-click opens music menu
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.RightButton
        onClicked: ShellBus.call("toggleMusic", "")
    }

    Behavior on width { NumberAnimation { duration: Config.animNormal; easing.type: Easing.OutQuint } }
}
