import QtQuick
import "../../globals"

// Full-width (or sized) button: glyph + text.
//   ActionButton { width: parent.width; glyph: "󰓅"; text: "Run speed test"; onClicked: run() }
Rectangle {
    id: root
    property string glyph: ""
    property string text: ""
    property bool active: false        // accent (armed, selected)
    property bool danger: false        // red text (errors, destructive)
    property bool busy: false          // not clickable (work in progress)
    readonly property bool hovered: ma.containsMouse
    signal clicked()

    height: Config.rowHeight
    implicitWidth: content.implicitWidth + 2 * Config.gapBlock
    radius: Config.radiusControl
    color: active ? Theme.activeBg : (hovered && !busy ? Theme.hoverBg : Theme.cardBg)
    border.width: 1
    border.color: active ? Theme.accent : "transparent"
    Behavior on color { enabled: !SystemState.themeSwitching; ColorAnim {} }

    Row {
        id: content
        anchors.centerIn: parent
        spacing: Config.gapItem
        readonly property color tint: root.danger ? Theme.red : (root.active ? Theme.accent : Theme.fg)
        Glyph { visible: root.glyph !== ""; text: root.glyph; size: Config.iconSm; color: content.tint; anchors.verticalCenter: parent.verticalCenter }
        Label { text: root.text; color: content.tint; anchors.verticalCenter: parent.verticalCenter }
    }

    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        enabled: !root.busy
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }
}
