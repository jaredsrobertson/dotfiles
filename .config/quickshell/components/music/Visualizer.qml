import QtQuick
import Quickshell.Io
import "../../globals"

// Music visualizer. Styles (Music.visStyle, click to cycle):
//   bars    spectrum bars from the bottom
//   mirror  spectrum bars from the center, up and down
//   wave    smooth filled curve through the spectrum
//   ring    spectrum bars around a circle (NowPlaying puts the cover inside)
//   scope   oscilloscope: the raw waveform, steadied on a zero crossing
// Spectrum: cava (64 bars, 30 fps). Scope: scripts/music/scope.py (pacat).
// Both listen to the "Music" output when it exists (before the music volume,
// music only), else to the default output. They run only while `running`.
Item {
    id: root

    property bool running: false
    property string style: Music.visStyle
    property color barColor: Theme.accent
    property real spacing: 2
    property real ringInner: Math.min(width, height) * 0.36   // ring: cover radius
    property var levels: []          // spectrum, 0..100
    property var samples: []         // scope, -100..100
    readonly property int bars: 64
    readonly property bool spectrum: style !== "scope"

    signal clicked()

    onRunningChanged: if (!running) { levels = []; samples = []; canvas.requestPaint(); }
    onStyleChanged: { levels = []; samples = []; canvas.requestPaint(); }

    Process {
        id: cava
        running: root.running && root.spectrum
        command: ["cava", "-p", Config.scriptsDir + "/music/" + (Music.musicSink ? "cava-music.conf" : "cava.conf")]
        stdout: SplitParser {
            onRead: data => {
                let parts = data.split(";");
                let out = new Array(root.bars);
                for (let i = 0; i < root.bars; i++) out[i] = parseInt(parts[i]) || 0;
                root.levels = out;
                if (root.style !== "bars" && root.style !== "mirror") canvas.requestPaint();
            }
        }
    }

    Process {
        id: scope
        running: root.running && root.style === "scope"
        command: ["python3", "-u", Config.scriptsDir + "/music/scope.py",
                  Music.musicSink ? "music.monitor" : "@DEFAULT_MONITOR@"]
        stdout: SplitParser {
            onRead: data => {
                let parts = data.split(";");
                let out = new Array(parts.length);
                for (let i = 0; i < parts.length; i++) out[i] = parseInt(parts[i]) || 0;
                root.samples = out;
                canvas.requestPaint();
            }
        }
    }

    // --- bars / mirror: one rectangle per band ---
    Row {
        anchors.fill: parent
        spacing: root.spacing
        visible: root.style === "bars" || root.style === "mirror"
        Repeater {
            model: root.bars
            Rectangle {
                required property int index
                readonly property real lvl: (root.levels[index] || 0) / 100
                width: Math.max(1, (root.width - root.spacing * (root.bars - 1)) / root.bars)
                height: Math.max(2, root.height * lvl)
                y: root.style === "mirror" ? (root.height - height) / 2 : root.height - height
                radius: Math.min(width / 2, 2)
                color: root.barColor
                opacity: 0.35 + 0.65 * lvl
                Behavior on height { NumberAnimation { duration: 33 } }
            }
        }
    }

    // --- wave / ring / scope: drawn ---
    Canvas {
        id: canvas
        anchors.fill: parent
        visible: !(root.style === "bars" || root.style === "mirror")
        renderStrategy: Canvas.Cooperative

        onPaint: {
            let ctx = getContext("2d");
            ctx.reset();
            let w = width, h = height, c = root.barColor;
            if (root.style === "wave") {
                let lv = root.levels;
                if (!lv.length) return;
                let n = lv.length, dx = w / (n - 1);
                let pt = i => [i * dx, h - Math.max(1, h * (lv[i] || 0) / 100)];
                ctx.beginPath();
                ctx.moveTo(0, h);
                let p0 = pt(0); ctx.lineTo(p0[0], p0[1]);
                for (let i = 1; i < n; i++) {            // smooth: midpoint quadratic curves
                    let a = pt(i - 1), b = pt(i);
                    ctx.quadraticCurveTo(a[0], a[1], (a[0] + b[0]) / 2, (a[1] + b[1]) / 2);
                }
                let last = pt(n - 1); ctx.lineTo(last[0], last[1]); ctx.lineTo(w, h);
                ctx.closePath();
                let g = ctx.createLinearGradient(0, 0, 0, h);
                g.addColorStop(0, Qt.rgba(c.r, c.g, c.b, 0.85));
                g.addColorStop(1, Qt.rgba(c.r, c.g, c.b, 0.15));
                ctx.fillStyle = g; ctx.fill();
                ctx.strokeStyle = Qt.rgba(c.r, c.g, c.b, 1); ctx.lineWidth = 1.5; ctx.stroke();
            } else if (root.style === "ring") {
                let lv = root.levels;
                let cx = w / 2, cy = h / 2, r0 = root.ringInner + 4;
                let depth = Math.min(w, h) / 2 - r0;
                let n = lv.length || root.bars;
                ctx.lineCap = "round";
                ctx.lineWidth = Math.max(2, 2 * Math.PI * r0 / (2 * n) * 0.55);
                for (let k = 0; k < 2 * n; k++) {             // mirrored: low notes at the top
                    let i = k < n ? k : 2 * n - 1 - k;
                    let v = (lv[i] || 0) / 100;
                    let ang = -Math.PI / 2 + (k + 0.5) * Math.PI / n;
                    let r1 = r0 + Math.max(2, depth * v);
                    ctx.strokeStyle = Qt.rgba(c.r, c.g, c.b, 0.35 + 0.65 * v);
                    ctx.beginPath();
                    ctx.moveTo(cx + r0 * Math.cos(ang), cy + r0 * Math.sin(ang));
                    ctx.lineTo(cx + r1 * Math.cos(ang), cy + r1 * Math.sin(ang));
                    ctx.stroke();
                }
            } else if (root.style === "scope") {
                let sm = root.samples, mid = h / 2;
                ctx.strokeStyle = Qt.rgba(c.r, c.g, c.b, 0.18); ctx.lineWidth = 1;
                ctx.beginPath(); ctx.moveTo(0, mid); ctx.lineTo(w, mid); ctx.stroke();
                if (sm.length < 2) return;
                let dx = w / (sm.length - 1);
                ctx.beginPath();
                for (let i = 0; i < sm.length; i++) {
                    let y = mid - (sm[i] / 100) * (h / 2 - 2);
                    if (i === 0) ctx.moveTo(0, y); else ctx.lineTo(i * dx, y);
                }
                ctx.strokeStyle = Qt.rgba(c.r, c.g, c.b, 1); ctx.lineWidth = 2;
                ctx.lineJoin = "round"; ctx.stroke();
            }
        }
    }

    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }
}
