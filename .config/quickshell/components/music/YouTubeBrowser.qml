import QtQuick
import "../../globals"

Item {
    id: root
    clip: true

    // Data from parent
    property var ytSearchModel
    property var ytHistoryModel
    property string searchQuery: ""

    // Signals to parent
    signal playTrack(string uri)
    signal queueTrack(string uri)
    signal addHistory(string name, string uri, string artist)

    // --- Status text ---
    Text {
        id: statusText
        anchors.top: parent.top
        text: {
            if (root.searchQuery.length >= 2) {
                if (root.ytSearchModel && root.ytSearchModel.count > 0) return root.ytSearchModel.count + " results";
                return "No results";
            }
            if (root.ytHistoryModel && root.ytHistoryModel.count > 0) return "Previously Played";
            return "No YouTube history yet";
        }
        color: Theme.fgAlpha(Config.alphaMuted)
        font.family: Theme.fontFamily; font.pixelSize: Config.textMeta
    }

    Item {
        id: listArea
        anchors.top: statusText.bottom; anchors.topMargin: 4
        anchors.left: parent.left; anchors.right: parent.right
        anchors.bottom: parent.bottom

        // History list
        ListView {
            id: historyListView
            anchors.fill: parent
            visible: root.searchQuery.length < 2 && root.ytHistoryModel && root.ytHistoryModel.count > 0
            model: root.ytHistoryModel
            spacing: 1; clip: true; reuseItems: true; interactive: false
            boundsBehavior: Flickable.StopAtBounds

            delegate: TrackDelegate {
                width: ListView.view.width
                trackName: model.name || ""
                trackArtist: model.artist || ""
                trackUri: model.uri || ""
                badge: "YT"
                onPlayTrack: {
                    root.playTrack(model.uri);
                    root.addHistory(model.name || "", model.uri || "", model.artist || "");
                }
                onQueueTrack: root.queueTrack(model.uri)
            }
        }

        // Search results
        ListView {
            id: searchListView
            anchors.fill: parent
            visible: root.searchQuery.length >= 2 && root.ytSearchModel && root.ytSearchModel.count > 0
            model: root.ytSearchModel
            spacing: 1; clip: true; reuseItems: true; interactive: false
            boundsBehavior: Flickable.StopAtBounds

            delegate: TrackDelegate {
                width: ListView.view.width
                trackName: model.name || ""
                trackArtist: model.artist || ""
                trackUri: model.uri || ""
                trackDuration: model.duration || 0
                badge: "YT"
                onPlayTrack: {
                    root.playTrack(model.uri);
                    root.addHistory(model.name || "", model.uri || "", model.artist || "");
                }
                onQueueTrack: root.queueTrack(model.uri)
            }
        }
    }

    // Expose active list for parent kinetic scroll
    function activeListView() {
        if (root.searchQuery.length >= 2) return searchListView;
        return historyListView;
    }
}
