import QtQuick
import "../../globals"

// Spotify tab: playlists -> playlist tracks, or search results.
// Keyboard: activeListView() / activateCurrent() are driven by MusicMenu.
Item {
    id: root
    clip: true

    // Data from parent
    property var playlistModel
    property var trackModel
    property var searchModel                     // rows with kind: track | artist | album | playlist
    property var filterModel                     // open playlist, filtered
    property string filterQuery: ""
    property bool filtering: false
    property string searchQuery: ""
    property string playlistView: "list"         // "list" | "tracks"
    property string selectedName: ""
    property int trackTotal: 0
    property bool loadingPlaylists: false
    property bool loadingTracks: false
    property bool searching: false
    property bool hasMore: false
    property string error: ""
    property bool selectionVisible: false

    signal playTrack(string uri)                     // single track (search)
    signal playContextUri(string uri)                // album / artist from search
    signal playInPlaylist(string uri, int position)  // track inside the open playlist
    signal queueTrack(string uri)
    signal openPlaylist(string uri, string name, int total)
    signal backToList()
    signal loadMore()
    signal playAll(bool shuffle)

    readonly property bool inSearch: playlistView === "list" && searchQuery.length >= 2
    readonly property bool inFilter: playlistView === "tracks" && filterQuery.length > 0

    function activeListView() {
        if (inSearch) return searchList;
        if (inFilter) return filterList;
        return playlistView === "tracks" ? trackList : playlistList;
    }

    function activateResult(row, queue) {
        if (row.kind === "track") { if (queue) queueTrack(row.uri); else playTrack(row.uri); }
        else if (queue) return;                       // Spotify queues tracks only
        else if (row.kind === "playlist") openPlaylist(row.uri, row.name, row.total || 0);
        else playContextUri(row.uri);                 // album / artist: play it
    }

    function activateCurrent(queue) {
        let lv = activeListView();
        if (lv.currentIndex < 0 || lv.currentIndex >= lv.count) return;
        let row = lv.model.get(lv.currentIndex);
        if (lv === playlistList) { if (!queue) openPlaylist(row.uri, row.name, row.total); return; }
        if (lv === searchList) { activateResult(row, queue); return; }
        if (queue) queueTrack(row.uri);
        else playInPlaylist(row.uri, row.position);
    }

    function scrollToNowPlaying() {
        for (let i = 0; i < trackModel.count; i++) {
            if (trackModel.get(i).uri === SystemState.mediaUri) {
                trackList.currentIndex = i;
                trackList.positionViewAtIndex(i, ListView.Center);
                return;
            }
        }
    }

    // --- Header: status, or playlist title + actions ---
    Item {
        id: header
        anchors.top: parent.top
        width: parent.width
        height: root.playlistView === "tracks" && !root.inSearch ? 40 : (statusLine.text !== "" ? 26 : 0)
        visible: height > 0

        Row {
            anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
            spacing: 8
            visible: root.playlistView === "tracks" && !root.inSearch

            Rectangle {
                width: 28; height: 28; radius: 14
                anchors.verticalCenter: parent.verticalCenter
                color: backMa.containsMouse ? Theme.fgAlpha(Config.alphaHover) : "transparent"
                Text { anchors.centerIn: parent; text: "󰅁"; color: Theme.fgAlpha(Config.alphaSecondary); font.family: Theme.fontFamily; font.pixelSize: Config.menuIconSize }
                // Signal, not assignment: writing playlistView here would break
                // the binding MusicMenu owns.
                MouseArea { id: backMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.backToList() }
            }
            Column {
                anchors.verticalCenter: parent.verticalCenter
                Text {
                    text: root.selectedName; color: Theme.fg
                    font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize; font.weight: Font.DemiBold
                    width: Math.min(implicitWidth, root.width - 270); elide: Text.ElideRight
                }
                Text {
                    text: {
                        if (root.inFilter) return root.filtering ? "Filtering…"
                            : (root.filterModel.count === 0 ? "No matches" : "");
                        return root.loadingTracks && root.trackModel.count === 0 ? "Loading…" : root.trackTotal + " tracks";
                    }
                    visible: text !== ""
                    color: Theme.fgAlpha(Config.alphaMeta); font.family: Theme.fontFamily; font.pixelSize: Config.textMeta
                }
            }
        }

        // Status only: loading, searching, nothing found, errors (no counts)
        Text {
            id: statusLine
            anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
            visible: root.playlistView === "list" || root.inSearch
            text: {
                if (root.error) return root.error;
                if (root.inSearch) return root.searching ? "Searching…"
                    : (root.searchModel.count === 0 ? "No results" : "");
                if (root.loadingPlaylists && root.playlistModel.count === 0) return "Loading playlists…";
                return "";
            }
            color: root.error ? Theme.red : Theme.fgAlpha(Config.alphaMuted)
            font.family: Theme.fontFamily; font.pixelSize: Config.textMeta
            width: root.width; elide: Text.ElideRight
        }

        Row {
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            spacing: 6
            visible: root.playlistView === "tracks" && !root.inSearch

            Repeater {
                model: [
                    { icon: "󰐎", label: "Now", act: "now" },
                    { icon: "󰒝", label: "Shuffle", act: "shuffle" },
                    { icon: "󰐊", label: "Play", act: "play" }
                ]
                Rectangle {
                    required property var modelData
                    visible: modelData.act !== "now" || SystemState.mediaUri !== ""
                    width: chipRow.implicitWidth + 16; height: 26; radius: 13
                    color: modelData.act === "play" ? (chipMa.containsMouse ? Theme.accent : Theme.accentAlpha(0.85))
                         : (chipMa.containsMouse ? Theme.fgAlpha(Config.alphaTrack) : Theme.fgAlpha(Config.alphaHover))
                    Row {
                        id: chipRow; anchors.centerIn: parent; spacing: 4
                        Text { text: modelData.icon; color: modelData.act === "play" ? Theme.bg : Theme.fg; font.family: Theme.fontFamily; font.pixelSize: 13; anchors.verticalCenter: parent.verticalCenter }
                        Text { text: modelData.label; color: modelData.act === "play" ? Theme.bg : Theme.fg; font.family: Theme.fontFamily; font.pixelSize: Config.textMeta; font.weight: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter }
                    }
                    MouseArea {
                        id: chipMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (modelData.act === "now") root.scrollToNowPlaying();
                            else root.playAll(modelData.act === "shuffle");
                        }
                    }
                    Behavior on color { enabled: !SystemState.themeSwitching; ColorAnimation { duration: Config.animFast } }
                }
            }
        }
    }

    Item {
        id: listArea
        anchors.top: header.bottom; anchors.topMargin: header.visible ? Config.gapItem : 0
        anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom

        // --- Playlists ---
        ListView {
            id: playlistList
            anchors.fill: parent
            visible: root.playlistView === "list" && !root.inSearch
            model: root.playlistModel
            spacing: 2; clip: true; interactive: false
            boundsBehavior: Flickable.StopAtBounds

            delegate: Item {
                id: plDel
                required property int index
                required property string name
                required property string uri
                required property string owner
                required property int total
                required property string image
                width: ListView.view.width; height: 52
                property bool liked: uri === "spotify:liked"
                property bool selected: root.selectionVisible && ListView.isCurrentItem

                Rectangle {
                    anchors.fill: parent; radius: Config.radiusControl
                    color: plDel.selected ? Theme.fgAlpha(Config.alphaTrack)
                         : plMa.containsMouse ? Theme.fgAlpha(Config.alphaHover) : "transparent"
                    border.color: plDel.selected ? Theme.accentAlpha(0.5) : "transparent"; border.width: 1
                    Behavior on color { enabled: !SystemState.themeSwitching; ColorAnimation { duration: Config.animFast } }
                }

                Rectangle {
                    id: plCover
                    anchors.left: parent.left; anchors.leftMargin: 6
                    anchors.verticalCenter: parent.verticalCenter
                    width: 40; height: 40; radius: Config.radiusCard; clip: true
                    gradient: plDel.liked ? likedGrad : null
                    color: Theme.fgAlpha(Config.alphaTrack)
                    Gradient {
                        id: likedGrad
                        GradientStop { position: 0.0; color: Theme.accent }
                        GradientStop { position: 1.0; color: Theme.accentAlpha(0.35) }
                    }
                    Image {
                        id: plImg; anchors.fill: parent
                        source: plDel.image
                        sourceSize.width: 80; sourceSize.height: 80
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true; cache: true; smooth: true
                        visible: status === Image.Ready
                    }
                    Text {
                        anchors.centerIn: parent; visible: !plImg.visible
                        text: plDel.liked ? "󰋑" : "󰲸"
                        color: plDel.liked ? Theme.bg : Theme.fgAlpha(Config.alphaSecondary)
                        font.family: Theme.fontFamily; font.pixelSize: 18
                    }
                }

                Column {
                    anchors.left: plCover.right; anchors.leftMargin: 12
                    anchors.right: parent.right; anchors.rightMargin: 10
                    anchors.verticalCenter: parent.verticalCenter; spacing: 2
                    Text {
                        width: parent.width; elide: Text.ElideRight
                        text: plDel.name
                        color: plMa.containsMouse || plDel.selected ? Theme.accent : Theme.fg
                        font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                    }
                    Text {
                        width: parent.width; elide: Text.ElideRight
                        text: (plDel.owner ? "by " + plDel.owner + "  ·  " : "") + plDel.total + " tracks"
                        color: Theme.fgAlpha(Config.alphaMeta)
                        font.family: Theme.fontFamily; font.pixelSize: Config.textMeta
                    }
                }

                MouseArea {
                    id: plMa; anchors.fill: parent; hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: { plDel.ListView.view.currentIndex = plDel.index; root.openPlaylist(plDel.uri, plDel.name, plDel.total); }
                }
            }
        }

        // --- Playlist tracks ---
        ListView {
            id: trackList
            anchors.fill: parent
            visible: root.playlistView === "tracks" && !root.inFilter
            model: root.trackModel
            spacing: 1; clip: true; reuseItems: true; interactive: false
            boundsBehavior: Flickable.StopAtBounds

            onContentYChanged: {
                if (root.hasMore && !root.loadingTracks && contentHeight > height
                        && contentHeight - (contentY + height) < 200)
                    root.loadMore();
            }

            delegate: TrackDelegate {
                required property int index
                required property var model
                width: ListView.view.width
                trackName: model.name; trackArtist: model.artist
                trackUri: model.uri; image: model.image
                meta: model.duration > 0 ? SystemState.formatTime(model.duration) : ""
                selected: root.selectionVisible && ListView.isCurrentItem
                onPlayTrack: { ListView.view.currentIndex = index; root.playInPlaylist(model.uri, model.position) }
                onQueueTrack: root.queueTrack(model.uri)
            }

            footer: Item {
                width: ListView.view ? ListView.view.width : 0
                height: root.loadingTracks && root.trackModel.count > 0 ? 32 : 0
                Text {
                    anchors.centerIn: parent; visible: parent.height > 0
                    text: "Loading more…"; color: Theme.fgAlpha(Config.alphaMuted)
                    font.family: Theme.fontFamily; font.pixelSize: Config.textMeta
                }
            }
        }

        // --- Open playlist, filtered ---
        ListView {
            id: filterList
            anchors.fill: parent
            visible: root.inFilter
            model: root.filterModel
            spacing: 1; clip: true; reuseItems: true; interactive: false
            boundsBehavior: Flickable.StopAtBounds

            delegate: TrackDelegate {
                required property int index
                required property var model
                width: ListView.view.width
                trackName: model.name; trackArtist: model.artist
                trackUri: model.uri; image: model.image
                meta: model.duration > 0 ? SystemState.formatTime(model.duration) : ""
                selected: root.selectionVisible && ListView.isCurrentItem
                onPlayTrack: { ListView.view.currentIndex = index; root.playInPlaylist(model.uri, model.position) }
                onQueueTrack: root.queueTrack(model.uri)
            }
        }

        // --- Search results: songs, artists, albums, playlists ---
        ListView {
            id: searchList
            anchors.fill: parent
            visible: root.inSearch
            model: root.searchModel
            spacing: 1; clip: true; interactive: false
            boundsBehavior: Flickable.StopAtBounds

            section.property: "kind"
            section.delegate: Item {
                required property string section
                width: ListView.view.width; height: 30
                Text {
                    anchors.left: parent.left; anchors.leftMargin: 6; anchors.bottom: parent.bottom; anchors.bottomMargin: 4
                    text: ({ track: "Songs", artist: "Artists", album: "Albums", playlist: "Playlists" })[parent.section] || ""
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

                TrackDelegate {
                    anchors.fill: parent
                    visible: res.model.kind === "track"
                    trackName: res.model.name; trackArtist: res.model.artist
                    trackUri: res.model.uri; image: res.model.image
                    meta: res.model.duration > 0 ? SystemState.formatTime(res.model.duration) : ""
                    selected: res.selected
                    onPlayTrack: { res.ListView.view.currentIndex = res.index; root.playTrack(res.model.uri) }
                    onQueueTrack: root.queueTrack(res.model.uri)
                }

                // Artist / album / playlist row
                Item {
                    anchors.fill: parent
                    visible: res.model.kind !== "track"
                    Rectangle {
                        anchors.fill: parent; radius: Config.radiusControl
                        color: res.selected ? Theme.fgAlpha(Config.alphaTrack)
                             : rMa.containsMouse ? Theme.fgAlpha(Config.alphaHover) : "transparent"
                        border.color: res.selected ? Theme.accentAlpha(0.5) : "transparent"; border.width: 1
                        Behavior on color { enabled: !SystemState.themeSwitching; ColorAnimation { duration: Config.animFast } }
                    }
                    Rectangle {
                        id: rCover
                        anchors.left: parent.left; anchors.leftMargin: 6
                        anchors.verticalCenter: parent.verticalCenter
                        width: 34; height: 34; clip: true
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
                        anchors.right: rAct.left; anchors.rightMargin: 6
                        anchors.verticalCenter: parent.verticalCenter; spacing: 2
                        Text {
                            width: parent.width; elide: Text.ElideRight
                            text: res.model.name
                            color: rMa.containsMouse || res.selected ? Theme.accent : Theme.fg
                            font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                        }
                        Text {
                            width: parent.width; elide: Text.ElideRight
                            text: res.model.subtitle
                            color: Theme.fgAlpha(Config.alphaMeta)
                            font.family: Theme.fontFamily; font.pixelSize: Config.textSmall
                        }
                    }
                    Text {
                        id: rAct
                        anchors.right: parent.right; anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        text: res.model.kind === "playlist" ? "󰅂" : "󰐊"
                        visible: rMa.containsMouse || res.selected
                        color: Theme.accent; font.family: Theme.fontFamily; font.pixelSize: 15
                    }
                    MouseArea {
                        id: rMa; anchors.fill: parent; hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: { res.ListView.view.currentIndex = res.index; root.activateResult(res.model, false) }
                    }
                }
            }
        }
    }
}
