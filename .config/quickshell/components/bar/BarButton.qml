import QtQuick
import Quickshell
import Quickshell.Io
import "../../globals"

// Shared bar icon button. Left-click opens a menu page via IPC; right-click
// emits rightClicked() (default no-op, preserving prior behavior).
//   BarButton { glyph: "󰓃"; menuPage: "volume"; onRightClicked: ... }
Item {
    id: root

    property string glyph: ""
    property string text: ""            // if set, shown instead of the glyph
    property bool bold: false           // DemiBold for text readouts (Battery/Clock)
    property string menuPage: ""
    property color glyphColor: Theme.fgAlpha(Config.alphaBarIcon)
    property bool animateColor: false   // only PcInfo needs the smooth fade

    signal rightClicked()

    width: t.implicitWidth + 8
    height: parent.height

    Text {
        id: t
        anchors.centerIn: parent
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSizeIcon
        font.weight: root.bold ? Font.DemiBold : Font.Normal
        color: root.glyphColor
        text: root.text !== "" ? root.text : root.glyph
        Behavior on color { enabled: root.animateColor; ColorAnimation { duration: Config.animNormal } }
    }

    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: function(mouse) {
            if (mouse.button === Qt.RightButton) root.rightClicked();
            else openProcess.running = true;
        }
    }

    Process { id: openProcess; command: ["quickshell", "ipc", "call", "shell", "openMenu", root.menuPage] }
}
