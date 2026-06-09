import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import "../../globals"

// Pins the real Arch-Update (cachy-update) SNI item to the bar.
// Left-click: run cachy-update in a floating terminal.
// Right-click: open its DBusMenu (Run / Check / Exit).
Item {
    id: root

    readonly property string targetId: "arch-update"   // matches id 'Arch-Update' lowered
    property var item: {
        let items = SystemState.trayItems;
        for (let i = 0; i < items.length; i++)
            if ((items[i].id || "").toLowerCase() === targetId) return items[i];
        return null;
    }

    visible: item !== null
    width: visible ? 24 : 0
    height: parent.height

    IconImage {
        anchors.centerIn: parent
        source: root.item && (root.item.icon_name || "") !== ""
            ? "image://icon/" + root.item.icon_name : ""
        implicitSize: 18
        visible: source != ""
    }

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: function(mouse) {
            if (mouse.button === Qt.RightButton) openMenuProc.running = true;
            else runProc.running = true;
        }
    }

    // Floating terminal — title 'cachy-update' matches a rules.conf float rule.
    Process {
        id: runProc
        command: ["kitty", "--title", "cachy-update", "-e", "bash", "-c",
                  "cachy-update; echo; read -n1 -r -p 'Done — press any key…'"]
    }
    Process {
        id: openMenuProc
        command: ["quickshell", "ipc", "call", "shell", "openTrayItem", root.targetId]
    }
}
