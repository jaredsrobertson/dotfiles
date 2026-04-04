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

    property string activeTab: "playlists"
    property string playlistView: "list"
    property string selectedPlaylistUri: ""
    property string selectedPlaylistName: ""
    property string searchQuery: ""
    property int _searchGen: 0
    property bool _seeking: false
    property int _trackTotal: 0
    property int _trackOffset: 0
    property bool _hasMore: false
    property bool _loadingMore: false
    property bool _loadingPlaylist: false

    // EQ state
    property var _eqPresets: []
    property string _activeEqPreset: ""
    property bool _eqAvailable: false

    onVisibleChanged: {
        if (visible) {
            backdrop.forceActiveFocus();
            if (playlistModel.count === 0) loadPlaylists.running = true;
            loadEqPresets.running = true;
            fetchActiveEq.running = true;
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
    ListModel { id: searchResultModel }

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

    Process {
        id: searchProcess
        property string searchTerms: ""
        property int generation: 0
        command: ["bash", "-c", "python3 ~/.config/scripts/mopidy-helper.py search '" + searchTerms.replace(/'/g, "'\\''") + "'"]
        stdout: StdioCollector {
            onStreamFinished: {
                // Discard stale results — query changed while this search was in flight
                if (searchProcess.generation !== root._searchGen) return;
                try {
                    let data = JSON.parse(text);
                    searchResultModel.clear();
                    for (let i = 0; i < data.length; i++)
                        searchResultModel.append(data[i]);
                } catch (e) {}
            }
        }
    }

    Timer {
        id: searchDebounce; interval: 300; repeat: false
        onTriggered: {
            if (root.searchQuery.length >= 2) {
                root._searchGen++;
                searchProcess.generation = root._searchGen;
                searchProcess.searchTerms = root.searchQuery;
                searchProcess.running = true;
            }
        }
    }

    // --- EQ Processes ---
    Process {
        id: loadEqPresets
        command: ["bash", "-c",
            "command -v easyeffects &>/dev/null && " +
            "for d in ~/.config/easyeffects/output ~/.local/share/easyeffects/output; do " +
            "  [ -d \"$d\" ] && ls \"$d\"/*.json 2>/dev/null | sed 's|.*/||;s|\\.json$||'; " +
            "done | sort -u || true"
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                let lines = text.trim().split('\n');
                let presets = [];
                for (let i = 0; i < lines.length; i++) {
                    let name = lines[i].trim();
                    if (name) presets.push(name);
                }
                root._eqPresets = presets;
                root._eqAvailable = presets.length > 0;
            }
        }
    }

    Process {
        id: fetchActiveEq
        command: ["bash", "-c",
            "command -v easyeffects &>/dev/null && " +
            "gsettings get com.github.wwmm.easyeffects last-loaded-output-preset 2>/dev/null | tr -d \"'\" || true"
        ]
        stdout: SplitParser {
            onRead: message => {
                let preset = message.trim();
                if (preset) root._activeEqPreset = preset;
            }
        }
    }

    Process {
        id: applyEqPreset
        property string targetPreset: ""
        command: ["easyeffects", "-l", targetPreset]
        onExited: { root._activeEqPreset = targetPreset }
    }

    Process { id: playTrackProcess }
    Process { id: playPlaylistProcess; onExited: { root._loadingPlaylist = false; loadingTimeout.stop() } }

    // Failsafe: if _loadingPlaylist gets stuck (pipe issue, crash), auto-reset after 3s
    Timer {
        id: loadingTimeout; interval: 3000; repeat: false
        onTriggered: { root._loadingPlaylist = false }
    }
    Process { id: seekProcess }
    Process { id: shuffleProcess; command: ["mpc", "random"] }
    Process { id: enableShuffle; command: ["mpc", "random", "on"] }
    Process { id: repeatProcess; command: ["mpc", "repeat"] }
    Process { id: closeProcess; command: ["quickshell", "ipc", "call", "shell", "closeMusic"] }
    Process { id: toggleCmd; command: ["mpc", "toggle"] }
    Process { id: nextCmd; command: ["mpc", "next"] }
    Process { id: prevCmd; command: ["mpc", "prev"] }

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
        // LEFT PANE — Player controls (fixed 280px)
        // =====================================================================

        Item {
            id: leftPane
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            width: 280
            clip: true

            // --- Fixed player controls (no Flickable — clicks must work) ---
            Column {
                id: leftCol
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
                    text: SystemState.mediaTitle || "No track playing"
                    color: Theme.fg; font.family: Theme.fontFamily
                    font.pixelSize: Config.menuHeaderSize; font.weight: Font.DemiBold
                    elide: Text.ElideRight; maximumLineCount: 1
                }

                Item { width: 1; height: 2 }

                Row {
                    width: parent.width; spacing: 6

                    Text {
                        width: parent.width - (sourceBadge.visible ? sourceBadge.width + 6 : 0)
                        color: Theme.fgAlpha(Config.alphaSecondary)
                        font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                        elide: Text.ElideRight; maximumLineCount: 1
                        text: {
                            let p = [];
                            if (SystemState.mediaArtist) p.push(SystemState.mediaArtist);
                            if (SystemState.mediaAlbum) p.push(SystemState.mediaAlbum);
                            return p.join(" — ") || "—";
                        }
                    }

                    // Source badge (YT / Spotify indicator)
                    Rectangle {
                        id: sourceBadge
                        visible: SystemState.mediaUri.startsWith("yt:") || SystemState.mediaUri.startsWith("youtube:")
                        width: visible ? srcText.implicitWidth + 8 : 0
                        height: 16; radius: 3
                        anchors.verticalCenter: parent.verticalCenter
                        color: Theme.red
                        opacity: 0.8

                        Text {
                            id: srcText; anchors.centerIn: parent
                            text: "YT"; color: "#ffffff"
                            font.family: Theme.fontFamily; font.pixelSize: 9; font.weight: Font.Bold
                        }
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
                            seekProcess.command = ["mpc", "seek", t.toString()];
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

                Item { width: 1; height: 10 }
                Rectangle { width: parent.width; height: 1; color: Theme.fgAlpha(Config.alphaSeparator) }
                Item { width: 1; height: 10 }

                // --- Volume Control ---
                VolumeControl { width: parent.width }
            }

            // --- EQ Section — separate area below fixed controls, scrolls independently ---
            Item {
                visible: root._eqAvailable
                anchors.top: leftCol.bottom; anchors.topMargin: 0
                anchors.left: parent.left; anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.leftMargin: 16; anchors.rightMargin: 16
                anchors.bottomMargin: 16
                clip: true

                Rectangle {
                    id: eqSep
                    anchors.top: parent.top; anchors.topMargin: 2
                    width: parent.width; height: 1
                    color: Theme.fgAlpha(Config.alphaSeparator)
                }

                Text {
                    id: eqTitle
                    anchors.top: eqSep.bottom; anchors.topMargin: 8
                    text: "Sound Profile"
                    color: Theme.fgAlpha(Config.alphaSecondary)
                    font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                }

                Flickable {
                    anchors.top: eqTitle.bottom; anchors.topMargin: 6
                    anchors.left: parent.left; anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    contentHeight: eqFlow.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds

                    Flow {
                        id: eqFlow
                        width: parent.width; spacing: 4

                        Repeater {
                            model: root._eqPresets.length

                            Rectangle {
                                property string presetName: root._eqPresets[index]
                                property bool isActive: root._activeEqPreset === presetName

                                width: eqLabel.implicitWidth + 16
                                height: 26; radius: 6
                                color: isActive ? Theme.accentAlpha(Config.alphaActiveButton) : Theme.fgAlpha(Config.alphaHover)
                                border.color: isActive ? Theme.accent : "transparent"
                                border.width: 1

                                Text {
                                    id: eqLabel; anchors.centerIn: parent
                                    text: presetName
                                    color: isActive ? Theme.accent : Theme.fg
                                    font.family: Theme.fontFamily; font.pixelSize: 12
                                    font.weight: isActive ? Font.DemiBold : Font.Normal
                                }

                                MouseArea {
                                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        applyEqPreset.targetPreset = presetName;
                                        applyEqPreset.running = true;
                                    }
                                }

                                Behavior on color { ColorAnimation { duration: Config.animFast } }
                            }
                        }
                    }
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
        // RIGHT PANE — Browsing (fills remaining width)
        // =====================================================================

        Item {
            id: rightPane
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.left: paneDivider.right
            anchors.right: parent.right

            // --- Fixed Header ---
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
                        model: [{ label: "Playlists", value: "playlists" }, { label: "Search", value: "search" }]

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
                                onClicked: {
                                    root.activeTab = modelData.value;
                                    if (modelData.value === "search") searchInput.forceActiveFocus();
                                }
                            }

                            Behavior on color { ColorAnimation { duration: Config.animFast } }
                        }
                    }
                }

                // --- Search Input ---
                Rectangle {
                    width: parent.width; height: root.activeTab === "search" ? 34 : 0
                    visible: root.activeTab === "search"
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
                                visible: !searchInput.text; color: Theme.fgAlpha(Config.alphaMuted)
                                font: searchInput.font; text: "Search or paste YouTube URL..."
                            }

                            onTextChanged: {
                                root.searchQuery = text;
                                // Immediately invalidate any in-flight search
                                root._searchGen++;
                                if (text.length < 2) {
                                    // Clear results right away when query is too short
                                    searchDebounce.stop();
                                    searchResultModel.clear();
                                } else {
                                    searchDebounce.restart();
                                }
                            }
                            Keys.onEscapePressed: function(event) { closeProcess.running = true; event.accepted = true }
                        }
                    }
                }

                // --- Playlist Tracks Sub-Header ---
                Item {
                    width: parent.width
                    height: root.activeTab === "playlists" && root.playlistView === "tracks" ? 30 : 0
                    visible: root.activeTab === "playlists" && root.playlistView === "tracks"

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

                        // Now Playing button — scroll to current track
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

                // --- Status Text ---
                Text {
                    visible: root.activeTab === "playlists" && root.playlistView === "tracks"
                    text: root._loadingPlaylist ? "Loading " + root._trackTotal + " tracks..." : root._trackTotal + " tracks"
                    color: root._loadingPlaylist ? Theme.accent : Theme.fgAlpha(Config.alphaMuted)
                    font.family: Theme.fontFamily; font.pixelSize: 11
                }

                Text {
                    visible: root.activeTab === "playlists" && root.playlistView === "list"
                    text: playlistModel.count + " playlists"
                    color: Theme.fgAlpha(Config.alphaMuted); font.family: Theme.fontFamily; font.pixelSize: 11
                }

                Text {
                    visible: root.activeTab === "search" && searchResultModel.count > 0
                    text: searchResultModel.count + " results"
                    color: Theme.fgAlpha(Config.alphaMuted); font.family: Theme.fontFamily; font.pixelSize: 11
                }

                Text {
                    visible: root.activeTab === "search" && searchResultModel.count === 0 && root.searchQuery.length >= 2
                    text: searchProcess.running ? "Searching..." : "No results"
                    color: Theme.fgAlpha(Config.alphaMuted); font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                }

                Text {
                    visible: root.activeTab === "search" && searchResultModel.count === 0 && root.searchQuery.length < 2
                    text: "Type to search · Paste YouTube URLs"
                    color: Theme.fgAlpha(Config.alphaMuted); font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                }
            }

            // =============================================================
            // SCROLLABLE LIST AREA — fills space below header
            // =============================================================

            Item {
                id: listContainer
                anchors.top: rightHeader.bottom; anchors.topMargin: 4
                anchors.left: parent.left; anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.leftMargin: 16; anchors.rightMargin: 16
                anchors.bottomMargin: 16
                clip: true

                // --- Playlist list ---
                Column {
                    width: parent.width
                    visible: root.activeTab === "playlists" && root.playlistView === "list"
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

                // --- Playlist tracks (ListView with delegate recycling) ---
                ListView {
                    id: trackListView
                    anchors.fill: parent
                    visible: root.activeTab === "playlists" && root.playlistView === "tracks"
                    model: playlistTrackModel
                    spacing: 1; clip: true
                    reuseItems: true
                    interactive: false
                    boundsBehavior: Flickable.StopAtBounds

                    onContentYChanged: {
                        if (root._hasMore && !root._loadingMore && contentHeight > height) {
                            let d = contentHeight - (contentY + height);
                            if (d < 120) root.loadMoreTracks();
                        }
                    }

                    delegate: Item {
                        id: ptDel
                        width: ListView.view.width; height: 40
                        property bool isCurrent: model.uri === SystemState.mediaUri

                        Rectangle {
                            anchors.fill: parent; radius: 4
                            color: ptDel.isCurrent ? Theme.accentAlpha(Config.alphaActiveButton)
                                : (ptMa.containsMouse ? Theme.fgAlpha(Config.alphaHover) : "transparent")

                            Column {
                                anchors.left: parent.left; anchors.leftMargin: 6
                                anchors.right: ptDurText.left; anchors.rightMargin: 6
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

                            MouseArea {
                                id: ptMa; anchors.fill: parent; hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.playFromPlaylist(index, false)
                            }
                        }
                    }

                    footer: Item {
                        width: ListView.view ? ListView.view.width : 0
                        height: root._loadingMore ? 36 : 0
                        visible: root._loadingMore
                        Text { anchors.centerIn: parent; text: "Loading..."; color: Theme.fgAlpha(Config.alphaMuted); font.family: Theme.fontFamily; font.pixelSize: 11 }
                    }
                }

                // --- Search results (ListView with delegate recycling) ---
                ListView {
                    id: searchListView
                    anchors.fill: parent
                    visible: root.activeTab === "search" && searchResultModel.count > 0
                    model: searchResultModel
                    spacing: 1; clip: true
                    reuseItems: true
                    interactive: false
                    boundsBehavior: Flickable.StopAtBounds

                    delegate: Item {
                        id: srDel
                        width: ListView.view.width; height: 40
                        property bool isCurrent: model.uri === SystemState.mediaUri

                        Rectangle {
                            anchors.fill: parent; radius: 4
                            color: srDel.isCurrent ? Theme.accentAlpha(Config.alphaActiveButton)
                                : (srMa.containsMouse ? Theme.fgAlpha(Config.alphaHover) : "transparent")

                            // Source badge (YT)
                            Rectangle {
                                id: srSourceBadge
                                visible: (model.source || "") === "yt"
                                anchors.left: parent.left; anchors.leftMargin: 6
                                anchors.verticalCenter: parent.verticalCenter
                                width: visible ? 22 : 0; height: 14; radius: 3
                                color: Theme.red; opacity: 0.8

                                Text {
                                    anchors.centerIn: parent
                                    text: "YT"; color: "#ffffff"
                                    font.family: Theme.fontFamily; font.pixelSize: 8; font.weight: Font.Bold
                                }
                            }

                            Column {
                                anchors.left: srSourceBadge.visible ? srSourceBadge.right : parent.left
                                anchors.leftMargin: 6
                                anchors.right: srDurText.left; anchors.rightMargin: 6
                                anchors.verticalCenter: parent.verticalCenter; spacing: 1

                                Text {
                                    width: parent.width; elide: Text.ElideRight
                                    text: model.name || ""
                                    color: srDel.isCurrent ? Theme.accent : Theme.fg
                                    font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                                    font.weight: srDel.isCurrent ? Font.DemiBold : Font.Normal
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
                                id: srDurText
                                anchors.right: parent.right; anchors.rightMargin: 6
                                anchors.verticalCenter: parent.verticalCenter
                                text: root.formatTime(model.duration)
                                color: Theme.fgAlpha(Config.alphaMeta)
                                font.family: Theme.fontFamily; font.pixelSize: 11
                            }

                            MouseArea {
                                id: srMa; anchors.fill: parent; hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    playTrackProcess.command = ["bash", "-c",
                                        "python3 ~/.config/scripts/mopidy-helper.py play-track '" + model.uri + "'"];
                                    playTrackProcess.running = true;
                                }
                            }
                        }
                    }
                }

                // --- Kinetic scroll overlay (shared by both ListViews) ---
                property real _scrollVelocity: 0
                property real _lastScrollTime: 0

                Timer {
                    id: scrollTimer; interval: 16; repeat: true
                    running: Math.abs(listContainer._scrollVelocity) > 0.3
                    onTriggered: {
                        let now = Date.now();
                        let sinceInput = now - listContainer._lastScrollTime;

                        // Only coast when fingers are off (no input for 30ms)
                        if (sinceInput > 30) {
                            let lv = trackListView.visible ? trackListView : searchListView;
                            if (lv.visible && lv.contentHeight > lv.height) {
                                lv.contentY = Math.max(0,
                                    Math.min(lv.contentHeight - lv.height,
                                        lv.contentY + listContainer._scrollVelocity));
                            }
                            listContainer._scrollVelocity *= 0.975;
                        }
                        if (Math.abs(listContainer._scrollVelocity) < 0.3)
                            listContainer._scrollVelocity = 0;
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.NoButton
                    z: 5

                    onWheel: function(event) {
                        let delta = event.pixelDelta.y !== 0 ? event.pixelDelta.y : event.angleDelta.y;
                        let impulse = -delta * 2.5;
                        let now = Date.now();

                        // Direct scroll
                        let lv = trackListView.visible ? trackListView : searchListView;
                        if (lv.visible && lv.contentHeight > lv.height) {
                            lv.contentY = Math.max(0,
                                Math.min(lv.contentHeight - lv.height,
                                    lv.contentY + impulse));
                        }

                        // Blend velocity
                        listContainer._scrollVelocity = listContainer._scrollVelocity * 0.6 + impulse * 0.8;
                        listContainer._scrollVelocity = Math.max(-100, Math.min(100, listContainer._scrollVelocity));
                        listContainer._lastScrollTime = now;

                        event.accepted = true;
                    }
                }

                // Bottom fade
                Rectangle {
                    anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
                    height: 20; radius: 8; z: 10
                    visible: (trackListView.visible && trackListView.contentHeight > trackListView.height) ||
                             (searchListView.visible && searchListView.contentHeight > searchListView.height)
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: "transparent" }
                        GradientStop { position: 1.0; color: Theme.bgAlpha(Config.menuOpacity) }
                    }
                }
            }
        }

        // --- Footer ---
        Text {
            anchors.bottom: parent.bottom; anchors.bottomMargin: 6
            anchors.horizontalCenter: parent.horizontalCenter
            text: "Esc close"
            color: Theme.fgAlpha(Config.alphaMuted)
            font.family: Theme.fontFamily; font.pixelSize: 11
        }
    }
}
