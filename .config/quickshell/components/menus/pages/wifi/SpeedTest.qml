import QtQuick
import Quickshell
import Quickshell.Io
import "../../../../globals"

Column {
    id: root
    width: parent ? parent.width : 100
    spacing: 4

    property bool speedTesting: false
    property string speedDown: ""
    property string speedUp: ""
    property string speedPing: ""
    property bool speedError: false
    property string speedErrorMsg: ""

    function runSpeedTest() {
        if (speedTesting) return
        speedTesting = true
        speedError = false
        speedErrorMsg = ""
        speedDown = ""
        speedUp = ""
        speedPing = ""
        speedTestProcess.running = true
    }

    // Results row
    Row {
        width: parent.width
        spacing: 0
        visible: root.speedDown !== "" && !root.speedTesting

        Row {
            width: parent.width / 2
            spacing: 6

            Text {
                text: "󰁅"
                color: Theme.green
                font.family: Theme.fontFamily
                font.pixelSize: 14
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                text: root.speedDown + " Mbps"
                color: Theme.fg
                font.family: Theme.fontFamily
                font.pixelSize: Config.menuTextSize
                font.weight: Font.DemiBold
                anchors.verticalCenter: parent.verticalCenter
            }
        }

        Row {
            width: parent.width / 2
            spacing: 6

            Text {
                text: "󰁝"
                color: Theme.accent
                font.family: Theme.fontFamily
                font.pixelSize: 14
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                text: root.speedUp + " Mbps"
                color: Theme.fg
                font.family: Theme.fontFamily
                font.pixelSize: Config.menuTextSize
                font.weight: Font.DemiBold
                anchors.verticalCenter: parent.verticalCenter
            }
        }
    }

    // Ping + retest
    Item {
        width: parent.width
        height: 22
        visible: root.speedDown !== "" && !root.speedTesting

        Text {
            text: root.speedPing + " ms ping"
            color: Theme.fgAlpha(Config.alphaMeta)
            font.family: Theme.fontFamily
            font.pixelSize: Config.textSmall
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
        }

        Text {
            text: "↻ Retest"
            color: retestMa.containsMouse ? Theme.accent : Theme.fgAlpha(Config.alphaMuted)
            font.family: Theme.fontFamily
            font.pixelSize: Config.textSmall
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            Behavior on color { enabled: !SystemState.themeSwitching; ColorAnimation { duration: Config.animFast } }

            MouseArea {
                id: retestMa
                anchors.fill: parent
                anchors.margins: -4
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.runSpeedTest()
            }
        }
    }

    // Run button
    Rectangle {
        width: parent.width
        height: 30
        radius: Config.radiusControl
        visible: (root.speedDown === "" && !root.speedTesting) || root.speedError
        color: runTestMa.containsMouse ? Theme.accentAlpha(Config.alphaActiveButton) : Theme.fgAlpha(Config.alphaHover)
        border.color: runTestMa.containsMouse ? Theme.accent : "transparent"
        border.width: 1
        Behavior on color { enabled: !SystemState.themeSwitching; ColorAnimation { duration: Config.animFast } }

        Text {
            anchors.centerIn: parent
            text: root.speedError ? root.speedErrorMsg : "󰓅  Run Speed Test"
            color: root.speedError ? Theme.red : (runTestMa.containsMouse ? Theme.accent : Theme.fg)
            font.family: Theme.fontFamily
            font.pixelSize: Config.menuTextSize
        }

        MouseArea {
            id: runTestMa
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.runSpeedTest()
        }
    }

    // Testing indicator
    Rectangle {
        width: parent.width
        height: 30
        radius: Config.radiusControl
        visible: root.speedTesting
        color: Theme.fgAlpha(Config.alphaHover)

        Text {
            anchors.centerIn: parent
            text: "󰓅  Testing..."
            color: Theme.accent
            font.family: Theme.fontFamily
            font.pixelSize: Config.menuTextSize
        }
    }

    // Speed test process
    Process {
        id: speedTestProcess
        command: ["bash", "-c",
            "PING=$(ping -c 3 -q 1.1.1.1 2>/dev/null | awk -F'/' '/rtt/{printf \"%.0f\", $5}'); " +
            "DL=$(curl -o /dev/null -s -w '%{speed_download}' --connect-timeout 5 --max-time 15 " +
            "'https://speed.cloudflare.com/__down?bytes=10000000' 2>/dev/null); " +
            "UL=$(curl -o /dev/null -s -w '%{speed_upload}' --connect-timeout 5 --max-time 15 " +
            "-X POST -H 'Content-Type: application/octet-stream' " +
            "--data-binary @<(head -c 2000000 /dev/zero) " +
            "'https://speed.cloudflare.com/__up' 2>/dev/null); " +
            "echo \"{\\\"download\\\":${DL:-0},\\\"upload\\\":${UL:-0},\\\"ping\\\":${PING:-0}}\""]
        stdout: StdioCollector {
            onStreamFinished: {
                root.speedTesting = false
                try {
                    let data = JSON.parse(text.trim())
                    let dl = data.download || 0
                    let ul = data.upload || 0
                    if (dl <= 0 && ul <= 0) {
                        root.speedError = true
                        root.speedErrorMsg = "Test failed — try again"
                        return
                    }
                    root.speedDown = (dl * 8 / 1000000).toFixed(1)
                    root.speedUp = (ul * 8 / 1000000).toFixed(1)
                    root.speedPing = data.ping.toString()
                    root.speedError = false
                } catch (e) {
                    root.speedError = true
                    root.speedErrorMsg = "Test failed — try again"
                }
            }
        }
    }
}
