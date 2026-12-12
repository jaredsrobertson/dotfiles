import QtQuick
import "../../globals"

// Reusable toggle chip for control panels
// Usage: ToggleChip { active: condition; icon: "󰤨"; label: "WiFi"; sublabel: "Connected"; onClicked: action() }
Rectangle {
    id: root

    property bool active: false
    property string icon: ""
    property string label: ""
    property string sublabel: ""
    property real cellWidth: 0

    signal clicked()

    width: cellWidth
    height: 52
    radius: Config.radiusCard
    color: active
        ? Theme.accentAlpha(Config.alphaActiveButton)
        : Theme.fgAlpha(Config.alphaHover)
    border.color: active ? Theme.accent : "transparent"
    border.width: 1

    Row {
        anchors.left: parent.left; anchors.leftMargin: 10
        anchors.verticalCenter: parent.verticalCenter; spacing: 8

        Text {
            text: root.icon
            color: root.active ? Theme.accent : Theme.fgAlpha(Config.alphaMuted)
            font.family: Theme.fontFamily; font.pixelSize: 16
            anchors.verticalCenter: parent.verticalCenter
        }

        Column {
            anchors.verticalCenter: parent.verticalCenter; spacing: 1
            property real textW: root.cellWidth - 50

            Text {
                text: root.label
                color: root.active ? Theme.accent : Theme.fg
                font.family: Theme.fontFamily; font.pixelSize: Config.textSmall; font.weight: Font.DemiBold
                width: parent.textW; elide: Text.ElideRight
            }
            Text {
                text: root.sublabel
                color: Theme.fgAlpha(Config.alphaMeta)
                font.family: Theme.fontFamily; font.pixelSize: Config.textBadge
                width: parent.textW; elide: Text.ElideRight
            }
        }
    }

    MouseArea {
        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }

    Behavior on color { enabled: !SystemState.themeSwitching; ColorAnimation { duration: Config.animFast } }
}
