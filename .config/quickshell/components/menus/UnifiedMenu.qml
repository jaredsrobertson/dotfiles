import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import "../../globals"
import "../controls"

// Control-center menu: one right-aligned panel under the bar whose pages
// (tray, volume, pcinfo, wifi, battery, calendar, all) morph into each other.
//
// Window: a fixed column on the right edge; input mask = the panel, so the
// rest of the screen (and the bar) stays live. Click-outside dismissal is a
// Hyprland focus grab that includes the bar windows: clicking another bar
// icon switches page in place instead of closing.
//
// Pages: the current one loads synchronously on open; the others preload
// asynchronously once the open animation has settled, and all stay alive
// until the menu closes, so switching never instantiates. Polling inside a
// page is gated on its `pageActive` (current + shown).
//
// Switch: outgoing and incoming page crossfade and slide (direction = page
// order, same as Left/Right) while the panel height eases to the new page.
// Inside a page, height follows content directly (Collapsible animates).
PanelWindow {
    id: root

    property bool shown: false
    property string currentPage: "all"

    // Set by shell IPC (openTrayItem): consumed when the tray page is ready.
    property string pendingItemId: ""

    // Battery page is dropped on machines with no battery (desktop).
    readonly property var pageOrder: SystemState.hasBattery
        ? ["tray", "volume", "pcinfo", "wifi", "battery", "calendar", "all"]
        : ["tray", "volume", "pcinfo", "wifi", "calendar", "all"]
    readonly property int currentIndex: pageOrder.indexOf(currentPage)

    readonly property var pageSources: ({
        "tray": "pages/TrayPage.qml", "volume": "pages/VolumePage.qml",
        "pcinfo": "pages/PcInfoPage.qml", "wifi": "pages/WifiPage.qml",
        "battery": "pages/BatteryPage.qml", "calendar": "pages/CalendarPage.qml",
        "all": "pages/AllPage.qml"
    })

    // settled: open animation done (preload + height easing enabled)
    property bool settled: false
    // switching: a page switch is animating (panel height eases)
    property bool switching: false

    function setPage(page) {
        if (currentPage === page || pageOrder.indexOf(page) < 0) return;
        switching = true;
        switchTimer.restart();
        currentPage = page;
        flick.contentY = 0;
    }

    // Open the tray page directly to a specific SNI item's menu (by id).
    function openTrayItemMenu(itemId) {
        pendingItemId = itemId;
        setPage("tray");
        let tray = pageItem("tray");
        if (tray) { tray.showMenuById(itemId); pendingItemId = ""; }
    }

    // Tray page back to its icon grid (the chevron opens the grid, never a
    // menu left over from the bar-pinned update icon).
    function resetTrayPage() {
        let tray = pageItem("tray");
        if (pendingItemId === "" && tray) tray.backToList();
    }

    function pageItem(page) {
        for (let i = 0; i < pages.count; i++) {
            let l = pages.itemAt(i);
            if (l && l.page === page && l.status === Loader.Ready) return l.item;
        }
        return null;
    }

    onShownChanged: {
        if (shown) {
            if (currentPage === "battery" && !SystemState.hasBattery) currentPage = "all";
            ShellBus.call("refreshAll", "");
            keys.forceActiveFocus();
            settleTimer.restart();
        } else {
            settled = false;
            settleTimer.stop();
        }
    }

    Timer { id: settleTimer; interval: Config.animEnter; onTriggered: root.settled = true }
    Timer { id: switchTimer; interval: Config.animNormal; onTriggered: root.switching = false }

    // --- Window -----------------------------------------------------------
    anchors { top: true; bottom: true; right: true }
    margins {
        top: Config.barTop ? Config.belowBar : Config.edge
        bottom: Config.barTop ? Config.edge : Config.belowBar
        right: Config.edge
    }
    implicitWidth: Config.menuWidth
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    visible: panel.present
    mask: Region { item: panel }
    WlrLayershell.namespace: "qs-menu"
    WlrLayershell.keyboardFocus: shown ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    HyprlandFocusGrab {
        active: root.shown && root.visible
        windows: [root].concat(ShellBus.bars)
        onCleared: if (root.shown) ShellBus.call("closeMenu", "")
    }

    Item {
        id: keys
        focus: true
        Keys.onPressed: function(event) {
            if (event.key === Qt.Key_Escape) {
                ShellBus.call("closeMenu", "");
            } else if (event.key === Qt.Key_Left) {
                if (root.currentIndex > 0) ShellBus.call("openMenu", root.pageOrder[root.currentIndex - 1]);
            } else if (event.key === Qt.Key_Right) {
                if (root.currentIndex < root.pageOrder.length - 1) ShellBus.call("openMenu", root.pageOrder[root.currentIndex + 1]);
            } else return;
            event.accepted = true;
        }
    }

    // --- Panel ------------------------------------------------------------
    ShellPanel {
        id: panel
        shown: root.shown
        fromY: Config.barTop ? -Config.gapItem : Config.gapItem
        transformOrigin: Config.barTop ? Item.TopRight : Item.BottomRight

        readonly property Item page: {
            if (pages.count === 0) return null;      // dependency: re-run once delegates exist
            let l = pages.itemAt(root.currentIndex);
            return l && l.item ? l.item : null;
        }
        readonly property real contentHeight: page ? page.height : 0

        width: parent.width
        height: Math.min(contentHeight + 2 * Config.menuPadding, parent.height)
        anchors.top: Config.barTop ? parent.top : undefined
        anchors.bottom: Config.barTop ? undefined : parent.bottom
        Behavior on height { enabled: root.settled && root.switching; Anim {} }

        Flickable {
            id: flick
            SmoothScroll { flickable: flick }
            anchors.fill: parent
            anchors.margins: Config.menuPadding
            contentHeight: panel.contentHeight
            boundsBehavior: Flickable.StopAtBounds
            clip: true

            Repeater {
                id: pages
                model: root.pageOrder

                Loader {
                    id: loader
                    required property string modelData
                    required property int index
                    readonly property string page: modelData
                    readonly property bool current: index === root.currentIndex
                    property bool seen: false
                    onCurrentChanged: if (current) seen = true

                    width: flick.width
                    active: panel.present && (current || seen || root.settled)
                    asynchronous: !current
                    source: root.pageSources[page]
                    enabled: current

                    opacity: current ? 1 : 0
                    visible: opacity > 0
                    x: current ? 0 : (index < root.currentIndex ? -Config.pageShift : Config.pageShift)
                    Behavior on opacity { enabled: root.settled; Anim {} }
                    Behavior on x { enabled: root.settled; Anim {} }

                    Binding {
                        when: loader.item !== null && loader.item.pageActive !== undefined
                        target: loader.item
                        property: "pageActive"
                        value: loader.current && root.shown
                    }

                    onActiveChanged: if (!active) seen = false
                    onLoaded: {
                        if (page === "tray" && root.pendingItemId !== "") {
                            item.showMenuById(root.pendingItemId);
                            root.pendingItemId = "";
                        }
                    }
                }
            }
        }

        ScrollFade { target: flick }
    }
}
