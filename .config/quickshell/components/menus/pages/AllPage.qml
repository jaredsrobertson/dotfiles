import QtQuick
import Quickshell
import Quickshell.Io
import "../../../globals"
import "../../controls"

Column {
    id: allRoot
    width: parent ? parent.width : Config.menuWidth - 2 * Config.menuPadding
    spacing: 0

    // --- Toggle state ---
    property string transparencyMode: "solid"
    property string wallpaperMode: "solid"
    property bool notifsExpanded: false

    // Transparency + wallpaper modes come from watched state files (below),
    // so hotkey changes show up here too. DND + history come from Notifs.

    function nextTransparency(mode) {
        // Same cycle as transparency-toggle.sh
        return mode === "solid" ? "blur" : (mode === "blur" ? "glass" : "solid");
    }

    // =========================================================================
    // Header
    // =========================================================================

    Label { text: Theme.themeName; color: Theme.accent; size: Config.textHeader; bold: true }
    Separator {}

    // =========================================================================
    // Toggle Grid (2 columns × 3 rows) — uses ToggleChip component
    // =========================================================================

    Grid {
        id: toggleGrid
        width: parent.width
        columns: 2
        rowSpacing: Config.gapItem
        columnSpacing: Config.gapItem
        property real cellW: (width - columnSpacing) / 2

        ToggleChip {
            cellWidth: toggleGrid.cellW
            active: Net.radioOn && Net.wifiUp
            icon: Net.wifiUp ? "󰤨" : "󰤭"
            label: "WiFi"
            sublabel: Net.wifiUp ? Net.ssid : (Net.radioOn ? "Disconnected" : "Off")
            onClicked: Net.setRadio(!Net.radioOn)
        }

        ToggleChip {
            cellWidth: toggleGrid.cellW
            active: Bt.powered
            icon: Bt.powered ? "󰂯" : "󰂲"
            label: "Bluetooth"
            sublabel: {
                if (!Bt.powered) return "Off";
                if (Bt.connected.length > 0) return Bt.label(Bt.connected[0]);
                return "No devices";
            }
            onClicked: Bt.setPowered(!Bt.powered)
        }

        ToggleChip {
            cellWidth: toggleGrid.cellW
            active: Notifs.dnd
            icon: Notifs.dnd ? "󰂛" : "󰂚"
            label: "DND"
            sublabel: Notifs.dnd ? "Muted" : "Off"
            onClicked: Notifs.setDnd(!Notifs.dnd)
        }

        ToggleChip {
            cellWidth: toggleGrid.cellW
            active: Power.stayAwake
            icon: Power.stayAwake ? "󰅶" : "󰾪"
            label: "Stay Awake"
            sublabel: Power.stayAwake ? (SystemState.hasBattery ? "Until unplugged" : "On") : "Off"
            onClicked: Power.stayAwake = !Power.stayAwake
        }

        ToggleChip {
            cellWidth: toggleGrid.cellW
            active: allRoot.transparencyMode !== "solid"
            icon: allRoot.transparencyMode === "blur" ? "󰂵" : (allRoot.transparencyMode === "glass" ? "󰌵" : "󰈈")
            label: "Transparency"
            sublabel: {
                if (allRoot.transparencyMode === "blur") return "Blur";
                if (allRoot.transparencyMode === "glass") return "Glass";
                return "Solid";
            }
            onClicked: {
                allRoot.transparencyMode = allRoot.nextTransparency(allRoot.transparencyMode);
                toggleTransparencyProcess.running = true;
            }
        }

        ToggleChip {
            cellWidth: toggleGrid.cellW
            active: allRoot.wallpaperMode === "image"
            icon: allRoot.wallpaperMode === "image" ? "󰸉" : "󰏘"
            label: "Wallpaper"
            sublabel: allRoot.wallpaperMode === "image" ? "Image" : "Solid color"
            onClicked: {
                allRoot.wallpaperMode = allRoot.wallpaperMode === "image" ? "solid" : "image";
                toggleWallpaperProcess.running = true;
            }
        }
    }

    Separator {}

    // =========================================================================
    // Sliders — Volume + Brightness
    // (BrightnessControl self-hides when there is no backlight; Column
    //  positioner collapses the gap, so no empty space on desktop.)
    // =========================================================================

    Column {
        width: parent.width; spacing: Config.gapItem
        VolumeControl {}
        BrightnessControl {}
    }

    // =========================================================================
    // Compact Battery Strip — entire block (incl. its leading separator)
    // gated on hasBattery. The trailing separator below lives outside this
    // Column so the notifications section always has a divider above it,
    // whether or not the battery strip is present (no double divider).
    // =========================================================================

    Column {
        width: parent.width
        visible: SystemState.hasBattery

        Separator {}

        Row {
            width: parent.width; spacing: Config.gapItem

            Glyph {
                anchors.verticalCenter: parent.verticalCenter
                text: SystemState.isCharging ? "󰂄" : (SystemState.battPercent <= 20 ? "󰁻" : "󰁹")
                color: SystemState.isCharging ? Theme.green : (SystemState.battPercent <= 20 ? Theme.red : Theme.fg)
            }
            Label {
                anchors.verticalCenter: parent.verticalCenter
                text: SystemState.battPercent + "%"
                bold: true
                color: SystemState.isCharging ? Theme.green : Theme.fg
            }
            Label {
                anchors.verticalCenter: parent.verticalCenter
                text: [SystemState.battTimeRemaining, SystemState.battPowerDraw].filter(t => t !== "").join("  ·  ")
                color: Theme.fgAlpha(Config.alphaMeta)
            }
        }
    }

    Separator {}

    // =========================================================================
    // Notification History (collapsible, last 5)
    // =========================================================================

    CollapsibleHeader {
        label: "󰂚  Notifications"
        trailing: Notifs.history.length.toString()
        expanded: allRoot.notifsExpanded
        onToggled: allRoot.notifsExpanded = !allRoot.notifsExpanded
    }

    Collapsible {
        expanded: allRoot.notifsExpanded
        spacing: 2

        Repeater {
            model: Notifs.history.slice(0, 5)

            ListRow {
                required property var modelData
                interactive: false
                height: Config.rowHeight + Config.gapBlock + Config.gapTight
                label: modelData.summary || ""
                sublabel: modelData.body || ""
                trailing: {
                    if (!modelData.time) return modelData.app || "";
                    let d = new Date(modelData.time * 1000);
                    return (modelData.app ? modelData.app + "  ·  " : "")
                        + d.getHours().toString().padStart(2, '0') + ":" + d.getMinutes().toString().padStart(2, '0');
                }
            }
        }

        Label {
            visible: Notifs.history.length === 0
            text: "No recent notifications"
            color: Theme.fgAlpha(Config.alphaMuted)
            topPadding: Config.gapTight
            bottomPadding: Config.gapTight
        }
    }

    // =========================================================================
    // State
    // =========================================================================

    // Mode files: watched, so the chips follow hotkeys and theme-switch too.
    // Empty text (mid-truncate write) keeps the previous value. The toggle
    // processes also reload() on exit, which covers a file that did not exist
    // when the watch was set up.
    FileView {
        id: transparencyFile
        path: Config.stateDir + "/transparency-mode"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: { let v = text().trim(); if (v) allRoot.transparencyMode = v; }
        onLoadFailed: allRoot.transparencyMode = "solid"
    }
    Process {
        id: toggleTransparencyProcess
        command: [Config.scriptsDir + "/transparency-toggle.sh", "global"]
        onExited: transparencyFile.reload()
    }

    FileView {
        id: wallpaperModeFile
        path: Config.stateDir + "/wallpaper-mode"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: { let v = text().trim(); if (v) allRoot.wallpaperMode = v; }
        onLoadFailed: allRoot.wallpaperMode = "solid"
    }
    Process {
        id: toggleWallpaperProcess
        command: [Config.scriptsDir + "/wallpaper-toggle.sh"]
        onExited: wallpaperModeFile.reload()
    }

}
