import QtQuick
import Quickshell.Io
import "../../globals"

// Music visualizer. Styles (Music.visStyle, click to cycle):
//   bars    spectrum bars from the bottom
//   mirror  spectrum bars from the center, up and down
//   wave    smooth filled curve through the spectrum
//   ring    spectrum bars around a circle (NowPlaying puts the cover inside)
// cava (64 bars, 30 fps) listens to the "Music" output when it exists (before
// the music volume, music only), else to the default output. Runs only while
// `running`. cava frames are targets; the drawn levels ease toward them once
// per display frame (FrameAnimation), so motion is smooth at any refresh rate.
Item {
    id: root

    property bool running: false
    property string style: Music.visStyle
    property color barColor: Theme.accent
    property real spacing: 2
    property real ringInner: Math.min(width, height) * 0.36   // ring: cover radius
    property var levels: []          // drawn spectrum, 0..100
    property var _target: []         // latest cava frame
    readonly property int bars: 64
    readonly property real rate: 18  // easing rate (1/s): ~55 ms to settle 63%

    signal clicked()

    onRunningChanged: if (!running) { levels = []; _target = []; canvas.requestPaint(); }
    onStyleChanged: { levels = []; canvas.requestPaint(); }

    FrameAnimation {
        running: root.running && root._target.length > 0
        onTriggered: {
            let t = root._target, cur = root.levels, k = 1 - Math.exp(-frameTime * root.rate);
            let out = new Array(root.bars), moving = false;
            for (let i = 0; i < root.bars; i++) {
                let a = cur[i] || 0, b = t[i] || 0, v = a + (b - a) * k;
                if (Math.abs(b - v) > 0.2) moving = true; else v = b;
                out[i] = v;
            }
            root.levels = out;
            if (root.style !== "bars" && root.style !== "mirror") canvas.requestPaint();
            if (!moving) root._target = [];      // settled: stop until the next cava frame
        }
    }

    Process {
        id: cava
        running: root.running
        command: ["cava", "-p", Config.scriptsDir + "/music/" + (Music.musicSink ? "cava-music.conf" : "cava.conf")]
        stdout: SplitParser {
            onRead: data => {
                let parts = data.split(";");
                let out = new Array(root.bars);
                for (let i = 0; i < root.bars; i++) out[i] = parseInt(parts[i]) || 0;
                root._target = out;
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
            }
        }
    }

    // --- wave / ring: drawn ---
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
            }
        }
    }

    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }
}
