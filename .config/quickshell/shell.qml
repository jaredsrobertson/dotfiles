import QtQuick
import Quickshell
import Quickshell.Io
import "globals"
import "components/bar"
import "components/menus"
import "components/osd"
import "components/launcher"
import "components/keybinds"
import "components/clipboard"
import "components/themes"
import "components/music"

ShellRoot {
    property bool barVisible: true
    property bool menuVisible: false
    property string menuPage: "all"
    property bool launcherVisible: false
    property string launcherQuery: ""
    property bool keybindsVisible: false
    property bool clipboardVisible: false
    property bool themesVisible: false
    property bool musicVisible: false
    property bool musicDetached: false       // music panel lives in a real window
    property bool _initialized: false

    // Preserve UI state across hot-reloads
    PersistentProperties {
        id: persist
        reloadableId: "shellState"
        property bool pMenuVisible: false
        property string pMenuPage: "all"
        property bool pLauncherVisible: false
        property string pLauncherQuery: ""
        property bool pKeybindsVisible: false
        property bool pClipboardVisible: false
        property bool pThemesVisible: false
        property bool pMusicVisible: false
        property bool pMusicDetached: false
    }

    onMenuVisibleChanged:      { if (_initialized) persist.pMenuVisible = menuVisible; monitors.menuActive = menuVisible; monitors.gpuActive = menuVisible && menuPage === "pcinfo" }
    onMenuPageChanged:         { if (_initialized) persist.pMenuPage = menuPage; monitors.gpuActive = menuVisible && menuPage === "pcinfo" }
    onLauncherVisibleChanged:  { if (_initialized) persist.pLauncherVisible = launcherVisible }
    onLauncherQueryChanged:    { if (_initialized) persist.pLauncherQuery = launcherQuery }
    onKeybindsVisibleChanged:  { if (_initialized) persist.pKeybindsVisible = keybindsVisible }
    onClipboardVisibleChanged: { if (_initialized) persist.pClipboardVisible = clipboardVisible }
    onThemesVisibleChanged:    { if (_initialized) persist.pThemesVisible = themesVisible }
    onMusicVisibleChanged:     { if (_initialized) persist.pMusicVisible = musicVisible }
    onMusicDetachedChanged:    { if (_initialized) persist.pMusicDetached = musicDetached }

    Component.onCompleted: {
        menuVisible = persist.pMenuVisible;
        menuPage = persist.pMenuPage;
        if (menuVisible) menu.currentPage = menuPage;
        launcherVisible = persist.pLauncherVisible;
        launcherQuery = persist.pLauncherQuery;
        if (launcherVisible && launcherQuery) launcher.prefill(launcherQuery);
        keybindsVisible = persist.pKeybindsVisible;
        clipboardVisible = persist.pClipboardVisible;
        themesVisible = persist.pThemesVisible;
        musicVisible = persist.pMusicVisible;
        musicDetached = persist.pMusicDetached;
        readBarPosition.running = true;
        monitors.start();
        Music.refresh();                 // starts the music daemon
        _initialized = true;
    }

    // =========================================================================
    // Components
    // =========================================================================

    // One bar per monitor (desktop, external display on the laptop)
    Variants {
        model: Quickshell.screens
        Bar {
            required property var modelData
            screen: modelData
            visible: barVisible
        }
    }
    UnifiedMenu { id: menu; visible: menuVisible }
    LauncherMenu { id: launcher; visible: launcherVisible }
    KeybindsOverlay { id: keybindsOverlay; visible: keybindsVisible }
    ClipboardOverlay { id: clipboardOverlay; visible: clipboardVisible }
    ThemeOverlay { id: themeOverlay; visible: themesVisible }
    MusicMenu { id: musicMenu; visible: musicVisible && !musicDetached }
    LazyLoader {
        active: musicDetached
        MusicWindow {}
    }
    Osd { id: osdPopup }

    // =========================================================================
    // System Monitors (extracted — all Process/Timer monitoring)
    // =========================================================================

    SystemMonitors { id: monitors }

    // =========================================================================
    // Persistent State — bar position + home dir
    // =========================================================================

    Process {
        id: readBarPosition
        command: ["bash", "-c", "cat $HOME/.local/state/quickshell/bar-position 2>/dev/null || echo top"]
        stdout: SplitParser { onRead: message => { let pos = message.trim(); if (pos === "top" || pos === "bottom") Config.barPosition = pos; } }
    }
    Process {
        id: writeBarPosition; property string pos: "top"
        command: ["bash", "-c", "mkdir -p $HOME/.local/state/quickshell && echo " + pos + " > $HOME/.local/state/quickshell/bar-position"]
    }

    Process { id: themeProcess }

    // =========================================================================
    // In-process calls from components (see globals/ShellBus.qml). Deferred one
    // event-loop turn so e.g. closeMenu never unloads the page mid-handler.
    // =========================================================================

    Connections {
        target: ShellBus
        function onCall(fn, arg) {
            Qt.callLater(function() {
                let f = ipc[fn];
                if (typeof f === "function") f(arg);
                else console.warn("ShellBus: unknown call", fn);
            });
        }
    }

    // =========================================================================
    // IPC Handler
    // =========================================================================

    IpcHandler {
        id: ipc
        target: "shell"

        function toggleBar(): void { barVisible = !barVisible }
        function toggleBarPosition(): void {
            barVisible = false;
            Config.toggleBarPosition();
            writeBarPosition.pos = Config.barPosition;
            writeBarPosition.running = true;
            barRepositionTimer.start();
        }
        function cycleTheme(): void { themeProcess.command = [Config.homeDir + "/.local/bin/theme-switch", "next"]; themeProcess.running = true; }
        function switchTheme(themeId: string): void { themeProcess.command = [Config.homeDir + "/.local/bin/theme-switch", themeId]; themeProcess.running = true; }

        function openMenu(page: string): void {
            if (menuVisible && menu.currentPage === page) menuVisible = false;
            else if (menuVisible) { menu.setPage(page); menuPage = page; }
            else {
                menu.currentPage = page;
                menuPage = page;
                if (page === "tray") menu.resetTrayPage();
                menuVisible = true;
            }
        }
        function closeMenu(): void { menuVisible = false; }
        function toggleMenu(): void {
            if (menuVisible) menuVisible = false;
            else { menu.currentPage = "all"; menuPage = "all"; menuVisible = true; }
        }

        // Open the unified menu's tray page directly to a specific SNI item's
        // menu (used by the bar-pinned Arch-Update icon).
        function openTrayItem(itemId: string): void {
            menuPage = "tray";
            if (!menuVisible) {
                menu.currentPage = "tray";
                menuVisible = true;
            }
            menu.openTrayItemMenu(itemId);
        }

        function toggleLauncher(): void { if (launcherVisible) launcherVisible = false; else { launcherQuery = ""; launcherVisible = true; } }
        function openLauncherCommands(): void {
            launcherQuery = ":";
            if (launcherVisible) launcher.prefill(":");
            else { launcher.openWith = ":"; launcherVisible = true; }
        }
        function closeLauncher(): void { launcherVisible = false; }

        function toggleKeybinds(): void  { keybindsVisible = !keybindsVisible; }
        function closeKeybinds(): void   { keybindsVisible = false; }
        function toggleClipboard(): void { clipboardVisible = !clipboardVisible; }
        function closeClipboard(): void  { clipboardVisible = false; }
        function toggleThemes(): void    { themesVisible = !themesVisible; }
        function closeThemes(): void     { themesVisible = false; }
        function toggleMusic(): void {
            // Detached: the window stays where it is; SUPER+M brings focus to it.
            if (musicDetached)
                Quickshell.execDetached(["hyprctl", "dispatch", "focuswindow", "title:^(Music - Quickshell)$"]);
            else musicVisible = !musicVisible;
        }
        function closeMusic(): void      { musicVisible = false; }
        function detachMusic(): void     { musicVisible = false; musicDetached = true; }
        function attachMusic(): void     { musicDetached = false; musicVisible = true; }
        function musicWindowClosed(): void { musicDetached = false; }

        // Media keys (keybinds.lua) and other callers: the music daemon routes
        // to whichever player is active (YouTube/mpv, Spotify here or elsewhere).
        function mediaToggle(): void  { Music.toggle() }
        function mediaNext(): void    { Music.next() }
        function mediaPrev(): void    { Music.prev() }

        function setOsdVolume(vol: int, isMuted: bool): void { SystemState.volume = vol; SystemState.isMuted = isMuted; osdPopup.showVolume(vol, isMuted); }
        function setOsdBrightness(bright: int): void { SystemState.brightness = bright; osdPopup.showBrightness(bright); }
        function toggleOsdCapsLock(): void { osdPopup.toggleCapsLock() }

        function refreshVolume(): void       { monitors.refreshVolume() }
        function refreshMic(): void          { monitors.refreshMic() }
        function refreshBrightness(): void   { monitors.refreshBrightness() }
        function refreshWifi(): void         { monitors.refreshWifi() }
        function refreshPowerProfile(): void { monitors.refreshPowerProfile() }
        function refreshNotifications(): void{ monitors.refreshNotifications() }
        function refreshPcInfo(): void       { monitors.refreshPcInfo() }
        function refreshBluetooth(): void    { monitors.refreshBluetooth() }
        function refreshAll(): void          { monitors.refreshAll() }

        function reloadTheme(themeId: string): void { Theme.reload() }
    }

    Timer { id: barRepositionTimer; interval: 50; repeat: false; onTriggered: barVisible = true }
}
