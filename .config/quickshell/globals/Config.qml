pragma Singleton
import QtQuick

// User preferences — NOT overwritten by theme-switch
// Edit these values to customize behavior
QtObject {
    id: root

    // Bar position: "top" or "bottom" — toggled via IPC
    property string barPosition: "top"

    // Transparency mode for panels/menus: "blur", "glass", or "opaque"
    //   blur   = bg color with opacity + compositor blur behind
    //   glass  = slightly lighter bg with high opacity
    //   opaque = solid bg color, no transparency
    property string transparencyMode: "opaque"

    // Opacity values per transparency mode
    readonly property real barOpacity: {
        if (transparencyMode === "blur") return 0.65
        if (transparencyMode === "glass") return 0.85
        return 1.0
    }

    readonly property real menuOpacity: {
        if (transparencyMode === "blur") return 0.75
        if (transparencyMode === "glass") return 0.90
        return 1.0
    }

    readonly property real osdOpacity: {
        if (transparencyMode === "blur") return 0.80
        if (transparencyMode === "glass") return 0.92
        return 1.0
    }

    // Bar dimensions
    readonly property int barHeight: 22
    readonly property int barMargin: 4

    // Animation durations (ms)
    readonly property int animFast: 120
    readonly property int animNormal: 200
    readonly property int animSlow: 350

    // OSD display duration (ms)
    readonly property int osdTimeout: 2000

    // Bar position toggle
    function toggleBarPosition() {
        barPosition = (barPosition === "top") ? "bottom" : "top"
    }

    // Transparency mode cycle
    function cycleTransparency() {
        if (transparencyMode === "opaque") transparencyMode = "blur"
        else if (transparencyMode === "blur") transparencyMode = "glass"
        else transparencyMode = "opaque"
    }
}
