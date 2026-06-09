import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import "../../../globals"

Column {
    id: trayRoot
    width: parent ? parent.width : Config.menuWidth - 2 * Config.menuPadding
    spacing: 6

    // --- State: icon grid vs context-menu view ---
    property int selectedIndex: -1
    property var selectedItem: null

    // Items pinned to the bar (rendered there, hidden from this grid).
    readonly property var pinnedIds: ["arch-update"]

    // Grid model = all tray items minus the pinned ones.
    readonly property var gridItems: {
        let out = [];
        let items = SystemState.trayItems;
        for (let i = 0; i < items.length; i++)
            if (pinnedIds.indexOf((items[i].id || "").toLowerCase()) < 0)
                out.push(items[i]);
        return out;
    }

    Component.onCompleted: {
            // Fresh mount → show grid, unless we were loaded to jump straight to a
            // pinned item's menu (UnifiedMenu sets pendingItemId, consumed in onLoaded).
            backToList();
        }

    function showMenu(index) {
        let items = trayRoot.gridItems;
        if (index < 0 || index >= items.length) return;
        selectedItem = items[index];
        selectedIndex = index;
    }

    // Open a specific item's menu by id, regardless of grid filtering.
    // Used by the bar-pinned Arch-Update icon via shell IPC.
    function showMenuById(itemId) {
        let items = SystemState.trayItems;
        for (let i = 0; i < items.length; i++) {
            if ((items[i].id || "").toLowerCase() === itemId.toLowerCase()) {
                selectedItem = items[i];
                selectedIndex = 0;   // non-(-1) so the menu view shows
                return;
            }
        }
    }

    function backToList() {
        selectedIndex = -1;
        selectedItem = null;
    }

    // =======================================================================
    // ICON GRID VIEW
    // =======================================================================

    Column {
        id: gridView
        width: parent.width
        spacing: 8
        visible: trayRoot.selectedIndex === -1

        // Header
        Text {
            text: "System Tray"; color: Theme.accent
            font.family: Theme.fontFamily; font.pixelSize: Config.menuHeaderSize; font.weight: Font.DemiBold
        }
        Rectangle { width: parent.width; height: 1; color: Theme.fgAlpha(Config.alphaSeparator) }

        // Icon row
        Flow {
            width: parent.width
            spacing: 6
            visible: trayRoot.gridItems.length > 0

            Repeater {
                model: trayRoot.gridItems.length

                Rectangle {
                    id: trayIcon
                    property var itemData: trayRoot.gridItems[index]
                    width: 36; height: 36; radius: 8
                    color: trayIconMa.containsMouse ? Theme.fgAlpha(Config.alphaHover) : "transparent"

                    IconImage {
                        anchors.centerIn: parent
                        source: {
                            let name = trayIcon.itemData.icon_name || "";
                            return name !== "" ? "image://icon/" + name : "";
                        }
                        implicitSize: 20
                        visible: (trayIcon.itemData.icon_name || "") !== ""
                    }
                    Text {
                        anchors.centerIn: parent
                        visible: (trayIcon.itemData.icon_name || "") === ""
                        text: ""; color: Theme.fgAlpha(Config.alphaMuted)
                        font.family: Theme.fontFamily; font.pixelSize: 18
                    }

                    // Hover tooltip
                    Rectangle {
                        id: tooltip
                        visible: trayIconMa.containsMouse
                        color: Theme.bgAlpha(0.92)
                        border.color: Theme.fgAlpha(Config.alphaBorder); border.width: 1
                        radius: 6
                        width: tooltipText.implicitWidth + 16
                        height: tooltipText.implicitHeight + 8
                        anchors.top: parent.bottom; anchors.topMargin: 4
                        anchors.horizontalCenter: parent.horizontalCenter
                        z: 100

                        Text {
                            id: tooltipText
                            anchors.centerIn: parent
                            text: trayIcon.itemData.title || trayIcon.itemData.id || ""
                            color: Theme.fg; font.family: Theme.fontFamily
                            font.pixelSize: 12
                        }
                    }

                    MouseArea {
                        id: trayIconMa; anchors.fill: parent; hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        acceptedButtons: Qt.LeftButton | Qt.RightButton

                        onClicked: function(mouse) {
                            if (mouse.button === Qt.RightButton) {
                                trayRoot.showMenu(index);
                            } else if (trayIcon.itemData.only_menu) {
                                trayRoot.showMenu(index);
                            } else {
                                activateProcess.command = [
                                    "" + Config.scriptsDir + "/systray-action.sh", "activate",
                                    trayIcon.itemData.bus_name, trayIcon.itemData.obj_path
                                ];
                                activateProcess.running = true;
                            }
                        }
                    }
                }
            }
        }

        // Empty state
        Text {
            visible: trayRoot.gridItems.length === 0
            text: "No tray items"; color: Theme.fgAlpha(Config.alphaMeta)
            font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
        }
    }

    // =======================================================================
    // CONTEXT MENU VIEW — DBusMenu tree for selected item
    // =======================================================================

    Column {
        id: menuView
        width: parent.width
        spacing: 4
        visible: trayRoot.selectedIndex !== -1 && trayRoot.selectedItem !== null

        // Back header
        Row {
            width: parent.width; spacing: 8

            Text {
                text: "󰅁"; color: Theme.fgAlpha(Config.alphaSecondary)
                font.family: Theme.fontFamily; font.pixelSize: Config.menuIconSize
                anchors.verticalCenter: parent.verticalCenter
                MouseArea {
                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                    onClicked: trayRoot.backToList()
                }
            }

            IconImage {
                source: {
                    if (!trayRoot.selectedItem) return "";
                    let name = trayRoot.selectedItem.icon_name || "";
                    return name !== "" ? "image://icon/" + name : "";
                }
                implicitSize: 16
                anchors.verticalCenter: parent.verticalCenter
                visible: trayRoot.selectedItem && (trayRoot.selectedItem.icon_name || "") !== ""
            }

            Text {
                text: trayRoot.selectedItem ? (trayRoot.selectedItem.title || trayRoot.selectedItem.id || "Menu") : ""
                color: Theme.accent; font.family: Theme.fontFamily
                font.pixelSize: Config.menuHeaderSize; font.weight: Font.DemiBold
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - 50; elide: Text.ElideRight
            }
        }

        Rectangle { width: parent.width; height: 1; color: Theme.fgAlpha(Config.alphaSeparator) }

        // Menu items
        Column {
            width: parent.width; spacing: 0

            Repeater {
                model: trayRoot.selectedItem ? (trayRoot.selectedItem.menu || []).length : 0

                Loader {
                    width: menuView.width
                    property var menuEntry: trayRoot.selectedItem ? trayRoot.selectedItem.menu[index] : null
                    sourceComponent: {
                        if (!menuEntry) return null;
                        if (menuEntry.type === "separator") return separatorComponent;
                        return menuItemComponent;
                    }
                }
            }
        }

        // Empty menu
        Text {
            visible: trayRoot.selectedItem && (trayRoot.selectedItem.menu || []).length === 0
            text: "No menu entries"; color: Theme.fgAlpha(Config.alphaMeta)
            font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
        }
    }

    // =======================================================================
    // Menu item components
    // =======================================================================

    Component {
        id: separatorComponent
        Item {
            width: parent ? parent.width : 100; height: 9
            Rectangle {
                anchors.centerIn: parent
                width: parent.width; height: 1
                color: Theme.fgAlpha(Config.alphaSeparator)
            }
        }
    }

    Component {
        id: menuItemComponent
        Rectangle {
            id: menuItemRect
            property var entry: menuEntry
            width: parent ? parent.width : 100; height: 32; radius: 4
            color: menuItemMa.containsMouse && entry && entry.enabled
                ? Theme.fgAlpha(Config.alphaHover) : "transparent"
            opacity: entry && entry.enabled ? 1.0 : 0.45

            Row {
                anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8
                spacing: 8

                // Toggle indicator
                Text {
                    visible: entry && entry.toggle_type === "checkmark"
                    text: entry && entry.toggle_state === 1 ? "󰄬" : "  "
                    color: Theme.accent; font.family: Theme.fontFamily; font.pixelSize: 14
                    width: visible ? implicitWidth : 0
                    anchors.verticalCenter: parent.verticalCenter
                }
                Text {
                    visible: entry && entry.toggle_type === "radio"
                    text: entry && entry.toggle_state === 1 ? "󰄯" : "󰄰"
                    color: Theme.accent; font.family: Theme.fontFamily; font.pixelSize: 14
                    width: visible ? implicitWidth : 0
                    anchors.verticalCenter: parent.verticalCenter
                }

                // Icon
                IconImage {
                    source: entry && entry.icon_name ? "image://icon/" + entry.icon_name : ""
                    implicitSize: 14
                    anchors.verticalCenter: parent.verticalCenter
                    visible: entry && (entry.icon_name || "") !== ""
                }

                // Label
                Text {
                    text: entry ? entry.label : ""
                    color: Theme.fg; font.family: Theme.fontFamily
                    font.pixelSize: Config.menuTextSize
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 40; elide: Text.ElideRight
                }

                // Submenu arrow
                Text {
                    visible: entry && entry.children && entry.children.length > 0
                    text: "󰅂"; color: Theme.fgAlpha(Config.alphaMuted)
                    font.family: Theme.fontFamily; font.pixelSize: 12
                    anchors.verticalCenter: parent.verticalCenter
                }
            }

            MouseArea {
                id: menuItemMa; anchors.fill: parent; hoverEnabled: true
                cursorShape: entry && entry.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor

                onClicked: {
                    if (!entry || !entry.enabled) return;

                    if (entry.children && entry.children.length > 0) {
                        trayRoot.selectedItem = {
                            "title": entry.label,
                            "id": trayRoot.selectedItem.id,
                            "icon_name": trayRoot.selectedItem.icon_name,
                            "bus_name": trayRoot.selectedItem.bus_name,
                            "obj_path": trayRoot.selectedItem.obj_path,
                            "menu_path": trayRoot.selectedItem.menu_path,
                            "menu": entry.children,
                        };
                        return;
                    }

                    let item = trayRoot.selectedItem;
                    menuClickProcess.command = [
                        "" + Config.scriptsDir + "/systray-action.sh", "menu-click",
                        item.bus_name, item.menu_path, entry.id.toString()
                    ];
                    menuClickProcess.running = true;

                    trayRoot.backToList();
                    closeMenuProcess.running = true;
                }
            }
        }
    }

    // =======================================================================
    // Action processes
    // =======================================================================

    Process { id: activateProcess }
    Process { id: menuClickProcess }
    Process { id: closeMenuProcess; command: ["quickshell", "ipc", "call", "shell", "closeMenu"] }
}
