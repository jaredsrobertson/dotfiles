pragma Singleton
import QtQuick
import Quickshell

// Design tokens + user preferences (not touched by theme-switch). Every
// component takes sizes, radii, spacing, motion and alpha from here: no
// literals in components, so the shell reads as one family.
QtObject {
    id: root

    // Bar position: "top" or "bottom" — toggled via IPC, persisted to disk
    property string barPosition: "top"
    readonly property bool barTop: barPosition === "top"

    // =========================================================================
    // Geometry
    // =========================================================================

    // One edge gap everywhere = Hyprland general:gaps_out (appearance.lua), so
    // the bar, panels, popups and windows share their outer edges.
    readonly property int edge: 5

    readonly property int barHeight: 22
    readonly property int barMargin: edge
    // Distance from the screen edge (bar side) to a panel under the bar.
    readonly property int belowBar: barHeight + 2 * edge

    // Panel widths
    readonly property int menuWidthNarrow: 340    // launcher
    readonly property int menuWidth: 480          // control center menu
    readonly property int menuWidthWide: 720      // theme picker
    readonly property int notifWidth: 360
    readonly property int osdWidth: 360
    // Large overlays (keybinds, clipboard, music): same box as the boot
    // terminal (rules.lua), shrunk to fit smaller screens (overlayMargin).
    readonly property int overlayWidth: 1440
    readonly property int overlayHeight: 900
    readonly property int overlayMargin: 48

    // =========================================================================
    // Type scale (text) and icon scale (Nerd Font glyphs)
    // =========================================================================

    readonly property int textHeader: 16       // page / card headers
    readonly property int textBody: 14         // body
    readonly property int textSmall: 12        // secondary lines
    readonly property int textMeta: 11         // meta, hints, footers
    readonly property int textBadge: 10        // badges, key caps

    readonly property int iconSm: 14           // inline, list rows
    readonly property int iconMd: 16           // bar, control headers
    readonly property int iconLg: 20           // transport, emphasis
    readonly property int iconXl: 24           // OSD
    readonly property int displaySm: 28        // empty states, big buttons
    readonly property int displayLg: 64        // cover placeholder

    // =========================================================================
    // Radii — pills (radius = height / 2) are shapes, not tokens
    // =========================================================================

    readonly property int radiusPanel: 12      // panels, overlays, OSD, popups (= Hyprland rounding)
    readonly property int radiusCard: 8        // cards, chips, thumbnails, art
    readonly property int radiusControl: 6     // inputs, buttons, list rows
    readonly property int radiusSmall: 4       // badges, key caps

    // =========================================================================
    // Spacing — 4 px grid
    // =========================================================================

    readonly property int gapTight: 4          // icon to text, inside a control
    readonly property int gapItem: 8           // between items in a block
    readonly property int gapBlock: 12         // between blocks
    readonly property int menuPadding: 16      // menu / launcher panels
    readonly property int overlayPadding: 24   // centered overlays
    readonly property int panelBottom: 16      // footer distance from panel bottom
    readonly property int rowPadding: 8        // row content inset

    // =========================================================================
    // Control heights
    // =========================================================================

    readonly property int controlSm: 24        // section headers, small buttons, inputs in rows
    readonly property int rowHeight: 32        // list rows, buttons
    readonly property int inputHeight: 36      // search fields
    readonly property int chipHeight: 52       // toggle chips
    readonly property int trackHeight: 4       // slider / meter tracks
    readonly property int switchWidth: 36
    readonly property int switchHeight: 20
    readonly property int footerFilterWidth: 260

    // =========================================================================
    // Motion — one curve family, shared with Hyprland (appearance.lua curves
    // "std" and "exit"). Enter/expand: std. Dismiss: exit, shorter.
    // No overshoot anywhere.
    // =========================================================================

    readonly property int animFast: 120        // hover, color, press
    readonly property int animNormal: 200      // expand, morph, slide
    readonly property int animEnter: 220       // panel open
    readonly property int animExit: 140        // panel close
    readonly property int animPulse: 600       // loading pulse half-cycle
    readonly property int pageShift: 16        // menu page slide distance
    readonly property real enterScale: 0.97    // centered overlays grow from

    readonly property var curveStd: [0.22, 1, 0.36, 1, 1, 1]
    readonly property var curveExit: [0.3, 0, 0.8, 0.15, 1, 1]

    // OSD
    readonly property int osdTimeout: 2000
    readonly property int osdOffset: 48        // from the screen edge opposite the bar

    // =========================================================================
    // Alpha scale (text and strokes on solid surfaces)
    // =========================================================================

    readonly property real alphaBarIcon: 0.8
    readonly property real alphaSecondary: 0.5
    readonly property real alphaMeta: 0.4
    readonly property real alphaMuted: 0.3
    readonly property real alphaTrack: 0.12
    readonly property real alphaSeparator: 0.08
    readonly property real alphaBorder: 0.15
    readonly property real alphaActive: 0.2    // accent tint of selected/active items
    readonly property real alphaDisabled: 0.5

    // =========================================================================
    // Paths — HOME resolved synchronously so they are right from frame one
    // =========================================================================

    property string homeDir: {
        let h = Quickshell.env("HOME");
        return (h && h.length > 0) ? h : "/tmp";
    }
    readonly property string configDir: homeDir + "/.config"
    readonly property string scriptsDir: configDir + "/scripts"
    readonly property string stateDir: homeDir + "/.local/state/quickshell"
    readonly property string runtimeDir: Quickshell.env("XDG_RUNTIME_DIR") || "/tmp"

    function toggleBarPosition() {
        barPosition = (barPosition === "top") ? "bottom" : "top"
    }
}
