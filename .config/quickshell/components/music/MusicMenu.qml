import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../../globals"
import "../controls"

PanelWindow {
    id: root

    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

    property string activeTab: "spotify"
    property string spotifySearch: ""
    property string ytSearch: ""
    property int _spotifySearchGen: 0
    property int _ytSearchGen: 0
    property bool _loadingPlaylist: false

    // Spotify browser state (owned here, passed to SpotifyBrowser)
    property string playlistView: "list"
    property string selectedPlaylistUri: ""
    property string selectedPlaylistName: ""
    property int _trackTotal: 0
    property int _trackOffset: 0
    property bool _hasMore: false
    property bool _loadingMore: false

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
        if (activeTab === "spotify") searchInput.text = spotifySearch;
        else {
            searchInput.text = ytSearch;
            if (ytHistoryModel.count === 0) loadYtHistory.running = true;
        }
        searchInput.forceActiveFocus();
    }

    Connections {
        target: SystemState
        function onMediaUriChanged() { if (root.visible) loadQueueProcess.running = true; }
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
    // Action functions (called by child components via signals)
    // =========================================================================

    function doPlayTrack(uri) {
        SystemState.mediaLoading = true;   // instant feedback; cleared by status
        playTrackProcess.command = ["python3", Config.scriptsDir + "/mopidy-helper.py", "play-track", uri];
        playTrackProcess.running = true;
    }

    function doQueueTrack(uri) {
        queueTrackProcess.command = ["python3", Config.scriptsDir + "/mopidy-helper.py", "queue-track", uri];
        queueTrackProcess.running = true;
    }

    function doPlayFromPlaylist(index, shuffle) {
        root._loadingPlaylist = true;
        loadingTimeout.restart();
        let cmd = ["python3", Config.scriptsDir + "/mopidy-helper.py", "play-playlist", root.selectedPlaylistUri, index.toString()];
        if (shuffle) cmd.push("shuffle");
        playPlaylistProcess.command = cmd;
        playPlaylistProcess.running = true;
    }

    function doOpenPlaylist(uri, name) {
        root.selectedPlaylistUri = uri;
        root.selectedPlaylistName = name;
        root.playlistView = "tracks";
        root._trackOffset = 0; root._hasMore = false; root._trackTotal = 0;
        playlistTrackModel.clear();
        loadPlaylistTracks.targetUri = uri;
        loadPlaylistTracks.targetOffset = 0;
        loadPlaylistTracks.running = true;
    }

    function doLoadMoreTracks() {
        if (root._loadingMore || !root._hasMore) return;
        root._loadingMore = true;
        loadPlaylistTracks.targetOffset = root._trackOffset;
        loadPlaylistTracks.running = true;
    }

    function doAddYtHistory(name, uri, artist) {
        ytHistoryAddProcess.command = ["python3", Config.scriptsDir + "/mopidy-helper.py",
            "yt-history-add", name, uri, artist];
        ytHistoryAddProcess.running = true;
        loadYtHistory.running = true;
    }

    // =========================================================================
    // Backdrop
    // =========================================================================

    MouseArea {
        id: backdrop; anchors.fill: parent; focus: true
        onClicked: ShellBus.call("closeMusic", "")
        Keys.onPressed: function(event) {
            if (event.key === Qt.Key_Escape) { ShellBus.call("closeMusic", ""); event.accepted = true }
        }
    }

    // =========================================================================
    // Panel
    // =========================================================================

    Rectangle {
        id: panel
        width: Config.menuWidthWide
        height: parent.height * 0.75
        anchors.centerIn: parent
        color: Theme.bgAlpha(Config.menuOpacity)
        border.color: Theme.fgAlpha(Config.alphaBorder)
        border.width: 1; radius: Config.radiusPanel; clip: true

        MouseArea { anchors.fill: parent; onClicked: function(mouse) {} }

        // =================================================================
        // LEFT PANE — Player + Queue (280px)
        // =================================================================

        Item {
            id: leftPane
            anchors.top: parent.top; anchors.left: parent.left
            anchors.bottom: footer.top; anchors.bottomMargin: Config.gapBlock
            width: 280; clip: true

            PlayerControls {
                id: playerControls
                anchors.top: parent.top
                anchors.left: parent.left; anchors.right: parent.right
                anchors.margins: Config.overlayPadding

                onTogglePlayback: toggleCmd.running = true
                onNextTrack: nextCmd.running = true
                onPrevTrack: prevCmd.running = true
                onSeekTo: function(seconds) {
                    seekProcess.command = ["python3", Config.scriptsDir + "/mopidy-helper.py", "seek", seconds.toString()];
                    seekProcess.running = true;
                }
                onToggleShuffle: shuffleProcess.running = true
                onToggleRepeat: repeatProcess.running = true
            }

            Rectangle {
                id: queueSep
                anchors.top: playerControls.bottom; anchors.topMargin: Config.gapBlock
                anchors.left: parent.left; anchors.right: parent.right
                anchors.leftMargin: Config.overlayPadding; anchors.rightMargin: Config.overlayPadding
                height: 1; color: Theme.fgAlpha(Config.alphaSeparator)
            }

            QueuePanel {
                anchors.top: queueSep.bottom; anchors.topMargin: Config.gapItem
                anchors.left: parent.left; anchors.right: parent.right
                anchors.bottom: parent.bottom
                // 4 px less than the padding: queue rows carry their own inset
                anchors.leftMargin: Config.overlayPadding - 4; anchors.rightMargin: Config.overlayPadding - 4
                model: queueModel
                queueTotal: root._queueTotal
                onPlayPosition: function(position) {
                    playQueueTrack.command = ["python3", Config.scriptsDir + "/mopidy-helper.py", "play-position", position.toString()];
                    playQueueTrack.running = true;
                }
            }
        }

        // =================================================================
        // Vertical Divider
        // =================================================================

        Rectangle {
            id: paneDivider
            anchors.top: parent.top; anchors.topMargin: Config.overlayPadding
            anchors.bottom: footer.top; anchors.bottomMargin: Config.gapBlock
            anchors.left: leftPane.right
            width: 1; color: Theme.fgAlpha(Config.alphaSeparator)
        }

        // =================================================================
        // RIGHT PANE — Browsing
        // =================================================================

        Item {
            id: rightPane
            anchors.top: parent.top
            anchors.bottom: footer.top; anchors.bottomMargin: Config.gapBlock
            anchors.left: paneDivider.right; anchors.right: parent.right

            Column {
                id: rightHeader
                anchors.top: parent.top
                anchors.left: parent.left; anchors.right: parent.right
                anchors.margins: Config.overlayPadding; spacing: Config.gapItem

                // Tab bar
                Row {
                    width: parent.width; spacing: 4
                    Repeater {
                        model: [{ label: "Spotify", value: "spotify" }, { label: "YouTube", value: "youtube" }]
                        Rectangle {
                            required property var modelData; required property int index
                            width: (parent.width - 4) / 2; height: 28; radius: Config.radiusControl
                            color: root.activeTab === modelData.value ? Theme.accentAlpha(Config.alphaActiveButton) : Theme.fgAlpha(Config.alphaHover)
                            border.color: root.activeTab === modelData.value ? Theme.accent : "transparent"; border.width: 1
                            Text {
                                anchors.centerIn: parent; text: modelData.label
                                color: root.activeTab === modelData.value ? Theme.accent : Theme.fg
                                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                                font.weight: root.activeTab === modelData.value ? Font.DemiBold : Font.Normal
                            }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.activeTab = modelData.value }
                            Behavior on color { enabled: !SystemState.themeSwitching; ColorAnimation { duration: Config.animFast } }
                        }
                    }
                }

                // Search input
                Rectangle {
                    width: parent.width; height: Config.inputHeight; radius: Config.radiusControl; clip: true
                    color: Theme.fgAlpha(Config.alphaHover)
                    border.color: searchInput.activeFocus ? Theme.accent : Theme.fgAlpha(Config.alphaBorder)
                    border.width: searchInput.activeFocus ? 2 : 1
                    Behavior on border.color { enabled: !SystemState.themeSwitching; ColorAnimation { duration: Config.animFast } }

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
                                anchors.verticalCenter: parent.verticalCenter; visible: !searchInput.text
                                color: Theme.fgAlpha(Config.alphaMuted); font: searchInput.font
                                text: root.activeTab === "spotify" ? "Search Spotify..." : "Search or paste YouTube URL..."
                            }
                            onTextChanged: {
                                if (root.activeTab === "spotify") {
                                    root.spotifySearch = text; root._spotifySearchGen++;
                                    if (text.length < 2) { spotifySearchDebounce.stop(); spotifySearchModel.clear(); }
                                    else spotifySearchDebounce.restart();
                                } else {
                                    root.ytSearch = text; root._ytSearchGen++;
                                    if (text.length < 2) { ytSearchDebounce.stop(); ytSearchModel.clear(); }
                                    else ytSearchDebounce.restart();
                                }
                            }
                            Keys.onEscapePressed: function(event) { ShellBus.call("closeMusic", ""); event.accepted = true }
                        }
                    }
                }

                Rectangle { width: parent.width; height: 1; color: Theme.fgAlpha(Config.alphaSeparator) }
            }

            // Browser content area with kinetic scroll
            Item {
                id: browserArea
                anchors.top: rightHeader.bottom; anchors.topMargin: Config.gapItem
                anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                anchors.leftMargin: Config.overlayPadding; anchors.rightMargin: Config.overlayPadding
                clip: true

                SpotifyBrowser {
                    id: spotifyBrowser
                    anchors.fill: parent
                    visible: root.activeTab === "spotify"
                    playlistModel: playlistModel
                    playlistTrackModel: playlistTrackModel
                    spotifySearchModel: spotifySearchModel
                    searchQuery: root.spotifySearch
                    playlistView: root.playlistView
                    selectedPlaylistUri: root.selectedPlaylistUri
                    selectedPlaylistName: root.selectedPlaylistName
                    trackTotal: root._trackTotal
                    loadingMore: root._loadingMore
                    hasMore: root._hasMore
                    loadingPlaylist: root._loadingPlaylist

                    onPlayTrack: function(uri) { root.doPlayTrack(uri) }
                    onQueueTrack: function(uri) { root.doQueueTrack(uri) }
                    onOpenPlaylist: function(uri, name) { root.doOpenPlaylist(uri, name) }
                    onLoadMore: root.doLoadMoreTracks()
                    onPlayFromPlaylist: function(index, shuffle) { root.doPlayFromPlaylist(index, shuffle) }
                    onScrollToNowPlaying: spotifyBrowser.scrollTrackToUri(SystemState.mediaUri)
                    onBackToList: root.playlistView = "list"
                }

                YouTubeBrowser {
                    id: ytBrowser
                    anchors.fill: parent
                    visible: root.activeTab === "youtube"
                    ytSearchModel: ytSearchModel
                    ytHistoryModel: ytHistoryModel
                    searchQuery: root.ytSearch

                    onPlayTrack: function(uri) { root.doPlayTrack(uri) }
                    onQueueTrack: function(uri) { root.doQueueTrack(uri) }
                    onAddHistory: function(name, uri, artist) { root.doAddYtHistory(name, uri, artist) }
                }

                KineticScrollOverlay {
                    anchors.fill: parent; z: 5
                    targetProvider: function() {
                        return root.activeTab === "spotify" ? spotifyBrowser.activeListView() : ytBrowser.activeListView();
                    }
                }

                Rectangle {
                    anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
                    height: 20; z: 10
                    visible: {
                        let lv = root.activeTab === "spotify" ? spotifyBrowser.activeListView() : ytBrowser.activeListView();
                        return lv && lv.visible && lv.contentHeight > lv.height;
                    }
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: "transparent" }
                        GradientStop { position: 1.0; color: Theme.bgAlpha(Config.menuOpacity) }
                    }
                }
            }
        }

        PanelFooter { id: footer; text: "Esc close" }
    }

    // =========================================================================
    // Processes
    // =========================================================================

    Process { id: toggleCmd; command: ["python3", Config.scriptsDir + "/mopidy-helper.py", "toggle"] }
    Process { id: nextCmd;   command: ["python3", Config.scriptsDir + "/mopidy-helper.py", "next"] }
    Process { id: prevCmd;   command: ["python3", Config.scriptsDir + "/mopidy-helper.py", "prev"] }
    Process { id: seekProcess }
    Process { id: shuffleProcess; command: ["python3", Config.scriptsDir + "/mopidy-helper.py", "shuffle"]; onExited: ShellBus.call("refreshMedia", "") }
    Process { id: repeatProcess; command: ["python3", Config.scriptsDir + "/mopidy-helper.py", "repeat"]; onExited: ShellBus.call("refreshMedia", "") }
    Process { id: playTrackProcess; onExited: ShellBus.call("refreshMedia", "") }
    Process { id: queueTrackProcess; onExited: loadQueueProcess.running = true }
    Process { id: playQueueTrack }
    Process { id: ytHistoryAddProcess }

    Process {
        id: playPlaylistProcess
        onExited: {
            root._loadingPlaylist = false; loadingTimeout.stop();
            queueRefreshDelay.start();
        }
    }
    Timer { id: loadingTimeout; interval: 3000; repeat: false; onTriggered: root._loadingPlaylist = false }
    Timer { id: queueRefreshDelay; interval: 1000; repeat: false; onTriggered: loadQueueProcess.running = true }

    // --- Data loading ---
    Process {
        id: loadPlaylists
        command: ["python3", Config.scriptsDir + "/mopidy-helper.py", "playlists"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { let data = JSON.parse(text); playlistModel.clear(); for (let i = 0; i < data.length; i++) playlistModel.append({ name: data[i].name, uri: data[i].uri }); } catch (e) {}
            }
        }
    }

    Process {
        id: loadPlaylistTracks
        property string targetUri: ""
        property int targetOffset: 0
        command: ["python3", Config.scriptsDir + "/mopidy-helper.py", "playlist-tracks", targetUri, targetOffset.toString(), "50"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    let data = JSON.parse(text); let tracks = data.tracks || [];
                    if (loadPlaylistTracks.targetOffset === 0) playlistTrackModel.clear();
                    for (let i = 0; i < tracks.length; i++) playlistTrackModel.append(tracks[i]);
                    root._trackTotal = data.total || 0;
                    root._trackOffset = (data.offset || 0) + tracks.length;
                    root._hasMore = data.has_more || false;
                    root._loadingMore = false;
                } catch (e) { root._loadingMore = false; }
            }
        }
    }

    Process {
        id: loadQueueProcess
        command: ["python3", Config.scriptsDir + "/mopidy-helper.py", "queue", "50"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    let data = JSON.parse(text); let tracks = data.tracks || [];
                    queueModel.clear();
                    for (let i = 0; i < tracks.length; i++) queueModel.append(tracks[i]);
                    root._queueTotal = data.total || 0;
                    root._queueCurrent = data.current || 0;
                } catch (e) {}
            }
        }
    }

    // --- Search debounce ---
    Process {
        id: spotifySearchProcess; property string searchTerms: ""; property int generation: 0
        command: ["python3", Config.scriptsDir + "/mopidy-helper.py", "spotify-search", searchTerms]
        stdout: StdioCollector {
            onStreamFinished: {
                if (spotifySearchProcess.generation !== root._spotifySearchGen) return;
                try { let data = JSON.parse(text); spotifySearchModel.clear(); for (let i = 0; i < data.length; i++) spotifySearchModel.append(data[i]); } catch (e) {}
            }
        }
    }
    Timer {
        id: spotifySearchDebounce; interval: 700; repeat: false   // one query per pause, not per keystroke (Spotify rate limits)
        onTriggered: { if (root.spotifySearch.length >= 2) { root._spotifySearchGen++; spotifySearchProcess.generation = root._spotifySearchGen; spotifySearchProcess.searchTerms = root.spotifySearch; spotifySearchProcess.running = true; } }
    }

    Process {
        id: ytSearchProcess; property string searchTerms: ""; property int generation: 0
        command: ["python3", Config.scriptsDir + "/mopidy-helper.py", "yt-search", searchTerms]
        stdout: StdioCollector {
            onStreamFinished: {
                if (ytSearchProcess.generation !== root._ytSearchGen) return;
                try { let data = JSON.parse(text); ytSearchModel.clear(); for (let i = 0; i < data.length; i++) ytSearchModel.append(data[i]); } catch (e) {}
            }
        }
    }
    Timer {
        id: ytSearchDebounce; interval: 500; repeat: false
        onTriggered: { if (root.ytSearch.length >= 2) { root._ytSearchGen++; ytSearchProcess.generation = root._ytSearchGen; ytSearchProcess.searchTerms = root.ytSearch; ytSearchProcess.running = true; } }
    }

    Process {
        id: loadYtHistory
        command: ["python3", Config.scriptsDir + "/mopidy-helper.py", "yt-history"]
        stdout: StdioCollector {
            onStreamFinished: { try { let data = JSON.parse(text); ytHistoryModel.clear(); for (let i = 0; i < data.length; i++) ytHistoryModel.append(data[i]); } catch (e) {} }
        }
    }
}
