import QtQuick
import "../../globals"

// Kinetic/momentum scroll overlay for Flickable or ListView
// Usage: KineticScrollOverlay { anchors.fill: scrollArea; target: myListView }
Item {
    id: root
    property Flickable target: null
    property real multiplier: 2.5
    property real friction: 0.975
    property real _velocity: 0

    Timer {
        interval: 16; repeat: true
        running: Math.abs(root._velocity) > 0.3
        onTriggered: {
            if (!root.target || !root.target.visible) { root._velocity = 0; return }
            let maxY = root.target.contentHeight - root.target.height
            if (maxY <= 0) { root._velocity = 0; return }
            root.target.contentY = Math.max(0, Math.min(maxY, root.target.contentY + root._velocity))
            root._velocity *= root.friction
            if (Math.abs(root._velocity) < 0.3) root._velocity = 0
        }
    }

    MouseArea {
        anchors.fill: parent; acceptedButtons: Qt.NoButton; z: 5
        onWheel: function(event) {
            if (!root.target || !root.target.visible) return
            let maxY = root.target.contentHeight - root.target.height
            if (maxY <= 0) return
            let delta = event.pixelDelta.y !== 0 ? event.pixelDelta.y : event.angleDelta.y
            let impulse = -delta * root.multiplier
            root.target.contentY = Math.max(0, Math.min(maxY, root.target.contentY + impulse))
            root._velocity = root._velocity * 0.6 + impulse * 0.8
            root._velocity = Math.max(-100, Math.min(100, root._velocity))
            event.accepted = true
        }
    }
}
