import QtQuick
import "../../globals"

// One column of the keybinds overlay. Renders section headers + keybind rows
// from an array of {kind, action, combo}. Used twice (left/right) by
// KeybindsOverlay, replacing two verbatim-duplicated delegates.
Column {
    id: col
    property var entries: []
    spacing: 0

    Repeater {
        model: col.entries.length

        Item {
            id: del
            property var e: col.entries[index]
            width: col.width
            height: e.kind === "section" ? 30 : 28   // keep in sync with KeybindsOverlay split

            // Section header
            Text {
                visible: del.e.kind === "section"
                text: del.e.action
                color: Theme.accent
                font.family: Theme.fontFamily
                font.pixelSize: Config.menuTextSize
                font.weight: Font.DemiBold
                anchors.left: parent.left
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 4
            }

            // Keybind row
            Rectangle {
                visible: del.e.kind === "keybind"
                anchors.fill: parent
                radius: Config.radiusControl
                color: hov.containsMouse ? Theme.fgAlpha(Config.alphaHover) : "transparent"

                Text {
                    text: del.e.action
                    color: Theme.fg
                    font.family: Theme.fontFamily
                    font.pixelSize: Config.menuTextSize
                    anchors.left: parent.left; anchors.leftMargin: 6
                    anchors.right: badges.left; anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    elide: Text.ElideRight
                }

                Row {
                    id: badges
                    anchors.right: parent.right; anchors.rightMargin: 6
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 3

                    Repeater {
                        model: del.e.kind === "keybind" ? del.e.combo.split(" + ") : []

                        Rectangle {
                            required property string modelData
                            height: 20; radius: Config.radiusSmall
                            width: keyText.implicitWidth + 10
                            color: Theme.fgAlpha(Config.alphaTrack)
                            border.color: Theme.fgAlpha(Config.alphaSeparator)
                            border.width: 1

                            Text {
                                id: keyText
                                anchors.centerIn: parent
                                text: modelData
                                color: Theme.fgAlpha(Config.alphaBarIcon)
                                font.family: Theme.fontFamily
                                font.pixelSize: Config.textBadge
                                font.weight: Font.DemiBold
                            }
                        }
                    }
                }

                MouseArea { id: hov; anchors.fill: parent; hoverEnabled: true }
            }
        }
    }
}
