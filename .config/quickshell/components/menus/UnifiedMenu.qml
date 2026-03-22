import QtQuick
import Quickshell
import Quickshell.Io
import "../../globals"

PanelWindow {
    id: root

    anchors {
        top: Config.barPosition === "top"
        bottom: Config.barPosition === "bottom"
        right: true
    }

    margins {
        top: Config.barPosition === "top" ? Config.barHeight + Config.barMargin + 4 : 0
        bottom: Config.barPosition === "bottom" ? Config.barHeight + Config.barMargin + 4 : 0
        right: 5
    }

    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    implicitWidth: Config.menuWidth
    implicitHeight: pageLoader.item ? pageLoader.item.height + 2 * Config.menuPadding : 100

    property string currentPage: "all"
    property string requestedPage: ""

    function setPage(page) {
        if (root.currentPage === page) return;
        root.requestedPage = page;
        fadeAnim.start();
    }

    onVisibleChanged: {
        if (visible) {
            refreshIpc.running = true;
        }
    }
    Process { id: refreshIpc; command: ["bash", "-c", "quickshell ipc call shell refreshVolume && quickshell ipc call shell refreshBrightness && quickshell ipc call shell refreshWifi && quickshell ipc call shell refreshPowerProfile && quickshell ipc call shell refreshNotifications"] }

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

    // Menu container
    Rectangle {
        anchors.fill: parent
        color: Theme.bgAlpha(Config.menuOpacity)
        border.color: Theme.fgAlpha(Config.alphaBorder)
        border.width: 1
        radius: 8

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
