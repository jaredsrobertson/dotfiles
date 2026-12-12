import QtQuick
import Quickshell
import Quickshell.Widgets
import Quickshell.Services.SystemTray
import "../../../globals"

// System tray page — native (Quickshell.Services.SystemTray).
// Quickshell is the StatusNotifierWatcher/host; item menus come from DBusMenu
// through QsMenuOpener and render inside this panel. No external daemon.
Column {
    id: trayRoot
    width: parent ? parent.width : Config.menuWidth - 2 * Config.menuPadding
    spacing: 6

    // --- State: icon grid vs in-panel menu view ---
    property int selectedIndex: -1        // -1 = grid
    property var selectedItem: null       // SystemTrayItem
    property var menuStack: []            // submenu chain (QsMenuEntry), innermost last

    readonly property var currentMenu: menuStack.length > 0
        ? menuStack[menuStack.length - 1]
        : (selectedItem && selectedItem.hasMenu ? selectedItem.menu : null)

    // Items pinned to the bar (rendered there, hidden from this grid).
    readonly property var pinnedIds: ["cachy-update", "arch-update"]

    // Grid model = visible tray items minus the pinned ones.
    readonly property var gridItems: {
        let out = [];
        let items = SystemTray.items.values;
        for (let i = 0; i < items.length; i++) {
            let it = items[i];
            if (it.status === Status.Passive) continue;
            if (pinnedIds.indexOf((it.id || "").toLowerCase()) >= 0) continue;
            out.push(it);
        }
        return out;
    }

    // DBusMenu labels arrive with mnemonic markup (<u>x</u>) — plain text here.
    function cleanLabel(s) { return (s || "").replace(/<\/?u>/g, ""); }

    function showItem(item) {
        menuStack = [];
        selectedItem = item;
        selectedIndex = 0;
    }

    // Open a specific item's menu by id, regardless of grid filtering.
    // Used by the bar-pinned update icon (shell openTrayItem).
    function showMenuById(itemId) {
        let want = (itemId || "").toLowerCase();
        let items = SystemTray.items.values;
        for (let i = 0; i < items.length; i++) {
            if ((items[i].id || "").toLowerCase() === want) { showItem(items[i]); return; }
        }
    }

    function backToList() {
        menuStack = [];
        selectedIndex = -1;
        selectedItem = null;
    }

    // Back arrow: up one submenu level, or out to the grid.
    function back() {
        if (menuStack.length > 0) menuStack = menuStack.slice(0, -1);
        else backToList();
    }

    // The selected item's app may quit while its menu is open.
    Connections {
        target: SystemTray.items
        function onValuesChanged() {
            if (!trayRoot.selectedItem) return;
            let items = SystemTray.items.values;
            for (let i = 0; i < items.length; i++)
                if (items[i] === trayRoot.selectedItem) return;
            trayRoot.backToList();
        }
    }

    QsMenuOpener { id: opener; menu: trayRoot.currentMenu }

    // =======================================================================
    // ICON GRID VIEW
    // =======================================================================

    Column {
        width: parent.width
        spacing: 8
        visible: trayRoot.selectedIndex === -1

        Text {
            text: "System Tray"; color: Theme.accent
            font.family: Theme.fontFamily; font.pixelSize: Config.menuHeaderSize; font.weight: Font.DemiBold
        }
        Rectangle { width: parent.width; height: 1; color: Theme.fgAlpha(Config.alphaSeparator) }

        Flow {
            width: parent.width
            spacing: 6
            visible: trayRoot.gridItems.length > 0

            Repeater {
                model: trayRoot.gridItems

                Rectangle {
                    id: trayIcon
                    required property var modelData
                    width: 36; height: 36; radius: Config.radiusControl
                    color: trayIconMa.containsMouse ? Theme.fgAlpha(Config.alphaHover) : "transparent"

                    IconImage {
                        anchors.centerIn: parent
                        source: trayIcon.modelData.icon
                        implicitSize: 20
                        visible: trayIcon.modelData.icon !== ""
                    }
                    Text {
                        anchors.centerIn: parent
                        visible: trayIcon.modelData.icon === ""
                        text: ""; color: Theme.fgAlpha(Config.alphaMuted)
                        font.family: Theme.fontFamily; font.pixelSize: 18
                    }

                    // Hover tooltip
                    Rectangle {
                        visible: trayIconMa.containsMouse
                        color: Theme.bgAlpha(0.92)
                        border.color: Theme.fgAlpha(Config.alphaBorder); border.width: 1
                        radius: Config.radiusControl
                        width: tooltipText.implicitWidth + 16
                        height: tooltipText.implicitHeight + 8
                        anchors.top: parent.bottom; anchors.topMargin: 4
                        anchors.horizontalCenter: parent.horizontalCenter
                        z: 100

                        Text {
                            id: tooltipText
                            anchors.centerIn: parent
                            text: trayIcon.modelData.tooltipTitle || trayIcon.modelData.title || trayIcon.modelData.id || ""
                            color: Theme.fg; font.family: Theme.fontFamily
                            font.pixelSize: Config.textSmall
                        }
                    }

                    MouseArea {
                        id: trayIconMa; anchors.fill: parent; hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton

                        onClicked: function(mouse) {
                            let item = trayIcon.modelData;
                            if (mouse.button === Qt.MiddleButton) item.secondaryActivate();
                            else if (mouse.button === Qt.RightButton || item.onlyMenu) trayRoot.showItem(item);
                            else item.activate();
                        }
                    }
                }
            }
        }

        Text {
            visible: trayRoot.gridItems.length === 0
            text: "No tray items"; color: Theme.fgAlpha(Config.alphaMuted)
            font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
        }
    }

    // =======================================================================
    // MENU VIEW — selected item's DBusMenu (submenus drill down in place)
    // =======================================================================

    Column {
        id: menuView
        width: parent.width
        spacing: 4
        visible: trayRoot.selectedIndex !== -1 && trayRoot.selectedItem !== null

        Row {
            width: parent.width; spacing: 8

            Text {
                text: "󰅁"; color: Theme.fgAlpha(Config.alphaSecondary)
                font.family: Theme.fontFamily; font.pixelSize: Config.menuIconSize
                anchors.verticalCenter: parent.verticalCenter
                MouseArea {
                    anchors.fill: parent; anchors.margins: -6
                    cursorShape: Qt.PointingHandCursor
                    onClicked: trayRoot.back()
                }
            }

            IconImage {
                source: trayRoot.selectedItem ? trayRoot.selectedItem.icon : ""
                implicitSize: 16
                anchors.verticalCenter: parent.verticalCenter
                visible: source != ""
            }

            Text {
                text: {
                    if (!trayRoot.selectedItem) return "";
                    if (trayRoot.menuStack.length > 0)
                        return trayRoot.cleanLabel(trayRoot.menuStack[trayRoot.menuStack.length - 1].text);
                    return trayRoot.selectedItem.title || trayRoot.selectedItem.id || "Menu";
                }
                color: Theme.accent; font.family: Theme.fontFamily
                font.pixelSize: Config.menuHeaderSize; font.weight: Font.DemiBold
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - 50; elide: Text.ElideRight
            }
        }

        Rectangle { width: parent.width; height: 1; color: Theme.fgAlpha(Config.alphaSeparator) }

        Column {
            width: parent.width; spacing: 0

            Repeater {
                model: opener.children.values

                Item {
                    id: entryItem
                    required property var modelData     // QsMenuEntry
                    width: menuView.width
                    height: modelData.isSeparator ? 9 : 32

                    // Separator
                    Rectangle {
                        visible: entryItem.modelData.isSeparator
                        anchors.centerIn: parent
                        width: parent.width; height: 1
                        color: Theme.fgAlpha(Config.alphaSeparator)
                    }

                    // Entry row
                    Rectangle {
                        visible: !entryItem.modelData.isSeparator
                        anchors.fill: parent; radius: Config.radiusControl
                        color: entryMa.containsMouse && entryItem.modelData.enabled
                            ? Theme.fgAlpha(Config.alphaHover) : "transparent"
                        opacity: entryItem.modelData.enabled ? 1.0 : 0.45

                        Row {
                            anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8
                            spacing: 8

                            // Check / radio indicator
                            Text {
                                readonly property int kind: entryItem.modelData.buttonType
                                readonly property bool on: entryItem.modelData.checkState === Qt.Checked
                                visible: kind !== QsMenuButtonType.None
                                text: kind === QsMenuButtonType.RadioButton ? (on ? "󰄯" : "󰄰") : (on ? "󰄬" : "  ")
                                color: Theme.accent; font.family: Theme.fontFamily; font.pixelSize: 14
                                width: visible ? implicitWidth : 0
                                anchors.verticalCenter: parent.verticalCenter
                            }

                            IconImage {
                                source: entryItem.modelData.icon
                                implicitSize: 14
                                anchors.verticalCenter: parent.verticalCenter
                                visible: entryItem.modelData.icon !== ""
                            }

                            Text {
                                text: trayRoot.cleanLabel(entryItem.modelData.text)
                                textFormat: Text.PlainText
                                color: Theme.fg; font.family: Theme.fontFamily
                                font.pixelSize: Config.menuTextSize
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - 40; elide: Text.ElideRight
                            }

                            Text {
                                visible: entryItem.modelData.hasChildren
                                text: "󰅂"; color: Theme.fgAlpha(Config.alphaMuted)
                                font.family: Theme.fontFamily; font.pixelSize: Config.textSmall
                                anchors.verticalCenter: parent.verticalCenter
                            }
                        }

                        MouseArea {
                            id: entryMa; anchors.fill: parent; hoverEnabled: true
                            cursorShape: entryItem.modelData.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor

                            onClicked: {
                                let entry = entryItem.modelData;
                                if (!entry.enabled) return;

                                if (entry.hasChildren) {
                                    trayRoot.menuStack = trayRoot.menuStack.concat([entry]);
                                    return;
                                }

                                entry.triggered();
                                trayRoot.backToList();
                                ShellBus.call("closeMenu", "");
                            }
                        }
                    }
                }
            }
        }

        Text {
            visible: opener.children.values.length === 0
            text: "No menu entries"; color: Theme.fgAlpha(Config.alphaMuted)
            font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
        }
    }
}
