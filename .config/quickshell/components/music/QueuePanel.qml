import QtQuick
import "../../globals"
import "../controls"

// Up next. Click jumps to an entry. The YouTube queue (mpv's playlist) can be
// reordered by dragging the grip; Spotify's API has no reorder, so its queue
// shows no grip.
Item {
    id: root

    property var model                    // ListModel { name, artist, uri, image, position, is_current }
    property bool reorderable: false
    property bool loading: false

    signal playPosition(int position, string uri)
    signal moveEntry(int from, int to)    // 1-based final positions

    readonly property int rowHeight: 46

    function scrollToCurrent() {
        for (let i = 0; i < model.count; i++)
            if (model.get(i).is_current) { list.positionViewAtIndex(i, ListView.Beginning); return; }
    }

    ListView {
        id: list
        anchors.fill: parent
        model: root.model
        clip: true; spacing: 0
        boundsBehavior: Flickable.StopAtBounds
        interactive: false

        // Rows stay put while dragging (moving them under the pointer skews its
        // coordinates); a ghost follows the pointer and a line marks the drop.
        property int dragFrom: -1         // model index being dragged
        property int dragTo: -1           // final index if dropped now
        property real dragY: 0            // pointer, in contentItem coordinates

        delegate: Item {
            id: qDel
            required property int index
            required property var model
            width: ListView.view.width; height: root.rowHeight
            property bool dragging: list.dragFrom === index

            TrackDelegate {
                anchors.fill: parent
                anchors.leftMargin: root.reorderable ? 18 : 0
                trackName: qDel.model.name; trackArtist: qDel.model.artist
                trackUri: qDel.model.uri; image: qDel.model.image || ""
                isCurrent: !!qDel.model.is_current
                canQueue: false
                meta: qDel.model.is_current ? "" : String(qDel.model.position)
                onPlayTrack: root.playPosition(qDel.model.position, qDel.model.uri)
                opacity: qDel.dragging ? 0.35 : 1
            }

            // Drag grip
            Item {
                visible: root.reorderable
                anchors.left: parent.left; anchors.top: parent.top; anchors.bottom: parent.bottom
                width: 18
                Text {
                    anchors.centerIn: parent; text: "󰇙"
                    color: gripMa.containsMouse || qDel.dragging ? Theme.accent : Theme.fgAlpha(Config.alphaMuted)
                    font.family: Theme.fontFamily; font.pixelSize: 14
                }
                MouseArea {
                    id: gripMa
                    anchors.fill: parent; hoverEnabled: true
                    cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                    preventStealing: true
                    function track(mouse) {
                        let y = mapToItem(list.contentItem, mouse.x, mouse.y).y;
                        list.dragY = y;
                        list.dragTo = Math.max(0, Math.min(root.model.count - 1, Math.floor(y / root.rowHeight)));
                    }
                    onPressed: function(mouse) { list.dragFrom = qDel.index; track(mouse); }
                    onPositionChanged: function(mouse) { if (pressed && list.dragFrom >= 0) track(mouse) }
                    onReleased: {
                        let from = list.dragFrom, to = list.dragTo;
                        list.dragFrom = -1; list.dragTo = -1;
                        if (from < 0 || to < 0 || from === to) return;
                        root.model.move(from, to, 1);          // optimistic; reloaded after
                        root.moveEntry(from + 1, to + 1);
                    }
                    onCanceled: { list.dragFrom = -1; list.dragTo = -1; }
                }
            }
        }

        Column {
            anchors.centerIn: parent; spacing: 6
            visible: list.count === 0
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "󰲸"; color: Theme.fgAlpha(Config.alphaMuted)
                font.family: Theme.fontFamily; font.pixelSize: 28
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: root.loading ? "Loading…" : "Queue empty"
                color: Theme.fgAlpha(Config.alphaMuted)
                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
            }
        }
    }

    // Drop line
    Rectangle {
        visible: list.dragFrom >= 0 && list.dragTo !== list.dragFrom
        x: 18; width: list.width - 18; height: 2; radius: 1; z: 20
        color: Theme.accent
        y: list.y - list.contentY
           + (list.dragTo > list.dragFrom ? list.dragTo + 1 : list.dragTo) * root.rowHeight - 1
    }
    // Ghost of the dragged row
    Rectangle {
        visible: list.dragFrom >= 0
        x: 18; width: list.width - 18; height: root.rowHeight; radius: Config.radiusControl; z: 21
        y: Math.max(0, Math.min(list.height - height, list.y - list.contentY + list.dragY - height / 2))
        color: Theme.bgAlpha(0.95)
        border.color: Theme.accent; border.width: 1
        Text {
            anchors.left: parent.left; anchors.leftMargin: 12
            anchors.right: parent.right; anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            elide: Text.ElideRight
            text: list.dragFrom >= 0 && list.dragFrom < root.model.count ? root.model.get(list.dragFrom).name : ""
            color: Theme.accent; font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
        }
    }

    KineticScrollOverlay { anchors.fill: parent; z: 5; target: list }
}
