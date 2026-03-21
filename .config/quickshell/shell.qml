import QtQuick
import Quickshell
import Quickshell.Io
import "globals"
import "components/bar"
import "components/menus"
import "components/osd"

ShellRoot {
    property bool barVisible: true
    property bool menuVisible: false

    Bar { visible: barVisible }

    UnifiedMenu {
        id: menu
        visible: menuVisible
    }

    Osd { id: osdPopup }
    Process { id: themeProcess }

    Timer { interval: 60000; running: true; repeat: true; onTriggered: batteryCheck.running = true }
    Process {
        id: batteryCheck
        command: ["bash", "-c", "cat /sys/class/power_supply/BAT*/capacity 2>/dev/null | head -1"]
        stdout: SplitParser {
            onRead: message => {
                let level = parseInt(message.trim());
                if (level > 0 && level <= 15) { batteryNotify.command = ["notify-send", "--urgency=critical", "--app-name=Battery", "Battery Critical", level + "% remaining"]; batteryNotify.running = true; }
                else if (level > 15 && level <= 25) { batteryNotify.command = ["notify-send", "--app-name=Battery", "Battery Low", level + "% remaining"]; batteryNotify.running = true; }
            }
        }
    }
    Process { id: batteryNotify }

    IpcHandler {
        target: "shell"

        function toggleBar(): void { barVisible = !barVisible }
        function toggleBarPosition(): void { barVisible = false; Config.toggleBarPosition(); barRepositionTimer.start(); }
        function cycleTransparency(): void { Config.cycleTransparency() }
        function cycleTheme(): void { themeProcess.command = ["bash", "-c", "theme-switch next"]; themeProcess.running = true; }

        function openMenu(page: string): void {
            if (menuVisible && menu.currentPage === page) {
                menuVisible = false;
            } else if (menuVisible) {
                menu.setPage(page);
            } else {
                menu.currentPage = page;
                if (page === "calendar") menu.buildCalendar();
                menuVisible = true;
            }
        }

        function closeMenu(): void { menuVisible = false; }

        function toggleMenu(): void {
            if (menuVisible) {
                menuVisible = false;
            } else {
                menu.currentPage = "all";
                menuVisible = true;
            }
        }

        function setOsdVolume(vol: int, isMuted: bool): void { osdPopup.showVolume(vol, isMuted) }
        function setOsdBrightness(bright: int): void { osdPopup.showBrightness(bright) }
        function toggleOsdCapsLock(): void { osdPopup.toggleCapsLock() }
    }

    Timer { id: barRepositionTimer; interval: 50; repeat: false; onTriggered: barVisible = true }
}
