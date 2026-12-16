import QtQuick
import "../../globals"

// Color easing for hover / state changes. Pair with
//   Behavior on color { enabled: !SystemState.themeSwitching; ColorAnim {} }
// so a theme switch still snaps.
ColorAnimation {
    duration: Config.animFast
    easing.type: Easing.BezierSpline
    easing.bezierCurve: Config.curveStd
}
