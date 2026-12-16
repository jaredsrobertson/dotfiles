import QtQuick
import "../../globals"

// Output volume (Sound = PipeWire). Glyph click = mute.
LevelControl {
    glyph: Sound.muted ? "󰝟" : "󰓃"
    glyphColor: Sound.muted ? Theme.red : Theme.fg
    label: "Volume"
    value: Sound.volume
    valueText: Sound.volume + "%"
    fillColor: Sound.muted ? Theme.red : Theme.accent
    onMoved: function(v) { Sound.setVolume(v) }
    onGlyphClicked: Sound.toggleMute()
}
