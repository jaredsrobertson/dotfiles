import QtQuick
import Quickshell
import "../../globals"

PanelWindow {
    id: root

    anchors {
        bottom: Config.barPosition === "top"
        top: Config.barPosition === "bottom"
    }

    margins {
        bottom: Config.barPosition === "top" ? 48 : 0
        top: Config.barPosition === "bottom" ? 48 : 0
    }

    implicitWidth: 250
    implicitHeight: 40
    color: "transparent"
    visible: false
    exclusionMode: ExclusionMode.Ignore

    property string icon: ""
    property int value: 0
    property string label: ""
    property bool showBar: true
    property bool capsLockOn: false
    property color barColor: Theme.accent

    Rectangle {
        anchors.fill: parent
        color: Theme.bgAlpha(Config.osdOpacity)
        border.color: Theme.fgAlpha(Config.alphaBorder)
        border.width: 1; radius: 8
        opacity: root.visible ? 1.0 : 0.0
        Behavior on opacity { NumberAnimation { duration: Config.animNormal; easing.type: Easing.OutQuint } }

        Row {
            anchors.fill: parent; anchors.margins: 12; spacing: 12
            visible: root.showBar
            Text { text: root.icon; color: Theme.fg; font.family: Theme.fontFamily; font.pixelSize: Theme.fontSizeIcon; anchors.verticalCenter: parent.verticalCenter }
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter; width: parent.width - 32; height: 5; radius: 3; color: Theme.fgAlpha(Config.alphaTrack)
                Rectangle { width: parent.width * (Math.min(root.value, 100) / 100); height: parent.height; radius: 3; color: root.barColor; Behavior on width { NumberAnimation { duration: 150; easing.type: Easing.OutQuint } } }
            }
        }
        Row {
            anchors.centerIn: parent; spacing: 10; visible: !root.showBar
            Text { text: root.icon; color: root.capsLockOn ? Theme.accent : Theme.fgAlpha(Config.alphaMeta); font.family: Theme.fontFamily; font.pixelSize: Theme.fontSizeIcon; anchors.verticalCenter: parent.verticalCenter }
            Text { text: root.label; color: root.capsLockOn ? Theme.fg : Theme.fgAlpha(Config.alphaMeta); font.family: Theme.fontFamily; font.pixelSize: Theme.fontSize; font.weight: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter }
        }
    }

    Timer { id: displayTimer; interval: Config.osdTimeout; repeat: false; onTriggered: root.visible = false }

    function showVolume(vol, isMuted) {
        root.showBar = true;
        root.icon = isMuted ? "󰝟" : "󰓃";
        root.barColor = isMuted ? Theme.red : Theme.accent;
        root.value = vol; root.visible = true; displayTimer.restart();
    }
    function showBrightness(bright) {
        root.showBar = true;
        root.icon = "󰃠"; root.barColor = Theme.yellow;
        root.value = bright; root.visible = true; displayTimer.restart();
    }
    function toggleCapsLock() {
        root.capsLockOn = !root.capsLockOn; root.showBar = false;
        root.icon = "󰪛"; root.label = root.capsLockOn ? "CAPS LOCK ON" : "CAPS LOCK OFF";
        root.visible = true; displayTimer.restart();
    }
}
