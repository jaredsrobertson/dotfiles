import QtQuick
import "../../globals"

// Small label that appears next to a control after a short hover, without
// moving anything (it floats above the layout).
//   Tooltip { text: "Focus"; shown: ma.containsMouse; side: "below"; align: "left" }
Rectangle {
    id: root

    property string text: ""
    property bool shown: false
    property string side: "below"          // below | above | right | left
    property string align: "center"        // along the side: start | center | end
    property int delay: 400

    z: 1000
    width: label.implicitWidth + 14
    height: 22
    radius: Config.radiusSmall
    color: Theme.bgAlpha(1.0)
    border.color: Theme.fgAlpha(Config.alphaBorder); border.width: 1
    visible: opacity > 0
    opacity: _on ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: Config.animFast } }

    property bool _on: false
    onShownChanged: { if (shown) showTimer.restart(); else { showTimer.stop(); _on = false; } }
    Timer { id: showTimer; interval: root.delay; onTriggered: root._on = root.text !== "" }

    readonly property real gap: 6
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

    Text {
        id: label
        anchors.centerIn: parent
        text: root.text
        color: Theme.fg
        font.family: Theme.fontFamily; font.pixelSize: Config.textMeta
    }
}
