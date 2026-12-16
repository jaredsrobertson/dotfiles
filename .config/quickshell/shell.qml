import QtQuick
import Quickshell
import Quickshell.Hyprland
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
import "components/notifications"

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

    onMenuVisibleChanged:      { if (_initialized) persist.pMenuVisible = menuVisible; ShellBus.menuOpen = menuVisible; monitors.menuActive = menuVisible; monitors.gpuActive = menuVisible && menuPage === "pcinfo" }
    onMenuPageChanged:         { if (_initialized) persist.pMenuPage = menuPage; ShellBus.menuPage = menuPage; monitors.gpuActive = menuVisible && menuPage === "pcinfo" }
    onLauncherVisibleChanged:  { if (_initialized) persist.pLauncherVisible = launcherVisible }
    onLauncherQueryChanged:    { if (_initialized) persist.pLauncherQuery = launcherQuery }
    onKeybindsVisibleChanged:  { if (_initialized) persist.pKeybindsVisible = keybindsVisible }
    onClipboardVisibleChanged: { if (_initialized) persist.pClipboardVisible = clipboardVisible }
    onThemesVisibleChanged:    { if (_initialized) persist.pThemesVisible = themesVisible }
    onMusicVisibleChanged:     { if (_initialized) persist.pMusicVisible = musicVisible }
    onMusicDetachedChanged:    { if (_initialized) persist.pMusicDetached = musicDetached }

    Component.onCompleted: {
        menuPage = persist.pMenuPage;
        menu.currentPage = menuPage;
        ShellBus.menuPage = menuPage;
        menuVisible = persist.pMenuVisible;
        launcherVisible = persist.pLauncherVisible;
        launcherQuery = persist.pLauncherQuery;
        if (launcherVisible && launcherQuery) launcher.prefill(launcherQuery);
        keybindsVisible = persist.pKeybindsVisible;
        clipboardVisible = persist.pClipboardVisible;
        themesVisible = persist.pThemesVisible;
        musicVisible = persist.pMusicVisible;
        musicDetached = persist.pMusicDetached;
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
    UnifiedMenu { id: menu; shown: menuVisible }
    LauncherMenu { id: launcher; shown: launcherVisible }
    KeybindsOverlay { shown: keybindsVisible }
    ClipboardOverlay { shown: clipboardVisible }
    ThemeOverlay { shown: themesVisible }
    MusicMenu { shown: musicVisible && !musicDetached }
    LazyLoader {
        active: musicDetached
        MusicWindow {}
    }
    Osd { suppressed: menuVisible }
    NotificationPopups {}

    // =========================================================================
    // System Monitors (all Process/Timer monitoring)
    // =========================================================================

    SystemMonitors { id: monitors }

    // =========================================================================
    // Persistent State — bar position
    // =========================================================================

    // Read once at startup (before the first frame), written on flip.
    // The state dir is created by the quickshell unit (ExecStartPre).
    FileView {
        id: barPositionFile
        path: Config.stateDir + "/bar-position"
        blockLoading: true
        printErrors: false
        onLoaded: { let pos = text().trim(); if (pos === "top" || pos === "bottom") Config.barPosition = pos; }
    }

    Process { id: themeProcess }

    // =========================================================================
    // Keybinds: Hyprland global shortcuts (hypr/keybinds.lua binds
    // hl.dsp.global("shell:<name>")). In-process: no `quickshell ipc` client
    // started per key press.
    // =========================================================================

    component Shortcut: GlobalShortcut { appid: "shell" }

    Shortcut { name: "launcher";         onPressed: ipc.toggleLauncher() }
    Shortcut { name: "launcherCommands"; onPressed: ipc.openLauncherCommands() }
    Shortcut { name: "menu";             onPressed: ipc.toggleMenu() }
    Shortcut { name: "clipboard";        onPressed: ipc.toggleClipboard() }
    Shortcut { name: "keybinds";         onPressed: ipc.toggleKeybinds() }
    Shortcut { name: "themes";           onPressed: ipc.toggleThemes() }
    Shortcut { name: "music";            onPressed: ipc.toggleMusic() }
    Shortcut { name: "barPosition";      onPressed: ipc.toggleBarPosition() }
    Shortcut { name: "mediaToggle";      onPressed: Music.toggle() }
    Shortcut { name: "mediaNext";        onPressed: Music.next() }
    Shortcut { name: "mediaPrev";        onPressed: Music.prev() }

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
    // IPC Handler (scripts: theme-switch; `quickshell ipc call shell <fn>`)
    // =========================================================================

    IpcHandler {
        id: ipc
        target: "shell"

        function toggleBar(): void { barVisible = !barVisible }
        function toggleBarPosition(): void {
            barVisible = false;
            Config.toggleBarPosition();
            barPositionFile.setText(Config.barPosition + "\n");
            barRepositionTimer.start();
        }
        function cycleTheme(): void { themeProcess.command = [Config.homeDir + "/.local/bin/theme-switch", "next"]; themeProcess.running = true; }
        function switchTheme(themeId: string): void { themeProcess.command = [Config.homeDir + "/.local/bin/theme-switch", themeId]; themeProcess.running = true; }

        // Same page while open = close; other page = morph in place.
        function openMenu(page: string): void {
            if (menuVisible && menu.currentPage === page) { menuVisible = false; return; }
            menuPage = page;
            if (menuVisible) { menu.setPage(page); return; }
            menu.currentPage = page;
            if (page === "tray") menu.resetTrayPage();
            menuVisible = true;
        }
        function closeMenu(): void { menuVisible = false; }
        function toggleMenu(): void {
            if (menuVisible) menuVisible = false;
            else { menu.currentPage = "all"; menuPage = "all"; menuVisible = true; }
        }

        // Open the menu's tray page straight to one SNI item's menu (used by
        // the bar-pinned update icon).
        function openTrayItem(itemId: string): void {
            menuPage = "tray";
            if (!menuVisible) { menu.currentPage = "tray"; menuVisible = true; }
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
                Hyprland.dispatch("hl.dsp.focus({ window = \"title:^(Music - Quickshell)$\" })");
            else musicVisible = !musicVisible;
        }
        function closeMusic(): void      { musicVisible = false; }
        function detachMusic(): void     { musicVisible = false; musicDetached = true; }
        function attachMusic(): void     { musicDetached = false; musicVisible = true; }
        function musicWindowClosed(): void { musicDetached = false; }

        function mediaToggle(): void  { Music.toggle() }
        function mediaNext(): void    { Music.next() }
        function mediaPrev(): void    { Music.prev() }

        // Agent / scripts: open (never toggles closed), play by name, volume.
        function openMusic(): void {
            if (musicDetached)
                Hyprland.dispatch("hl.dsp.focus({ window = \"title:^(Music - Quickshell)$\" })");
            else musicVisible = true;
        }
        function musicPlay(query: string): void { Music.playQuery(query) }
        function musicStatus(): string          { return Music.queryStatus }
        function musicVolume(v: int): void      { Music.setVolume(Math.max(0, Math.min(100, v))) }

        // Local agent status for the bar indicator (agent.py bar_state).
        function agentState(state: string): void { ShellBus.agentState = state }

        function refreshBrightness(): void   { monitors.refreshBrightness() }
        function refreshPowerProfile(): void { monitors.refreshPowerProfile(); Power.refresh() }
        function refreshPcInfo(): void       { monitors.refreshPcInfo() }
        function refreshAll(): void          { monitors.refreshAll() }

        function reloadTheme(themeId: string): void { Theme.reload() }
    }

    Timer { id: barRepositionTimer; interval: 50; repeat: false; onTriggered: barVisible = true }
}
