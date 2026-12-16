import QtQuick
import Quickshell.Widgets
import "../../globals"
import "../controls"

// Mixed list of songs, artists, albums/singles/EPs and playlists: Spotify
// search results (one ranked list) and the artist and album pages.
// Rows: { kind, name, uri, tag, subtitle, image, artist, duration, total,
//         position, section? }.
// Clicking a song plays it; clicking anything else opens it. Hovering an
// artist / album / playlist row shows a play button that plays it directly.
ListView {
    SmoothScroll { flickable: root }
    id: root

    property bool selectionVisible: false
    property bool sectioned: false             // group by the "section" role
    property bool showTags: true               // type tag on non-song rows
    property bool numbered: false              // album page: track numbers

    signal playRow(int index)                  // song: play; other: play it directly
    signal openRow(int index)                  // artist / album / playlist page
    signal queueRow(int index)

    function activateCurrent(queue) {
        if (currentIndex < 0 || currentIndex >= count) return;
        let row = model.get(currentIndex);
        if (queue) { if (row.kind === "track") queueRow(currentIndex); }
        else if (row.kind === "track") playRow(currentIndex);
        else openRow(currentIndex);
    }

    spacing: 1; clip: true; interactive: false
    boundsBehavior: Flickable.StopAtBounds

    section.property: sectioned ? "section" : ""
    section.delegate: Item {
        required property string section
        width: ListView.view.width; height: 32
        Text {
            anchors.left: parent.left; anchors.leftMargin: 6
            anchors.bottom: parent.bottom; anchors.bottomMargin: 5
            text: parent.section
            color: Theme.fgAlpha(Config.alphaMeta)
            font.family: Theme.fontFamily; font.pixelSize: Config.textMeta; font.weight: Font.DemiBold
        }
    }

    delegate: Item {
        id: res
        required property int index
        required property var model
        width: ListView.view.width
        height: 46
        property bool selected: root.selectionVisible && ListView.isCurrentItem
        property bool isTrack: model.kind === "track"

        TrackDelegate {
            anchors.fill: parent
            visible: res.isTrack
            trackName: (root.numbered ? (res.model.position + 1) + ".  " : "") + res.model.name
            trackArtist: res.model.artist; trackUri: res.model.uri; image: res.model.image || ""
            meta: res.model.duration > 0 ? SystemState.formatTime(res.model.duration) : ""
            selected: res.selected
            onPlayTrack: { res.ListView.view.currentIndex = res.index; root.playRow(res.index) }
            onQueueTrack: root.queueRow(res.index)
        }

        // Artist / album / playlist
        Item {
            anchors.fill: parent
            visible: !res.isTrack
            Rectangle {
                anchors.fill: parent; radius: Config.radiusControl
                color: res.selected ? Theme.fgAlpha(Config.alphaTrack)
                     : (rMa.containsMouse || playMa.containsMouse) ? Theme.fgAlpha(Config.alphaHover) : "transparent"
                border.color: res.selected ? Theme.accentAlpha(0.5) : "transparent"; border.width: 1
                Behavior on color { enabled: !SystemState.themeSwitching; ColorAnimation { duration: Config.animFast } }
            }
            ClippingRectangle {
                id: rCover
                anchors.left: parent.left; anchors.leftMargin: 6
                anchors.verticalCenter: parent.verticalCenter
                width: 34; height: 34
                radius: res.model.kind === "artist" ? 17 : Config.radiusCard
                color: Theme.fgAlpha(Config.alphaTrack)
                Image {
                    id: rImg; anchors.fill: parent
                    source: res.model.image || ""
                    sourceSize.width: 68; sourceSize.height: 68
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true; cache: true; smooth: true
                    visible: status === Image.Ready
                }
                Text {
                    anchors.centerIn: parent; visible: !rImg.visible
                    text: res.model.kind === "artist" ? "󰠃" : res.model.kind === "album" ? "󰀥" : "󰲸"
                    color: Theme.fgAlpha(Config.alphaMuted)
                    font.family: Theme.fontFamily; font.pixelSize: 15
                }
            }
            Column {
                anchors.left: rCover.right; anchors.leftMargin: 10
                anchors.right: playBtn.left; anchors.rightMargin: 6
                anchors.verticalCenter: parent.verticalCenter; spacing: 2
                Text {
                    width: parent.width; elide: Text.ElideRight
                    text: res.model.name
                    color: rMa.containsMouse || res.selected ? Theme.accent : Theme.fg
                    font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                }
                Row {
                    width: parent.width; spacing: 6
                    Rectangle {
                        visible: root.showTags && (res.model.tag || "") !== ""
                        width: tagText.implicitWidth + 10; height: 15; radius: Config.radiusSmall
                        anchors.verticalCenter: parent.verticalCenter
                        color: Theme.fgAlpha(Config.alphaHover)
                        border.color: Theme.fgAlpha(Config.alphaBorder); border.width: 1
                        Text {
                            id: tagText; anchors.centerIn: parent
                            text: res.model.tag || ""
                            color: Theme.fgAlpha(Config.alphaSecondary)
                            font.family: Theme.fontFamily; font.pixelSize: Config.textBadge
                        }
                    }
                    Text {
                        width: parent.width - (tagText.parent.visible ? tagText.parent.width + 6 : 0)
                        elide: Text.ElideRight
                        text: res.model.subtitle || ""
                        color: Theme.fgAlpha(Config.alphaMeta)
                        font.family: Theme.fontFamily; font.pixelSize: Config.textSmall
                    }
                }
            }
            MouseArea {
                id: rMa; anchors.fill: parent; hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: { res.ListView.view.currentIndex = res.index; root.openRow(res.index) }
            }
            // Play directly
            Rectangle {
                id: playBtn
                anchors.right: parent.right; anchors.rightMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                width: 28; height: 28; radius: 14; z: 2
                visible: rMa.containsMouse || playMa.containsMouse || res.selected
                color: playMa.containsMouse ? Theme.accent : Theme.accentAlpha(Config.alphaActiveButton)
                Text {
                    anchors.centerIn: parent; text: "󰐊"
                    color: playMa.containsMouse ? Theme.bg : Theme.accent
                    font.family: Theme.fontFamily; font.pixelSize: 14
                }
                MouseArea {
                    id: playMa; anchors.fill: parent; hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.playRow(res.index)
                }
                Tooltip { text: "Play"; shown: playMa.containsMouse; side: "left" }
            }
        }
    }
}
