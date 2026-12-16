import QtQuick
import "../../globals"

// Horizontal track + fill (no thumb). Interactive (volume, brightness, mic)
// or a read-only meter (CPU, memory, disk).
//
// The PARENT owns the value binding (`value: Sound.volume`); this renders the
// fill and reports drag:
//   moved(v)      — live on every drag pixel, for instant visual feedback
//   committed(v)  — after `commitMs` of stillness (0 = on every move;
//                   brightness uses 80 ms so the slow ddcutil write runs once)
Item {
    id: root

    property real value: 0             // 0-100
    property color fillColor: Theme.accent
    property bool interactive: true
    property int commitMs: 0
    property int minPct: 0

    signal moved(int v)
    signal committed(int v)

    height: 16
    property int _pending: -1

    Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        height: Config.trackHeight + (ma.containsMouse || ma.pressed ? 2 : 0)
        radius: height / 2
        color: Theme.trackColor
        Behavior on height { Anim { duration: Config.animFast } }

        Rectangle {
            width: parent.width * Math.max(0, Math.min(root.value, 100)) / 100
            height: parent.height
            radius: height / 2
            color: root.fillColor
            // Follows the pointer 1:1 while dragging; eases otherwise.
            Behavior on width { enabled: !ma.pressed; Anim {} }
            Behavior on color { enabled: !SystemState.themeSwitching; ColorAnim {} }
        }
    }

    Timer {
        id: commitTimer; interval: root.commitMs; repeat: false
        onTriggered: if (root._pending >= 0) { root.committed(root._pending); root._pending = -1; }
    }

    MouseArea {
        id: ma
        anchors.fill: parent
        enabled: root.interactive
        hoverEnabled: root.interactive
        cursorShape: Qt.PointingHandCursor
        function apply(mx) {
            let v = Math.max(root.minPct, Math.min(100, Math.round(mx / width * 100)));
            root.moved(v);
            if (root.commitMs <= 0) root.committed(v);
            else { root._pending = v; commitTimer.restart(); }
        }
        onPressed: function(mouse) { apply(mouse.x) }
        onPositionChanged: function(mouse) { if (pressed) apply(mouse.x) }
    }
}
