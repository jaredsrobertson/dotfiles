import QtQuick
import Quickshell
import Quickshell.Wayland
import "../../globals"

// Overlay window: fullscreen layer, backdrop click = dismissed(), one
// ShellPanel. Children go into the panel.
//   ShellOverlay { shown: x; onDismissed: close()
//       panel.width: 720                        // default: the shared overlay box
//       SearchField { ... } }
//
// placement "center": centered, grows from Config.enterScale.
// placement "bar":    horizontally centered under (or over) the bar, slides
//                     from the bar side.
// Open/close motion is the panel's (QML); the window stays mapped until the
// close animation ends (visible: panel.present). Keyboard is exclusive only
// while shown, so a closing overlay never holds input.
PanelWindow {
    id: root

    property bool shown: false
    property string placement: "center"
    property bool animateHeight: false   // ease panel height changes while shown
    property alias panel: surface
    default property alias content: surface.data

    signal dismissed()

    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    visible: surface.present
    WlrLayershell.namespace: "qs-overlay"
    WlrLayershell.keyboardFocus: shown ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        onClicked: root.dismissed()
    }

    ShellPanel {
        id: surface
        readonly property bool atBar: root.placement === "bar"
        shown: root.shown
        fromScale: atBar ? 1 : Config.enterScale
        fromY: atBar ? (Config.barTop ? -Config.gapItem : Config.gapItem) : 0
        transformOrigin: atBar ? (Config.barTop ? Item.Top : Item.Bottom) : Item.Center

        width: Math.min(Config.overlayWidth, root.width - Config.overlayMargin)
        height: Math.min(Config.overlayHeight, root.height - Config.overlayMargin)

        anchors.centerIn: atBar ? undefined : parent
        anchors.horizontalCenter: atBar ? parent.horizontalCenter : undefined
        anchors.top: atBar && Config.barTop ? parent.top : undefined
        anchors.bottom: atBar && !Config.barTop ? parent.bottom : undefined
        anchors.topMargin: Config.belowBar
        anchors.bottomMargin: Config.belowBar

        Behavior on height { enabled: root.animateHeight && root.shown && surface.opacity === 1; Anim {} }
    }
}
