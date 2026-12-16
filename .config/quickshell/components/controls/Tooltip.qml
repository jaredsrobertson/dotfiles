import QtQuick
import "../../globals"

// Small label that appears next to a control after a short hover, without
// moving anything (it floats above the layout).
//   Tooltip { text: "Focus"; shown: ma.containsMouse; side: "below"; align: "start" }
Rectangle {
    id: root

    property string text: ""
    property bool shown: false
    property string side: "below"          // below | above | right | left
    property string align: "center"        // along the side: start | center | end
    property int delay: 400

    z: 1000
    width: label.implicitWidth + 2 * Config.gapItem
    height: Config.controlSm
    radius: Config.radiusSmall
    color: Theme.panelBg
    border.color: Theme.borderColor; border.width: 1
    visible: opacity > 0
    opacity: _on ? 1 : 0
    Behavior on opacity { Anim { duration: Config.animFast } }

    property bool _on: false
    onShownChanged: { if (shown) showTimer.restart(); else { showTimer.stop(); _on = false; } }
    Timer { id: showTimer; interval: root.delay; onTriggered: root._on = root.text !== "" }

    readonly property real gap: Config.gapTight
    x: {
        if (!parent) return 0;
        if (side === "right") return parent.width + gap;
        if (side === "left") return -width - gap;
        if (align === "start") return 0;
        if (align === "end") return parent.width - width;
        return (parent.width - width) / 2;
    }
    y: {
        if (!parent) return 0;
        if (side === "below") return parent.height + gap;
        if (side === "above") return -height - gap;
        if (align === "start") return 0;
        if (align === "end") return parent.height - height;
        return (parent.height - height) / 2;
    }

    Label {
        id: label
        anchors.centerIn: parent
        text: root.text
        size: Config.textMeta
    }
}
