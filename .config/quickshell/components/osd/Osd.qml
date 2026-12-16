import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../../globals"
import "../controls"

// Volume / brightness OSD, on the screen edge opposite the bar.
// Volume: follows Sound (PipeWire) directly, whatever changed it (keys,
// headset buttons, apps). A default-sink switch only re-baselines.
// Brightness: brightness.sh up/down (the brightness keys) write the new value
// to $XDG_RUNTIME_DIR/quickshell-osd-brightness; idle dim/restore and the menu
// slider do not, so only key presses show it.
// Hidden while the menu is open (its own sliders show the value).
PanelWindow {
    id: root

    property bool suppressed: false

    property bool shown: false
    property string icon: ""
    property real value: 0
    property color barColor: Theme.accent

    anchors.top: !Config.barTop
    anchors.bottom: Config.barTop
    margins.top: Config.osdOffset
    margins.bottom: Config.osdOffset
    implicitWidth: Config.osdWidth
    implicitHeight: Config.inputHeight + 2 * Config.gapBlock
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    visible: panel.present
    WlrLayershell.namespace: "qs-osd"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    mask: Region {}

    function show(icon, value, color) {
        if (suppressed) return;
        root.icon = icon; root.value = value; root.barColor = color;
        root.shown = true;
        hideTimer.restart();
    }

    Timer { id: hideTimer; interval: Config.osdTimeout; onTriggered: root.shown = false }

    // --- Volume (PipeWire) ---
    property var _sink: null
    Connections {
        target: Sound
        function onVolumeChanged() { root._volume() }
        function onMutedChanged() { root._volume() }
    }
    function _volume() {
        if (!Sound._sinkOk) return;
        if (Sound.sink !== _sink) { _sink = Sound.sink; return; }   // new device: baseline only
        show(Sound.muted ? "󰝟" : "󰓃", Sound.volume, Sound.muted ? Theme.red : Theme.accent);
    }
    Component.onCompleted: _sink = Sound._sinkOk ? Sound.sink : null

    // --- Brightness (keys) ---
    FileView {
        path: Config.runtimeDir + "/quickshell-osd-brightness"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            let first = !root._brightnessArmed;      // first load = startup state, no OSD
            root._brightnessArmed = true;
            let v = parseInt(text().trim());
            if (isNaN(v)) return;                    // empty (fresh file / mid-write)
            SystemState.brightness = v;
            if (!first) root.show("󰃠", v, Theme.yellow);
        }
    }
    property bool _brightnessArmed: false

    ShellPanel {
        id: panel
        anchors.fill: parent
        shown: root.shown
        fromY: Config.barTop ? Config.gapItem : -Config.gapItem

        Glyph {
            id: glyph
            anchors.left: parent.left; anchors.leftMargin: Config.gapBlock + Config.gapTight
            anchors.verticalCenter: parent.verticalCenter
            width: Config.iconXl + Config.gapTight
            size: Config.iconXl
            text: root.icon
        }

        Slider {
            anchors.left: glyph.right; anchors.leftMargin: Config.gapItem
            anchors.right: pct.left; anchors.rightMargin: Config.gapBlock
            anchors.verticalCenter: parent.verticalCenter
            interactive: false
            value: root.value
            fillColor: root.barColor
        }

        Label {
            id: pct
            anchors.right: parent.right; anchors.rightMargin: Config.gapBlock + Config.gapTight
            anchors.verticalCenter: parent.verticalCenter
            width: implicitWidth
            text: Math.round(root.value) + "%"
            color: Theme.fgAlpha(Config.alphaSecondary)
        }
    }
}
