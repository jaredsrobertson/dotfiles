import QtQuick
import Quickshell
import "../../../globals"
import "../../controls"

Column {
    id: volRoot
    width: parent ? parent.width : Config.menuWidth - 2 * Config.menuPadding
    spacing: 10

    // --- State --- (devices and volumes come live from Sound / PipeWire)
    property bool outputExpanded: false

    // =========================================================================
    // Volume + Brightness (existing controls)
    // =========================================================================

    VolumeControl { width: parent.width }

    // =========================================================================
    // Output Device (collapsible)
    // =========================================================================

    CollapsibleHeader {
        label: "Output"
        trailingSmall: false
        trailingColor: Theme.fg
        trailingMaxWidth: width * 0.55
        trailing: Sound.label(Sound.sink)
        expanded: volRoot.outputExpanded
        onToggled: volRoot.outputExpanded = !volRoot.outputExpanded
    }

    // Output device list
    Column {
        width: parent.width; spacing: 0
        visible: volRoot.outputExpanded
        clip: true

        Repeater {
            model: Sound.sinks

            Rectangle {
                id: sinkDelegate
                required property var modelData
                readonly property bool isDefault: modelData === Sound.sink
                width: volRoot.width; height: Config.rowHeight; radius: Config.radiusControl
                color: sinkMa.containsMouse ? Theme.fgAlpha(Config.alphaHover) : "transparent"

                Row {
                    anchors.left: parent.left; anchors.leftMargin: 6
                    anchors.right: parent.right; anchors.rightMargin: 6
                    anchors.verticalCenter: parent.verticalCenter; spacing: 8

                    Text {
                        text: sinkDelegate.isDefault ? "󰄬" : "  "
                        color: Theme.accent; font.family: Theme.fontFamily; font.pixelSize: 14
                        width: 18
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    Text {
                        text: Sound.label(sinkDelegate.modelData)
                        color: sinkDelegate.isDefault ? Theme.accent : Theme.fg
                        font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                        font.weight: sinkDelegate.isDefault ? Font.DemiBold : Font.Normal
                        width: parent.width - 30; elide: Text.ElideRight
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }

                MouseArea {
                    id: sinkMa; anchors.fill: parent
                    hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: if (!sinkDelegate.isDefault) Sound.setDefaultSink(sinkDelegate.modelData)
                }
            }
        }
    }

    Rectangle { width: parent.width; height: 1; color: Theme.fgAlpha(Config.alphaSeparator) }

    // =========================================================================
    // Microphone
    // =========================================================================

    Column {
        width: parent.width; spacing: 6

        Item {
            width: parent.width; height: micIcon.implicitHeight
            Text {
                id: micIcon
                text: Sound.micMuted ? "󰍭" : "󰍬"
                color: Sound.micMuted ? Theme.red : Theme.fg
                font.family: Theme.fontFamily; font.pixelSize: Config.menuIconSize
                anchors.verticalCenter: parent.verticalCenter
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: Sound.toggleMicMute() }
            }
            Text {
                text: "Microphone"; color: Theme.fg
                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                anchors.left: micIcon.right; anchors.leftMargin: 8; anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                text: Sound.micVolume + "%"; color: Theme.fgAlpha(Config.alphaMeta)
                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            }
        }

        Slider {
            width: parent.width
            value: Sound.micVolume
            fillColor: Sound.micMuted ? Theme.red : Theme.green
            onMoved: function(v) { Sound.setMicVolume(v) }
        }
    }

    Rectangle { width: parent.width; height: 1; color: Theme.fgAlpha(Config.alphaSeparator) }

    // =========================================================================
    // Brightness
    // =========================================================================

    BrightnessControl { width: parent.width }
}
