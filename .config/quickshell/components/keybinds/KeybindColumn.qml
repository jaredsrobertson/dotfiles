import QtQuick
import "../../globals"
import "../controls"

// One column of the keybinds overlay: section headers + keybind rows from an
// array of {kind, action, combo}. KeybindsOverlay repeats it per column and
// balances columns with the two heights below.
Column {
    id: col
    property var entries: []
    readonly property int sectionHeight: Config.rowHeight
    readonly property int rowHeight: Config.rowHeight - Config.gapTight

    Repeater {
        model: col.entries.length

        Item {
            id: del
            required property int index
            readonly property var e: col.entries[index]
            width: col.width
            height: e.kind === "section" ? col.sectionHeight : col.rowHeight

            // Section header
            Label {
                visible: del.e.kind === "section"
                anchors.left: parent.left; anchors.leftMargin: Config.gapTight
                anchors.bottom: parent.bottom; anchors.bottomMargin: Config.gapTight
                text: del.e.action
                bold: true
                color: Theme.accent
            }

            // Keybind row
            Rectangle {
                visible: del.e.kind === "keybind"
                anchors.fill: parent
                radius: Config.radiusControl
                color: hov.hovered ? Theme.hoverBg : "transparent"
                HoverHandler { id: hov }

                Label {
                    anchors.left: parent.left; anchors.leftMargin: Config.gapTight
                    anchors.right: badges.left; anchors.rightMargin: Config.gapItem
                    anchors.verticalCenter: parent.verticalCenter
                    text: del.e.action
                }

                Row {
                    id: badges
                    anchors.right: parent.right; anchors.rightMargin: Config.gapTight
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Config.gapTight

                    Repeater {
                        model: del.e.kind === "keybind" ? del.e.combo.split(" + ") : []

                        Rectangle {
                            required property string modelData
                            height: Config.controlSm - Config.gapTight
                            width: keyText.implicitWidth + 2 * Config.gapItem
                            radius: Config.radiusSmall
                            color: Theme.cardBg
                            border.color: Theme.borderColor
                            border.width: 1

                            Label {
                                id: keyText
                                anchors.centerIn: parent
                                text: modelData
                                size: Config.textBadge
                                bold: true
                                color: Theme.fgAlpha(Config.alphaBarIcon)
                            }
                        }
                    }
                }
            }
        }
    }
}
