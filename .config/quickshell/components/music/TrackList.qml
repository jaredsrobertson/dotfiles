import QtQuick
import "../../globals"
import "../controls"

// Flat list of tracks with a status line: YouTube tab and Recent tab.
// Rows: { name, artist, uri, image, duration?, ts? }.
Item {
    id: root
    clip: true

    property var model
    property string statusText: ""
    property bool statusIsError: false
    property string emptyText: ""
    property string metaMode: "duration"     // "duration" | "ago"
    property bool selectionVisible: false

    signal playTrack(string uri)
    signal queueTrack(string uri)

    function activeListView() { return list }

    function activateCurrent(queue) {
        if (list.currentIndex < 0 || list.currentIndex >= list.count) return;
        let row = model.get(list.currentIndex);
        if (queue) queueTrack(row.uri); else playTrack(row.uri);
    }

    function ago(ts) {
        if (!ts) return "";
        let s = Math.max(0, Date.now() / 1000 - ts);
        if (s < 60) return "now";
        if (s < 3600) return Math.floor(s / 60) + "m";
        if (s < 86400) return Math.floor(s / 3600) + "h";
        if (s < 86400 * 30) return Math.floor(s / 86400) + "d";
        return new Date(ts * 1000).toLocaleDateString(Qt.locale(), "MMM d");
    }

    Text {
        id: status
        anchors.top: parent.top
        height: text !== "" ? 26 : 0; visible: text !== ""; verticalAlignment: Text.AlignVCenter
        width: parent.width; elide: Text.ElideRight
        text: root.statusText
        color: root.statusIsError ? Theme.red : Theme.fgAlpha(Config.alphaMuted)
        font.family: Theme.fontFamily; font.pixelSize: Config.textMeta
    }

    ListView {
        id: list
        SmoothScroll { flickable: list }
        anchors.top: status.bottom; anchors.topMargin: status.visible ? Config.gapItem : 0
        anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
        model: root.model
        spacing: 1; clip: true; reuseItems: true; interactive: false
        boundsBehavior: Flickable.StopAtBounds

        delegate: TrackDelegate {
            required property int index
            required property var model
            width: ListView.view.width
            trackName: model.name; trackArtist: model.artist
            trackUri: model.uri; image: model.image || ""
            meta: root.metaMode === "ago" ? root.ago(model.ts)
                : (model.duration > 0 ? SystemState.formatTime(model.duration) : "")
            selected: root.selectionVisible && ListView.isCurrentItem
            onPlayTrack: { ListView.view.currentIndex = index; root.playTrack(model.uri) }
            onQueueTrack: root.queueTrack(model.uri)
        }

        Text {
            anchors.centerIn: parent; visible: list.count === 0 && root.emptyText !== ""
            width: parent.width - 40; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
            text: root.emptyText; color: Theme.fgAlpha(Config.alphaMuted)
            font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
        }
    }
}
