import QtQuick
import Quickshell
import "../../globals"

// Bar clock — BarButton with a text override. Opens the calendar page.
BarButton {
    text: sysClock.hours.toString().padStart(2, '0') + ":" + sysClock.minutes.toString().padStart(2, '0')
    bold: true
    glyphColor: Theme.fg
    menuPage: "calendar"

    SystemClock { id: sysClock }
}
