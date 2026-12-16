import QtQuick
import Quickshell
import Quickshell.Hyprland
import "../../globals"
import "../controls"

// Workspace dots 1-10 (1-5 always, 6-10 when occupied or active). One pill
// slides to the active workspace; dots keep their places (the pill spans
// into the gaps). Click = switch, scroll = next / previous.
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
    readonly property int pillWidth: dot + Config.gapBlock      // 20: 6 px into each 8 px gap

    function go(id) { Hyprland.dispatch("hl.dsp.focus({ workspace = " + id + " })") }

    // Active pill — slides between dots (drawn under them)
    Rectangle {
        id: pill
        readonly property Item target: {
            for (let i = 0; i < rep.count; i++) {
                let it = rep.itemAt(i);
                if (it && it.wsId === root.activeId) return it;
            }
            return null;
        }
        visible: target !== null
        width: root.pillWidth
        height: root.dot + Config.gapTight
        radius: height / 2
        anchors.verticalCenter: parent.verticalCenter
        x: target ? layout.x + target.x + (target.width - width) / 2 : 0
        color: Theme.fg
        Behavior on x { Anim {} }
        Behavior on color { enabled: !SystemState.themeSwitching; ColorAnim {} }
    }

    Row {
        id: layout
        anchors.centerIn: parent
        spacing: Config.gapItem

        Repeater {
            id: rep
            model: 10

            Item {
                required property int index
                readonly property int wsId: index + 1
                readonly property bool isActive: root.activeId === wsId
                readonly property bool isOccupied: root.occupied[wsId] === true

                visible: wsId <= 5 || isOccupied || isActive
                width: root.dot
                height: root.height

                Rectangle {
                    anchors.centerIn: parent
                    width: root.dot; height: root.dot; radius: width / 2
                    opacity: parent.isActive ? 0 : 1
                    color: parent.isOccupied ? Theme.fgAlpha(0.6) : Theme.fgAlpha(Config.alphaMuted)
                    Behavior on opacity { Anim { duration: Config.animFast } }
                    Behavior on color { enabled: !SystemState.themeSwitching; ColorAnim {} }
                }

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
