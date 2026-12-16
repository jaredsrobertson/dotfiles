import QtQuick
import "../../globals"

// Quick-settings toggle chip.
//   ToggleChip { active: on; icon: "󰤨"; label: "WiFi"; sublabel: "Connected"; onClicked: toggle() }
Rectangle {
    id: root

    property bool active: false
    property string icon: ""
    property string label: ""
    property string sublabel: ""
    property real cellWidth: 0
    readonly property bool hovered: ma.containsMouse

    signal clicked()

    width: cellWidth
    height: Config.chipHeight
    radius: Config.radiusCard
    color: active ? Theme.activeBg : (hovered ? Theme.hoverBg : Theme.cardBg)
    border.color: active ? Theme.accent : "transparent"
    border.width: 1
    Behavior on color { enabled: !SystemState.themeSwitching; ColorAnim {} }

    Glyph {
        id: glyph
        anchors.left: parent.left; anchors.leftMargin: Config.gapBlock
        anchors.verticalCenter: parent.verticalCenter
        text: root.icon
        color: root.active ? Theme.accent : Theme.fgAlpha(Config.alphaMuted)
    }

    Column {
        anchors.left: glyph.right; anchors.leftMargin: Config.gapItem
        anchors.right: parent.right; anchors.rightMargin: Config.gapItem
        anchors.verticalCenter: parent.verticalCenter
        spacing: 1

        Label {
            width: parent.width
            text: root.label
            size: Config.textSmall
            bold: true
            color: root.active ? Theme.accent : Theme.fg
        }
        Label {
            width: parent.width
            text: root.sublabel
            size: Config.textBadge
            color: Theme.fgAlpha(Config.alphaMeta)
        }
    }

    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }
}
