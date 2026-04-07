import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../../globals"

PanelWindow {
    id: root

    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

    property string activeTab: "spotify"         // "spotify" | "youtube"
    property string playlistView: "list"          // "list" | "tracks"
    property string selectedPlaylistUri: ""
    property string selectedPlaylistName: ""

    // Per-tab search state
    property string spotifySearch: ""
    property string ytSearch: ""
    property int _spotifySearchGen: 0
    property int _ytSearchGen: 0

    // Playback/loading state
    property bool _seeking: false
    property int _trackTotal: 0
    property int _trackOffset: 0
    property bool _hasMore: false
    property bool _loadingMore: false
    property bool _loadingPlaylist: false

    // Queue state
    property int _queueTotal: 0
    property int _queueCurrent: 0

    onVisibleChanged: {
        if (visible) {
            backdrop.forceActiveFocus();
            if (playlistModel.count === 0) loadPlaylists.running = true;
            loadQueueProcess.running = true;
            if (activeTab === "youtube" && ytHistoryModel.count === 0)
                loadYtHistory.running = true;
        }
    }

    onActiveTabChanged: {
        if (activeTab === "spotify") {
            searchInput.text = spotifySearch;
        } else {
            searchInput.text = ytSearch;
            if (ytHistoryModel.count === 0) loadYtHistory.running = true;
        }
        searchInput.forceActiveFocus();
    }

    Connections {
        target: SystemState
        function onMediaUriChanged() {
            if (root.visible) loadQueueProcess.running = true;
        }
    }

    function formatTime(seconds) {
        if (seconds < 0) return "0:00";
        let m = Math.floor(seconds / 60);
        let s = Math.floor(seconds % 60);
        return m + ":" + s.toString().padStart(2, "0");
    }

    function playFromPlaylist(index, shuffle) {
        root._loadingPlaylist = true;
        loadingTimeout.restart();
        if (shuffle) enableShuffle.running = true;
        playPlaylistProcess.command = ["bash", "-c",
            "python3 ~/.config/scripts/mopidy-helper.py play-playlist '" +
            root.selectedPlaylistUri + "' " + index
        ];
        playPlaylistProcess.running = true;
    }

    function scrollToNowPlaying() {
        if (!SystemState.mediaUri) return;
        for (let i = 0; i < playlistTrackModel.count; i++) {
            if (playlistTrackModel.get(i).uri === SystemState.mediaUri) {
                trackListView.positionViewAtIndex(i, ListView.Center);
                return;
            }
        }
    }

    // =========================================================================
    // Data Models
    // =========================================================================

    ListModel { id: playlistModel }
    ListModel { id: playlistTrackModel }
    ListModel { id: spotifySearchModel }
    ListModel { id: ytSearchModel }
    ListModel { id: ytHistoryModel }
    ListModel { id: queueModel }

    // =========================================================================
    // Data Processes
    // =========================================================================

    Process {
        id: loadPlaylists
        command: ["bash", "-c", "python3 ~/.config/scripts/mopidy-helper.py playlists"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    let data = JSON.parse(text);
                    playlistModel.clear();
                    for (let i = 0; i < data.length; i++)
                        playlistModel.append({ name: data[i].name, uri: data[i].uri });
                } catch (e) {}
            }
        }
    }

    Process {
        id: loadPlaylistTracks
        property string targetUri: ""
        property int targetOffset: 0
        command: ["bash", "-c", "python3 ~/.config/scripts/mopidy-helper.py playlist-tracks '" + targetUri + "' " + targetOffset + " 50"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    let data = JSON.parse(text);
                    let tracks = data.tracks || [];
                    if (loadPlaylistTracks.targetOffset === 0) playlistTrackModel.clear();
                    for (let i = 0; i < tracks.length; i++)
                        playlistTrackModel.append(tracks[i]);
                    root._trackTotal = data.total || 0;
                    root._trackOffset = (data.offset || 0) + tracks.length;
                    root._hasMore = data.has_more || false;
                    root._loadingMore = false;
                } catch (e) { root._loadingMore = false; }
            }
        }
    }

    function loadMoreTracks() {
        if (root._loadingMore || !root._hasMore) return;
        root._loadingMore = true;
        loadPlaylistTracks.targetOffset = root._trackOffset;
        loadPlaylistTracks.running = true;
    }

    // --- Spotify search ---
    Process {
        id: spotifySearchProcess
        property string searchTerms: ""
        property int generation: 0
        command: ["bash", "-c", "python3 ~/.config/scripts/mopidy-helper.py spotify-search '" + searchTerms.replace(/'/g, "'\\''") + "'"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (spotifySearchProcess.generation !== root._spotifySearchGen) return;
                try {
                    let data = JSON.parse(text);
                    spotifySearchModel.clear();
                    for (let i = 0; i < data.length; i++)
                        spotifySearchModel.append(data[i]);
                } catch (e) {}
            }
        }
    }

    Timer {
        id: spotifySearchDebounce; interval: 300; repeat: false
        onTriggered: {
            if (root.spotifySearch.length >= 2) {
                root._spotifySearchGen++;
                spotifySearchProcess.generation = root._spotifySearchGen;
                spotifySearchProcess.searchTerms = root.spotifySearch;
                spotifySearchProcess.running = true;
            }
        }
    }

    // --- YouTube search ---
    Process {
        id: ytSearchProcess
        property string searchTerms: ""
        property int generation: 0
        command: ["bash", "-c", "python3 ~/.config/scripts/mopidy-helper.py yt-search '" + searchTerms.replace(/'/g, "'\\''") + "'"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (ytSearchProcess.generation !== root._ytSearchGen) return;
                try {
                    let data = JSON.parse(text);
                    ytSearchModel.clear();
                    for (let i = 0; i < data.length; i++)
                        ytSearchModel.append(data[i]);
                } catch (e) {}
            }
        }
    }

    Timer {
        id: ytSearchDebounce; interval: 500; repeat: false
        onTriggered: {
            if (root.ytSearch.length >= 2) {
                root._ytSearchGen++;
                ytSearchProcess.generation = root._ytSearchGen;
                ytSearchProcess.searchTerms = root.ytSearch;
                ytSearchProcess.running = true;
            }
        }
    }

    // --- YouTube history ---
    Process {
        id: loadYtHistory
        command: ["python3", "/home/jared/.config/scripts/mopidy-helper.py", "yt-history"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    let data = JSON.parse(text);
                    ytHistoryModel.clear();
                    for (let i = 0; i < data.length; i++)
                        ytHistoryModel.append(data[i]);
                } catch (e) {}
            }
        }
    }

    Process { id: ytHistoryAddProcess }

    // --- Queue ---
    Process {
        id: loadQueueProcess
        command: ["python3", "/home/jared/.config/scripts/mopidy-helper.py", "queue", "50"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    let data = JSON.parse(text);
                    let tracks = data.tracks || [];
                    queueModel.clear();
                    for (let i = 0; i < tracks.length; i++)
                        queueModel.append(tracks[i]);
                    root._queueTotal = data.total || 0;
                    root._queueCurrent = data.current || 0;
                } catch (e) {}
            }
        }
    }

    Process {
        id: queueTrackProcess
        onExited: loadQueueProcess.running = true
    }

    // =========================================================================
    // Transport + playback processes
    // =========================================================================

    Process { id: playTrackProcess }
    Process {
        id: playPlaylistProcess
        onExited: {
            root._loadingPlaylist = false;
            loadingTimeout.stop();
            queueRefreshDelay.start();
        }
    }

    Timer {
        id: loadingTimeout; interval: 3000; repeat: false
        onTriggered: { root._loadingPlaylist = false }
    }

    Timer {
        id: queueRefreshDelay; interval: 1000; repeat: false
        onTriggered: loadQueueProcess.running = true
    }

    Process { id: seekProcess }
    Process { id: shuffleProcess; command: ["mpc", "random"] }
    Process { id: enableShuffle; command: ["mpc", "random", "on"] }
    Process { id: repeatProcess; command: ["mpc", "repeat"] }
    Process { id: closeProcess; command: ["quickshell", "ipc", "call", "shell", "closeMusic"] }
    Process { id: toggleCmd; command: ["python3", "/home/jared/.config/scripts/mopidy-helper.py", "toggle"] }
    Process { id: nextCmd;   command: ["python3", "/home/jared/.config/scripts/mopidy-helper.py", "next"] }
    Process { id: prevCmd;   command: ["python3", "/home/jared/.config/scripts/mopidy-helper.py", "prev"] }
    Process { id: playQueueTrack }

    // =========================================================================
    // Backdrop
    // =========================================================================

    MouseArea {
        id: backdrop; anchors.fill: parent; focus: true
        onClicked: closeProcess.running = true
        Keys.onPressed: function(event) {
            if (event.key === Qt.Key_Escape) { closeProcess.running = true; event.accepted = true }
        }
    }

    // =========================================================================
    // Centered Panel
    // =========================================================================

    Rectangle {
        id: panel
        width: 720
        height: parent.height * 0.75
        anchors.centerIn: parent
        color: Theme.bgAlpha(Config.menuOpacity)
        border.color: Theme.fgAlpha(Config.alphaBorder)
        border.width: 1
        radius: 12
        clip: true

        MouseArea { anchors.fill: parent; onClicked: function(mouse) {} }

        // =====================================================================
        // LEFT PANE — Player controls + Queue (fixed 280px)
        // =====================================================================

        Item {
            id: leftPane
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            width: 280
            clip: true

            Column {
                id: playerControls
                anchors.top: parent.top
                anchors.left: parent.left; anchors.right: parent.right
                anchors.margins: 16
                spacing: 0

                // --- Album Art ---
                Rectangle {
                    width: parent.width; height: width; radius: 10
                    color: Theme.fgAlpha(Config.alphaTrack); clip: true

                    Image {
                        id: albumArt; anchors.fill: parent
                        source: SystemState.mediaArtUrl || ""
                        fillMode: Image.PreserveAspectCrop; smooth: true
                        visible: status === Image.Ready
                    }

                    Text {
                        anchors.centerIn: parent; visible: !albumArt.visible
                        text: "󰎈"; color: Theme.fgAlpha(Config.alphaMuted)
                        font.family: Theme.fontFamily; font.pixelSize: 48
                    }
                }

                Item { width: 1; height: 10 }

                // --- Track Info ---
                Text {
                    width: parent.width
                    text: SystemState.mediaTitle || ""
                    color: Theme.fg; font.family: Theme.fontFamily
                    font.pixelSize: Config.menuHeaderSize; font.weight: Font.DemiBold
                    elide: Text.ElideRight; maximumLineCount: 1
                    visible: text !== ""
                }

                Item { width: 1; height: 2; visible: SystemState.mediaTitle !== "" }

                Text {
                    width: parent.width
                    color: Theme.fgAlpha(Config.alphaSecondary)
                    font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                    elide: Text.ElideRight; maximumLineCount: 1
                    visible: text !== ""
                    text: {
                        let p = [];
                        if (SystemState.mediaArtist) p.push(SystemState.mediaArtist);
                        if (SystemState.mediaAlbum) p.push(SystemState.mediaAlbum);
                        return p.join(" — ");
                    }
                }

                Item { width: 1; height: 10 }

                // --- Seek Bar ---
                Item {
                    width: parent.width; height: 16

                    Text {
                        anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                        text: root.formatTime(SystemState.mediaPosition)
                        color: Theme.fgAlpha(Config.alphaMeta); font.family: Theme.fontFamily; font.pixelSize: 11
                    }

                    Text {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        text: root.formatTime(SystemState.mediaDuration)
                        color: Theme.fgAlpha(Config.alphaMeta); font.family: Theme.fontFamily; font.pixelSize: 11
                    }
                }

                Item {
                    width: parent.width; height: 16

                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width; height: 5; radius: 3
                        color: Theme.fgAlpha(Config.alphaTrack)

                        Rectangle {
                            width: SystemState.mediaDuration > 0
                                ? parent.width * (SystemState.mediaPosition / SystemState.mediaDuration) : 0
                            height: parent.height; radius: 3; color: Theme.accent
                            Behavior on width { enabled: !root._seeking; NumberAnimation { duration: 800; easing.type: Easing.Linear } }
                        }

                        Rectangle {
                            visible: SystemState.mediaDuration > 0
                            x: SystemState.mediaDuration > 0
                                ? (parent.width - width) * (SystemState.mediaPosition / SystemState.mediaDuration) : 0
                            anchors.verticalCenter: parent.verticalCenter
                            width: 12; height: 12; radius: 6
                            color: seekMa.containsMouse || seekMa.pressed ? Theme.accent : Theme.fg
                            Behavior on x { enabled: !root._seeking; NumberAnimation { duration: 800; easing.type: Easing.Linear } }
                            Behavior on color { ColorAnimation { duration: 150 } }
                        }
                    }

                    MouseArea {
                        id: seekMa; anchors.fill: parent; hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        function seekTo(mx) {
                            if (SystemState.mediaDuration <= 0) return;
                            root._seeking = true;
                            let f = Math.max(0, Math.min(1, mx / width));
                            let t = Math.round(f * SystemState.mediaDuration);
                            SystemState.mediaPosition = t;
                            seekProcess.command = ["python3", "/home/jared/.config/scripts/mopidy-helper.py", "seek", t.toString()];
                            seekProcess.running = true;
                            root._seeking = false;
                        }
                        onClicked: function(mouse) { seekTo(mouse.x) }
                        onPositionChanged: function(mouse) { if (pressed) seekTo(mouse.x) }
                    }
                }

                Item { width: 1; height: 6 }

                // --- Transport Controls ---
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter; spacing: 0

                    Item {
                        width: 40; height: 36
                        Text { anchors.centerIn: parent; text: "󰒝"; color: SystemState.mediaShuffle ? Theme.accent : Theme.fgAlpha(Config.alphaMuted); font.family: Theme.fontFamily; font.pixelSize: 16 }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: shuffleProcess.running = true }
                    }

                    Item {
                        width: 44; height: 36
                        Text { anchors.centerIn: parent; text: "󰒮"; color: Theme.fg; font.family: Theme.fontFamily; font.pixelSize: 22 }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: prevCmd.running = true }
                    }

                    Rectangle {
                        width: 48; height: 48; radius: 24; color: Theme.accent
                        anchors.verticalCenter: parent.verticalCenter
                        Text { anchors.centerIn: parent; text: SystemState.mediaState === "playing" ? "󰏤" : "󰐊"; color: Theme.bg; font.family: Theme.fontFamily; font.pixelSize: 24 }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: toggleCmd.running = true }
                    }

                    Item {
                        width: 44; height: 36
                        Text { anchors.centerIn: parent; text: "󰒭"; color: Theme.fg; font.family: Theme.fontFamily; font.pixelSize: 22 }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: nextCmd.running = true }
                    }

                    Item {
                        width: 40; height: 36
                        Text { anchors.centerIn: parent; text: SystemState.mediaSingle ? "󰑘" : "󰑖"; color: SystemState.mediaRepeat ? Theme.accent : Theme.fgAlpha(Config.alphaMuted); font.family: Theme.fontFamily; font.pixelSize: 16 }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: repeatProcess.running = true }
                    }
                }
            }

            // --- Queue Section ---
            Rectangle {
                id: queueSep
                anchors.top: playerControls.bottom; anchors.topMargin: 10
                anchors.left: parent.left; anchors.right: parent.right
                anchors.leftMargin: 16; anchors.rightMargin: 16
                height: 1
                color: Theme.fgAlpha(Config.alphaSeparator)
            }

            Item {
                id: queueHeader
                anchors.top: queueSep.bottom; anchors.topMargin: 6
                anchors.left: parent.left; anchors.right: parent.right
                anchors.leftMargin: 16; anchors.rightMargin: 16
                height: 18

                Text {
                    anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                    text: "Queue"
                    color: Theme.fgAlpha(Config.alphaSecondary)
                    font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                    font.weight: Font.DemiBold
                }

                Text {
                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                    text: root._queueTotal > 0 ? root._queueTotal + " tracks" : ""
                    color: Theme.fgAlpha(Config.alphaMuted)
                    font.family: Theme.fontFamily; font.pixelSize: 11
                }
            }

            ListView {
                id: queueListView
                anchors.top: queueHeader.bottom; anchors.topMargin: 4
                anchors.left: parent.left; anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.leftMargin: 12; anchors.rightMargin: 12
                anchors.bottomMargin: 16
                model: queueModel
                clip: true; spacing: 1
                boundsBehavior: Flickable.StopAtBounds

                delegate: Item {
                    id: qDel
                    width: ListView.view.width; height: 34
                    property bool isCurrent: model.is_current

                    Rectangle {
                        anchors.fill: parent; radius: 4
                        color: qDel.isCurrent ? Theme.accentAlpha(Config.alphaActiveButton)
                            : (qMa.containsMouse ? Theme.fgAlpha(Config.alphaHover) : "transparent")

                        Column {
                            anchors.left: parent.left; anchors.leftMargin: 6
                            anchors.right: parent.right; anchors.rightMargin: 6
                            anchors.verticalCenter: parent.verticalCenter; spacing: 1

                            Text {
                                width: parent.width; elide: Text.ElideRight
                                text: model.name || ""
                                color: qDel.isCurrent ? Theme.accent : Theme.fg
                                font.family: Theme.fontFamily; font.pixelSize: 12
                                font.weight: qDel.isCurrent ? Font.DemiBold : Font.Normal
                            }
                            Text {
                                width: parent.width; elide: Text.ElideRight
                                visible: (model.artist || "") !== ""
                                text: model.artist || ""
                                color: Theme.fgAlpha(Config.alphaMeta)
                                font.family: Theme.fontFamily; font.pixelSize: 10
                            }
                        }

                        MouseArea {
                            id: qMa; anchors.fill: parent; hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                playQueueTrack.command = ["mpc", "play", model.position.toString()];
                                playQueueTrack.running = true;
                            }
                        }
                    }
                }

                Text {
                    anchors.centerIn: parent
                    visible: queueModel.count === 0
                    text: "Queue empty"
                    color: Theme.fgAlpha(Config.alphaMuted)
                    font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                }
            }

            // Queue scroll wheel
            MouseArea {
                anchors.top: queueHeader.top
                anchors.left: parent.left; anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.leftMargin: 12; anchors.rightMargin: 12
                acceptedButtons: Qt.NoButton; z: 5
                onWheel: function(event) {
                    let delta = event.pixelDelta.y !== 0 ? event.pixelDelta.y : event.angleDelta.y;
                    let impulse = -delta * 1.5;
                    if (queueListView.contentHeight > queueListView.height) {
                        queueListView.contentY = Math.max(0, Math.min(
                            queueListView.contentHeight - queueListView.height,
                            queueListView.contentY + impulse));
                    }
                    event.accepted = true;
                }
            }
        }

        // =====================================================================
        // Vertical Divider
        // =====================================================================

        Rectangle {
            id: paneDivider
            anchors.top: parent.top; anchors.topMargin: 16
            anchors.bottom: parent.bottom; anchors.bottomMargin: 16
            anchors.left: leftPane.right
            width: 1
            color: Theme.fgAlpha(Config.alphaSeparator)
        }

        // =====================================================================
        // RIGHT PANE — Browsing (Spotify / YouTube)
        // =====================================================================

        Item {
            id: rightPane
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.left: paneDivider.right
            anchors.right: parent.right

            Column {
                id: rightHeader
                anchors.top: parent.top
                anchors.left: parent.left; anchors.right: parent.right
                anchors.margins: 16
                spacing: 6

                // --- Tab Bar ---
                Row {
                    width: parent.width; spacing: 4

                    Repeater {
                        model: [{ label: "Spotify", value: "spotify" }, { label: "YouTube", value: "youtube" }]

                        Rectangle {
                            required property var modelData
                            required property int index
                            width: (parent.width - 4) / 2; height: 28; radius: 6
                            color: root.activeTab === modelData.value ? Theme.accentAlpha(Config.alphaActiveButton) : Theme.fgAlpha(Config.alphaHover)
                            border.color: root.activeTab === modelData.value ? Theme.accent : "transparent"
                            border.width: 1

                            Text {
                                anchors.centerIn: parent; text: modelData.label
                                color: root.activeTab === modelData.value ? Theme.accent : Theme.fg
                                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                                font.weight: root.activeTab === modelData.value ? Font.DemiBold : Font.Normal
                            }

                            MouseArea {
                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                onClicked: root.activeTab = modelData.value
                            }

                            Behavior on color { ColorAnimation { duration: Config.animFast } }
                        }
                    }
                }

                // --- Search Input (shared, content switches per tab) ---
                Rectangle {
                    width: parent.width; height: 34
                    radius: 6; clip: true
                    color: Theme.fgAlpha(Config.alphaHover)
                    border.color: searchInput.activeFocus ? Theme.accent : Theme.fgAlpha(Config.alphaBorder)
                    border.width: searchInput.activeFocus ? 2 : 1
                    Behavior on border.color { ColorAnimation { duration: 150 } }

                    Row {
                        anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 6

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            font.family: Theme.fontFamily; font.pixelSize: 14
                            color: Theme.fgAlpha(Config.alphaMeta); text: "󰍉"
                        }

                        TextInput {
                            id: searchInput; width: parent.width - 28
                            anchors.verticalCenter: parent.verticalCenter
                            font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                            color: Theme.fg; selectionColor: Theme.accent; selectedTextColor: Theme.bg; clip: true

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                visible: !searchInput.text
                                color: Theme.fgAlpha(Config.alphaMuted)
                                font: searchInput.font
                                text: root.activeTab === "spotify" ? "Search Spotify..." : "Search or paste YouTube URL..."
                            }

                            onTextChanged: {
                                if (root.activeTab === "spotify") {
                                    root.spotifySearch = text;
                                    root._spotifySearchGen++;
                                    if (text.length < 2) {
                                        spotifySearchDebounce.stop();
                                        spotifySearchModel.clear();
                                    } else {
                                        spotifySearchDebounce.restart();
                                    }
                                } else {
                                    root.ytSearch = text;
                                    root._ytSearchGen++;
                                    if (text.length < 2) {
                                        ytSearchDebounce.stop();
                                        ytSearchModel.clear();
                                    } else {
                                        ytSearchDebounce.restart();
                                    }
                                }
                            }
                            Keys.onEscapePressed: function(event) { closeProcess.running = true; event.accepted = true }
                        }
                    }
                }

                // --- Playlist Tracks Sub-Header (Spotify tab, tracks view, no search) ---
                Item {
                    width: parent.width
                    height: root.activeTab === "spotify" && root.playlistView === "tracks" && root.spotifySearch.length < 2 ? 30 : 0
                    visible: root.activeTab === "spotify" && root.playlistView === "tracks" && root.spotifySearch.length < 2

                    Row {
                        anchors.verticalCenter: parent.verticalCenter; spacing: 6

                        Text {
                            text: "󰅁"; color: Theme.fgAlpha(Config.alphaSecondary)
                            font.family: Theme.fontFamily; font.pixelSize: Config.menuIconSize
                            anchors.verticalCenter: parent.verticalCenter
                            MouseArea {
                                anchors.fill: parent; anchors.margins: -4
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.playlistView = "list"
                            }
                        }

                        Text {
                            text: root.selectedPlaylistName; color: Theme.accent
                            font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize; font.weight: Font.DemiBold
                            width: rightHeader.width - 260; elide: Text.ElideRight
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }

                    Row {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; spacing: 12

                        Text {
                            text: "󰐎 Now"
                            visible: SystemState.mediaUri !== ""
                            color: npMa.containsMouse ? Theme.accent : Theme.fgAlpha(Config.alphaMuted)
                            font.family: Theme.fontFamily; font.pixelSize: 11
                            Behavior on color { ColorAnimation { duration: 150 } }
                            MouseArea {
                                id: npMa; anchors.fill: parent; anchors.margins: -4
                                hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: root.scrollToNowPlaying()
                            }
                        }

                        Text {
                            text: "󰒝 Shuffle"
                            color: shAllMa.containsMouse ? Theme.accent : Theme.fgAlpha(Config.alphaMuted)
                            font.family: Theme.fontFamily; font.pixelSize: 11
                            Behavior on color { ColorAnimation { duration: 150 } }
                            MouseArea {
                                id: shAllMa; anchors.fill: parent; anchors.margins: -4
                                hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: { if (!root._loadingPlaylist) root.playFromPlaylist(0, true) }
                            }
                        }

                        Text {
                            text: "󰐊 Play"
                            color: plAllMa.containsMouse ? Theme.accent : Theme.fgAlpha(Config.alphaMuted)
                            font.family: Theme.fontFamily; font.pixelSize: 11
                            Behavior on color { ColorAnimation { duration: 150 } }
                            MouseArea {
                                id: plAllMa; anchors.fill: parent; anchors.margins: -4
                                hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: { if (!root._loadingPlaylist) root.playFromPlaylist(0, false) }
                            }
                        }
                    }
                }

                Rectangle { width: parent.width; height: 1; color: Theme.fgAlpha(Config.alphaSeparator) }

                // --- Status texts ---
                Text {
                    visible: root.activeTab === "spotify" && root.playlistView === "tracks" && root.spotifySearch.length < 2
                    text: root._loadingPlaylist ? "Loading " + root._trackTotal + " tracks..." : root._trackTotal + " tracks"
                    color: root._loadingPlaylist ? Theme.accent : Theme.fgAlpha(Config.alphaMuted)
                    font.family: Theme.fontFamily; font.pixelSize: 11
                }

                Text {
                    visible: root.activeTab === "spotify" && root.playlistView === "list" && root.spotifySearch.length < 2
                    text: playlistModel.count + " playlists"
                    color: Theme.fgAlpha(Config.alphaMuted); font.family: Theme.fontFamily; font.pixelSize: 11
                }

                Text {
                    visible: root.activeTab === "spotify" && root.spotifySearch.length >= 2 && spotifySearchModel.count > 0
                    text: spotifySearchModel.count + " results"
                    color: Theme.fgAlpha(Config.alphaMuted); font.family: Theme.fontFamily; font.pixelSize: 11
                }

                Text {
                    visible: root.activeTab === "spotify" && root.spotifySearch.length >= 2 && spotifySearchModel.count === 0
                    text: spotifySearchProcess.running ? "Searching..." : "No results"
                    color: Theme.fgAlpha(Config.alphaMuted); font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                }

                Text {
                    visible: root.activeTab === "youtube" && root.ytSearch.length >= 2 && ytSearchModel.count > 0
                    text: ytSearchModel.count + " results"
                    color: Theme.fgAlpha(Config.alphaMuted); font.family: Theme.fontFamily; font.pixelSize: 11
                }

                Text {
                    visible: root.activeTab === "youtube" && root.ytSearch.length >= 2 && ytSearchModel.count === 0
                    text: ytSearchProcess.running ? "Searching..." : "No results"
                    color: Theme.fgAlpha(Config.alphaMuted); font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                }

                Text {
                    visible: root.activeTab === "youtube" && root.ytSearch.length < 2 && ytHistoryModel.count > 0
                    text: "Previously Played"
                    color: Theme.fgAlpha(Config.alphaMuted); font.family: Theme.fontFamily; font.pixelSize: 11
                }

                Text {
                    visible: root.activeTab === "youtube" && root.ytSearch.length < 2 && ytHistoryModel.count === 0
                    text: "No YouTube history yet"
                    color: Theme.fgAlpha(Config.alphaMuted); font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                }
            }

            // =============================================================
            // SCROLLABLE LIST AREA
            // =============================================================

            Item {
                id: listContainer
                anchors.top: rightHeader.bottom; anchors.topMargin: 4
                anchors.left: parent.left; anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.leftMargin: 16; anchors.rightMargin: 16
                anchors.bottomMargin: 16
                clip: true

                // --- Spotify: Playlist list ---
                Column {
                    width: parent.width
                    visible: root.activeTab === "spotify" && root.playlistView === "list" && root.spotifySearch.length < 2
                    spacing: 0

                    Repeater {
                        model: playlistModel.count

                        Rectangle {
                            id: plDel
                            property var plData: index < playlistModel.count ? playlistModel.get(index) : null
                            width: listContainer.width; height: 36; radius: 4
                            color: plMa.containsMouse ? Theme.fgAlpha(Config.alphaHover) : "transparent"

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
                                    color: plMa.containsMouse ? Theme.accent : Theme.fg
                                    font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                                    width: parent.width - 30; elide: Text.ElideRight
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                            }

                            MouseArea {
                                id: plMa; anchors.fill: parent; hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (!plDel.plData) return;
                                    root.selectedPlaylistUri = plDel.plData.uri;
                                    root.selectedPlaylistName = plDel.plData.name;
                                    root.playlistView = "tracks";
                                    root._trackOffset = 0; root._hasMore = false; root._trackTotal = 0;
                                    playlistTrackModel.clear();
                                    loadPlaylistTracks.targetUri = plDel.plData.uri;
                                    loadPlaylistTracks.targetOffset = 0;
                                    loadPlaylistTracks.running = true;
                                }
                            }
                        }
                    }
                }

                // ==========================================================
                // Spotify: Playlist tracks
                // Delegate structure: background rect, content, then
                // main MouseArea (z:1), add button (z:10) — ensures
                // the add button receives clicks above the row handler.
                // ==========================================================
                ListView {
                    id: trackListView
                    anchors.fill: parent
                    visible: root.activeTab === "spotify" && root.playlistView === "tracks" && root.spotifySearch.length < 2
                    model: playlistTrackModel
                    spacing: 1; clip: true; reuseItems: true; interactive: false
                    boundsBehavior: Flickable.StopAtBounds

                    onContentYChanged: {
                        if (root._hasMore && !root._loadingMore && contentHeight > height) {
                            if (contentHeight - (contentY + height) < 120) root.loadMoreTracks();
                        }
                    }

                    delegate: Item {
                        id: ptDel
                        width: ListView.view.width; height: 40
                        property bool isCurrent: model.uri === SystemState.mediaUri
                        property bool isHovered: ptMa.containsMouse || ptAddMa.containsMouse

                        Rectangle {
                            anchors.fill: parent; radius: 4
                            color: ptDel.isCurrent ? Theme.accentAlpha(Config.alphaActiveButton)
                                : (ptDel.isHovered ? Theme.fgAlpha(Config.alphaHover) : "transparent")
                        }

                        Column {
                            anchors.left: parent.left; anchors.leftMargin: 6
                            anchors.right: ptAddBtn.left; anchors.rightMargin: 4
                            anchors.verticalCenter: parent.verticalCenter; spacing: 1

                            Text {
                                width: parent.width; elide: Text.ElideRight
                                text: model.name || ""
                                color: ptDel.isCurrent ? Theme.accent : Theme.fg
                                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                                font.weight: ptDel.isCurrent ? Font.DemiBold : Font.Normal
                            }
                            Text {
                                width: parent.width; elide: Text.ElideRight
                                visible: (model.artist || "") !== ""
                                text: model.artist || ""
                                color: Theme.fgAlpha(Config.alphaMeta)
                                font.family: Theme.fontFamily; font.pixelSize: 11
                            }
                        }

                        Text {
                            id: ptDurText
                            anchors.right: parent.right; anchors.rightMargin: 6
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.formatTime(model.duration)
                            color: Theme.fgAlpha(Config.alphaMeta)
                            font.family: Theme.fontFamily; font.pixelSize: 11
                        }

                        // Main row click — plays single track (z:1, below add button)
                        MouseArea {
                            id: ptMa; anchors.fill: parent; hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor; z: 1
                            onClicked: {
                                playTrackProcess.command = ["bash", "-c",
                                    "python3 ~/.config/scripts/mopidy-helper.py play-track '" + model.uri + "'"];
                                playTrackProcess.running = true;
                            }
                        }

                        // Add to queue (z:10, above main click)
                        Item {
                            id: ptAddBtn
                            anchors.right: ptDurText.left; anchors.rightMargin: 2
                            anchors.verticalCenter: parent.verticalCenter
                            width: 26; height: 26; visible: ptDel.isHovered; z: 10

                            Text {
                                anchors.centerIn: parent; text: "󰐕"
                                color: ptAddMa.containsMouse ? Theme.accent : Theme.fgAlpha(Config.alphaSecondary)
                                font.family: Theme.fontFamily; font.pixelSize: 14
                                Behavior on color { ColorAnimation { duration: 100 } }
                            }
                            MouseArea {
                                id: ptAddMa; anchors.fill: parent; hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    queueTrackProcess.command = ["bash", "-c",
                                        "python3 ~/.config/scripts/mopidy-helper.py queue-track '" + model.uri + "'"];
                                    queueTrackProcess.running = true;
                                }
                            }
                        }
                    }

                    footer: Item {
                        width: ListView.view ? ListView.view.width : 0
                        height: root._loadingMore ? 36 : 0; visible: root._loadingMore
                        Text { anchors.centerIn: parent; text: "Loading..."; color: Theme.fgAlpha(Config.alphaMuted); font.family: Theme.fontFamily; font.pixelSize: 11 }
                    }
                }

                // ==========================================================
                // Spotify: Search results
                // ==========================================================
                ListView {
                    id: spotifySearchListView
                    anchors.fill: parent
                    visible: root.activeTab === "spotify" && root.spotifySearch.length >= 2 && spotifySearchModel.count > 0
                    model: spotifySearchModel
                    spacing: 1; clip: true; reuseItems: true; interactive: false
                    boundsBehavior: Flickable.StopAtBounds

                    delegate: Item {
                        id: ssDel
                        width: ListView.view.width; height: 40
                        property bool isCurrent: model.uri === SystemState.mediaUri
                        property bool isHovered: ssMa.containsMouse || ssAddMa.containsMouse

                        Rectangle {
                            anchors.fill: parent; radius: 4
                            color: ssDel.isCurrent ? Theme.accentAlpha(Config.alphaActiveButton)
                                : (ssDel.isHovered ? Theme.fgAlpha(Config.alphaHover) : "transparent")
                        }

                        Column {
                            anchors.left: parent.left; anchors.leftMargin: 6
                            anchors.right: ssAddBtn.left; anchors.rightMargin: 4
                            anchors.verticalCenter: parent.verticalCenter; spacing: 1

                            Text {
                                width: parent.width; elide: Text.ElideRight
                                text: model.name || ""
                                color: ssDel.isCurrent ? Theme.accent : Theme.fg
                                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                                font.weight: ssDel.isCurrent ? Font.DemiBold : Font.Normal
                            }
                            Text {
                                width: parent.width; elide: Text.ElideRight
                                visible: (model.artist || "") !== ""
                                text: model.artist || ""
                                color: Theme.fgAlpha(Config.alphaMeta)
                                font.family: Theme.fontFamily; font.pixelSize: 11
                            }
                        }

                        Text {
                            id: ssDurText
                            anchors.right: parent.right; anchors.rightMargin: 6
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.formatTime(model.duration)
                            color: Theme.fgAlpha(Config.alphaMeta)
                            font.family: Theme.fontFamily; font.pixelSize: 11
                        }

                        MouseArea {
                            id: ssMa; anchors.fill: parent; hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor; z: 1
                            onClicked: {
                                playTrackProcess.command = ["bash", "-c",
                                    "python3 ~/.config/scripts/mopidy-helper.py play-track '" + model.uri + "'"];
                                playTrackProcess.running = true;
                            }
                        }

                        Item {
                            id: ssAddBtn
                            anchors.right: ssDurText.left; anchors.rightMargin: 2
                            anchors.verticalCenter: parent.verticalCenter
                            width: 26; height: 26; visible: ssDel.isHovered; z: 10

                            Text {
                                anchors.centerIn: parent; text: "󰐕"
                                color: ssAddMa.containsMouse ? Theme.accent : Theme.fgAlpha(Config.alphaSecondary)
                                font.family: Theme.fontFamily; font.pixelSize: 14
                                Behavior on color { ColorAnimation { duration: 100 } }
                            }
                            MouseArea {
                                id: ssAddMa; anchors.fill: parent; hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    queueTrackProcess.command = ["bash", "-c",
                                        "python3 ~/.config/scripts/mopidy-helper.py queue-track '" + model.uri + "'"];
                                    queueTrackProcess.running = true;
                                }
                            }
                        }
                    }
                }

                // ==========================================================
                // YouTube: History list
                // ==========================================================
                ListView {
                    id: ytHistoryListView
                    anchors.fill: parent
                    visible: root.activeTab === "youtube" && root.ytSearch.length < 2 && ytHistoryModel.count > 0
                    model: ytHistoryModel
                    spacing: 1; clip: true; reuseItems: true; interactive: false
                    boundsBehavior: Flickable.StopAtBounds

                    delegate: Item {
                        id: yhDel
                        width: ListView.view.width; height: 40
                        property bool isHovered: yhMa.containsMouse || yhAddMa.containsMouse

                        Rectangle {
                            anchors.fill: parent; radius: 4
                            color: yhDel.isHovered ? Theme.fgAlpha(Config.alphaHover) : "transparent"
                        }

                        Rectangle {
                            id: yhBadge
                            anchors.left: parent.left; anchors.leftMargin: 6
                            anchors.verticalCenter: parent.verticalCenter
                            width: 22; height: 14; radius: 3
                            color: Theme.red; opacity: 0.8
                            Text { anchors.centerIn: parent; text: "YT"; color: "#ffffff"; font.family: Theme.fontFamily; font.pixelSize: 8; font.weight: Font.Bold }
                        }

                        Column {
                            anchors.left: yhBadge.right; anchors.leftMargin: 6
                            anchors.right: yhAddBtn.left; anchors.rightMargin: 4
                            anchors.verticalCenter: parent.verticalCenter; spacing: 1

                            Text {
                                width: parent.width; elide: Text.ElideRight
                                text: model.name || ""
                                color: Theme.fg
                                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                            }
                            Text {
                                width: parent.width; elide: Text.ElideRight
                                visible: (model.artist || "") !== ""
                                text: model.artist || ""
                                color: Theme.fgAlpha(Config.alphaMeta)
                                font.family: Theme.fontFamily; font.pixelSize: 11
                            }
                        }

                        MouseArea {
                            id: yhMa; anchors.fill: parent; hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor; z: 1
                            onClicked: {
                                playTrackProcess.command = ["bash", "-c",
                                    "python3 ~/.config/scripts/mopidy-helper.py play-track '" + model.uri + "'"];
                                playTrackProcess.running = true;
                                ytHistoryAddProcess.command = ["python3", "/home/jared/.config/scripts/mopidy-helper.py",
                                    "yt-history-add", model.name || "", model.uri || "", model.artist || ""];
                                ytHistoryAddProcess.running = true;
                            }
                        }

                        Item {
                            id: yhAddBtn
                            anchors.right: parent.right; anchors.rightMargin: 6
                            anchors.verticalCenter: parent.verticalCenter
                            width: 26; height: 26; visible: yhDel.isHovered; z: 10

                            Text {
                                anchors.centerIn: parent; text: "󰐕"
                                color: yhAddMa.containsMouse ? Theme.accent : Theme.fgAlpha(Config.alphaSecondary)
                                font.family: Theme.fontFamily; font.pixelSize: 14
                                Behavior on color { ColorAnimation { duration: 100 } }
                            }
                            MouseArea {
                                id: yhAddMa; anchors.fill: parent; hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    queueTrackProcess.command = ["bash", "-c",
                                        "python3 ~/.config/scripts/mopidy-helper.py queue-track '" + model.uri + "'"];
                                    queueTrackProcess.running = true;
                                }
                            }
                        }
                    }
                }

                // ==========================================================
                // YouTube: Search results
                // ==========================================================
                ListView {
                    id: ytSearchListView
                    anchors.fill: parent
                    visible: root.activeTab === "youtube" && root.ytSearch.length >= 2 && ytSearchModel.count > 0
                    model: ytSearchModel
                    spacing: 1; clip: true; reuseItems: true; interactive: false
                    boundsBehavior: Flickable.StopAtBounds

                    delegate: Item {
                        id: ysDel
                        width: ListView.view.width; height: 40
                        property bool isHovered: ysMa.containsMouse || ysAddMa.containsMouse

                        Rectangle {
                            anchors.fill: parent; radius: 4
                            color: ysDel.isHovered ? Theme.fgAlpha(Config.alphaHover) : "transparent"
                        }

                        Rectangle {
                            id: ysBadge
                            anchors.left: parent.left; anchors.leftMargin: 6
                            anchors.verticalCenter: parent.verticalCenter
                            width: 22; height: 14; radius: 3
                            color: Theme.red; opacity: 0.8
                            Text { anchors.centerIn: parent; text: "YT"; color: "#ffffff"; font.family: Theme.fontFamily; font.pixelSize: 8; font.weight: Font.Bold }
                        }

                        Column {
                            anchors.left: ysBadge.right; anchors.leftMargin: 6
                            anchors.right: ysAddBtn.left; anchors.rightMargin: 4
                            anchors.verticalCenter: parent.verticalCenter; spacing: 1

                            Text {
                                width: parent.width; elide: Text.ElideRight
                                text: model.name || ""
                                color: Theme.fg
                                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                            }
                            Text {
                                width: parent.width; elide: Text.ElideRight
                                visible: (model.artist || "") !== ""
                                text: model.artist || ""
                                color: Theme.fgAlpha(Config.alphaMeta)
                                font.family: Theme.fontFamily; font.pixelSize: 11
                            }
                        }

                        Text {
                            id: ysDurText
                            anchors.right: parent.right; anchors.rightMargin: 6
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.formatTime(model.duration)
                            color: Theme.fgAlpha(Config.alphaMeta)
                            font.family: Theme.fontFamily; font.pixelSize: 11
                        }

                        MouseArea {
                            id: ysMa; anchors.fill: parent; hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor; z: 1
                            onClicked: {
                                playTrackProcess.command = ["bash", "-c",
                                    "python3 ~/.config/scripts/mopidy-helper.py play-track '" + model.uri + "'"];
                                playTrackProcess.running = true;
                                ytHistoryAddProcess.command = ["python3", "/home/jared/.config/scripts/mopidy-helper.py",
                                    "yt-history-add", model.name || "", model.uri || "", model.artist || ""];
                                ytHistoryAddProcess.running = true;
                                loadYtHistory.running = true;
                            }
                        }

                        Item {
                            id: ysAddBtn
                            anchors.right: ysDurText.left; anchors.rightMargin: 2
                            anchors.verticalCenter: parent.verticalCenter
                            width: 26; height: 26; visible: ysDel.isHovered; z: 10

                            Text {
                                anchors.centerIn: parent; text: "󰐕"
                                color: ysAddMa.containsMouse ? Theme.accent : Theme.fgAlpha(Config.alphaSecondary)
                                font.family: Theme.fontFamily; font.pixelSize: 14
                                Behavior on color { ColorAnimation { duration: 100 } }
                            }
                            MouseArea {
                                id: ysAddMa; anchors.fill: parent; hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    queueTrackProcess.command = ["bash", "-c",
                                        "python3 ~/.config/scripts/mopidy-helper.py queue-track '" + model.uri + "'"];
                                    queueTrackProcess.running = true;
                                }
                            }
                        }
                    }
                }

                // --- Kinetic scroll ---
                property real _scrollVelocity: 0
                property real _lastScrollTime: 0

                function activeListView() {
                    if (root.activeTab === "spotify") {
                        if (root.spotifySearch.length >= 2) return spotifySearchListView;
                        if (root.playlistView === "tracks") return trackListView;
                    } else {
                        if (root.ytSearch.length >= 2) return ytSearchListView;
                        return ytHistoryListView;
                    }
                    return null;
                }

                Timer {
                    id: scrollTimer; interval: 16; repeat: true
                    running: Math.abs(listContainer._scrollVelocity) > 0.3
                    onTriggered: {
                        let now = Date.now();
                        if (now - listContainer._lastScrollTime > 30) {
                            let lv = listContainer.activeListView();
                            if (lv && lv.visible && lv.contentHeight > lv.height) {
                                lv.contentY = Math.max(0, Math.min(lv.contentHeight - lv.height, lv.contentY + listContainer._scrollVelocity));
                            }
                            listContainer._scrollVelocity *= 0.975;
                        }
                        if (Math.abs(listContainer._scrollVelocity) < 0.3) listContainer._scrollVelocity = 0;
                    }
                }

                MouseArea {
                    anchors.fill: parent; acceptedButtons: Qt.NoButton; z: 5
                    onWheel: function(event) {
                        let delta = event.pixelDelta.y !== 0 ? event.pixelDelta.y : event.angleDelta.y;
                        let impulse = -delta * 2.5;
                        let lv = listContainer.activeListView();
                        if (lv && lv.visible && lv.contentHeight > lv.height) {
                            lv.contentY = Math.max(0, Math.min(lv.contentHeight - lv.height, lv.contentY + impulse));
                        }
                        listContainer._scrollVelocity = listContainer._scrollVelocity * 0.6 + impulse * 0.8;
                        listContainer._scrollVelocity = Math.max(-100, Math.min(100, listContainer._scrollVelocity));
                        listContainer._lastScrollTime = Date.now();
                        event.accepted = true;
                    }
                }

                Rectangle {
                    anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
                    height: 20; radius: 8; z: 10
                    visible: {
                        let lv = listContainer.activeListView();
                        return lv && lv.visible && lv.contentHeight > lv.height;
                    }
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: "transparent" }
                        GradientStop { position: 1.0; color: Theme.bgAlpha(Config.menuOpacity) }
                    }
                }
            }
        }

        Text {
            anchors.bottom: parent.bottom; anchors.bottomMargin: 6
            anchors.horizontalCenter: parent.horizontalCenter
            text: "Esc close"
            color: Theme.fgAlpha(Config.alphaMuted)
            font.family: Theme.fontFamily; font.pixelSize: 11
        }
    }
}
