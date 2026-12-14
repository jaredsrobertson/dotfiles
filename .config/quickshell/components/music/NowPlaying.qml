import QtQuick
import Quickshell.Widgets
import "../../globals"
import "../controls"

// Now playing: header buttons, cover, visualizer, track + like, seek bar,
// transport, music volume, output device. Grows with its column: when wide
// (other columns collapsed, focus mode) the cover scales up and the
// visualizer and seek bar span the full width.
Item {
    id: root

    property string resumeHint: ""            // last played track, shown when idle
    property bool active: false               // panel shown: run the visualizer
    property bool detached: false             // inside the real window
    property bool canCollapse: true

    signal collapse()
    signal toggleFocus()
    signal toggleDetach()

    readonly property bool wide: width > 460
    readonly property bool ring: Music.visStyle === "ring"
    // Strip visualizer under the cover; the ring style draws around the cover instead
    readonly property real visHeight: ring ? 0 : (wide ? 84 : 28)
    readonly property bool visRunning: active && SystemState.mediaState === "playing" && !SystemState.mediaLoading
    readonly property real ctrlWidth: wide ? Math.min(width, 560) : width
    // Everything but the cover, top to bottom (header, gaps, rows, device button).
    readonly property real fixedHeight: header.height + Config.gapBlock
        + Config.gapItem + visHeight + Config.gapBlock + info.height + Config.gapBlock
        + seek.height + 8 + transport.height + Config.gapBlock + volRow.height
        + Config.gapBlock + deviceBtn.height
    readonly property real artSize: Math.max(96, Math.min(wide ? width * 0.62 : width,
                                                          height - fixedHeight))

    readonly property bool idle: SystemState.mediaState === "stopped" && !SystemState.mediaLoading

    // Seek preview while the knob is held: one seek on release, not per pixel.
    property bool _dragging: false
    property real _previewSec: 0
    readonly property real shownSec: _dragging ? _previewSec : Music.positionMs / 1000
    readonly property real fraction: SystemState.mediaDuration > 0
        ? Math.max(0, Math.min(1, shownSec / SystemState.mediaDuration)) : 0

    function openDevices() { devicePicker.open() }

    // Player block (cover -> volume) sits centered between header and device button.
    readonly property real blockHeight: art.height + Config.gapItem + visHeight + Config.gapBlock
        + info.height + Config.gapBlock + seek.height + 8 + transport.height
        + Config.gapBlock + volRow.height

    component IconBtn: Item {
        id: btn
        property string icon: ""
        property bool lit: false
        property int size: 20
        property bool dim: false
        signal clicked()
        width: 42; height: 42
        Rectangle {
            anchors.fill: parent; radius: 21
            color: ma.containsMouse ? Theme.fgAlpha(Config.alphaHover) : "transparent"
            Behavior on color { enabled: !SystemState.themeSwitching; ColorAnimation { duration: Config.animFast } }
        }
        Text {
            anchors.centerIn: parent; text: btn.icon
            color: btn.lit ? Theme.accent : (btn.dim ? Theme.fgAlpha(Config.alphaSecondary) : Theme.fg)
            font.family: Theme.fontFamily; font.pixelSize: btn.size
        }
        Rectangle {
            visible: btn.lit; width: 4; height: 4; radius: 2; color: Theme.accent
            anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; anchors.bottomMargin: 4
        }
        MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: btn.clicked() }
    }

    component HeaderBtn: Rectangle {
        id: hb
        property string icon: ""
        property string tip: ""
        property string tipAlign: "start"
        property bool lit: false
        signal clicked()
        width: 32; height: 28; radius: 14
        color: hbMa.containsMouse || lit ? Theme.fgAlpha(Config.alphaTrack) : "transparent"
        Behavior on color { enabled: !SystemState.themeSwitching; ColorAnimation { duration: Config.animFast } }
        Text {
            anchors.centerIn: parent; text: hb.icon
            color: hb.lit || hbMa.containsMouse ? Theme.accent : Theme.fgAlpha(Config.alphaSecondary)
            font.family: Theme.fontFamily; font.pixelSize: 14
        }
        MouseArea { id: hbMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: hb.clicked() }
        Tooltip { text: hb.tip; shown: hbMa.containsMouse; side: "below"; align: hb.tipAlign }
    }

    // --- Header: focus, window, collapse ---
    Item {
        id: header
        anchors.top: parent.top
        width: parent.width; height: 28
        Row {
            spacing: 4
            HeaderBtn {
                icon: Music.focusMode ? "󰊔" : "󰊓"
                tip: Music.focusMode ? "Exit focus  (Ctrl F)" : "Focus  (Ctrl F)"
                lit: Music.focusMode
                onClicked: root.toggleFocus()
            }
            HeaderBtn {
                icon: root.detached ? "󰘕" : "󰏌"
                tip: root.detached ? "Back to overlay" : "Open as window"
                onClicked: root.toggleDetach()
            }
        }
        HeaderBtn {
            anchors.right: parent.right
            visible: root.canCollapse && !Music.focusMode
            icon: "󰅁"; tip: "Collapse"; tipAlign: "end"
            onClicked: root.collapse()
        }
    }

    // --- Cover (round inside the spectrum ring when the ring style is on) ---
    Item {
        id: art
        anchors.top: header.bottom
        anchors.topMargin: Config.gapBlock + Math.max(0,
            (root.height - header.height - Config.gapBlock - deviceBtn.height - Config.gapBlock - root.blockHeight) / 2)
        anchors.horizontalCenter: parent.horizontalCenter
        width: root.artSize; height: width

        Visualizer {
            anchors.fill: parent
            visible: root.ring
            style: "ring"
            ringInner: cover.width / 2
            running: root.ring && root.visRunning
            onClicked: Music.cycleVis()
        }

        // ClippingRectangle: clips the image to the rounded corners / circle
        ClippingRectangle {
            id: cover
            anchors.centerIn: parent
            width: root.ring ? parent.width * 0.66 : parent.width; height: width
            radius: root.ring ? width / 2 : Config.radiusCard
            color: Theme.fgAlpha(Config.alphaTrack)
            Behavior on width { NumberAnimation { duration: Config.animNormal; easing.type: Easing.OutQuint } }

            Image {
                id: albumArt; anchors.fill: parent
                source: SystemState.mediaArtUrl || ""
                sourceSize.width: 640; sourceSize.height: 640
                fillMode: Image.PreserveAspectCrop; smooth: true; asynchronous: true
                opacity: status === Image.Ready ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: Config.animNormal } }
            }

            Column {
                anchors.centerIn: parent; spacing: 4
                visible: albumArt.status !== Image.Ready && !SystemState.mediaLoading
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: Music.source === "yt" ? "󰗃" : "󰎈"
                    color: Theme.fgAlpha(Config.alphaMuted)
                    font.family: Theme.fontFamily; font.pixelSize: 64
                }
            }

            // Loading veil
            Rectangle {
                anchors.fill: parent; radius: parent.radius
                visible: SystemState.mediaLoading
                color: Theme.bgAlpha(0.6)
                Text {
                    anchors.centerIn: parent
                    text: "Loading…"; color: Theme.accent
                    font.family: Theme.fontFamily; font.pixelSize: Config.menuHeaderSize; font.weight: Font.DemiBold
                    SequentialAnimation on opacity {
                        running: SystemState.mediaLoading; loops: Animation.Infinite
                        NumberAnimation { from: 1.0; to: 0.35; duration: 600; easing.type: Easing.InOutQuad }
                        NumberAnimation { from: 0.35; to: 1.0; duration: 600; easing.type: Easing.InOutQuad }
                    }
                }
            }

            // Source badge
            Rectangle {
                anchors.left: parent.left; anchors.bottom: parent.bottom; anchors.margins: 10
                visible: Music.source !== "" && !SystemState.mediaLoading && !root.ring
                width: srcText.implicitWidth + 14; height: 20; radius: 10
                color: Theme.bgAlpha(0.75)
                Text {
                    id: srcText; anchors.centerIn: parent
                    text: Music.source === "yt" ? "󰗃 YouTube" : "󰓇 Spotify"
                    color: Music.source === "yt" ? Theme.red : Theme.green
                    font.family: Theme.fontFamily; font.pixelSize: Config.textBadge; font.weight: Font.DemiBold
                }
            }
        }
    }

    // --- Visualizer strip (click to change style) ---
    Visualizer {
        id: vis
        anchors.top: art.bottom; anchors.topMargin: root.ring ? 0 : Config.gapItem
        anchors.horizontalCenter: parent.horizontalCenter
        width: root.wide ? parent.width : root.artSize
        height: root.visHeight
        visible: !root.ring
        spacing: root.wide ? 3 : 2
        running: !root.ring && root.visRunning
        onClicked: Music.cycleVis()
    }

    // --- Track info + like ---
    Column {
        id: info
        anchors.top: vis.bottom; anchors.topMargin: Config.gapBlock
        anchors.horizontalCenter: parent.horizontalCenter
        width: root.ctrlWidth; spacing: 3

        // Title + heart: heart right after the title (centered row when wide)
        Item {
            width: parent.width; height: titleText.implicitHeight
            Row {
                id: titleRow
                x: root.wide ? (parent.width - width) / 2 : 0
                spacing: 8
                Text {
                    id: titleText
                    width: root.wide ? Math.min(implicitWidth, info.width - 32)
                                     : info.width - (likeBtn.visible ? 32 : 0)
                    elide: Text.ElideRight; maximumLineCount: 1
                    text: root.idle ? "Nothing playing" : SystemState.mediaTitle
                    color: root.idle ? Theme.fgAlpha(Config.alphaSecondary) : Theme.fg
                    font.family: Theme.fontFamily; font.pixelSize: root.wide ? 20 : 17; font.weight: Font.DemiBold
                }
                // Like / unlike (Spotify tracks)
                Text {
                    id: likeBtn
                    anchors.verticalCenter: titleText.verticalCenter
                    visible: !root.idle && Music.source === "spotify"
                    width: 24; horizontalAlignment: Text.AlignHCenter
                    text: Music.liked === true ? "󰋑" : "󰋕"
                    color: Music.liked === true ? Theme.accent
                         : likeMa.containsMouse ? Theme.fg : Theme.fgAlpha(Config.alphaSecondary)
                    font.family: Theme.fontFamily; font.pixelSize: 20
                    scale: likeMa.pressed ? 0.85 : 1
                    Behavior on scale { NumberAnimation { duration: 90 } }
                    MouseArea {
                        id: likeMa; anchors.fill: parent; anchors.margins: -6
                        hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: Music.toggleLike()
                    }
                }
            }
        }
        // Artists and album: links to their pages when known (Spotify)
        LinkLine {
            id: subLine
            width: parent.width
            center: root.wide
            color: Theme.fgAlpha(root.idle ? Config.alphaMuted : Config.alphaSecondary)
            parts: {
                if (root.idle) return [{ text: root.resumeHint ? "󰐊 resumes " + root.resumeHint : "Pick something on the right" }];
                let L = Music.links, out = [];
                if (L && L.artists && L.artists.length) {
                    L.artists.forEach((a, i) => {
                        if (i) out.push({ text: ", " });
                        out.push({ text: a.name, href: "artist|" + a.uri + "|" + a.name });
                    });
                    if (L.album && L.album.uri) {
                        out.push({ text: " — " });
                        out.push({ text: L.album.name, href: "album|" + L.album.uri + "|" + L.album.name });
                    }
                    return out;
                }
                let p = [];
                if (SystemState.mediaArtist) p.push(SystemState.mediaArtist);
                if (SystemState.mediaAlbum) p.push(SystemState.mediaAlbum);
                return [{ text: p.join(" — ") }];
            }
            onActivated: function(href) {
                let f = href.split("|");
                Music.openPage(f[0], f[1], f.slice(2).join("|"));
            }
        }
    }

    // --- Seek bar ---
    Item {
        id: seek
        anchors.top: info.bottom; anchors.topMargin: Config.gapBlock
        width: parent.width; height: 34
        opacity: root.idle ? 0.4 : 1

        Item {
            id: track
            anchors.top: parent.top; width: parent.width; height: 16

            Rectangle {
                id: groove
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width; height: seekMa.containsMouse || root._dragging ? 6 : 4; radius: 3
                color: Theme.fgAlpha(Config.alphaTrack)
                Behavior on height { NumberAnimation { duration: Config.animFast } }

                // Indeterminate sweep while loading (no duration yet)
                Rectangle {
                    id: sweep
                    visible: SystemState.mediaLoading
                    width: parent.width * 0.25; height: parent.height; radius: 3; color: Theme.accent
                    SequentialAnimation on x {
                        running: SystemState.mediaLoading; loops: Animation.Infinite
                        NumberAnimation { from: 0; to: groove.width - sweep.width; duration: 900; easing.type: Easing.InOutQuad }
                        NumberAnimation { from: groove.width - sweep.width; to: 0; duration: 900; easing.type: Easing.InOutQuad }
                    }
                }
                Rectangle {
                    visible: !SystemState.mediaLoading
                    width: parent.width * root.fraction; height: parent.height; radius: 3
                    color: Theme.accent
                }
            }
            Rectangle {
                visible: SystemState.mediaDuration > 0 && !SystemState.mediaLoading
                x: (parent.width - width) * root.fraction
                anchors.verticalCenter: parent.verticalCenter
                width: seekMa.containsMouse || root._dragging ? 14 : 10; height: width; radius: width / 2
                color: root._dragging ? Theme.accent : Theme.fg
                Behavior on width { NumberAnimation { duration: Config.animFast } }
            }

            MouseArea {
                id: seekMa
                anchors.fill: parent; anchors.topMargin: -4; anchors.bottomMargin: -4
                hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                enabled: SystemState.mediaDuration > 0 && !SystemState.mediaLoading
                preventStealing: true
                function secAt(mx) { return Math.max(0, Math.min(1, mx / width)) * SystemState.mediaDuration }
                onPressed: function(mouse) { root._previewSec = secAt(mouse.x); root._dragging = true; }
                onPositionChanged: function(mouse) { if (pressed) root._previewSec = secAt(mouse.x) }
                onReleased: { Music.seek(root._previewSec); root._dragging = false; }
                onCanceled: root._dragging = false
            }
        }

        Text {
            anchors.left: parent.left; anchors.bottom: parent.bottom
            text: SystemState.formatTime(root.shownSec)
            color: root._dragging ? Theme.accent : Theme.fgAlpha(Config.alphaMeta)
            font.family: Theme.fontFamily; font.pixelSize: Config.textMeta
        }
        Text {
            anchors.right: parent.right; anchors.bottom: parent.bottom
            text: SystemState.mediaDuration > 0 ? SystemState.formatTime(SystemState.mediaDuration) : "–:––"
            color: Theme.fgAlpha(Config.alphaMeta)
            font.family: Theme.fontFamily; font.pixelSize: Config.textMeta
        }
    }

    // --- Transport ---
    Row {
        id: transport
        anchors.top: seek.bottom; anchors.topMargin: 8
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: 6

        IconBtn { icon: "󰒝"; size: 17; dim: true; lit: SystemState.mediaShuffle; anchors.verticalCenter: parent.verticalCenter; onClicked: Music.shuffle() }
        IconBtn { icon: "󰒮"; size: 24; anchors.verticalCenter: parent.verticalCenter; onClicked: Music.prev() }

        Rectangle {
            width: 56; height: 56; radius: 28
            anchors.verticalCenter: parent.verticalCenter
            color: playMa.containsMouse ? Qt.lighter(Theme.accent, 1.12) : Theme.accent
            scale: playMa.pressed ? 0.94 : 1
            Behavior on scale { NumberAnimation { duration: 90 } }
            Text {
                anchors.centerIn: parent
                text: SystemState.mediaState === "playing" ? "󰏤" : "󰐊"
                color: Theme.bg; font.family: Theme.fontFamily; font.pixelSize: 28
            }
            MouseArea { id: playMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: Music.toggle() }
        }

        IconBtn { icon: "󰒭"; size: 24; anchors.verticalCenter: parent.verticalCenter; onClicked: Music.next() }
        IconBtn {
            icon: SystemState.mediaSingle ? "󰑘" : "󰑖"; size: 17; dim: true
            lit: SystemState.mediaRepeat; anchors.verticalCenter: parent.verticalCenter
            onClicked: Music.repeat()
        }
    }

    // --- Music volume (this player only, not the system output) ---
    Row {
        id: volRow
        anchors.top: transport.bottom; anchors.topMargin: Config.gapBlock
        anchors.horizontalCenter: parent.horizontalCenter
        width: root.ctrlWidth; spacing: 10

        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: Music.volume === 0 ? "󰝟" : Music.volume < 50 ? "󰖀" : "󰕾"
            color: Theme.fgAlpha(Config.alphaSecondary)
            font.family: Theme.fontFamily; font.pixelSize: 16
            MouseArea {
                anchors.fill: parent; anchors.margins: -4; cursorShape: Qt.PointingHandCursor
                property int _before: 80
                onClicked: {
                    if (Music.volume > 0) { _before = Music.volume; Music.setVolume(0); }
                    else Music.setVolume(_before || 80);
                }
            }
        }
        Slider {
            width: parent.width - 70
            anchors.verticalCenter: parent.verticalCenter
            value: Music.volume
            commitMs: 60
            onMoved: function(v) { Music.volume = v }
            onCommitted: function(v) { Music.setVolume(v) }
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            width: 30; horizontalAlignment: Text.AlignRight
            text: Music.volume; color: Theme.fgAlpha(Config.alphaMeta)
            font.family: Theme.fontFamily; font.pixelSize: Config.textMeta
        }
    }

    // --- Output device (Spotify Connect) ---
    Rectangle {
        id: deviceBtn
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        width: root.ctrlWidth; height: 36; radius: 18
        color: devMa.containsMouse || devicePicker.visible ? Theme.fgAlpha(Config.alphaTrack) : Theme.fgAlpha(Config.alphaHover)
        border.color: Music.deviceRemote ? Theme.green : "transparent"; border.width: 1
        Behavior on color { enabled: !SystemState.themeSwitching; ColorAnimation { duration: Config.animFast } }

        Row {
            anchors.left: parent.left; anchors.leftMargin: 14
            anchors.right: parent.right; anchors.rightMargin: 14
            anchors.verticalCenter: parent.verticalCenter; spacing: 8
            Text {
                text: Music.deviceRemote ? "󰓃" : "󰌢"
                color: Music.deviceRemote ? Theme.green : Theme.fgAlpha(Config.alphaSecondary)
                font.family: Theme.fontFamily; font.pixelSize: 15
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                width: parent.width - 50; elide: Text.ElideRight
                text: (Music.deviceRemote ? "Playing on " : "") + Music.deviceName
                color: Music.deviceRemote ? Theme.green : Theme.fg
                font.family: Theme.fontFamily; font.pixelSize: Config.textSmall
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                text: devicePicker.visible ? "󰅃" : "󰅀"
                color: Theme.fgAlpha(Config.alphaMeta)
                font.family: Theme.fontFamily; font.pixelSize: 14
                anchors.verticalCenter: parent.verticalCenter
            }
        }
        MouseArea {
            id: devMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
            onClicked: devicePicker.visible ? devicePicker.close() : devicePicker.open()
        }
    }

    DevicePicker {
        id: devicePicker
        anchors.bottom: deviceBtn.top; anchors.bottomMargin: Config.gapItem
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(root.ctrlWidth, 360)
        z: 20
    }
}
