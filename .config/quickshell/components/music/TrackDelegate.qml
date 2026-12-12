import QtQuick
import "../../globals"

// Track row for every music list: cover, title, artist, meta, queue button.
//   TrackDelegate { trackName: model.name; trackUri: model.uri; image: model.image ... }
Item {
    id: root
    height: 46

    property string trackName: ""
    property string trackArtist: ""
    property string trackUri: ""
    property string image: ""
    property string meta: ""              // right-hand text (duration, "2h ago")
    property bool youtube: trackUri.startsWith("yt:")
    property bool selected: false         // keyboard selection
    property bool canQueue: true
    property bool isCurrent: trackUri !== "" && trackUri === SystemState.mediaUri
    property bool isHovered: mainMa.containsMouse || addMa.containsMouse

    signal playTrack()
    signal queueTrack()

    Rectangle {
        anchors.fill: parent; radius: Config.radiusControl
        color: root.isCurrent ? Theme.accentAlpha(Config.alphaActiveButton)
             : root.selected ? Theme.fgAlpha(Config.alphaTrack)
             : root.isHovered ? Theme.fgAlpha(Config.alphaHover) : "transparent"
        border.color: root.selected ? Theme.accentAlpha(0.5) : "transparent"
        border.width: 1
        Behavior on color { enabled: !SystemState.themeSwitching; ColorAnimation { duration: Config.animFast } }
    }

    // --- Cover ---
    Rectangle {
        id: cover
        anchors.left: parent.left; anchors.leftMargin: 6
        anchors.verticalCenter: parent.verticalCenter
        width: 34; height: 34; radius: Config.radiusCard; clip: true
        color: Theme.fgAlpha(Config.alphaTrack)

        Image {
            id: coverImg
            anchors.fill: parent
            source: root.image
            sourceSize.width: 68; sourceSize.height: 68
            fillMode: Image.PreserveAspectCrop
            asynchronous: true; cache: true; smooth: true
            visible: status === Image.Ready
        }
        Text {
            anchors.centerIn: parent; visible: !coverImg.visible
            text: root.youtube ? "󰗃" : "󰎈"
            color: root.youtube ? Theme.red : Theme.fgAlpha(Config.alphaMuted)
            font.family: Theme.fontFamily; font.pixelSize: 15
        }
        // Playing marker over the cover
        Rectangle {
            anchors.fill: parent; visible: root.isCurrent
            color: Theme.bgAlpha(0.55)
            Text {
                anchors.centerIn: parent
                text: SystemState.mediaState === "playing" ? "󰐊" : "󰏤"
                color: Theme.accent; font.family: Theme.fontFamily; font.pixelSize: 16
            }
        }
    }

    Column {
        anchors.left: cover.right; anchors.leftMargin: 10
        anchors.right: addBtn.visible ? addBtn.left : metaText.left; anchors.rightMargin: 6
        anchors.verticalCenter: parent.verticalCenter; spacing: 2

        Text {
            width: parent.width; elide: Text.ElideRight
            text: root.trackName
            color: root.isCurrent ? Theme.accent : Theme.fg
            font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
            font.weight: root.isCurrent ? Font.DemiBold : Font.Normal
        }
        Row {
            width: parent.width; spacing: 5
            visible: root.trackArtist !== "" || root.youtube
            Rectangle {
                visible: root.youtube
                width: 20; height: 13; radius: Config.radiusSmall; color: Theme.red; opacity: 0.85
                anchors.verticalCenter: parent.verticalCenter
                Text { anchors.centerIn: parent; text: "YT"; color: "#ffffff"; font.family: Theme.fontFamily; font.pixelSize: 8; font.weight: Font.Bold }
            }
            Text {
                width: parent.width - (root.youtube ? 25 : 0); elide: Text.ElideRight
                text: root.trackArtist
                color: Theme.fgAlpha(Config.alphaMeta)
                font.family: Theme.fontFamily; font.pixelSize: Config.textSmall
            }
        }
    }

    Text {
        id: metaText
        anchors.right: parent.right; anchors.rightMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        text: root.meta
        color: Theme.fgAlpha(Config.alphaMeta)
        font.family: Theme.fontFamily; font.pixelSize: Config.textMeta
    }

    MouseArea {
        id: mainMa; anchors.fill: parent; hoverEnabled: true
        cursorShape: Qt.PointingHandCursor; z: 1
        onClicked: root.playTrack()
    }

    // Add to queue (hover or keyboard selection)
    Item {
        id: addBtn
        anchors.right: metaText.left; anchors.rightMargin: 4
        anchors.verticalCenter: parent.verticalCenter
        width: 28; height: 28; z: 10
        visible: root.canQueue && (root.isHovered || root.selected)

        Rectangle {
            anchors.fill: parent; radius: 14
            color: addMa.containsMouse ? Theme.accentAlpha(Config.alphaActiveButton) : "transparent"
        }
        Text {
            anchors.centerIn: parent; text: "󰐕"
            color: addMa.containsMouse ? Theme.accent : Theme.fgAlpha(Config.alphaSecondary)
            font.family: Theme.fontFamily; font.pixelSize: 15
        }
        MouseArea {
            id: addMa; anchors.fill: parent; hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.queueTrack()
        }
    }
}
