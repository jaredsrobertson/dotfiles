import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../../globals"
import "../controls"

PanelWindow {
    id: root

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

    property string currentPage: "all"
    property string requestedPage: ""

    // Set by shell IPC (openTrayItem). When the tray page finishes loading,
    // its menu is opened straight to this item, then the id is cleared.
    property string pendingItemId: ""

    // Battery page is dropped from the nav order on machines with no battery
    // (desktop). Left/Right arrow nav and getPageSource both key off this, so a
    // missing battery page is simply unreachable rather than blank.
    readonly property var pageOrder: SystemState.hasBattery
        ? ["tray", "volume", "pcinfo", "wifi", "battery", "calendar", "all"]
        : ["tray", "volume", "pcinfo", "wifi", "calendar", "all"]

    property real contentHeight: pageLoader.item ? pageLoader.item.height + 2 * Config.menuPadding : 100

    function setPage(page) {
        if (root.currentPage === page) return;
        root.requestedPage = page;
        fadeAnim.start();
    }

    // Open the tray page directly to a specific SNI item's menu (by id).
    function openTrayItemMenu(itemId) {
        root.pendingItemId = itemId;
        if (root.currentPage === "tray") {
            // Already on the tray page — drive it directly.
            if (pageLoader.item && pageLoader.item.showMenuById) {
                pageLoader.item.showMenuById(itemId);
                root.pendingItemId = "";
            }
        } else {
            root.currentPage = "tray";   // onLoaded will consume pendingItemId
        }
    }

    // Reset the tray page back to its icon grid (used when the chevron opens
    // the tray page, so it never reappears mid-menu from a prior bar-icon use).
    function resetTrayPage() {
        if (pendingItemId === "" && pageLoader.item && pageLoader.item.backToList)
            pageLoader.item.backToList();
    }

    onVisibleChanged: {
        if (visible) {
            // If we somehow land on the battery page without a battery, fall back
            if (currentPage === "battery" && !SystemState.hasBattery) currentPage = "all";
            ShellBus.call("refreshAll", "");
            backdrop.forceActiveFocus();
        }
    }

    onCurrentPageChanged: {
        pageLoader.source = getPageSource(currentPage);
    }

    function getPageSource(page) {
        switch (page) {
            case "volume":   return "pages/VolumePage.qml";
            case "pcinfo":   return "pages/PcInfoPage.qml";
            case "wifi":     return "pages/WifiPage.qml";
            case "battery":  return "pages/BatteryPage.qml";
            case "calendar": return "pages/CalendarPage.qml";
            case "tray":     return "pages/TrayPage.qml";
            default:         return "pages/AllPage.qml";
        }
    }

    MouseArea {
        id: backdrop
        anchors.fill: parent
        focus: true

        onClicked: ShellBus.call("closeMenu", "")

        Keys.onPressed: function(event) {
            if (event.key === Qt.Key_Escape) {
                ShellBus.call("closeMenu", "");
                event.accepted = true;
            } else if (event.key === Qt.Key_Left) {
                let idx = root.pageOrder.indexOf(root.currentPage);
                if (idx > 0) root.setPage(root.pageOrder[idx - 1]);
                event.accepted = true;
            } else if (event.key === Qt.Key_Right) {
                let idx = root.pageOrder.indexOf(root.currentPage);
                if (idx < root.pageOrder.length - 1) root.setPage(root.pageOrder[idx + 1]);
                event.accepted = true;
            }
        }
    }

    Rectangle {
        id: menuRect
        width: Config.menuWidth
        anchors.right: parent.right
        anchors.rightMargin: 5
        anchors.top: Config.barPosition === "top" ? parent.top : undefined
        anchors.bottom: Config.barPosition === "bottom" ? parent.bottom : undefined
        anchors.topMargin: Config.barPosition === "top" ? Config.barHeight + Config.barMargin + 4 : 0
        anchors.bottomMargin: Config.barPosition === "bottom" ? Config.barHeight + Config.barMargin + 4 : 0
        height: Math.min(root.contentHeight, parent.height - Config.barHeight - Config.barMargin * 2 - 8)
        color: Theme.bgAlpha(Config.menuOpacity)
        border.color: Theme.fgAlpha(Config.alphaBorder)
        border.width: 1
        radius: Config.radiusPanel
        clip: true

        Behavior on height { NumberAnimation { duration: Config.animNormal; easing.type: Easing.OutQuint } }

        MouseArea {
            anchors.fill: parent
            onClicked: function(mouse) { /* absorb */ }
        }

        Flickable {
            id: flick
            SmoothScroll { flickable: flick }
            anchors.fill: parent; anchors.margins: Config.menuPadding
            contentHeight: pageLoader.item ? pageLoader.item.height : 0
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Loader {
                id: pageLoader
                width: parent.width
                asynchronous: false
                // Unload the page while the menu is hidden: page-level polls
                // (wifi scan 10s, bluetooth 5s) otherwise run forever in the
                // background after the menu closes on that page.
                active: root.visible
                source: getPageSource(root.currentPage)

                // When a page finishes loading and a tray item is pending,
                // drive the freshly-loaded TrayPage straight to that item's menu.
                onLoaded: {
                    if (root.pendingItemId !== "" && item && item.showMenuById) {
                        item.showMenuById(root.pendingItemId);
                        root.pendingItemId = "";
                    }
                }
            }
        }

        Rectangle {
            anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
            anchors.bottomMargin: 1; anchors.leftMargin: 1; anchors.rightMargin: 1
            height: 20; radius: Config.radiusPanel
            visible: flick.contentHeight > flick.height
            gradient: Gradient {
                GradientStop { position: 0.0; color: "transparent" }
                GradientStop { position: 1.0; color: Theme.bgAlpha(Config.menuOpacity) }
            }
        }
    }

    SequentialAnimation {
        id: fadeAnim
        NumberAnimation { target: pageLoader; property: "opacity"; to: 0; duration: 80 }
        ScriptAction { script: {
            root.currentPage = root.requestedPage;
        }}
        NumberAnimation { target: pageLoader; property: "opacity"; to: 1; duration: 80 }
    }
}
