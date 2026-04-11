import QtQuick
import "../../globals"

// Reusable track row delegate for music lists
// Usage: TrackDelegate { trackName: model.name; trackArtist: model.artist; ... }
Item {
    id: root
    height: 40

    property string trackName: ""
    property string trackArtist: ""
    property string trackUri: ""
    property int trackDuration: 0
    property string badge: ""          // "YT" for YouTube tracks
    property color badgeColor: Theme.red
    property bool isCurrent: trackUri === SystemState.mediaUri && trackUri !== ""
    property bool isHovered: mainMa.containsMouse || addMa.containsMouse

    signal playTrack()
    signal queueTrack()

    function formatTime(seconds) {
        if (seconds < 0) return "0:00";
        let m = Math.floor(seconds / 60);
        let s = Math.floor(seconds % 60);
        return m + ":" + s.toString().padStart(2, "0");
    }

    Rectangle {
        anchors.fill: parent; radius: 4
        color: root.isCurrent ? Theme.accentAlpha(Config.alphaActiveButton)
            : (root.isHovered ? Theme.fgAlpha(Config.alphaHover) : "transparent")
    }

    // Badge (YouTube)
    Rectangle {
        id: badgeRect
        visible: root.badge !== ""
        anchors.left: parent.left; anchors.leftMargin: 6
        anchors.verticalCenter: parent.verticalCenter
        width: 22; height: 14; radius: 3
        color: root.badgeColor; opacity: 0.8
        Text { anchors.centerIn: parent; text: root.badge; color: "#ffffff"; font.family: Theme.fontFamily; font.pixelSize: 8; font.weight: Font.Bold }
    }

    Column {
        anchors.left: root.badge !== "" ? badgeRect.right : parent.left
        anchors.leftMargin: 6
        anchors.right: addBtn.left; anchors.rightMargin: 4
        anchors.verticalCenter: parent.verticalCenter; spacing: 1

        Text {
            width: parent.width; elide: Text.ElideRight
            text: root.trackName
            color: root.isCurrent ? Theme.accent : Theme.fg
            font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
            font.weight: root.isCurrent ? Font.DemiBold : Font.Normal
        }
        Text {
            width: parent.width; elide: Text.ElideRight
            visible: root.trackArtist !== ""
            text: root.trackArtist
            color: Theme.fgAlpha(Config.alphaMeta)
            font.family: Theme.fontFamily; font.pixelSize: 11
        }
    }

    Text {
        id: durText
        anchors.right: parent.right; anchors.rightMargin: 6
        anchors.verticalCenter: parent.verticalCenter
        text: root.trackDuration > 0 ? root.formatTime(root.trackDuration) : ""
        color: Theme.fgAlpha(Config.alphaMeta)
        font.family: Theme.fontFamily; font.pixelSize: 11
    }

    // Main click — play
    MouseArea {
        id: mainMa; anchors.fill: parent; hoverEnabled: true
        cursorShape: Qt.PointingHandCursor; z: 1
        onClicked: root.playTrack()
    }

    // Add to queue button
    Item {
        id: addBtn
        anchors.right: durText.left; anchors.rightMargin: 2
        anchors.verticalCenter: parent.verticalCenter
        width: 26; height: 26; visible: root.isHovered; z: 10

        Text {
            anchors.centerIn: parent; text: "󰐕"
            color: addMa.containsMouse ? Theme.accent : Theme.fgAlpha(Config.alphaSecondary)
            font.family: Theme.fontFamily; font.pixelSize: 14
            Behavior on color { ColorAnimation { duration: 100 } }
        }
        MouseArea {
            id: addMa; anchors.fill: parent; hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.queueTrack()
        }
    }
}
