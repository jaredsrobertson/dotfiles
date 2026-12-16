import QtQuick
import "../../globals"

// The shell's one motion curve (Config.curveStd = Hyprland "std").
//   Behavior on height { Anim {} }
NumberAnimation {
    duration: Config.animNormal
    easing.type: Easing.BezierSpline
    easing.bezierCurve: Config.curveStd
}
