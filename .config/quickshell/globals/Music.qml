pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Bridge to scripts/music-daemon.py: one long-running process, JSON lines.
//
//   Music.request("playlists", {}, function(data, error) { ... })
//   Music.toggle(), Music.play(uri), Music.setVolume(60), ...
//
// The daemon pushes a status event on every player change; it lands in
// SystemState.media* (what the bar reads) and in the extra state below.
Singleton {
    id: root

    // --- State beyond SystemState.media* ---
    property string source: ""                  // "spotify" | "yt" | ""
    property string deviceName: "This computer"
    property bool deviceRemote: false
    property int volume: 80
    property bool canReorder: false             // YouTube queue (mpv) only
    property real positionMs: 0                 // ticking clock, for seek bar + lyrics
    property int recentRevision: 0              // bumps when the history changes
    property int libraryRevision: 0             // bumps when a track is liked / unliked
    property var liked: null                    // current track: true / false / null (unknown, YouTube)
    property var links: null                    // current track: { artists: [{name, uri}], album: {name, uri} }
    property bool musicSink: false              // "Music" PipeWire output present

    // Visualizer style, saved by the daemon (prefs.json); click a visualizer to cycle.
    readonly property var visStyles: ["bars", "mirror", "wave", "ring"]
    property string visStyle: "bars"
    function cycleVis() {
        visStyle = visStyles[(visStyles.indexOf(visStyle) + 1) % visStyles.length];
        request("set_pref", { key: "vis_style", value: visStyle });
    }

    // Artist / album pages: the player (overlay or window) opens them in its browse column.
    signal openPage(string kind, string uri, string name)

    // Panel layout, shared by the overlay and the detached window.
    // At least one column stays open; focus = now playing fills the panel.
    property bool colNow: true
    property bool colBrowse: true
    property bool colSide: true
    property bool focusMode: false

    function toggleColumn(name) {
        let open = { now: colNow, browse: colBrowse, side: colSide };
        if (open[name] && (colNow + colBrowse + colSide) === 1) return;   // keep one open
        if (name === "now") colNow = !colNow;
        else if (name === "browse") colBrowse = !colBrowse;
        else colSide = !colSide;
    }
    property string lastError: ""               // last failed fire-and-forget command
    property int errorRevision: 0

    property real _posBase: 0
    property real _posAt: 0
    property real _volumeHoldUntil: 0           // ignore pushed volume while dragging
    property var _pending: ({})
    property int _nextId: 1
    property var _outbox: []
    property bool _ready: false                 // daemon started; stdin writable

    // =========================================================================
    // Requests
    // =========================================================================

    // cb(data, error): error is "" on success. Without cb, a failure is shown
    // through lastError.
    function request(cmd, args, cb) {
        let id = _nextId++;
        _pending[id] = cb || null;
        let line = JSON.stringify({ id: id, cmd: cmd, args: args || {} }) + "\n";
        if (_ready) daemon.write(line);
        else { _outbox.push(line); daemon.running = true; }
        return id;
    }

    function refresh()           { request("status", {}, function(d) { if (d) root._applyStatus(d) }) }
    function toggle()            { request("toggle") }
    function next()              { request("next") }
    function prev()              { request("prev") }
    function shuffle()           { request("shuffle") }
    function toggleLike() {
        if (source !== "spotify" || !SystemState.mediaUri.startsWith("spotify:track:")) return;
        liked = liked === true ? false : true;          // optimistic; status confirms
        request("like", { uri: SystemState.mediaUri, on: liked });
    }
    function repeat()            { request("repeat") }
    function seek(seconds) {
        _setPosition(seconds * 1000);
        request("seek", { seconds: seconds });
    }
    function setVolume(v) {
        volume = v;
        _volumeHoldUntil = Date.now() + 1000;
        request("set_volume", { v: v });
    }
    // Spotify Connect switch. The button changes at once; the daemon keeps
    // showing the picked device until Spotify's API agrees.
    function transfer(deviceId, name, isLocal, cb) {
        let before = { name: deviceName, remote: deviceRemote };
        deviceName = isLocal ? "This computer" : name;
        deviceRemote = !isLocal;
        request("transfer", { device_id: deviceId }, function(d, err) {
            if (err) { deviceName = before.name; deviceRemote = before.remote; lastError = err; errorRevision++; }
            if (cb) cb(d, err);
        });
    }
    function play(uri) {
        SystemState.mediaLoading = true;        // instant feedback; status clears it
        request("play", { uri: uri });
    }
    function playUris(uris, index) {
        SystemState.mediaLoading = true;
        request("play_uris", { uris: uris, index: index || 0 });
    }
    function playContext(context, trackUri, index, shuffle, total) {
        SystemState.mediaLoading = true;
        request("play_context", { context: context, track_uri: trackUri || null,
                                  index: index || 0, shuffle: !!shuffle, total: total || 0 });
    }

    // Play by name (agent / voice: "play feliz navidad"). Spotify search, best
    // result first (track, album, playlist or artist); YouTube when Spotify
    // finds nothing or fails. Progress in queryStatus, read over IPC.
    property string queryStatus: ""
    function playQuery(query) {
        queryStatus = "searching: " + query;
        SystemState.mediaLoading = true;
        request("search", { query: query }, function(rows, err) {
            if (rows && rows.length) { _playRow(rows[0], "Spotify"); return; }
            request("yt_search", { query: query }, function(yrows, yerr) {
                if (yrows && yrows.length) { _playRow(yrows[0], "YouTube"); return; }
                SystemState.mediaLoading = false;
                queryStatus = "error: nothing found for '" + query + "'"
                    + (err ? " (Spotify: " + err + ")" : "") + (yerr ? " (YouTube: " + yerr + ")" : "");
            });
        });
    }
    function _playRow(r, via) {
        if (!r.kind || r.kind === "track") play(r.uri);
        else playContext(r.uri, "", 0, false, 0);
        queryStatus = "playing " + (r.kind || "track") + ": " + r.name
            + (r.artist ? " by " + r.artist : "") + " (" + via + ")";
    }

    // =========================================================================
    // Daemon
    // =========================================================================

    function _setPosition(ms) {
        _posBase = ms; _posAt = Date.now(); positionMs = ms;
        SystemState.mediaPosition = Math.floor(ms / 1000);
    }

    function _applyStatus(d) {
        SystemState.mediaState = d.state || "stopped";
        SystemState.mediaTitle = d.title || "";
        SystemState.mediaArtist = d.artist || "";
        SystemState.mediaAlbum = d.album || "";
        SystemState.mediaArtUrl = d.art_url || "";
        SystemState.mediaUri = d.uri || "";
        SystemState.mediaDuration = Math.round(d.duration || 0);
        SystemState.mediaShuffle = !!d.shuffle;
        SystemState.mediaRepeat = !!d.repeat;
        SystemState.mediaSingle = !!d.single;
        SystemState.mediaLoading = !!d.loading;
        source = d.source || "";
        deviceName = d.device ? d.device.name : "This computer";
        deviceRemote = d.device ? !!d.device.remote : false;
        canReorder = !!d.can_reorder;
        liked = d.liked === undefined ? null : d.liked;
        links = d.links || null;
        musicSink = !!d.music_sink;
        if (Date.now() > _volumeHoldUntil && d.volume !== undefined && d.volume !== null)
            volume = d.volume;
        _setPosition((d.position || 0) * 1000);
    }

    function _onLine(line) {
        let msg;
        try { msg = JSON.parse(line); } catch (e) { return; }
        if (msg.event === "status") { _applyStatus(msg.data); return; }
        if (msg.event === "recent") { recentRevision++; return; }
        if (msg.event === "library") { libraryRevision++; return; }
        if (msg.id === undefined) return;
        let cb = _pending[msg.id];
        delete _pending[msg.id];
        if (cb) cb(msg.ok ? msg.data : null, msg.ok ? "" : (msg.error || "failed"));
        else if (!msg.ok) { lastError = msg.error || "failed"; errorRevision++; }
    }

    Process {
        id: daemon
        command: ["python3", "-u", Config.scriptsDir + "/music-daemon.py"]
        running: true
        stdinEnabled: true
        stdout: SplitParser { onRead: data => root._onLine(data) }
        stderr: SplitParser { onRead: data => console.warn("music-daemon:", data) }
        onStarted: {
            root._ready = true;
            let queued = root._outbox; root._outbox = [];
            for (let i = 0; i < queued.length; i++) daemon.write(queued[i]);
            root.refresh();
            root.request("prefs", {}, function(p) {
                if (p && root.visStyles.indexOf(p.vis_style) >= 0) root.visStyle = p.vis_style;
            });
        }
        onExited: function(code) {
            root._ready = false;
            // Fail whatever was in flight, then come back (crash or reload).
            let pending = root._pending; root._pending = ({});
            for (let id in pending) if (pending[id]) pending[id](null, "music daemon restarted");
            SystemState.mediaLoading = false;
            restartTimer.start();
        }
    }
    Timer { id: restartTimer; interval: 2000; onTriggered: daemon.running = true }

    // Position clock between pushes (status only arrives on changes).
    Timer {
        interval: 250; repeat: true
        running: SystemState.mediaState === "playing" && !SystemState.mediaLoading
        onTriggered: {
            let ms = root._posBase + (Date.now() - root._posAt);
            if (SystemState.mediaDuration > 0) ms = Math.min(ms, SystemState.mediaDuration * 1000);
            root.positionMs = ms;
            SystemState.mediaPosition = Math.floor(ms / 1000);
        }
    }
}
