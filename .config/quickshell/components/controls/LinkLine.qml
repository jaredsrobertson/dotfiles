import QtQuick
import "../../globals"

// One line of text parts; parts with an href are links (underline on hover).
// parts: [{ text, href }]  ·  links elide so the line stays one line.
Item {
    id: root
    property var parts: []
    property color color: Theme.fgAlpha(Config.alphaSecondary)
    property int pixelSize: Config.textSmall + 1
    property bool center: false
    signal activated(string href)

    implicitHeight: row.implicitHeight
    clip: true

    // Plain parts keep full width; links share what is left and elide
    FontMetrics { id: fm; font.family: Theme.fontFamily; font.pixelSize: root.pixelSize }
    readonly property real _plainW: parts.reduce((w, p) => w + (p.href ? 0 : fm.advanceWidth(p.text)), 0)
    readonly property real _linkW: parts.reduce((w, p) => w + (p.href ? fm.advanceWidth(p.text) : 0), 0)
    readonly property real _scale: _linkW > 0 ? Math.min(1, Math.max(0, width - _plainW) / _linkW) : 1

    Row {
        id: row
        x: root.center ? Math.max(0, (root.width - width) / 2) : 0
        Repeater {
            model: root.parts
            Text {
                required property var modelData
                readonly property bool isLink: !!modelData.href
                text: modelData.text
                width: isLink ? Math.max(24, Math.min(implicitWidth, Math.ceil(implicitWidth * root._scale)))
                              : implicitWidth
                elide: Text.ElideRight
                color: root.color
                font.family: Theme.fontFamily; font.pixelSize: root.pixelSize
                font.underline: isLink && lnMa.containsMouse
                MouseArea {
                    id: lnMa
                    anchors.fill: parent
                    enabled: parent.isLink
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.activated(parent.modelData.href)
                }
            }
        }
    }
}
