pragma Singleton
import QtQuick

// User preferences — NOT overwritten by theme-switch
// Edit these values to customize behavior
QtObject {
    id: root

    // Bar position: "top" or "bottom" — toggled via IPC, persisted to disk
    property string barPosition: "top"

    // Panel opacity (fixed — window transparency is handled by Hyprland)
    readonly property real barOpacity: 1.0
    readonly property real menuOpacity: 1.0
    readonly property real osdOpacity: 1.0

    // Bar dimensions
    readonly property int barHeight: 22
    readonly property int barMargin: 4

    // Menu layout
    readonly property int menuWidth: 330
    readonly property int menuPadding: 14
    readonly property int menuHeaderSize: 16
    readonly property int menuTextSize: 14
    readonly property int menuIconSize: 16

    // Animation durations (ms)
    readonly property int animFast: 120
    readonly property int animNormal: 200
    readonly property int animSlow: 350

    // OSD display duration (ms)
    readonly property int osdTimeout: 2000

    // =========================================================================
    // Design System — Alpha Scale
    // All components use these values for consistent visual hierarchy
    // =========================================================================

    // Foreground alpha levels (applied via Theme.fgAlpha)
    readonly property real alphaBarIcon: 0.8         // Bar icons (default/non-status state)
    readonly property real alphaSecondary: 0.5       // Secondary text, labels, section headers
    readonly property real alphaMeta: 0.4            // Percentage values, status text, timestamps
    readonly property real alphaMuted: 0.3           // Disabled/empty states, subtle icons, dot separators
    readonly property real alphaTrack: 0.12          // Slider tracks, progress bar backgrounds
    readonly property real alphaSeparator: 0.08      // Section divider lines
    readonly property real alphaHover: 0.06          // List item hover background
    readonly property real alphaBorder: 0.15         // Menu/panel border

    // Active element alpha (applied via Theme.accentAlpha)
    readonly property real alphaActiveButton: 0.2    // Selected button/chip background

    // Bar position toggle + persist
    function toggleBarPosition() {
        barPosition = (barPosition === "top") ? "bottom" : "top"
    }
}
