import QtQuick
import Quickshell
import "../../../globals"
import "../../controls"

Column {
    width: parent ? parent.width : Config.menuWidth - 2 * Config.menuPadding
    spacing: 10

    VolumeControl { width: parent.width }
    BrightnessControl { width: parent.width }
}
