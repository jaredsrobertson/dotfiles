import QtQuick
import "../../globals"

// Reusable collapsible section header: label on the left, optional trailing
// text (a count like "3", or a current value like "Cloudflare") + chevron on
// the right. Click anywhere toggles. The PARENT owns `expanded`; this emits
// toggled() so the caller flips its own state and shows/hides the body.
//
//   trailingSmall   true  -> 11px muted (count style, the default)
//                   false -> menuTextSize (value style)
//   trailingMaxWidth >0   -> right-aligned + elided to that width (long values)
Item {
    id: root

    property string label: ""
    property string trailing: ""
    property bool expanded: false
    property color trailingColor: Theme.fgAlpha(Config.alphaMuted)
    property bool trailingSmall: true
    property real trailingMaxWidth: 0

    signal toggled()

    width: parent ? parent.width : 100
    height: 24

    MouseArea {
        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
        onClicked: root.toggled()
    }

    Text {
        text: root.label
        color: Theme.fgAlpha(Config.alphaSecondary)
        font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
        anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
    }

    Text {
        id: trailingText
        text: root.trailing
        color: root.trailingColor
        font.family: Theme.fontFamily
        font.pixelSize: root.trailingSmall ? 11 : Config.menuTextSize
        anchors.right: chevron.left; anchors.rightMargin: 6
        anchors.verticalCenter: parent.verticalCenter
        visible: root.trailing !== ""
        width: root.trailingMaxWidth > 0 ? root.trailingMaxWidth : implicitWidth
        horizontalAlignment: root.trailingMaxWidth > 0 ? Text.AlignRight : Text.AlignLeft
        elide: root.trailingMaxWidth > 0 ? Text.ElideRight : Text.ElideNone
    }

    Text {
        id: chevron
        text: root.expanded ? "󰅃" : "󰅀"
        color: Theme.fgAlpha(Config.alphaMuted)
        font.family: Theme.fontFamily; font.pixelSize: 14
        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
    }
}
