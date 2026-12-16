import QtQuick
import "../../globals"

// The shell's panel surface and its open/close motion. Every panel, overlay,
// popup and the OSD is one of these, so they share color, border, radius and
// timing. QML owns the motion; Hyprland's layer animation is off for qs-*
// namespaces (hypr/rules.lua).
//
// The owner sets `shown`; the window binds `visible: panel.present`, which
// stays true until the close animation has finished:
//   PanelWindow { visible: panel.present
//       ShellPanel { id: panel; shown: root.shown; fromY: -8 } }
//
// Open: fade in + settle from fromY / fromScale (std curve, animEnter).
// Close: fade out, shorter (exit curve, animExit).
Rectangle {
    id: root

    property bool shown: false
    property real fromY: 0              // px offset it opens from (toward the bar: negative)
    property real fromScale: 1.0        // centered overlays: Config.enterScale
    readonly property bool present: shown || opacity > 0

    color: Theme.panelBg
    border.color: Theme.borderColor
    border.width: 1
    radius: Config.radiusPanel
    clip: true

    opacity: shown ? 1 : 0
    scale: shown ? 1 : fromScale
    transform: Translate { id: shift; y: root.shown ? 0 : root.fromY
        Behavior on y { NumberAnimation { duration: root.shown ? Config.animEnter : Config.animExit
            easing.type: Easing.BezierSpline; easing.bezierCurve: root.shown ? Config.curveStd : Config.curveExit } } }

    Behavior on opacity { NumberAnimation { duration: root.shown ? Config.animEnter : Config.animExit
        easing.type: Easing.BezierSpline; easing.bezierCurve: root.shown ? Config.curveStd : Config.curveExit } }
    Behavior on scale { NumberAnimation { duration: root.shown ? Config.animEnter : Config.animExit
        easing.type: Easing.BezierSpline; easing.bezierCurve: root.shown ? Config.curveStd : Config.curveExit } }

    // Clicks inside the panel never reach the window's backdrop. Declared
    // first, so the panel's own content stacks above it.
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }
}
