import QtQuick
import "../../globals"
import "../controls"

// Lyrics for the current track (LRCLIB via the daemon). Synced lyrics follow
// playback and a click on a line seeks there; plain lyrics just scroll.
Item {
    id: root

    property bool active: false                  // fetch only while shown
    property var lines: []                       // [[ms, text], ...]
    property string plain: ""
    property string state_: "idle"               // idle | loading | synced | plain | none | instrumental | error
    property string _key: ""

    readonly property int currentLine: {
        let t = Music.positionMs + 250;          // show a line a moment early
        let lo = 0, hi = lines.length - 1, ans = -1;
        while (lo <= hi) {
            let mid = (lo + hi) >> 1;
            if (lines[mid][0] <= t) { ans = mid; lo = mid + 1; } else hi = mid - 1;
        }
        return ans;
    }

    function load() {
        let uri = SystemState.mediaUri;
        if (!uri || SystemState.mediaLoading) return;
        if (uri === _key && state_ !== "error") return;
        _key = uri;
        state_ = "loading"; lines = []; plain = "";
        Music.request("lyrics", {
            title: SystemState.mediaTitle, artist: SystemState.mediaArtist,
            album: SystemState.mediaAlbum, duration: SystemState.mediaDuration,
            source: Music.source
        }, function(d, err) {
            if (root._key !== uri) return;              // track changed meanwhile
            if (err || !d) { root.state_ = "error"; return; }
            if (d.error) { root.state_ = "error"; return; }
            if (!d.found) { root.state_ = "none"; return; }
            if (d.instrumental) { root.state_ = "instrumental"; return; }
            if (d.synced && d.synced.length) { root.lines = d.synced; root.state_ = "synced"; }
            else if (d.plain) { root.plain = d.plain; root.state_ = "plain"; }
            else root.state_ = "none";
        });
    }

    onActiveChanged: if (active) load()
    onCurrentLineChanged: {
        if (state_ === "synced" && currentLine >= 0) syncedList.currentIndex = currentLine;
    }
    Connections {
        target: SystemState
        function onMediaUriChanged() { if (root.active) root.load() }
        function onMediaLoadingChanged() { if (root.active) root.load() }
    }

    // --- Synced ---
    ListView {
        id: syncedList
        SmoothScroll { flickable: syncedList }
        anchors.fill: parent
        visible: root.state_ === "synced"
        model: root.lines.length
        clip: true; spacing: 4
        boundsBehavior: Flickable.StopAtBounds
        highlightRangeMode: ListView.ApplyRange
        preferredHighlightBegin: height * 0.35
        preferredHighlightEnd: height * 0.45
        highlightMoveDuration: 350
        header: Item { width: 1; height: syncedList.height * 0.3 }
        footer: Item { width: 1; height: syncedList.height * 0.5 }

        delegate: Text {
            required property int index
            width: ListView.view.width
            property bool current: index === root.currentLine
            property bool past: index < root.currentLine
            text: root.lines[index][1] || "♪"
            wrapMode: Text.WordWrap
            color: current ? Theme.accent : Theme.fgAlpha(past ? Config.alphaMuted : Config.alphaSecondary)
            font.family: Theme.fontFamily
            font.pixelSize: current ? 18 : 16
            font.weight: current ? Font.DemiBold : Font.Normal
            topPadding: 4; bottomPadding: 4
            Behavior on color { enabled: !SystemState.themeSwitching; ColorAnim { duration: Config.animNormal } }
            MouseArea {
                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                onClicked: Music.seek(root.lines[parent.index][0] / 1000)
            }
        }
    }

    // --- Plain ---
    Flickable {
        id: plainFlick
        SmoothScroll { flickable: plainFlick }
        anchors.fill: parent
        visible: root.state_ === "plain"
        contentHeight: plainText.implicitHeight + 40
        clip: true; boundsBehavior: Flickable.StopAtBounds
        Text {
            id: plainText
            width: parent.width; topPadding: 12
            text: root.plain; wrapMode: Text.WordWrap; lineHeight: 1.35
            color: Theme.fgAlpha(Config.alphaBarIcon)
            font.family: Theme.fontFamily; font.pixelSize: Config.textBody
        }
    }

    // --- Messages ---
    Column {
        anchors.centerIn: parent; spacing: 6
        visible: root.state_ !== "synced" && root.state_ !== "plain"
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.state_ === "instrumental" ? "󰝚" : "󰍬"
            color: Theme.fgAlpha(Config.alphaMuted); font.family: Theme.fontFamily; font.pixelSize: Config.displaySm
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: {
                if (!SystemState.mediaUri) return "Nothing playing";
                switch (root.state_) {
                    case "loading": return "Finding lyrics…";
                    case "none": return "No lyrics found";
                    case "instrumental": return "Instrumental";
                    case "error": return "Lyrics unavailable";
                }
                return "";
            }
            color: Theme.fgAlpha(Config.alphaMuted)
            font.family: Theme.fontFamily; font.pixelSize: Config.textBody
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: root.state_ === "error"
            text: "Retry"; color: retryMa.containsMouse ? Theme.accent : Theme.fgAlpha(Config.alphaSecondary)
            font.family: Theme.fontFamily; font.pixelSize: Config.textSmall; font.underline: true
            MouseArea { id: retryMa; anchors.fill: parent; anchors.margins: -4; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.load() }
        }
    }

    Text {
        anchors.bottom: parent.bottom; anchors.right: parent.right
        visible: root.state_ === "synced" || root.state_ === "plain"
        text: "lrclib.net"; color: Theme.fgAlpha(Config.alphaMuted)
        font.family: Theme.fontFamily; font.pixelSize: Config.textBadge
    }
}
