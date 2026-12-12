import QtQuick
import Quickshell.Io
import "../../globals"

// Spectrum bars from cava (scripts/music/cava.conf: 64 bars, 30 fps).
// cava runs only while `running` (panel shown and music playing).
// It hears the whole default output, so other apps' sound shows too.
Item {
    id: root

    property bool running: false
    property color barColor: Theme.accent
    property real spacing: 2
    property var levels: []
    readonly property int bars: 64

    onRunningChanged: if (!running) levels = []

    Process {
        id: cava
        running: root.running
        command: ["cava", "-p", Config.scriptsDir + "/music/cava.conf"]
        stdout: SplitParser {
            onRead: data => {
                let parts = data.split(";");
                let out = new Array(root.bars);
                for (let i = 0; i < root.bars; i++) out[i] = parseInt(parts[i]) || 0;
                root.levels = out;
            }
        }
    }

    Row {
        anchors.fill: parent
        spacing: root.spacing
        Repeater {
            model: root.bars
            Rectangle {
                required property int index
                width: Math.max(1, (root.width - root.spacing * (root.bars - 1)) / root.bars)
                height: Math.max(2, root.height * (root.levels[index] || 0) / 100)
                anchors.bottom: parent.bottom
                radius: Math.min(width / 2, 2)
                color: root.barColor
                opacity: 0.35 + 0.65 * ((root.levels[index] || 0) / 100)
                Behavior on height { NumberAnimation { duration: 33 } }
            }
        }
    }
}
