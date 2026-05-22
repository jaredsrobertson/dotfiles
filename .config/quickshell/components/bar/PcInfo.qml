import QtQuick
import "../../globals"

BarButton {
    glyph: "󰍛"
    menuPage: "pcinfo"
    animateColor: true
    glyphColor: SystemState.cpuTemp >= 90 ? Theme.red
        : (SystemState.cpuTemp >= 75 ? Theme.yellow : Theme.fgAlpha(Config.alphaBarIcon))
}
