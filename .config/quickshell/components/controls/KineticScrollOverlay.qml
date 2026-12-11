import QtQuick
import "../../globals"

// Kinetic/momentum scroll overlay for a Flickable or ListView.
//   static target:   KineticScrollOverlay { anchors.fill: list; target: list }
//   dynamic target:  KineticScrollOverlay { anchors.fill: area
//                        targetProvider: function() { return activeList() } }
// targetProvider (if set) wins over `target` and is resolved live on every
// wheel event / momentum tick — so callers whose Flickable changes at runtime
// (e.g. a tabbed browser) can share this instead of hand-rolling velocity math.
Item {
    id: root
    property Flickable target: null
    property var targetProvider: null
    property real multiplier: 2.5
    property real friction: 0.975
    property real _velocity: 0

    function _t() {
        if (targetProvider) { let t = targetProvider(); if (t) return t; }
        return target;
    }

    Timer {
        interval: 16; repeat: true
        running: Math.abs(root._velocity) > 0.3
        onTriggered: {
            let t = root._t()
            if (!t || !t.visible) { root._velocity = 0; return }
            let maxY = t.contentHeight - t.height
            if (maxY <= 0) { root._velocity = 0; return }
            t.contentY = Math.max(0, Math.min(maxY, t.contentY + root._velocity))
            root._velocity *= root.friction
            if (Math.abs(root._velocity) < 0.3) root._velocity = 0
        }
    }

    MouseArea {
        anchors.fill: parent; acceptedButtons: Qt.NoButton; z: 5
        onWheel: function(event) {
            let t = root._t()
            if (!t || !t.visible) return
            let maxY = t.contentHeight - t.height
            if (maxY <= 0) return
            let delta = event.pixelDelta.y !== 0 ? event.pixelDelta.y : event.angleDelta.y
            let impulse = -delta * root.multiplier
            t.contentY = Math.max(0, Math.min(maxY, t.contentY + impulse))
            root._velocity = root._velocity * 0.6 + impulse * 0.8
            root._velocity = Math.max(-100, Math.min(100, root._velocity))
            event.accepted = true
        }
    }
}
