import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../../globals"

PanelWindow {
    id: root

    // Full-screen transparent overlay — catches clicks outside menu to dismiss
    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    exclusionMode: ExclusionMode.Ignore
    color: "transparent"

    // Request keyboard input from the compositor while menu is visible
    // Without this, layer-shell surfaces receive no key events at all
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

    property string currentPage: "all"
    property string requestedPage: ""
    property real contentHeight: pageLoader.item ? pageLoader.item.height + 2 * Config.menuPadding : 100

    function setPage(page) {
        if (root.currentPage === page) return;
        root.requestedPage = page;
        fadeAnim.start();
    }

    onVisibleChanged: {
        if (visible) {
            refreshIpc.running = true;
            backdrop.forceActiveFocus();
        }
    }
    Process { id: refreshIpc; command: ["bash", "-c", "quickshell ipc call shell refreshVolume && quickshell ipc call shell refreshBrightness && quickshell ipc call shell refreshWifi && quickshell ipc call shell refreshPowerProfile"] }

    onCurrentPageChanged: {
        pageLoader.source = getPageSource(currentPage);
    }

    function getPageSource(page) {
        switch (page) {
            case "volume":   return "pages/VolumePage.qml";
            case "wifi":     return "pages/WifiPage.qml";
            case "battery":  return "pages/BatteryPage.qml";
            case "calendar": return "pages/CalendarPage.qml";
            case "tray":     return "pages/TrayPage.qml";
            default:         return "pages/AllPage.qml";
        }
    }

    // --- Backdrop: catches outside clicks and keyboard events ---
    MouseArea {
        id: backdrop
        anchors.fill: parent
        focus: true

        onClicked: closeMenuIpc.running = true

        Keys.onPressed: function(event) {
            if (event.key === Qt.Key_Escape) {
                closeMenuIpc.running = true;
                event.accepted = true;
            } else if (event.key === Qt.Key_Left) {
                let pages = ["tray", "volume", "wifi", "battery", "calendar", "all"];
                let idx = pages.indexOf(root.currentPage);
                if (idx > 0) root.setPage(pages[idx - 1]);
                event.accepted = true;
            } else if (event.key === Qt.Key_Right) {
                let pages = ["tray", "volume", "wifi", "battery", "calendar", "all"];
                let idx = pages.indexOf(root.currentPage);
                if (idx < pages.length - 1) root.setPage(pages[idx + 1]);
                event.accepted = true;
            }
        }
    }
    Process { id: closeMenuIpc; command: ["quickshell", "ipc", "call", "shell", "closeMenu"] }

    // --- Menu container — anchored to top-right or bottom-right ---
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
        radius: 8
        clip: true

        Behavior on height { NumberAnimation { duration: Config.animNormal; easing.type: Easing.OutQuint } }

        // Swallow clicks inside the menu so they don't hit the backdrop
        MouseArea {
            anchors.fill: parent
            onClicked: function(mouse) { /* absorb */ }
        }

        Flickable {
            id: flick
            anchors.fill: parent; anchors.margins: Config.menuPadding
            contentHeight: pageLoader.item ? pageLoader.item.height : 0
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Loader {
                id: pageLoader
                width: parent.width
                asynchronous: false
                source: getPageSource(root.currentPage)
            }
        }

        // Fade gradient at bottom for scrollable content
        Rectangle {
            anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
            anchors.bottomMargin: 1; anchors.leftMargin: 1; anchors.rightMargin: 1
            height: 20; radius: 8
            visible: flick.contentHeight > flick.height
            gradient: Gradient {
                GradientStop { position: 0.0; color: "transparent" }
                GradientStop { position: 1.0; color: Theme.bgAlpha(Config.menuOpacity) }
            }
        }
    }

    // Page transition fade
    SequentialAnimation {
        id: fadeAnim
        NumberAnimation { target: pageLoader; property: "opacity"; to: 0; duration: 80 }
        ScriptAction { script: {
            root.currentPage = root.requestedPage;
        }}
        NumberAnimation { target: pageLoader; property: "opacity"; to: 1; duration: 80 }
    }
}
