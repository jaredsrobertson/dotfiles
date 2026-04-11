import QtQuick
import "../../globals"

Item {
    id: root

    // Data from parent
    property alias model: queueListView.model
    property int queueTotal: 0

    // Signal to parent
    signal playPosition(int position)

    // --- Header ---
    Item {
        id: queueHeader
        anchors.top: parent.top
        anchors.left: parent.left; anchors.right: parent.right
        height: 18

        Text {
            anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
            text: "Queue"
            color: Theme.fgAlpha(Config.alphaSecondary)
            font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
            font.weight: Font.DemiBold
        }

        Text {
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            text: root.queueTotal > 0 ? root.queueTotal + " tracks" : ""
            color: Theme.fgAlpha(Config.alphaMuted)
            font.family: Theme.fontFamily; font.pixelSize: 11
        }
    }

    ListView {
        id: queueListView
        anchors.top: queueHeader.bottom; anchors.topMargin: 4
        anchors.left: parent.left; anchors.right: parent.right
        anchors.bottom: parent.bottom
        clip: true; spacing: 1
        boundsBehavior: Flickable.StopAtBounds

        delegate: Item {
            id: qDel
            width: ListView.view.width; height: 34
            property bool isCurrent: model.is_current

            Rectangle {
                anchors.fill: parent; radius: 4
                color: qDel.isCurrent ? Theme.accentAlpha(Config.alphaActiveButton)
                    : (qMa.containsMouse ? Theme.fgAlpha(Config.alphaHover) : "transparent")

                Column {
                    anchors.left: parent.left; anchors.leftMargin: 6
                    anchors.right: parent.right; anchors.rightMargin: 6
                    anchors.verticalCenter: parent.verticalCenter; spacing: 1

                    Text {
                        width: parent.width; elide: Text.ElideRight
                        text: model.name || ""
                        color: qDel.isCurrent ? Theme.accent : Theme.fg
                        font.family: Theme.fontFamily; font.pixelSize: 12
                        font.weight: qDel.isCurrent ? Font.DemiBold : Font.Normal
                    }
                    Text {
                        width: parent.width; elide: Text.ElideRight
                        visible: (model.artist || "") !== ""
                        text: model.artist || ""
                        color: Theme.fgAlpha(Config.alphaMeta)
                        font.family: Theme.fontFamily; font.pixelSize: 10
                    }
                }

                MouseArea {
                    id: qMa; anchors.fill: parent; hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.playPosition(model.position)
                }
            }
        }

        Text {
            anchors.centerIn: parent
            visible: queueListView.count === 0
            text: "Queue empty"
            color: Theme.fgAlpha(Config.alphaMuted)
            font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize
        }
    }

    // Scroll wheel
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.NoButton; z: 5
        onWheel: function(event) {
            let delta = event.pixelDelta.y !== 0 ? event.pixelDelta.y : event.angleDelta.y;
            let impulse = -delta * 1.5;
            if (queueListView.contentHeight > queueListView.height) {
                queueListView.contentY = Math.max(0, Math.min(
                    queueListView.contentHeight - queueListView.height,
                    queueListView.contentY + impulse));
            }
            event.accepted = true;
        }
    }
}
