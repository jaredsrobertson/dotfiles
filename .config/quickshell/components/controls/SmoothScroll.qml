import QtQuick
import "scrollchain.js" as Chain

// Scrolling for any Flickable / ListView: declare one next to (or inside) it.
//   SmoothScroll { flickable: list }
//
// Touchpad (Qt sends scroll phases): content follows the fingers 1:1; momentum
// only after the fingers lift, from the last ~100 ms of movement, decaying
// exponentially. Touching again stops it.
// Mouse wheel (no phase): `step` px per notch (hi-res wheels proportional),
// eased to the target; quick notches add up.
// At an edge the rest goes to the scroll area around it. A view moved by
// keyboard or code (positionViewAtIndex, highlight) cancels any motion.
// The flickable is made non-interactive: no drag-to-scroll, and Qt's own wheel
// handling (different feel per list) never runs.
Item {
    id: root
    property Flickable flickable: null

    property real step: 100          // px per wheel notch
    property real wheelTau: 0.05     // s, wheel easing (≈95 % in 150 ms)
    property real momentumTau: 0.35  // s, fling decay (glide ≈ velocity × tau)
    property real maxVelocity: 6000  // px/s
    property real minVelocity: 60    // px/s, slower lift = no fling

    visible: false; width: 0; height: 0

    // --- state ---
    property real _target: 0         // wheel target (contentY)
    property bool _easing: false
    property real _velocity: 0       // momentum, px/s
    property real _written: NaN      // last contentY we set
    property var _samples: []        // touchpad [ms, dy]

    function _min() { let f = flickable; return f.originY - f.topMargin; }
    function _max() { let f = flickable; return Math.max(_min(), f.originY + f.contentHeight + f.bottomMargin - f.height); }
    function _clamp(y) { return Math.max(_min(), Math.min(_max(), y)); }
    function _set(y) { _written = _clamp(y); flickable.contentY = _written; }
    function stop() { _easing = false; _velocity = 0; }

    // Can this list still move in that direction (dy > 0 = down)?
    function canScroll(dy) {
        if (!flickable || !flickable.visible) return false;
        return dy > 0 ? flickable.contentY < _max() - 0.5 : flickable.contentY > _min() + 0.5;
    }

    // Touchpad move, 1:1. Leftover beyond the edge goes outward.
    function drag(dy) {
        stop();
        let y = flickable.contentY + dy, c = _clamp(y);
        _set(c);
        if (c !== y) _chain(y - c, false);
    }

    // Wheel move: retarget the eased scroll. Already at the edge → outward.
    function nudge(dy) {
        if (!canScroll(dy)) { _chain(dy, true); return; }
        if (!_easing) _written = flickable.contentY;
        let from = _easing ? _target : flickable.contentY;
        _velocity = 0;
        _target = _clamp(from + dy);
        _easing = true;
    }

    function fling(v) {
        _easing = false;
        _written = flickable.contentY;
        _velocity = Math.max(-maxVelocity, Math.min(maxVelocity, v));
        if (Math.abs(_velocity) < minVelocity) _velocity = 0;
    }

    function _chain(dy, wheel) {
        let o = Chain.outer(flickable);
        if (!o || Math.abs(dy) < 0.5) return;
        if (wheel) o.nudge(dy); else o.drag(dy);
    }

    onFlickableChanged: if (flickable) { flickable.interactive = false; Chain.set(flickable, root); }
    Component.onDestruction: if (flickable) Chain.drop(flickable, root)

    WheelHandler {
        parent: root.flickable
        enabled: root.flickable !== null
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        orientation: Qt.Vertical
        onWheel: function(ev) {
            if (ev.phase === Qt.ScrollBegin) { root.stop(); root._samples = []; return; }
            if (ev.phase === Qt.ScrollEnd) {
                let now = Date.now(), s = root._samples.filter(p => now - p[0] <= 100);
                root._samples = [];
                // fingers resting before lift (no recent motion) = no fling
                if (s.length < 2 || now - s[s.length - 1][0] > 50) return;
                let span = Math.max(16, s[s.length - 1][0] - s[0][0]);
                let dy = s.slice(1).reduce((a, p) => a + p[1], 0);
                root.fling(dy / span * 1000);
                return;
            }
            if (ev.phase === Qt.ScrollUpdate) {            // touchpad
                let dy = -ev.pixelDelta.y;
                if (!dy) return;
                root._samples.push([Date.now(), dy]);
                if (root._samples.length > 20) root._samples.shift();
                root.drag(dy);
                return;
            }
            // mouse wheel: angleDelta 120 = one notch
            let notches = -ev.angleDelta.y / 120;
            if (notches) root.nudge(notches * root.step);
        }
    }

    FrameAnimation {
        running: root.flickable !== null && (root._easing || root._velocity !== 0)
        onTriggered: {
            let f = root.flickable;
            if (!f.visible || (!isNaN(root._written) && Math.abs(f.contentY - root._written) > 1)) {
                root.stop();                                  // moved by keyboard / code
                return;
            }
            let dt = Math.min(frameTime, 0.05);
            if (root._easing) {
                let d = root._target - f.contentY;
                if (Math.abs(d) < 1) { root._set(root._target); root._easing = false; return; }
                root._set(f.contentY + d * (1 - Math.exp(-dt / root.wheelTau)));
            } else {
                let y = f.contentY + root._velocity * dt;
                root._set(y);
                root._velocity *= Math.exp(-dt / root.momentumTau);
                if (root._clamp(y) !== y || Math.abs(root._velocity) < 15) root._velocity = 0;
            }
        }
    }
}
