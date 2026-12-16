import QtQuick
import Quickshell
import Quickshell.Io
import "../../../../globals"
import "../../../controls"

// DNS provider for the active connection (nmcli). Looked up when the page
// becomes active.

Column {
    id: root
    width: parent ? parent.width : 0
    spacing: 0

    property bool active: true
    onActiveChanged: if (active) fetchDns.running = true

    property string activeDns: "default"
    property bool dnsChanging: false
    property bool dnsExpanded: false
    property string _connName: ""

    // Online over either medium (eth primary or wifi connected).
    readonly property bool online: Net.online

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

    CollapsibleHeader {
        label: "DNS"
        trailing: root.dnsDisplayName()
        trailingSmall: false
        trailingColor: root.dnsChanging ? Theme.accent : Theme.fg
        expanded: root.dnsExpanded
        onToggled: root.dnsExpanded = !root.dnsExpanded
    }

    Collapsible {
        expanded: root.dnsExpanded
        spacing: 2

        Repeater {
            model: root.dnsProviders

            ListRow {
                required property var modelData
                readonly property bool isActive: root.activeDns === modelData.value
                glyph: isActive ? "󰄬" : " "
                label: modelData.label
                sublabel: modelData.dns || "from router"
                current: isActive
                busy: root.dnsChanging
                onClicked: {
                    if (root.dnsChanging) return;
                    root.setDns(modelData.value, modelData.dns);
                    root.dnsExpanded = false;
                }
            }
        }
    }

    // Processes
    Process {
        id: fetchDns
        // Device name passed as $1, never spliced into the script.
        command: ["bash", "-c",
            'CONN=$(nmcli -t -f GENERAL.CONNECTION device show "$1" 2>/dev/null | cut -d: -f2-); ' +
            '{ [ -z "$CONN" ] || [ "$CONN" = "--" ]; } && exit 0; ' +
            'echo "conn=$CONN"; echo "dns=$(nmcli -g ipv4.dns connection show "$CONN" 2>/dev/null)"; ' +
            'echo "ignore=$(nmcli -g ipv4.ignore-auto-dns connection show "$CONN" 2>/dev/null)"',
            "bash", Net.device]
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

    Component.onCompleted: if (active) fetchDns.running = true
}
