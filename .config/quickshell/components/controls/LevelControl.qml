import QtQuick
import "../../globals"

// Glyph + label + value header over a Slider. One layout for every level in
// the shell: volume, mic, brightness (interactive) and CPU / GPU / memory /
// disk meters (interactive: false, optional note line under the bar).
//   LevelControl { glyph: "󰓃"; label: "Volume"; value: Sound.volume
//                  valueText: Sound.volume + "%"; onMoved: v => Sound.setVolume(v)
//                  onGlyphClicked: Sound.toggleMute() }
Column {
    id: root

    property string glyph: ""
    property color glyphColor: Theme.fg
    property string label: ""
    property string valueText: ""
    property color valueColor: Theme.fgAlpha(Config.alphaMeta)
    property string extraText: ""                   // before the value (temperature)
    property color extraColor: Theme.fgAlpha(Config.alphaMeta)
    property string note: ""                        // under the bar (model name)
    property alias value: slider.value
    property alias fillColor: slider.fillColor
    property alias interactive: slider.interactive
    property alias commitMs: slider.commitMs
    property alias minPct: slider.minPct

    signal moved(int v)
    signal committed(int v)
    signal glyphClicked()

    width: parent ? parent.width : 0
    spacing: Config.gapTight

    Item {
        width: parent.width
        height: Config.controlSm

        Glyph {
            id: icon
            anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
            text: root.glyph
            color: root.glyphColor
            Behavior on color { enabled: !SystemState.themeSwitching; ColorAnim {} }
            MouseArea {
                anchors.fill: parent; anchors.margins: -Config.gapTight
                cursorShape: Qt.PointingHandCursor
                onClicked: root.glyphClicked()
            }
        }
        Label {
            anchors.left: icon.right; anchors.leftMargin: Config.gapItem
            anchors.verticalCenter: parent.verticalCenter
            text: root.label
        }
        Row {
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            spacing: Config.gapBlock
            Label {
                visible: text !== ""
                text: root.extraText
                color: root.extraColor
                Behavior on color { enabled: !SystemState.themeSwitching; ColorAnim {} }
            }
            Label { text: root.valueText; color: root.valueColor }
        }
    }

    Slider {
        id: slider
        width: parent.width
        onMoved: function(v) { root.moved(v) }
        onCommitted: function(v) { root.committed(v) }
    }

    Label {
        visible: text !== ""
        width: parent.width
        text: root.note
        size: Config.textSmall
        color: Theme.fgAlpha(Config.alphaMeta)
    }
}
