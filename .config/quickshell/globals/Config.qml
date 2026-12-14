pragma Singleton
import QtQuick
import Quickshell

// User preferences — NOT overwritten by theme-switch
QtObject {
    id: root

    // Bar position: "top" or "bottom" — toggled via IPC, persisted to disk
    property string barPosition: "top"

    // Panel opacity (fixed — window transparency handled by Hyprland)
    readonly property real menuOpacity: 1.0

    // Bar dimensions
    readonly property int barHeight: 22
    readonly property int barMargin: 4

    // =========================================================================
    // Menu Grid System — consistent widths across all panels
    // =========================================================================

    readonly property int menuWidthNarrow: 340    // Launcher, compact panels
    readonly property int menuWidthMedium: 480    // Unified menu, clipboard text
    readonly property int menuWidthWide: 720      // Music menu, full overlays
    // Large overlays (keybinds, clipboard, music): same box as the boot
    // terminal (rules.lua), shrunk to fit smaller screens (overlayMargin).
    readonly property int overlayWidth: 1440
    readonly property int overlayHeight: 900
    readonly property int overlayMargin: 48

    // Legacy alias (components referencing menuWidth get medium by default)
    readonly property int menuWidth: menuWidthMedium

    // Menu layout
    readonly property int menuPadding: 14      // dropdown panels (control center, launcher)
    readonly property int menuHeaderSize: 16   // type: page / card headers
    readonly property int menuTextSize: 14     // type: body
    readonly property int menuIconSize: 16

    // =========================================================================
    // Design System — shared layout tokens. Use these instead of literals so
    // every panel reads as one family.
    // =========================================================================

    // Type scale (header/body above): small labels, meta/hints, badges
    readonly property int textSmall: 12
    readonly property int textMeta: 11
    readonly property int textBadge: 10

    // Corner radii. Pills (radius = height / 2) are shapes, not tokens.
    readonly property int radiusPanel: 12      // every panel, overlay, OSD
    readonly property int radiusCard: 8        // cards, chips, thumbnails, art
    readonly property int radiusControl: 6     // inputs, buttons, tabs, list rows
    readonly property int radiusSmall: 4       // badges, key caps, inline fields

    // Spacing
    readonly property int overlayPadding: 24   // centered overlays
    readonly property int gapBlock: 12         // between blocks (search, separator, content)
    readonly property int gapItem: 6           // between items in a block
    readonly property int panelBottom: 16      // footer distance from panel bottom

    // Sizes
    readonly property int inputHeight: 36      // search fields
    readonly property int footerFilterWidth: 260 // filter field in overlay footers
    readonly property int rowHeight: 32        // single-line list rows in menus

    // Animation durations (ms)
    readonly property int animFast: 120
    readonly property int animNormal: 200

    // OSD display duration (ms)
    readonly property int osdTimeout: 2000

    // Home directory — resolved synchronously from $HOME via Quickshell.env(),
    // so scriptsDir/configDir/stateDir are correct from the first frame.
    property string homeDir: {
        let h = Quickshell.env("HOME");
        return (h && h.length > 0) ? h : "/tmp";
    }
    readonly property string configDir: homeDir + "/.config"
    readonly property string scriptsDir: configDir + "/scripts"
    readonly property string stateDir: homeDir + "/.local/state/quickshell"

    // =========================================================================
    // Design System — Alpha Scale
    // =========================================================================

    readonly property real alphaBarIcon: 0.8
    readonly property real alphaSecondary: 0.5
    readonly property real alphaMeta: 0.4
    readonly property real alphaMuted: 0.3
    readonly property real alphaTrack: 0.12
    readonly property real alphaSeparator: 0.08
    readonly property real alphaHover: 0.06
    readonly property real alphaBorder: 0.15

    // Active element alpha
    readonly property real alphaActiveButton: 0.2

    // Bar position toggle + persist
    function toggleBarPosition() {
        barPosition = (barPosition === "top") ? "bottom" : "top"
    }
}
