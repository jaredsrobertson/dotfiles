import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Services.Notifications
import "../../globals"
import "../controls"

// Notification popups, top-right under the bar (Notifs = data + server).
// Up to Notifs.maxPopups cards, newest on top, "+N more" under them.
// Normal: Notifs.timeoutMs (paused while hovered). Critical: stays until
// clicked or closed. Click body = default action (if any) + dismiss;
// buttons = the app's other actions; × = dismiss.
//
// Cards slide in from the right edge and out to it; the rest glide into
// place. The window is a fixed column (no resize per card); its input mask
// is the card list, so the empty part never blocks clicks.
PanelWindow {
    id: root

    readonly property var shown: Notifs.popups.slice(0, Notifs.maxPopups)
    readonly property int hidden: Math.max(0, Notifs.popups.length - Notifs.maxPopups)
    readonly property int slide: Config.gapBlock * 2

    // Stay mapped while the last card animates out.
    visible: Notifs.popups.length > 0 || lingerTimer.running
    Timer { id: lingerTimer; interval: Config.animExit + 50 }
    onShownChanged: if (shown.length === 0) lingerTimer.restart()

    anchors { top: true; right: true; bottom: true }
    margins {
        top: Config.barTop ? Config.belowBar : Config.edge
        bottom: Config.barTop ? Config.edge : Config.belowBar
        right: Config.edge
    }
    implicitWidth: Config.notifWidth + slide
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "qs-notif"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    color: "transparent"
    mask: Region { item: list }

    ListView {
        id: list
        anchors.right: parent.right
        width: Config.notifWidth
        height: contentHeight
        interactive: false
        spacing: Config.gapItem
        model: ScriptModel { values: root.shown }

        add: Transition {
            Anim { property: "opacity"; from: 0; to: 1; duration: Config.animEnter }
            Anim { property: "x"; from: root.slide; to: 0; duration: Config.animEnter }
        }
        remove: Transition {
            NumberAnimation { property: "opacity"; to: 0; duration: Config.animExit
                easing.type: Easing.BezierSpline; easing.bezierCurve: Config.curveExit }
            NumberAnimation { property: "x"; to: root.slide; duration: Config.animExit
                easing.type: Easing.BezierSpline; easing.bezierCurve: Config.curveExit }
        }
        displaced: Transition { Anim { properties: "x,y" } }

        footer: Item {
            width: list.width
            height: root.hidden > 0 ? more.implicitHeight + Config.gapItem : 0
            Label {
                id: more
                visible: root.hidden > 0
                anchors.right: parent.right; anchors.rightMargin: Config.rowPadding
                anchors.bottom: parent.bottom
                text: "+" + root.hidden + " more"
                size: Config.textSmall
                color: Theme.fgAlpha(Config.alphaMeta)
            }
        }

        delegate: Rectangle {
            id: card
            required property var modelData
            readonly property var n: modelData

            // Snapshot of the notification: kept while the card animates out
            // after the server has dropped the object.
            property string appName: ""
            property string summary: ""
            property string body: ""
            property string icon: ""
            property bool critical: false
            property var actions: []
            Binding on appName { when: !!card.n; value: card.n ? card.n.appName : ""; restoreMode: Binding.RestoreNone }
            Binding on summary { when: !!card.n; value: card.n ? card.n.summary : ""; restoreMode: Binding.RestoreNone }
            Binding on body { when: !!card.n; value: card.n ? card.n.body : ""; restoreMode: Binding.RestoreNone }
            Binding on critical { when: !!card.n; value: card.n ? card.n.urgency === NotificationUrgency.Critical : false; restoreMode: Binding.RestoreNone }
            Binding on actions { when: !!card.n; value: card.n ? Notifs._arr(card.n.actions) : []; restoreMode: Binding.RestoreNone }
            Binding on icon {
                when: !!card.n
                value: !card.n ? "" : (card.n.image !== "" ? card.n.image
                    : (card.n.appIcon !== "" ? Quickshell.iconPath(card.n.appIcon, true) : ""))
                restoreMode: Binding.RestoreNone
            }
            readonly property var defaultAction: actions.find(a => a.identifier === "default") || null
            readonly property var buttons: actions.filter(a => a.identifier !== "default")

            width: list.width
            height: content.implicitHeight + 2 * Config.gapBlock
            radius: Config.radiusPanel
            color: Theme.panelBg
            border.width: critical ? 2 : 1
            border.color: critical ? Theme.red : Theme.borderColor

            Timer {
                interval: Notifs.timeoutMs
                running: !!card.n && !card.critical && !hover.containsMouse
                onTriggered: if (card.n) card.n.expire()
            }

            MouseArea {
                id: hover
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                // invoke() dismisses non-resident notifications itself
                onClicked: {
                    if (!card.n) return;
                    if (card.defaultAction) {
                        card.defaultAction.invoke();
                        if (card.n && card.n.resident) card.n.dismiss();
                    } else {
                        card.n.dismiss();
                    }
                }
            }

            Row {
                id: content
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
                    width: content.width - (card.icon !== "" ? 40 + content.spacing : 0)
                    spacing: 2

                    Item {
                        width: parent.width; height: appText.implicitHeight
                        Label {
                            id: appText
                            anchors.left: parent.left; anchors.right: closeGlyph.left; anchors.rightMargin: Config.gapItem
                            text: card.appName
                            size: Config.textBadge
                            bold: true
                            color: card.critical ? Theme.red : Theme.accent
                        }
                        Glyph {
                            id: closeGlyph
                            anchors.right: parent.right
                            text: "󰅖"
                            size: Config.textSmall
                            color: closeMa.containsMouse ? Theme.fg : Theme.fgAlpha(Config.alphaMuted)
                            MouseArea {
                                id: closeMa
                                anchors.fill: parent; anchors.margins: -Config.gapTight
                                hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: if (card.n) card.n.dismiss()
                            }
                        }
                    }

                    Label {
                        width: parent.width
                        text: card.summary
                        bold: true
                        wrapMode: Text.Wrap; maximumLineCount: 2
                    }

                    Label {
                        visible: text !== ""
                        width: parent.width
                        text: card.body
                        textFormat: Text.PlainText
                        size: Config.textSmall
                        color: Theme.fgAlpha(Config.alphaMeta)
                        wrapMode: Text.Wrap; maximumLineCount: 4
                    }

                    Flow {
                        visible: card.buttons.length > 0
                        width: parent.width
                        spacing: Config.gapTight
                        topPadding: Config.gapTight

                        Repeater {
                            model: card.buttons
                            ActionButton {
                                required property var modelData
                                height: Config.controlSm
                                text: modelData.text
                                onClicked: modelData.invoke()
                            }
                        }
                    }
                }
            }
        }
    }
}
