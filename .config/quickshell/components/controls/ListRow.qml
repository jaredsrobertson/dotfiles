import QtQuick
import "../../globals"

// Standard list row: background states, leading glyph, label (+ sublabel),
// trailing text, click. Extra trailing items (buttons) go in as children.
//   ListRow { glyph: "󰂯"; label: name; trailing: "80%"; current: isDefault
//             onClicked: connect() }
//
// Background: current (the active one) = activeBg, keyboard cursor
// (selected) or hover = hoverBg.
Rectangle {
    id: root

    property string glyph: ""
    property color glyphColor: current ? Theme.accent : Theme.fgAlpha(Config.alphaSecondary)
    property string label: ""
    property color labelColor: current ? Theme.accent : Theme.fg
    property bool labelBold: current
    property string sublabel: ""
    property string trailing: ""
    property color trailingColor: Theme.fgAlpha(Config.alphaMeta)
    property bool selected: false
    property bool current: false
    property bool interactive: true
    property bool busy: false
    readonly property bool hovered: ma.containsMouse
    default property alias extra: slot.data

    signal clicked(var mouse)

    width: parent ? parent.width : 0
    height: sublabel !== "" ? Config.rowHeight + Config.gapBlock : Config.rowHeight
    radius: Config.radiusControl
    color: current ? Theme.activeBg
         : (selected || (hovered && interactive)) ? Theme.hoverBg : "transparent"
    opacity: busy ? Config.alphaDisabled : 1
    Behavior on color { enabled: !SystemState.themeSwitching; ColorAnim {} }

    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        enabled: root.interactive
        cursorShape: Qt.PointingHandCursor
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: function(mouse) { root.clicked(mouse) }
    }

    Glyph {
        id: lead
        visible: root.glyph !== ""
        anchors.left: parent.left; anchors.leftMargin: Config.rowPadding
        anchors.verticalCenter: parent.verticalCenter
        width: visible ? Config.iconMd + Config.gapTight : 0
        size: Config.iconSm
        text: root.glyph
        color: root.glyphColor
    }

    Column {
        anchors.left: lead.visible ? lead.right : parent.left
        anchors.leftMargin: lead.visible ? Config.gapTight : Config.rowPadding
        anchors.right: tail.left; anchors.rightMargin: Config.gapItem
        anchors.verticalCenter: parent.verticalCenter
        spacing: 1

        Label {
            width: parent.width
            text: root.label
            color: root.labelColor
            bold: root.labelBold
        }
        Label {
            visible: text !== ""
            width: parent.width
            text: root.sublabel
            size: Config.textMeta
            color: Theme.fgAlpha(Config.alphaMeta)
        }
    }

    Row {
        id: tail
        anchors.right: parent.right; anchors.rightMargin: Config.rowPadding
        anchors.verticalCenter: parent.verticalCenter
        spacing: Config.gapItem

        Label {
            visible: text !== ""
            anchors.verticalCenter: parent.verticalCenter
            text: root.trailing
            size: Config.textMeta
            color: root.trailingColor
        }
        Row {
            id: slot
            anchors.verticalCenter: parent.verticalCenter
            spacing: Config.gapItem
        }
    }
}
