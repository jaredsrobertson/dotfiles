import QtQuick
import Quickshell
import "../../globals"

// The music player as a normal window: tile it, float it, move it to any
// workspace. Hyprland rule "music-window" (rules.lua) floats it at 1440x900.
// The window button in the player, or closing the window, ends it.
FloatingWindow {
    id: root
    title: "Music - Quickshell"
    implicitWidth: Config.overlayWidth
    implicitHeight: Config.overlayHeight
    minimumSize: Qt.size(420, 520)
    color: Theme.bgAlpha(Config.menuOpacity)

    onClosed: ShellBus.call("musicWindowClosed", "")

    MusicPlayer {
        anchors.fill: parent
        active: root.visible
        detached: true
        onAttachRequested: ShellBus.call("attachMusic", "")
    }
}
