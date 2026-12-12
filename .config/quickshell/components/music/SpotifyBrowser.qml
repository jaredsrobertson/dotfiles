import QtQuick
import "../../globals"

Item {
    id: root
    clip: true

    // Data from parent
    property var playlistModel
    property var playlistTrackModel
    property var spotifySearchModel
    property string searchQuery: ""
    property string playlistView: "list"         // "list" | "tracks"
    property string selectedPlaylistUri: ""
    property string selectedPlaylistName: ""
    property int trackTotal: 0
    property bool loadingMore: false
    property bool hasMore: false
    property bool loadingPlaylist: false

    // Signals to parent
    signal playTrack(string uri)
    signal queueTrack(string uri)
    signal openPlaylist(string uri, string name)
    signal backToList()
    signal loadMore()
    signal playFromPlaylist(int index, bool shuffle)
    signal scrollToNowPlaying()


    // --- Playlist tracks sub-header ---
    Item {
        id: subHeader
        anchors.top: parent.top
        width: parent.width
        height: root.playlistView === "tracks" && root.searchQuery.length < 2 ? 30 : 0
        visible: root.playlistView === "tracks" && root.searchQuery.length < 2

        Row {
            anchors.verticalCenter: parent.verticalCenter; spacing: 6

            Text {
                text: "󰅁"; color: Theme.fgAlpha(Config.alphaSecondary)
                font.family: Theme.fontFamily; font.pixelSize: Config.menuIconSize
                anchors.verticalCenter: parent.verticalCenter
                MouseArea {
                    anchors.fill: parent; anchors.margins: -4
                    cursorShape: Qt.PointingHandCursor
                    // Signal, not assignment: writing playlistView here would
                    // destroy the binding MusicMenu sets on it, after which a
                    // playlist click could never switch this view to "tracks".
                    onClicked: root.backToList()
                }
            }

            Text {
                text: root.selectedPlaylistName; color: Theme.accent
                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize; font.weight: Font.DemiBold
                width: root.width - 260; elide: Text.ElideRight
                anchors.verticalCenter: parent.verticalCenter
            }
        }

        Row {
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; spacing: 12

            Text {
                text: "󰐎 Now"; visible: SystemState.mediaUri !== ""
                color: npMa.containsMouse ? Theme.accent : Theme.fgAlpha(Config.alphaMuted)
                font.family: Theme.fontFamily; font.pixelSize: Config.textMeta
                Behavior on color { enabled: !SystemState.themeSwitching; ColorAnimation { duration: Config.animFast } }
                MouseArea { id: npMa; anchors.fill: parent; anchors.margins: -4; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.scrollToNowPlaying() }
            }

            Text {
                text: "󰒝 Shuffle"
                color: shMa.containsMouse ? Theme.accent : Theme.fgAlpha(Config.alphaMuted)
                font.family: Theme.fontFamily; font.pixelSize: Config.textMeta
                Behavior on color { enabled: !SystemState.themeSwitching; ColorAnimation { duration: Config.animFast } }
                MouseArea { id: shMa; anchors.fill: parent; anchors.margins: -4; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { if (!root.loadingPlaylist) root.playFromPlaylist(0, true) } }
            }

            Text {
                text: "󰐊 Play"
                color: plMa.containsMouse ? Theme.accent : Theme.fgAlpha(Config.alphaMuted)
                font.family: Theme.fontFamily; font.pixelSize: Config.textMeta
                Behavior on color { enabled: !SystemState.themeSwitching; ColorAnimation { duration: Config.animFast } }
                MouseArea { id: plMa; anchors.fill: parent; anchors.margins: -4; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { if (!root.loadingPlaylist) root.playFromPlaylist(0, false) } }
            }
        }
    }

    // --- Status texts ---
    Text {
        id: statusText
        anchors.top: subHeader.bottom; anchors.topMargin: 2
        visible: true
        text: {
            if (root.searchQuery.length >= 2) {
                if (root.spotifySearchModel && root.spotifySearchModel.count > 0) return root.spotifySearchModel.count + " results";
                return "No results";
            }
            if (root.playlistView === "tracks") {
                return root.loadingPlaylist ? "Loading " + root.trackTotal + " tracks..." : root.trackTotal + " tracks";
            }
            return root.playlistModel ? root.playlistModel.count + " playlists" : "";
        }
        color: root.loadingPlaylist ? Theme.accent : Theme.fgAlpha(Config.alphaMuted)
        font.family: Theme.fontFamily; font.pixelSize: Config.textMeta
    }

    // --- Content area ---
    Item {
        id: listArea
        anchors.top: statusText.bottom; anchors.topMargin: 4
        anchors.left: parent.left; anchors.right: parent.right
        anchors.bottom: parent.bottom

        // Playlist list
        Column {
            width: parent.width
            visible: root.playlistView === "list" && root.searchQuery.length < 2
            spacing: 0

            Repeater {
                model: root.playlistModel ? root.playlistModel.count : 0

                Rectangle {
                    id: plDel
                    property var plData: root.playlistModel ? root.playlistModel.get(index) : null
                    width: listArea.width; height: 36; radius: Config.radiusControl
                    color: plMaDel.containsMouse ? Theme.fgAlpha(Config.alphaHover) : "transparent"

                    Row {
                        anchors.left: parent.left; anchors.leftMargin: 6
                        anchors.right: parent.right; anchors.rightMargin: 6
                        anchors.verticalCenter: parent.verticalCenter; spacing: 8

                        Text {
                            text: plDel.plData && plDel.plData.uri === "rmpc:liked-songs" ? "󰋑" : "󰲸"
                            color: plDel.plData && plDel.plData.uri === "rmpc:liked-songs" ? Theme.green : Theme.fgAlpha(Config.alphaSecondary)
                            font.family: Theme.fontFamily; font.pixelSize: 14
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        Text {
                            text: plDel.plData ? plDel.plData.name : ""
                            color: plMaDel.containsMouse ? Theme.accent : Theme.fg
                            font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                            width: parent.width - 30; elide: Text.ElideRight
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }

                    MouseArea {
                        id: plMaDel; anchors.fill: parent; hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (!plDel.plData) return;
                            root.openPlaylist(plDel.plData.uri, plDel.plData.name);
                        }
                    }
                }
            }
        }

        // Playlist tracks
        ListView {
            id: trackListView
            anchors.fill: parent
            visible: root.playlistView === "tracks" && root.searchQuery.length < 2
            model: root.playlistTrackModel
            spacing: 1; clip: true; reuseItems: true; interactive: false
            boundsBehavior: Flickable.StopAtBounds

            onContentYChanged: {
                if (root.hasMore && !root.loadingMore && contentHeight > height) {
                    if (contentHeight - (contentY + height) < 120) root.loadMore();
                }
            }

            delegate: TrackDelegate {
                width: ListView.view.width
                trackName: model.name || ""
                trackArtist: model.artist || ""
                trackUri: model.uri || ""
                trackDuration: model.duration || 0
                onPlayTrack: root.playTrack(model.uri)
                onQueueTrack: root.queueTrack(model.uri)
            }

            footer: Item {
                width: ListView.view ? ListView.view.width : 0
                height: root.loadingMore ? 36 : 0; visible: root.loadingMore
                Text { anchors.centerIn: parent; text: "Loading..."; color: Theme.fgAlpha(Config.alphaMuted); font.family: Theme.fontFamily; font.pixelSize: Config.textMeta }
            }
        }

        // Search results
        ListView {
            id: searchListView
            anchors.fill: parent
            visible: root.searchQuery.length >= 2 && root.spotifySearchModel && root.spotifySearchModel.count > 0
            model: root.spotifySearchModel
            spacing: 1; clip: true; reuseItems: true; interactive: false
            boundsBehavior: Flickable.StopAtBounds

            delegate: TrackDelegate {
                width: ListView.view.width
                trackName: model.name || ""
                trackArtist: model.artist || ""
                trackUri: model.uri || ""
                trackDuration: model.duration || 0
                onPlayTrack: root.playTrack(model.uri)
                onQueueTrack: root.queueTrack(model.uri)
            }
        }
    }

    // Expose active list for parent kinetic scroll
    function activeListView() {
        if (root.searchQuery.length >= 2) return searchListView;
        if (root.playlistView === "tracks") return trackListView;
        return null;
    }

    function scrollTrackToUri(uri) {
        if (!root.playlistTrackModel) return;
        for (let i = 0; i < root.playlistTrackModel.count; i++) {
            if (root.playlistTrackModel.get(i).uri === uri) {
                trackListView.positionViewAtIndex(i, ListView.Center);
                return;
            }
        }
    }
}
