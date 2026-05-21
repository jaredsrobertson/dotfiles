pragma Singleton
import QtQuick
import Quickshell

// User preferences — NOT overwritten by theme-switch
QtObject {
    id: root

    // Bar position: "top" or "bottom" — toggled via IPC, persisted to disk
    property string barPosition: "top"

    // Panel opacity (fixed — window transparency handled by Hyprland)
    readonly property real barOpacity: 1.0
    readonly property real menuOpacity: 1.0
    readonly property real osdOpacity: 1.0

    // Bar dimensions
    readonly property int barHeight: 22
    readonly property int barMargin: 4

    // =========================================================================
    // Menu Grid System — consistent widths across all panels
    // =========================================================================

    readonly property int menuWidthNarrow: 340    // Launcher, compact panels
    readonly property int menuWidthMedium: 480    // Unified menu, clipboard text
    readonly property int menuWidthWide: 720      // Music menu, full overlays
    readonly property int menuWidthOverlay: 1200  // Keybinds, clipboard (images)

    // Legacy alias (components referencing menuWidth get medium by default)
    readonly property int menuWidth: menuWidthMedium

    // Menu layout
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

    // Home directory — resolved synchronously from $HOME at component init via
    // Quickshell.env(). This eliminates the async-detect race entirely (no
    // hardcoded /home/<user>; scriptsDir/configDir/stateDir are correct from the
    // first frame). shell.qml's detectHome still runs as a belt-and-suspenders
    // fallback in case env() ever returns null.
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
