import QtQuick
import "../../globals"

Column {
    id: root
    spacing: 0

    // Signals back to parent
    signal togglePlayback()
    signal nextTrack()
    signal prevTrack()
    signal seekTo(int seconds)
    signal toggleShuffle()
    signal toggleRepeat()

    // Seek tracking
    property bool _seeking: false


    // --- Album Art ---
    Rectangle {
        width: parent.width; height: width; radius: Config.radiusCard
        color: Theme.fgAlpha(Config.alphaTrack); clip: true

        Image {
            id: albumArt; anchors.fill: parent
            source: SystemState.mediaArtUrl || ""
            fillMode: Image.PreserveAspectCrop; smooth: true
            visible: status === Image.Ready
        }

        Text {
            anchors.centerIn: parent; visible: !albumArt.visible && !SystemState.mediaLoading
            text: "󰎈"; color: Theme.fgAlpha(Config.alphaMuted)
            font.family: Theme.fontFamily; font.pixelSize: 48
        }

        // Loading veil — dims the art and pulses a label while a track starts
        Rectangle {
            anchors.fill: parent; radius: parent.radius
            visible: SystemState.mediaLoading
            color: Theme.bgAlpha(0.55)

            Text {
                id: loadingLabel
                anchors.centerIn: parent
                text: "Loading…"
                color: Theme.accent
                font.family: Theme.fontFamily
                font.pixelSize: Config.menuHeaderSize
                font.weight: Font.DemiBold

                SequentialAnimation on opacity {
                    running: SystemState.mediaLoading
                    loops: Animation.Infinite
                    NumberAnimation { from: 1.0; to: 0.35; duration: 600; easing.type: Easing.InOutQuad }
                    NumberAnimation { from: 0.35; to: 1.0; duration: 600; easing.type: Easing.InOutQuad }
                }
            }
        }
    }

    Item { width: 1; height: 10 }

    // --- Track Info ---
    Text {
        width: parent.width
        text: SystemState.mediaTitle || ""
        color: Theme.fg; font.family: Theme.fontFamily
        font.pixelSize: Config.menuHeaderSize; font.weight: Font.DemiBold
        elide: Text.ElideRight; maximumLineCount: 1
        visible: text !== ""
    }

    Item { width: 1; height: 2; visible: SystemState.mediaTitle !== "" }

    Text {
        width: parent.width
        color: Theme.fgAlpha(Config.alphaSecondary)
        font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
        elide: Text.ElideRight; maximumLineCount: 1
        visible: text !== ""
        text: {
            let p = [];
            if (SystemState.mediaArtist) p.push(SystemState.mediaArtist);
            if (SystemState.mediaAlbum) p.push(SystemState.mediaAlbum);
            return p.join(" — ");
        }
    }

    Item { width: 1; height: 10 }

    // --- Seek Bar ---
    Item {
        width: parent.width; height: 16

        Text {
            anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
            text: SystemState.formatTime(SystemState.mediaPosition)
            color: Theme.fgAlpha(Config.alphaMeta); font.family: Theme.fontFamily; font.pixelSize: Config.textMeta
        }

        Text {
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            text: SystemState.formatTime(SystemState.mediaDuration)
            color: Theme.fgAlpha(Config.alphaMeta); font.family: Theme.fontFamily; font.pixelSize: Config.textMeta
        }
    }

    Item {
        width: parent.width; height: 16

        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width; height: 5; radius: 3
            color: Theme.fgAlpha(Config.alphaTrack)

            // Indeterminate sweep while loading (no duration known yet)
            Rectangle {
                id: sweep
                visible: SystemState.mediaLoading
                width: parent.width * 0.25; height: parent.height; radius: 3
                color: Theme.accent

                SequentialAnimation on x {
                    running: SystemState.mediaLoading
                    loops: Animation.Infinite
                    NumberAnimation { from: 0; to: sweep.parent.width - sweep.width; duration: 900; easing.type: Easing.InOutQuad }
                    NumberAnimation { from: sweep.parent.width - sweep.width; to: 0; duration: 900; easing.type: Easing.InOutQuad }
                }
            }

            Rectangle {
                visible: !SystemState.mediaLoading
                width: SystemState.mediaDuration > 0
                    ? parent.width * (SystemState.mediaPosition / SystemState.mediaDuration) : 0
                height: parent.height; radius: 3; color: Theme.accent
                Behavior on width { enabled: !root._seeking; NumberAnimation { duration: 800; easing.type: Easing.Linear } }
            }

            Rectangle {
                visible: SystemState.mediaDuration > 0 && !SystemState.mediaLoading
                x: SystemState.mediaDuration > 0
                    ? (parent.width - width) * (SystemState.mediaPosition / SystemState.mediaDuration) : 0
                anchors.verticalCenter: parent.verticalCenter
                width: 12; height: 12; radius: 6
                color: seekMa.containsMouse || seekMa.pressed ? Theme.accent : Theme.fg
                Behavior on x { enabled: !root._seeking; NumberAnimation { duration: 800; easing.type: Easing.Linear } }
                Behavior on color { enabled: !SystemState.themeSwitching; ColorAnimation { duration: Config.animFast } }
            }
        }

        MouseArea {
            id: seekMa; anchors.fill: parent; hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            function doSeek(mx) {
                if (SystemState.mediaDuration <= 0) return;
                root._seeking = true;
                let f = Math.max(0, Math.min(1, mx / width));
                let t = Math.round(f * SystemState.mediaDuration);
                SystemState.mediaPosition = t;
                root.seekTo(t);
                root._seeking = false;
            }
            onClicked: function(mouse) { doSeek(mouse.x) }
            onPositionChanged: function(mouse) { if (pressed) doSeek(mouse.x) }
        }
    }

    Item { width: 1; height: 6 }

    // --- Transport Controls ---
    Row {
        anchors.horizontalCenter: parent.horizontalCenter; spacing: 0

        Item {
            width: 40; height: 36
            Text { anchors.centerIn: parent; text: "󰒝"; color: SystemState.mediaShuffle ? Theme.accent : Theme.fgAlpha(Config.alphaMuted); font.family: Theme.fontFamily; font.pixelSize: 16 }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.toggleShuffle() }
        }

        Item {
            width: 44; height: 36
            Text { anchors.centerIn: parent; text: "󰒮"; color: Theme.fg; font.family: Theme.fontFamily; font.pixelSize: 22 }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.prevTrack() }
        }

        Rectangle {
            width: 48; height: 48; radius: 24; color: Theme.accent
            anchors.verticalCenter: parent.verticalCenter
            Text { anchors.centerIn: parent; text: SystemState.mediaState === "playing" ? "󰏤" : "󰐊"; color: Theme.bg; font.family: Theme.fontFamily; font.pixelSize: 24 }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.togglePlayback() }
        }

        Item {
            width: 44; height: 36
            Text { anchors.centerIn: parent; text: "󰒭"; color: Theme.fg; font.family: Theme.fontFamily; font.pixelSize: 22 }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.nextTrack() }
        }

        Item {
            width: 40; height: 36
            Text { anchors.centerIn: parent; text: SystemState.mediaSingle ? "󰑘" : "󰑖"; color: SystemState.mediaRepeat ? Theme.accent : Theme.fgAlpha(Config.alphaMuted); font.family: Theme.fontFamily; font.pixelSize: 16 }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.toggleRepeat() }
        }
    }
}
