import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Services.Notifications
import "../../globals"

// Notification popups, top-right under the bar (Notifs = data + server).
// Up to Notifs.maxPopups cards, newest on top, "+N more" under them.
// Normal: Notifs.timeoutMs (paused while hovered). Critical: stays until
// clicked or closed. Click body = default action (if any) + dismiss;
// buttons = the app's other actions; × = dismiss.
PanelWindow {
    id: root

    readonly property var shown: Notifs.popups.slice(0, Notifs.maxPopups)
    readonly property int hidden: Math.max(0, Notifs.popups.length - Notifs.maxPopups)
    readonly property int gap: 8

    visible: Notifs.popups.length > 0
    anchors { top: true; right: true }
    margins {
        top: Config.barPosition === "top" ? Config.barHeight + Config.barMargin + gap : gap
        right: gap
    }
    implicitWidth: 360
    implicitHeight: stack.implicitHeight
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    color: "transparent"

    Column {
        id: stack
        width: parent.width
        spacing: root.gap

        Repeater {
            model: root.shown

            Rectangle {
                id: card
                required property var modelData
                readonly property var n: modelData
                readonly property bool critical: n.urgency === NotificationUrgency.Critical
                readonly property var _actions: Notifs._arr(n.actions)
                readonly property var defaultAction: _actions.find(a => a.identifier === "default") || null
                readonly property var buttons: _actions.filter(a => a.identifier !== "default")
                readonly property string icon: n.image !== "" ? n.image
                    : (n.appIcon !== "" ? Quickshell.iconPath(n.appIcon, true) : "")

                width: stack.width
                height: body.implicitHeight + 2 * Config.gapBlock
                radius: Config.radiusPanel
                color: Theme.bgAlpha(Config.menuOpacity)
                border.width: critical ? 2 : 1
                border.color: critical ? Theme.red : Theme.fgAlpha(Config.alphaBorder)

                Timer {
                    interval: Notifs.timeoutMs
                    running: !card.critical && !hover.containsMouse
                    onTriggered: card.n.expire()
                }

                MouseArea {
                    id: hover
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    // invoke() dismisses non-resident notifications itself
                    onClicked: {
                        if (card.defaultAction) {
                            card.defaultAction.invoke();
                            if (card.n && card.n.resident) card.n.dismiss();
                        } else {
                            card.n.dismiss();
                        }
                    }
                }

                Row {
                    id: body
                    anchors.left: parent.left; anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: Config.gapBlock
                    spacing: Config.gapBlock

                    Image {
                        visible: card.icon !== ""
                        source: card.icon
                        width: 40; height: 40
                        sourceSize: Qt.size(80, 80)
                        fillMode: Image.PreserveAspectFit
                        asynchronous: true
                    }

                    Column {
                        width: body.width - (card.icon !== "" ? 40 + body.spacing : 0)
                        spacing: 3

                        Item {
                            width: parent.width; height: appText.implicitHeight
                            Text {
                                id: appText
                                anchors.left: parent.left; anchors.right: closeText.left; anchors.rightMargin: 6
                                text: card.n.appName
                                color: card.critical ? Theme.red : Theme.accent
                                font.family: Theme.fontFamily; font.pixelSize: Config.textBadge; font.weight: Font.DemiBold
                                elide: Text.ElideRight
                            }
                            Text {
                                id: closeText
                                anchors.right: parent.right
                                text: "󰅖"
                                color: closeMa.containsMouse ? Theme.fg : Theme.fgAlpha(Config.alphaMuted)
                                font.family: Theme.fontFamily; font.pixelSize: Config.textSmall
                                MouseArea {
                                    id: closeMa
                                    anchors.fill: parent; anchors.margins: -4
                                    hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: card.n.dismiss()
                                }
                            }
                        }

                        Text {
                            width: parent.width
                            text: card.n.summary
                            color: Theme.fg
                            font.family: Theme.fontFamily; font.pixelSize: Config.menuTextSize; font.weight: Font.DemiBold
                            wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
                        }

                        Text {
                            visible: text !== ""
                            width: parent.width
                            text: card.n.body
                            textFormat: Text.PlainText
                            color: Theme.fgAlpha(Config.alphaMeta)
                            font.family: Theme.fontFamily; font.pixelSize: Config.textSmall
                            wrapMode: Text.Wrap; maximumLineCount: 4; elide: Text.ElideRight
                        }

                        Flow {
                            visible: card.buttons.length > 0
                            width: parent.width
                            spacing: 6
                            topPadding: 4

                            Repeater {
                                model: card.buttons

                                Rectangle {
                                    required property var modelData
                                    height: 26; radius: Config.radiusControl
                                    width: btnText.implicitWidth + 20
                                    color: btnMa.containsMouse ? Theme.fgAlpha(Config.alphaActiveButton) : Theme.fgAlpha(Config.alphaHover)
                                    Text {
                                        id: btnText
                                        anchors.centerIn: parent
                                        text: modelData.text
                                        color: Theme.fg
                                        font.family: Theme.fontFamily; font.pixelSize: Config.textSmall
                                    }
                                    MouseArea {
                                        id: btnMa
                                        anchors.fill: parent
                                        hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: modelData.invoke()
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        Text {
            visible: root.hidden > 0
            anchors.right: parent.right; anchors.rightMargin: 6
            text: "+" + root.hidden + " more"
            color: Theme.fgAlpha(Config.alphaMeta)
            font.family: Theme.fontFamily; font.pixelSize: Config.textSmall
        }
    }
}
