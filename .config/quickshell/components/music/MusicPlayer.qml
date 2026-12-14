import QtQuick
import "../../globals"
import "../controls"

// Music player content, hosted by MusicMenu (overlay) or MusicWindow (a real
// window). Three columns: now playing | browse (Spotify / YouTube / Recent) |
// up next or lyrics. Each column collapses to a rail (one always stays open);
// focus mode lets now playing fill everything. All data comes from
// scripts/music-daemon.py through the Music singleton. Focus stays in the
// search box; handleKey() drives the lists.
Item {
    id: root

    property bool active: false                 // shown: load data, run visualizer
    property bool detached: false               // hosted by the real window

    signal closeRequested()
    signal detachRequested()
    signal attachRequested()

    // --- Column geometry ---
    readonly property real pad: Config.overlayPadding
    readonly property real sep: pad * 2 + 1               // gap + divider + gap
    readonly property real rail: 36
    readonly property real innerW: width - 2 * pad
    readonly property string flexCol: Music.colBrowse ? "browse" : (Music.colSide ? "side" : "now")
    function _fixed(name) {
        if (name === "now") return Music.colNow ? 288 : rail;
        if (name === "side") return Music.colSide ? 320 : rail;
        return Music.colBrowse ? 0 : rail;
    }
    readonly property real flexW: Math.max(160, innerW - 2 * sep
        - (flexCol === "now" ? 0 : _fixed("now"))
        - (flexCol === "browse" ? 0 : _fixed("browse"))
        - (flexCol === "side" ? 0 : _fixed("side")))
    readonly property real wNow: Music.focusMode ? innerW : (flexCol === "now" ? flexW : _fixed("now"))
    readonly property real wBrowse: flexCol === "browse" ? flexW : _fixed("browse")
    readonly property real wSide: flexCol === "side" ? flexW : _fixed("side")
    readonly property real xNow: pad
    readonly property real xBrowse: xNow + wNow + sep
    readonly property real xSide: xBrowse + wBrowse + sep

    // Collapsed column: a thin rail; click to open it again.
    component Rail: Rectangle {
        id: rl
        property string icon: ""
        property string tip: ""
        property string tipSide: "right"
        signal expand()
        anchors.fill: parent
        radius: Config.radiusControl
        color: rlMa.containsMouse ? Theme.fgAlpha(Config.alphaTrack) : Theme.fgAlpha(Config.alphaHover)
        Behavior on color { enabled: !SystemState.themeSwitching; ColorAnimation { duration: Config.animFast } }
        Column {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top; anchors.topMargin: 10; spacing: 8
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: rl.icon; color: rlMa.containsMouse ? Theme.accent : Theme.fgAlpha(Config.alphaSecondary)
                font.family: Theme.fontFamily; font.pixelSize: 16
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "󰅂"; color: Theme.fgAlpha(Config.alphaMuted)
                font.family: Theme.fontFamily; font.pixelSize: 13
            }
        }
        MouseArea { id: rlMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: rl.expand() }
        Tooltip { text: rl.tip; shown: rlMa.containsMouse; side: rl.tipSide; align: "start" }
    }

    component CollapseBtn: Rectangle {
        id: cb
        property string icon: "󰅁"
        property string tip: "Collapse"
        signal clicked()
        width: 28; height: Config.inputHeight; radius: Config.radiusControl
        visible: (Music.colNow + Music.colBrowse + Music.colSide) > 1
        color: cbMa.containsMouse ? Theme.fgAlpha(Config.alphaTrack) : "transparent"
        Text {
            anchors.centerIn: parent; text: cb.icon
            color: cbMa.containsMouse ? Theme.accent : Theme.fgAlpha(Config.alphaMeta)
            font.family: Theme.fontFamily; font.pixelSize: 14
        }
        MouseArea { id: cbMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: cb.clicked() }
        Tooltip { text: cb.tip; shown: cbMa.containsMouse; side: "below"; align: "end" }
    }

    MouseArea { anchors.fill: parent; onClicked: function(mouse) { searchInput.forceActiveFocus() } }

    property string tab: "spotify"              // "spotify" | "youtube" | "recent"
    property string sideTab: "queue"            // "queue" | "lyrics"
    property bool keyNav: false                 // show the keyboard selection

    // Search text per tab (the box shows the active tab's)
    property string spotifySearch: ""
    property string ytSearch: ""
    property string recentFilter: ""

    // Spotify browse state
    property string playlistView: "list"
    property string selectedUri: ""
    property string selectedName: ""
    property int trackTotal: 0
    property int trackOffset: 0
    property bool hasMore: false
    property bool loadingTracks: false
    property bool loadingPlaylists: false
    property bool spotifySearching: false
    property string spotifyError: ""

    property bool ytSearching: false
    property string ytError: ""
    property bool queueLoading: false
    property bool queueReorder: false
    property string resumeHint: ""

    property int _spotifyGen: 0
    property int _ytGen: 0

    // Open playlist filter
    property string playlistFilter: ""
    property bool filtering: false
    property int _filterGen: 0

    readonly property var tabs: [
        { label: "Spotify", value: "spotify", icon: "󰓇" },
        { label: "YouTube", value: "youtube", icon: "󰗃" },
        { label: "Recent", value: "recent", icon: "󰋚" }
    ]

    // =========================================================================
    // Models
    // =========================================================================

    ListModel { id: playlistModel }
    ListModel { id: trackModel }
    ListModel { id: spotifySearchModel }
    ListModel { id: filterModel }
    ListModel { id: pageModel }

    // Artist / album page + back stack (playlist -> artist -> album -> back -> back)
    property var navStack: []
    property string pageUri: ""
    property var pageInfo: ({})
    property var pageRows: []
    property bool pageLoading: false
    property string pageFilter: ""
    property int _pageGen: 0
    ListModel { id: ytSearchModel }
    ListModel { id: ytRecentModel }
    ListModel { id: recentModel }
    ListModel { id: queueModel }

    function fill(model, rows) {
        model.clear();
        rows = rows || [];
        for (let i = 0; i < rows.length; i++) model.append(rows[i]);
    }

    // =========================================================================
    // Loading
    // =========================================================================

    // shell.qml restores the panel after a QuickShell restart, so it can be
    // created already active: load from onCompleted too.
    property bool _complete: false
    onActiveChanged: { if (!_complete) return; if (active) shown(); else keyNav = false; }
    Component.onCompleted: { _complete = true; if (active) shown(); }

    function shown() {
        searchInput.forceActiveFocus();
        if (playlistModel.count === 0) loadPlaylists();
        loadQueue();
        loadRecent();
        Music.refresh();
    }

    Connections {
        target: SystemState
        function onMediaUriChanged() { if (root.active) queueRefresh.restart() }
    }
    Connections {
        target: Music
        function onRecentRevisionChanged() { if (root.active) root.loadRecent() }
        function onLibraryRevisionChanged() {
            // Liked Songs changed: refresh its count, and its list if open
            if (!root.active) return;
            root.loadPlaylists();
            if (root.selectedUri === "spotify:liked" && root.playlistView === "tracks") root.openPlaylist(root.selectedUri, root.selectedName, root.trackTotal, false);
        }
        function onErrorRevisionChanged() { toast.show(Music.lastError) }
    }
    Timer { id: queueRefresh; interval: 400; onTriggered: root.loadQueue() }

    function loadPlaylists() {
        loadingPlaylists = true; spotifyError = "";
        Music.request("playlists", {}, function(d, err) {
            root.loadingPlaylists = false;
            if (err) { root.spotifyError = err; return; }
            root.fill(playlistModel, d);
        });
    }

    function _snapshot() {
        return playlistView === "tracks"
            ? { view: "tracks", uri: selectedUri, name: selectedName, total: trackTotal }
            : { view: playlistView, uri: pageUri, name: pageInfo.name || "", total: 0 };
    }
    function _push(push) {
        if (push && playlistView !== "list") navStack = navStack.concat([_snapshot()]);
    }

    function openPlaylist(uri, name, total, push) {
        _push(push !== false);
        selectedUri = uri; selectedName = name; trackTotal = total;
        playlistView = "tracks";
        trackOffset = 0; hasMore = false;
        trackModel.clear();
        playlistFilter = ""; filterModel.clear();
        searchInput.text = "";                  // the box now filters this playlist
        loadTracks();
    }

    // Back one level: previous page, else your playlists (search text comes back)
    function backToList() {
        if (navStack.length) {
            let snap = navStack[navStack.length - 1];
            navStack = navStack.slice(0, -1);
            if (snap.view === "tracks") openPlaylist(snap.uri, snap.name, snap.total, false);
            else openPage(snap.view, snap.uri, snap.name, false);
            return;
        }
        playlistView = "list";
        playlistFilter = ""; filterModel.clear();
        searchInput.text = spotifySearch;       // global search comes back
    }

    function openPage(kind, uri, name, push) {
        _push(push !== false);
        let gen = ++_pageGen;
        playlistView = kind; pageUri = uri;
        pageInfo = { name: name || "", image: "", subtitle: "" };
        pageRows = []; pageModel.clear(); pageFilter = ""; pageLoading = true;
        searchInput.text = "";                  // the box now filters this page
        let row = (r, section) => ({
            kind: r.kind || "track", name: r.name || "", uri: r.uri || "", tag: r.tag || "",
            subtitle: r.subtitle || "", image: r.image || "", artist: r.artist || "",
            album: r.album || "", duration: r.duration || 0, source: "spotify",
            total: r.total || 0, position: r.position || 0, section: section });
        if (kind === "artist") {
            Music.request("artist_page", { uri: uri }, function(d, err) {
                if (gen !== root._pageGen) return;
                root.pageLoading = false;
                if (err) { toast.show(err); return; }
                root.pageInfo = { name: d.artist.name, image: d.artist.image, subtitle: "Artist" };
                root.pageRows = d.tracks.map(t => row(t, "Popular"))
                    .concat(d.releases.map(r => row(r, "Albums, singles & EPs")));
                root.applyPageFilter();
            });
        } else {
            Music.request("album_page", { uri: uri }, function(d, err) {
                if (gen !== root._pageGen) return;
                root.pageLoading = false;
                if (err) { toast.show(err); return; }
                let a = d.album;
                root.pageInfo = { name: a.name, image: a.image, artistUri: a.artist_uri, artistName: a.artist,
                    subtitle: [a.tag, a.artist_uri ? "%ARTIST%" : a.artist, a.year]
                              .filter(x => x).join(" · ") };
                root.pageRows = d.tracks.map(t => row(t, ""));
                root.applyPageFilter();
            });
        }
    }

    function applyPageFilter() {
        let words = pageFilter.toLowerCase().split(/\s+/).filter(w => w);
        let rows = pageRows.filter(r => {
            let hay = (r.name + " " + r.artist + " " + r.subtitle).toLowerCase();
            return words.every(w => hay.includes(w));
        });
        fill(pageModel, rows);
    }

    // Artist page: songs play as a list (the top 20 from the one clicked)
    function playFromPage(i) {
        let r = pageModel.get(i);
        if (r.kind !== "track") { Music.playContext(r.uri, "", 0, false, 0); return; }
        if (playlistView === "album") { Music.playContext(pageUri, r.uri, r.position, false, 0); return; }
        let uris = pageRows.filter(x => x.kind === "track").map(x => x.uri);
        Music.playUris(uris, Math.max(0, uris.indexOf(r.uri)));
    }

    function playResult(i) {
        let r = spotifySearchModel.get(i);
        if (r.kind === "track") Music.play(r.uri);
        else Music.playContext(r.uri, "", 0, false, 0);
    }

    function openResult(row) {
        if (row.kind === "playlist") openPlaylist(row.uri, row.name, row.total || 0);
        else if (row.kind === "artist" || row.kind === "album") openPage(row.kind, row.uri, row.name);
    }

    Connections {
        target: Music
        // Artist / album names under the cover
        function onOpenPage(kind, uri, name) {
            if (!root.active) return;
            Music.focusMode = false;
            if (!Music.colBrowse) Music.toggleColumn("browse");
            root.tab = "spotify";
            root.openPage(kind, uri, name);
        }
    }

    function loadTracks() {
        if (loadingTracks && trackOffset > 0) return;
        let uri = selectedUri, offset = trackOffset;
        loadingTracks = true;
        Music.request("playlist_tracks", { uri: uri, offset: offset, limit: 50 }, function(d, err) {
            if (root.selectedUri !== uri) return;            // another playlist opened meanwhile
            root.loadingTracks = false;
            if (err) { toast.show(err); return; }
            if (offset === 0) trackModel.clear();
            for (let i = 0; i < d.tracks.length; i++) trackModel.append(d.tracks[i]);
            root.trackTotal = d.total;
            root.trackOffset = offset + 50;
            root.hasMore = d.has_more;
        });
    }

    function loadMore() { if (hasMore && !loadingTracks) loadTracks() }

    function loadQueue() {
        queueLoading = true;
        Music.request("queue", { limit: 50 }, function(d, err) {
            root.queueLoading = false;
            if (err || !d) return;
            root.fill(queueModel, d.tracks);
            root.queueReorder = !!d.reorder;
            queuePanel.scrollToCurrent();
        });
    }

    function loadRecent() {
        Music.request("recent", { limit: 200 }, function(d, err) {
            if (err || !d) return;
            let all = [], yt = [];
            let q = root.recentFilter.toLowerCase();
            for (let i = 0; i < d.length; i++) {
                let r = { name: d[i].name || "", artist: d[i].artist || "", uri: d[i].uri || "",
                          image: d[i].image || "", ts: d[i].ts || 0 };
                if (r.uri.startsWith("yt:")) yt.push(r);
                if (!q || r.name.toLowerCase().includes(q) || r.artist.toLowerCase().includes(q)) all.push(r);
            }
            root.fill(recentModel, all);
            root.fill(ytRecentModel, yt.slice(0, 50));
            root.resumeHint = d.length ? d[0].name : "";
        });
    }

    // --- Search (debounced; generation guards drop stale answers) ---
    Timer {
        id: spotifyDebounce; interval: 400
        onTriggered: {
            let gen = ++root._spotifyGen, q = root.spotifySearch;
            root.spotifySearching = true;
            Music.request("search", { query: q }, function(d, err) {
                if (gen !== root._spotifyGen) return;
                root.spotifySearching = false;
                root.spotifyError = err || "";
                root.fill(spotifySearchModel, err ? [] : d);
            });
        }
    }
    Timer {
        id: filterDebounce; interval: 150
        onTriggered: {
            let gen = ++root._filterGen, q = root.playlistFilter, uri = root.selectedUri;
            root.filtering = true;
            Music.request("playlist_filter", { uri: uri, query: q }, function(d, err) {
                if (gen !== root._filterGen) return;
                root.filtering = false;
                if (err) { toast.show(err); return; }
                root.fill(filterModel, d);
            });
        }
    }
    Timer {
        id: ytDebounce; interval: 500
        onTriggered: {
            let gen = ++root._ytGen, q = root.ytSearch;
            root.ytSearching = true;
            Music.request("yt_search", { query: q }, function(d, err) {
                if (gen !== root._ytGen) return;
                root.ytSearching = false;
                root.ytError = err || "";
                root.fill(ytSearchModel, err ? [] : d);
            });
        }
    }

    function searchEdited(text) {
        if (tab === "spotify" && (playlistView === "artist" || playlistView === "album")) {
            pageFilter = text;
            applyPageFilter();
        } else if (tab === "spotify" && playlistView === "tracks") {
            playlistFilter = text; _filterGen++;
            if (text === "") { filterDebounce.stop(); filterModel.clear(); filtering = false; }
            else { filtering = true; filterDebounce.restart(); }
        } else if (tab === "spotify") {
            if (text === spotifySearch && spotifySearchModel.count > 0) return;   // restored text
            spotifySearch = text; _spotifyGen++;
            if (text.length < 2) { spotifyDebounce.stop(); spotifySearchModel.clear(); spotifySearching = false; }
            else { spotifySearching = true; spotifyDebounce.restart(); }
        } else if (tab === "youtube") {
            ytSearch = text; _ytGen++;
            if (text.length < 2) { ytDebounce.stop(); ytSearchModel.clear(); ytSearching = false; }
            else { ytSearching = true; ytDebounce.restart(); }
        } else {
            recentFilter = text;
            loadRecent();
        }
    }

    onTabChanged: {
        searchInput.text = tab === "spotify" ? (playlistView === "tracks" ? playlistFilter
                                                : playlistView === "list" ? spotifySearch : pageFilter)
                         : tab === "youtube" ? ytSearch : recentFilter;
        searchInput.forceActiveFocus();
    }

    // =========================================================================
    // Actions
    // =========================================================================

    function queueTrack(uri) {
        Music.request("queue_add", { uri: uri }, function(d, err) {
            if (err) { toast.show(err); return; }
            toast.show("Added to queue", true);
            root.loadQueue();
        });
    }

    // =========================================================================
    // Keyboard
    // =========================================================================

    function browser() {
        return tab === "spotify" ? spotifyBrowser : tab === "youtube" ? ytBrowser : recentBrowser;
    }

    function moveSelection(delta) {
        let lv = browser().activeListView();
        if (!lv || lv.count === 0) return;
        // First key press shows the selection on the first row instead of moving it.
        let cur = keyNav ? lv.currentIndex : -1;
        keyNav = true;
        let i = cur < 0 ? (delta >= 0 ? 0 : lv.count - 1)
              : Math.max(0, Math.min(lv.count - 1, cur + delta));
        lv.currentIndex = i;
        lv.positionViewAtIndex(i, ListView.Contain);
        if (tab === "spotify" && playlistView === "tracks" && !playlistFilter && i > lv.count - 8) loadMore();
    }

    function back() {
        if (searchInput.text !== "") { searchInput.text = ""; return true; }
        if (tab === "spotify" && playlistView !== "list") { backToList(); return true; }
        return false;
    }

    function cycleTab(delta) {
        let i = tabs.findIndex(t => t.value === tab);
        tab = tabs[(i + delta + tabs.length) % tabs.length].value;
    }

    function handleKey(e) {
        let ctrl = e.modifiers & Qt.ControlModifier;
        let shift = e.modifiers & Qt.ShiftModifier;
        let alt = e.modifiers & Qt.AltModifier;
        if (ctrl) {
            switch (e.key) {
                case Qt.Key_Space: Music.toggle(); break;
                case Qt.Key_Left: Music.prev(); break;
                case Qt.Key_Right: Music.next(); break;
                case Qt.Key_Up: Music.setVolume(Math.min(100, Music.volume + 5)); break;
                case Qt.Key_Down: Music.setVolume(Math.max(0, Music.volume - 5)); break;
                case Qt.Key_L: sideTab = sideTab === "queue" ? "lyrics" : "queue"; if (!Music.colSide) Music.toggleColumn("side"); break;
                case Qt.Key_F: Music.focusMode = !Music.focusMode; break;
                case Qt.Key_H: Music.toggleLike(); break;
                case Qt.Key_D: nowPlaying.openDevices(); break;
                case Qt.Key_S: Music.shuffle(); break;
                case Qt.Key_R: Music.repeat(); break;
                default: return;
            }
            e.accepted = true; return;
        }
        if (alt && (e.key === Qt.Key_Left || e.key === Qt.Key_Right)) {
            if (SystemState.mediaDuration > 0)
                Music.seek(Math.max(0, Math.min(SystemState.mediaDuration,
                    Music.positionMs / 1000 + (e.key === Qt.Key_Left ? -10 : 10))));
            e.accepted = true; return;
        }
        switch (e.key) {
            case Qt.Key_Down: moveSelection(1); break;
            case Qt.Key_Up: moveSelection(-1); break;
            case Qt.Key_PageDown: moveSelection(10); break;
            case Qt.Key_PageUp: moveSelection(-10); break;
            case Qt.Key_Return: case Qt.Key_Enter:
                if (!keyNav) moveSelection(0);            // Enter right after typing: first row
                browser().activateCurrent(shift);
                break;
            case Qt.Key_Tab: cycleTab(1); break;
            case Qt.Key_Backtab: cycleTab(-1); break;
            case Qt.Key_Escape:
                if (!back() && !root.detached) root.closeRequested();
                break;
            case Qt.Key_Backspace:
                if (searchInput.text !== "" || !back()) return;
                break;
            default: return;
        }
        e.accepted = true;
    }

    // =================================================================
    // LEFT — now playing
    // =================================================================

    Item {
        id: nowCol
        x: root.xNow; width: root.wNow
        anchors.top: parent.top; anchors.bottom: footer.top
        anchors.topMargin: Config.overlayPadding; anchors.bottomMargin: Config.gapBlock
        Behavior on width { NumberAnimation { duration: Config.animNormal; easing.type: Easing.OutQuint } }

        NowPlaying {
            id: nowPlaying
            anchors.fill: parent
            visible: Music.colNow || Music.focusMode
            resumeHint: root.resumeHint
            active: root.active && visible
            detached: root.detached
            canCollapse: (Music.colNow + Music.colBrowse + Music.colSide) > 1
            onCollapse: Music.toggleColumn("now")
            onToggleFocus: Music.focusMode = !Music.focusMode
            onToggleDetach: root.detached ? root.attachRequested() : root.detachRequested()
        }
        Rail { visible: !Music.colNow && !Music.focusMode; icon: "󰎈"; tip: "Now playing"; onExpand: Music.toggleColumn("now") }
    }

    Rectangle {
        id: leftDivider
        visible: !Music.focusMode
        x: root.xNow + root.wNow + Config.overlayPadding
        anchors.top: parent.top; anchors.topMargin: Config.overlayPadding
        anchors.bottom: footer.top; anchors.bottomMargin: Config.gapBlock
        width: 1; color: Theme.fgAlpha(Config.alphaSeparator)
    }

    // =================================================================
    // RIGHT — queue / lyrics
    // =================================================================

    Item {
        id: sideCol
        visible: !Music.focusMode
        x: root.xSide; width: root.wSide
        anchors.top: parent.top; anchors.bottom: footer.top
        anchors.topMargin: Config.overlayPadding; anchors.bottomMargin: Config.gapBlock
        Behavior on width { NumberAnimation { duration: Config.animNormal; easing.type: Easing.OutQuint } }

        Rail { visible: !Music.colSide; icon: root.sideTab === "lyrics" ? "󰍬" : "󰲸"; tip: root.sideTab === "lyrics" ? "Lyrics" : "Up next"; tipSide: "left"; onExpand: Music.toggleColumn("side") }

    Item {
        id: side
        anchors.fill: parent
        visible: Music.colSide

        CollapseBtn {
            id: sideCollapse
            anchors.right: parent.right; anchors.top: parent.top
            icon: "󰅂"
            onClicked: Music.toggleColumn("side")
        }

        Row {
            id: sideTabs
            anchors.top: parent.top; anchors.left: parent.left
            anchors.right: sideCollapse.left; anchors.rightMargin: 4; spacing: 4
            Repeater {
                model: [{ label: "Up next", value: "queue", icon: "󰲸" }, { label: "Lyrics", value: "lyrics", icon: "󰍬" }]
                Rectangle {
                    required property var modelData
                    width: (sideTabs.width - 4) / 2; height: Config.inputHeight; radius: Config.radiusControl
                    property bool sel: root.sideTab === modelData.value
                    color: sel ? Theme.accentAlpha(Config.alphaActiveButton) : (stMa.containsMouse ? Theme.fgAlpha(Config.alphaTrack) : Theme.fgAlpha(Config.alphaHover))
                    border.color: sel ? Theme.accent : "transparent"; border.width: 1
                    Row {
                        anchors.centerIn: parent; spacing: 6
                        Text { text: modelData.icon; color: parent.parent.sel ? Theme.accent : Theme.fgAlpha(Config.alphaSecondary); font.family: Theme.fontFamily; font.pixelSize: 14; anchors.verticalCenter: parent.verticalCenter }
                        Text {
                            text: modelData.label
                            color: parent.parent.sel ? Theme.accent : Theme.fg
                            font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                            font.weight: parent.parent.sel ? Font.DemiBold : Font.Normal
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }
                    MouseArea { id: stMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.sideTab = modelData.value }
                    Behavior on color { enabled: !SystemState.themeSwitching; ColorAnimation { duration: Config.animFast } }
                }
            }
        }

        Text {
            id: reorderHint
            anchors.top: sideTabs.bottom; anchors.topMargin: Config.gapBlock
            visible: root.sideTab === "queue" && queueModel.count > 0 && root.queueReorder
            height: visible ? 16 : 0
            text: "Drag 󰇙 to reorder"
            color: Theme.fgAlpha(Config.alphaMuted)
            font.family: Theme.fontFamily; font.pixelSize: Config.textMeta
        }

        QueuePanel {
            id: queuePanel
            anchors.top: reorderHint.bottom; anchors.topMargin: Config.gapItem
            anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
            visible: root.sideTab === "queue"
            model: queueModel
            reorderable: root.queueReorder
            loading: root.queueLoading
            onPlayPosition: function(position, uri) {
                Music.request("queue_play", { position: position, uri: uri }, function(d, err) {
                    if (err) toast.show(err);
                });
            }
            onMoveEntry: function(from, to) {
                Music.request("queue_move", { frm: from, to: to }, function(d, err) {
                    if (err) toast.show(err);
                    root.loadQueue();
                });
            }
        }

        LyricsView {
            anchors.top: sideTabs.bottom; anchors.topMargin: Config.gapBlock
            anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
            visible: root.sideTab === "lyrics"
            active: root.active && side.visible && visible
        }
    }
    }

    Rectangle {
        id: rightDivider
        visible: !Music.focusMode
        x: root.xSide - Config.overlayPadding - 1
        anchors.top: parent.top; anchors.topMargin: Config.overlayPadding
        anchors.bottom: footer.top; anchors.bottomMargin: Config.gapBlock
        width: 1; color: Theme.fgAlpha(Config.alphaSeparator)
    }

    // =================================================================
    // MIDDLE — browse
    // =================================================================

    Item {
        id: browseCol
        visible: !Music.focusMode
        x: root.xBrowse; width: root.wBrowse
        anchors.top: parent.top; anchors.bottom: footer.top
        anchors.topMargin: Config.overlayPadding; anchors.bottomMargin: Config.gapBlock
        Behavior on width { NumberAnimation { duration: Config.animNormal; easing.type: Easing.OutQuint } }

        Rail { visible: !Music.colBrowse; icon: "󰍉"; tip: "Browse"; onExpand: Music.toggleColumn("browse") }

    Item {
        id: middle
        anchors.fill: parent
        visible: Music.colBrowse

        CollapseBtn {
            id: browseCollapse
            anchors.right: parent.right; anchors.top: parent.top
            icon: "󰅁"
            onClicked: Music.toggleColumn("browse")
        }

        Row {
            id: tabRow
            anchors.top: parent.top; anchors.left: parent.left
            anchors.right: browseCollapse.left; anchors.rightMargin: 4; spacing: 4
            Repeater {
                model: root.tabs
                Rectangle {
                    required property var modelData
                    width: (tabRow.width - 8) / 3; height: Config.inputHeight; radius: Config.radiusControl
                    property bool sel: root.tab === modelData.value
                    color: sel ? Theme.accentAlpha(Config.alphaActiveButton) : (tMa.containsMouse ? Theme.fgAlpha(Config.alphaTrack) : Theme.fgAlpha(Config.alphaHover))
                    border.color: sel ? Theme.accent : "transparent"; border.width: 1
                    Row {
                        anchors.centerIn: parent; spacing: 6
                        Text {
                            text: modelData.icon; anchors.verticalCenter: parent.verticalCenter
                            color: modelData.value === "spotify" ? Theme.green : modelData.value === "youtube" ? Theme.red : (parent.parent.sel ? Theme.accent : Theme.fgAlpha(Config.alphaSecondary))
                            font.family: Theme.fontFamily; font.pixelSize: 14
                        }
                        Text {
                            text: modelData.label; anchors.verticalCenter: parent.verticalCenter
                            color: parent.parent.sel ? Theme.accent : Theme.fg
                            font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                            font.weight: parent.parent.sel ? Font.DemiBold : Font.Normal
                        }
                    }
                    MouseArea { id: tMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.tab = modelData.value }
                    Behavior on color { enabled: !SystemState.themeSwitching; ColorAnimation { duration: Config.animFast } }
                }
            }
        }

        // Search
        Rectangle {
            id: searchBox
            anchors.top: tabRow.bottom; anchors.topMargin: Config.gapItem
            width: parent.width; height: Config.inputHeight; radius: Config.radiusControl; clip: true
            color: Theme.fgAlpha(Config.alphaHover)
            border.color: searchInput.activeFocus ? Theme.accent : Theme.fgAlpha(Config.alphaBorder)
            border.width: searchInput.activeFocus ? 2 : 1
            Behavior on border.color { enabled: !SystemState.themeSwitching; ColorAnimation { duration: Config.animFast } }

            Text {
                id: searchIcon
                anchors.left: parent.left; anchors.leftMargin: 12; anchors.verticalCenter: parent.verticalCenter
                font.family: Theme.fontFamily; font.pixelSize: 15
                color: Theme.fgAlpha(Config.alphaMeta); text: "󰍉"
            }
            TextInput {
                id: searchInput
                anchors.left: searchIcon.right; anchors.leftMargin: 8
                anchors.right: clearBtn.left; anchors.rightMargin: 6
                anchors.verticalCenter: parent.verticalCenter
                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                color: Theme.fg; selectionColor: Theme.accent; selectedTextColor: Theme.bg; clip: true
                focus: true
                Text {
                    anchors.verticalCenter: parent.verticalCenter; visible: !searchInput.text
                    color: Theme.fgAlpha(Config.alphaMuted); font: searchInput.font
                    text: root.tab === "spotify"
                          ? (root.playlistView === "tracks" ? "Filter " + root.selectedName + "…"
                             : root.playlistView === "list" ? "Search Spotify…"
                             : "Filter " + (root.pageInfo.name || "") + "…")
                        : root.tab === "youtube" ? "Search YouTube or paste a link…" : "Filter recently played…"
                }
                onTextChanged: root.searchEdited(text)
                Keys.onPressed: function(event) { root.handleKey(event) }
            }
            Text {
                id: clearBtn
                anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter
                visible: searchInput.text !== ""
                text: "󰅖"; color: clrMa.containsMouse ? Theme.accent : Theme.fgAlpha(Config.alphaMeta)
                font.family: Theme.fontFamily; font.pixelSize: 14
                MouseArea { id: clrMa; anchors.fill: parent; anchors.margins: -4; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: searchInput.text = "" }
            }
        }

        Item {
            id: browserArea
            anchors.top: searchBox.bottom; anchors.topMargin: Config.gapBlock
            anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
            clip: true

            SpotifyBrowser {
                id: spotifyBrowser
                anchors.fill: parent
                visible: root.tab === "spotify"
                playlistModel: playlistModel
                trackModel: trackModel
                searchModel: spotifySearchModel
                filterModel: filterModel
                pageModel: pageModel
                pageInfo: root.pageInfo
                pageLoading: root.pageLoading
                filterQuery: root.playlistFilter
                filtering: root.filtering
                searchQuery: root.spotifySearch
                playlistView: root.playlistView
                selectedName: root.selectedName
                trackTotal: root.trackTotal
                loadingPlaylists: root.loadingPlaylists
                loadingTracks: root.loadingTracks
                searching: root.spotifySearching
                hasMore: root.hasMore
                error: root.spotifyError
                selectionVisible: root.keyNav

                onSearchPlay: function(i) { root.playResult(i) }
                onSearchOpen: function(i) { root.openResult(spotifySearchModel.get(i)) }
                onSearchQueue: function(i) { root.queueTrack(spotifySearchModel.get(i).uri) }
                onPagePlay: function(i) { root.playFromPage(i) }
                onPageOpen: function(i) { let r = pageModel.get(i); root.openPage(r.kind, r.uri, r.name) }
                onPageQueue: function(i) { root.queueTrack(pageModel.get(i).uri) }
                onOpenArtist: function(uri, name) { root.openPage("artist", uri, name) }
                onPlayInPlaylist: function(uri, position) { Music.playContext(root.selectedUri, uri, position, false, 0) }
                onQueueTrack: function(uri) { root.queueTrack(uri) }
                onOpenPlaylist: function(uri, name, total) { root.openPlaylist(uri, name, total) }
                onBackToList: root.backToList()
                onLoadMore: root.loadMore()
                onPlayAll: function(shuffle) {
                    if (root.playlistView === "tracks") Music.playContext(root.selectedUri, "", 0, shuffle, root.trackTotal);
                    else if (root.playlistView === "album") Music.playContext(root.pageUri, "", 0, shuffle, root.pageRows.length);
                    else if (shuffle) Music.playContext(root.pageUri, "", 0, true, 0);      // artist: Spotify shuffles them
                    else Music.playUris(root.pageRows.filter(x => x.kind === "track").map(x => x.uri), 0);
                }
            }

            TrackList {
                id: ytBrowser
                anchors.fill: parent
                visible: root.tab === "youtube"
                model: root.ytSearch.length >= 2 ? ytSearchModel : ytRecentModel
                selectionVisible: root.keyNav
                statusIsError: root.ytError !== ""
                statusText: {
                    if (root.ytError) return root.ytError;
                    if (root.ytSearch.length >= 2)
                        return root.ytSearching ? "Searching…" : (ytSearchModel.count ? "" : "No results");
                    return ytRecentModel.count ? "Played recently" : "";
                }
                emptyText: root.ytSearch.length >= 2 ? "" : "Search YouTube, or paste a video link"
                onPlayTrack: function(uri) { Music.play(uri) }
                onQueueTrack: function(uri) { root.queueTrack(uri) }
            }

            TrackList {
                id: recentBrowser
                anchors.fill: parent
                visible: root.tab === "recent"
                model: recentModel
                metaMode: "ago"
                selectionVisible: root.keyNav
                statusText: ""
                emptyText: root.recentFilter ? "Nothing matches" : "Tracks you play show up here"
                onPlayTrack: function(uri) { Music.play(uri) }
                onQueueTrack: function(uri) { root.queueTrack(uri) }
            }

            KineticScrollOverlay {
                anchors.fill: parent; z: 5
                targetProvider: function() { return root.browser().activeListView() }
            }

            Rectangle {
                anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
                height: 24; z: 10
                visible: {
                    let lv = root.browser().activeListView();
                    return lv && lv.visible && lv.contentHeight > lv.height && !lv.atYEnd;
                }
                gradient: Gradient {
                    GradientStop { position: 0.0; color: "transparent" }
                    GradientStop { position: 1.0; color: Theme.bgAlpha(Config.menuOpacity) }
                }
            }
        }
    }
    }

    PanelFooter {
        id: footer
        width: Math.min(implicitWidth, parent.width - 2 * Config.overlayPadding)
        elide: Text.ElideRight
        text: "↑↓ select  ·  ⏎ play  ·  ⇧⏎ queue  ·  Tab source  ·  Ctrl Space pause  ·  Ctrl ←→ track  ·  "
            + "Ctrl ↑↓ volume  ·  Ctrl L lyrics  ·  Ctrl H like  ·  Ctrl F focus  ·  Esc back"
    }

    // =================================================================
    // Toast — errors and confirmations
    // =================================================================

    Rectangle {
        id: toast
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: footer.top; anchors.bottomMargin: Config.gapBlock
        width: Math.min(toastText.implicitWidth + 32, parent.width - 80); height: 34; radius: 17
        color: Theme.bgAlpha(1.0)
        border.color: toast.good ? Theme.accent : Theme.red; border.width: 1
        opacity: 0; visible: opacity > 0; z: 50
        property bool good: false

        function show(msg, good) {
            if (!msg || !root.active) return;
            toastText.text = msg; toast.good = !!good;
            opacity = 1; toastTimer.restart();
        }

        Text {
            id: toastText; anchors.centerIn: parent
            width: Math.min(implicitWidth, parent.width - 32); elide: Text.ElideRight
            color: toast.good ? Theme.accent : Theme.red
            font.family: Theme.fontFamily; font.pixelSize: Config.textSmall
        }
        Timer { id: toastTimer; interval: 3500; onTriggered: toast.opacity = 0 }
        Behavior on opacity { NumberAnimation { duration: Config.animNormal } }
    }
}
