import QtQuick
import "../../globals"

// Collapsible section header: label left, optional trailing text (a count, or
// a current value like "Cloudflare") + chevron right. Click anywhere toggles.
// The PARENT owns `expanded`; pair with a Collapsible body:
//   CollapsibleHeader { label: "Networks"; expanded: x; onToggled: x = !x }
//   Collapsible { expanded: x; ... }
//
//   trailingSmall   true  -> meta size, muted (count style, the default)
//                   false -> body size (value style)
//   trailingMaxWidth >0   -> right-aligned + elided to that width
Item {
    id: root

    property string label: ""
    property string trailing: ""
    property bool expanded: false
    property color trailingColor: Theme.fgAlpha(Config.alphaMuted)
    property bool trailingSmall: true
    property real trailingMaxWidth: 0

    signal toggled()

    width: parent ? parent.width : 0
    height: Config.controlSm

    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.toggled()
    }

    Label {
        anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
        text: root.label
        color: ma.containsMouse ? Theme.fg : Theme.fgAlpha(Config.alphaSecondary)
        Behavior on color { enabled: !SystemState.themeSwitching; ColorAnim {} }
    }

    Label {
        anchors.right: chevron.left; anchors.rightMargin: Config.gapItem
        anchors.verticalCenter: parent.verticalCenter
        visible: root.trailing !== ""
        text: root.trailing
        color: root.trailingColor
        size: root.trailingSmall ? Config.textMeta : Config.textBody
        width: root.trailingMaxWidth > 0 ? root.trailingMaxWidth : implicitWidth
        horizontalAlignment: root.trailingMaxWidth > 0 ? Text.AlignRight : Text.AlignLeft
    }

    Glyph {
        id: chevron
        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
        text: "󰅀"
        size: Config.iconSm
        color: Theme.fgAlpha(Config.alphaMuted)
        rotation: root.expanded ? 180 : 0
        Behavior on rotation { Anim {} }
    }
}
