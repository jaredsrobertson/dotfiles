import QtQuick
import "../../globals"

// On/off switch.  ToggleSwitch { checked: Bt.powered; onToggled: Bt.setPowered(!Bt.powered) }
Rectangle {
    id: root
    property bool checked: false
    signal toggled()

    width: Config.switchWidth
    height: Config.switchHeight
    radius: height / 2
    color: checked ? Theme.accent : Theme.trackColor
    Behavior on color { enabled: !SystemState.themeSwitching; ColorAnim {} }

    Rectangle {
        readonly property int inset: 2
        width: parent.height - 2 * inset; height: width; radius: width / 2
        anchors.verticalCenter: parent.verticalCenter
        x: root.checked ? root.width - width - inset : inset
        color: root.checked ? Theme.bg : Theme.fgAlpha(Config.alphaSecondary)
        Behavior on x { Anim { duration: Config.animFast } }
    }

    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.toggled() }
}
