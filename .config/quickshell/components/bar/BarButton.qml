import QtQuick
import Quickshell.Widgets
import "../../globals"
import "../controls"

// Bar icon button. Left-click opens its menu page (or emits clicked() when it
// has none); right-click emits rightClicked(). A pill marks hover, and the
// open menu page (ShellBus.menuPage) while the menu is shown.
//   BarButton { glyph: "󰓃"; menuPage: "volume"; onRightClicked: ... }
Item {
    id: root

    property string glyph: ""
    property string text: ""            // if set, shown instead of the glyph
    property url iconSource: ""         // if set, an icon image instead
    property bool bold: false           // DemiBold for text readouts (Battery/Clock)
    property int size: Config.iconMd
    property string menuPage: ""
    property color glyphColor: Theme.fgAlpha(Config.alphaBarIcon)
    property bool animateColor: false   // smooth fade for state colors (temp, battery)

    readonly property bool active: menuPage !== "" && ShellBus.menuOpen && ShellBus.menuPage === menuPage
    readonly property bool hovered: ma.containsMouse

    signal clicked()
    signal rightClicked()

    width: (iconSource != "" ? size : label.implicitWidth) + 2 * Config.gapItem
    height: parent ? parent.height : Config.barHeight

    Rectangle {
        anchors.centerIn: parent
        width: parent.width
        height: parent.height - Config.gapTight
        radius: height / 2
        color: root.active ? Theme.activeBg : (root.hovered ? Theme.hoverBg : "transparent")
        Behavior on color { enabled: !SystemState.themeSwitching; ColorAnim {} }
    }

    Text {
        id: label
        visible: root.iconSource == ""
        anchors.centerIn: parent
        font.family: Theme.fontFamily
        font.pixelSize: root.size
        font.weight: root.bold ? Font.DemiBold : Font.Normal
        color: root.glyphColor
        text: root.text !== "" ? root.text : root.glyph
        Behavior on color { enabled: root.animateColor && !SystemState.themeSwitching; ColorAnim { duration: Config.animNormal } }
    }

    IconImage {
        visible: root.iconSource != ""
        anchors.centerIn: parent
        source: root.iconSource
        implicitSize: root.size
    }

    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: function(mouse) {
            if (mouse.button === Qt.RightButton) root.rightClicked();
            else if (root.menuPage !== "") ShellBus.call("openMenu", root.menuPage);
            else root.clicked();
        }
    }
}
