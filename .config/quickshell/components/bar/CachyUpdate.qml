import QtQuick
import Quickshell.Io
import Quickshell.Services.SystemTray
import "../../globals"

// Pins the update applet's SNI item to the bar. CachyOS registers it as
// "Cachy-Update"; upstream Arch-Update uses "Arch-Update" — accept either.
// Left-click: run cachy-update in a floating terminal.
// Right-click: open its DBusMenu (Run / Check / Exit) in the tray page.
BarButton {
    id: root

    readonly property var targetIds: ["cachy-update", "arch-update"]   // lowercased SNI ids
    readonly property var item: {
        let items = SystemTray.items.values;
        for (let i = 0; i < items.length; i++)
            if (targetIds.indexOf((items[i].id || "").toLowerCase()) >= 0) return items[i];
        return null;
    }

    visible: item !== null
    iconSource: item ? item.icon : ""
    onClicked: runProc.running = true
    onRightClicked: ShellBus.call("openTrayItem", item ? item.id : "")

    // Floating terminal — title 'cachy-update' matches a rules.lua float rule.
    Process {
        id: runProc
        command: ["kitty", "--title", "cachy-update", "-e", "bash", "-c",
                  "cachy-update; echo; read -n1 -r -p 'Done — press any key…'"]
    }
}
