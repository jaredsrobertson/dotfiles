import QtQuick
import "../../globals"

// Bar percentage readout — BarButton with a text override instead of a glyph.
// Opens the battery menu page on click; self-hides when there is no battery.
BarButton {
    text: SystemState.battPercent.toString()
    bold: true
    menuPage: "battery"
    animateColor: true
    visible: SystemState.hasBattery
    glyphColor: {
        if (SystemState.isCharging) return Theme.green;
        if (SystemState.isBattLow) return Theme.red;
        return Theme.fg;
    }
}
