import QtQuick
import Quickshell
import Quickshell.Wayland
import "../../globals"

PanelWindow {
    id: root

    anchors {
        top: Config.barPosition === "top"
        bottom: Config.barPosition === "bottom"
        left: true
        right: true
    }

    margins {
        top: Config.barPosition === "top" ? Config.barMargin : 0
        bottom: Config.barPosition === "bottom" ? Config.barMargin : 0
        left: Config.barMargin
        right: Config.barMargin
    }

    implicitHeight: Config.barHeight
    color: "transparent"

    // LEFT: Media (conditional)
    Media {
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        anchors.leftMargin: 8
    }

    // CENTER: Workspaces
    Workspaces {
        anchors.centerIn: parent
    }

    // RIGHT: System info cluster
    Row {
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        height: parent.height
        spacing: 4
        rightPadding: 8



        Tray {
            anchors.verticalCenter: parent.verticalCenter
        }

        CachyUpdate {
            anchors.verticalCenter: parent.verticalCenter
        }

        Audio {
            anchors.verticalCenter: parent.verticalCenter
        }

        PcInfo {
            anchors.verticalCenter: parent.verticalCenter
        }

        Network {
            anchors.verticalCenter: parent.verticalCenter
        }

        Battery {
            anchors.verticalCenter: parent.verticalCenter
        }

        Clock {
            anchors.verticalCenter: parent.verticalCenter
        }

        ControlCenter {
            anchors.verticalCenter: parent.verticalCenter
        }
    }
}
