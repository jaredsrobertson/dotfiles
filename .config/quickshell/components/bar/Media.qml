import QtQuick
import "../../globals"
import "../controls"

// Bar mini player: prev / play / next. "Artist — Title" slides out on hover
// and for a few seconds on every track change. Scroll = music volume,
// click the title or right-click = music panel.
Item {
    id: root
    width: SystemState.mediaActive ? layout.implicitWidth : 0
    height: parent.height
    visible: width > 0
    clip: true
    Behavior on width { Anim {} }

    property bool reveal: false             // track just changed
    readonly property bool showTitle: (hover.hovered || reveal) && SystemState.mediaTitle !== ""
                                      && !SystemState.mediaLoading

    Connections {
        target: SystemState
        function onMediaTitleChanged() {
            if (SystemState.mediaTitle !== "" && !SystemState.mediaLoading) { root.reveal = true; revealTimer.restart(); }
        }
        function onMediaLoadingChanged() {
            if (!SystemState.mediaLoading && SystemState.mediaTitle !== "") { root.reveal = true; revealTimer.restart(); }
        }
    }
    Timer { id: revealTimer; interval: 5000; onTriggered: root.reveal = false }

    HoverHandler { id: hover }
    WheelHandler {
        onWheel: function(event) {
            let step = event.angleDelta.y > 0 ? 5 : -5;
            Music.setVolume(Math.max(0, Math.min(100, Music.volume + step)));
        }
    }

    Row {
        id: layout
        height: parent.height

        BarButton { glyph: "󰒮"; onClicked: Music.prev(); onRightClicked: ShellBus.call("toggleMusic", "") }

        BarButton {
            id: playBtn
            glyph: SystemState.mediaState === "playing" ? "󰏤" : "󰐊"
            size: Config.iconLg
            glyphColor: SystemState.mediaLoading ? Theme.accent : Theme.fg
            onClicked: Music.toggle()
            onRightClicked: ShellBus.call("toggleMusic", "")
            // Loading: pulse until audio really runs
            SequentialAnimation on opacity {
                running: SystemState.mediaLoading; loops: Animation.Infinite
                onRunningChanged: if (!running) playBtn.opacity = 1
                NumberAnimation { to: 0.3; duration: Config.animPulse; easing.type: Easing.InOutQuad }
                NumberAnimation { to: 1.0; duration: Config.animPulse; easing.type: Easing.InOutQuad }
            }
        }

        BarButton { glyph: "󰒭"; onClicked: Music.next(); onRightClicked: ShellBus.call("toggleMusic", "") }

        // Track info — expands on hover / track change
        Item {
            width: root.showTitle ? title.width + 2 * Config.gapItem : 0
            height: parent.height
            clip: true
            Behavior on width { Anim {} }

            Label {
                id: title
                anchors.verticalCenter: parent.verticalCenter
                x: Config.gapItem
                width: Math.min(implicitWidth, 220)
                bold: true
                opacity: root.showTitle ? 1 : 0
                Behavior on opacity { Anim {} }
                text: SystemState.mediaArtist && SystemState.mediaTitle
                    ? SystemState.mediaArtist + " — " + SystemState.mediaTitle
                    : (SystemState.mediaTitle || "")
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onClicked: ShellBus.call("toggleMusic", "")
            }
        }
    }
}
