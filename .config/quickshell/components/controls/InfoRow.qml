import QtQuick
import "../../globals"

// Label / value line (details lists).  InfoRow { label: "Kernel"; value: k }
Item {
    id: root
    property string label: ""
    property string value: ""
    property color valueColor: Theme.fg

    width: parent ? parent.width : 0
    height: Config.controlSm

    Label {
        anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
        width: parent.width * 0.4
        text: root.label
        color: Theme.fgAlpha(Config.alphaSecondary)
    }
    Label {
        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
        width: parent.width * 0.6
        horizontalAlignment: Text.AlignRight
        text: root.value
        color: root.valueColor
    }
}
