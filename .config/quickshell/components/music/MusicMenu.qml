import QtQuick
import Quickshell
import Quickshell.Wayland
import "../../globals"

// Music panel overlay (SUPER+M): MusicPlayer in the shared 1440x900 overlay box.
// The window button in the player moves it into MusicWindow instead.
PanelWindow {
    id: root

    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

    MouseArea {
        id: backdrop; anchors.fill: parent
        onClicked: ShellBus.call("closeMusic", "")
    }

    Rectangle {
        id: panel
        width: Math.min(Config.overlayWidth, parent.width - Config.overlayMargin)
        height: Math.min(Config.overlayHeight, parent.height - Config.overlayMargin)
        anchors.centerIn: parent
        color: Theme.bgAlpha(Config.menuOpacity)
        border.color: Theme.fgAlpha(Config.alphaBorder)
        border.width: 1; radius: Config.radiusPanel; clip: true

        MusicPlayer {
            anchors.fill: parent
            active: root.visible
            onCloseRequested: ShellBus.call("closeMusic", "")
            onDetachRequested: ShellBus.call("detachMusic", "")
        }
    }
}
