import QtQuick
import "../../globals"

// Reusable horizontal track+fill slider (no thumb). Used by the volume,
// brightness and mic controls.
//
// The PARENT owns the value binding (`value: SystemState.volume`); this just
// renders the fill and reports drag:
//   moved(v)      — fires live on every drag pixel, for instant visual feedback
//   committed(v)  — fires after `commitMs` of stillness (0 = commit immediately;
//                   brightness uses 80ms so the slow ddcutil i2c write only runs
//                   once on release instead of per pixel)
Item {
    id: root

    property int value: 0
    property color fillColor: Theme.accent
    property int trackHeight: 5
    property int commitMs: 0          // 0 = commit on every move
    property int minPct: 0            // floor (brightness uses 5)

    signal moved(int v)
    signal committed(int v)

    height: 18
    property int _pending: -1

    Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width; height: root.trackHeight; radius: 3
        color: Theme.fgAlpha(Config.alphaTrack)
        Rectangle {
            width: parent.width * (Math.min(root.value, 100) / 100)
            height: parent.height; radius: 3; color: root.fillColor
            Behavior on width { NumberAnimation { duration: 100 } }
        }
    }

    Timer {
        id: commitTimer; interval: root.commitMs; repeat: false
        onTriggered: {
            if (root._pending >= 0) { root.committed(root._pending); root._pending = -1; }
        }
    }

    MouseArea {
        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
        function apply(mx) {
            let v = Math.max(root.minPct, Math.min(100, Math.round(mx / width * 100)));
            root.moved(v);
            if (root.commitMs <= 0) root.committed(v);
            else { root._pending = v; commitTimer.restart(); }
        }
        onClicked: function(mouse) { apply(mouse.x) }
        onPositionChanged: function(mouse) { if (pressed) apply(mouse.x) }
    }
}
