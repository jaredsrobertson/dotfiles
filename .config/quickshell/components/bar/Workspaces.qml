import QtQuick
import Quickshell
import Quickshell.Hyprland
import "../../globals"
import "../controls"

// Workspace dots 1-10 (1-5 always, 6-10 when occupied or active). Active dot
// is larger and full color; occupied brighter than empty.
// Click = switch, scroll = next / previous.
Item {
    id: root

    width: layout.implicitWidth
    height: parent.height

    readonly property int activeId: Hyprland.focusedWorkspace ? Hyprland.focusedWorkspace.id : 1
    // Occupied ids as a lookup, rebuilt once per workspace-list change
    readonly property var occupied: {
        let o = {};
        let ws = Hyprland.workspaces.values;
        for (let i = 0; i < ws.length; i++) o[ws[i].id] = true;
        return o;
    }

    readonly property int dot: 8
    readonly property int dotActive: 12

    function go(id) { Hyprland.dispatch("hl.dsp.focus({ workspace = " + id + " })") }

    Row {
        id: layout
        anchors.centerIn: parent
        spacing: Config.gapItem

        Repeater {
            model: 10

            Rectangle {
                required property int index
                readonly property int wsId: index + 1
                readonly property bool isActive: root.activeId === wsId
                readonly property bool isOccupied: root.occupied[wsId] === true

                visible: wsId <= 5 || isOccupied || isActive
                anchors.verticalCenter: parent.verticalCenter
                width: isActive ? root.dotActive : root.dot
                height: width
                radius: width / 2
                color: isActive ? Theme.fg
                     : isOccupied ? Theme.fgAlpha(0.6) : Theme.fgAlpha(Config.alphaMuted)
                Behavior on width { Anim { duration: Config.animFast } }
                Behavior on color { enabled: !SystemState.themeSwitching; ColorAnim {} }

                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -Config.gapTight
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.go(parent.wsId)
                }
            }
        }
    }

    WheelHandler {
        onWheel: function(event) {
            Hyprland.dispatch("hl.dsp.focus({ workspace = \"" + (event.angleDelta.y > 0 ? "e-1" : "e+1") + "\" })");
        }
    }
}
