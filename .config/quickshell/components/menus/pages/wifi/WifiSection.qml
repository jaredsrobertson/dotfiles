import QtQuick
import Quickshell
import "../../../../globals"
import "../../../controls"

// Wi-Fi + primary connection (Net = NetworkManager via Quickshell.Networking).
Column {
    id: root
    width: parent ? parent.width : 0
    spacing: Config.gapItem

    property bool active: true           // scan only while the page is current and shown
    property bool scanListExpanded: false

    // Reflects the PRIMARY link (ethernet wins over wifi), like the bar icon.
    readonly property bool ethUp: Net.primary === "eth" && Net.ethUp
    readonly property bool wifiUp: Net.wifiUp
    readonly property bool anyUp: ethUp || wifiUp

    onActiveChanged: Net.setScanning(active)
    Component.onCompleted: Net.setScanning(active)
    Component.onDestruction: Net.setScanning(false)

    // Header — primary connection + Wi-Fi radio. Glyphs match the bar.
    Item {
        width: parent.width; height: Config.rowHeight
        Glyph {
            id: netGlyph
            anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
            text: root.wifiUp ? "󰤨" : (root.ethUp ? "󰖟" : "󰖪")
            color: root.anyUp ? Theme.fg : Theme.red
        }
        Label {
            anchors.left: netGlyph.right; anchors.leftMargin: Config.gapItem
            anchors.right: radio.left; anchors.rightMargin: Config.gapItem
            anchors.verticalCenter: parent.verticalCenter
            text: root.wifiUp ? Net.ssid : (root.ethUp ? "Ethernet" : "Disconnected")
            size: Config.textHeader
            bold: true
        }
        ToggleSwitch {
            id: radio
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            visible: Net.wifi !== null
            checked: Net.radioOn
            onToggled: Net.setRadio(!Net.radioOn)
        }
    }

    // Signal + IP — only when wifi is the live link
    Label {
        visible: root.wifiUp
        text: Net.signal + "%" + (Net.ip ? "  ·  " + Net.ip : "")
        color: Theme.fgAlpha(Config.alphaSecondary)
    }

    // Trusted network = Home idle profile while plugged in (idle-gate.sh)
    Item {
        visible: root.wifiUp && Power.onWifi
        width: parent.width; height: Config.controlSm
        Label {
            anchors.left: parent.left; anchors.right: trust.left; anchors.rightMargin: Config.gapItem
            anchors.verticalCenter: parent.verticalCenter
            text: "Trusted network  ·  longer idle when plugged in"
            color: Theme.fgAlpha(Config.alphaSecondary)
        }
        ToggleSwitch {
            id: trust
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            checked: Power.wifiTrusted
            onToggled: Power.toggleTrust()
        }
    }

    // Live speed (primary interface — eth or wifi)
    Row {
        width: parent.width
        visible: root.anyUp
        Repeater {
            model: [
                { glyph: "󰁅", color: Theme.green,  speed: SystemState.netDownSpeed },
                { glyph: "󰁝", color: Theme.accent, speed: SystemState.netUpSpeed }
            ]
            Row {
                required property var modelData
                width: root.width / 2; spacing: Config.gapItem
                Glyph { text: modelData.glyph; color: modelData.color; size: Config.iconSm; anchors.verticalCenter: parent.verticalCenter }
                Label { text: SystemState.formatSpeed(modelData.speed); anchors.verticalCenter: parent.verticalCenter }
            }
        }
    }

    // =========================================================================
    // Available networks (collapsible). Known / open: click connects.
    // Secured + unknown: click opens a password field (Enter or Join).
    // =========================================================================

    Separator { gap: 0; visible: Net.wifi !== null }

    CollapsibleHeader {
        visible: Net.wifi !== null
        label: "Networks"
        trailing: Net.available.length.toString()
        expanded: root.scanListExpanded
        onToggled: root.scanListExpanded = !root.scanListExpanded
    }

    Collapsible {
        expanded: root.scanListExpanded && Net.wifi !== null

        ListView {
            id: netList
            SmoothScroll { flickable: netList }
            width: parent.width
            height: Math.min(contentHeight, 6 * (Config.rowHeight + 1))
            spacing: 1
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: Net.available

            delegate: Column {
                id: net
                required property var modelData
                required property int index
                readonly property var n: modelData
                readonly property bool secured: Net.needsPassword(n)
                property bool showInput: false
                property bool failed: false
                width: ListView.view.width

                function join() {
                    failed = false;
                    if (showInput && pass.text !== "") n.connectWithPsk(pass.text);
                    else n.connect();
                }

                Connections {
                    target: net.n
                    function onConnectionFailed(reason) { net.failed = true; net.showInput = true; }
                }

                ListRow {
                    glyph: net.secured ? "󰌾" : "󰤨"
                    label: net.n.name + (net.n.stateChanging ? "  …" : "") + (net.failed ? "  · failed" : "")
                    labelColor: net.failed ? Theme.red : Theme.fg
                    trailing: Math.round(net.n.signalStrength * 100) + "%"
                    selected: net.showInput
                    onClicked: {
                        if (net.secured) { net.showInput = !net.showInput; if (net.showInput) pass.forceActiveFocus(); }
                        else net.join();
                    }
                }

                // Password row
                Item {
                    width: parent.width
                    height: net.showInput ? Config.rowHeight + Config.gapTight : 0
                    clip: true
                    Behavior on height { Anim {} }

                    Rectangle {
                        anchors.left: parent.left; anchors.right: joinBtn.left; anchors.rightMargin: Config.gapItem
                        anchors.bottom: parent.bottom
                        height: Config.rowHeight; radius: Config.radiusControl
                        color: Theme.cardBg
                        border.width: 1
                        border.color: pass.activeFocus ? Theme.accent : Theme.borderColor
                        TextInput {
                            id: pass
                            anchors.fill: parent; anchors.leftMargin: Config.rowPadding; anchors.rightMargin: Config.rowPadding
                            color: Theme.fg; font.family: Theme.fontFamily; font.pixelSize: Config.textBody
                            verticalAlignment: TextInput.AlignVCenter; echoMode: TextInput.Password; clip: true
                            Keys.onReturnPressed: net.join()
                            Keys.onEscapePressed: net.showInput = false
                        }
                    }
                    ActionButton {
                        id: joinBtn
                        anchors.right: parent.right; anchors.bottom: parent.bottom
                        text: "Join"
                        active: true
                        onClicked: net.join()
                    }
                }
            }
        }
    }
}
