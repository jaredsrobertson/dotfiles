import QtQuick
import Quickshell
import Quickshell.Io
import "../../../../globals"

Column {
    id: root
    width: parent ? parent.width : 100
    spacing: 0

    property string activeDns: "default"
    property bool dnsChanging: false
    property bool dnsExpanded: false
    property string _connName: ""

    // Online over either medium (eth primary or wifi connected).
    readonly property bool online: (SystemState.primaryNet === "eth" && SystemState.ethState === "connected")
                                   || SystemState.wifiState === "connected"

    readonly property var dnsProviders: [
        { label: "Auto (DHCP)",  value: "default",    dns: "" },
        { label: "AdGuard",      value: "adguard",    dns: "94.140.14.14,94.140.15.15" },
        { label: "Cloudflare",   value: "cloudflare", dns: "1.1.1.1,1.0.0.1" },
        { label: "Google",       value: "google",     dns: "8.8.8.8,8.8.4.4" },
        { label: "Quad9",        value: "quad9",      dns: "9.9.9.9,149.112.112.112" }
    ]

    function dnsDisplayName() {
        for (let i = 0; i < dnsProviders.length; i++)
            if (dnsProviders[i].value === activeDns) return dnsProviders[i].label
        return "Auto (DHCP)"
    }

    function detectDnsProvider(dnsStr) {
        if (!dnsStr) return "default"
        let first = dnsStr.split(",")[0].trim()
        if (first === "94.140.14.14") return "adguard"
        if (first === "1.1.1.1") return "cloudflare"
        if (first === "8.8.8.8") return "google"
        if (first === "9.9.9.9") return "quad9"
        return "default"
    }

    function setDns(provider, dnsServers) {
        if (!_connName || dnsChanging || !root.online) return
        dnsChanging = true
        activeDns = provider
        if (provider === "default") {
            setDnsProcess.command = ["bash", "-c",
                'nmcli connection modify "$1" ipv4.dns "" ipv4.ignore-auto-dns no && nmcli connection up "$1" 2>/dev/null',
                "bash", _connName]
        } else {
            setDnsProcess.command = ["bash", "-c",
                'nmcli connection modify "$1" ipv4.dns "$2" ipv4.ignore-auto-dns yes && nmcli connection up "$1" 2>/dev/null',
                "bash", _connName, dnsServers]
        }
        setDnsProcess.running = true
    }

    // Collapsible header
    Item {
        width: parent.width
        height: 24

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: root.dnsExpanded = !root.dnsExpanded
        }

        Text {
            text: "DNS"
            color: Theme.fgAlpha(Config.alphaSecondary)
            font.family: Theme.fontFamily
            font.pixelSize: Config.menuTextSize
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
        }

        Text {
            text: root.dnsDisplayName()
            color: root.dnsChanging ? Theme.accent : Theme.fg
            font.family: Theme.fontFamily
            font.pixelSize: Config.menuTextSize
            anchors.right: dnsChevron.left
            anchors.rightMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            opacity: root.dnsChanging ? 0.6 : 1.0
            Behavior on opacity { NumberAnimation { duration: 300 } }
        }

        Text {
            id: dnsChevron
            text: root.dnsExpanded ? "󰅃" : "󰅀"
            color: Theme.fgAlpha(Config.alphaMuted)
            font.family: Theme.fontFamily
            font.pixelSize: 14
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
        }
    }

    // Provider list
    Column {
        width: parent.width
        spacing: 0
        visible: root.dnsExpanded
        clip: true

        Repeater {
            model: root.dnsProviders

            Rectangle {
                required property var modelData
                required property int index
                width: root.width
                height: 34
                radius: Config.radiusControl
                color: dnsDelegateMa.containsMouse ? Theme.fgAlpha(Config.alphaHover) : "transparent"
                opacity: root.dnsChanging ? 0.5 : 1.0

                Row {
                    anchors.left: parent.left
                    anchors.leftMargin: 6
                    anchors.right: parent.right
                    anchors.rightMargin: 6
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 8

                    Text {
                        text: root.activeDns === modelData.value ? "󰄬" : "  "
                        color: Theme.accent
                        font.family: Theme.fontFamily
                        font.pixelSize: 14
                        width: 18
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 1

                        Text {
                            text: modelData.label
                            color: root.activeDns === modelData.value ? Theme.accent : Theme.fg
                            font.family: Theme.fontFamily
                            font.pixelSize: Config.menuTextSize
                            font.weight: root.activeDns === modelData.value ? Font.DemiBold : Font.Normal
                        }

                        Text {
                            text: modelData.dns || "from router"
                            color: Theme.fgAlpha(Config.alphaMeta)
                            font.family: Theme.fontFamily
                            font.pixelSize: Config.textMeta
                        }
                    }
                }

                MouseArea {
                    id: dnsDelegateMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (root.dnsChanging) return
                        root.setDns(modelData.value, modelData.dns)
                        root.dnsExpanded = false
                    }
                }
            }
        }
    }

    // Processes
    Process {
        id: fetchDns
        command: ["bash", "-c",
            "CONN=$(nmcli -t -f GENERAL.CONNECTION device show " + SystemState.netDevice +
            " 2>/dev/null | cut -d: -f2-); [ -z \"$CONN\" ] || [ \"$CONN\" = \"--\" ] && exit 0; " +
            "echo conn=$CONN; DNS=$(nmcli -g ipv4.dns connection show \"$CONN\" 2>/dev/null); " +
            "IGNORE=$(nmcli -g ipv4.ignore-auto-dns connection show \"$CONN\" 2>/dev/null); " +
            "echo dns=$DNS; echo ignore=$IGNORE"]
        stdout: StdioCollector {
            onStreamFinished: {
                let conn = "", dns = "", ignore = ""
                let lines = text.trim().split('\n')
                for (let i = 0; i < lines.length; i++) {
                    let eq = lines[i].indexOf('=')
                    if (eq < 0) continue
                    let k = lines[i].substring(0, eq)
                    let v = lines[i].substring(eq + 1).trim()
                    if (k === "conn") conn = v
                    else if (k === "dns") dns = v
                    else if (k === "ignore") ignore = v
                }
                root._connName = conn
                root.activeDns = ignore !== "yes" ? "default" : root.detectDnsProvider(dns)
            }
        }
    }

    Process {
        id: setDnsProcess
        onExited: { root.dnsChanging = false; dnsRefreshTimer.restart() }
    }

    Timer {
        id: dnsRefreshTimer
        interval: 2000
        repeat: false
        onTriggered: fetchDns.running = true
    }

    Component.onCompleted: fetchDns.running = true
}
