import QtQuick
import Quickshell
import Quickshell.Io
import "../../../globals"
import "../../controls"

Column {
    id: volRoot
    width: parent ? parent.width : Config.menuWidth - 2 * Config.menuPadding
    spacing: 10

    // --- State ---
    property bool outputExpanded: false
    property var _sinks: []         // [{id, name, description, isDefault}]
    property string _defaultSink: ""

    onVisibleChanged: {
        if (visible) fetchSinks.running = true;
    }

    // =========================================================================
    // Volume + Brightness (existing controls)
    // =========================================================================

    VolumeControl { width: parent.width }

    // =========================================================================
    // Output Device (collapsible)
    // =========================================================================

    Item {
        width: parent.width; height: 24

        MouseArea {
            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
            onClicked: {
                volRoot.outputExpanded = !volRoot.outputExpanded;
                if (volRoot.outputExpanded) fetchSinks.running = true;
            }
        }

        Text {
            text: "Output"
            color: Theme.fgAlpha(Config.alphaSecondary)
            font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
            anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
        }

        Text {
            text: {
                for (let i = 0; i < volRoot._sinks.length; i++) {
                    if (volRoot._sinks[i].isDefault) return volRoot._sinks[i].description;
                }
                return "—";
            }
            color: Theme.fg
            font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
            anchors.right: outputChevron.left; anchors.rightMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width * 0.55; horizontalAlignment: Text.AlignRight
            elide: Text.ElideRight
        }

        Text {
            id: outputChevron
            text: volRoot.outputExpanded ? "󰅃" : "󰅀"
            color: Theme.fgAlpha(Config.alphaMuted)
            font.family: Theme.fontFamily; font.pixelSize: 14
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
        }
    }

    // Output device list
    Column {
        width: parent.width; spacing: 0
        visible: volRoot.outputExpanded
        clip: true

        Repeater {
            model: volRoot._sinks.length

            Rectangle {
                id: sinkDelegate
                property var sinkData: volRoot._sinks[index]
                width: volRoot.width; height: 34; radius: 4
                color: sinkMa.containsMouse ? Theme.fgAlpha(Config.alphaHover) : "transparent"

                Row {
                    anchors.left: parent.left; anchors.leftMargin: 6
                    anchors.right: parent.right; anchors.rightMargin: 6
                    anchors.verticalCenter: parent.verticalCenter; spacing: 8

                    Text {
                        text: sinkDelegate.sinkData.isDefault ? "󰄬" : "  "
                        color: Theme.accent; font.family: Theme.fontFamily; font.pixelSize: 14
                        width: 18
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    Text {
                        text: sinkDelegate.sinkData.description
                        color: sinkDelegate.sinkData.isDefault ? Theme.accent : Theme.fg
                        font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                        font.weight: sinkDelegate.sinkData.isDefault ? Font.DemiBold : Font.Normal
                        width: parent.width - 30; elide: Text.ElideRight
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }

                MouseArea {
                    id: sinkMa; anchors.fill: parent
                    hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (sinkDelegate.sinkData.isDefault) return;
                        setSinkProcess.command = ["pactl", "set-default-sink", sinkDelegate.sinkData.name];
                        setSinkProcess.running = true;
                    }
                }
            }
        }
    }

    Rectangle { width: parent.width; height: 1; color: Theme.fgAlpha(Config.alphaSeparator) }

    // =========================================================================
    // Microphone
    // =========================================================================

    Column {
        width: parent.width; spacing: 6

        Item {
            width: parent.width; height: micIcon.implicitHeight
            Text {
                id: micIcon
                text: SystemState.isMicMuted ? "󰍭" : "󰍬"
                color: SystemState.isMicMuted ? Theme.red : Theme.fg
                font.family: Theme.fontFamily; font.pixelSize: Config.menuIconSize
                anchors.verticalCenter: parent.verticalCenter
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: toggleMicMuteProcess.running = true }
            }
            Text {
                text: "Microphone"; color: Theme.fg
                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                anchors.left: micIcon.right; anchors.leftMargin: 8; anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                text: SystemState.micVolume + "%"; color: Theme.fgAlpha(Config.alphaMeta)
                font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            }
        }

        Item {
            width: parent.width; height: 18
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 5; radius: 3
                color: Theme.fgAlpha(Config.alphaTrack)
                Rectangle {
                    width: parent.width * (Math.min(SystemState.micVolume, 100) / 100); height: parent.height; radius: 3
                    color: SystemState.isMicMuted ? Theme.red : Theme.green
                    Behavior on width { NumberAnimation { duration: 100 } }
                }
            }
            MouseArea {
                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                function setMic(mx) {
                    let v = Math.max(0, Math.min(100, Math.round(mx / width * 100)));
                    SystemState.micVolume = v;
                    setMicProcess.targetVol = v; setMicProcess.running = true;
                }
                onClicked: function(mouse) { setMic(mouse.x) }
                onPositionChanged: function(mouse) { if (pressed) setMic(mouse.x) }
            }
        }
    }

    Rectangle { width: parent.width; height: 1; color: Theme.fgAlpha(Config.alphaSeparator) }

    // =========================================================================
    // Brightness
    // =========================================================================

    BrightnessControl { width: parent.width }

    // =========================================================================
    // Processes
    // =========================================================================

    Process {
        id: fetchSinks
        command: ["bash", "-c", "pactl -f json list sinks 2>/dev/null; echo '---DEFAULT---'; pactl get-default-sink 2>/dev/null"]
        stdout: StdioCollector {
            onStreamFinished: {
                let parts = text.split('---DEFAULT---');
                let defaultName = (parts[1] || "").trim();
                volRoot._defaultSink = defaultName;
                try {
                    let sinks = JSON.parse(parts[0].trim());
                    let result = [];
                    for (let i = 0; i < sinks.length; i++) {
                        let s = sinks[i];
                        // Skip monitors (they mirror sinks)
                        if ((s.monitor_source || "").includes(".monitor")) {}
                        result.push({
                            id: s.index || 0,
                            name: s.name || "",
                            description: s.description || s.name || "",
                            isDefault: (s.name || "") === defaultName
                        });
                    }
                    volRoot._sinks = result;
                } catch (e) {
                    volRoot._sinks = [];
                }
            }
        }
    }

    Process {
        id: setSinkProcess
        onExited: { sinkRefreshTimer.restart() }
    }
    Timer { id: sinkRefreshTimer; interval: 500; repeat: false; onTriggered: fetchSinks.running = true }

    Process { id: toggleMicMuteProcess; command: ["wpctl", "set-mute", "@DEFAULT_AUDIO_SOURCE@", "toggle"] }
    Process { id: setMicProcess; property int targetVol: 50; command: ["wpctl", "set-volume", "@DEFAULT_AUDIO_SOURCE@", (targetVol / 100).toFixed(2)] }
}
