import QtQuick
import "../../globals"
import "../controls"

// Spotify Connect: pick where Spotify plays. This computer is always listed
// (its client starts on demand); others appear while their Spotify app is open.
Rectangle {
    id: root
    visible: false
    height: Math.min(list.contentHeight, 280) + header.height + 16
    radius: Config.radiusPanel
    color: Theme.panelBg
    border.color: Theme.borderColor; border.width: 1

    property bool loading: false
    property string error: ""
    property string busyId: ""

    ListModel { id: devModel }

    function open() {
        visible = true;
        refresh();
    }
    function close() { visible = false; }

    function refresh() {
        loading = true; error = "";
        Music.request("devices", {}, function(d, err) {
            root.loading = false;
            if (err) { root.error = err; return; }
            devModel.clear();
            for (let i = 0; i < d.length; i++)
                devModel.append({ devId: d[i].id, name: d[i].name, type: d[i].type,
                                  current: !!d[i].current, local: !!d[i].local });
        });
    }

    function pick(devId, name, isLocal) {
        busyId = devId;
        Music.transfer(devId, name, isLocal, function(d, err) {
            root.busyId = "";
            if (err) { root.error = err; return; }
        });
        close();                                 // button already shows the new device
    }

    function icon(type) {
        switch (type) {
            case "Computer": return "󰌢";
            case "Smartphone": return "󰄜";
            case "Tablet": return "󰓶";
            case "Speaker": return "󰓃";
            case "TV": return "󰔂";
            case "CastAudio": case "CastVideo": return "󰄙";
            case "Automobile": return "󰄋";
        }
        return "󰓃";
    }

    MouseArea { anchors.fill: parent }        // keep clicks inside

    Item {
        id: header
        anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
        anchors.margins: 8; height: 26
        Text {
            anchors.left: parent.left; anchors.leftMargin: 6; anchors.verticalCenter: parent.verticalCenter
            text: root.error ? root.error : (root.loading ? "Looking for devices…" : "Play Spotify on")
            color: root.error ? Theme.red : Theme.fgAlpha(Config.alphaMeta)
            font.family: Theme.fontFamily; font.pixelSize: Config.textMeta
            width: parent.width - 30; elide: Text.ElideRight
        }
        Text {
            anchors.right: parent.right; anchors.rightMargin: 4; anchors.verticalCenter: parent.verticalCenter
            text: "󰑐"; color: refMa.containsMouse ? Theme.accent : Theme.fgAlpha(Config.alphaMeta)
            font.family: Theme.fontFamily; font.pixelSize: Config.textSmall
            MouseArea { id: refMa; anchors.fill: parent; anchors.margins: -4; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.refresh() }
        }
    }

    ListView {
        id: list
        SmoothScroll { flickable: list }
        anchors.top: header.bottom; anchors.left: parent.left; anchors.right: parent.right
        anchors.bottom: parent.bottom; anchors.margins: 8; anchors.topMargin: 2
        model: devModel; clip: true; spacing: 2
        boundsBehavior: Flickable.StopAtBounds

        delegate: Rectangle {
            required property string devId
            required property string name
            required property string type
            required property bool current
            required property bool local
            width: ListView.view.width; height: 38; radius: Config.radiusControl
            color: dMa.containsMouse ? Theme.hoverBg : "transparent"

            Row {
                anchors.left: parent.left; anchors.leftMargin: 8
                anchors.verticalCenter: parent.verticalCenter; spacing: 10
                Text {
                    text: root.icon(type); anchors.verticalCenter: parent.verticalCenter
                    color: current ? Theme.green : Theme.fgAlpha(Config.alphaSecondary)
                    font.family: Theme.fontFamily; font.pixelSize: Config.iconMd
                }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    Text {
                        text: local ? "This computer" : name
                        color: current ? Theme.green : Theme.fg
                        font.family: Theme.fontFamily; font.pixelSize: Config.textSmall
                        font.weight: current ? Font.DemiBold : Font.Normal
                    }
                    Text {
                        visible: local || current
                        text: local ? name : "Playing here"
                        color: Theme.fgAlpha(Config.alphaMeta)
                        font.family: Theme.fontFamily; font.pixelSize: Config.textBadge
                    }
                }
            }
            Text {
                anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter
                text: root.busyId === devId ? "…" : (current ? "󰄬" : "")
                color: Theme.green; font.family: Theme.fontFamily; font.pixelSize: Config.textBody
            }
            MouseArea {
                id: dMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                enabled: !current && root.busyId === ""
                onClicked: root.pick(devId, name, local)
            }
        }
    }
}
