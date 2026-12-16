import QtQuick
import Quickshell
import Quickshell.Widgets
import Quickshell.Services.SystemTray
import "../../../globals"
import "../../controls"

// System tray page — native (Quickshell.Services.SystemTray).
// Quickshell is the StatusNotifierWatcher/host; item menus come from DBusMenu
// through QsMenuOpener and render inside this panel. No external daemon.
Column {
    id: trayRoot
    width: parent ? parent.width : Config.menuWidth - 2 * Config.menuPadding
    spacing: Config.gapItem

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
        spacing: Config.gapItem
        visible: trayRoot.selectedIndex === -1

        Flow {
            width: parent.width
            spacing: Config.gapTight
            visible: trayRoot.gridItems.length > 0

            Repeater {
                model: trayRoot.gridItems

                Rectangle {
                    id: trayIcon
                    required property var modelData
                    width: Config.inputHeight; height: Config.inputHeight
                    radius: Config.radiusControl
                    color: trayIconMa.containsMouse ? Theme.hoverBg : "transparent"
                    Behavior on color { enabled: !SystemState.themeSwitching; ColorAnim {} }

                    IconImage {
                        anchors.centerIn: parent
                        source: trayIcon.modelData.icon
                        implicitSize: Config.iconLg
                        visible: trayIcon.modelData.icon !== ""
                    }
                    Glyph {
                        anchors.centerIn: parent
                        visible: trayIcon.modelData.icon === ""
                        text: ""
                        size: Config.iconLg
                        color: Theme.fgAlpha(Config.alphaMuted)
                    }

                    Tooltip {
                        text: trayIcon.modelData.tooltipTitle || trayIcon.modelData.title || trayIcon.modelData.id || ""
                        shown: trayIconMa.containsMouse
                        side: "below"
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

        Label {
            visible: trayRoot.gridItems.length === 0
            text: "No tray items"
            color: Theme.fgAlpha(Config.alphaMuted)
        }
    }

    // =======================================================================
    // MENU VIEW — selected item's DBusMenu (submenus drill down in place)
    // =======================================================================

    Column {
        id: menuView
        width: parent.width
        spacing: Config.gapTight
        visible: trayRoot.selectedIndex !== -1 && trayRoot.selectedItem !== null

        ListRow {
            glyph: "󰅁"
            label: {
                if (!trayRoot.selectedItem) return "";
                if (trayRoot.menuStack.length > 0)
                    return trayRoot.cleanLabel(trayRoot.menuStack[trayRoot.menuStack.length - 1].text);
                return trayRoot.selectedItem.title || trayRoot.selectedItem.id || "Menu";
            }
            labelColor: Theme.accent
            labelBold: true
            onClicked: trayRoot.back()

            IconImage {
                source: trayRoot.selectedItem ? trayRoot.selectedItem.icon : ""
                implicitSize: Config.iconMd
                visible: source != ""
            }
        }

        Separator { gap: 0 }

        Column {
            width: parent.width

            Repeater {
                model: opener.children.values

                Item {
                    id: entryItem
                    required property var modelData     // QsMenuEntry
                    width: menuView.width
                    height: modelData.isSeparator ? Config.gapItem * 2 + 1 : Config.rowHeight

                    Separator { visible: entryItem.modelData.isSeparator; gap: Config.gapItem }

                    ListRow {
                        visible: !entryItem.modelData.isSeparator
                        readonly property int kind: entryItem.modelData.buttonType
                        readonly property bool on: entryItem.modelData.checkState === Qt.Checked
                        interactive: entryItem.modelData.enabled
                        opacity: entryItem.modelData.enabled ? 1 : Config.alphaDisabled
                        glyph: kind === QsMenuButtonType.RadioButton ? (on ? "󰄯" : "󰄰")
                             : (kind === QsMenuButtonType.CheckBox ? (on ? "󰄬" : " ") : "")
                        glyphColor: Theme.accent
                        label: trayRoot.cleanLabel(entryItem.modelData.text)
                        trailing: entryItem.modelData.hasChildren ? "󰅂" : ""

                        IconImage {
                            source: entryItem.modelData.icon
                            implicitSize: Config.iconSm
                            visible: entryItem.modelData.icon !== ""
                        }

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

        Label {
            visible: opener.children.values.length === 0
            text: "No menu entries"
            color: Theme.fgAlpha(Config.alphaMuted)
        }
    }
}
