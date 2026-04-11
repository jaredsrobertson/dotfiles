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

    function formatTime(seconds) {
        if (seconds < 0) return "0:00";
        let m = Math.floor(seconds / 60);
        let s = Math.floor(seconds % 60);
        return m + ":" + s.toString().padStart(2, "0");
    }

    // --- Album Art ---
    Rectangle {
        width: parent.width; height: width; radius: 10
        color: Theme.fgAlpha(Config.alphaTrack); clip: true

        Image {
            id: albumArt; anchors.fill: parent
            source: SystemState.mediaArtUrl || ""
            fillMode: Image.PreserveAspectCrop; smooth: true
            visible: status === Image.Ready
        }

        Text {
            anchors.centerIn: parent; visible: !albumArt.visible
            text: "󰎈"; color: Theme.fgAlpha(Config.alphaMuted)
            font.family: Theme.fontFamily; font.pixelSize: 48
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
            text: root.formatTime(SystemState.mediaPosition)
            color: Theme.fgAlpha(Config.alphaMeta); font.family: Theme.fontFamily; font.pixelSize: 11
        }

        Text {
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            text: root.formatTime(SystemState.mediaDuration)
            color: Theme.fgAlpha(Config.alphaMeta); font.family: Theme.fontFamily; font.pixelSize: 11
        }
    }

    Item {
        width: parent.width; height: 16

        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width; height: 5; radius: 3
            color: Theme.fgAlpha(Config.alphaTrack)

            Rectangle {
                width: SystemState.mediaDuration > 0
                    ? parent.width * (SystemState.mediaPosition / SystemState.mediaDuration) : 0
                height: parent.height; radius: 3; color: Theme.accent
                Behavior on width { enabled: !root._seeking; NumberAnimation { duration: 800; easing.type: Easing.Linear } }
            }

            Rectangle {
                visible: SystemState.mediaDuration > 0
                x: SystemState.mediaDuration > 0
                    ? (parent.width - width) * (SystemState.mediaPosition / SystemState.mediaDuration) : 0
                anchors.verticalCenter: parent.verticalCenter
                width: 12; height: 12; radius: 6
                color: seekMa.containsMouse || seekMa.pressed ? Theme.accent : Theme.fg
                Behavior on x { enabled: !root._seeking; NumberAnimation { duration: 800; easing.type: Easing.Linear } }
                Behavior on color { ColorAnimation { duration: 150 } }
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
