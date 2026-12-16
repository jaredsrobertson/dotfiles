import QtQuick
import Quickshell
import "../../globals"
import "../controls"

// Music panel overlay (SUPER+M): MusicPlayer in the shared overlay box.
// The window button in the player moves it into MusicWindow instead.
ShellOverlay {
    id: root
    onDismissed: ShellBus.call("closeMusic", "")

    MusicPlayer {
        anchors.fill: parent
        active: root.shown
        onCloseRequested: ShellBus.call("closeMusic", "")
        onDetachRequested: ShellBus.call("detachMusic", "")
    }
}
