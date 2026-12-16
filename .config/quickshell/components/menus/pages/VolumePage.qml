import QtQuick
import Quickshell
import "../../../globals"
import "../../controls"

// Output volume + device, microphone, brightness (Sound = PipeWire).
Column {
    id: volRoot
    width: parent ? parent.width : Config.menuWidth - 2 * Config.menuPadding
    spacing: Config.gapItem

    property bool outputExpanded: false

    VolumeControl {}

    CollapsibleHeader {
        label: "Output"
        trailingSmall: false
        trailingColor: Theme.fg
        trailingMaxWidth: width * 0.55
        trailing: Sound.label(Sound.sink)
        expanded: volRoot.outputExpanded
        onToggled: volRoot.outputExpanded = !volRoot.outputExpanded
    }

    Collapsible {
        expanded: volRoot.outputExpanded
        spacing: 2

        Repeater {
            model: Sound.sinks

            ListRow {
                required property var modelData
                readonly property bool isDefault: modelData === Sound.sink
                glyph: isDefault ? "󰄬" : "󰓃"
                label: Sound.label(modelData)
                current: isDefault
                onClicked: if (!isDefault) Sound.setDefaultSink(modelData)
            }
        }
    }

    Separator { gap: Config.gapTight }

    LevelControl {
        glyph: Sound.micMuted ? "󰍭" : "󰍬"
        glyphColor: Sound.micMuted ? Theme.red : Theme.fg
        label: "Microphone"
        value: Sound.micVolume
        valueText: Sound.micVolume + "%"
        fillColor: Sound.micMuted ? Theme.red : Theme.green
        onMoved: function(v) { Sound.setMicVolume(v) }
        onGlyphClicked: Sound.toggleMicMute()
    }

    Separator { gap: Config.gapTight; visible: SystemState.hasBacklight }

    BrightnessControl {}
}
