import QtQuick
import Quickshell
import Quickshell.Wayland
import "../../globals"

PanelWindow {
    id: root

    WlrLayershell.namespace: "qs-bar"

    // Registered so the menu's focus grab lets bar clicks through (switch
    // pages instead of closing).
    Component.onCompleted: ShellBus.registerBar(root)
    Component.onDestruction: ShellBus.unregisterBar(root)

    anchors {
        top: Config.barTop
        bottom: !Config.barTop
        left: true
        right: true
    }

    margins {
        top: Config.barTop ? Config.barMargin : 0
        bottom: Config.barTop ? 0 : Config.barMargin
        left: Config.barMargin
        right: Config.barMargin
    }

    implicitHeight: Config.barHeight
    color: "transparent"

    // Stay awake / Gaming: block idle dim/lock/suspend while this window is
    // mapped. hypridle keeps running, so lid close still locks + suspends.
    IdleInhibitor {
        window: root
        enabled: Power.stayAwake || Power.gaming
    }

    // LEFT: Media (conditional)
    Media {
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        anchors.leftMargin: Config.gapTight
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
        spacing: 0
        rightPadding: Config.gapTight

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

        // Local agent: shown while `agent` runs voice or a request.
        // Click = push-to-talk (wakes a running `agent --voice`).
        BarButton {
            readonly property string st: ShellBus.agentState
            anchors.verticalCenter: parent.verticalCenter
            visible: st !== "" && st !== "idle"
            glyph: st === "speaking" ? "󰕾" : st === "thinking" ? "󰔟" : st === "recording" ? "󰍬" : "󰍮"
            glyphColor: st === "recording" ? Theme.red
                      : st === "listening" ? Theme.fgAlpha(Config.alphaBarIcon)
                      : Theme.accent
            animateColor: true
            onClicked: Quickshell.execDetached([Config.homeDir + "/.local/bin/agent", "--ptt"])
        }

        // Stay awake / Gaming indicator (opens the battery page)
        BarButton {
            anchors.verticalCenter: parent.verticalCenter
            visible: Power.stayAwake || Power.gaming
            glyph: Power.gaming ? "󰊴" : "󰅶"
            glyphColor: Theme.accent
            menuPage: "battery"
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
